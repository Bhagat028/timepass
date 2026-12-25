import Foundation

/// Turns a day of activity into one verdict and one thing to do about it.
///
/// Only ever one of each. A list of observations is another thing to make sense
/// of, which is the problem this exists to solve.
public struct DayReading: Equatable {
    public enum Action: String { case none, block, rest }

    public let verdict: String
    public let advice: String
    public let action: Action

    public struct Planned {
        public let name: String
        public let start: Date
        public let end: Date
        public init(name: String, start: Date, end: Date) {
            self.name = name; self.start = start; self.end = end
        }
    }

    /// Below this a share of the day is noise, not a pattern.
    static let enough: TimeInterval = 10 * 60
    static let longStretch: TimeInterval = 90 * 60

    public static func read(_ day: ActivityDay, kinds: ActivityKinds, plan: [Planned],
                            stretch: TimeInterval, now: Date) -> DayReading? {
        let total = day.total
        guard total >= enough else { return nil }
        // Twenty good minutes are not a good day.
        guard total >= 60 * 60 else {
            return DayReading(verdict: "Too early to judge today: \(text(total)) counted so far.",
                              advice: "The Hour tab shows what you just did.", action: .none)
        }
        let work = day.seconds(.work, kinds: kinds)
        let distraction = day.seconds(.distraction, kinds: kinds)
        let unsorted = day.seconds(.unsorted, kinds: kinds)

        let verdict: String
        // With most of the day unlabelled, any verdict would be a guess.
        let unclear = unsorted > total / 2
        if unclear {
            verdict = "I can't judge today yet: \(text(unsorted)) of \(text(total)) isn't sorted into work or distraction."
        } else if distraction > work {
            verdict = "Distractions are winning: \(text(distraction)) against \(text(work)) of work."
        } else if distraction >= total / 4 {
            verdict = "Mixed day: \(text(work)) of work, but \(text(distraction)) went to distractions."
        } else {
            verdict = "Good day so far: \(text(work)) of work, \(text(distraction)) of distractions."
        }

        if stretch >= longStretch {
            return DayReading(verdict: verdict,
                              advice: "You've been here \(text(stretch)) without a break. Stand up for 5 minutes.",
                              action: .rest)
        }
        if let (task, lost) = worstTask(day, kinds: kinds, plan: plan, now: now) {
            return DayReading(verdict: verdict,
                              advice: "You lost \(text(lost)) to distractions during “\(task.name)”. Block them before the next task.",
                              action: .block)
        }
        if unclear {
            return DayReading(verdict: verdict, advice: "It gets clearer as I learn your apps and websites.",
                              action: .none)
        }
        if distraction >= enough, let use = top(.distraction, in: day, kinds: kinds) {
            return DayReading(verdict: verdict,
                              advice: "Most of it was \(use.name), \(text(use.seconds)). Block it for 25 minutes.",
                              action: .block)
        }
        return DayReading(verdict: verdict, advice: "Nothing to fix. Carry on.", action: .none)
    }

    /// The last hour. Distraction counts from five minutes here: in an hour that
    /// is already a pattern.
    public static func readHour(_ hour: ActivityDay, kinds: ActivityKinds) -> DayReading? {
        let total = hour.total
        guard total >= enough else { return nil }
        let work = hour.seconds(.work, kinds: kinds)
        let distraction = hour.seconds(.distraction, kinds: kinds)
        let unsorted = hour.seconds(.unsorted, kinds: kinds)
        let planned = hour.seconds(.planned, kinds: kinds)
        let switches = max(0, hour.log().count - 1)
        if distraction >= 300, let use = top(.distraction, in: hour, kinds: kinds) {
            let verdict = distraction > work
                ? "You drifted this hour: \(text(distraction)) distracted, \(text(work)) of work."
                : "Mostly on track: \(text(work)) of work, \(text(distraction)) distracted."
            return DayReading(verdict: verdict,
                              advice: "\(use.name) took \(text(use.seconds)). Block it for 25 minutes.", action: .block)
        }
        if unsorted > total / 2 {
            return DayReading(verdict: "I can't judge this hour: \(text(unsorted)) isn't sorted into work or distraction.",
                              advice: "Sort the list below and I can.", action: .none)
        }
        if planned > total / 2 {
            return DayReading(verdict: "Planned break: \(text(planned)), as you intended.",
                              advice: "Nothing to fix. Enjoy it.", action: .none)
        }
        if switches >= 15 {
            return DayReading(verdict: "Jumpy hour: you switched \(switches) times.",
                              advice: "Pick one thing and stay on it for 10 minutes.", action: .none)
        }
        return DayReading(verdict: "Focused hour: \(text(work)) of work.", advice: "Nothing to fix. Carry on.", action: .none)
    }

