import FocusCore
import Foundation

func runDashboardTests() {
    print("\n-- dashboard --")
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!

    func at(_ day: String, _ minute: Int, _ second: Int = 0) -> Date {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        return calendar.date(
            from: DateComponents(
                year: parts[0], month: parts[1], day: parts[2],
                hour: minute / 60, minute: minute % 60, second: second))!
    }
    func make(_ day: String, _ parts: [(String, String, Int, Int)]) -> ActivityDay {
        var made = ActivityDay(day: day)
        for (key, name, from, to) in parts {
            let start = at(day, from), end = at(day, to)
            made.apps[key, default: AppUse(name: name, seconds: 0)].seconds += end.timeIntervalSince(start)
            made.segments.append(ActivitySegment(key: key, start: start, end: end))
        }
        return made
    }
    let topics: [String: Topic] = [
        "com.apple.dt.Xcode": .coding, "app.notes": .writing, "app.mail": .messages,
        "app.safari": .learning, "app.news": .news, "app.games": .games, "app.music": .music,
        "site:youtube.com": .video, "site:docs.example": .design,
    ]
    func topic(_ key: String) -> Topic {
        if key.hasPrefix("site:youtube.com#") { return .learning }
        return topics[ActivityDay.plainKey(key)] ?? .other
    }
    var kinds = ActivityKinds()
    for key in ["app.notes", "app.mail", "app.safari", "app.news", "app.games", "app.docs"] { kinds.overrides[key] = .work }
    kinds.overrides["app.music"] = .planned
    kinds.overrides["site:youtube.com"] = .distraction
    let workVideo = ActivityDay.judgedKey("site:youtube.com", .work, .learning)
    kinds.overrides[workVideo] = .work

    func reply(
        _ view: String, _ date: String, days: [String: ActivityDay] = [:], plans: [String: [PlannedTask]] = [:],
        saved: [String] = [], now: Date? = nil, today: String = "2026-12-23"
    ) -> [String: Any] {
        let text = Dashboard.reply(
            view: view, on: date, today: today, now: now ?? at(today, 14 * 60 + 40),
            calendar: calendar,
            load: { days[$0] ?? ActivityDay(day: $0) },
            plan: { plans[$0] ?? [] }, saved: saved, kinds: kinds, topic: topic)
        return (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] ?? [:]
    }
    func day(_ body: [String: Any]) -> [String: Any] { body["day"] as? [String: Any] ?? [:] }
    func week(_ body: [String: Any]) -> [String: Any] { body["week"] as? [String: Any] ?? [:] }
    func blocks(_ body: [String: Any]) -> [[String: Any]] { body["blocks"] as? [[String: Any]] ?? [] }
    func ints(_ row: [String: Any], _ key: String) -> Int { row[key] as? Int ?? -1 }

    equal(Dashboard.kind(of: .distraction, about: .coding), "distraction", "a distraction stays one, whatever the topic")
    equal(Dashboard.kind(of: .planned, about: .music), "break", "a planned break is a break")
    equal(Dashboard.kind(of: .work, about: .coding), "coding", "coding work")
    equal(Dashboard.kind(of: .work, about: .ai), "research", "AI tools are research")
    equal(Dashboard.kind(of: .work, about: .learning), "research", "learning is research")
    equal(Dashboard.kind(of: .work, about: .news), "research", "news and reading are research")
    equal(Dashboard.kind(of: .work, about: .writing), "writing", "writing work")
    equal(Dashboard.kind(of: .work, about: .design), "writing", "design is writing")
    equal(Dashboard.kind(of: .work, about: .messages), "communication", "messages are communication")
    equal(Dashboard.kind(of: .work, about: .meetings), "communication", "meetings are communication")
    equal(Dashboard.kind(of: .work, about: .games), "other", "games are other")
    equal(Dashboard.kind(of: .personal, about: .design), "other", "personal is other")
    equal(Dashboard.kind(of: .unsorted, about: .coding), "other", "unsorted is other")

    let mapped = make(
        "2026-12-23",
        [
            ("com.apple.dt.Xcode", "Xcode", 8 * 60, 8 * 60 + 10),
            ("app.notes", "Notes", 8 * 60 + 10, 8 * 60 + 20),
            ("app.safari", "Safari", 8 * 60 + 20, 8 * 60 + 30),
            ("app.mail", "Mail", 8 * 60 + 30, 8 * 60 + 40),
            ("app.music", "Music", 8 * 60 + 40, 8 * 60 + 50),
            ("site:youtube.com", "YouTube", 8 * 60 + 50, 9 * 60),
            ("app.games", "Games", 9 * 60, 9 * 60 + 10),
        ])
    let kindsInOrder = blocks(day(reply("day", "2026-12-23", days: ["2026-12-23": mapped]))).map { $0["kind"] as? String }
    equal(
        kindsInOrder, ["coding", "writing", "research", "communication", "break", "distraction", "other"],
        "a day is coloured in that order")
    let video = blocks(day(reply("day", "2026-12-23", days: ["2026-12-23": mapped])))[5]["place"] as? [String: Any]
    equal(video?["name"] as? String, "YouTube", "a site keeps the name it was saved under")
    equal(video?["site"] as? String, "youtube.com", "and its host")
    check(video?["app"] is NSNull, "a site is not an app")
    let xcode = blocks(day(reply("day", "2026-12-23", days: ["2026-12-23": mapped])))[0]["place"] as? [String: Any]
    equal(xcode?["app"] as? String, "com.apple.dt.Xcode", "an app keeps its bundle id")
    check(xcode?["site"] is NSNull, "an app is not a site")

    let split = make(
        "2026-12-23",
        [
            ("com.apple.dt.Xcode", "Xcode", 9 * 60, 9 * 60 + 30),
            ("com.apple.dt.Xcode", "Xcode", 9 * 60 + 30, 10 * 60),
            ("app.notes", "Notes", 10 * 60, 10 * 60 + 20),
            ("com.apple.dt.Xcode", "Xcode", 12 * 60, 12 * 60 + 30),
            ("com.apple.dt.Xcode", "Xcode", 11 * 60, 11 * 60 + 15),
        ])
    let timeline = blocks(day(reply("day", "2026-12-23", days: ["2026-12-23": split])))
    equal(timeline.map { ints($0, "start") }, [9 * 60, 10 * 60, 11 * 60, 12 * 60], "blocks stay in order even when the file is not")
    equal(
        timeline.map { ints($0, "end") }, [10 * 60, 10 * 60 + 20, 11 * 60 + 15, 12 * 60 + 30], "touching visits of one place are one block")
    check(
        zip(timeline, timeline.dropFirst()).allSatisfy { ints($0, "end") <= ints($1, "start") && ints($0, "start") < ints($0, "end") },
        "blocks never overlap")
    equal(ints(timeline[2], "end"), 11 * 60 + 15, "a gap is left empty")
    check(ints(timeline[2], "end") < ints(timeline[3], "start"), "the empty stretch is not a block")

    let quiet = reply("day", "2026-12-23")
    let quietDay = day(quiet)
    equal(quiet["view"] as? String, "day", "an empty ask is still a day")
    equal(blocks(quietDay).count, 0, "a day with nothing saved has no blocks")
    equal((quietDay["plan"] as? [Any])?.count ?? -1, 0, "and no tasks")
    let zeros = quietDay["totals"] as? [String: Any] ?? [:]
    equal(ints(zeros, "deep") + ints(zeros, "shallow") + ints(zeros, "drifted") + ints(zeros, "break"), 0, "and no time")
    equal((quietDay["drifts"] as? [Any])?.count, 0, "and no drifts")
    equal((quietDay["pattern"] as? [String: Any])?["times"] as? Int, 0, "the pattern is zero")
    check((quietDay["pattern"] as? [String: Any])?["longest"] is NSNull, "with nothing longest")
    check(quietDay["earliest"] is NSNull && quietDay["latest"] is NSNull, "and no saved day at all")
    equal(quietDay["today"] as? Bool, true, "the empty day can still be today")
    equal(day(reply("day", "2026-12-20", today: "2026-12-23"))["today"] as? Bool, false, "another day is not")
    equal(day(reply("day", "nope", today: "2026-12-23"))["date"] as? String, "2026-12-23", "a bad date means today")

    let lived = make("2026-11-02", [("com.apple.dt.Xcode", "Xcode", 9 * 60, 10 * 60)])
    let bounds = day(
        reply(
            "day", "2026-12-23", days: ["2026-11-02": lived, "2026-12-23": mapped],
            saved: ["2026-11-02", "2026-12-23"]))
    equal(bounds["earliest"] as? String, "2026-11-02", "the first saved day")
    equal(bounds["latest"] as? String, "2026-12-23", "and the last")

    let tasks = [
        PlannedTask(start: 8 * 60, end: 8 * 60 + 30, name: "Inbox", done: false),
        PlannedTask(start: 9 * 60, end: 10 * 60, name: "Research payment APIs", done: false),
        PlannedTask(start: 12 * 60 + 30, end: 13 * 60 + 15, name: "Lunch", done: true),
        PlannedTask(start: 14 * 60 + 30, end: 15 * 60 + 30, name: "Fix checkout", done: false),
        PlannedTask(start: 16 * 60, end: 17 * 60, name: "Plan tomorrow", done: false),
    ]
    let worked = make(
        "2026-12-23",
        [
            ("app.mail", "Mail", 8 * 60, 8 * 60 + 30),
            ("app.safari", "Safari", 9 * 60, 9 * 60 + 20),
            ("com.apple.dt.Xcode", "Xcode", 14 * 60 + 30, 14 * 60 + 50),
        ])
    let plan =
        day(
            reply(
                "day", "2026-12-23", days: ["2026-12-23": worked], plans: ["2026-12-23": tasks],
                now: at("2026-12-23", 14 * 60 + 40)))["plan"] as? [[String: Any]] ?? []
    equal(
        plan.map { $0["state"] as? String }, ["done", "short", "done", "now", "later"],
        "done, cut short, ticked, running, and later")
    equal(ints(plan[0], "said"), 30 * 60, "said is the plan, in seconds")
    equal(ints(plan[0], "did"), 30 * 60, "did is the work inside the window")
    equal(plan[0]["kind"] as? String, "communication", "the task takes the kind of the work in it")
    equal(ints(plan[1], "did"), 20 * 60, "twenty of the sixty minutes")
    equal(plan[1]["kind"] as? String, "research", "research stays research")
    equal(plan[2]["kind"] as? String, "break", "lunch with nothing recorded is still a break")
    equal(ints(plan[2], "did"), 45 * 60, "a ticked task the Mac missed counts as asked")
    equal(plan[3]["id"] as? String, "2026-12-23#870#930", "the id is the day and the slot")
    let almost = PlannedTask(start: 8 * 60, end: 8 * 60 + 30, name: "Inbox", done: false)
    let nearly = make("2026-12-22", [("app.mail", "Mail", 8 * 60, 8 * 60 + 21)])
    let shortOf =
        (day(
            reply(
                "day", "2026-12-22", days: ["2026-12-22": nearly], plans: ["2026-12-22": [almost]],
                today: "2026-12-23"))["plan"] as? [[String: Any]])?.first
    equal(shortOf?["state"] as? String, "done", "nine minutes short is still done")
    let tight = make("2026-12-22", [("app.mail", "Mail", 8 * 60, 8 * 60 + 20)])
    let justShort =
        (day(
            reply(
                "day", "2026-12-22", days: ["2026-12-22": tight], plans: ["2026-12-22": [almost]],
                today: "2026-12-23"))["plan"] as? [[String: Any]])?.first
    equal(justShort?["state"] as? String, "short", "ten minutes short is short")

    let drifted = make(
        "2026-12-23",
        [
            ("app.mail", "Mail", 8 * 60, 8 * 60 + 30),
            ("site:youtube.com", "YouTube", 8 * 60 + 35, 8 * 60 + 50),
            ("app.safari", "Safari", 10 * 60, 10 * 60 + 20),
            ("site:youtube.com", "YouTube", 10 * 60 + 20, 10 * 60 + 32),
            ("site:youtube.com", "YouTube", 10 * 60 + 40, 10 * 60 + 50),
            ("site:youtube.com", "YouTube", 15 * 60, 15 * 60 + 2),
        ])
    var withGlance = drifted
    let glanceStart = at("2026-12-23", 18 * 60)
    withGlance.segments.append(
        ActivitySegment(
            key: "site:youtube.com", start: glanceStart,
            end: glanceStart.addingTimeInterval(59)))
    withGlance.apps["site:youtube.com", default: AppUse(name: "YouTube", seconds: 0)].seconds += 59
    let driftPlan = [
        PlannedTask(start: 8 * 60, end: 8 * 60 + 30, name: "Inbox", done: false),
        PlannedTask(start: 10 * 60, end: 11 * 60, name: "Research payment APIs", done: false),
    ]
    let drifts =
        day(
            reply(
                "day", "2026-12-23", days: ["2026-12-23": withGlance], plans: ["2026-12-23": driftPlan],
                now: at("2026-12-23", 20 * 60)))["drifts"] as? [[String: Any]] ?? []
    equal(drifts.map { $0["when"] as? String }, ["after", "during", "during", "none"], "after a task, during one, and on its own")
    equal(
        drifts.map { $0["task"] as? String ?? "none" }, ["Inbox", "Research payment APIs", "Research payment APIs", "none"],
        "the task it belongs to")
    equal(ints(drifts[0], "start"), 8 * 60 + 35, "a drift starts when the distraction does")
    equal(ints(drifts[0], "seconds"), 15 * 60, "and counts only that time")
    check(drifts[3]["task"] is NSNull, "no task nearby means none")
    let pattern =
        day(
            reply(
                "day", "2026-12-23", days: ["2026-12-23": withGlance], plans: ["2026-12-23": driftPlan],
                now: at("2026-12-23", 20 * 60)))["pattern"] as? [String: Any] ?? [:]
    equal(pattern["times"] as? Int, 4, "four drifts, the glance left out")
    equal(pattern["usual"] as? String, "In the middle of a task", "more of them began during a task")
    equal(pattern["line"] as? String, "2 of 4 drifts started in the middle of a task.", "the line says so")
    let longest = pattern["longest"] as? [String: Any] ?? [:]
    equal((longest["place"] as? [String: Any])?["name"] as? String, "YouTube", "the longest is named")
    equal(longest["seconds"] as? Int, 15 * 60, "and measured")

    let afterOnly = make(
        "2026-12-23",
        [
            ("app.mail", "Mail", 8 * 60, 8 * 60 + 30),
            ("site:youtube.com", "YouTube", 8 * 60 + 40, 9 * 60 + 5),
            ("site:youtube.com", "YouTube", 11 * 60, 11 * 60 + 12),
            ("app.notes", "Notes", 11 * 60 + 30, 12 * 60),
            ("site:youtube.com", "YouTube", 12 * 60, 12 * 60 + 3),
            ("site:youtube.com", "YouTube", 14 * 60 + 41, 14 * 60 + 44),
        ])
    let afterPlan = [
        PlannedTask(start: 8 * 60, end: 8 * 60 + 30, name: "Inbox", done: true),
        PlannedTask(start: 10 * 60 + 30, end: 11 * 60, name: "Build checkout page", done: true),
        PlannedTask(start: 11 * 60 + 30, end: 12 * 60, name: "Write launch notes", done: true),
        PlannedTask(start: 14 * 60 + 30, end: 15 * 60 + 30, name: "Fix checkout", done: false),
    ]
    let afterPattern =
        day(
            reply(
                "day", "2026-12-23", days: ["2026-12-23": afterOnly], plans: ["2026-12-23": afterPlan],
                now: at("2026-12-23", 13 * 60)))["pattern"] as? [String: Any] ?? [:]
    equal(afterPattern["usual"] as? String, "At a task change", "most drifts follow a task")
    equal(
        afterPattern["line"] as? String, "3 of 4 drifts started right when one task ended.",
        "the line counts the ones that began as a task ended")

    let shifts = make(
        "2026-12-18",
        [
            ("com.apple.dt.Xcode", "Xcode", 9 * 60, 9 * 60 + 20),
            ("app.notes", "Notes", 9 * 60 + 20, 9 * 60 + 40),
            ("site:youtube.com", "YouTube", 9 * 60 + 40, 9 * 60 + 50),
            ("app.mail", "Mail", 9 * 60 + 50, 10 * 60 + 10),
            ("app.music", "Music", 10 * 60 + 10, 10 * 60 + 20),
            ("app.safari", "Safari", 10 * 60 + 20, 10 * 60 + 40),
        ])
    let friday = week(reply("week", "2026-12-18", days: ["2026-12-18": shifts]))
    let fridayRow = (friday["days"] as? [[String: Any]])?.first { $0["date"] as? String == "2026-12-18" }
    equal(fridayRow?["shifts"] as? Int, 3, "work to work is a shift; a distraction and a break are not")
    equal(fridayRow?["distractions"] as? Int, 1, "a week's distractions are that day's drifts")
    equal(
        friday["note"] as? String, "Friday had the most interruptions, with 3 changes of work type and 1 distraction.",
        "the busiest day is named")

    var brief = ActivityDay(day: "2026-12-18")
    let codingStart = at("2026-12-18", 9 * 60)
    let writingStart = codingStart.addingTimeInterval(59)
    brief.apps["com.apple.dt.Xcode"] = AppUse(name: "Xcode", seconds: 59)
    brief.apps["app.notes"] = AppUse(name: "Notes", seconds: 59)
    brief.segments = [
        ActivitySegment(key: "com.apple.dt.Xcode", start: codingStart, end: writingStart),
        ActivitySegment(key: "app.notes", start: writingStart, end: writingStart.addingTimeInterval(59)),
    ]
    let briefRow = (week(reply("week", "2026-12-18", days: ["2026-12-18": brief]))["days"] as? [[String: Any]])?
        .first { $0["date"] as? String == "2026-12-18" }
    equal(briefRow?["shifts"] as? Int, 0, "under a minute of work is not a shift")
    var minuteWork = ActivityDay(day: "2026-12-18")
    for (key, name, from) in [("com.apple.dt.Xcode", "Xcode", 9 * 60), ("app.notes", "Notes", 9 * 60 + 1)] {
        let start = at("2026-12-18", from), end = at("2026-12-18", from + 1)
        minuteWork.apps[key] = AppUse(name: name, seconds: 60)
        minuteWork.segments.append(ActivitySegment(key: key, start: start, end: end))
    }
    let minuteRow = (week(reply("week", "2026-12-18", days: ["2026-12-18": minuteWork]))["days"] as? [[String: Any]])?
        .first { $0["date"] as? String == "2026-12-18" }
    equal(minuteRow?["shifts"] as? Int, 1, "a minute of each kind is one shift")

    let deepDay = make("2026-12-23", [("com.apple.dt.Xcode", "Xcode", 9 * 60, 9 * 60 + 25)])
    let deepTotals = day(reply("day", "2026-12-23", days: ["2026-12-23": deepDay]))["totals"] as? [String: Any] ?? [:]
    equal(ints(deepTotals, "deep"), 25 * 60, "twenty five minutes of coding is deep")
    equal(ints(deepTotals, "shallow"), 0, "and none of it is shallow")
    let shy = make("2026-12-23", [("com.apple.dt.Xcode", "Xcode", 9 * 60, 9 * 60 + 24)])
    let shyTotals = day(reply("day", "2026-12-23", days: ["2026-12-23": shy]))["totals"] as? [String: Any] ?? [:]
    equal(ints(shyTotals, "deep"), 0, "twenty four minutes is not deep yet")
    equal(ints(shyTotals, "shallow"), 24 * 60, "so it is shallow")
    let held = make(
        "2026-12-23",
        [
            ("com.apple.dt.Xcode", "Xcode", 9 * 60, 9 * 60 + 20),
            ("site:youtube.com", "YouTube", 9 * 60 + 20, 9 * 60 + 21),
            ("com.apple.dt.Xcode", "Xcode", 9 * 60 + 21, 9 * 60 + 41),
        ])
    let heldTotals = day(reply("day", "2026-12-23", days: ["2026-12-23": held]))["totals"] as? [String: Any] ?? [:]
    equal(ints(heldTotals, "deep"), 40 * 60, "one distracted minute does not end it")
    equal(ints(heldTotals, "drifted"), 60, "and that minute is still drifted")
    let broken = make(
        "2026-12-23",
        [
            ("com.apple.dt.Xcode", "Xcode", 9 * 60, 9 * 60 + 20),
            ("site:youtube.com", "YouTube", 9 * 60 + 20, 9 * 60 + 23),
            ("com.apple.dt.Xcode", "Xcode", 9 * 60 + 23, 9 * 60 + 43),
        ])
    let brokenTotals = day(reply("day", "2026-12-23", days: ["2026-12-23": broken]))["totals"] as? [String: Any] ?? [:]
    equal(ints(brokenTotals, "deep"), 0, "three distracted minutes end it")
    equal(ints(brokenTotals, "shallow"), 40 * 60, "both pieces are shallow")
    let reading = make("2026-12-23", [("app.news", "News", 9 * 60, 9 * 60 + 30)])
    equal(
        blocks(day(reply("day", "2026-12-23", days: ["2026-12-23": reading]))).first?["kind"] as? String,
        "research", "news is research")
    equal(
        ints(day(reply("day", "2026-12-23", days: ["2026-12-23": reading]))["totals"] as? [String: Any] ?? [:], "deep"),
        0, "and not deep work")
    let rested = make("2026-12-23", [("app.music", "Music", 12 * 60, 12 * 60 + 15)])
    equal(
        ints(day(reply("day", "2026-12-23", days: ["2026-12-23": rested]))["totals"] as? [String: Any] ?? [:], "break"),
        15 * 60, "a planned break is the break total")

    let thisMonday = make("2026-12-14", [("com.apple.dt.Xcode", "Xcode", 9 * 60, 9 * 60 + 10)])
    let missing = week(reply("week", "2026-12-16", days: ["2026-12-14": thisMonday], saved: ["2026-12-14"]))
    check(missing["before"] is NSNull, "a missing week before is null, not zero")
    let onlyPlace = (missing["places"] as? [[String: Any]])?.first
    check(onlyPlace?["change"] is NSNull, "and so is each place's change")
    equal(missing["total"] as? Int, 10 * 60, "this week is still counted")
    equal((missing["days"] as? [Any])?.count, 7, "a week is seven days")
    equal(((missing["days"] as? [[String: Any]])?[1]["blocks"] as? [Any])?.count ?? -1, 0, "an empty day keeps an empty list")

    let lastMonday = make(
        "2026-12-07",
        [
            ("com.apple.dt.Xcode", "Xcode", 9 * 60, 9 * 60 + 4),
            ("site:youtube.com", "YouTube", 15 * 60, 15 * 60 + 1),
            (workVideo, "YouTube", 16 * 60, 16 * 60 + 5),
        ])
    let nowMonday = make(
        "2026-12-14",
        [
            ("com.apple.dt.Xcode", "Xcode", 9 * 60, 9 * 60 + 10),
            ("site:youtube.com", "YouTube", 15 * 60, 15 * 60 + 3),
            (workVideo, "YouTube", 16 * 60, 16 * 60 + 5),
            ("app.mail", "Mail", 11 * 60, 11 * 60 + 2),
        ])
    let compared = week(
        reply(
            "week", "2026-12-14",
            days: ["2026-12-07": lastMonday, "2026-12-14": nowMonday],
            saved: ["2026-12-07", "2026-12-14"]))
    equal(compared["before"] as? Int, (4 + 1 + 5) * 60, "the week before is its tracked seconds")
    check(compared["sofar"] as? Bool == false, "a week that is over is compared whole")
    // Wednesday 23 December, 2:40 PM: last week counts up to its Wednesday, 2:40 PM.
    let going = week(
        reply(
            "week", "2026-12-21",
            days: [
                "2026-12-14": make("2026-12-14", [("com.apple.dt.Xcode", "Xcode", 9 * 60, 9 * 60 + 10)]),
                "2026-12-16": make(
                    "2026-12-16",
                    [
                        ("com.apple.dt.Xcode", "Xcode", 9 * 60, 9 * 60 + 4),
                        ("com.apple.dt.Xcode", "Xcode", 14 * 60 + 30, 14 * 60 + 50),
                        ("site:youtube.com", "YouTube", 16 * 60, 16 * 60 + 5),
                    ]),
                "2026-12-17": make("2026-12-17", [("com.apple.dt.Xcode", "Xcode", 9 * 60, 9 * 60 + 30)]),
                "2026-12-21": make("2026-12-21", [("com.apple.dt.Xcode", "Xcode", 9 * 60, 9 * 60 + 20)]),
            ], saved: ["2026-12-14", "2026-12-21"]))
    check(going["sofar"] as? Bool == true, "a week that holds today says it is still going")
    equal(going["before"] as? Int, (10 + 4 + 10) * 60, "and is held against last week up to the same day and hour")
    equal(
        ints((going["kinds"] as? [[String: Any]])?.first { $0["kind"] as? String == "coding" } ?? [:], "before"), (10 + 4 + 10) * 60,
        "each kind the same way")
    let places = compared["places"] as? [[String: Any]] ?? []
    func placeRow(_ name: String, _ kind: String) -> [String: Any]? {
        places.first { ($0["place"] as? [String: Any])?["name"] as? String == name && $0["kind"] as? String == kind }
    }
    equal(placeRow("Xcode", "coding")?["seconds"] as? Int, 10 * 60, "xcode's coding")
    equal(placeRow("Xcode", "coding")?["change"] as? Int, 6 * 60, "against the same place and kind last week")
    equal(placeRow("YouTube", "distraction")?["change"] as? Int, 2 * 60, "a distraction can change too")
    equal(placeRow("YouTube", "research")?["change"] as? Int, 0, "no change is zero, not null")
    equal(placeRow("Mail", "communication")?["change"] as? Int, 2 * 60, "somewhere new compares with zero")
    equal(
        places.filter { ($0["place"] as? [String: Any])?["name"] as? String == "YouTube" }.count, 2,
        "one place under two kinds is two rows")
    equal(places.map { $0["seconds"] as? Int ?? 0 }, [10 * 60, 5 * 60, 3 * 60, 2 * 60], "largest first")

    let crossing = week(reply("week", "2026-12-30"))
    equal(crossing["start"] as? String, "2026-12-28", "the Monday can fall in December")
    equal(crossing["end"] as? String, "2027-01-03", "and the Sunday in January")
    equal(
        (crossing["days"] as? [[String: Any]])?.map { $0["date"] as? String },
        ["2026-12-28", "2026-12-29", "2026-12-30", "2026-12-31", "2027-01-01", "2027-01-02", "2027-01-03"],
        "seven dates, across the month")
    equal(
        (crossing["days"] as? [[String: Any]])?.map { $0["label"] as? String },
        ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"], "Monday stays first across a month")

    let closed = week(reply("week", "2026-12-27"))
    equal(closed["start"] as? String, "2026-12-21", "a Sunday belongs to the Monday behind it")
    equal(closed["end"] as? String, "2026-12-27", "and is the last day")
    equal((closed["days"] as? [[String: Any]])?.first?["label"] as? String, "Mon", "Monday is the first column")
    check(calendar.component(.weekday, from: at("2026-12-21", 0)) == 2, "that Monday really is a Monday")

    let sampleDays = [
        "2026-12-23": make(
            "2026-12-23",
            [
                ("com.apple.dt.Xcode", "Xcode", 9 * 60, 9 * 60 + 30),
                ("site:youtube.com", "YouTube", 9 * 60 + 40, 10 * 60),
            ])
    ]
    let samplePlan = ["2026-12-23": [PlannedTask(start: 9 * 60, end: 10 * 60, name: "Inbox", done: false)]]
    let encodedDay = reply(
        "day", "2026-12-23", days: sampleDays, plans: samplePlan, saved: ["2026-12-23"],
        now: at("2026-12-23", 12 * 60))
    let encodedWeek = reply(
        "week", "2026-12-14", days: ["2026-12-07": lastMonday, "2026-12-14": nowMonday],
        saved: ["2026-12-07", "2026-12-14"])
    hasKeys(encodedDay, ["view", "day"], "day reply")
    hasKeys(
        encodedDay["day"] as? [String: Any] ?? [:],
        ["date", "today", "earliest", "latest", "blocks", "plan", "totals", "drifts", "pattern"], "day")
    hasKeys((encodedDay["day"] as? [String: Any])?["blocks"] as? [[String: Any]] ?? [], ["start", "end", "kind", "place"], "block")
    hasKeys(
        ((encodedDay["day"] as? [String: Any])?["blocks"] as? [[String: Any]])?.first?["place"] as? [String: Any] ?? [:],
        ["name", "app", "site"], "place")
    hasKeys(
        (encodedDay["day"] as? [String: Any])?["plan"] as? [[String: Any]] ?? [],
        ["id", "name", "start", "end", "kind", "state", "said", "did"], "task")
    hasKeys(
        (encodedDay["day"] as? [String: Any])?["totals"] as? [String: Any] ?? [:],
        ["deep", "shallow", "drifted", "break"], "totals")
    hasKeys(
        (encodedDay["day"] as? [String: Any])?["drifts"] as? [[String: Any]] ?? [],
        ["start", "seconds", "place", "when", "task"], "drift")
    hasKeys(
        (encodedDay["day"] as? [String: Any])?["pattern"] as? [String: Any] ?? [:],
        ["times", "longest", "usual", "line"], "pattern")
    hasKeys(
        ((encodedDay["day"] as? [String: Any])?["pattern"] as? [String: Any])?["longest"] as? [String: Any] ?? [:],
        ["place", "seconds"], "longest")
    hasKeys(encodedWeek, ["view", "week"], "week reply")
    hasKeys(
        encodedWeek["week"] as? [String: Any] ?? [:],
        ["start", "end", "earliest", "latest", "total", "before", "kinds", "days", "note", "places"], "week")
    hasKeys((encodedWeek["week"] as? [String: Any])?["kinds"] as? [[String: Any]] ?? [], ["kind", "seconds"], "kind row")
    hasKeys(
        (encodedWeek["week"] as? [String: Any])?["days"] as? [[String: Any]] ?? [],
        ["date", "label", "blocks", "shifts", "distractions"], "week day")
    hasKeys(
        (encodedWeek["week"] as? [String: Any])?["places"] as? [[String: Any]] ?? [],
        ["place", "kind", "seconds", "change"], "place row")
    hasKeys((encodedWeek["week"] as? [String: Any])?["kinds"] as? [[String: Any]] ?? [], ["before"], "kind row")
    hasKeys(
        (encodedWeek["week"] as? [String: Any])?["detail"] as? [String: Any] ?? [:],
        ["stay", "longest", "pairs", "drifts", "pulls", "from", "back", "hours", "first"], "detail")

    // The details of a week, counted by hand.
    let fine = week(
        reply(
            "week", "2026-12-14",
            days: [
                "2026-12-07": make("2026-12-07", [("com.apple.dt.Xcode", "Xcode", 9 * 60, 9 * 60 + 20)]),
                "2026-12-14": make(
                    "2026-12-14",
                    [
                        ("site:youtube.com", "YouTube", 8 * 60 + 50, 8 * 60 + 55),
                        ("com.apple.dt.Xcode", "Xcode", 9 * 60, 9 * 60 + 30),
                        ("app.notes", "Notes", 9 * 60 + 30, 9 * 60 + 40),
                        ("site:youtube.com", "YouTube", 9 * 60 + 40, 10 * 60),
                        ("com.apple.dt.Xcode", "Xcode", 10 * 60, 11 * 60),
                        ("app.safari", "Safari", 11 * 60, 11 * 60 + 10),
                    ]),
                "2026-12-15": make(
                    "2026-12-15",
                    [
                        ("site:youtube.com", "YouTube", 8 * 60, 8 * 60 + 5),
                        ("com.apple.dt.Xcode", "Xcode", 8 * 60 + 5, 8 * 60 + 25),
                        ("site:youtube.com", "YouTube", 8 * 60 + 25, 8 * 60 + 35),
                        ("app.notes", "Notes", 8 * 60 + 35, 8 * 60 + 45),
                    ]),
            ], saved: ["2026-12-07", "2026-12-14", "2026-12-15"]))
    let fineDetail = fine["detail"] as? [String: Any] ?? [:]
    equal(ints(fineDetail, "stay"), 900, "work lasts a quarter of an hour before it changes, by the middle value")
    let longRun = fineDetail["longest"] as? [String: Any] ?? [:]
    equal(ints(longRun, "seconds"), 3600, "the longest run is the hour of coding")
    equal(longRun["kind"] as? String, "coding", "by its kind")
    equal(longRun["date"] as? String, "2026-12-14", "on its day")
    equal(ints(longRun, "start"), 600, "from ten")
    let finePairs = fineDetail["pairs"] as? [[String: Any]] ?? []
    equal(finePairs.first?["a"] as? String, "coding", "the pair switched between most")
    equal(finePairs.first?["b"] as? String, "writing", "is named once, whichever way it went")
    equal(ints(finePairs.first ?? [:], "times"), 3, "three times")
    equal(finePairs.count, 2, "and the other pair follows")
    equal(ints(fineDetail, "drifts"), 4, "four drifts in the week")
    let finePulls = fineDetail["pulls"] as? [[String: Any]] ?? []
    equal((finePulls.first?["place"] as? [String: Any])?["name"] as? String, "YouTube", "what pulled away")
    equal(ints(finePulls.first ?? [:], "times"), 4, "how often")
    equal(ints(finePulls.first ?? [:], "seconds"), 2400, "and for how long in all")
    let fineFrom = fineDetail["from"] as? [[String: Any]] ?? []
    equal(fineFrom.map { $0["kind"] as? String }, ["coding", "writing"], "what was in front right before a drift")
    equal(fineFrom.map { ints($0, "times") }, [1, 1], "a drift with nothing before it counts for no kind")
    equal(ints(fineDetail, "back"), 600, "ten minutes until work is back, by the middle value")
    let fineHours = fineDetail["hours"] as? [[String: Any]] ?? []
    equal(fineHours.map { ints($0, "hour") }, [8, 9, 10, 11], "only hours where something happened")
    equal(fineHours.map { ints($0, "shifts") }, [1, 1, 1, 1], "shifts by the hour")
    equal(fineHours.map { ints($0, "drifts") }, [3, 1, 0, 0], "drifts by the hour")
    let fineFirst = fineDetail["first"] as? [String: Any] ?? [:]
    equal((fineFirst["place"] as? [String: Any])?["name"] as? String, "YouTube", "what the day began with")
    equal(ints(fineFirst, "days"), 2, "on both days")
    equal(ints(fineFirst, "of"), 2, "of two")
    let fineKinds = fine["kinds"] as? [[String: Any]] ?? []
    equal(ints(fineKinds.first { $0["kind"] as? String == "coding" } ?? [:], "before"), 1200, "a kind against the week before")
    equal(ints(fineKinds.first { $0["kind"] as? String == "writing" } ?? [:], "before"), 0, "a kind that is new this week")
    let alone = week(
        reply(
            "week", "2026-12-14", days: ["2026-12-14": make("2026-12-14", [("com.apple.dt.Xcode", "Xcode", 540, 570)])],
            saved: ["2026-12-14"]))
    check((alone["kinds"] as? [[String: Any]])?.first?["before"] is NSNull, "with no week before, nothing is compared")
    let aloneDetail = alone["detail"] as? [String: Any] ?? [:]
    check(aloneDetail["back"] is NSNull && aloneDetail["first"] is NSNull, "and what did not happen is left out")
    check((week(reply("week", "2026-12-14"))["detail"] as? [String: Any])?["stay"] is NSNull, "an empty week has no details")
}

func hasKeys(_ object: [String: Any], _ keys: [String], _ label: String) {
    for key in keys {
        check(object.keys.contains(key), "\(label) has \(key)")
    }
}

func hasKeys(_ rows: [[String: Any]], _ keys: [String], _ label: String) {
    check(rows.first != nil, "\(label) has a row to check")
    hasKeys(rows.first ?? [:], keys, label)
}
