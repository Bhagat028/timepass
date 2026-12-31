import Foundation

/// What an app counts as when the day is summed up. `unsorted` is deliberately
/// its own answer: a browser can be either, and guessing would make the one
/// number this feature exists for untrustworthy.
///
/// A planned break is its own answer too. Listening to music because the plan says
/// "music" is not a distraction, and calling it work would inflate the work.
///
/// Personal is what matters to the user but is no work: their own drawing, or a form
/// for the bank. Neither work nor lost. Only the user can say so, never a guess.
public enum ActivityKind: String, Codable, CaseIterable {
    case work, planned = "break", personal, distraction, unsorted
}

public struct AppUse: Codable, Equatable {
    public var name: String
    public var seconds: TimeInterval

    public init(name: String, seconds: TimeInterval) {
        self.name = name
        self.seconds = seconds
    }
}

/// An unbroken run of one app or site.
public struct ActivitySegment: Codable, Equatable {
    public var key: String
    public var start: Date
    public var end: Date

    public init(key: String, start: Date, end: Date) {
        self.key = key; self.start = start; self.end = end
    }
}

/// One calendar day of time at the Mac, per app — or per website, for a browser
/// whose address bar can be read. Sites are keyed `site:host`: the host only, as that
/// is what is sorted, blocked and added up. What the pages were called is in `pages`;
/// their addresses are saved nowhere.
public struct ActivityDay: Codable, Equatable {
    public let day: String
    public var apps: [String: AppUse]
    public var segments: [ActivitySegment]
    /// Videos that played on another screen while something else was worked on.
    /// Beside the day, not part of it: this time is never added to any total.
    public var beside: [ActivitySegment] = []
    /// The names of the pages behind the sites, for the Today page alone.
    public var pages: [PageSpan] = []
    /// Paused, deleted, or in an app the user keeps out of the record.
    public var unsaved: [UnsavedSpan] = []
    /// Since when visits are saved to the second, however short. Before it a look every
    /// fifteen seconds had to do, and visits under ten seconds went to their neighbour.
    public var exactFrom: Date?

    public init(day: String, apps: [String: AppUse] = [:], segments: [ActivitySegment] = []) {
        self.day = day
        self.apps = apps
        self.segments = segments
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        day = try c.decode(String.self, forKey: .day)
        apps = try c.decode([String: AppUse].self, forKey: .apps)
        // Absent from files written before the timeline existed.
        segments = try c.decodeIfPresent([ActivitySegment].self, forKey: .segments) ?? []
        beside = try c.decodeIfPresent([ActivitySegment].self, forKey: .beside) ?? []
        pages = try c.decodeIfPresent([PageSpan].self, forKey: .pages) ?? []
        unsaved = try c.decodeIfPresent([UnsavedSpan].self, forKey: .unsaved) ?? []
        exactFrom = try c.decodeIfPresent(Date.self, forKey: .exactFrom)
    }

    public static func siteKey(_ urlString: String) -> String? {
        guard let url = URL(string: urlString), let scheme = url.scheme?.lowercased(),
            scheme == "http" || scheme == "https",
            let host = url.host, !host.isEmpty
        else { return nil }
        // Every app served from this Mac shares one host; the port tells them apart.
        if ["127.0.0.1", "localhost", "::1", "[::1]"].contains(host.lowercased()) {
            return url.port.map { "site:localhost:\($0)" } ?? "site:localhost"
        }
        return "site:" + normalizeHost(host)
    }

    /// Time on a site that is both, filed by what the page was: `site:google.com#work`.
    /// The page itself is not part of the key.
    public static func judgedKey(_ site: String, _ kind: ActivityKind, _ topic: Topic? = nil) -> String {
        "\(site)#\(kind.rawValue)" + (topic.map { "/\($0.rawValue)" } ?? "")
    }

    public static func judgedTopic(_ key: String) -> Topic? {
        guard key.hasPrefix("site:"), let mark = key.lastIndex(of: "#"),
            let slash = key[mark...].firstIndex(of: "/")
        else { return nil }
        return Topic(rawValue: String(key[key.index(after: slash)...]))
    }

