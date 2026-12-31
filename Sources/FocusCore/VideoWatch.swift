import Foundation

/// Tells working with a video on from watching the video.
///
/// With two screens the app in front is only where the keyboard is. Hands decide:
/// while they are busy the time belongs to the app in front and the video is noted
/// beside it; once they have rested, the time since they stopped is the video's.
/// A minute goes to one or the other, never both.
public struct VideoWatch: Equatable {
    /// How long hands rest before the video is what is being watched.
    public static let handsOff: TimeInterval = 120
    /// A video left running in an empty room stops counting after this long. Long
    /// enough for a film.
    public static let limit: TimeInterval = 3 * 3600

    private var site: String?
    private var since = Date.distantPast
    private var lastSeen = Date.distantPast

    public init() {}

    /// One look at the screens. `site` is the site whose video plays in view, if any.
    public mutating func see(_ site: String?, now: Date, idleSeconds: TimeInterval) {
        guard let site, idleSeconds < Self.limit else { return }
        // The pause between two videos is not the end of watching.
        if site != self.site || now.timeIntervalSince(lastSeen) > ActivityTracker.maxGap { since = now }
        self.site = site
        lastSeen = now
    }

    /// Since when the video has been watched, or nil while hands are busy or none plays.
    public func watchedSince(now: Date, idleSeconds: TimeInterval) -> Date? {
        guard site != nil, lastSeen == now else { return nil }
        let from = max(since, now.addingTimeInterval(-idleSeconds))
        return now.timeIntervalSince(from) >= Self.handsOff ? from : nil
    }

    /// Seconds without any sign of the user, a playing video being one.
    public func quietSeconds(now: Date, idleSeconds: TimeInterval) -> TimeInterval {
        min(idleSeconds, max(0, now.timeIntervalSince(lastSeen)))
    }
}

/// How the app in front shows that someone may be there without touching anything.
public enum ScreenHold { case none, fullScreen, awake }

/// Tells reading, a call or a course from having left.
///
/// Three minutes without a touch is away, unless the app in front keeps the screen on,
/// as calls and video players do. An app that fills the screen gets a little longer:
/// that is how people read and present, but it is also how a Mac is left behind.
public struct StillHere: Equatable {
    public static let idle: TimeInterval = 180
    public static let fullScreen: TimeInterval = 600

    /// Apps that keep the screen on because someone looks or listens. Others do it for
    /// their own work, as an AI app does with nobody in the room, and prove nothing.
    static let watched: Set<String> = Set(
        BrowserTarget.all.map(\.bundleID) + [
            "net.whatsapp.WhatsApp", "com.apple.FaceTime", "us.zoom.xos", "com.microsoft.teams2", "com.microsoft.teams",
            "com.tinyspeck.slackmacgap", "com.hnc.Discord", "ru.keepcoder.Telegram", "org.telegram.desktop",
            "org.whispersystems.signal-desktop", "com.cisco.webexmeetingsapp", "org.mozilla.firefox",
            "com.apple.TV", "com.apple.QuickTimePlayerX", "org.videolan.vlc", "com.colliderli.iina",
        ])

    /// What an app's hold on the screen is worth.
    public static func hold(by bundleID: String, keepsScreenOn: Bool, fillsScreen: Bool) -> ScreenHold {
        if keepsScreenOn, watched.contains(bundleID) { return .awake }
        return keepsScreenOn || fillsScreen ? .fullScreen : .none
    }

    private var lastAwake = Date.distantPast

    public init() {}

    /// One look at the app in front. True while the time is still the user's.
    public mutating func see(_ hold: ScreenHold, now: Date, idleSeconds: TimeInterval) -> Bool {
        if hold == .awake, idleSeconds < VideoWatch.limit { lastAwake = now }
        return idleSeconds < Self.patience(hold)
    }

    public static func patience(_ hold: ScreenHold) -> TimeInterval {
        switch hold {
        case .none: return idle
        case .fullScreen: return fullScreen
        case .awake: return VideoWatch.limit
        }
    }

