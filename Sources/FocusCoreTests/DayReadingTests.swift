import FocusCore
import Foundation

func runDayReadingTests() {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    let kinds = ActivityKinds()
    func day(_ parts: [(String, Double)]) -> ActivityDay {
        var made = ActivityDay(day: "2026-12-15"), at = t0
        for (key, minutes) in parts {
            let end = at.addingTimeInterval(minutes * 60)
            made.apps[key, default: AppUse(name: key, seconds: 0)].seconds += minutes * 60
            made.segments.append(ActivitySegment(key: key, start: at, end: end))
            at = end
        }
        return made
    }
    func read(_ parts: [(String, Double)], plan: [DayReading.Planned] = [], stretch: Double = 0) -> DayReading? {
        DayReading.read(
            day(parts), kinds: kinds, plan: plan, stretch: stretch * 60,
            now: t0.addingTimeInterval(86_400))
    }
    let work = "com.apple.Terminal", play = "site:youtube.com", other = "com.example.x"

    check(read([(work, 5)]) == nil, "too little to judge")
    equal(read([(work, 60), (play, 5)])?.action, DayReading.Action.none, "a good day asks for nothing")
    equal(
        read([(work, 20), (play, 70)])?.verdict,
        "Distractions are winning: 1h 10m against 20m of work.", "says it plainly")
    equal(read([(work, 20), (play, 70)])?.action, .block, "and offers the blocker")
    equal(read([(work, 10), (other, 60)])?.action, DayReading.Action.none, "unlabelled time is not judged")
    let asked = day([("com.apple.Safari", 60), (other, 10), (work, 30)])
    equal(DayReading.question(asked, kinds: kinds, excluding: [])?.key, other, "asks about an app, never a browser")
    check(DayReading.question(asked, kinds: kinds, excluding: [other]) == nil, "and not about excluded ones")
    equal(read([(work, 100)], stretch: 100)?.action, .rest, "a long stretch asks for a break first")

    equal(read([(work, 22)])?.verdict, "Too early to judge today: 22m counted so far.", "22 minutes are not a good day")

    func hour(_ parts: [(String, Double)]) -> DayReading? { DayReading.readHour(day(parts), kinds: kinds) }
    equal(hour([(work, 40), (play, 12)])?.verdict, "Mostly on track: 40m of work, 12m distracted.", "an hour in words")
    equal(hour([(work, 10), (play, 40)])?.action, .block, "a drifting hour offers the blocker")
    equal(hour([(work, 50)])?.verdict, "Focused hour: 50m of work.", "a focused hour")
    equal(
        hour((0..<20).map { ($0 % 2 == 0 ? work : "com.apple.dt.Xcode", 2) })?.verdict,
        "Jumpy hour: you switched 19 times.", "switching counts")

    var utc = Calendar(identifier: .gregorian); utc.timeZone = TimeZone(identifier: "UTC")!
    let full = day([(work, 60), (play, 30)])
    check(DayReading.readWeek([full], kinds: kinds) == nil, "one day is not a week")
    equal(
        DayReading.readWeek([full, full], kinds: kinds, calendar: utc)?.verdict,
        "A usual day is 1h of work and 30m of distractions.", "a week is read as a usual day")
    equal(full.worstHour(kinds: kinds, calendar: utc)?.hour, 9, "the worst hour is found")
    let cut = full.slice(from: t0.addingTimeInterval(3000), to: t0.addingTimeInterval(4200))
    equal(cut.seconds(.work, kinds: kinds), 600, "a slice keeps the work inside it")
    equal(cut.seconds(.distraction, kinds: kinds), 600, "and the distraction")

    let task = DayReading.Planned(name: "Time panel", start: t0, end: t0.addingTimeInterval(3600))
    equal(
        read([(work, 40), (play, 30)], plan: [task])?.advice,
        "You lost 20m to distractions during “Time panel”. Block them before the next task.",
        "only the overlap with the task counts")

    equal(KindClassifier.subject(key: "site:figma.com", name: "figma.com"), "figma.com", "a public site may be asked about")
    check(KindClassifier.subject(key: "site:localhost:3773", name: "T3 Code") == nil, "this Mac is not")
    check(KindClassifier.subject(key: "site:192.168.1.4", name: "192.168.1.4") == nil, "nor a private address")
    check(KindClassifier.subject(key: "site:wiki.corp", name: "wiki.corp") == nil, "nor a private name")
    func reply(_ choice: String, _ confidence: Double) -> ActivityKind? {
        KindClassifier.kind(from: Data(#"{"answers":{"kind":{"type":"choice","choice":"\#(choice)","confidence":\#(confidence)}}}"#.utf8))
    }
    equal(reply("distraction", 1), .distraction, "a sure answer is used")
    equal(reply("work", 0.25), .unsorted, "an unsure one is left to the user")
    equal(reply("unclear", 0.9), .unsorted, "so is unclear")
    check(KindClassifier.kind(from: Data("oops".utf8)) == nil, "nonsense is not an answer")
    let guessed = ActivityKinds(overrides: ["site:a.com": .work], suggested: ["site:a.com": .distraction, "site:b.com": .distraction])
    equal(guessed.kind(of: "site:a.com"), .work, "the user outranks the model")
    check(guessed.distractions.sites.contains("b.com"), "a guessed distraction is blocked")

    let judged = ActivityDay.judgedKey("site:youtube.com", .work)
    equal(kinds.kind(of: judged), .work, "a tutorial on YouTube is work")
    check(
        !ActivityKinds(overrides: [ActivityDay.judgedKey("site:google.com", .distraction): .distraction])
            .distractions.sites.contains { $0.contains("google") }, "one bad search does not block Google")
    equal(KindClassifier.cleanTitle("(3) Cats - YouTube"), "Cats - YouTube", "unread counts are not a new page")
    equal(KindClassifier.cleanTitle("(Official) Song"), "(Official) Song", "other brackets stay")
    check(KindClassifier.cleanTitle("  ") == nil, "no title, no question")

    func page(_ odds: String, plan: String = "work") -> ActivityKind? {
        KindClassifier.pageKind(
            from: Data(
                #"{"answers":{"kind":{"choice":"x","probabilities":{\#(odds)}},"plan":{"choice":"\#(plan)"}}}"#.utf8))
    }
    equal(page(#""on_plan":1"#, plan: "leisure"), .planned, "music while the plan says music is a planned break")
    equal(page(#""on_plan":0.9"#), .work, "a page for the planned work is work")
    equal(page(#""on_plan":0.19,"other_work":0.57,"distraction":0.12"#, plan: "leisure"), .work, "other useful work is work")
    equal(page(#""distraction":0.94"#, plan: "leisure"), .distraction, "cats are still a distraction")
    equal(page(#""on_plan":0.35,"distraction":0.57"#), .unsorted, "an unsure page is not judged")
    check(
        String(decoding: KindClassifier.pageBody(site: "a.com", title: "t", plan: " ") ?? Data(), as: UTF8.self)
            .contains("planned_task") == false, "no plan, no plan question")
    equal(ActivityKinds().kind(of: ActivityDay.judgedKey("site:youtube.com", .planned)), .planned, "a break is filed as one")

    func priced(_ dollars: Double) -> Data { Data("{\"usage\":{\"cost\":\(dollars)}}".utf8) }
    var spend = DailySpend(day: "2026-12-15", dollars: 0)
    spend.add(reply: priced(2.5), on: "2026-12-15")
    check(spend.allows(on: "2026-12-15"), "under the limit it keeps asking")
    spend.add(reply: priced(0.5), on: "2026-12-15")
    check(!spend.allows(on: "2026-12-15"), "at three dollars it stops")
    check(spend.allows(on: "2026-12-16"), "and starts again the next day")
    spend.add(reply: priced(0.25), on: "2026-12-16")
    equal(spend.spent(on: "2026-12-16"), 0.25, "from zero")
    var silent = DailySpend(day: "d", dollars: 0)
    silent.add(reply: Data("{}".utf8), on: "d")
    check(silent.spent(on: "d") > 0, "a reply without a price still counts")

    let late = Date(timeIntervalSince1970: 1_800_057_600 - 600)
    let past = ActivityDay.imported(
        [
            ActivitySegment(key: "a", start: late, end: late.addingTimeInterval(1200)),
            ActivitySegment(key: "b", start: late.addingTimeInterval(900), end: late.addingTimeInterval(1500)),
        ], name: { $0 }, calendar: utc)
    equal(past.map(\.total), [600, 900], "imported time splits at midnight and never overlaps")

    func span(_ key: String, _ from: Double, _ to: Double) -> ActivitySegment {
        ActivitySegment(key: key, start: t0.addingTimeInterval(from), end: t0.addingTimeInterval(to))
    }
    let laid = ActivityDay.imported(
        ActivityDay.overlay(
            sites: [span("site:youtube.com", 600, 1800), span("site:x.com", 1700, 2400), span("site:late.com", 5000, 6000)],
            on: [span("com.apple.Safari", 0, 3600), span("slack", 3600, 5400)], browsers: ["com.apple.Safari"]),
        name: { $0 }, calendar: utc)[0]
    equal(laid.total, 5400, "websites replace browser time instead of adding to it")
    equal(laid.apps["site:youtube.com"]?.seconds, 1100, "a site gets its minutes, until the next one opens")
    equal(laid.apps["site:x.com"]?.seconds, 700, "the newer page wins an overlap")
    let stuck = ActivityDay.imported(
        ActivityDay.overlay(
            sites: [
                span("site:stuck.com", 0, 50_000), span("site:accounts.google.com", 300, 3000), span("site:a.com", 600, 1200),
                span("site:b.com", 1200, 1800),
            ],
            on: [span("com.apple.Safari", 0, 2400)], browsers: ["com.apple.Safari"]), name: { $0 }, calendar: utc)[0]
    equal(stuck.apps["site:stuck.com"]?.seconds, 600, "a record that never closed ends at the next page")
    equal(stuck.apps["site:b.com"]?.seconds, 600, "and does not swallow later ones")
    check(stuck.apps["site:accounts.google.com"] == nil, "an embedded sign-in box is not a visit")
    equal(laid.apps["com.apple.Safari"]?.seconds, 1800, "the rest stays the browser")
    check(laid.apps["site:late.com"] == nil, "a tab behind another app does not count")

    var own = ActivityDay(day: laid.day, apps: ["slack": AppUse(name: "Slack", seconds: 900)])
    own.segments = [span("slack", 4500, 5100)]
    let joined = own.preceded(by: laid)
    equal(joined.total, 5100, "the morning is joined to the afternoon without overlap")

    func second(_ content: String) -> ActivityKind? {
        let reply: [String: Any] = ["choices": [["message": ["content": content]]]]
        return SecondOpinion.kind(from: (try? JSONSerialization.data(withJSONObject: reply)) ?? Data())
    }
    equal(second(#"{"what_it_is":"x","kind":"work","confidence":0.88}"#), .work, "a second opinion settles it")
    equal(second(#"{"what_it_is":"x","kind":"work","confidence":0.55}"#), .unsorted, "unless it is guessing")
    equal(second(#"{"what_it_is":"x","kind":"unsure","confidence":0.9}"#), .unsorted, "or says so")
    equal(second("sorry"), .unsorted, "or answers something else")
    equal(second(#"{"what_it_is":"x","kind":"break","confidence":0.9}"#), .planned, "a planned break is understood")
    equal(DayReading.questions(asked, kinds: kinds, excluding: [], atLeast: 60).map(\.key), [other], "questions skip browsers")

    let song = ActivityDay.judgedKey("site:youtube.com", .distraction, .music)
    equal(kinds.kind(of: song), .distraction, "a topic does not hide the kind")
    equal(Topic.of(song, known: ["site:youtube.com": .video]), .music, "the page outranks its site")
    equal(Topic.of(judged, known: ["site:youtube.com": .video]), .video, "else the site's topic")
    equal(Topic.of("site:localhost:3000", known: [:]), .coding, "what runs on this Mac is being built")
    equal(
        Topic.of("site:refero.design", known: ["site:refero.design": .business], chosen: ["site:refero.design": .design]),
        .design, "the user's own topic wins")
    equal(Topic.of(judged, known: [:], chosen: ["site:youtube.com": .learning]), .learning, "also where only the kind was judged")
    equal(Topic.of(song, known: [:], chosen: ["site:youtube.com": .learning]), .music, "but a page is still about what it is about")
    equal(Topic.of("com.example.new", known: [:]), .other, "a new app has no topic yet")
    let topicReply = try! JSONSerialization.data(withJSONObject: [
        "choices": [
            [
                "message": [
                    "content": #"""
                    {"items":[{"app_or_website":"song.com","category":"Music","confidence":0.9},{"app_or_website":"x","category":"Games","confidence":0.9},
                    {"app_or_website":"a","category":"Nope","confidence":0.9},{"app_or_website":"c","category":"Sales & business","confidence":0.4},
                    {"app_or_website":"d","category":"Design"}]}
                    """#
                ]
            ]
        ]
    ])
    equal(
        Topic.read(topicReply, subjects: ["a", "neon.tech", "c", "d", "song.com"]), ["song.com": .music, "c": .other, "d": .other],
        "an answer belongs to the name it repeats, whatever its place, and a guess is left to the user")
    let topicBody = String(decoding: Topic.body(subjects: ["a"]) ?? Data(), as: UTF8.self)
    let order = ["app_or_website", "brief", "category", "confidence"].compactMap { topicBody.range(of: "\"\($0)\":{")?.lowerBound }
    check(order.count == 4 && order == order.sorted(), "a name is repeated, then described, then sorted")
    check(Topic.read(Data("x".utf8), subjects: ["a"]) == nil, "no answer, no topics")

    let pulled = DistractionPattern(
        day([(work, 20), (play, 5), (work, 0.5), (play, 5), (work, 30), ("site:x.com", 2), (work, 5), (play, 3)]),
        kinds: kinds, calendar: utc)
    equal(pulled.visits, 3, "a glance back at work does not end a distraction")
    equal(pulled.seconds, 900, "all of it is counted")
    equal(pulled.usual, play, "what pulls most often is named")
    equal(pulled.byHour.reduce(0, +), 900, "the hours add up")
    equal(pulled.sentence(naming: false), "3 times, about 5m each. Most often: site:youtube.com.", "said in words")
    check(
        DistractionPattern(day((0..<40).map { ($0 % 2 == 0 ? work : play, 2) }), kinds: kinds, calendar: utc)
            .sentence(naming: false, days: 5).hasPrefix("About 4 times a day, 2m each."), "a week is told per day")
}