    /// Several days. One day is not a week, so it stays silent until the second.
    public static func readWeek(_ days: [ActivityDay], kinds: ActivityKinds,
                                calendar: Calendar = .current) -> DayReading? {
        let counted = days.filter { $0.total >= 30 * 60 }
        guard counted.count >= 2 else { return nil }
        let week = ActivityDay.merged(counted)
        let work = week.seconds(.work, kinds: kinds)
        let distraction = week.seconds(.distraction, kinds: kinds)
        let unsorted = week.seconds(.unsorted, kinds: kinds)
        let n = Double(counted.count)
        if unsorted > week.total / 2 {
            return DayReading(verdict: "I can't judge this week: \(text(unsorted)) of \(text(week.total)) isn't sorted.",
                              advice: "Sort the biggest ones in the list below.", action: .none)
        }
        let verdict = "A usual day is \(text(work / n)) of work and \(text(distraction / n)) of distractions."
        if let worst = week.worstHour(kinds: kinds, calendar: calendar), worst.seconds >= 20 * 60,
           let use = top(.distraction, in: week, kinds: kinds) {
            return DayReading(verdict: verdict,
                              advice: "You lose the most between \(clock(worst.hour)) and \(clock(worst.hour + 1)), and \(use.name) takes the most time.",
                              action: .none)
        }
        return DayReading(verdict: verdict, advice: "No bad hour stands out.", action: .none)
    }

    private static func top(_ kind: ActivityKind, in day: ActivityDay, kinds: ActivityKinds) -> AppUse? {
        day.apps.filter { kinds.kind(of: $0.key) == kind }.values
            .max { ($0.seconds, $1.name) < ($1.seconds, $0.name) }
    }

    public static func clock(_ hour: Int) -> String {
        let h = hour % 24
        return "\(h % 12 == 0 ? 12 : h % 12)\(h < 12 ? "a" : "p")"
    }

    /// The planned task that lost the most time, if any lost enough to mention.
    private static func worstTask(_ day: ActivityDay, kinds: ActivityKinds, plan: [Planned],
                                  now: Date) -> (Planned, TimeInterval)? {
        plan.map { ($0, day.seconds(.distraction, kinds: kinds, from: $0.start, to: min($0.end, now))) }
            .filter { $0.1 >= enough }
            .max { $0.1 < $1.1 }
    }

    /// The one app or site most worth asking "work or distraction?" about.
    ///
    /// Never a browser: "Safari" is both, and its sites are asked about instead.
    public static func question(_ day: ActivityDay, kinds: ActivityKinds,
                                excluding: Set<String>) -> (key: String, use: AppUse)? {
        questions(day, kinds: kinds, excluding: excluding, atLeast: 180).first
    }

    public static func questions(_ day: ActivityDay, kinds: ActivityKinds, excluding: Set<String>,
                                 atLeast: TimeInterval) -> [(key: String, use: AppUse)] {
        let browsers = Set(BrowserTarget.all.map(\.bundleID))
        return day.apps.filter {
            $0.value.seconds >= atLeast && kinds.kind(of: $0.key) == .unsorted
                && !browsers.contains($0.key) && !$0.key.contains("#") && !excluding.contains($0.key)
        }
        .sorted { ($0.value.seconds, $1.key) > ($1.value.seconds, $0.key) }
        .map { ($0.key, $0.value) }
    }

    static func text(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds / 60)
        if minutes < 60 { return "\(minutes)m" }
        return minutes % 60 == 0 ? "\(minutes / 60)h" : "\(minutes / 60)h \(minutes % 60)m"
    }
}
