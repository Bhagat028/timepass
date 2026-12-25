import Foundation

extension ActivityDay {
    /// Days rebuilt from another app's usage records. Overlaps are cut so that
    /// no minute is counted twice, and a span crossing midnight is split.
    public static func imported(_ spans: [ActivitySegment], name: (String) -> String,
                                calendar: Calendar = .current) -> [ActivityDay] {
        var days: [String: ActivityDay] = [:]
        var reached = Date.distantPast
        for span in spans.sorted(by: { $0.start < $1.start }) {
            var start = max(span.start, reached)
            while start < span.end {
                let midnight = calendar.dateInterval(of: .day, for: start)?.end ?? span.end
                let end = min(span.end, midnight)
                let day = ActivityTracker.dayKey(start, calendar: calendar)
                var made = days[day] ?? ActivityDay(day: day)
                made.apps[span.key, default: AppUse(name: name(span.key), seconds: 0)].seconds
                    += end.timeIntervalSince(start)
                made.segments.append(ActivitySegment(key: span.key, start: start, end: end))
                days[day] = made
                start = end
            }
            reached = max(reached, span.end)
        }
        return days.values.sorted { $0.day < $1.day }
    }

    /// Reported as visits although they only ever sit inside another page.
    private static let embedded: Set<String> = ["site:accounts.google.com"]

    /// Website records laid over app records. Where both cover the same minutes
    /// the website wins: "Safari" for an hour and "youtube.com" for twenty of
    /// those minutes is one hour, not eighty minutes.
    public static func overlay(sites: [ActivitySegment], on apps: [ActivitySegment],
                               browsers: Set<String>) -> [ActivitySegment] {
        var clean: [ActivitySegment] = []
        // A page ends when the next one starts, whatever its record says: Screen
        // Time sometimes never closes one, and a single 55-hour visit would
        // otherwise swallow everything opened after it.
        for site in sites.filter({ !embedded.contains($0.key) }).sorted(by: { $0.start < $1.start }) {
            if let last = clean.last, last.end > site.start { clean[clean.count - 1].end = site.start }
            if site.end > site.start { clean.append(site) }
        }
        var result: [ActivitySegment] = []
        for app in apps {
            guard browsers.contains(app.key) else { result.append(app); continue }
            var at = app.start
            for site in clean where site.end > app.start && site.start < app.end {
                // Only inside the browser's own time: a tab left playing behind
                // another app is not what was being looked at.
                let from = max(site.start, app.start), to = min(site.end, app.end)
                if from > at { result.append(ActivitySegment(key: app.key, start: at, end: from)) }
                if to > from { result.append(ActivitySegment(key: site.key, start: from, end: to)) }
                at = max(at, to)
            }
            if at < app.end { result.append(ActivitySegment(key: app.key, start: at, end: app.end)) }
        }
        return result
    }

    /// Today began before Timepass did: imported time up to the first moment it
    /// recorded itself, then its own record.
    public func preceded(by earlier: ActivityDay) -> ActivityDay {
        // What the user kept out of the record must not come back this way.
        guard let first = [segments.first?.start, unsaved.first?.start].compactMap({ $0 }).min(), let last = segments.last?.end else { return self }
        var before = earlier.slice(from: .distantPast, to: first)
        let own = slice(from: first, to: last)
        before.segments += own.segments
        for (key, use) in own.apps {
            before.apps[key, default: AppUse(name: use.name, seconds: 0)].seconds += use.seconds
            before.apps[key]?.name = use.name
        }
        var day = ActivityDay(day: day, apps: before.apps)
        day.segments = before.segments
        day.beside = beside
        day.pages = pages
        day.unsaved = unsaved
        day.exactFrom = exactFrom
        return day
    }
}
