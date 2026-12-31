import Foundation
import FocusCore

func runOutsidePlanTests() {
    print("\n-- plans from other planners --")
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "Asia/Kolkata")!
    func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }
    func field<T>(_ task: [String: Any]?, _ key: String) -> T? { task?[key] as? T }

    // An event in the calendar: a Tuesday, 2:30 to 3:15pm.
    let event = OutsidePlan.task(
        .calendar, id: "E1", name: "  Design review ", start: at(15, 14, 30), end: at(15, 15, 15),
        color: "#FF9600", calendar: cal)
    equal(field(event, "id"), "calendar:E1", "an event keeps where it came from in its id")
    equal(field(event, "name"), "Design review", "its name loses the spaces around it")
    equal(field(event, "date"), "2026-12-15", "it is on its own day")
    equal(field(event, "start"), 870, "it starts at its minute of the day")
    equal(field(event, "duration"), 45, "and lasts as long as the event")
    equal(field(event, "weekday"), 2, "Tuesday is 2, as in the page")
    equal(field(event, "color"), "#FF9600", "it keeps its calendar's colour")
    equal(field(event, "source"), "calendar", "the page is told the planner")
    equal(field(event, "readOnly"), true, "and that it cannot be changed here")
    equal(
        PlannedTask.planned([event!], on: at(15, 9), calendar: cal),
        [PlannedTask(start: 870, end: 915, name: "Design review", done: false, color: "#FF9600")], "the plan of that day has it")
    equal(PlannedTask.planned([event!], on: at(16, 9), calendar: cal), [], "and the next day's has not")

    // What a planner can hold that is no task.
    check(
        OutsidePlan.task(.calendar, id: "E2", name: "   ", start: at(15, 9), end: at(15, 10), calendar: cal) == nil,
        "an event with no name is left out")
    check(
        OutsidePlan.task(.calendar, id: "E3", name: "Backwards", start: at(15, 10), end: at(15, 9), calendar: cal) == nil,
        "so is one that ends before it starts")
    equal(
        field(OutsidePlan.task(.calendar, id: "E4", name: "Late call", start: at(15, 23, 30), end: at(16, 1), calendar: cal), "duration"),
        30,
        "an event past midnight ends with its day")
    equal(
        field(OutsidePlan.task(.calendar, id: "E5", name: "Offsite", start: at(15, 6), end: at(15, 22), calendar: cal), "duration"), 720,
        "a very long one is twelve hours at most")
    equal(
        field(OutsidePlan.task(.calendar, id: "E6", name: "Odd", start: at(15, 9), end: at(15, 10), color: "blue", calendar: cal), "color"),
        "#6F9FC5",
        "a colour that is no colour becomes the usual one")

    // A reminder has a time and no length.
    let reminder = OutsidePlan.task(.reminders, id: "R1", name: "Call the bank", start: at(15, 11), done: true, calendar: cal)
    equal(field(reminder, "duration"), 30, "a reminder is given half an hour")
    equal(field(reminder, "done"), true, "and is done when it was ticked off")
    equal([PlanSource.calendar, .reminders, .todoist].map(\.ticksOff), [false, true, true], "only an event cannot be ticked off")

    // Todoist, as its API answers: a time that follows the user, one fixed in UTC, a date alone, a task with no date.
    let open = Data(
        """
        {"results": [
          {"id": "6XGgmFVcrG5RRjVr", "content": "Write launch notes", "checked": false, "priority": 1,
           "due": {"date": "2026-12-15T09:30:00", "is_recurring": false, "lang": "en", "string": "today 9:30"},
           "duration": {"amount": 50, "unit": "minute"}},
          {"id": "6XGgmFVcrG5RRjVs", "content": "Standup", "checked": false,
           "due": {"date": "2026-12-15T04:30:00.000000Z", "timezone": "Asia/Kolkata", "is_recurring": true, "string": "every day 10am"},
           "duration": null},
          {"id": "6XGgmFVcrG5RRjVt", "content": "Buy milk", "checked": false,
           "due": {"date": "2026-12-15", "is_recurring": false, "lang": "en", "string": "today"}, "duration": null},
          {"id": "6XGgmFVcrG5RRjVu", "content": "Someday", "checked": false, "due": null, "duration": null},
          {"id": "6XGgmFVcrG5RRjVv", "content": "Trip", "checked": false,
           "due": {"date": "2026-12-15T08:00:00"}, "duration": {"amount": 2, "unit": "day"}}
        ], "next_cursor": "abc123"}
        """.utf8)
    let tasks = OutsidePlan.todoistTasks(open, calendar: cal) ?? []
    equal(
        tasks.compactMap { $0["name"] as? String }, ["Write launch notes", "Standup", "Trip"],
        "only Todoist tasks with a time of day are tasks here")
    equal(field(tasks.first, "id"), "todoist:6XGgmFVcrG5RRjVr", "a Todoist task keeps its id")
    equal(field(tasks.first, "start"), 570, "a time without a zone is the user's own time")
    equal(field(tasks.first, "duration"), 50, "its length is the one set in Todoist")
    equal(field(tasks.dropFirst().first, "start"), 600, "a time in UTC is turned into the user's")
    equal(field(tasks.dropFirst().first, "duration"), 30, "with no length it gets half an hour")
    equal(field(tasks.last, "duration"), 30, "a length in days is no length on the clock")
    equal(OutsidePlan.todoistNext(open), "abc123", "a long answer says where it goes on")

    let ticked = Data(
        """
        {"items": [{"id": "6XGgmFVcrG5RRjVw", "content": "Inbox", "completed_at": "2026-12-15T03:10:00Z",
                    "due": {"date": "2026-12-15T08:00:00"}, "duration": {"amount": 30, "unit": "minute"}}], "next_cursor": null}
        """.utf8)
    let finished = OutsidePlan.todoistTasks(ticked, done: true, calendar: cal) ?? []
    equal(field(finished.first, "done"), true, "a task ticked off in Todoist is done here")
    equal(OutsidePlan.todoistNext(ticked), nil, "the last part names no next one")
    check(
        OutsidePlan.todoistTasks(Data("{\"error\": \"Forbidden\"}".utf8), calendar: cal) == nil,
        "an answer that is no list is told apart from an empty one")
    equal((OutsidePlan.todoistTasks(Data("{\"results\": []}".utf8), calendar: cal) ?? [[:]]).count, 0, "an empty list is an empty plan")
    check(OutsidePlan.todoistTasks(Data("<html>".utf8), calendar: cal) == nil, "and so is a page that is no JSON")

    // The same task in two planners is one task.
    let own: [String: Any] = [
        "id": "a", "name": "Write launch notes", "date": "2026-12-15", "start": 570, "duration": 60, "source": "local",
    ]
    let weekly: [String: Any] = ["id": "w", "name": "Standup", "date": "2026-12-01", "start": 600, "duration": 15, "repeat": "weekly"]
    let merged = OutsidePlan.merged([[own, weekly], tasks, [event!]])
    equal(
        merged.compactMap { $0["id"] as? String }, ["a", "w", "todoist:6XGgmFVcrG5RRjVs", "todoist:6XGgmFVcrG5RRjVv", "calendar:E1"],
        "a task that two planners hold is kept once, the first one")
}
