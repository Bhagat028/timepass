import Foundation
import FocusCore

func runCompanionTests() {
    print("\n-- companion --")
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "UTC")!
    let t0 = cal.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 10))!
    let kinds = ActivityKinds()
    let youtube = "site:youtube.com", terminal = "com.apple.Terminal", discord = "com.hnc.Discord"

    func tracker(_ runs: [(String, Int)]) -> ActivityTracker {
        var t = ActivityTracker(today: ActivityDay(day: "2026-12-15"), calendar: cal)
        var at = 0
        t.sample(now: t0, present: true, idleSeconds: 0, bundleID: runs[0].0, name: runs[0].0)
        for (app, minutes) in runs {
            for _ in 0..<(minutes * 4) {
                at += 15
                t.sample(now: t0.addingTimeInterval(Double(at)), present: true, idleSeconds: 0, bundleID: app, name: app)
            }
        }
        return t
    }

    let mixed = tracker([(terminal, 10), (youtube, 6), (terminal, 4), (terminal, 2)]).today
    let slots = Array(mixed.slots(kinds: kinds, calendar: cal))
    equal(slots.count, 144, "a slot for every ten minutes of the day")
    equal(String(slots[60...62]), "wd.", "work, then mostly distraction, then too little to say")
    equal(slots[59], ".", "nothing before the first record")
    equal(ActivityDay.killsTree(slots, start: 600, end: 640), true, "a quarter of the task lost kills its tree")

    equal(DriftWarning.level(drift: 119), DriftWarning.none, "under two minutes nothing is said")
    equal(DriftWarning.level(drift: 120), .first, "two minutes away is the first warning")
    equal(DriftWarning.level(drift: 599, taskMinutes: 120), .first, "which lasts until ten minutes on a long task")
    equal(DriftWarning.level(drift: 600, taskMinutes: 120), .second, "ten minutes away is the second")
    equal(DriftWarning.level(drift: 600), .second, "with no task too")
    equal(DriftWarning.level(drift: 300, taskMinutes: 40), .second, "a 40 minute task turns red at five, half of what its tree can take")
    equal(DriftWarning.level(drift: 299, taskMinutes: 40), .first, "and not before")
    equal(DriftWarning.level(drift: 170, taskMinutes: 15), .first, "a very short task still gets a minute of yellow")
    equal(DriftWarning.level(drift: 180, taskMinutes: 15), .second, "then red")
    equal(DriftWarning.level(drift: 130, taskMinutes: 120, treeDead: true), .second, "a dead tree is red at once")
    equal(DriftWarning.level(drift: 30, treeDead: true), DriftWarning.none, "but not while the user is on the task")
    equal([DriftWarning.none, .first, .second].map(\.beeps), [0, 1, 2], "one beep, then two")
    equal(ActivityDay.killsTree(slots, start: 600, end: 660), false, "less than that does not")
    equal(ActivityDay.killsTree(slots, start: 1430, end: 1500), false, "a task past midnight is judged on what this day saw")

    equal(ActivityDay.plainKey("site:youtube.com#work/Learning"), youtube, "a verdict comes off a key")
    equal(kinds.kind(of: "com.hnc.Discord#work"), .work, "an app can be judged for one task too")

    let now = t0.addingTimeInterval(900)
    let answer = SlipAnswer(kind: .work, key: youtube, until: t0.addingTimeInterval(1800))
    equal(answer.refile(youtube, kinds: kinds, now: now), "site:youtube.com#work", "the answer covers what it was about")
    equal(answer.refile(discord, kinds: kinds, now: now), discord, "and nothing else")
    equal(answer.refile(youtube, kinds: kinds, now: t0.addingTimeInterval(1800)), youtube, "and it runs out")
    let pause = SlipAnswer(kind: .planned, key: nil, until: t0.addingTimeInterval(1800))
    equal(pause.refile(discord, kinds: kinds, now: now), "com.hnc.Discord#break", "a break covers every distraction")
    equal(pause.refile(terminal, kinds: kinds, now: now), terminal, "but work stays work")

    var slipped = tracker([(youtube, 3), (terminal, 5), (youtube, 4)])
    let end = t0.addingTimeInterval(720)
    slipped.refileDistraction(on: youtube, as: .work, kinds: kinds, now: end)
    equal(slipped.today.seconds(.distraction, kinds: kinds), 180, "only the latest run is refiled")
    equal(slipped.today.seconds(.work, kinds: kinds), 540, "and its minutes move with it")
    equal(slipped.today.total, 720, "nothing is gained or lost")
    equal(slipped.today.currentRun(of: .distraction, kinds: kinds, now: end), 0, "the question is answered")

    // A task and its own apps, from 10:00 to 11:00.
    let task = PlannedTask(start: 600, end: 660, name: "Course", done: false, color: "#6F9FC5")
    let figma = "com.figma.Desktop", finder = "com.apple.finder", date = "2026-12-15"
    var apps = TaskApps()
    equal(apps.kind(of: figma, during: "Course", on: date, kinds: kinds), .work, "a task without apps is judged as before")
    apps.set([terminal], for: "Course", on: date)
    equal(apps.kind(of: figma, during: " course ", on: date, kinds: kinds), .distraction, "another app is off the task")
    equal(apps.kind(of: terminal, during: "Course", on: date, kinds: kinds), .work, "its own app is on it")
    equal(apps.kind(of: figma, during: nil, on: date, kinds: kinds), .work, "and outside the task nothing changes")
    equal(apps.kind(of: finder, during: "Course", on: date, kinds: kinds), .unsorted, "Finder is on the way to anything")
    equal(apps.kind(of: figma + "#break", during: "Course", on: date, kinds: kinds), .planned, "a break stays a break")
    equal(apps.kind(of: figma, during: "Course", on: "2026-12-14", kinds: kinds), .work, "days before the choice are not judged by it")
    apps.set([terminal, youtube], for: "Course", on: "2026-12-16")
    equal(apps.kind(of: youtube, during: "Course", on: date, kinds: kinds), .work, "YouTube can belong to a task, since the first choice")
    apps.set([terminal], for: "Course", on: date)
    equal((try? JSONEncoder().encode(apps)).flatMap { try? JSONDecoder().decode(TaskApps.self, from: $0) }, apps, "the choice is kept")

    let away = tracker([(terminal, 40), (figma, 20)]).today
    func grown(_ apps: TaskApps, _ plan: [PlannedTask], until: Int = 1440) -> [TaskTree] {
        away.trees(plan: plan, taskApps: apps, kinds: kinds, until: until, calendar: cal)
    }
    equal(grown(TaskApps(), [task]).map(\.dead), [false], "work in any app keeps a tree without apps alive")
    equal(grown(apps, [task]).map(\.dead), [true], "a third of the task in another app kills it")
    equal(grown(apps, [task], until: 659), [], "a task has no tree here before it is over")
    let walk = PlannedTask(start: 720, end: 750, name: "Walk", done: false)
    equal(grown(apps, [walk]), [], "a task away from the Mac has none")
    equal(
        grown(apps, [PlannedTask(start: 720, end: 750, name: "Walk", done: true)]),
        [TaskTree(name: "Walk", minutes: 30, color: "", dead: false)], "unless it was ticked off")
    let late = tracker([(terminal, 15), (figma, 45)]).today
    equal(
        Array(
            late.slots(
                kinds: kinds, plan: [PlannedTask(start: 615, end: 660, name: "Course", done: false)],
                taskApps: apps, calendar: cal))[60...62].map(String.init), ["w", "d", "d"],
        "a task that begins inside a slot is judged from there")
    equal(
        SlipAnswer(kind: .planned, key: nil, until: now.addingTimeInterval(60)).refile(figma, kinds: kinds, slipping: true, now: now),
        "com.figma.Desktop#break", "a break covers an app that is off the task")
    equal(away.currentRun(now: t0.addingTimeInterval(3600)) { $0 == figma }, 1200, "how long the other app has been on")

    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let plans = PlanStore(directory: folder)
    equal(plans.days(), [], "no plans yet")
    plans.save([task], day: "2026-12-15")
    plans.save([task], day: "2026-12-03")
    equal(plans.days(), ["2026-12-03", "2026-12-15"], "every planned day, oldest first")
}