    public static func judgedKind(_ key: String) -> ActivityKind? {
        guard let mark = key.lastIndex(of: "#") else { return nil }
        return ActivityKind(rawValue: String(key[key.index(after: mark)...].prefix { $0 != "/" && $0 != "!" }))
    }

    /// The same for time the user themselves labelled: `com.figma.Desktop#personal!`. It
    /// is only ever told, never saved in a day.
    static func labeledKey(_ key: String, _ kind: ActivityKind) -> String {
        "\(plainKey(key))#\(kind.rawValue)!" + (judgedTopic(key).map { "/\($0.rawValue)" } ?? "")
    }

    /// Whether the user said what this very time was: with a label, or by answering the
    /// panel. On sites that are judged page by page only a label can be told apart.
    static func isUsersWord(_ key: String) -> Bool {
        guard judgedKind(key) != nil, let mark = key.lastIndex(of: "#") else { return false }
        return key[mark...].contains("!") || !KindClassifier.mixed.contains(plainKey(key))
    }

    /// The app or site itself, without any verdict on what it was used for.
    public static func plainKey(_ key: String) -> String {
        String(key.prefix { $0 != "#" })
    }

    /// The port of a site served from this Mac.
    public static func localPort(_ key: String) -> Int? {
        key.hasPrefix("site:localhost:") ? Int(key.dropFirst("site:localhost:".count)) : nil
    }

    /// Time of one kind inside a window, such as a planned task.
    public func seconds(_ kind: ActivityKind, kinds: ActivityKinds, from: Date, to: Date) -> TimeInterval {
        segments.filter { kinds.kind(of: $0.key) == kind }.reduce(0) {
            $0 + max(0, min($1.end, to).timeIntervalSince(max($1.start, from)))
        }
    }

    /// How long the latest run of one kind has lasted, across apps and sites.
    public func currentRun(of kind: ActivityKind, kinds: ActivityKinds, now: Date) -> TimeInterval {
        currentRun(now: now) { kinds.kind(of: $0) == kind }
    }

    /// The same for any rule about an app or site.
    public func currentRun(now: Date, while matches: (String) -> Bool) -> TimeInterval {
        var edge = now, since: Date?
        for segment in segments.reversed() where segment.start < now {
            guard edge.timeIntervalSince(segment.end) <= ActivityTracker.maxGap else { break }
            if matches(segment.key) {
                since = segment.start
            }
            // A glance elsewhere does not end the run, but does not begin one either. A look
            // at this app's own window may take longer.
            else if since == nil
                || segment.end.timeIntervalSince(segment.start)
                    >= (segment.key == ownBundleID ? ActivityTracker.maxGap : LivePlace.glance)
            {
                break
            }
            edge = segment.start
        }
        return since.map(now.timeIntervalSince) ?? 0
    }

    /// Seconds of video beside the work, per site.
    public var besideSeconds: [String: TimeInterval] {
        beside.reduce(into: [:]) { $0[$1.key, default: 0] += $1.end.timeIntervalSince($1.start) }
    }

    public var total: TimeInterval { apps.values.reduce(0) { $0 + $1.seconds } }

    public func seconds(_ kind: ActivityKind, kinds: ActivityKinds) -> TimeInterval {
        apps.reduce(0) { $0 + (kinds.kind(of: $1.key) == kind ? $1.value.seconds : 0) }
    }
}

/// Starting guesses plus whatever the user has corrected.
public struct ActivityKinds {
    /// What the user said. Always wins.
    public var overrides: [String: ActivityKind]
    /// Rules the user agreed to through an AI. Under what they picked themselves.
    public var agreed: [String: ActivityKind] = [:]
    /// What a model guessed. Only speaks where nothing better is known.
    public var suggested: [String: ActivityKind]

    public init(overrides: [String: ActivityKind] = [:], suggested: [String: ActivityKind] = [:]) {
        self.overrides = overrides
        self.suggested = suggested
    }

