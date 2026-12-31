import FocusCore
import Foundation

func runTimeMCPTests() {
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = TimeZone(identifier: "UTC")!
    let midnight = Date(timeIntervalSince1970: 1_800_057_600)
    let now = midnight.addingTimeInterval(12 * 3600)
    let key = ActivityTracker.dayKey(now, calendar: utc)
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("tp-mcp-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }

    var day = ActivityDay(day: key)
    for (app, name, from, to) in [("com.apple.Terminal", "Terminal", 660.0, 690.0), ("site:youtube.com", "youtube.com", 690, 710)] {
        day.apps[app] = AppUse(name: name, seconds: (to - from) * 60)
        day.segments.append(
            ActivitySegment(
                key: app, start: midnight.addingTimeInterval(from * 60),
                end: midnight.addingTimeInterval(to * 60)))
    }
    ActivityStore(directory: dir).save(day)
    PlanStore(directory: dir).save([PlannedTask(start: 660, end: 720, name: "Write\nreport", done: false)], day: key)
    let server = TimeMCP(directory: dir, kinds: { ActivityKinds() }, now: { now }, calendar: utc)

    func send(_ method: String, _ params: [String: Any] = [:]) -> [String: Any] {
        let data = try! JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": 1, "method": method, "params": params])
        let reply = server.reply(to: String(decoding: data, as: UTF8.self)) ?? "{}"
        check(!reply.contains("\n"), "\(method) answers on one line")
        return (try? JSONSerialization.jsonObject(with: Data(reply.utf8))) as? [String: Any] ?? [:]
    }
    func text(_ tool: String, _ arguments: [String: Any] = [:]) -> (String, Bool) {
        let result = send("tools/call", ["name": tool, "arguments": arguments])["result"] as? [String: Any] ?? [:]
        let content = result["content"] as? [[String: Any]] ?? []
        return (content.first?["text"] as? String ?? "", result["isError"] as? Bool ?? true)
    }

    let hello = send("initialize", ["protocolVersion": "2025-03-26"])["result"] as? [String: Any]
    equal(hello?["protocolVersion"] as? String, "2025-03-26", "agrees on the client's version")
    check(server.reply(to: #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#) == nil, "notifications get no answer")
    let tools = (send("tools/list")["result"] as? [String: Any])?["tools"] as? [[String: Any]] ?? []
    equal(tools.count, 8, "eight tools")
    equal(
        tools.filter { ($0["annotations"] as? [String: Any])?["readOnlyHint"] as? Bool != true }.compactMap { $0["name"] as? String },
        ["set_label", "undo_label"], "only labels can be changed")

    check(text("get_day").0.contains("Write report: 30m work, 20m distraction"), "a day says what happened during a task")
    check(text("get_last_hour").0.contains("11:30–11:50 youtube.com (distraction)"), "the last hour is in order")
    check(text("get_days", ["days": 3]).0.contains("3 days, 1 with records"), "several days")
    check(text("get_day", ["date": "../../secrets"]).1, "a date is not a path")
    check(text("get_planning_facts").1, "without its scripts the planning tool says so")

    // The real scripts, from the folder the tests run in.
    let folder = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    let planner = PlanningFacts(scripts: PlanningFacts.files.map { folder.appendingPathComponent("\($0).js") }, topics: { _ in .other })
    let plans = PlanStore(directory: dir), yesterday = "2027-01-15", tomorrow = "2027-01-17"
    var before = ActivityDay(day: yesterday)
    let start = midnight.addingTimeInterval(-86_400 + 600 * 60)
    before.apps = [
        "com.apple.Terminal": AppUse(name: "Terminal", seconds: 5400), "site:youtube.com": AppUse(name: "youtube.com", seconds: 1200),
    ]
    before.segments = [
        ActivitySegment(key: "com.apple.Terminal", start: start, end: start.addingTimeInterval(5400)),
        ActivitySegment(key: "site:youtube.com", start: start.addingTimeInterval(5400), end: start.addingTimeInterval(6600)),
    ]
    ActivityStore(directory: dir).save(before)
    plans.save([PlannedTask(start: 540, end: 600, name: "Edit", done: false)], day: yesterday)
    plans.save([PlannedTask(start: 600, end: 660, name: "Edit", done: false)], day: yesterday)
    equal(plans.loadFirst(day: yesterday)?.first?.start, 540, "the first plan of a day stays")
    equal(plans.load(day: yesterday).first?.start, 600, "beside the last one")
    equal(plans.days(), [yesterday, key], "and is not a day of its own")
    plans.saveUpcoming(
        PlanStore.Upcoming(
            saved: "2027-01-16 12:00", days: [tomorrow: [PlannedTask(start: 600, end: 660, name: "Call\nhome", done: false)]]))
    let facts =
        planner.report(activity: ActivityStore(directory: dir).load, plans: plans, kinds: ActivityKinds(), now: now, calendar: utc) ?? ""
    for part in [
        "\(yesterday): work 1h 30m, lost 20m, 1 drift,", "1 moved", "\(tomorrow): 1h planned", "10:00–11:00 Call home",
        "- Edit: planned once, 1h;",
    ] {
        check(facts.contains(part), "planning facts say: \(part)")
    }
    check(!facts.contains("undefined") && !facts.contains("NaN"), "and nothing is left blank")
    if ProcessInfo.processInfo.environment["SHOW_FACTS"] != nil { print(facts) }

    check(text("delete_everything").1, "unknown tools are refused")
}
