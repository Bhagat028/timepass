import Foundation

/// What the user agreed with an AI that some time counts as. `task` nil and `day` nil
/// is a rule for the app or site. With `task` it holds only while a task of that name
/// is planned, and with `day` only for one stretch of that day.
public struct TimeLabel: Codable, Equatable {
    public let id: Int
    public let key: String
    public let name: String
    public let kind: ActivityKind
    public var task: String?
    public var day: String?
    /// Minutes since midnight.
    public var from: Int?
    public var to: Int?

    public init(
        id: Int, key: String, name: String, kind: ActivityKind, task: String? = nil,
        day: String? = nil, from: Int? = nil, to: Int? = nil
    ) {
        self.id = id; self.key = ActivityDay.plainKey(key); self.name = name; self.kind = kind
        self.task = task; self.day = day; self.from = from; self.to = to
    }
}

/// Every agreed label. They are laid over a day when it is read and never written into
/// it, so taking one back brings the recorded day back as it was.
public struct Labels: Codable, Equatable {
    public private(set) var next = 1
    public private(set) var all: [TimeLabel] = []

    public init() {}

    public mutating func add(_ make: (Int) -> TimeLabel) -> TimeLabel {
        let label = make(next)
        next += 1
        // The newest word on the very same time replaces the one before.
        all.removeAll {
            $0.key == label.key && $0.day == label.day && $0.from == label.from && $0.to == label.to
                && Self.same($0.task, label.task)
        }
        all.append(label)
        return label
    }

    public mutating func remove(_ id: Int) -> TimeLabel? {
        all.firstIndex { $0.id == id }.map { all.remove(at: $0) }
    }

    /// The rules that always hold, for `ActivityKinds.agreed`.
    public var rules: [String: ActivityKind] {
        Dictionary(all.filter { $0.task == nil && $0.day == nil }.map { ($0.key, $0.kind) }) { $1 }
    }

    private static func same(_ a: String?, _ b: String?) -> Bool {
        func id(_ name: String?) -> String? { name?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        return id(a) == id(b)
    }

    private typealias Window = (from: Date, to: Date, kind: ActivityKind, forTask: Bool)

    /// When something else than the rule holds for each app, the strongest last: one
    /// stretch says more than a task, and a newer label more than an older one.
    private func windows(_ day: String, plan: [PlannedTask], midnight: Date) -> [String: [Window]] {
        var found: [String: [Window]] = [:]
        func add(_ label: TimeLabel, _ from: Int, _ to: Int, forTask: Bool) {
            found[label.key, default: []].append(
                (
                    midnight.addingTimeInterval(Double(from) * 60),
                    midnight.addingTimeInterval(Double(to) * 60), label.kind, forTask
                ))
        }
        for label in all where label.day == nil && label.task != nil {
            plan.filter { Self.same($0.name, label.task) }.forEach { add(label, $0.start, $0.end, forTask: true) }
        }
        for label in all where label.day == day { add(label, label.from ?? 0, label.to ?? 24 * 60, forTask: false) }
        return found
    }

    /// What was answered to the panel at the time stands above a rule for the task.
    private static func holds(_ window: Window, for key: String) -> Bool {
        !window.forTask || !ActivityDay.isUsersWord(key)
    }

    /// The key an app's time is filed under at one moment.
    public func key(_ key: String, at moment: Date, plan: [PlannedTask], calendar: Calendar = .current) -> String {
        guard !all.isEmpty else { return key }
        let day = ActivityTracker.dayKey(moment, calendar: calendar)
        return windows(day, plan: plan, midnight: calendar.startOfDay(for: moment))[ActivityDay.plainKey(key)]?
            .last { $0.from <= moment && moment < $0.to && Self.holds($0, for: key) }.map { ActivityDay.labeledKey(key, $0.kind) } ?? key
    }

    /// The day with every label that holds on it.
    public func applied(to day: ActivityDay, plan: [PlannedTask], calendar: Calendar = .current) -> ActivityDay {
        guard !all.isEmpty, let first = day.segments.last else { return day }
        let byKey = windows(day.day, plan: plan, midnight: calendar.startOfDay(for: first.start))
        guard !byKey.isEmpty else { return day }
        var told = day
        told.segments = []
        for segment in day.segments {
            guard let windows = byKey[ActivityDay.plainKey(segment.key)] else { told.segments.append(segment); continue }
            let cuts = Set(
                windows.flatMap { [$0.from, $0.to] }.filter { $0 > segment.start && $0 < segment.end } + [segment.start, segment.end]
            ).sorted()
            for (start, end) in zip(cuts, cuts.dropFirst()) {
                let key =
                    windows.last { $0.from <= start && end <= $0.to && Self.holds($0, for: segment.key) }
                    .map { ActivityDay.labeledKey(segment.key, $0.kind) } ?? segment.key
                if let last = told.segments.last, last.key == key, last.end == start {
                    told.segments[told.segments.count - 1].end = end
                } else {
                    told.segments.append(ActivitySegment(key: key, start: start, end: end))
                }
                guard key != segment.key, var old = told.apps[segment.key] else { continue }
                let seconds = min(old.seconds, end.timeIntervalSince(start))
                old.seconds -= seconds
                told.apps[segment.key] = old.seconds > 0 ? old : nil
                told.apps[key, default: AppUse(name: old.name, seconds: 0)].seconds += seconds
            }
        }
        return told
    }
}

/// labels.json. Only the MCP server writes it; the panel reads it.
public struct LabelStore {
    private let url: URL

    public init(directory: URL) { url = directory.appendingPathComponent("labels.json") }

    /// Changes whenever the file does, and is nil without one.
    public var stamp: Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    /// nil: there is a file, but it cannot be read. It must then not be written over.
    public func read() -> Labels? {
        guard FileManager.default.fileExists(atPath: url.path) else { return Labels() }
        return (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(Labels.self, from: $0) }
    }

    public func load() -> Labels { read() ?? Labels() }

    public func save(_ labels: Labels) -> Bool {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        return (try? JSONEncoder().encode(labels).write(to: url, options: .atomic)) != nil
    }
}
