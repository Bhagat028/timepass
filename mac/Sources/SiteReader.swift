import AppKit
import FocusCore
import IOKit.pwr_mgt

/// Asks the front browser which website is showing, for time tracking.
///
/// Separate from BrowserWatcher, which exists to rewrite tabs and may alert when
/// refused. This one only reads, and must never nag: a refusal simply means the
/// browser is counted as one app.
final class SiteReader {
    private var scripts: [String: NSAppleScript] = [:]
    /// Asked this launch. macOS shows its question once; asking again would only
    /// repeat the refusal.
    private var asked: Set<String> = []

    private static func permission(for bundleID: String, ask: Bool) -> OSStatus {
        let target = NSAppleEventDescriptor(bundleIdentifier: bundleID)
        guard let address = target.aeDesc else { return OSStatus(procNotFound) }
        return AEDeterminePermissionToAutomateTarget(address, typeWildCard, typeWildCard, ask)
    }

    /// `nil` for "not a browser", "not allowed", or "no website showing"; empty
    /// for an incognito window.
    func currentURL(bundleID: String) -> String? {
        guard let target = BrowserTarget.all.first(where: { $0.bundleID == bundleID }) else { return nil }
        guard Self.permission(for: bundleID, ask: false) == noErr else {
            if !asked.contains(bundleID) { ask(bundleID) }
            return nil
        }
        return run(target.trackScript)
    }

    /// Only after `currentURL` has answered, so permission is already settled.
    func currentTitle(bundleID: String) -> String? {
        guard let target = BrowserTarget.all.first(where: { $0.bundleID == bundleID }) else { return nil }
        return run(target.titleScript)
    }

    // MARK: - A video on any screen

    /// The video playing in view, if a browser shows one. `isInFront` when it is the
    /// page being used, rather than one in another window or on another screen.
    func videoInView(frontBundleID: String) -> (page: BrowserPage, bundleID: String, isInFront: Bool)? {
        for target in Self.browsersPlayingVideo() {
            guard Self.permission(for: target.bundleID, ask: false) == noErr else {
                if !asked.contains(target.bundleID) { ask(target.bundleID) }
                continue
            }
            guard let answer = run(target.windowsScript) else { continue }
            let windows = BrowserPage.windows(answer), floats = Self.showsMiniPlayer(target.bundleID)
            // Only Safari: in the others a window without a site can be a private one.
            let nameless = target.bundleID == BrowserTarget.safari.bundleID && windows.count == 1 && windows[0] == nil
            let tabs = floats || nameless ? BrowserPage.windows(run(target.tabsScript) ?? "") : []
            guard let (page, window) = BrowserPage.video(in: windows, floating: floats ? tabs : nil, tabs: tabs) else { continue }
            return (page, target.bundleID, window == 0 && target.bundleID == frontBundleID)
        }
        return nil
    }

    /// Whether a video floats above the windows. Safari hands its mini player to macOS;
    /// the others draw their own. Owner, level and size of a window need no permission.
    private static func showsMiniPlayer(_ bundleID: String) -> Bool {
        let owner = bundleID == BrowserTarget.safari.bundleID ? "com.apple.PIPAgent" : bundleID
        let pids = Set(NSRunningApplication.runningApplications(withBundleIdentifier: owner).map(\.processIdentifier))
        guard !pids.isEmpty,
            let windows = CGWindowListCopyWindowInfo(
                [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return false }
        return windows.contains {
            guard let pid = $0[kCGWindowOwnerPID as String] as? pid_t, pids.contains(pid),
                let level = $0[kCGWindowLayer as String] as? Int, level > 0,
                let size = $0[kCGWindowBounds as String] as? [String: Double]
            else { return false }
            // Menus and tips float too, but are not this large in both directions.
            return size["Width", default: 0] >= 150 && size["Height", default: 0] >= 80
        }
    }

    /// Read from the notes apps leave with macOS to keep the screen on, the list
    /// `pmset -g assertions` prints. It needs no permission.
    private static func browsersPlayingVideo() -> [BrowserTarget] {
        var found: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&found) == kIOReturnSuccess,
            let byProcess = found?.takeRetainedValue() as? [NSNumber: [[String: Any]]]
        else { return [] }
        let displayTypes = [kIOPMAssertionTypePreventUserIdleDisplaySleep, kIOPMAssertionTypeNoDisplaySleep]
        return BrowserTarget.all.filter { target in
            byProcess.contains { pid, notes in
                notes.contains {
                    displayTypes.contains($0[kIOPMAssertionTypeKey] as? String ?? "")
                        && ($0[kIOPMAssertionNameKey] as? String ?? "").contains(target.videoNote)
                } && NSRunningApplication(processIdentifier: pid.int32Value)?.bundleIdentifier == target.bundleID
            }
        }
    }

