import Foundation

/// A planner other than Structured that the plan can be read from.
public enum PlanSource: String, CaseIterable {
    case calendar, reminders, todoist

    /// What the user calls it.
    public var name: String {
        switch self {
        case .calendar: return "Calendar"
        case .reminders: return "Reminders"
        case .todoist: return "Todoist"
        }
    }

    /// Whether a task can be ticked off there. An event in a calendar only ends.
    public var ticksOff: Bool { self != .calendar }
}

/// Tasks from those planners, in the shape the pages take. Everything here is
/// plain data in and out, so it can be tested without a calendar or a network.
public enum OutsidePlan {
    /// The length of a task whose planner gives a start and no end.
    public static let defaultMinutes = 30
    private static let color = "#6F9FC5"

    /// One task, or nil where the plan has no use for it: no name, or no time on a day.
    /// A task that runs past midnight ends with its day.
    public static func task(
        _ source: PlanSource, id: String, name: String?, start: Date, end: Date? = nil,
        done: Bool = false, color: String? = nil, calendar: Calendar = .current
    ) -> [String: Any]? {
        let title = (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, !id.isEmpty else { return nil }
        let clock = calendar.dateComponents([.hour, .minute, .weekday], from: start)
        let minute = (clock.hour ?? 0) * 60 + (clock.minute ?? 0)
        let asked = end.map { Int(($0.timeIntervalSince(start) / 60).rounded()) } ?? defaultMinutes
        guard asked > 0 else { return nil }
        let length = min(720, max(5, min(asked, 1440 - minute)))
        return [
            "id": "\(source.rawValue):\(id)", "name": title, "start": minute, "duration": length,
            "color": hex(color) ?? Self.color, "date": ActivityTracker.dayKey(start, calendar: calendar),
            // Sunday is 1 here and 0 in the page.
            "weekday": (clock.weekday ?? 1) - 1,
            "repeat": "none", "lane": "major", "scheduled": true, "emoji": "",
            "done": done, "completions": [String](), "subs": [[String: Any]](),
            "source": source.rawValue, "readOnly": true,
        ]
    }

    private static func hex(_ value: String?) -> String? {
        guard let value, value.range(of: "^#[0-9A-Fa-f]{6}$", options: .regularExpression) != nil else { return nil }
        return value
    }

    // MARK: - Todoist

    /// The tasks in one answer of Todoist's API, version 1: `{"results": [...]}` for
    /// what is open and `{"items": [...]}` for what was ticked off. Nil when the answer
    /// is not that. Only a task with a time of day is a task here; one with a date
    /// alone has no place on the clock.
    public static func todoistTasks(_ data: Data, done: Bool = false, calendar: Calendar = .current) -> [[String: Any]]? {
        guard let answer = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let rows = (answer["results"] ?? answer["items"]) as? [[String: Any]]
        else { return nil }
        return rows.compactMap { row -> [String: Any]? in
            guard let id = (row["id"] ?? row["task_id"]).map({ "\($0)" }),
                let due = row["due"] as? [String: Any],
                let start = todoistTime((due["datetime"] ?? due["date"]) as? String, calendar: calendar)
            else { return nil }
            var end: Date?
            if let length = row["duration"] as? [String: Any], length["unit"] as? String == "minute",
                let minutes = (length["amount"] as? NSNumber)?.doubleValue, minutes > 0
            {
                end = start.addingTimeInterval(minutes * 60)
            }
            return task(
                .todoist, id: id, name: row["content"] as? String, start: start, end: end,
                done: done || row["checked"] as? Bool == true, calendar: calendar)
        }
    }

    /// Where the next part of a long answer starts, if there is one.
    public static func todoistNext(_ data: Data) -> String? {
        let answer = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        let next = answer?["next_cursor"] as? String
        return next?.isEmpty == false ? next : nil
    }

    /// Todoist writes a time as `2025-02-12T12:00:00` where it follows the user from
    /// zone to zone, and with a `Z` at the end where it is fixed. A date alone is nil.
    static func todoistTime(_ text: String?, calendar: Calendar) -> Date? {
        guard var text, text.contains("T") else { return nil }
        let fixed = text.hasSuffix("Z")
        if fixed { text.removeLast() }
        // Without the parts of a second, which are there in some answers.
        text = String(text.prefix(19))
        let reader = DateFormatter()
        reader.locale = Locale(identifier: "en_US_POSIX")
        reader.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        reader.timeZone = fixed ? TimeZone(identifier: "UTC") : calendar.timeZone
        return reader.date(from: text)
    }

    // MARK: - One plan from many

    /// The plan with what other planners add to it. Where two planners hold the same
    /// task (the same name at the same time on the same day), the first one stays: a
    /// to-do list that also writes to a calendar must not plant two trees.
    public static func merged(_ lists: [[[String: Any]]]) -> [[String: Any]] {
        var seen = Set<String>()
        return lists.flatMap { $0 }.filter { task in
            guard let day = task["date"] as? String, let start = task["start"] as? Int,
                let name = task["name"] as? String, task["repeat"] as? String != "weekly"
            else { return true }
            return seen.insert("\(day) \(start) \(name.lowercased().trimmingCharacters(in: .whitespaces))").inserted
        }
    }
}