    /// Whether the user has spoken on this app or site, so that no page needs judging.
    public func isSettled(_ key: String) -> Bool { overrides[key] != nil || agreed[key] != nil }

    private func known(_ key: String) -> ActivityKind? {
        overrides[key] ?? agreed[key] ?? Self.defaults[key] ?? suggested[key]
    }

    public func kind(of bundleID: String) -> ActivityKind {
        if let known = known(bundleID) { return known }
        if let judged = ActivityDay.judgedKind(bundleID) { return judged }
        guard bundleID.hasPrefix("site:") else { return .unsorted }
        if ActivityDay.localPort(bundleID) != nil { return kind(of: "site:localhost") }
        // m.youtube.com is youtube.com: drop labels until something is known.
        var labels = bundleID.dropFirst(5).split(separator: ".")
        while labels.count > 2 {
            labels.removeFirst()
            let parent = "site:" + labels.joined(separator: ".")
            if let known = known(parent) { return known }
        }
        return .unsorted
    }

    /// Everything that counts as a distraction, as something a block can enforce.
    public var distractions: (sites: [String], apps: [String]) {
        let keys = Set(Self.defaults.keys).union(overrides.keys).union(agreed.keys).union(suggested.keys)
            // A page-by-page verdict is not grounds to shut the whole site.
            .filter { !$0.contains("#") && kind(of: $0) == .distraction }.sorted()
        return (
            keys.filter { $0.hasPrefix("site:") }.map { String($0.dropFirst(5)) },
            keys.filter { !$0.hasPrefix("site:") }
        )
    }

    private static let defaults: [String: ActivityKind] = {
        let work = [
            "com.t3tools.t3code", "com.apple.Terminal", "com.microsoft.VSCode",
            "com.todesktop.230313mzl4w4u92", "com.google.antigravity", "com.sublimetext.4",
            "com.apple.dt.Xcode", "com.github.GitHubClient", "com.docker.docker",
            "com.postmanlabs.mac", "cc.arduino.IDE2", "com.linear", "notion.id",
            "md.obsidian", "com.anthropic.claudefordesktop", "com.apple.iWork.Keynote",
            "com.apple.iWork.Numbers", "com.apple.iWork.Pages", "com.leomehlig.today",
            "com.figma.Desktop",
            "site:github.com", "site:stackoverflow.com", "site:docs.google.com",
            "site:claude.ai", "site:chatgpt.com", "site:notion.so", "site:linear.app",
            "site:figma.com", "site:localhost", "site:developer.apple.com",
        ]
        let distraction = [
            "com.hnc.Discord", "net.whatsapp.WhatsApp", "com.apple.MobileSMS",
            "com.roblox.RobloxPlayer", "org.videolan.vlc", "com.apple.TV",
            "com.valvesoftware.steam",
            "site:youtube.com", "site:x.com", "site:twitter.com", "site:reddit.com",
            "site:instagram.com", "site:facebook.com", "site:tiktok.com", "site:netflix.com",
            "site:primevideo.com", "site:hotstar.com", "site:twitch.tv",
        ]
        return Dictionary(
            uniqueKeysWithValues:
                work.map { ($0, .work) } + distraction.map { ($0, .distraction) })
    }()
}

/// Turns a stream of "this app is in front, and the user is / isn't here"
/// samples into time per app and the length of the current unbroken stretch.
public struct ActivityTracker {
    /// A gap longer than this means the Mac slept or the app was not running.
    /// None of it is credited.
    public static let maxGap: TimeInterval = 60
    /// Away this long counts as a real break, and the stretch starts over.
    public static let breakLength: TimeInterval = 300

    public private(set) var today: ActivityDay
    public private(set) var stretch: TimeInterval = 0
    private var lastSample: Date?
    /// The look before the last one, to tell a video that went on from one that is back.
    private var sampleBefore: Date?
    private var lastPresent: Date?
    private var lastApp: String?
    private var wasPresent = false
    private let calendar: Calendar