    /// Seconds without any sign of the user. An app keeping the screen on is a sign, a
    /// full screen is not: who never came back was away since the last touch.
    public func quietSeconds(now: Date, idleSeconds: TimeInterval) -> TimeInterval {
        min(idleSeconds, max(0, now.timeIntervalSince(lastAwake)))
    }
}

/// The page a browser window shows.
public struct BrowserPage: Equatable {
    public let site: String
    public let title: String

    public init(site: String, title: String) { self.site = site; self.title = title }

    /// Sites people sit and watch. A browser says that a video plays, not where, so
    /// with several windows only a page of one of these is taken to be the one.
    static let videoSites: Set<String> = Set(
        [
            "youtube.com", "m.youtube.com", "netflix.com", "primevideo.com", "hotstar.com", "jiohotstar.com",
            "twitch.tv", "vimeo.com", "disneyplus.com", "hulu.com", "max.com", "hbomax.com", "sonyliv.com",
            "zee5.com", "crunchyroll.com", "dailymotion.com", "tv.apple.com",
        ].map { "site:" + $0 })

    /// Reads the answer to `windowsScript`: an address line and a title line per
    /// window, front window first. Both are empty for a private window.
    public static func windows(_ answer: String) -> [BrowserPage?] {
        let lines = answer.components(separatedBy: "\n")
        return stride(from: 0, to: lines.count - 1, by: 2).map { at in
            ActivityDay.siteKey(lines[at]).map { BrowserPage(site: $0, title: lines[at + 1]) }
        }
    }

    /// The page that a playing video is on, and its window: nil for a mini player,
    /// which floats free of the windows. `floating` holds every tab while a mini
    /// player is on screen, as the tab it came from is often a hidden one. `tabs`
    /// holds every tab when the only window names no site: a browser can answer with
    /// its start page while a video fills the screen.
    public static func video(
        in windows: [BrowserPage?], floating: [BrowserPage?]? = nil,
        tabs: [BrowserPage?] = []
    ) -> (page: BrowserPage, window: Int?)? {
        for (index, page) in windows.enumerated() {
            if let page, videoSites.contains(page.site) { return (page, index) }
        }
        if let floating {
            return floating.compactMap { $0 }.first { videoSites.contains($0.site) }.map { ($0, nil) }
        }
        // With one window there is only one page it can be on, whatever the site.
        guard windows.count == 1 else { return nil }
        if let only = windows[0] { return (only, 0) }
        // Two video sites among the tabs would make it a guess.
        let known = tabs.compactMap { $0 }.filter { videoSites.contains($0.site) }
        guard let first = known.first, known.allSatisfy({ $0.site == first.site }) else { return nil }
        return (first, 0)
    }
}

extension BrowserTarget {
    /// What the browser calls the "keep the screen on" note it leaves with macOS
    /// while a video plays in a page that can be seen. Both browser families drop it
    /// when the video pauses, the tab is hidden or there is only sound.
    public var videoNote: String {
        bundleID == Self.safari.bundleID ? "HTMLMediaElement playback" : "Video Wake Lock"
    }

    /// The page each window shows, for time tracking. The same private-window rule
    /// as `trackScript`.
    public var windowsScript: String { pagesScript(everyTab: false) }

    /// Every tab, shown or not. Only asked for while a mini player is on screen.
    public var tabsScript: String { pagesScript(everyTab: true) }

    private func pagesScript(everyTab: Bool) -> String {
        let isSafari = bundleID == Self.safari.bundleID
        let open = isSafari ? "true" : "mode of window i is not \"incognito\""
        let page = everyTab ? "tab j" : isSafari ? "current tab" : "active tab", title = isSafari ? "name" : "title"
        return """
            tell application "\(appName)"
                set found to ""
                repeat with i from 1 to count of windows
                    set tabCount to 1
                    try
                        \(everyTab ? "set tabCount to count of tabs of window i" : "")
                    end try
                    repeat with j from 1 to tabCount
                        set pageURL to ""
                        set pageTitle to ""
                        try
                            if \(open) then
                                set pageURL to (URL of \(page) of window i) as text
                                set pageTitle to (\(title) of \(page) of window i) as text
                            end if
                        end try
                        set found to found & pageURL & linefeed & pageTitle & linefeed
                    end repeat
                end repeat
                return found
            end tell
            """
    }
}
