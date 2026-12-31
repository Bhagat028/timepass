import CryptoKit
import Foundation
import Network

/// Adds tasks to the person's Structured account through Structured's own service
/// for other apps (https://help.structured.app/en/articles/9871042). Structured's
/// files on this Mac are never written to.
public actor StructuredAccount {
    public enum Problem: Error, Equatable {
        case signedOut, offline, cancelled, refused(String)
    }

    /// What outlives the app. The key is a secret; the rest is not.
    public struct Keep {
        public var key: () -> String?
        public var setKey: (String?) -> Void
        public var client: () -> [String: String]?
        public var setClient: ([String: String]?) -> Void

        public init(
            key: @escaping () -> String?, setKey: @escaping (String?) -> Void,
            client: @escaping () -> [String: String]?, setClient: @escaping ([String: String]?) -> Void
        ) {
            self.key = key; self.setKey = setKey; self.client = client; self.setClient = setClient
        }
    }

    public typealias Fetch = (URLRequest) async throws -> (Data, HTTPURLResponse)

    private static let service = URL(string: "https://mcp.structured.app/mcp")!
    private static let about = URL(string: "https://mcp.structured.app/.well-known/oauth-protected-resource/mcp")!
    private static let version = "2025-06-18"

    private let keep: Keep
    private let fetch: Fetch
    private let openBrowser: (URL) -> Void
    private let patience: TimeInterval

    private var pass: (token: String, until: Date)?
    private var sessionID: String?
    private var greeted = false
    private var lastID = 0
    private var door: BrowserDoor?

    public init(
        keep: Keep, fetch: @escaping Fetch = StructuredAccount.overTheNet,
        patience: TimeInterval = 300, openBrowser: @escaping (URL) -> Void
    ) {
        self.keep = keep; self.fetch = fetch; self.patience = patience; self.openBrowser = openBrowser
    }

    public static func overTheNet(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, http)
    }

    public var isSignedIn: Bool { keep.key() != nil && keep.client() != nil }

    // MARK: - Tasks

    /// Adds the task and returns its id in Structured. `mayBeThere` is for a second
    /// try: the first may have arrived with only its answer lost.
    public func add(_ task: [String: Any], mayBeThere: Bool) async throws -> String {
        guard let arguments = SentTasks.arguments(for: task), let title = arguments["title"] as? String,
            let day = arguments["day"] as? String, let start = arguments["start_time"] as? Double
        else { throw Problem.refused("The task has no name or time") }
        if mayBeThere {
            let there = try await call("get_tasks_for_day", ["day": day, "timezone": TimeZone.current.identifier])
            if let id = SentTasks.taskID(in: there, title: title, start: start) { return id }
        }
        let made = try await call("create_task", arguments)
        if let id = SentTasks.taskID(in: made, title: title) { return id }
        // Made, but the answer had another shape than expected: ask for the day.
        let there = try await call("get_tasks_for_day", ["day": day, "timezone": TimeZone.current.identifier])
        guard let id = SentTasks.taskID(in: there, title: title, start: start) else {
            throw Problem.refused("Structured did not confirm the task")
        }
        return id
    }

    private func call(_ tool: String, _ arguments: [String: Any]) async throws -> Any? {
        let known = greeted
        do { return try await callOnce(tool, arguments) } catch Problem.refused(let why) {
            // 404 says the service forgot this conversation, so nothing was done yet.
            guard known, why.hasSuffix(" 404") else { throw Problem.refused(why) }
            return try await callOnce(tool, arguments)
        }
    }

    private func callOnce(_ tool: String, _ arguments: [String: Any]) async throws -> Any? {
        if !greeted {
            _ = try await ask(
                "initialize",
                [
                    "protocolVersion": Self.version, "capabilities": [String: Any](),
                    "clientInfo": ["name": "Timepass Panel", "version": "1.0"],
                ])
            _ = try await post(["jsonrpc": "2.0", "method": "notifications/initialized"])
            greeted = true
        }
        do {
            let result = try await ask("tools/call", ["name": tool, "arguments": arguments])
            guard result["isError"] as? Bool != true else {
                let words = (result["content"] as? [[String: Any]])?.compactMap { $0["text"] as? String }.joined(separator: " ")
                throw Problem.refused(words ?? "Structured said no")
            }
            return SentTasks.content(of: result)
        } catch {
            // The next call greets again, in case the service forgot this one.
            greeted = false
            sessionID = nil
            throw error
        }
    }

    private func ask(_ method: String, _ params: [String: Any]) async throws -> [String: Any] {
        lastID += 1
        let id = lastID
        let data = try await post(["jsonrpc": "2.0", "id": id, "method": method, "params": params])
        guard let message = SentTasks.message(in: data, id: id) else { throw Problem.refused("An answer that can't be read") }
        guard let result = message["result"] as? [String: Any] else {
            throw Problem.refused((message["error"] as? [String: Any])?["message"] as? String ?? "Structured said no")
        }
        return result
    }

    private func post(_ message: [String: Any], again: Bool = true) async throws -> Data {
        var request = URLRequest(url: Self.service, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: message)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue(Self.version, forHTTPHeaderField: "MCP-Protocol-Version")
        request.setValue("Bearer \(try await token())", forHTTPHeaderField: "Authorization")
        if let sessionID { request.setValue(sessionID, forHTTPHeaderField: "Mcp-Session-Id") }
        let (data, response) = try await send(request)
        if let id = response.value(forHTTPHeaderField: "Mcp-Session-Id") { sessionID = id }
        switch response.statusCode {
        case 200..<300: return data
        case 401:
            pass = nil
            guard again else { signOut(); throw Problem.signedOut }
            return try await post(message, again: false)
        default: throw Problem.refused("Structured answered \(response.statusCode)")
        }
    }

    // MARK: - Signing in

    /// Opens Structured's own sign-in page in the browser and waits for its answer.
    public func signIn() async throws {
        cancelSignIn()
        let places = try await signInPlaces()
        let door = try BrowserDoor()
        self.door = door
        defer { door.close(); if self.door === door { self.door = nil } }
        let back = "http://localhost:\(try await door.open())/callback"

        let known = try await json(
            places.register,
            body: try JSONSerialization.data(
                withJSONObject: [
                    "client_name": "Timepass Panel", "redirect_uris": [back], "token_endpoint_auth_method": "none",
                    "grant_types": ["authorization_code", "refresh_token"], "response_types": ["code"],
                ] as [String: Any]), type: "application/json")
        guard let client = known["client_id"] as? String else { throw Problem.refused("Structured did not accept Timepass") }

        let secret = Self.random(), state = Self.random()
        var page = URLComponents(url: places.authorize, resolvingAgainstBaseURL: false)!
        page.queryItems =
            (page.queryItems ?? [])
            + [
                "response_type": "code", "client_id": client, "redirect_uri": back, "scope": "email", "state": state,
                "code_challenge": Self.base64url(Data(SHA256.hash(data: Data(secret.utf8)))), "code_challenge_method": "S256",
                "resource": Self.service.absoluteString,
            ].sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        openBrowser(page.url!)

        let answer = try await door.answer(state: state, within: patience)
        let given = try await form(
            places.token,
            [
                "grant_type": "authorization_code", "code": answer, "redirect_uri": back,
                "client_id": client, "code_verifier": secret,
            ])
        keep.setClient(["id": client, "token": places.token.absoluteString])
        try take(given)
    }

    public func cancelSignIn() {
        door?.close()
        door = nil
    }

    public func signOut() {
        pass = nil; sessionID = nil; greeted = false
        keep.setKey(nil)
        keep.setClient(nil)
    }

    private func token() async throws -> String {
        if let pass, pass.until > Date() { return pass.token }
        guard let key = keep.key(), let client = keep.client(), let id = client["id"],
            let place = client["token"].flatMap(URL.init), place.scheme == "https"
        else { throw Problem.signedOut }
        do {
            try take(try await form(place, ["grant_type": "refresh_token", "refresh_token": key, "client_id": id]))
        } catch Problem.refused(let why) {
            // Only a key that is no longer good asks for a new sign-in.
            guard why.hasSuffix(" 400") || why.hasSuffix(" 401") else { throw Problem.refused(why) }
            signOut()
            throw Problem.signedOut
        }
        guard let pass else { throw Problem.signedOut }
        return pass.token
    }

    private func take(_ given: [String: Any]) throws {
        guard let token = given["access_token"] as? String else { throw Problem.refused("Structured gave no key") }
        let life = (given["expires_in"] as? NSNumber)?.doubleValue ?? 3600
        pass = (token, Date().addingTimeInterval(max(30, life - 60)))
        // Each key can be used once, so the new one is kept at once.
        if let key = given["refresh_token"] as? String { keep.setKey(key) }
    }

    private func signInPlaces() async throws -> (authorize: URL, token: URL, register: URL) {
        let about = try await json(Self.about)
        guard let issuer = (about["authorization_servers"] as? [String])?.first.flatMap(URL.init),
            issuer.scheme == "https", let host = issuer.host
        else { throw Problem.refused("No sign-in page found") }
        let path = issuer.path == "/" ? "" : issuer.path
        let guesses = [
            "https://\(host)/.well-known/oauth-authorization-server\(path)",
            "https://\(host)\(path)/.well-known/oauth-authorization-server",
            "https://\(host)\(path)/.well-known/openid-configuration",
        ]
        for guess in guesses {
            let found: [String: Any]
            do { found = try await json(URL(string: guess)!) } catch Problem.refused { continue }
            func place(_ name: String) -> URL? {
                (found[name] as? String).flatMap(URL.init).flatMap { $0.scheme == "https" ? $0 : nil }
            }
            if let authorize = place("authorization_endpoint"), let token = place("token_endpoint"),
                let register = place("registration_endpoint")
            {
                return (authorize, token, register)
            }
        }
        throw Problem.refused("No sign-in page found")
    }

    // MARK: - Requests

    private func form(_ url: URL, _ fields: [String: String]) async throws -> [String: Any] {
        var plain = CharacterSet.alphanumerics
        plain.insert(charactersIn: "-._~")
        let body = fields.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: plain) ?? "")" }
            .joined(separator: "&")
        return try await json(url, body: Data(body.utf8), type: "application/x-www-form-urlencoded")
    }

    private func json(_ url: URL, body: Data? = nil, type: String? = nil) async throws -> [String: Any] {
        var request = URLRequest(url: url, timeoutInterval: 20)
        if let body {
            request.httpMethod = "POST"
            request.httpBody = body
            request.setValue(type, forHTTPHeaderField: "Content-Type")
        }
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await send(request)
        guard (200..<300).contains(response.statusCode) else { throw Problem.refused("Structured answered \(response.statusCode)") }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw Problem.refused("An answer that can't be read")
        }
        return object
    }

    private func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do { return try await fetch(request) } catch is URLError { throw Problem.offline }
    }

    private static func random() -> String {
        base64url(Data((0..<32).map { _ in UInt8.random(in: .min ... .max) }))
    }

    private static func base64url(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}

