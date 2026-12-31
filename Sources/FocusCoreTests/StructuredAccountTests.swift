import FocusCore
import Foundation

/// A made-up Structured: it signs in, keeps tasks, and can be told to fail.
private final class FakeStructured: @unchecked Sendable {
    let lock = NSLock()
    var tasks: [[String: Any]] = [], key: String?, client: [String: String]?
    var keysGiven = 0, signIns = 0, created = 0, forms: [String] = [], page: URL?
    var goodToken = "", goodKey = "", offline = false, loseAnswer = false, forget = false, stream = false, deny = false
    var challenge = ""

    func reply(_ request: URLRequest, _ status: Int, _ body: Any, headers: [String: String] = [:]) -> (Data, HTTPURLResponse) {
        var data = try! JSONSerialization.data(withJSONObject: body)
        if stream, status == 200, request.url!.path == "/mcp" {
            data = Data("event: message\ndata: ".utf8) + data + Data("\n\n".utf8)
        }
        return (data, HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: headers)!)
    }

    func fetch(_ request: URLRequest) throws -> (Data, HTTPURLResponse) {
        lock.lock(); defer { lock.unlock() }
        if offline { throw URLError(.notConnectedToInternet) }
        let url = request.url!.absoluteString, body = request.httpBody ?? Data()
        let json = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:]
        switch url {
        case "https://mcp.structured.app/.well-known/oauth-protected-resource/mcp":
            return reply(request, 200, ["authorization_servers": ["https://sign.example/auth/v1"]])
        case "https://sign.example/.well-known/oauth-authorization-server/auth/v1":
            return reply(
                request, 200,
                [
                    "authorization_endpoint": "https://sign.example/authorize",
                    "token_endpoint": "https://sign.example/token", "registration_endpoint": "https://sign.example/register",
                ])
        case "https://sign.example/register":
            return reply(request, 201, ["client_id": "timepass-1"])
        case "https://sign.example/token":
            let form = String(decoding: body, as: UTF8.self)
            forms.append(form)
            if form.contains("grant_type=refresh_token"), !form.contains("refresh_token=\(goodKey)&"),
                !form.hasSuffix("refresh_token=\(goodKey)")
            {
                return reply(request, 400, ["error": "invalid_grant"])
            }
            keysGiven += 1
            goodToken = "token\(keysGiven)"; goodKey = "key\(keysGiven)"
            return reply(request, 200, ["access_token": goodToken, "refresh_token": goodKey, "expires_in": 3600])
        case "https://mcp.structured.app/mcp":
            guard request.value(forHTTPHeaderField: "Authorization") == "Bearer \(goodToken)" else { return reply(request, 401, [:]) }
            guard let id = json["id"] else { return reply(request, 202, [:]) }
            let method = json["method"] as? String, params = json["params"] as? [String: Any] ?? [:]
            if method == "initialize" {
                return reply(
                    request, 200, ["jsonrpc": "2.0", "id": id, "result": ["protocolVersion": "2025-06-18"]],
                    headers: ["Mcp-Session-Id": "s"])
            }
            if forget { forget = false; return reply(request, 404, [:]) }
            if deny {
                return reply(
                    request, 200,
                    [
                        "jsonrpc": "2.0", "id": id,
                        "result": ["isError": true, "content": [["type": "text", "text": "Unknown symbol"]]] as [String: Any],
                    ])
            }
            let given = params["arguments"] as? [String: Any] ?? [:]
            var answer: Any = ["tasks": tasks.filter { $0["day"] as? String == given["day"] as? String }]
            if params["name"] as? String == "create_task" {
                created += 1
                let task = given.merging(["id": UUID().uuidString]) { $1 }
                tasks.append(task)
                answer = ["task": task]
                if loseAnswer { loseAnswer = false; throw URLError(.timedOut) }
            }
            let text = String(decoding: try! JSONSerialization.data(withJSONObject: answer), as: UTF8.self)
            return reply(
                request, 200, ["jsonrpc": "2.0", "id": id, "result": ["content": [["type": "text", "text": text]]]] as [String: Any])
        default:
            return reply(request, 404, [:])
        }
    }

    /// The browser: reads the page's address and knocks on the door it names.
    func browse(_ url: URL, answer: String = "code=once", state: String? = nil) {
        page = url
        signIns += 1
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
        func value(_ name: String) -> String { items.first { $0.name == name }?.value ?? "" }
        let back = "\(value("redirect_uri"))?\(answer)&state=\(state ?? value("state"))"
        URLSession.shared.dataTask(with: URL(string: back)!).resume()
    }

    var keep: StructuredAccount.Keep {
        .init(key: { self.key }, setKey: { self.key = $0 }, client: { self.client }, setClient: { self.client = $0 })
    }
}

private func outcome<T>(_ work: @escaping () async throws -> T) -> Result<T, Error> {
    let done = DispatchSemaphore(value: 0)
    var result: Result<T, Error>!
    Task.detached {
        do { result = .success(try await work()) } catch { result = .failure(error) }
        done.signal()
    }
    guard done.wait(timeout: .now() + 20) == .success else { return .failure(URLError(.timedOut)) }
    return result
}

private func problem<T>(_ result: Result<T, Error>) -> StructuredAccount.Problem? {
    if case .failure(let error) = result { return error as? StructuredAccount.Problem }
    return nil
}

