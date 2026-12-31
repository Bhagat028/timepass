import Foundation

/// What the user said when the panel asked about a distraction. It speaks for
/// the time until `until` and is then forgotten: YouTube for one task is not
/// YouTube for good.
public struct SlipAnswer: Equatable {
    public let kind: ActivityKind
    /// The app or site it is about. Nil covers every distraction, as a break does.
    public let key: String?
    public let until: Date

    public static let breakLength: TimeInterval = 600
    /// How long "it's work" lasts when no planned task sets an end.
    public static let unplannedWork: TimeInterval = 3600

    public init(kind: ActivityKind, key: String?, until: Date) {
        self.kind = kind
        self.key = key.map(ActivityDay.plainKey)
        self.until = until
    }

    /// The key to file a distraction under while this answer holds.
    /// `slipping` says that the key is one, where a task's own apps decide that.
    public func refile(_ key: String, kinds: ActivityKinds, slipping: Bool = false, now: Date) -> String {
        let plain = ActivityDay.plainKey(key)
        guard now < until, self.key == nil || self.key == plain,
            slipping || kinds.kind(of: key) == .distraction
        else { return key }
        return ActivityDay.judgedKey(plain, kind)
    }
}

extension ActivityDay {
    /// Minutes of the day in each slot of the Garden's day.
    public static let slotMinutes = 10

    /// One letter per slot from midnight on: what most of those ten minutes were.
    /// `d` distraction, `w` work, `b` planned break or personal, `u` not sorted, `.` not
    /// enough at the Mac to say. During a planned task its own apps decide.
    public func slots(
        kinds: ActivityKinds, plan: [PlannedTask] = [], taskApps: TaskApps = TaskApps(),
        calendar: Calendar = .current
    ) -> String {
        let count = 24 * 60 / Self.slotMinutes
        var seconds = Array(repeating: [ActivityKind: TimeInterval](), count: count)
        for segment in segments {
            var at = segment.start
            while at < segment.end {
                // Clock fields, not seconds since midnight: a day with a clock
                // change is not 24 hours long, and the plan is in clock time.
                let clock = calendar.dateComponents([.hour, .minute, .second], from: at)
                let minute = (clock.hour ?? 0) * 60 + (clock.minute ?? 0)
                // Every five minutes, as a task may begin in the middle of a slot.
                let step = 5, into = Double((minute % step) * 60 + (clock.second ?? 0))
                let stop = min(segment.end, at.addingTimeInterval(max(1, Double(step * 60) - into)))
                let task = plan.last { minute >= $0.start && minute < $0.end }
                let kind = taskApps.kind(of: segment.key, during: task?.name, on: day, kinds: kinds)
                seconds[minute / Self.slotMinutes][kind, default: 0] += stop.timeIntervalSince(at)
                at = stop
            }
        }
        let half = Double(Self.slotMinutes * 30)
        return String(
            seconds.map { slot -> Character in
                if slot[.distraction, default: 0] >= half { return "d" }
                guard slot.values.reduce(0, +) >= half,
                    let most = ActivityKind.allCases.max(by: { slot[$0, default: 0] < slot[$1, default: 0] })
                else { return "." }
                switch most {
                case .work: return "w"
                case .planned, .personal: return "b"
                case .distraction: return "d"
                case .unsorted: return "u"
                }
            })
    }

    /// Whether a task lost enough of its time to kill its tree. The pages ask the
    /// same of the same slots, in `lostShare` in garden.js: change both.
    public static func killsTree(_ slots: [Character], start: Int, end: Int) -> Bool {
        guard end > start else { return false }
        let lost = stride(from: start + slotMinutes / 2, to: end, by: slotMinutes)
            .filter { slots.indices.contains($0 / slotMinutes) && slots[$0 / slotMinutes] == "d" }.count
        return Double(lost * slotMinutes) / Double(end - start) >= 0.25
    }
}