    public init(today: ActivityDay, calendar: Calendar = .current) {
        self.today = today
        self.calendar = calendar
        if today.exactFrom == nil {
            self.today.exactFrom = today.segments.last?.end ?? .distantPast
        }
    }

    public static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Asking a browser for its page takes a moment, in which another look can start and
    /// finish. The first one then comes back with old news. Anything much older is no slow
    /// look but a clock that was set back.
    public func isLate(_ now: Date) -> Bool {
        lastSample.map { $0 > now && $0.timeIntervalSince(now) < Self.maxGap / 2 } ?? false
    }

    /// `idleSeconds` is how long ago the last key or mouse event was. Presence
    /// only flips after minutes of silence, so the flip takes that silence back.
    public mutating func sample(
        now: Date, present: Bool, idleSeconds: TimeInterval,
        bundleID: String, name: String
    ) {
        let gap = lastSample.map { now.timeIntervalSince($0) } ?? 0
        defer { sampleBefore = lastSample; lastSample = now; wasPresent = present }

        let key = Self.dayKey(now, calendar: calendar)
        if key != today.day { today = ActivityDay(day: key); today.exactFrom = calendar.startOfDay(for: now); lastApp = nil }

        guard present else {
            if wasPresent {
                // Capped by the stretch: a frozen or huge idle counter must not
                // take back time that was never credited.
                let silent = min(max(0, idleSeconds - max(0, gap)), stretch)
                takeBack(after: now.addingTimeInterval(-min(max(0, idleSeconds), max(0, gap) + silent)))
                stretch -= silent
                lastPresent = now.addingTimeInterval(-max(0, idleSeconds))
            }
            return
        }

        if let seen = lastPresent, now.timeIntervalSince(seen) >= Self.breakLength { stretch = 0 }
        lastPresent = now
        lastApp = bundleID
        guard wasPresent, gap > 0, gap <= Self.maxGap else { return }
        // The first look after midnight reaches back into yesterday.
        let start = max(now.addingTimeInterval(-gap), calendar.startOfDay(for: now))
        guard bundleID != ActivityDay.unsavedKey else { today.forget(from: start, to: now); return }
        today.apps[bundleID, default: AppUse(name: name, seconds: 0)].seconds += now.timeIntervalSince(start)
        today.apps[bundleID]?.name = name
        stretch += gap
        // Only what runs on without a hole: a deleted minute must not close again.
        if let last = today.segments.last, last.key == bundleID, start.timeIntervalSince(last.end) < 1 {
            today.segments[today.segments.count - 1].end = now
        } else {
            today.segments.append(ActivitySegment(key: bundleID, start: start, end: now))
        }
    }

    /// The page that the time since `start` was spent on.
    public mutating func name(_ title: String, site: String, from start: Date, to end: Date) {
        // The first look after midnight reaches back into yesterday.
        today.name(title, site: site, from: max(start, calendar.startOfDay(for: end)), to: end)
    }

    /// Deletes a stretch of today, everywhere it was saved.
    public mutating func forget(from: Date, to: Date) { today.forget(from: from, to: to) }

    /// Files one stretch of the timeline under another key.
    private mutating func refile(_ index: Int, as key: String, name: String) {
        let segment = today.segments[index]
        guard var old = today.apps[segment.key] else { return }
        let seconds = min(old.seconds, segment.end.timeIntervalSince(segment.start))
        old.seconds -= seconds
        today.apps[segment.key] = old.seconds > 0.01 ? old : nil
        today.apps[key, default: AppUse(name: name, seconds: 0)].seconds += seconds
        today.segments[index].key = key
    }

