import AppKit
import FocusCore

/// Reads each browser's front tab on a timer and rewrites it when it breaks the
/// block.
///
/// Polling rather than intercepting is the price of not being a browser
/// extension — a blocked page is briefly visible before it flips. That trade is
/// deliberate: a real extension would require Xcode, which this project avoids.
///
/// One timer drives every browser rather than one each. Fewer timers, one place
/// that has to remember `.common` run-loop mode, and one place that skips the
/// browsers which are not running.
final class BrowserWatchers {
    private let targets: [BrowserTarget]
    private let onPermissionDenied: ([BrowserTarget]) -> Void
    private var watchers: [BrowserWatcher]
    private var timer: Timer?
    private var block: Block?
    private var blockPageURL: URL?
    private var blockName = "Focus"
    private var endsAt = Date()
    /// Supplied by the app so the redirect can carry the session's banked focus at
    /// the moment the tab actually flips — which is, by definition, a moment the
    /// user was at the Mac. A guardrail has no session and returns nil.
    var currentSession: (() -> Session?)?
    /// Denials seen since the last `arm`, reported together. Refusing all three
    /// browsers should not stack three modal alerts on top of each other.
    private var deniedThisCycle: [BrowserTarget] = []
    private var reportedThisCycle = false

    init(
        targets: [BrowserTarget] = BrowserTarget.all,
        onPermissionDenied: @escaping ([BrowserTarget]) -> Void
    ) {
        self.targets = targets
        self.onPermissionDenied = onPermissionDenied
        self.watchers = targets.map(BrowserWatcher.init)
    }

    func arm(with block: Block, blockPageURL: URL, blockName: String, endsAt: Date) {
        self.block = block
        self.blockPageURL = blockPageURL
        self.blockName = blockName
        self.endsAt = endsAt

        // A fresh cycle forgets old refusals. Automation may well have been
        // granted since, and if it has not, the next refusal is worth saying again
        // — a watcher that looks armed and silently blocks nothing is this
        // feature's worst failure.
        deniedThisCycle = []
        reportedThisCycle = false
        watchers.forEach { $0.rearm() }

        timer?.invalidate()
        // .common, not the .default mode Timer.scheduledTimer installs: a
        // .default-mode timer stops dead while a menu is tracking, while the panel
        // is being dragged, and inside runModal — each of them a window in which
        // blocking would silently stop. No tolerance: the delay before a blocked
        // page flips is already the weak point here.
        let poller = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in self?.poll() }
        poller.tolerance = 0
        RunLoop.main.add(poller, forMode: .common)
        timer = poller
    }

    func disarm() {
        timer?.invalidate()
        timer = nil
        block = nil
        blockPageURL = nil
    }

    /// Props ride along in the query string: a file:// redirect can't inject a
    /// user script the way the overlay's own WKWebView can.
    ///
    /// Built per redirect rather than once at arm time, so the numbers are the
    /// ones at the instant the tab flips. Matches this file's existing habit of
    /// rebuilding the write script each call for the same reason.
    private func redirectURL(now: Date) -> URL? {
        guard let page = blockPageURL else { return nil }
        var components = URLComponents(url: page, resolvingAgainstBaseURL: false)
        var items = [
            URLQueryItem(name: "name", value: blockName),
            URLQueryItem(name: "ends", value: String(ms(endsAt))),
        ]
        if let session = currentSession?() {
            items += [
                URLQueryItem(name: "started", value: String(ms(session.startedAt))),
                URLQueryItem(name: "active", value: String(Int(session.activeSeconds * 1000))),
                URLQueryItem(name: "asof", value: String(ms(now))),
                URLQueryItem(
                    name: "total",
                    value: String(
                        Int(session.endsAt.timeIntervalSince(session.startedAt) * 1000))),
            ]
        }
        components?.queryItems = items
        return components?.url ?? page
    }

    private func ms(_ date: Date) -> Int { Int(date.timeIntervalSince1970 * 1000) }

    private func poll() {
        guard let block, let redirectURL = redirectURL(now: Date()) else { return }
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))

        for watcher in watchers {
            // A browser that is not running is the normal case, not an error, and
            // checking first is what stops us launching one just by asking. It
            // also covers "not installed" for free — an absent browser never runs.
            guard running.contains(watcher.target.bundleID) else { continue }
            switch watcher.check(block: block, redirectingTo: redirectURL) {
            case .fine:
                continue
            case .permissionDenied:
                if !deniedThisCycle.contains(watcher.target) {
                    deniedThisCycle.append(watcher.target)
                }
            }
        }

        // Automation is granted per application, so one refusal says nothing about
        // the others — the rest keep working and keep being polled.
        if !deniedThisCycle.isEmpty, !reportedThisCycle {
            reportedThisCycle = true
            onPermissionDenied(deniedThisCycle)
        }
    }
}

/// One browser. Owns its own compiled read script and its own refusal latch,
/// which is what makes per-browser Automation permission fall out for free.
private final class BrowserWatcher {
    enum Outcome { case fine, permissionDenied }

    /// errAEEventNotPermitted — the user refused Automation access.
    private static let notPermitted = -1743

    let target: BrowserTarget
    private let readScript: NSAppleScript?
    /// Set on refusal so this browser stops being scripted for the rest of the
    /// cycle. Cleared only by `rearm()` — never by the poll loop, or a refused
    /// browser would fire a rejected AppleEvent every second forever.
    private var denied = false

    init(target: BrowserTarget) {
        self.target = target
        self.readScript = NSAppleScript(source: target.readScript)
    }

    func rearm() { denied = false }

    func check(block: Block, redirectingTo url: URL) -> Outcome {
        guard !denied else { return .fine }
        guard let current = readFrontTabURL() else {
            return denied ? .permissionDenied : .fine
        }
        // An empty string means no window — siteVerdict treats it as exempt, but
        // returning early saves the work.
        guard !current.isEmpty else { return .fine }

        if siteVerdict(urlString: current, mode: block.mode, patterns: block.sites) == .blocked {
            setFrontTabURL(url.absoluteString)
        }
        return denied ? .permissionDenied : .fine
    }

    private func readFrontTabURL() -> String? {
        var error: NSDictionary?
        let result = readScript?.executeAndReturnError(&error)
        if let error { handle(error); return nil }
        return result?.stringValue
    }

    private func setFrontTabURL(_ urlString: String) {
        // Rebuilt each time because the target URL is interpolated in.
        let script = NSAppleScript(source: target.writeScript(for: urlString))
        var error: NSDictionary?
        script?.executeAndReturnError(&error)
        if let error { handle(error) }
    }

    /// Only a refusal latches. Every other AppleScript error — a window closing
    /// mid-poll, a browser quitting between the running check and the event — is
    /// transient and recovers on the next tick.
    private func handle(_ error: NSDictionary) {
        let code = (error[NSAppleScript.errorNumber] as? Int) ?? 0
        guard code == Self.notPermitted else { return }
        denied = true
    }
}
