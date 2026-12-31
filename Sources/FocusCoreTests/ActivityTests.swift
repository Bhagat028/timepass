import Foundation
import FocusCore

func runActivityTests() {
    print("\n-- activity --")
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "UTC")!
    let t0 = cal.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 10))!
    let key = ActivityTracker.dayKey(t0, calendar: cal)
    equal(key, "2026-12-15", "day key is the local calendar day")

    func fresh() -> ActivityTracker { ActivityTracker(today: ActivityDay(day: key), calendar: cal) }
    func run(_ t: inout ActivityTracker, from: TimeInterval, to: TimeInterval, app: String) {
        for s in stride(from: from, through: to, by: 15) {
            t.sample(now: t0.addingTimeInterval(s), present: true, idleSeconds: 0, bundleID: app, name: app)
        }
    }

    var t = fresh()
    run(&t, from: 0, to: 600, app: "a")
    run(&t, from: 615, to: 900, app: "b")
    equal(t.today.apps["a"]?.seconds, 600, "time goes to the app in front")
    equal(t.today.apps["b"]?.seconds, 300, "switching apps splits the time")
    equal(t.stretch, 900, "the stretch runs across apps")

    t.sample(now: t0.addingTimeInterval(8000), present: true, idleSeconds: 0, bundleID: "b", name: "b")
    equal(t.today.total, 900, "a sleep-sized gap is never credited")
    equal(t.stretch, 0, "a long gap counts as a break")

    var idle = fresh()
    run(&idle, from: 0, to: 600, app: "a")
    // Last input at 420s; presence flips at 615s with 195s of silence.
    idle.sample(now: t0.addingTimeInterval(615), present: false, idleSeconds: 195, bundleID: "a", name: "a")
    equal(idle.today.total, 420, "walking away takes back the silent minutes")
    equal(idle.stretch, 420, "and shortens the stretch to match")
    idle.sample(now: t0.addingTimeInterval(660), present: true, idleSeconds: 0, bundleID: "a", name: "a")
    equal(idle.stretch, 420, "a short absence is not a break")

    var late = fresh()
    let midnight = cal.date(from: DateComponents(year: 2026, month: 12, day: 16))!
    for s in stride(from: -30.0, through: 30, by: 15) {
        late.sample(now: midnight.addingTimeInterval(s), present: true, idleSeconds: 0, bundleID: "a", name: "a")
    }
    equal(late.today.day, "2026-12-16", "a new day starts a new record")
    equal(late.stretch, 60, "but midnight is not a break")

    var kinds = ActivityKinds()
    equal(kinds.kind(of: "com.apple.Terminal"), .work, "known work app")
    equal(kinds.kind(of: "com.apple.Safari"), .unsorted, "a browser is never guessed")
    kinds.overrides["com.apple.Safari"] = .work
    equal(kinds.kind(of: "com.apple.Safari"), .work, "the user's answer wins")

    equal(ActivityDay.siteKey("https://www.YouTube.com/watch?v=1"), "site:youtube.com", "a site is its host, never the page")
    check(ActivityDay.siteKey("file:///x/block.html") == nil, "our own block page is not a site")
    equal(ActivityDay.siteKey("http://127.0.0.1:3773/chat"), "site:localhost:3773", "local apps are told apart by port")
    equal(kinds.kind(of: "site:localhost:3773"), .work, "and count as work until told otherwise")
    equal(kinds.kind(of: "site:m.youtube.com"), .distraction, "a subdomain inherits")
    equal(kinds.kind(of: "site:notyoutube.com"), .unsorted, "a lookalike does not")
    kinds.overrides["site:youtube.com"] = .work
    equal(kinds.kind(of: "site:m.youtube.com"), .work, "and follows a correction")
    check(!kinds.distractions.sites.contains("youtube.com"), "a corrected site is not blocked")
    check(kinds.distractions.apps.contains("com.hnc.Discord"), "distracting apps are")

    let plain = ActivityKinds()
    var mix = fresh()
    run(&mix, from: 0, to: 600, app: "com.apple.Terminal")
    run(&mix, from: 615, to: 900, app: "site:youtube.com")
    run(&mix, from: 915, to: 1200, app: "site:reddit.com")
    equal(mix.today.segments.count, 3, "one segment per run")
    equal(
        mix.today.seconds(.distraction, kinds: plain, from: t0, to: t0.addingTimeInterval(900)), 300,
        "time inside a planned task")
    equal(
        mix.today.currentRun(of: .distraction, kinds: plain, now: t0.addingTimeInterval(1200)), 600,
        "hopping between distractions is one run")
    equal(mix.today.currentRun(of: .work, kinds: plain, now: t0.addingTimeInterval(1200)), 0, "not working now")
    equal(idle.today.segments.first?.end, t0.addingTimeInterval(420), "walking away trims the timeline too")
    var twoApps = fresh()
    run(&twoApps, from: 0, to: 480, app: "a")
    run(&twoApps, from: 495, to: 600, app: "b")
    twoApps.sample(now: t0.addingTimeInterval(615), present: false, idleSeconds: 195, bundleID: "b", name: "b")
    equal(twoApps.today.apps["a"]?.seconds, 420, "silence is taken back from each app it ran through")
    equal(twoApps.today.apps["b"]?.seconds, 0, "and only its own share")
    equal(
        twoApps.today.segments.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) }, twoApps.today.total,
        "the timeline is as long as the day")
    var past = fresh()
    for s in [-10.0, 5, 20] {
        past.sample(now: midnight.addingTimeInterval(s), present: true, idleSeconds: 0, bundleID: "a", name: "a")
    }
    equal(past.today.segments.first?.start, midnight, "a day starts at midnight, not before")
    equal(past.today.total, 20, "and holds only its own seconds")
    let old = #"{"day":"2026-12-15","apps":{"a":{"name":"A","seconds":5}}}"#
    equal((try? JSONDecoder().decode(ActivityDay.self, from: Data(old.utf8)))?.total, 5, "reads files without a timeline")

    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("activity-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = ActivityStore(directory: dir)
    equal(store.load(day: key).total, 0, "a missing day is empty")
    store.save(idle.today)
    equal(store.load(day: key), idle.today, "a day round-trips")
}
