import Foundation

/// The page a site showed, by the name the page gives itself. Kept apart from the
/// record of sites, as it says far more about a person: it is drawn on this Mac's own
/// Today page and nowhere else. It never goes to a model or to the planning link.
public struct PageSpan: Codable, Equatable {
    /// The site's key, without a verdict.
    public let site: String
    public let title: String
    public var start: Date
    public var end: Date

    public init(site: String, title: String, start: Date, end: Date) {
        self.site = site; self.title = title; self.start = start; self.end = end
    }
}

/// A stretch without any record because the user wanted none.
public struct UnsavedSpan: Codable, Equatable {
    public var start: Date
    public var end: Date

    public init(start: Date, end: Date) { self.start = start; self.end = end }
}

/// One stay in an app, or on one page of a site.
public struct Visit: Equatable {
    public let key: String
    /// Nil for an app, and for a page whose name is not known or not saved.
    public let title: String?
    public let start: Date
    public var end: Date

    public init(key: String, title: String?, start: Date, end: Date) {
        self.key = key; self.title = title; self.start = start; self.end = end
    }
}

/// What the name of a page may be used for.
public enum PageName {
    /// Chats and mail: their page names are people and private subjects.
    public static let personal: Set<String> = Set(
        [
            "web.whatsapp.com", "web.telegram.org", "messenger.com", "discord.com", "app.slack.com", "teams.microsoft.com",
            "teams.live.com", "messages.google.com", "chat.google.com", "chat.reddit.com", "mail.google.com", "outlook.live.com",
            "outlook.office.com", "outlook.office365.com", "mail.yahoo.com", "mail.proton.me", "icloud.com",
            "mail.notion.so", "mail.superhuman.com", "superhuman.com", "app.fastmail.com", "mail.zoho.com",
        ].map { "site:" + $0 })
    /// The same, in a corner of a site that is otherwise public.
    private static let personalPaths = ["/messages", "/messaging", "/direct", "/message/"]

    /// The name of a search page is what was searched for.
    private static let searches: Set<String> = ["site:google.com", "site:bing.com", "site:duckduckgo.com"]

    /// Whether the name of a page may be sent to the AI that sorts pages: never what was
    /// searched for, nor who was written to.
    public static func maySend(site: String, address: String) -> Bool {
        // Also a search inside a site: youtube.com/results, linkedin.com/search, reddit.com/r/swift/search.
        let parts = (URLComponents(string: address)?.path.lowercased() ?? "").split(separator: "/")
        return !searches.contains(site) && !personal.contains(site) && !isPersonal(address)
            && !parts.contains("search") && !parts.contains("results")
    }

    private static func isPersonal(_ address: String) -> Bool {
        guard let path = URLComponents(string: address)?.path.lowercased() else { return true }
        return personalPaths.contains(where: path.hasPrefix)
    }

    /// The name to save for a page, or nil if it has none worth saving.
    public static func saved(_ title: String, site: String, address: String) -> String? {
        guard !personal.contains(site), !isPersonal(address),
            var text = KindClassifier.cleanTitle(title)
        else { return nil }
        // "A talk - YouTube" on youtube.com is "A talk": the site is shown beside it.
        for mark in [" - ", " | ", " – ", " — ", " · ", " • ", " / ", " : "] {
            guard let cut = text.range(of: mark, options: .backwards),
                names(String(text[cut.upperBound...]), site)
            else { continue }
            text = String(text[..<cut.lowerBound]).trimmingCharacters(in: .whitespaces)
            break
        }
        return text.isEmpty || names(text, site, exactly: true) || text.contains("://") ? nil : text
    }

    /// Whether some words are only what the site is called.
    private static func names(_ words: String, _ site: String, exactly: Bool = false) -> Bool {
        let plain = String(words.lowercased().filter { $0.isLetter || $0.isNumber })
        let labels = site.dropFirst(5).split(separator: ".").dropLast().map { $0.filter { $0.isLetter || $0.isNumber } }
        return labels.contains { plain == $0 || (!exactly && $0.count >= 4 && plain.hasPrefix($0) && plain.count <= $0.count + 8) }
    }
}

extension ActivityDay {
    /// Filed instead of an app or site while the user wants nothing saved.
    public static let unsavedKey = "unsaved"

    /// Every stay in order, exactly as long as the record of apps and sites is.
    public func visits() -> [Visit] {
        var all: [Visit] = []
        func add(_ key: String, _ title: String?, _ start: Date, _ end: Date) {
            guard end > start else { return }
            if let last = all.last, last.key == key, last.title == title, start.timeIntervalSince(last.end) < 1 {
                all[all.count - 1].end = end
            } else {
                all.append(Visit(key: key, title: title, start: start, end: end))
            }
        }
        var first = 0
        for segment in segments {
            var at = segment.start
            // Both lists are in order, so pages that are over are not looked at again.
            while first < pages.count, pages[first].end <= segment.start { first += 1 }
            if segment.key.hasPrefix("site:") {
                let site = Self.plainKey(segment.key)
                for page in pages[first...] {
                    if page.start >= segment.end { break }
                    guard page.site == site else { continue }
                    let start = max(at, page.start), end = min(segment.end, page.end)
                    guard end > start else { continue }
                    add(segment.key, nil, at, start)
                    add(segment.key, page.title, start, end)
                    at = end
                }
            }
            add(segment.key, nil, at, segment.end)
        }
        return all
    }

    /// Takes a stretch out of everything that was saved.
    public mutating func forget(from: Date, to: Date) {
        guard to > from else { return }
        func outside(_ start: Date, _ end: Date) -> [(Date, Date)] {
            [(start, min(end, from)), (max(start, to), end)].filter { $0.1 > $0.0 }
        }
        for segment in segments {
            let shared = min(segment.end, to).timeIntervalSince(max(segment.start, from))
            guard shared > 0, var use = apps[segment.key] else { continue }
            use.seconds -= shared
            // Less than this is only what rounding left behind.
            apps[segment.key] = use.seconds > 0.01 ? use : nil
        }
        segments = segments.flatMap { each in outside(each.start, each.end).map { ActivitySegment(key: each.key, start: $0.0, end: $0.1) } }
        beside = beside.flatMap { each in outside(each.start, each.end).map { ActivitySegment(key: each.key, start: $0.0, end: $0.1) } }
        pages = pages.flatMap { each in
            outside(each.start, each.end).map { PageSpan(site: each.site, title: each.title, start: $0.0, end: $0.1) }
        }
        var gaps = unsaved + [UnsavedSpan(start: from, end: to)]
        gaps.sort { $0.start < $1.start }
        unsaved = gaps.reduce(into: []) { joined, gap in
            if let last = joined.last, gap.start.timeIntervalSince(last.end) < 1 {
                joined[joined.count - 1].end = max(last.end, gap.end)
            } else {
                joined.append(gap)
            }
        }
    }

    /// Notes the name of the page a site showed. What was noted from `start` on gives way:
    /// a page often takes its name a moment after it opens.
    mutating func name(_ title: String, site: String, from start: Date, to end: Date) {
        clipPages(after: start)
        guard end > start else { return }
        if let last = pages.last, last.site == site, last.title == title, start.timeIntervalSince(last.end) < 1 {
            pages[pages.count - 1].end = end
        } else {
            pages.append(PageSpan(site: site, title: title, start: start, end: end))
        }
    }

    mutating func clipPages(after cutoff: Date) {
        while let last = pages.last, last.end > cutoff {
            if last.start >= cutoff { pages.removeLast() } else { pages[pages.count - 1].end = cutoff }
        }
    }
}
