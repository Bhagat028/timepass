import AppKit
import EventKit
import FocusCore

/// Whether the Mac lets the app read a planner of its own.
enum PlanAccess {
    case allowed, denied, notAsked
}

/// The Mac's Calendar and Reminders, as far as the plan needs them. The tests put
/// their own here, so they need neither a calendar nor a permission.
protocol MacPlans: AnyObject {
    var onChange: (() -> Void)? { get set }
    func access(to source: PlanSource) -> PlanAccess
    func ask(for source: PlanSource, then: @escaping (Bool) -> Void)
    /// Events with a time of day, as tasks.
    func events(from: Date, to: Date) -> [[String: Any]]
    /// Reminders with a time of day, as tasks: the open ones and those ticked off.
    func reminders(from: Date, to: Date, then: @escaping ([[String: Any]]) -> Void)
}

/// Asks one address and hands back what came and its status. 0 is no answer at all.
typealias PlanFetch = (URLRequest, @escaping (Data?, Int) -> Void) -> Void

/// The plan as other planners hold it: the Mac's Calendar and Reminders, and Todoist.
/// Read only: nothing is ever written to any of them.
final class OutsidePlans {
    private static let todoist = "https://api.todoist.com/api/v1"
    /// A day back, for a task that began before midnight, and a week ahead.
    private static let daysBack = 1, daysAhead = 8
    private static let pages = 5

    private let defaults: UserDefaults
    private let onChange: () -> Void
    var mac: MacPlans = EventKitPlans() { didSet { mac.onChange = { [weak self] in self?.refresh() } } }
    var fetch: PlanFetch = { request, done in
        URLSession.shared.dataTask(with: request) { data, response, _ in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            DispatchQueue.main.async { done(data, status) }
        }.resume()
    }
    var todoistToken: () -> String? = { Secrets.todoistToken() } { didSet { knownToken = nil } }
    /// Asking the Keychain starts a process, and the plan is put together many times a
    /// minute. The answer is kept, and asked for again only when the planners are read.
    private var knownToken: String??
    private func token(fresh: Bool = false) -> String? {
        if fresh || knownToken == nil { knownToken = .some(todoistToken()) }
        return knownToken ?? nil
    }

    private var tasks = [PlanSource: [[String: Any]]]()
    private var notes = [PlanSource: String]()
    private var timer: Timer?
    /// Counts the reads, so a slow answer to an old question is dropped.
    private var round = 0

    init(defaults: UserDefaults = .standard, onChange: @escaping () -> Void) {
        self.defaults = defaults
        self.onChange = onChange
        mac.onChange = { [weak self] in self?.refresh() }
    }

    // MARK: - Which planners

    func isOn(_ source: PlanSource) -> Bool {
        source == .todoist ? token() != nil : defaults.bool(forKey: "planFrom.\(source.rawValue)")
    }

    /// Turns the Mac's Calendar or Reminders on or off. Turning one on asks the Mac
    /// for it the first time; `then` says whether it is on afterwards.
    func turn(_ source: PlanSource, on: Bool, then: @escaping (Bool) -> Void = { _ in }) {
        guard source != .todoist else { return }
        let set: (Bool) -> Void = { [weak self] value in
            self?.defaults.set(value, forKey: "planFrom.\(source.rawValue)")
            self?.refresh()
            then(value)
        }
        guard on else { return set(false) }
        switch mac.access(to: source) {
        case .allowed: set(true)
        case .denied: set(false)
        case .notAsked: mac.ask(for: source) { allowed in DispatchQueue.main.async { set(allowed) } }
        }
    }

    func access(to source: PlanSource) -> PlanAccess { mac.access(to: source) }

    /// Every task of the planners that are on. To-do lists come before the calendar:
    /// where both hold a task, the one that can be ticked off stays.
    var projectedTasks: [[String: Any]] {
        [PlanSource.todoist, .reminders, .calendar].flatMap { isOn($0) ? tasks[$0] ?? [] : [] }
    }

    /// One line for the menu.
    func status(of source: PlanSource) -> String {
        if source != .todoist, mac.access(to: source) == .denied { return "Not allowed. Change it in System Settings" }
        guard isOn(source) else { return source == .todoist ? "Not connected" : "Off" }
        if let note = notes[source] { return note }
        let count = tasks[source]?.count ?? 0
        return "\(count) \(count == 1 ? "task" : "tasks") with a time"
    }

    // MARK: - Reading

    func start() {
        refresh()
        // Todoist says nothing when it changes, so it is asked.
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in self?.refresh() }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func refresh() {
        round += 1
        let round = self.round, today = Calendar.current.startOfDay(for: Date())
        // Asked first: whether Todoist is on at all follows from it.
        let todoist = token(fresh: true)
        let from = today.addingTimeInterval(Double(-Self.daysBack) * 86400), to = today.addingTimeInterval(Double(Self.daysAhead) * 86400)
        for source in PlanSource.allCases where !isOn(source) {
            tasks[source] = nil
            notes[source] = nil
        }
        if isOn(.calendar), mac.access(to: .calendar) == .allowed { tasks[.calendar] = mac.events(from: from, to: to) }
        if isOn(.reminders), mac.access(to: .reminders) == .allowed {
            mac.reminders(from: from, to: to) { [weak self] found in
                DispatchQueue.main.async {
                    guard let self, self.round == round else { return }
                    self.tasks[.reminders] = found
                    self.onChange()
                }
            }
        }
        if let todoist { readTodoist(todoist, today: today, round: round) }
        onChange()
    }

