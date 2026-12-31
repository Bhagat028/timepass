import FocusCore
import Foundation

func runLabelTests() {
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = TimeZone(identifier: "UTC")!
    let midnight = Date(timeIntervalSince1970: 1_800_057_600), now = midnight.addingTimeInterval(20 * 3600), today = "2027-01-16"
    func at(_ minute: Double) -> Date { midnight.addingTimeInterval(minute * 60) }
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("tp-labels-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }
    let figma = "com.figma.Desktop", canva = "site:canva.com", youtube = "site:youtube.com"

    var day = ActivityDay(day: today)
    for (key, name, from, to) in [
        (figma, "Figma", 600.0, 660.0), (youtube + "#work/Learning", "youtube.com · Learning", 660, 690),
        (figma, "Figma", 840, 900), (canva, "canva.com", 900, 930), (figma + "#work", "Figma", 960, 980),
    ] {
        day.apps[key, default: AppUse(name: name, seconds: 0)].seconds += (to - from) * 60
        day.segments.append(ActivitySegment(key: key, start: at(from), end: at(to)))
    }
    // The names of pages are for the Today page alone.
    day.pages = [PageSpan(site: canva, title: "Birthday card", start: at(900), end: at(930))]
    let store = ActivityStore(directory: dir), labels = LabelStore(directory: dir)
    store.save(day)
    let plan = [
        PlannedTask(start: 600, end: 660, name: "Client logo", done: false),
        PlannedTask(start: 840, end: 990, name: "Drawing", done: false),
    ]
    PlanStore(directory: dir).save(plan, day: today)
    let recorded = try? Data(contentsOf: dir.appendingPathComponent("activity/\(today).json"))
    var own: [String: ActivityKind] = [:]
    let server = TimeMCP(directory: dir, kinds: { ActivityKinds(overrides: own) }, now: { now }, calendar: utc)

    func ask(_ tool: String, _ arguments: [String: Any] = [:]) -> (text: String, failed: Bool) {
        let data = try! JSONSerialization.data(
            withJSONObject: [
                "jsonrpc": "2.0", "id": 1, "method": "tools/call",
                "params": ["name": tool, "arguments": arguments],
            ] as [String: Any])
        let reply =
            (try? JSONSerialization.jsonObject(with: Data((server.reply(to: String(decoding: data, as: UTF8.self)) ?? "{}").utf8)))
            as? [String: Any]
        let result = reply?["result"] as? [String: Any] ?? [:]
        return ((result["content"] as? [[String: Any]])?.first?["text"] as? String ?? "", result["isError"] as? Bool ?? true)
    }
    func label(_ app: String, _ kind: String, _ applies: String, _ more: [String: Any] = [:], agreed: Bool = true) -> (
        text: String, failed: Bool
    ) {
        ask("set_label", ["app": app, "label": kind, "applies_to": applies, "user_agreed": agreed].merging(more) { $1 })
    }
    func told() -> ActivityDay { labels.load().applied(to: day, plan: plan, calendar: utc) }
    func minutes(_ kind: ActivityKind) -> Int {
        var kinds = ActivityKinds(overrides: own)
        kinds.agreed = labels.load().rules
        return Int(told().seconds(kind, kinds: kinds) / 60)
    }

    equal([minutes(.work), minutes(.personal), minutes(.unsorted)], [170, 0, 30], "before any label")
    let unclear = ask("get_stretches").text
    check(
        unclear.contains("15:00–15:30 canva.com [site:canva.com], 30m, now not sorted; planned: Drawing; before it Figma (work)"),
        "unsorted time comes with what is around it")
    check(!unclear.contains("Figma ["), "and nothing else")
    check(
        ask("get_stretches", ["app": "figma"]).text.contains("10:00–11:00 Figma [com.figma.Desktop], 1h, now work; planned: Client logo"),
        "one app, by its name")

    check(label("Figma", "personal", "task", ["task": "drawing"], agreed: false).failed, "nothing is saved without a yes")
    check(labels.stamp == nil, "not even a file")
    check(!label("Figma", "personal", "task", ["task": " drawing "]).failed, "an app during a task")
    equal([minutes(.work), minutes(.personal)], [110, 60], "Figma is personal while drawing, and work for the client")
    equal(told().segments.last?.key, figma + "#work", "what was answered to the panel then stays")
    equal(Int(told().total), Int(day.total), "no time is made or lost")

    let one = label(figma, "distraction", "stretch", ["date": today, "from": "14:30", "to": "14:45"])
    check(one.text.contains("Saved as label 2") && one.text.contains("15m"), "one stretch: \(one.text)")
    equal([minutes(.personal), minutes(.distraction)], [45, 15], "cut out of the longer time")
    check(ask("get_day").text.contains("personal 45m, distraction 15m"), "the AI reads its own labels")
    check(
        label(youtube, "personal", "stretch", ["date": today, "from": "11:00", "to": "11:30"]).text.contains("30m"),
        "a page by page site too")
    check(
        told().segments.contains { ActivityDay.judgedTopic($0.key) == .learning && ActivityDay.judgedKind($0.key) == .personal },
        "and it keeps its topic")
    check(label(figma, "work", "stretch", ["date": today, "from": "20:00", "to": "21:00"]).failed, "not where it was not used")
    check(label(figma, "work", "stretch", ["date": "../../x", "from": "10:00", "to": "11:00"]).failed, "a date is a date")
    check(label("Nothing", "work", "always").failed && label(figma, "fun", "always").failed, "only known apps and kinds")

    check(!label(canva, "personal", "always").failed, "a rule for a site")
    equal(minutes(.unsorted), 0, "sorts it")
    own = [canva: .work]
    var kinds = ActivityKinds(overrides: own, suggested: [canva: .distraction])
    kinds.agreed = [canva: .personal]
    equal(kinds.kind(of: canva), .work, "the user's own choice wins")
    check(label(canva, "distraction", "always").failed, "and cannot be changed from here")
    kinds.overrides = [:]
    equal(kinds.kind(of: canva), .personal, "over an AI's guess the rule wins")

    // The tree: personal time during a task counts against it, unless it was meant so.
    let free = TaskApps(), drawn = told().slots(kinds: ActivityKinds(), plan: plan, calendar: utc)
    equal(Array(drawn)[84], "b", "drawing in the drawing task is fine")
    equal(free.kind(of: canva, during: "Client logo", on: today, kinds: kinds), .distraction, "a personal app during other work is not")
    equal(free.kind(of: canva, during: nil, on: today, kinds: kinds), .personal, "outside a task it is just personal")
    var picky = TaskApps()
    picky.set([figma], for: "Client logo", on: today)
    equal(
        picky.kind(of: youtube + "#work!", during: "Client logo", on: today, kinds: kinds), .work,
        "time called work is work, whatever the task's apps")
    equal(picky.kind(of: youtube + "#work", during: "Client logo", on: today, kinds: kinds), .distraction, "a guess about a page is not")
    equal(labels.load().key(figma, at: at(850), plan: plan, calendar: utc), figma + "#personal!", "the moment is told like the day")

    let scripts = PlanningFacts.files.map {
        URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("\($0).js")
    }
    let planning =
        PlanningFacts(scripts: scripts, topics: { _ in .other })
        .report(
            activity: { _ in told() }, plans: PlanStore(directory: dir), kinds: kinds, now: now.addingTimeInterval(86_400), calendar: utc)
        ?? "nothing"
    check(planning.contains("personal") || planning.contains("work"), "the planning facts take labelled days")
    for text in [ask("get_stretches").text, ask("get_stretches", ["app": canva]).text, ask("list_labels").text, planning] {
        check(!text.isEmpty && !text.contains("Birthday"), "no page name reaches the AI")
    }

    check(ask("list_labels").text.contains("- 1: Figma [com.figma.Desktop] is personal during the task \"drawing\""), "labels are listed")
    for id in 1...4 { check(!ask("undo_label", ["id": id]).failed, "label \(id) is taken back") }
    check(ask("undo_label", ["id": 1]).failed, "only once")
    equal(told(), day, "and the day is as it was")
    equal(try? Data(contentsOf: dir.appendingPathComponent("activity/\(today).json")), recorded, "what was recorded was never touched")

    try? Data("{oops".utf8).write(to: dir.appendingPathComponent("labels.json"))
    check(label(figma, "personal", "always").failed, "a damaged file is not written over")
    equal((try? Data(contentsOf: dir.appendingPathComponent("labels.json"))), Data("{oops".utf8), "but left alone")
}