func runStructuredAccountTests() {
    print("\n-- adding tasks to Structured --")
    let task: [String: Any] = [
        "id": "local-1", "name": " Cut the reel intro ", "date": "2026-12-23", "start": 1110, "duration": 45,
        "color": "#4a9fa9", "source": "local", "readOnly": false, "repeat": "none",
    ]

    let sent = SentTasks.arguments(for: task) ?? [:]
    equal(sent["title"] as? String, "Cut the reel intro", "the name goes without spaces around it")
    equal(sent["start_time"] as? Double, 18.5, "6:30pm is 18.5 hours")
    equal(sent["duration"] as? Int, 45, "the length goes in minutes")
    check(sent["timezone"] == nil && sent["symbol"] as? String == "checklist", "no time zone, and an icon Structured knows")
    check(
        SentTasks.arguments(for: ["name": "  ", "date": "2026-12-23", "start": 1, "duration": 5]) == nil,
        "a task without a name is not sent")

    let waiting = SentTasks.waiting(task, structuredID: "ABCDEF00-0000-4000-8000-000000000001")
    equal(waiting["id"] as? String, "structured:abcdef00-0000-4000-8000-000000000001", "a waiting task has the id its twin will have")
    equal(waiting["readOnly"] as? Bool, true, "and can only be changed in Structured")
    let twin: [String: Any] = ["structuredID": "abcdef00-0000-4000-8000-000000000001"]
    equal(SentTasks.stillWaiting([waiting], structured: [], today: "2026-12-23").count, 1, "it shows until its twin is here")
    equal(SentTasks.stillWaiting([waiting], structured: [twin], today: "2026-12-23").count, 0, "and never beside it")
    equal(SentTasks.stillWaiting([waiting], structured: [], today: "2026-12-24").count, 0, "one deleted in Structured is gone the next day")

    let fake = FakeStructured()
    let account = StructuredAccount(keep: fake.keep, fetch: fake.fetch, patience: 5) { fake.browse($0) }
    equal(problem(outcome { try await account.add(task, mayBeThere: false) }), .signedOut, "the first task asks for a sign-in")
    if case .failure(let error) = outcome({ try await account.signIn() }) { check(false, "signing in works: \(error)") }
    equal(fake.key, "key1", "the key is kept")
    check(fake.page?.absoluteString.contains("code_challenge_method=S256") == true, "the sign-in is guarded")
    check(
        fake.forms.last?.contains("code=once") == true && fake.forms.last?.contains("code_verifier=") == true,
        "the code is traded with its proof")

    let first = try? outcome { try await account.add(task, mayBeThere: false) }.get()
    equal(first, (fake.tasks.first?["id"] as? String)?.lowercased(), "the task is in Structured, and its id comes back")
    fake.stream = true
    check(
        (try? outcome { try await account.add(task, mayBeThere: true) }.get()) == first && fake.created == 1,
        "a second try finds it there and makes no double")

    let other = task.merging(["name": "Other", "start": 600]) { $1 }
    fake.forget = true
    check((try? outcome { try await account.add(other, mayBeThere: false) }.get()) != nil, "a forgotten conversation is started again")
    fake.loseAnswer = true
    let lost = task.merging(["name": "Lost answer", "start": 700]) { $1 }
    equal(problem(outcome { try await account.add(lost, mayBeThere: false) }), .offline, "a lost answer counts as no internet")
    let before = fake.created
    check(
        (try? outcome { try await account.add(lost, mayBeThere: true) }.get()) != nil && fake.created == before,
        "and trying again makes no double")
    fake.deny = true
    equal(
        problem(outcome { try await account.add(other, mayBeThere: false) }), .refused("Unknown symbol"), "Structured's own no is passed on"
    )
    fake.deny = false
    fake.offline = true
    equal(problem(outcome { try await account.add(other, mayBeThere: false) }), .offline, "without internet nothing is lost")
    equal(fake.key != nil, true, "and the sign-in stays")
    fake.offline = false

    let later = StructuredAccount(keep: fake.keep, fetch: fake.fetch, patience: 5) { fake.browse($0) }
    check((try? outcome { try await later.add(other, mayBeThere: true) }.get()) != nil, "after a restart no new sign-in is needed")
    equal(fake.key, fake.goodKey, "each new key replaces the used one")
    fake.goodKey = "changed"; fake.goodToken = "changed"
    equal(problem(outcome { try await later.add(other, mayBeThere: true) }), .signedOut, "a key that is no longer good asks for a sign-in")
    equal(fake.key, nil, "and is thrown away")

    let refused = StructuredAccount(keep: fake.keep, fetch: fake.fetch, patience: 5) { fake.browse($0, answer: "error=access_denied") }
    equal(problem(outcome { try await refused.signIn() }), .cancelled, "saying no in the browser ends the sign-in")
    let stranger = StructuredAccount(keep: fake.keep, fetch: fake.fetch, patience: 1) { fake.browse($0, state: "wrong") }
    equal(problem(outcome { try await stranger.signIn() }), .cancelled, "an answer to another question is not taken")
    let patient = StructuredAccount(keep: fake.keep, fetch: fake.fetch, patience: 60) { _ in }
    let stop = Task.detached {
        try await Task.sleep(nanoseconds: 700_000_000); await patient.cancelSignIn()
    }
    equal(problem(outcome { try await patient.signIn() }), .cancelled, "Not now stops the wait")
    _ = stop
    equal(fake.key, nil, "none of these leaves a key")
}
