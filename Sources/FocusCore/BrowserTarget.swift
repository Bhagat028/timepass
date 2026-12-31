import Foundation

/// One browser's AppleScript dialect.
///
/// Safari says `current tab of front window`; every Chromium browser says
/// `active tab of front window`. That is the entire difference, which is exactly
/// why it is dangerous — the two scripts are one word apart and a copy-paste that
/// misses it fails silently, blocking nothing.
///
/// AppleScript addresses an application by *name*, which is not its bundle
/// identifier — "Brave Browser" versus com.brave.Browser — so a descriptor has to
/// carry both. The name is also what appears in the Automation prompt and in
/// System Settings, so it is what an alert should say.
///
/// Lives in FocusCore rather than the app target purely so it can be tested;
/// NSAppleScript never enters this module.
public struct BrowserTarget: Equatable {
    public let bundleID: String
    public let appName: String
    public let readScript: String
    /// Exactly one `%@`, for the already-escaped destination URL.
    public let writeScriptTemplate: String

    public init(
        bundleID: String, appName: String, readScript: String,
        writeScriptTemplate: String
    ) {
        self.bundleID = bundleID
        self.appName = appName
        self.readScript = readScript
        self.writeScriptTemplate = writeScriptTemplate
    }

    /// Both families are built from one template each rather than four literals,
    /// so the dialect keyword cannot drift between targets.
    ///
    /// The `exists front window` guard is what stops a query launching a browser
    /// that is merely installed — belt and braces with the running-app check on
    /// the calling side.
    private static func target(bundleID: String, appName: String, tabKeyword: String)
        -> BrowserTarget
    {
        BrowserTarget(
            bundleID: bundleID,
            appName: appName,
            readScript: """
                tell application "\(appName)"
                    if not (exists front window) then return ""
                    return URL of \(tabKeyword) tab of front window
                end tell
                """,
            writeScriptTemplate: """
                tell application "\(appName)"
                    if not (exists front window) then return
                    set URL of \(tabKeyword) tab of front window to "%@"
                end tell
                """)
    }

    /// Address of the front tab, for time tracking. Empty for a Chromium
    /// incognito window, so the time counts as the browser and names no site.
    /// Safari has no way to say that a window is private.
    ///
    /// Not `readScript`: blocking has to keep working in incognito, or a private
    /// window would be the way around every rule.
    public var trackScript: String { script(safari: "URL of current", chromium: "URL of active") }

    /// Title of the front tab, with the same private-window rule as `trackScript`.
    public var titleScript: String { script(safari: "name of current", chromium: "title of active") }

    private func script(safari: String, chromium: String) -> String {
        let isSafari = bundleID == Self.safari.bundleID
        return """
            tell application "\(appName)"
                if not (exists front window) then return ""
                \(isSafari ? "" : "if mode of front window is \"incognito\" then return \"\"")
                return \(isSafari ? safari : chromium) tab of front window
            end tell
            """
    }

    public static func webkit(bundleID: String, appName: String) -> BrowserTarget {
        target(bundleID: bundleID, appName: appName, tabKeyword: "current")
    }

    public static func chromium(bundleID: String, appName: String) -> BrowserTarget {
        target(bundleID: bundleID, appName: appName, tabKeyword: "active")
    }

    public static let safari = webkit(bundleID: "com.apple.Safari", appName: "Safari")
    public static let brave = chromium(bundleID: "com.brave.Browser", appName: "Brave Browser")
    public static let chrome = chromium(bundleID: "com.google.Chrome", appName: "Google Chrome")

    /// Firefox is absent on purpose: its AppleScript support cannot read the
    /// active tab's URL at all, so there is nothing to add a descriptor for.
    public static let all: [BrowserTarget] = [.safari, .brave, .chrome]

    /// Escapes a URL for interpolation into an AppleScript string literal.
    /// Backslash first, or it would double-escape the quotes added after it.
    public static func escapeForAppleScript(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    public func writeScript(for urlString: String) -> String {
        writeScriptTemplate.replacingOccurrences(
            of: "%@", with: Self.escapeForAppleScript(urlString))
    }
}
