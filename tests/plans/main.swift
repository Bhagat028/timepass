import AppKit
import FocusCore
import WebKit

// Plans from other planners, with the app's own code: a made-up calendar, made-up
// reminders and a made-up Todoist are read, joined with the plan, and the panel must
// then show the right task. No real calendar, permission, keychain or network is used.

let repo = URL(fileURLWithPath: CommandLine.arguments[1]), home = CommandLine.arguments[2]
// Without this the test would write into the real app's data.
guard BlockStore.defaultDirectory.path.hasPrefix(home) || BlockStore.defaultDirectory.path.hasPrefix("/private" + home) else {
    print("FAIL  the data folder is not the spare one: \(BlockStore.defaultDirectory.path)")
    exit(1)
}

let calendar = Calendar.current, launched = Date(), midnight = calendar.startOfDay(for: launched)
let minuteNow = Int(launched.timeIntervalSince(midnight) / 60)
guard (6...1433).contains(minuteNow) else {
    print("A task that is on now needs a few minutes on each side of it. Run this between 12:06am and 11:53pm.")
    exit(1)
}
let tomorrow = midnight.addingTimeInterval(86400 + 9 * 3600)
let startedAt = midnight.addingTimeInterval(Double(minuteNow - 5) * 60)

_ = NSApplication.shared
let defaults = UserDefaults.standard
// The spare home does not cover settings. These are kept under the test's own name,
// and must not be there for the next run.
let settings = ProcessInfo.processInfo.processName
defaults.removePersistentDomain(forName: settings)
defaults.set(0, forKey: "dayStartMin")
defaults.set(1440, forKey: "dayEndMin")
let app = AppDelegate()
app.beep = {}

// MARK: - Helpers

func wait(_ seconds: TimeInterval = 0.05, until ready: () -> Bool = { false }) {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end, !ready() { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
}

/// Runs a script whose last value is anything JSON can hold.
func ask(_ script: String) -> Any? {
    var answer: Any?, done = false
    app.webView.evaluateJavaScript(script) { value, error in
        if let error { check(false, "script ran: \(error.localizedDescription)") }
        answer = value
        done = true
    }
    wait(10) { done }
    return answer
}
func text(_ id: String) -> String { ask("document.getElementById('\(id)').textContent") as? String ?? "(nothing)" }
/// The names of the tasks from one planner that the page was last handed.
func onPage(_ source: String) -> [String] {
    (ask("HANDED.filter(task => task.source === '\(source)').map(task => task.name).sort()") as? [String]) ?? ["(no answer)"]
}
func buttons() -> [String] {
    (ask("[...document.querySelectorAll('#gardenAnswers button')].map(button => button.textContent)") as? [String]) ?? []
}
/// Lets what was asked for come back, and the page draw it.
func settle() {
    wait(0.4)
    _ = ask("true")
}

// MARK: - A made-up Mac and a made-up Todoist

final class FakeMac: MacPlans {
    var onChange: (() -> Void)?
    var answers: [PlanSource: Bool] = [.calendar: true, .reminders: false]
    var asked = [PlanSource](), given = [PlanSource: Bool]()
    var eventList = [[String: Any]](), reminderList = [[String: Any]]()

    func access(to source: PlanSource) -> PlanAccess { given[source].map { $0 ? .allowed : .denied } ?? .notAsked }
    func ask(for source: PlanSource, then: @escaping (Bool) -> Void) {
        asked.append(source)
        given[source] = answers[source] ?? false
        then(given[source]!)
    }
    func events(from: Date, to: Date) -> [[String: Any]] { eventList }
    func reminders(from: Date, to: Date, then: @escaping ([[String: Any]]) -> Void) { then(reminderList) }
}

func stamp(_ date: Date) -> String {
    let writer = DateFormatter()
    writer.locale = Locale(identifier: "en_US_POSIX")
    writer.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
    return writer.string(from: date)
}
func json(_ value: Any) -> Data { try! JSONSerialization.data(withJSONObject: value) }
func todo(_ id: String, _ name: String, _ start: Date?, minutes: Int? = nil) -> [String: Any] {
    [
        "id": id, "content": name, "checked": false,
        "due": start.map { ["date": stamp($0), "is_recurring": false, "lang": "en", "string": "today"] as [String: Any] } ?? NSNull(),
        "duration": minutes.map { ["amount": $0, "unit": "minute"] as [String: Any] } ?? NSNull(),
    ]
}

/// Todoist as its API answers, with every question it was asked kept.
final class FakeTodoist {
    var status = 200
    var open: [[[String: Any]]] = [[]]  // one list for each part of the answer
    var ticked = [[String: Any]]()
    var requests = [URLRequest]()

    func fetch(_ request: URLRequest, _ done: @escaping (Data?, Int) -> Void) {
        requests.append(request)
        let address = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!
        let cursor = address.queryItems?.first { $0.name == "cursor" }?.value
        var answer: Data?
        if status == 200, address.path == "/api/v1/tasks" {
            let part = cursor.flatMap { Int($0.dropFirst(4)) } ?? 0
            let next: Any = part + 1 < open.count ? "part\(part + 1)" : NSNull()
            answer = json(["results": open[part], "next_cursor": next])
        } else if status == 200, address.path == "/api/v1/tasks/completed/by_completion_date" {
            answer = json(["items": ticked, "next_cursor": NSNull()])
        } else if status != 0 {
            answer = json(["error": "Unauthorized", "error_code": 477])
        }
        let status = self.status
        DispatchQueue.main.async { done(answer, status) }
    }
}

let mac = FakeMac(), todoist = FakeTodoist()
var token: String? = nil
app.outsidePlans.mac = mac
app.outsidePlans.fetch = todoist.fetch
app.outsidePlans.todoistToken = { token }

let config = WKWebViewConfiguration()
config.websiteDataStore = .nonPersistent()
config.setURLSchemeHandler(AppIcons(), forURLScheme: AppIcons.scheme)
config.userContentController.addUserScript(
    WKUserScript(
        source: """
            window.PAGE_ERRORS = [];
            window.addEventListener('error', e => e.message && PAGE_ERRORS.push(e.message));
            window.TIMEPASS_PROPS = {dayStartMin: 0, dayEndMin: 1440}; window.TIMEPASS_PANEL = 380;
            // Keeps what the app hands the page, on its way in.
            window.HANDED = [];
            let take = null;
            Object.defineProperty(window, '__tpSetTasks', {set: value => { take = value; }, get: () => take && (value => { window.HANDED = value; return take(value); })});
            document.documentElement.classList.add('embed', 'framed');
            """, injectionTime: .atDocumentStart, forMainFrameOnly: true))
app.webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 900), configuration: config)
app.webView.loadFileURL(repo.appendingPathComponent("index.html"), allowingReadAccessTo: repo)
wait(15) { !app.webView.isLoading && app.webView.estimatedProgress >= 1 }
check(ask("typeof window.__tpSetTasks") as? String == "function", "the panel loads")

