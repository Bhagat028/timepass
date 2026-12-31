import AppKit
import FocusCore

/// "Add to Structured" in the widget. The widget first keeps the task here, as any
/// other; it leaves this list only once Structured has said that it has it.
extension AppDelegate {
    private static let waitingKey = "structuredWaitingTasks"
    private static let clientKey = "structuredClient"
    /// Tasks that were sent and may or may not have arrived, oldest first.
    private static let unsentKey = "structuredUnsentTasks"

    var structuredClient: [String: String]? {
        UserDefaults.standard.dictionary(forKey: Self.clientKey) as? [String: String]
    }

    func makeStructuredAccount() -> StructuredAccount {
        StructuredAccount(
            keep: .init(
                key: Secrets.structuredKey, setKey: Secrets.saveStructuredKey,
                client: { UserDefaults.standard.dictionary(forKey: Self.clientKey) as? [String: String] },
                setClient: { UserDefaults.standard.set($0, forKey: Self.clientKey) }
            )
        ) { page in DispatchQueue.main.async { NSWorkspace.shared.open(page) } }
    }

    /// Tasks Structured has, until this Mac's copy of Structured shows them too.
    var waitingTasks: [[String: Any]] {
        guard let data = UserDefaults.standard.data(forKey: Self.waitingKey) else { return [] }
        return (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] ?? []
    }

    private func saveWaitingTasks(_ tasks: [[String: Any]]) {
        UserDefaults.standard.set(try? JSONSerialization.data(withJSONObject: tasks), forKey: Self.waitingKey)
    }

    func settleSentTasks() {
        let waiting = waitingTasks
        let still = SentTasks.stillWaiting(waiting, structured: structuredTasks, today: ActivityTracker.dayKey(Date()))
        if still.count != waiting.count { saveWaitingTasks(still) }
    }

    /// For the page as it loads: the task that still has to go to Structured.
    var unsentTaskJSON: String {
        // The page can load anew while a task is on its way.
        if let id = sendQueue.first { return json(["state": "sending", "id": id]) }
        return unsent.last.map { json(["state": "failed", "id": $0, "why": "other"]) } ?? "null"
    }

    /// Without the ones deleted or ticked off here since: those need no sending.
    private var unsent: [String] {
        let open = Set(localPlannerTasks.filter { $0["done"] as? Bool != true }.compactMap { $0["id"] as? String })
        return (UserDefaults.standard.stringArray(forKey: Self.unsentKey) ?? []).filter(open.contains)
    }

    private func setUnsent(_ id: String, _ isUnsent: Bool) {
        UserDefaults.standard.set(unsent.filter { $0 != id } + (isUnsent ? [id] : []), forKey: Self.unsentKey)
    }

    func handleStructuredTask(_ action: String, id: String?) {
        switch action {
        case "send":
            guard let id, !sendQueue.contains(id) else { return }
            sendQueue.append(id)
            guard sendQueue.count == 1 else { return }
            Task { @MainActor in
                while let next = self.sendQueue.first {
                    let goOn = await self.sendToStructured(next)
                    self.sendQueue.removeFirst()
                    guard !goOn else { continue }
                    // Said no to signing in once: the tasks behind it don't ask again.
                    self.sendQueue.forEach { self.setUnsent($0, true) }
                    self.sendQueue = []
                }
            }
        case "stop":
            Task { await structuredAccount.cancelSignIn() }
        case "keep":
            if let id { setUnsent(id, false) }
            if let next = unsent.last { tell("failed", next) }
        default:
            break
        }
    }

    @MainActor
    private func sendToStructured(_ id: String) async -> Bool {
        guard let task = localPlannerTasks.first(where: { $0["id"] as? String == id }) else {
            tell("gone", id)
            return true
        }
        let mayBeThere = unsent.contains(id)
        setUnsent(id, true)
        do {
            tell("sending", id)
            let structuredID: String
            do {
                structuredID = try await structuredAccount.add(task, mayBeThere: mayBeThere)
            } catch StructuredAccount.Problem.signedOut {
                tell("signin", id)
                try await structuredAccount.signIn()
                tell("sending", id)
                structuredID = try await structuredAccount.add(task, mayBeThere: mayBeThere)
            }
            setUnsent(id, false)
            // Read again: other tasks may have changed while this one was on its way.
            saveWaitingTasks(waitingTasks + [SentTasks.waiting(task, structuredID: structuredID)])
            settleSentTasks()
            sentIDs.insert(id)
            savePlannerTasks(localPlannerTasks)
            tell("sent", id, next: unsent.last)
            return true
        } catch {
            NSLog("TimepassPanel: a task did not reach Structured — \(error)")
            tell("failed", id, why: error as? StructuredAccount.Problem == .offline ? "offline" : "other")
            return error as? StructuredAccount.Problem != .cancelled
        }
    }

    @objc func signOutOfStructured() {
        Task { await structuredAccount.signOut() }
    }

    private func tell(_ state: String, _ id: String, why: String? = nil, next: String? = nil) {
        let more = ["why": why, "next": next].compactMapValues { $0 }
        callPage("__tpStructured", json: json(["state": state, "id": id].merging(more) { $1 }))
    }

    private func json(_ words: [String: String]) -> String {
        (try? JSONEncoder().encode(words)).map { String(decoding: $0, as: UTF8.self) } ?? "null"
    }
}
