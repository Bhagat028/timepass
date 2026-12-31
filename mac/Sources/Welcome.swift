import AppKit
import FocusCore
import WebKit

/// The first run, in a window of its own: what the app is, what it asks the Mac for and
/// why, and a first task. `welcome.html` draws it; this only carries messages.
final class WelcomeWindowController: NSObject, WKScriptMessageHandler, NSWindowDelegate {
    private let stateJSON: () -> String
    private let onMessage: ([String: Any]) -> Void
    private var window: NSWindow?
    private var webView: WKWebView?

    init(stateJSON: @escaping () -> String, onMessage: @escaping ([String: Any]) -> Void) {
        self.stateJSON = stateJSON
        self.onMessage = onMessage
    }

    var isOpen: Bool { window?.isVisible == true }

    func show() {
        if window == nil { build() }
        NSApp.activate(ignoringOtherApps: true)
        window?.center()
        window?.makeKeyAndOrderFront(nil)
    }

    func close() {
        window?.orderOut(nil)
        // Built again next time, so it starts at its first step.
        window = nil
        webView = nil
    }

    /// Hands the page what is allowed now. `answered` names the row whose question
    /// just ended, whatever the answer, so the page can stop showing it as waiting.
    func push(answered: String? = nil) {
        let row =
            answered.flatMap { try? JSONSerialization.data(withJSONObject: [$0]) }
            .map { String(decoding: $0, as: UTF8.self) } ?? "[]"
        webView?.evaluateJavaScript("window.__tpWelcome && window.__tpWelcome(\(stateJSON()), \(row)[0])")
    }

    /// Back from System Settings, or from the Mac's own question: show what holds now.
    func windowDidBecomeKey(_ notification: Notification) { push() }

    private func build() {
        let config = WKWebViewConfiguration()
        config.userContentController.add(self, name: "welcome")
        config.setURLSchemeHandler(AppIcons(), forURLScheme: AppIcons.scheme)
        let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 880, height: 740), configuration: config)
        let frame = NSWindow(contentRect: view.frame, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        frame.title = "Welcome to Timepass"
        frame.isReleasedWhenClosed = false
        frame.contentView = view
        frame.delegate = self
        window = frame
        webView = view
        guard let url = Bundle.main.url(forResource: "welcome", withExtension: "html") else {
            NSLog("TimepassPanel: welcome.html missing from bundle")
            return
        }
        view.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        if let body = message.body as? [String: Any] { onMessage(body) }
    }

    /// Closed with its red button: the same as "Not now".
    func windowWillClose(_ notification: Notification) {
        onMessage(["action": "done"])
    }
}

extension AppDelegate {
    private static let welcomedKey = "welcomed"
    private static let planners: [(id: String, name: String, app: String)] = [
        ("structured", "Structured", "com.leomehlig.today"), ("calendar", "Calendar", "com.apple.iCal"),
        ("reminders", "Reminders", "com.apple.reminders"), ("todoist", "Todoist", "com.todoist.mac.Todoist"),
    ]