// MARK: - Calendar

print("\nNothing connected")
app.outsidePlans.refresh()
settle()
equal(app.outsidePlans.projectedTasks.count, 0, "no planner is on, so none adds a task")
equal(todoist.requests.count, 0, "and Todoist is not asked without a token")
check(mac.asked.isEmpty, "nor the Mac for a permission")

print("\nThe calendar is turned on")
mac.eventList = [
    OutsidePlan.task(
        .calendar, id: "now", name: "Design review", start: startedAt, end: startedAt.addingTimeInterval(1800), color: "#FF9600")!,
    OutsidePlan.task(.calendar, id: "next", name: "Dentist", start: tomorrow, end: tomorrow.addingTimeInterval(3600))!,
]
var isOn: Bool?
app.outsidePlans.turn(.calendar, on: true) { isOn = $0 }
settle()
equal(mac.asked, [.calendar], "the Mac is asked once, for the calendar only")
equal(isOn, true, "allowed, it is on")
equal(onPage("calendar"), ["Dentist", "Design review"], "the panel gets the events as tasks")
equal(app.plannedTask?.name, "Design review", "the event that is on now is the task that is on")
equal(text("gardenDoing"), "Design review", "and the widget names it")
equal(buttons().filter { $0.hasPrefix("Tick") || $0 == "Done" }, [], "an event has nothing to tick off: it just ends")
equal(app.outsidePlans.status(of: .calendar), "2 tasks with a time", "the menu says how many it holds")

print("\nThe calendar changes")
mac.eventList.removeLast()
mac.onChange?()
settle()
equal(onPage("calendar"), ["Design review"], "an event taken out of the calendar leaves the panel")

// MARK: - Reminders, which the Mac does not allow

print("\nReminders are asked for and not given")
mac.reminderList = [OutsidePlan.task(.reminders, id: "r1", name: "Call the bank", start: tomorrow)!]
isOn = nil
app.outsidePlans.turn(.reminders, on: true) { isOn = $0 }
settle()
equal(isOn, false, "not allowed, it stays off")
equal(onPage("reminders"), [], "and nothing of it reaches the panel")
equal(app.outsidePlans.status(of: .reminders), "Not allowed. Change it in System Settings", "the menu says why")
app.outsidePlans.turn(.reminders, on: true)
settle()
equal(mac.asked, [.calendar, .reminders], "the Mac is not asked a second time")

print("\nReminders are allowed after all")
mac.given[.reminders] = true
app.outsidePlans.turn(.reminders, on: true)
settle()
equal(onPage("reminders"), ["Call the bank"], "a reminder with a time is a task")
equal(ask("HANDED.find(task => task.source === 'reminders').duration") as? Int, 30, "of half an hour")

// MARK: - Todoist

