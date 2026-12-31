import AppKit
import FocusCore

/// Watches which app comes to the front. `NSWorkspace` posts this for free —
/// no permission, no polling, no lag — so app blocking keeps working even when
/// Automation access for Safari has been refused.
final class AppWatcher {
    private let onViolation: (String) -> Void
    private var block: Block?
    private var observer: NSObjectProtocol?
    private var lastAllowed: NSRunningApplication?

    init(onViolation: @escaping (String) -> Void) {
        self.onViolation = onViolation
    }

    func arm(with block: Block) {
        self.block = block
        if let front = NSWorkspace.shared.frontmostApplication { remember(front) }
        guard observer == nil else { return }
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil, queue: .main
        ) { [weak self] note in
            guard let self,
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                let bundleID = app.bundleIdentifier,
                let block = self.block
            else { return }

            if appVerdict(
                bundleID: bundleID, mode: block.mode,
                blockedBundleIDs: block.blockedApps) == .blocked
            {
                self.onViolation(bundleID)
            } else {
                self.remember(app)
            }
        }
    }

    /// Where "Back to work" goes: the last app in front that the block allows.
    var workApp: NSRunningApplication? {
        guard let lastAllowed, !lastAllowed.isTerminated, isAllowed(lastAllowed) else { return nil }
        return lastAllowed
    }

    private func remember(_ app: NSRunningApplication) {
        // This app comes forward to show the cover, which is not work.
        guard app.bundleIdentifier != Bundle.main.bundleIdentifier, isAllowed(app) else { return }
        lastAllowed = app
    }

    private func isAllowed(_ app: NSRunningApplication) -> Bool {
        guard let block, let bundleID = app.bundleIdentifier else { return false }
        return appVerdict(
            bundleID: bundleID, mode: block.mode,
            blockedBundleIDs: block.blockedApps) == .allowed
    }

    func disarm() {
        block = nil
        lastAllowed = nil
        if let observer {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            self.observer = nil
        }
    }

    deinit { disarm() }
}
