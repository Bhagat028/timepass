import Foundation

/// Cutting recorded time into the spans a person asks about: the last hour,
/// hour by hour, day by day.
extension ActivityDay {
    /// Only what happened inside the window, rebuilt from the timeline.
    public func slice(from: Date, to: Date) -> ActivityDay {
        var cut = ActivityDay(day: day)
        for segment in segments {
            let start = max(segment.start, from), end = min(segment.end, to)
            guard end > start else { continue }
            cut.segments.append(ActivitySegment(key: segment.key, start: start, end: end))
            cut.apps[segment.key, default: AppUse(name: apps[segment.key]?.name ?? segment.key, seconds: 0)]
                .seconds += end.timeIntervalSince(start)
        }
        cut.beside = beside.compactMap {
            let start = max($0.start, from), end = min($0.end, to)
            return end > start ? ActivitySegment(key: $0.key, start: start, end: end) : nil
        }
        return cut
    }

    public static func merged(_ days: [ActivityDay]) -> ActivityDay {
        var all = ActivityDay(day: days.last?.day ?? "")
        for day in days {
            for (key, use) in day.apps {
                all.apps[key, default: AppUse(name: use.name, seconds: 0)].seconds += use.seconds
                all.apps[key]?.name = use.name
            }
            all.segments += day.segments
            all.beside += day.beside
        }
        return all
    }

    /// What was done, in order, without the flickers: passing through an app on
    /// the way to another is not something anyone did.
    public func log(shortest: TimeInterval = 30) -> [ActivitySegment] {
        var rows: [ActivitySegment] = []
        for segment in segments where segment.end.timeIntervalSince(segment.start) >= shortest {
            if let last = rows.last, last.key == segment.key,
                segment.start.timeIntervalSince(last.end) <= 60
            {
                rows[rows.count - 1].end = segment.end
            } else {
                rows.append(segment)
            }
        }
        return rows
    }

    /// The hour of the day that loses the most to distractions.
    public func worstHour(kinds: ActivityKinds, calendar: Calendar = .current) -> (hour: Int, seconds: TimeInterval)? {
        var lost = [Int: TimeInterval]()
        for segment in segments where kinds.kind(of: segment.key) == .distraction {
            var at = segment.start
            while at < segment.end {
                let next = calendar.dateInterval(of: .hour, for: at)?.end ?? segment.end
                let stop = min(next, segment.end)
                lost[calendar.component(.hour, from: at), default: 0] += stop.timeIntervalSince(at)
                at = stop
            }
        }
        return lost.max { ($0.value, $1.key) < ($1.value, $0.key) }.map { ($0.key, $0.value) }
    }
}
