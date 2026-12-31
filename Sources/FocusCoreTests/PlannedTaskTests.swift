import FocusCore
import Foundation

func runPlannedTaskTests() {
    print("\n-- planned tasks --")

    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = TimeZone(identifier: "UTC")!
    func day(_ d: Int) -> Date { utc.date(from: DateComponents(year: 2026, month: 12, day: d, hour: 9))! }
    func task(_ name: String, _ date: String, start: Int = 600, _ extra: [String: Any] = [:]) -> [String: Any] {
        let plain: [String: Any] = [
            "name": name, "date": date, "start": start, "duration": 60,
            "repeat": "none", "done": false, "completions": [String](),
        ]
        return plain.merging(extra) { $1 }
    }
    func names(_ tasks: [[String: Any]], _ d: Int) -> [String] {
        PlannedTask.planned(tasks, on: day(d), calendar: utc).map(\.name)
    }

    // 2026-12-23 is a Wednesday, which the page calls 3.
    let once = task("Once", "2026-12-23"), early = task("Early", "2026-12-23", start: 480)
    equal(names([once, early], 23), ["Early", "Once"], "today's tasks come in order")
    equal(names([once], 24), [], "a one-off task stays on its day")

    let gym = task("Gym", "2026-12-16", ["repeat": "weekly", "weekday": 3, "completions": ["2026-12-16"]])
    equal(names([gym], 16), ["Gym"], "a weekly task counts on its first day")
    equal(names([gym], 23), ["Gym"], "and on the same weekday a week later")
    equal(names([gym], 22), [], "but not on another weekday")
    equal(names([gym], 9), [], "nor before it starts")
    equal(PlannedTask.planned([gym], on: day(16), calendar: utc).first?.done, true, "it is done on the day it was ticked")
    equal(PlannedTask.planned([gym], on: day(23), calendar: utc).first?.done, false, "and open again the next week")

    let church = task("Sunday call", "2026-12-20", ["repeat": "weekly", "weekday": 0])
    equal(names([church], 27), ["Sunday call"], "Sunday is 0, as in the page")

    equal(
        PlannedTask.planned([task("Done", "2026-12-23", ["done": true])], on: day(23), calendar: utc),
        [PlannedTask(start: 600, end: 660, name: "Done", done: true)], "a ticked one-off task is done")
    equal(
        PlannedTask.planned([task("Red", "2026-12-23", ["color": "#EE7A8F"])], on: day(23), calendar: utc).first?.color,
        "#EE7A8F", "a task keeps the planner's colour")
    let old = Data(#"[{"start":600,"end":660,"name":"Old","done":true}]"#.utf8)
    equal(
        try? JSONDecoder().decode([PlannedTask].self, from: old),
        [PlannedTask(start: 600, end: 660, name: "Old", done: true)], "a plan saved before colours still loads")
    equal(
        names([task("Inbox", "2026-12-23", ["scheduled": false]), task("Empty", "2026-12-23", ["duration": 0])], 23), [],
        "tasks with no time or no length are not in the plan")
}