    private func installed(_ bundleID: String) -> Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil
    }

    /// The browsers on this Mac and the planners, each with whether the app may read it:
    /// "on", "off" or "denied".
    var welcomeState: [String: Any] {
        let browsers = BrowserTarget.all.filter { installed($0.bundleID) }.map { target -> [String: Any] in
            let allowed = siteReader.allowed(target.bundleID)
            return [
                "id": target.bundleID, "app": target.bundleID, "name": target.appName,
                "state": allowed == true ? "on" : allowed == false ? "denied" : "off",
            ]
        }
        let planners = Self.planners.compactMap { planner -> [String: Any]? in
            var row: [String: Any] = ["id": planner.id, "name": planner.name, "app": planner.app]
            if let source = PlanSource(rawValue: planner.id) {
                let on = outsidePlans.isOn(source)
                row["state"] = on ? "on" : source != .todoist && outsidePlans.access(to: source) == .denied ? "denied" : "off"
                if on { row["note"] = outsidePlans.status(of: source) }
            } else {
                // Without the app there is nothing of Structured's to read.
                guard installed(planner.app) else { return nil }
                row["state"] = structuredSync.isConnected ? "on" : "off"
                if structuredSync.isConnected { row["note"] = structuredSync.statusDescription }
            }
            return row
        }
        // Someone who has been through it once is back for the permissions, not the hello.
        return [
            "browsers": browsers, "planners": planners,
            "returning": UserDefaults.standard.bool(forKey: Self.welcomedKey),
        ]
    }

    var welcomeStateJSON: String {
        (try? JSONSerialization.data(withJSONObject: welcomeState)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }

    /// Shown once, to someone new. Whoever has days saved already knows the app.
    func showWelcomeIfNew() {
        guard !UserDefaults.standard.bool(forKey: Self.welcomedKey) else { return }
        let days = BlockStore.defaultDirectory.appendingPathComponent("activity")
        let known = !((try? FileManager.default.contentsOfDirectory(atPath: days.path)) ?? []).isEmpty || !localPlannerTasks.isEmpty
        if known { UserDefaults.standard.set(true, forKey: Self.welcomedKey) } else { welcomeWindow.show() }
    }

    @objc func showWelcome() { welcomeWindow.show() }

    func handleWelcome(_ body: [String: Any]) {
        let id = body["id"] as? String ?? ""
        switch body["action"] as? String {
        case "ready":
            welcomeWindow.push()
        case "browser":
            guard BrowserTarget.all.contains(where: { $0.bundleID == id }) else { return }
            let ask = { [weak self] in
                guard let self else { return }
                self.siteReader.ask(id) { self.welcomeWindow.push(answered: id) }
            }
            // The Mac can only ask about a browser that is running.
            guard NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty,
                let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
            else {
                ask()
                return
            }
            let quietly = NSWorkspace.OpenConfiguration()
            quietly.activates = false
            quietly.hides = true
            NSWorkspace.shared.openApplication(at: url, configuration: quietly) { _, _ in
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { ask() }
            }
        case "planner":
            if let source = PlanSource(rawValue: id), source != .todoist {
                outsidePlans.turn(source, on: true) { [weak self] _ in self?.welcomeWindow.push(answered: id) }
            } else if id == "todoist" {
                // Its box holds the app until it is answered, so what comes next is the answer.
                connectTodoist()
                welcomeWindow.push(answered: id)
            } else if id == "structured" {
                structuredSync.connectDataFolder()
                welcomeWindow.push(answered: id)
            }
        case "settings":
            // The Mac asks once. After a no, the switch is only in System Settings.
            let pane = id == "calendar" ? "Privacy_Calendars" : id == "reminders" ? "Privacy_Reminders" : "Privacy_Automation"
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
                NSWorkspace.shared.open(url)
            }
        case "task":
            let name = (body["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty {
                savePlannerTasks(localPlannerTasks + [Self.firstTask(name, minutes: body["minutes"] as? Int ?? 25, now: Date())])
            }
            finishWelcome()
        case "done":
            finishWelcome()
        default:
            break
        }
    }

    /// A task that starts now, as the panel's own form would make it.
    static func firstTask(_ name: String, minutes: Int, now: Date, calendar: Calendar = .current) -> [String: Any] {
        let clock = calendar.dateComponents([.hour, .minute, .weekday], from: now)
        let start = (clock.hour ?? 0) * 60 + (clock.minute ?? 0)
        return [
            "id": "first-\(Int(now.timeIntervalSince1970))", "name": String(name.prefix(80)), "start": start,
            "duration": min(720, max(5, min(minutes, 1440 - start))), "color": 0,
            "date": ActivityTracker.dayKey(now, calendar: calendar), "weekday": (clock.weekday ?? 1) - 1,
            "repeat": "none", "lane": "major", "scheduled": true, "done": false, "source": "local",
        ]
    }

    private func finishWelcome() {
        UserDefaults.standard.set(true, forKey: Self.welcomedKey)
        guard welcomeWindow.isOpen else { return }
        welcomeWindow.close()
    }
}
