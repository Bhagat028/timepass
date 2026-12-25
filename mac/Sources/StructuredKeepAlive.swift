import AppKit

/// Structured pulls iCloud changes onto this Mac only while it is running, and
/// its local store is what Timepass reads. With one display the planner gets
/// closed once the day is planned, so the panel drifted out of date until
/// Structured was opened again. This keeps Structured running, hidden, so the
/// panel stays current without its window taking up the screen.
final class StructuredKeepAlive {
    private static let bundleID = "com.leomehlig.today"
    /// Long enough that a quit-and-reopen by hand is not raced by our relaunch.
    private static let relaunchDelay: TimeInterval = 5

    private var terminateObserver: NSObjectProtocol?
    private var powerOffObserver: NSObjectProtocol?
    private var pendingRelaunch: DispatchWorkItem?
    private var shuttingDown = false

    var isEnabled = false {
        didSet {
            guard isEnabled != oldValue else { return }
            isEnabled ? start() : stop()
        }
    }

    deinit { stop() }

    private func start() {
        let center = NSWorkspace.shared.notificationCenter
        terminateObserver = center.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard app?.bundleIdentifier == Self.bundleID else { return }
            self?.scheduleRelaunch()
        }
        // Relaunching during logout or shutdown would hold the session open.
        powerOffObserver = center.addObserver(
            forName: NSWorkspace.willPowerOffNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.shuttingDown = true
            self?.pendingRelaunch?.cancel()
        }
        launchIfNeeded()
    }

    private func stop() {
        pendingRelaunch?.cancel()
        pendingRelaunch = nil
        let center = NSWorkspace.shared.notificationCenter
        if let terminateObserver { center.removeObserver(terminateObserver) }
        if let powerOffObserver { center.removeObserver(powerOffObserver) }
        terminateObserver = nil
        powerOffObserver = nil
    }

    private func scheduleRelaunch() {
        pendingRelaunch?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.launchIfNeeded() }
        pendingRelaunch = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.relaunchDelay, execute: work)
    }

    private func launchIfNeeded() {
        guard isEnabled, !shuttingDown,
              NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).isEmpty,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleID)
        else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.hides = true
        configuration.addsToRecentItems = false
        NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }
}
