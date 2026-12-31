import AppKit
import CoreGraphics
import FocusCore
import IOKit.pwr_mgt

/// Answers "is the user at this Mac right now?".
///
/// No permission is required for any of this. Reading the HID idle counter is not
/// event tapping — Input Monitoring governs intercepting events, not asking how
/// long ago the last one arrived — and the lock and sleep notifications are
/// ordinary broadcasts.
class PresenceMonitor {
    /// Seconds of no keyboard or mouse activity before focus stops accruing.
    ///
    /// Three minutes is longer than any plausible pause for thought at a keyboard,
    /// so reading a dense paragraph never stops the clock. On a three-hour window
    /// a coffee run over-credits by at most three minutes, which is under the
    /// noise of the tick interval. It is also twelve samples of the fifteen-second
    /// tick, so the signal has plenty of evidence behind it before it flips.
    static let idleThreshold = StillHere.idle

    private var screenLocked = false
    private var screensAsleep = false
    private var systemAsleep = false
    private var sessionInactive = false
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    init() {
        let distributed = DistributedNotificationCenter.default()
        // Undocumented but long-stable, and the only way to hear about the lock
        // screen. If Apple ever retires them the idle counter still carries the
        // feature — this pair only sharpens the timing.
        observe(distributed, "com.apple.screenIsLocked") { [weak self] in self?.screenLocked = true }
        observe(distributed, "com.apple.screenIsUnlocked") { [weak self] in self?.screenLocked = false }

        let workspace = NSWorkspace.shared.notificationCenter
        observe(workspace, NSWorkspace.screensDidSleepNotification.rawValue) { [weak self] in
            self?.screensAsleep = true
        }
        observe(workspace, NSWorkspace.screensDidWakeNotification.rawValue) { [weak self] in
            self?.screensAsleep = false
        }
        observe(workspace, NSWorkspace.willSleepNotification.rawValue) { [weak self] in
            self?.systemAsleep = true
        }
        observe(workspace, NSWorkspace.didWakeNotification.rawValue) { [weak self] in
            self?.systemAsleep = false
        }
        // Fast user switching: someone else is using the Mac, which is not you
        // being here.
        observe(workspace, NSWorkspace.sessionDidResignActiveNotification.rawValue) { [weak self] in
            self?.sessionInactive = true
        }
        observe(workspace, NSWorkspace.sessionDidBecomeActiveNotification.rawValue) { [weak self] in
            self?.sessionInactive = false
        }
    }

    deinit {
        for (center, token) in observers { center.removeObserver(token) }
    }

    private func observe(_ center: NotificationCenter, _ name: String, _ handler: @escaping () -> Void) {
        let token = center.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { _ in
            handler()
        }
        observers.append((center, token))
    }

    /// Seconds since the last keyboard or mouse event.
    ///
    /// `kCGAnyInputEventType` is spelled as a raw value on purpose. Its numeric
    /// value collides with `kCGEventTapDisabledByUserInput`, so the named case
    /// Swift offers here would compile, behave correctly, and read like a bug to
    /// everyone who saw it afterwards.
    var idleSeconds: TimeInterval {
        CGEventSource.secondsSinceLastEventType(
            .combinedSessionState,
            eventType: CGEventType(rawValue: ~0)!)
    }

    /// Whether something that can change a browser's tab just happened: a click, or keys
    /// that have come to rest. Scrolling, pointing and steady typing do not count, as
    /// asking a browser for its address is not free.
    var mayHaveChangedTab: Bool {
        func since(_ type: CGEventType) -> TimeInterval {
            CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: type)
        }
        return since(.leftMouseUp) < 3 || (1..<3).contains(since(.keyDown))
    }

    /// The notifications are a hard override rather than an alternative signal.
    /// They say nothing about an unlocked screen someone is sitting in front of
    /// doing nothing, so they cannot stand alone — but they catch the two cases
    /// the idle counter gets wrong. A locked Mac is unambiguous immediately
    /// instead of three minutes later, and with the lid closed the counter
    /// *freezes* rather than climbing, which would otherwise read as presence.
    var isPresent: Bool { screenIsOpen && idleSeconds < Self.idleThreshold }

    /// What the app in front does to the screen. The notes that keep a screen on and the
    /// owner and size of a window can be read without a permission.
    static func hold(by app: NSRunningApplication) -> ScreenHold {
        guard let id = app.bundleIdentifier else { return .none }
        var found: Unmanaged<CFDictionary>?, keepsScreenOn = false
        if IOPMCopyAssertionsByProcess(&found) == kIOReturnSuccess,
            let byProcess = found?.takeRetainedValue() as? [NSNumber: [[String: Any]]]
        {
            let types = [kIOPMAssertionTypePreventUserIdleDisplaySleep, kIOPMAssertionTypeNoDisplaySleep]
            keepsScreenOn = byProcess.contains { pid, notes in
                guard notes.contains(where: { types.contains($0[kIOPMAssertionTypeKey] as? String ?? "") }),
                    let owner = NSRunningApplication(processIdentifier: pid.int32Value)?.bundleIdentifier
                else { return false }
                // A helper leaves the note for some apps: com.example.app.helper.
                return owner == id || owner.hasPrefix(id + ".")
            }
        }
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let screens = NSScreen.screens.map(\.frame.size)
        let fills = windows.contains {
            guard $0[kCGWindowOwnerPID as String] as? pid_t == app.processIdentifier, $0[kCGWindowLayer as String] as? Int == 0,
                let size = $0[kCGWindowBounds as String] as? [String: Double]
            else { return false }
            return screens.contains { $0.width == size["Width"] && $0.height == size["Height"] }
        }
        return StillHere.hold(by: id, keepsScreenOn: keepsScreenOn, fillsScreen: fills)
    }

    /// Someone could be looking, whether or not they touch anything.
    var screenIsOpen: Bool { !screenLocked && !screensAsleep && !systemAsleep && !sessionInactive }
}
