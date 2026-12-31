import Foundation

public struct PlannedTask: Codable, Equatable {
    /// Minutes since midnight.
    public let start: Int
    public let end: Int
    public let name: String
    public let done: Bool
    /// The planner's colour, from which the pages pick the task's tree. Absent
    /// in plans saved before it was kept.
    public let color: String?

    public init(start: Int, end: Int, name: String, done: Bool, color: String? = nil) {
        self.start = start; self.end = end; self.name = name; self.done = done; self.color = color
    }

    /// The tasks that fall on `date`, in order, from the planner's own records.
    /// A weekly task recurs from its first day on and is ticked off day by day —
    /// the same rule as `matches` in index.html.
    public static func planned(
        _ tasks: [[String: Any]], on date: Date,
        calendar: Calendar = .current
    ) -> [PlannedTask] {
        let key = ActivityTracker.dayKey(date, calendar: calendar)
        // Sunday is 1 here and 0 in the page.
        let weekday = calendar.component(.weekday, from: date) - 1
        return tasks.compactMap { task -> PlannedTask? in
            guard let first = task["date"] as? String, let start = task["start"] as? Int,
                let length = task["duration"] as? Int, length > 0,
                task["scheduled"] as? Bool != false
            else { return nil }
            let weekly = task["repeat"] as? String == "weekly"
            guard weekly ? task["weekday"] as? Int == weekday && first <= key : first == key else { return nil }
            let done =
                weekly
                ? (task["completions"] as? [String] ?? []).contains(key)
                : task["done"] as? Bool ?? false
            return PlannedTask(
                start: start, end: start + length, name: task["name"] as? String ?? "Task", done: done,
                color: task["color"] as? String)
        }
        .sorted { $0.start < $1.start }
    }
}

/// Each day's plan as the panel last saw it, so that a report about last Tuesday
/// can still say what Tuesday was meant to be. Structured itself is not asked:
/// reading it needs a permission only the panel has.
public struct PlanStore {
    /// The days to come as the panel last saw them. One file, written whole: a task
    /// that was called off must not stay behind on a day of its own.
    public struct Upcoming: Codable, Equatable {
        public let saved: String
        public let days: [String: [PlannedTask]]

        public init(saved: String, days: [String: [PlannedTask]]) {
            self.saved = saved; self.days = days
        }
    }

    private let directory: URL
    private let firstDirectory: URL
    private let upcomingURL: URL

    public init(directory: URL) {
        self.directory = directory.appendingPathComponent("plans", isDirectory: true)
        firstDirectory = directory.appendingPathComponent("plans-first", isDirectory: true)
        upcomingURL = directory.appendingPathComponent("plans-upcoming.json")
    }

    private func url(_ day: String) -> URL { directory.appendingPathComponent("\(day).json") }

    public func load(day: String) -> [PlannedTask] { read(url(day)) ?? [] }

    /// The plan the day began with, before anything was moved. Nil for days from
    /// before it was kept.
    public func loadFirst(day: String) -> [PlannedTask]? {
        read(firstDirectory.appendingPathComponent("\(day).json"))
    }

    public func loadUpcoming() -> Upcoming? { read(upcomingURL) }

    public func saveUpcoming(_ upcoming: Upcoming) { write(upcoming, to: upcomingURL) }

    private func read<T: Decodable>(_ url: URL) -> T? {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private func write<T: Encodable>(_ value: T, to url: URL) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    /// Every day with a saved plan, oldest first.
    public func days() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [])
            .filter { $0.hasSuffix(".json") }.map { String($0.dropLast(5)) }.sorted()
    }

    public func save(_ plan: [PlannedTask], day: String) {
        // A day that already has a plan but no first one was under way before this was kept.
        let first = firstDirectory.appendingPathComponent("\(day).json"), files = FileManager.default
        if !files.fileExists(atPath: first.path), !files.fileExists(atPath: url(day).path) { write(plan, to: first) }
        write(plan, to: url(day))
    }
}

/// Screen time written out for a language model to read.
public enum TimeReport {
    public static func day(
        _ day: ActivityDay, kinds: ActivityKinds, plan: [PlannedTask],
        now: Date, calendar: Calendar = .current
    ) -> String {
        let isToday = day.day == ActivityTracker.dayKey(now, calendar: calendar)
        var lines = ["# \(day.day)\(isToday ? " (today, up to \(clock(now, calendar)))" : "")"]
        guard day.total >= 60 else {
            lines.append("No time recorded.")
            return (lines + planLines(day, kinds: kinds, plan: plan, now: now, calendar: calendar)).joined(separator: "\n")
        }
        lines += summary(day, kinds: kinds)
        lines += planLines(day, kinds: kinds, plan: plan, now: now, calendar: calendar)
        lines += timeline(day, kinds: kinds, calendar: calendar)
        return lines.joined(separator: "\n")
    }