    private func run(_ source: String) -> String? {
        // A browser that has hung must not freeze the panel with it.
        let script = scripts[source] ?? NSAppleScript(source: "with timeout of 2 seconds\n\(source)\nend timeout")
        scripts[source] = script
        var error: NSDictionary?
        return script?.executeAndReturnError(&error).stringValue
    }

    /// Off the main thread: the call does not return until the question is answered.
    func ask(_ bundleID: String) {
        asked.insert(bundleID)
        DispatchQueue.global(qos: .userInitiated).async {
            _ = Self.permission(for: bundleID, ask: true)
        }
    }

    private var localNames: [Int: String] = [:]

    /// The host, or for something served from this Mac the app serving it:
    /// "T3 Code" means something where "localhost:3773" does not.
    func displayName(site key: String) -> String {
        let host = String(key.dropFirst(5))
        guard let port = ActivityDay.localPort(key) else { return host }
        if let known = localNames[port] { return known }
        let name = Self.appListening(on: port) ?? host
        localNames[port] = name
        return name
    }

    private static func appListening(on port: Int) -> String? {
        let lsof = Process(), out = Pipe()
        lsof.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        lsof.arguments = ["-nP", "-iTCP:\(port)", "-sTCP:LISTEN", "-Fp"]
        lsof.standardOutput = out
        lsof.standardError = FileHandle.nullDevice
        guard (try? lsof.run()) != nil else { return nil }
        let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        lsof.waitUntilExit()
        let pids = text.split(separator: "\n").filter { $0.hasPrefix("p") }.compactMap { pid_t($0.dropFirst()) }
        return pids.lazy.compactMap(appName(owning:)).first
    }

    /// Servers usually run as a helper inside the app, so the process itself has
    /// no name worth showing; the outermost `.app` on its path does.
    private static func appName(owning pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4096)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        let path = String(cString: buffer)
        guard let end = path.range(of: ".app/") else { return nil }
        return URL(fileURLWithPath: String(path[..<end.lowerBound])).lastPathComponent
    }

    /// Whether a browser's websites can be read: nil while the Mac has not asked yet,
    /// which it can only do while the browser runs.
    func allowed(_ bundleID: String) -> Bool? {
        switch Self.permission(for: bundleID, ask: false) {
        case noErr: return true
        case OSStatus(errAEEventNotPermitted): return false
        default: return nil
        }
    }

    /// Asks now, and says when the question has been answered.
    func ask(_ bundleID: String, then: @escaping () -> Void) {
        asked.insert(bundleID)
        DispatchQueue.global(qos: .userInitiated).async {
            _ = Self.permission(for: bundleID, ask: true)
            DispatchQueue.main.async(execute: then)
        }
    }

    func wasRefused(_ target: BrowserTarget) -> Bool {
        Self.permission(for: target.bundleID, ask: false) == OSStatus(errAEEventNotPermitted)
    }

    /// Running browsers whose websites cannot be seen yet.
    var blind: [BrowserTarget] {
        BrowserTarget.all.filter {
            !NSRunningApplication.runningApplications(withBundleIdentifier: $0.bundleID).isEmpty
                && Self.permission(for: $0.bundleID, ask: false) != noErr
        }
    }
}