    /// Hands left the keyboard at `cutoff` and the video had the time from then on:
    /// moves it there from whatever was in front, or only from one `old` key.
    public mutating func moveTime(since cutoff: Date, from old: String? = nil, to key: String, name: String) {
        for index in today.segments.indices.reversed() {
            let segment = today.segments[index], from = max(segment.start, cutoff)
            guard segment.end > cutoff else { break }
            let moved = segment.end.timeIntervalSince(from)
            // The idle clock wobbles; a sliver is not worth a segment.
            guard segment.key != key, old == nil || old == segment.key, moved >= 1,
                var use = today.apps[segment.key]
            else { continue }
            let seconds = min(use.seconds, moved)
            use.seconds -= seconds
            today.apps[segment.key] = use.seconds > 0 ? use : nil
            today.apps[key, default: AppUse(name: name, seconds: 0)].seconds += seconds
            if from == segment.start {
                today.segments[index].key = key
            } else {
                today.segments[index].end = from
                today.segments.insert(ActivitySegment(key: key, start: from, end: segment.end), at: index + 1)
            }
        }
    }

    /// A video played on the side of the time just sampled.
    public mutating func noteBeside(_ key: String, now: Date) {
        if let last = today.beside.last, last.key == key, now.timeIntervalSince(last.end) <= Self.maxGap,
            let sampleBefore, last.end >= sampleBefore
        {
            today.beside[today.beside.count - 1].end = now
        } else {
            today.beside.append(ActivitySegment(key: key, start: now, end: now))
        }
    }

    /// "It was work": files the latest unbroken distraction under another kind,
    /// for the one app or site that was asked about. Time before it stays as it was.
    public mutating func refileDistraction(
        on key: String, as kind: ActivityKind,
        kinds: ActivityKinds, now: Date
    ) {
        let plain = ActivityDay.plainKey(key)
        let refiled = ActivityDay.judgedKey(plain, kind)
        var edge = now
        for index in today.segments.indices.reversed() {
            let segment = today.segments[index]
            guard edge.timeIntervalSince(segment.end) <= Self.maxGap else { break }
            guard kinds.kind(of: segment.key) == .distraction else {
                // Passing through another app does not end it.
                guard segment.end.timeIntervalSince(segment.start) < LivePlace.glance else { break }
                edge = segment.start
                continue
            }
            edge = segment.start
            guard ActivityDay.plainKey(segment.key) == plain else { continue }
            refile(index, as: refiled, name: today.apps[segment.key]?.name ?? plain)
        }
        if let app = lastApp, ActivityDay.plainKey(app) == plain { lastApp = refiled }
    }

    /// Uncounts the time after a moment, each app its own: the silence before going
    /// away can run through several.
    private mutating func takeBack(after cutoff: Date) {
        today.clipPages(after: cutoff)
        while let last = today.segments.last, last.end > cutoff {
            let seconds = last.end.timeIntervalSince(max(last.start, cutoff))
            if var use = today.apps[last.key] {
                use.seconds = max(0, use.seconds - seconds)
                today.apps[last.key] = use
            }
            if last.start >= cutoff { today.segments.removeLast() } else { today.segments[today.segments.count - 1].end = cutoff }
        }
    }
}

/// One small JSON file per day, on this Mac only.
public struct ActivityStore {
    private let directory: URL

    public init(directory: URL) {
        self.directory = directory.appendingPathComponent("activity", isDirectory: true)
    }

    private func url(_ day: String) -> URL { directory.appendingPathComponent("\(day).json") }

    public func load(day: String) -> ActivityDay {
        guard let data = try? Data(contentsOf: url(day)),
            let saved = try? JSONDecoder().decode(ActivityDay.self, from: data),
            saved.day == day
        else { return ActivityDay(day: day) }
        return saved
    }

    public func save(_ day: ActivityDay) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(day) else { return }
        try? data.write(to: url(day.day), options: .atomic)
    }

    /// Every day with a saved file, oldest first. Names that are not a day are skipped.
    public func days() -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return names.compactMap { name -> String? in
            guard name.count == 15, name.hasSuffix(".json") else { return nil }
            let day = String(name.dropLast(5))
            let parts = day.split(separator: "-")
            guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
                parts.allSatisfy({ $0.allSatisfy(\.isNumber) })
            else { return nil }
            return day
        }.sorted()
    }
}