    /// What is open, part by part, and then what was ticked off today.
    private func readTodoist(_ token: String, today: Date, round: Int) {
        var found = [[String: Any]]()
        func failed(_ status: Int) {
            guard self.round == round else { return }
            notes[.todoist] = status == 401 || status == 403 ? "Todoist does not accept the token" : "Todoist could not be reached"
            onChange()
        }
        func ask(_ path: String, _ query: [URLQueryItem], done: Bool, part: Int, then: @escaping () -> Void) {
            var address = URLComponents(string: Self.todoist + path)!
            address.queryItems = query
            var request = URLRequest(url: address.url!, timeoutInterval: 15)
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            fetch(request) { [weak self] data, status in
                guard let self, self.round == round else { return }
                guard status == 200, let data, let tasks = OutsidePlan.todoistTasks(data, done: done) else {
                    // What was ticked off is an extra: without it the open tasks still stand.
                    return done ? then() : failed(status)
                }
                found += tasks
                if let next = OutsidePlan.todoistNext(data), part < Self.pages {
                    let rest = query.filter { $0.name != "cursor" } + [URLQueryItem(name: "cursor", value: next)]
                    ask(path, rest, done: done, part: part + 1, then: then)
                } else {
                    then()
                }
            }
        }
        let stamp = ISO8601DateFormatter()
        ask("/tasks", [URLQueryItem(name: "limit", value: "200")], done: false, part: 1) {
            ask(
                "/tasks/completed/by_completion_date",
                [
                    URLQueryItem(name: "since", value: stamp.string(from: today)),
                    URLQueryItem(name: "until", value: stamp.string(from: today.addingTimeInterval(86400))),
                    URLQueryItem(name: "limit", value: "200"),
                ], done: true, part: 1
            ) {
                guard self.round == round else { return }
                self.tasks[.todoist] = OutsidePlan.merged([found])
                self.notes[.todoist] = nil
                self.onChange()
            }
        }
    }
}

// MARK: - The Mac's own planners

/// Calendar and Reminders through EventKit, which is where the Mac asks the user.
final class EventKitPlans: MacPlans {
    private let store = EKEventStore()
    var onChange: (() -> Void)?

    init() {
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            self?.onChange?()
        }
    }

    private func kind(_ source: PlanSource) -> EKEntityType { source == .reminders ? .reminder : .event }

    func access(to source: PlanSource) -> PlanAccess {
        let status = EKEventStore.authorizationStatus(for: kind(source))
        if #available(macOS 14.0, *), status == .fullAccess { return .allowed }
        switch status {
        case .authorized: return .allowed
        case .notDetermined: return .notAsked
        default: return .denied
        }
    }

    func ask(for source: PlanSource, then: @escaping (Bool) -> Void) {
        // In front, or the Mac's question opens behind everything else.
        NSApp.activate(ignoringOtherApps: true)
        if #available(macOS 14.0, *) {
            if source == .reminders {
                store.requestFullAccessToReminders { allowed, _ in then(allowed) }
            } else {
                store.requestFullAccessToEvents { allowed, _ in then(allowed) }
            }
        } else {
            store.requestAccess(to: kind(source)) { allowed, _ in then(allowed) }
        }
    }

    func events(from: Date, to: Date) -> [[String: Any]] {
        store.events(matching: store.predicateForEvents(withStart: from, end: to, calendars: nil)).compactMap { event in
            // A whole day is no task, and neither is a meeting that was called off or turned down.
            guard !event.isAllDay, event.status != .canceled,
                event.attendees?.first(where: \.isCurrentUser)?.participantStatus != .declined,
                let start = event.startDate, let id = event.eventIdentifier
            else { return nil }
            // One that repeats has one id for all its days.
            return OutsidePlan.task(
                .calendar, id: "\(id)@\(Int(start.timeIntervalSince1970))", name: event.title,
                start: start, end: event.endDate, color: hex(event.calendar?.cgColor))
        }
    }

    func reminders(from: Date, to: Date, then: @escaping ([[String: Any]]) -> Void) {
        func task(_ reminder: EKReminder) -> [String: Any]? {
            // Only one with a time of day has a place on the clock.
            guard let due = reminder.dueDateComponents, due.hour != nil, let start = Calendar.current.date(from: due),
                start >= from, start < to
            else { return nil }
            return OutsidePlan.task(
                .reminders, id: reminder.calendarItemIdentifier, name: reminder.title, start: start,
                done: reminder.isCompleted, color: hex(reminder.calendar?.cgColor))
        }
        let open = store.predicateForIncompleteReminders(withDueDateStarting: from, ending: to, calendars: nil)
        let ticked = store.predicateForCompletedReminders(withCompletionDateStarting: from, ending: to, calendars: nil)
        store.fetchReminders(matching: open) { [store] first in
            store.fetchReminders(matching: ticked) { second in
                then(OutsidePlan.merged([((first ?? []) + (second ?? [])).compactMap(task)]))
            }
        }
    }

    private func hex(_ color: CGColor?) -> String? {
        guard let color, let plain = NSColor(cgColor: color)?.usingColorSpace(.sRGB) else { return nil }
        return String(
            format: "#%02X%02X%02X", Int((plain.redComponent * 255).rounded()),
            Int((plain.greenComponent * 255).rounded()), Int((plain.blueComponent * 255).rounded()))
    }
}
