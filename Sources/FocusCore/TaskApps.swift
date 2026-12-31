import Foundation

/// Which apps and sites belong to a planned task, in the user's own words. Time in
/// any other one during the task counts against it. A task that was never given
/// its apps is judged by distractions alone.
public struct TaskApps: Codable, Equatable {
    public struct Entry: Codable, Equatable {
        public var keys: Set<String>
        /// Days before this one were lived without the choice, and are not judged by it.
        public let since: String
    }

    private var byTask: [String: Entry] = [:]

    /// Places passed through on the way to anything: never held against a task. A
    /// browser is one too, as it only stands here when its site could not be read.
    public static let neutral = Set(
        [
            "com.apple.finder", "com.apple.systempreferences", "com.leomehlig.today",
            "com.bhagat.timepasspanel",
        ] + BrowserTarget.all.map(\.bundleID))

    public init() {}

    private static func id(_ task: String) -> String {
        task.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// Nil when the task was not given its apps by `day`.
    public func keys(for task: String, on day: String) -> Set<String>? {
        guard let entry = byTask[Self.id(task)], entry.since <= day else { return nil }
        return entry.keys
    }

    public mutating func set(_ keys: Set<String>, for task: String, on day: String) {
        byTask[Self.id(task)] = Entry(keys: Set(keys.map(ActivityDay.plainKey)), since: byTask[Self.id(task)]?.since ?? day)
    }

    /// What time in an app counts as while a task is planned.
    public func kind(of key: String, during task: String?, on day: String, kinds: ActivityKinds) -> ActivityKind {
        let usual = kinds.kind(of: key), plain = ActivityDay.plainKey(key)
        guard !Self.neutral.contains(plain), !ActivityDay.isUsersWord(key) else { return usual }
        // Personal time is no work on a task, unless this very time was called personal.
        if usual == .personal, let task {
            return keys(for: task, on: day)?.contains(plain) == true ? .work : .distraction
        }
        guard let task, usual != .planned, let own = keys(for: task, on: day) else { return usual }
        return own.contains(plain) ? .work : .distraction
    }
}

/// What a planned task left behind once its time was over.
public struct TaskTree: Equatable {
    public let name: String
    public let minutes: Int
    public let color: String
    public let dead: Bool

    public init(name: String, minutes: Int, color: String, dead: Bool) {
        self.name = name; self.minutes = minutes; self.color = color; self.dead = dead
    }
}

extension ActivityDay {
    /// One tree for each task that is over by `minute`. A task spent away from the
    /// Mac was not seen, so it has a tree only if it was ticked off. The panel asks
    /// the same of the same slots, in `plantings` in garden.js: change both.
    public func trees(
        plan: [PlannedTask], taskApps: TaskApps, kinds: ActivityKinds, until minute: Int = 24 * 60,
        calendar: Calendar = .current
    ) -> [TaskTree] {
        let slots = Array(self.slots(kinds: kinds, plan: plan, taskApps: taskApps, calendar: calendar))
        return plan.filter { task in
            if task.done { return true }
            guard task.end <= minute else { return false }
            return stride(from: task.start + Self.slotMinutes / 2, to: task.end, by: Self.slotMinutes)
                .contains { slots.indices.contains($0 / Self.slotMinutes) && slots[$0 / Self.slotMinutes] != "." }
        }.map {
            TaskTree(
                name: $0.name, minutes: $0.end - $0.start, color: $0.color ?? "",
                dead: Self.killsTree(slots, start: $0.start, end: $0.end))
        }
    }
}