/// A door on this Mac only, open while the browser is at the sign-in page: the page
/// ends by sending the browser here with a code that works once.
final class BrowserDoor: @unchecked Sendable {
    private let queue = DispatchQueue(label: "timepass.structured.door")
    private let listener: NWListener
    private var opened: CheckedContinuation<UInt16, Error>?
    private var waiting: CheckedContinuation<String, Error>?
    private var state = ""
    private var ended: StructuredAccount.Problem?

    init() throws {
        let parameters = NWParameters.tcp
        parameters.requiredInterfaceType = .loopback
        listener = try NWListener(using: parameters)
    }

    func open() async throws -> UInt16 {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { [self] in
                if let ended { continuation.resume(throwing: ended); return }
                opened = continuation
                listener.stateUpdateHandler = { [weak self] state in
                    guard let self else { return }
                    switch state {
                    case .ready: self.opened?.resume(returning: self.listener.port?.rawValue ?? 0); self.opened = nil
                    case .failed, .cancelled: self.end(.refused("The sign-in could not start"))
                    default: break
                    }
                }
                listener.newConnectionHandler = { [weak self] in self?.meet($0) }
                listener.start(queue: queue)
            }
        }
    }

    func answer(state: String, within patience: TimeInterval) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { [self] in
                if let ended { continuation.resume(throwing: ended); return }
                self.state = state
                waiting = continuation
                queue.asyncAfter(deadline: .now() + patience) { [weak self] in self?.end(.cancelled) }
            }
        }
    }

    func close() { queue.async { self.end(.cancelled) } }

    private func end(_ problem: StructuredAccount.Problem) {
        guard ended == nil else { return }
        ended = problem
        opened?.resume(throwing: problem); opened = nil
        waiting?.resume(throwing: problem); waiting = nil
        listener.cancel()
    }

    private func meet(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] data, _, _, _ in
            guard let self else { connection.cancel(); return }
            let words = String(decoding: data ?? Data(), as: UTF8.self).components(separatedBy: " ")
            let query = words.count > 1 ? URLComponents(string: words[1]) : nil
            func value(_ name: String) -> String? { query?.queryItems?.first { $0.name == name }?.value }
            // Anything else that knocks, such as the browser asking for a page icon, is not the answer.
            guard query?.path == "/callback", !self.state.isEmpty, value("state") == self.state else {
                self.reply("404 Not Found", "Nothing here.", on: connection)
                return
            }
            if let code = value("code") {
                self.reply("200 OK", "Timepass can now add tasks to Structured. You can close this page.", on: connection)
                self.waiting?.resume(returning: code)
            } else {
                self.reply("200 OK", "Timepass was not signed in. You can close this page.", on: connection)
                self.waiting?.resume(throwing: StructuredAccount.Problem.cancelled)
            }
            self.waiting = nil
        }
    }

    private func reply(_ status: String, _ words: String, on connection: NWConnection) {
        let page = """
            <!doctype html><meta charset="utf-8"><title>Timepass</title>\
            <body style="margin:0;height:100vh;display:grid;place-items:center;background:#2f5c4c;color:#fff;font:600 20px -apple-system,sans-serif"><p>\(words)</p>
            """
        let head =
            "HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(page.utf8.count)\r\nConnection: close\r\n\r\n"
        connection.send(content: Data((head + page).utf8), completion: .contentProcessed { _ in connection.cancel() })
    }
}
