import Foundation

/// The MCP tools that say what time counts as. Reading them changes nothing; a label
/// is saved only with the user's agreement, and every one can be taken back.
struct LabelTools {
    struct Problem: Error { let text: String }

    let store: LabelStore
    let kinds: ActivityKinds
    let now: Date
    let calendar: Calendar
    /// A day with its labels, and its plan.
    let day: (String) -> ActivityDay
    let plan: (String) -> [PlannedTask]

    private static let words: [String: ActivityKind] = [
        "work": .work, "distraction": .distraction, "personal": .personal, "planned break": .planned,
    ]
    static let labels = ["work", "distraction", "personal", "planned break"]
    /// The same app again after less than this is still one stretch.
    private static let pause: TimeInterval = 900
    private static let shown = 40

    private func dates(_ count: Int) -> [String] {
        (0..<count).compactMap { calendar.date(byAdding: .day, value: -$0, to: now) }
            .map { ActivityTracker.dayKey($0, calendar: calendar) }
    }

    private func clock(_ date: Date) -> String {
        let c = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    private func clock(_ minute: Int) -> String { String(format: "%02d:%02d", minute / 60, minute % 60) }

    /// An app by its key or, where only one has it, by its name.
    private func find(_ app: String) throws -> (key: String, name: String) {
        var names: [String: String] = [:]
        for date in dates(28) {
            for (key, use) in day(date).apps {
                let plain = ActivityDay.plainKey(key)
                if names[plain] == nil { names[plain] = use.name.components(separatedBy: " · ")[0] }
            }
        }
        if let name = names[app] { return (app, name) }
        let same = names.filter { $0.value.lowercased() == app.lowercased() }
        if same.count == 1, let one = same.first { return (one.key, one.value) }
        throw Problem(
            text: same.isEmpty
                ? "No app or site \"\(TimeReport.label(app))\" in the last 28 days. Use the id in square brackets from get_stretches."
                : "More than one app has that name: \(same.keys.sorted().joined(separator: ", ")). Use one of these ids.")
    }

    // MARK: - Reading

    func stretches(_ arguments: [String: Any]) throws -> String {
        let count = min(28, max(1, arguments["days"] as? Int ?? 7))
        let app = try (arguments["app"] as? String).map(find)
        var lines: [String] = [], totals: [String: TimeInterval] = [:], hidden = 0
        for date in dates(count) {
            let told = day(date), log = told.log(shortest: 60), plan = self.plan(date)
            var runs: [(key: String, first: Int, last: Int, seconds: TimeInterval)] = []
            for (index, row) in log.enumerated() {
                let plain = ActivityDay.plainKey(row.key)
                guard app.map({ $0.key == plain }) ?? (kinds.kind(of: row.key) == .unsorted && !TaskApps.neutral.contains(plain)) else {
                    continue
                }
                let length = row.end.timeIntervalSince(row.start)
                totals[plain, default: 0] += length
                if let at = runs.lastIndex(where: { $0.key == row.key }), row.start.timeIntervalSince(log[runs[at].last].end) <= Self.pause
                {
                    runs[at].last = index
                    runs[at].seconds += length
                } else {
                    runs.append((row.key, index, index, length))
                }
            }
            for run in runs.reversed() where run.seconds >= 120 {
                guard lines.count < Self.shown else { hidden += 1; continue }
                let start = log[run.first].start, end = log[run.last].end
                let midnight = calendar.startOfDay(for: start)
                let tasks = plan.filter {
                    midnight.addingTimeInterval(Double($0.start) * 60) < end && midnight.addingTimeInterval(Double($0.end) * 60) > start
                }.map { TimeReport.label($0.name) }
                func beside(_ rows: ArraySlice<ActivitySegment>, _ word: String) -> String? {
                    let row = word == "before" ? rows.last { $0.key != run.key } : rows.first { $0.key != run.key }
                    return row.map {
                        "\(word) it \(TimeReport.label(told.apps[$0.key]?.name ?? $0.key)) (\(TimeReport.word(kinds.kind(of: $0.key))))"
                    }
                }
                let around = [
                    tasks.isEmpty ? "no task planned" : "planned: \(tasks.joined(separator: ", "))",
                    beside(log[..<run.first], "before"), beside(log[(run.last + 1)...], "after"),
                ].compactMap { $0 }
                lines.append(
                    "- \(date) \(clock(start))–\(clock(end)) \(TimeReport.label(told.apps[run.key]?.name ?? run.key)) [\(ActivityDay.plainKey(run.key))], "
                        + "\(DayReading.text(run.seconds)), now \(TimeReport.word(kinds.kind(of: run.key))); \(around.joined(separator: "; "))"
                )
            }
        }
        let what = app.map { TimeReport.label($0.name) } ?? "Time that is not sorted yet"
        guard !lines.isEmpty else { return "# \(what), last \(count) days\nNothing of 2 minutes or more." }
        let top = totals.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(15).map { "\($0.key) \(DayReading.text($0.value))" }
        return
            (["# \(what), last \(count) days, newest first", "In all: \(top.joined(separator: ", "))"] + lines
            + (hidden > 0 ? ["\(hidden) more not shown; ask for fewer days or one app."] : [])).joined(separator: "\n")
    }

    func list() -> String {
        guard let saved = store.read() else { return "The saved labels could not be read." }
        let own = kinds.overrides.sorted { $0.key < $1.key }.map { "- [\($0.key)] is \(TimeReport.word($0.value))" }
        return
            (["# Labels agreed through an AI"] + (saved.all.isEmpty ? ["None."] : saved.all.map { "- \($0.id): \(tell($0))" })
            + ["", "# Chosen by the user in Timepass (cannot be changed here)"] + (own.isEmpty ? ["None."] : own)).joined(separator: "\n")
    }

    private func tell(_ label: TimeLabel) -> String {
        let what = "\(TimeReport.label(label.name)) [\(label.key)] is \(TimeReport.word(label.kind))"
        if let task = label.task { return "\(what) during the task \"\(TimeReport.label(task))\"" }
        if let day = label.day { return "\(what) on \(day), \(clock(label.from ?? 0))–\(clock(label.to ?? 24 * 60))" }
        return "\(what) always"
    }

    // MARK: - Changing

    private static func minute(_ text: Any?) -> Int? {
        guard let text = text as? String, text.range(of: #"^\d{1,2}:\d{2}$"#, options: .regularExpression) != nil else { return nil }
        let parts = text.split(separator: ":").compactMap { Int($0) }
        let minute = parts[0] * 60 + parts[1]
        return parts[1] < 60 && minute <= 24 * 60 ? minute : nil
    }

    func set(_ arguments: [String: Any]) throws -> String {
        guard arguments["user_agreed"] as? Bool == true else {
            throw Problem(text: "Not saved. Show the user this label first, and call again with user_agreed true only after they said yes.")
        }
        guard let kind = Self.words[arguments["label"] as? String ?? ""] else {
            throw Problem(text: "label must be one of: \(Self.labels.joined(separator: ", "))")
        }
        guard let app = arguments["app"] as? String else { throw Problem(text: "Missing app") }
        let (key, name) = try find(app)
        var label = TimeLabel(id: 0, key: key, name: name, kind: kind), effect = ""
        switch arguments["applies_to"] as? String {
        case "always":
            if let own = kinds.overrides[key] {
                throw Problem(
                    text:
                        "Not saved. The user chose \(TimeReport.word(own)) for \(TimeReport.label(name)) in Timepass, and that wins. They can change it there, on the Topics page. A task or one stretch can still get its own label here."
                )
            }
        case "task":
            guard let task = (arguments["task"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !task.isEmpty,
                task.count <= 200
            else {
                throw Problem(text: "Missing task: the name of the planned task")
            }
            label.task = task
        case "stretch":
            guard let date = arguments["date"] as? String, dates(28).contains(date) else {
                throw Problem(text: "date must be one of the last 28 days, like \(ActivityTracker.dayKey(now, calendar: calendar))")
            }
            guard let from = Self.minute(arguments["from"]), let to = Self.minute(arguments["to"]), from < to else {
                throw Problem(text: "from and to must be times like 14:05, from before to")
            }
            label.day = date
            label.from = from
            label.to = to
            let told = day(date)
            guard let any = told.segments.last else { throw Problem(text: "Nothing is recorded on \(date).") }
            let midnight = calendar.startOfDay(for: any.start)
            let seconds = told.slice(from: midnight.addingTimeInterval(Double(from) * 60), to: midnight.addingTimeInterval(Double(to) * 60))
                .apps.filter { ActivityDay.plainKey($0.key) == key }.values.reduce(0) { $0 + $1.seconds }
            guard seconds > 0 else { throw Problem(text: "\(TimeReport.label(name)) was not used on \(date) between those times.") }
            effect = " That is \(seconds < 60 ? "under a minute" : DayReading.text(seconds)) of recorded time."
        default: throw Problem(text: "applies_to must be always, task or stretch")
        }
        guard var saved = store.read() else { throw Problem(text: "Not saved. The file with the labels is damaged and was left alone.") }
        let new = saved.add {
            TimeLabel(id: $0, key: key, name: name, kind: kind, task: label.task, day: label.day, from: label.from, to: label.to)
        }
        guard store.save(saved) else { throw Problem(text: "Not saved. The file could not be written.") }
        return "Saved as label \(new.id): \(tell(new)).\(effect) undo_label with id \(new.id) takes it back."
    }

    func undo(_ arguments: [String: Any]) throws -> String {
        guard let id = arguments["id"] as? Int else { throw Problem(text: "Missing id, see list_labels") }
        guard var saved = store.read() else { throw Problem(text: "The file with the labels is damaged and was left alone.") }
        guard let gone = saved.remove(id) else { throw Problem(text: "There is no label \(id), see list_labels") }
        guard store.save(saved) else { throw Problem(text: "The file could not be written.") }
        return "Taken back: \(tell(gone)). That time counts as it did before."
    }
}
