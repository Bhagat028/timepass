import Foundation

/// The app's keys, in the login keychain.
///
/// Goes through `/usr/bin/security` rather than SecItem: this app is ad-hoc
/// signed, so the keychain would see each build as a stranger and ask again.
enum Secrets {
    private static let service = "TimepassPanel OpenRouter"

    static func openRouterKey() -> String? {
        let key = run(["find-generic-password", "-s", service, "-a", "openrouter", "-w"])?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return key?.isEmpty == false ? key : nil
    }

    /// Only characters a key can contain, because this becomes a command line.
    static func saveOpenRouterKey(_ key: String) -> Bool {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        guard !key.isEmpty, key.unicodeScalars.allSatisfy(allowed.contains) else { return false }
        // Through stdin: arguments are visible to every process on the Mac.
        _ = run(["-i"], input: "add-generic-password -U -s \"\(service)\" -a openrouter -w \(key)\n")
        return openRouterKey() == key
    }

    // MARK: - Structured

    private static let structured = "TimepassPanel Structured"

    static func structuredKey() -> String? {
        let key = run(["find-generic-password", "-s", structured, "-a", "structured", "-w"])?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return key?.isEmpty == false ? key : nil
    }

    static func saveStructuredKey(_ key: String?) {
        guard let key else {
            _ = run(["delete-generic-password", "-s", structured, "-a", "structured"])
            return
        }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_.~+/="))
        // The tool reads lines of at most 4096 characters.
        guard !key.isEmpty, key.count < 3500, key.unicodeScalars.allSatisfy(allowed.contains) else { return }
        _ = run(["-i"], input: "add-generic-password -U -s \"\(structured)\" -a structured -w \(key)\n")
    }

    // MARK: - Todoist

    private static let todoist = "TimepassPanel Todoist"

    static func todoistToken() -> String? {
        let key = run(["find-generic-password", "-s", todoist, "-a", "todoist", "-w"])?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return key?.isEmpty == false ? key : nil
    }

    /// Nil takes the token away. False when it is not one, or was not kept.
    @discardableResult
    static func saveTodoistToken(_ token: String?) -> Bool {
        guard let token else {
            _ = run(["delete-generic-password", "-s", todoist, "-a", "todoist"])
            return true
        }
        // Only letters and digits, because this becomes a command line.
        guard !token.isEmpty, token.count < 200, token.unicodeScalars.allSatisfy(CharacterSet.alphanumerics.contains) else { return false }
        _ = run(["-i"], input: "add-generic-password -U -s \"\(todoist)\" -a todoist -w \(token)\n")
        return todoistToken() == token
    }

    private static func run(_ arguments: [String], input: String? = nil) -> String? {
        let task = Process(), out = Pipe(), stdin = Pipe()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        task.arguments = arguments
        task.standardOutput = out
        task.standardError = FileHandle.nullDevice
        task.standardInput = stdin
        guard (try? task.run()) != nil else { return nil }
        if let input { stdin.fileHandleForWriting.write(Data(input.utf8)) }
        try? stdin.fileHandleForWriting.close()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        return task.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil
    }
}