print("\nTodoist is connected")
token = "0123456789abcdef0123456789abcdef01234567"
todoist.open = [
    [todo("t1", "Design review", startedAt, minutes: 30), todo("t2", "Buy milk", nil)],
    [todo("t3", "Write launch notes", tomorrow.addingTimeInterval(7200), minutes: 50)],
]
app.outsidePlans.refresh()
settle()
equal(
    todoist.requests.first?.url?.absoluteString, "https://api.todoist.com/api/v1/tasks?limit=200",
    "the open tasks are asked for at Todoist's address")
equal(todoist.requests.first?.value(forHTTPHeaderField: "Authorization"), "Bearer \(token!)", "with the token, as a bearer")
check(todoist.requests.contains { $0.url?.query?.contains("cursor=part1") == true }, "a long answer is read to its end")
check(
    todoist.requests.contains { $0.url?.path == "/api/v1/tasks/completed/by_completion_date" },
    "and what was ticked off today is asked for too")
equal(onPage("todoist"), ["Design review", "Write launch notes"], "tasks with a time come in; one with no date does not")
equal(onPage("calendar"), [], "the event that Todoist also holds is there once")
equal(app.plannedToday.filter { $0.name == "Design review" }.count, 1, "so it is one task in the plan, and one plant")
equal(buttons().first { $0.hasPrefix("Tick") }, "Tick it off in Todoist", "and it is the one that can be ticked off")

print("\nThe page saves its tasks")
app.savePlannerTasks(ask("HANDED") ?? [])
equal(app.localPlannerTasks.count, 0, "a task from another planner is never kept as the app's own")

print("\nThe task is ticked off in Todoist")
todoist.ticked = [todoist.open[0].removeFirst()]
app.outsidePlans.refresh()
settle()
equal(app.plannedToday.first { $0.name == "Design review" }?.done, true, "it is done here")
check(app.plannedTask == nil, "and no task is on")

print("\nTodoist cannot be reached")
todoist.status = 0
app.outsidePlans.refresh()
settle()
equal(app.outsidePlans.status(of: .todoist), "Todoist could not be reached", "the menu says so")
equal(onPage("todoist"), ["Design review", "Write launch notes"], "and the tasks read before stay")

print("\nTodoist turns the token down")
todoist.status = 401
app.outsidePlans.refresh()
settle()
equal(app.outsidePlans.status(of: .todoist), "Todoist does not accept the token", "the menu says so")
equal(onPage("reminders"), ["Call the bank"], "the other planners are not touched by it")

print("\nTodoist is disconnected")
token = nil
let before = todoist.requests.count
app.outsidePlans.refresh()
settle()
equal(onPage("todoist"), [], "its tasks leave the panel")
equal(todoist.requests.count, before, "and it is not asked again")
equal(onPage("calendar"), ["Design review"], "the calendar's own event is back, as nothing doubles it now")

// MARK: - The first run

print("\nThe first run")
func planner(_ id: String) -> [String: Any]? { (app.welcomeState["planners"] as? [[String: Any]])?.first { $0["id"] as? String == id } }
equal(planner("calendar")?["state"] as? String, "on", "a planner that is on shows as granted")
equal(planner("calendar")?["note"] as? String, "1 task with a time", "with what it holds")
equal(planner("todoist")?["state"] as? String, "off", "one that is not connected can be")
mac.given[.reminders] = false
app.outsidePlans.turn(.reminders, on: true)
settle()
equal(planner("reminders")?["state"] as? String, "denied", "one the Mac refused says so")
mac.given[.reminders] = nil
mac.answers[.reminders] = true
app.handleWelcome(["action": "planner", "id": "reminders"])
settle()
equal(mac.asked.last, .reminders, "Grant asks the Mac")
equal(planner("reminders")?["state"] as? String, "on", "and what it allows is on")
check(JSONSerialization.isValidJSONObject(app.welcomeState), "the page can be handed all of it")
app.handleWelcome(["action": "task", "name": "  Reply to reviews ", "minutes": 25])
settle()
equal(app.localPlannerTasks.compactMap { $0["name"] as? String }, ["Reply to reviews"], "the first task is kept as the app's own")
equal(onPage("local"), ["Reply to reviews"], "and reaches the panel")
check(defaults.bool(forKey: "welcomed"), "after which the first run is over")
let first = AppDelegate.firstTask("Late", minutes: 60, now: midnight.addingTimeInterval(23.75 * 3600))
equal(first["duration"] as? Int, 15, "a first task late at night ends with the day")
app.savePlannerTasks([])
check(!app.welcomeWindow.isOpen, "the set-up window is shut until asked for")
app.handleScreenTime(["action": "setup"])
check(app.welcomeWindow.isOpen, "the time map's button opens it again")
app.welcomeWindow.close()

print("\nThe calendar is turned off")
app.outsidePlans.turn(.calendar, on: false)
settle()
equal(onPage("calendar"), [], "its events leave the panel")
equal(ask("PAGE_ERRORS") as? [String], [], "no page errors")

defaults.removePersistentDomain(forName: settings)
finish()
