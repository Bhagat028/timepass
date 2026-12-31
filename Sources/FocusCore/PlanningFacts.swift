import Foundation
import JavaScriptCore

/// The facts an AI plans a day or a week with. They are worked out by the scripts the
/// pages use (habits.js, told by planner.js), so that both always give the same numbers.
public struct PlanningFacts {
    /// In the order they need each other.
    public static let files = ["story", "habits", "planner"]
    private static let lookBack = 28

    private let scripts: [URL]
    private let topics: (String) -> Topic

    public init(scripts: [URL], topics: @escaping (String) -> Topic) {
        self.scripts = scripts
        self.topics = topics
    }

    /// nil: a script is missing or failed.
    public func report(
        activity: (String) -> ActivityDay, plans: PlanStore, kinds: ActivityKinds, now: Date,
        calendar: Calendar = .current
    ) -> String? {
        let today = ActivityTracker.dayKey(now, calendar: calendar)
        let dates = (0...Self.lookBack).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: now) }
        var days: [[String: Any]] = [], plan: [String: Any] = [:], first: [String: Any] = [:]
        for date in dates {
            let key = ActivityTracker.dayKey(date, calendar: calendar)
            let rows = activity(key).rows(kinds: kinds, topics: topics, midnight: calendar.startOfDay(for: date))
            if !rows.isEmpty { days.append(["day": key, "rows": rows]) }
            plan[key] = Self.tasks(plans.load(day: key))
            first[key] = plans.loadFirst(day: key).map(Self.tasks)
        }
        var input: [String: Any] = [
            "today": today, "now": now.timeIntervalSince(calendar.startOfDay(for: now)) / 60,
            "days": days, "plans": plan, "first": first,
        ]
        if let upcoming = plans.loadUpcoming() {
            input["upcoming"] = ["saved": upcoming.saved, "days": upcoming.days.mapValues(Self.tasks)] as [String: Any]
        }
        return run(input)
    }

    private static func tasks(_ plan: [PlannedTask]) -> [[String: Any]] {
        plan.map { ["start": $0.start, "end": $0.end, "name": $0.name, "done": $0.done] }
    }

    private func run(_ input: [String: Any]) -> String? {
        guard scripts.count == Self.files.count, let context = JSContext() else { return nil }
        context.exceptionHandler = { context, error in context?.exception = error }
        context.evaluateScript("var window = globalThis;")
        for script in scripts {
            guard let source = try? String(contentsOf: script, encoding: .utf8) else { return nil }
            context.evaluateScript(source)
        }
        let told = context.objectForKeyedSubscript("Planner")?.invokeMethod("report", withArguments: [input])
        guard context.exception == nil, let told, told.isString else { return nil }
        return told.toString()
    }
}

extension ActivityDay {
    /// The day as the scripts read it: every visit in order, in minutes since midnight.
    public func rows(kinds: ActivityKinds, topics: (String) -> Topic, midnight: Date) -> [[String: Any]] {
        segments.map { segment in
            // Time from before its websites could be read.
            let browser = BrowserTarget.all.contains { $0.bundleID == segment.key }
            let name = apps[segment.key]?.name ?? segment.key
            let minutes = [segment.start, segment.end].map { ($0.timeIntervalSince(midnight) / 6).rounded() / 10 }
            return [
                "key": segment.key, "name": browser ? "\(name) (site unknown)" : name,
                "kind": kinds.kind(of: segment.key).rawValue, "topic": topics(segment.key).rawValue,
                "start": minutes[0], "end": minutes[1],
            ]
        }
    }
}