    public static func lastHour(
        _ today: ActivityDay, kinds: ActivityKinds, now: Date,
        calendar: Calendar = .current
    ) -> String {
        let hour = today.slice(from: now.addingTimeInterval(-3600), to: now)
        guard hour.total >= 60 else { return "# Last hour\nNo time recorded." }
        return
            (["# Last hour, up to \(clock(now, calendar))"] + summary(hour, kinds: kinds)
            + timeline(hour, kinds: kinds, calendar: calendar)).joined(separator: "\n")
    }

    public static func days(_ days: [ActivityDay], kinds: ActivityKinds, calendar: Calendar = .current) -> String {
        let counted = days.filter { $0.total >= 60 }
        var lines = ["# \(days.count) days, \(counted.count) with records"]
        for day in days {
            lines.append(day.total < 60 ? "\(day.day): no record" : "\(day.day): \(amounts(day, kinds: kinds))")
        }
        guard !counted.isEmpty else { return lines.joined(separator: "\n") }
        let all = ActivityDay.merged(counted)
        lines.append("\nTogether:")
        lines += summary(all, kinds: kinds)
        if let worst = all.worstHour(kinds: kinds, calendar: calendar), worst.seconds >= 600 {
            lines.append(
                "Most distraction between \(DayReading.clock(worst.hour)) and \(DayReading.clock(worst.hour + 1)): "
                    + DayReading.text(worst.seconds))
        }
        return lines.joined(separator: "\n")
    }

    private static func amounts(_ day: ActivityDay, kinds: ActivityKinds) -> String {
        "total \(DayReading.text(day.total)) = work \(DayReading.text(day.seconds(.work, kinds: kinds)))"
            + ", planned break \(DayReading.text(day.seconds(.planned, kinds: kinds)))"
            + (day.seconds(.personal, kinds: kinds) >= 60 ? ", personal \(DayReading.text(day.seconds(.personal, kinds: kinds)))" : "")
            + ", distraction \(DayReading.text(day.seconds(.distraction, kinds: kinds)))"
            + ", not sorted \(DayReading.text(day.seconds(.unsorted, kinds: kinds)))"
    }

    private static func summary(_ day: ActivityDay, kinds: ActivityKinds) -> [String] {
        let top = day.apps.filter { $0.value.seconds >= 60 }
            .sorted { ($0.value.seconds, $1.key) > ($1.value.seconds, $0.key) }.prefix(15)
            .map { "- \(label($0.value.name)): \(DayReading.text($0.value.seconds)), \(word(kinds.kind(of: $0.key)))" }
        let beside = day.besideSeconds.filter { $0.value >= 60 }.sorted { ($0.value, $1.key) > ($1.value, $0.key) }
            .map { "- \(label(String($0.key.dropFirst(5)))): \(DayReading.text($0.value))" }
        return [amounts(day, kinds: kinds), "\nApps and websites:"] + top
            + (beside.isEmpty ? [] : ["\nVideo on another screen during the time above, not extra time:"] + beside)
    }

    private static func planLines(
        _ day: ActivityDay, kinds: ActivityKinds, plan: [PlannedTask],
        now: Date, calendar: Calendar
    ) -> [String] {
        guard !plan.isEmpty else { return ["\nPlan: none known"] }
        let parts = day.day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
            let midnight = calendar.date(
                from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
        else { return [] }
        return ["\nPlan, and what happened during each task:"]
            + plan.map { task in
                let from = midnight.addingTimeInterval(Double(task.start) * 60)
                let to = midnight.addingTimeInterval(Double(task.end) * 60)
                let did = ActivityKind.allCases.compactMap { kind -> String? in
                    let seconds = day.seconds(kind, kinds: kinds, from: from, to: to)
                    return seconds >= 60 ? "\(DayReading.text(seconds)) \(word(kind))" : nil
                }
                let result = from > now ? "not started yet" : did.isEmpty ? "nothing recorded at the Mac" : did.joined(separator: ", ")
                return "- \(clock(from, calendar))–\(clock(to, calendar)) \(label(task.name))\(task.done ? " [done]" : ""): \(result)"
            }
    }

    private static func timeline(_ day: ActivityDay, kinds: ActivityKinds, calendar: Calendar) -> [String] {
        let rows = day.log(shortest: 60)
        guard !rows.isEmpty else { return [] }
        return ["\nIn order:"]
            + rows.suffix(80).map {
                "- \(clock($0.start, calendar))–\(clock($0.end, calendar)) \(label(day.apps[$0.key]?.name ?? $0.key)) (\(word(kinds.kind(of: $0.key))))"
            }
    }

    static func word(_ kind: ActivityKind) -> String {
        switch kind {
        case .unsorted: return "not sorted"
        case .planned: return "planned break"
        case .work, .distraction, .personal: return kind.rawValue
        }
    }

    /// Names come from outside; a line break in one could pass for report text.
    static func label(_ name: String) -> String {
        String(name.split(whereSeparator: \.isNewline).joined(separator: " ").prefix(120))
    }

    private static func clock(_ date: Date, _ calendar: Calendar) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
}
