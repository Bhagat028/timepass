import AppKit
import FocusCore
import WebKit

// The whole chain, with the app's own code: made-up apps and sites are sampled,
// sorted and matched with a plan, and both pages must then tell the same story.
// The app itself is never launched, and nothing it draws is put on the screen.

let repo = URL(fileURLWithPath: CommandLine.arguments[1]), home = CommandLine.arguments[2]
// Without this the test would write into the real app's data.
guard BlockStore.defaultDirectory.path.hasPrefix(home) || BlockStore.defaultDirectory.path.hasPrefix("/private" + home) else {
    print("FAIL  the data folder is not the spare one: \(BlockStore.defaultDirectory.path)")
    exit(1)
}

final class AlwaysHere: PresenceMonitor {
    override var isPresent: Bool { true }
}

let calendar = Calendar.current, launched = Date(), midnight = calendar.startOfDay(for: launched)
let minuteNow = Int(launched.timeIntervalSince(midnight) / 60)
guard (300...1330).contains(minuteNow) else {
    print("The made-up day needs a few hours before now and one after. Run this between 5am and 10:10pm.")
    exit(1)
}
/// All times are in minutes from here, the start of the slot that is on now.
let base = minuteNow / 10 * 10
let dayKey = ActivityTracker.dayKey(launched)

_ = NSApplication.shared
let defaults = UserDefaults.standard
// The spare home does not cover settings. These are kept under the test's own name,
// and must not be there for the next run.
let settings = ProcessInfo.processInfo.processName
defaults.removePersistentDomain(forName: settings)
defaults.set(0, forKey: "dayStartMin")
defaults.set(1440, forKey: "dayEndMin")
let app = AppDelegate()
app.presence = AlwaysHere()
// The warnings are counted, not heard.
var beeps = 0
app.beep = { beeps += 1 }

// MARK: - Helpers

func wait(_ seconds: TimeInterval = 0.05, until ready: () -> Bool = { false }) {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end, !ready() { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
}

func page(_ file: String, start: String) -> WKWebView {
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    config.setURLSchemeHandler(AppIcons(), forURLScheme: AppIcons.scheme)
    config.userContentController.addUserScript(
        WKUserScript(
            source: """
                window.PAGE_ERRORS = [];
                window.addEventListener('error', e => e.message && PAGE_ERRORS.push(e.message));
                \(start)
                """, injectionTime: .atDocumentStart, forMainFrameOnly: true))
    let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 900), configuration: config)
    view.loadFileURL(repo.appendingPathComponent(file), allowingReadAccessTo: repo)
    wait(15) { !view.isLoading && view.estimatedProgress >= 1 }
    return view
}

/// Runs a script whose last value is anything JSON can hold.
func ask(_ view: WKWebView, _ script: String) -> Any? {
    var answer: Any?, done = false
    view.evaluateJavaScript(script) { value, error in
        if let error { check(false, "script ran: \(error.localizedDescription)") }
        answer = value
        done = true
    }
    wait(10) { done }
    return answer
}
func text(_ view: WKWebView, _ id: String) -> String {
    ask(view, "document.getElementById('\(id)').textContent") as? String ?? "(nothing)"
}

func task(_ name: String, _ start: Int, _ minutes: Int, done: Bool = false) -> [String: Any] {
    ["id": name, "name": name, "date": dayKey, "start": base + start, "duration": minutes, "done": done, "source": "local"]
}
func setPlan(_ tasks: [[String: Any]]) {
    let data = try! JSONSerialization.data(withJSONObject: tasks)
    defaults.set(String(decoding: data, as: UTF8.self), forKey: "plannerTasksJSON")
    _ = ask(app.webView, "window.__tpSetTasks(\(String(decoding: data, as: UTF8.self))), true")
}

/// The Mac in use from one minute to another, as the app samples it: every 15 seconds.
var expectedSeconds = 0.0
func use(_ key: String, _ name: String, _ from: Double, _ to: Double, videoBeside: Bool = false, handsOff: Bool = false) {
    var at = midnight.addingTimeInterval((Double(base) + from) * 60)
    let end = min(Date(), midnight.addingTimeInterval((Double(base) + to) * 60))
    let start = at, video = BrowserPage(site: tube, title: "A film - YouTube")
    func look() {
        app.record(
            .init(
                now: at, idle: handsOff ? at.timeIntervalSince(start) : 0, key: key, name: name,
                video: videoBeside ? (video, "com.google.Chrome", false) : nil))
    }
    // A look after a gap only says that the user is back.
    look()
    while at < end {
        let next = min(end, at.addingTimeInterval(15))
        expectedSeconds += next.timeIntervalSince(at)
        at = next
        look()
    }
    app.activityStore.save(app.activity.today)
}

var timeMap: WKWebView!
/// Hands both pages what the app would, and lets them draw.
func push() {
    app.pushActivity()
    _ = ask(timeMap, "window.__tpSetScreenTime(\(app.screenTimeJSON)), true")
    _ = ask(app.webView, "true")
}

func screenTime() -> [String: Any] {
    (try? JSONSerialization.jsonObject(with: Data(app.screenTimeJSON.utf8))) as? [String: Any] ?? [:]
}

/// Each plant on a land: the task it belongs to and which picture it is.
func plants(_ view: WKWebView, land: String) -> [String: String] {
    ask(
        view,
        """
        Object.fromEntries([...document.querySelectorAll('#\(land) .garden-tree')].map(tree =>
          [tree.title.split(', ')[0], tree.style.backgroundPosition + (tree.dataset.state === 'dead' ? ' dead' : '')]))
        """) as? [String: String] ?? [:]
}
/// The animals on a land, the newest one last.
func animals(_ view: WKWebView, land: String) -> [String] {
    ask(view, "[...document.querySelectorAll('#\(land) .garden-animal')].map(animal => animal.title)") as? [String] ?? []
}
func picture(_ sprite: Int) -> String { "\(sprite % 6 * 20)% \(sprite / 6 * 25)%" }

/// What must hold after every step, whatever the day looks like.
func agree(_ step: String) {
    print("\n\(step)")
    push()
    let ranges = screenTime()["ranges"] as? [String: [String: Any]] ?? [:]
    for name in ["hour", "day", "week"] {
        let items = ranges[name]?["items"] as? [[String: Any]] ?? [], totals = ranges[name]?["totals"] as? [String: Int] ?? [:]
        let bySite = items.reduce(0) { $0 + ($1["seconds"] as? Int ?? 0) }, byKind = totals.values.reduce(0, +)
        // Less than half a minute in an app is left out of the list.
        check(abs(bySite - byKind) <= items.count + 34, "\(name): apps add up to the total (\(bySite) and \(byKind) s)")
        for (kind, seconds) in totals {
            let sum = items.filter { $0["kind"] as? String == kind }.reduce(0) { $0 + ($1["seconds"] as? Int ?? 0) }
            check(abs(sum - seconds) <= items.count + 31, "\(name): \(kind) is the same by app and in total")
        }
    }
    let day = ranges["day"] ?? [:], log = day["log"] as? [[Any]] ?? []
    // Start, end and place in minutes, and the name of the page where one is known.
    let times = log.compactMap { row in row.prefix(2).compactMap { ($0 as? NSNumber)?.doubleValue } }.filter { $0.count == 2 }
    equal(times.count, log.count, "every visit has a start and an end")
    let logged = times.reduce(0.0) { $0 + ($1[1] - $1[0]) * 60 },
        total = Double((day["totals"] as? [String: Int] ?? [:]).values.reduce(0, +))
    check(abs(total - expectedSeconds) <= 5, "the day holds what was used (\(Int(total)) of \(Int(expectedSeconds)) s)")
    check(abs(logged - total) <= Double(log.count) * 12 + 5, "the story of the day is as long as the day")

    let lost = text(timeMap, "aLost"), told = text(timeMap, "nLost")
    // "You lost 1h 37m." there is "1h 37m lost" here.
    check(
        lost.isEmpty ? told.first?.isNumber != true : told.hasPrefix(lost.dropFirst("You lost ".count).dropLast() + " lost"),
        "Today and Topics lost the same: \(told)")

    // What the day says, read off the page as a person would: in short, then every visit.
    let sums =
        ask(
            timeMap,
            """
            (() => {
              const seconds = text => (/(\\d+)h/.exec(text)?.[1] || 0) * 3600 + (/(\\d+)m/.exec(text)?.[1] || 0) * 60 + +(/(\\d+)s/.exec(text)?.[1] || 0);
              const add = nodes => [...nodes].reduce((all, node) => all + seconds(node.lastChild.textContent), 0);
              const rows = [...document.querySelectorAll('#nDay .d-row:not(.left, .ahead)')];
              const short = [rows.length, add(rows.map(row => row.querySelector('.d-long'))) / 60,
                (document.getElementById('nMost').textContent.match(/(\\d+h ?)?(\\d+m)?(?= on the| hands| not)/g) || []).reduce((all, text) => all + seconds(text), 0) / 60];
              document.getElementById('vAll').click();
              for (let closed; closed = document.querySelector('#nVisits .v-hour[aria-expanded="false"]');) closed.click();
              [...document.querySelectorAll('#nVisits .v-more')].find(node => node.textContent.startsWith('Show all'))?.click();
              const list = ['.v-row:has(.v-dots) .v-long', '.v-hour i', '.place .v-long'].map(each => add(document.querySelectorAll('#nVisits ' + each)));
              [...document.querySelectorAll('#nVisits .v-more')].find(node => node.textContent === 'Show fewer')?.click();
              document.getElementById('vShort').click();
              return [...short, ...list];
            })()
            """) as? [Int] ?? []
    check(sums.count == 6, "the day can be read")
    if sums.count == 6, sums[0] > 0 {
        equal(sums[1], sums[2], "the rows add up to the day (\(sums[1]) min)")
        check(abs(Double(sums[3]) - total) <= 5, "every visit together is the day (\(sums[3]) of \(Int(total)) s)")
        equal(sums[4], sums[3], "by hour too")
        equal(sums[5], sums[3], "and by app and site")
    }

    let onWidget = plants(app.webView, land: "gardenLand"), onMap = plants(timeMap, land: "fLand")
    equal(animals(app.webView, land: "gardenLand").last, animals(timeMap, land: "fLand").last, "the newest animal is the same in both")
    for (task, plant) in onWidget where onMap[task] != nil {
        equal(onMap[task], plant, "the same plant in the widget and the forest: \(task.prefix(30))")
    }
    for view in [app.webView!, timeMap!] {
        equal(ask(view, "PAGE_ERRORS") as? [String], [], "no page errors")
    }
}

// MARK: - A made-up past and day

let effects = "com.adobe.AfterEffects", code = "com.google.antigravity", tube = "site:youtube.com", claude = "site:claude.ai"
let talk = "site:youtube.com#work/Learning"
let long = "sorting photos ( birds first and flowers after ) and then a letter to the museum about the old maps"

// Yesterday: one tree and one flower kept, one tree lost.
let yesterday = calendar.date(byAdding: .day, value: -1, to: midnight)!, yesterdayKey = ActivityTracker.dayKey(yesterday)
func pastVisit(_ key: String, _ from: Double, _ to: Double) -> ActivitySegment {
    ActivitySegment(key: key, start: yesterday.addingTimeInterval(from * 60), end: yesterday.addingTimeInterval(to * 60))
}
let old = [pastVisit(code, 600, 690), pastVisit(code, 700, 720), pastVisit(tube, 800, 860)]
var oldDay = ActivityDay(day: yesterdayKey, segments: old)
for each in old {
    oldDay.apps[each.key, default: AppUse(name: each.key == code ? "Antigravity" : "youtube.com", seconds: 0)].seconds += each.end
        .timeIntervalSince(each.start)
}
app.activityStore.save(oldDay)
app.planStore.save(
    [
        PlannedTask(start: 600, end: 690, name: "Old tree", done: false),
        PlannedTask(start: 700, end: 720, name: "Old flower", done: false),
        PlannedTask(start: 800, end: 860, name: "Old loss", done: false),
    ], day: yesterdayKey)
// What the sorting has named so far.
defaults.set([effects: "Design", code: "Coding", "site:youtube.com": "Video & films", claude: "AI tools"], forKey: "activityTopics")

app.webView = page(
    "index.html",
    start:
        "window.TIMEPASS_PROPS = {dayStartMin: 0, dayEndMin: 1440}; window.TIMEPASS_PANEL = 250; document.documentElement.classList.add('embed', 'framed');"
)
timeMap = page(
    "time-map.html", start: "window.TIMEPASS_PROPS = {dayStartMin: 0, dayEndMin: 1440, sessions: []}; window.TIMEPASS_SCREENTIME = null;")
check(ask(app.webView, "typeof window.__tpSetActivity") as? String == "function", "the panel loads")
check(ask(timeMap, "typeof window.__tpSetScreenTime") as? String == "function", "the time map loads")

// MARK: - The day, step by step

setPlan([])
agree("Nothing used and nothing planned yet")

use(effects, "Adobe After Effects 2026", -200, -140)
use(tube, "youtube.com", -140, -120)
use(code, "Antigravity", -110, -60)
use(talk, "youtube.com · Learning", -60, -50)
use(claude, "claude.ai", -40, -20)
agree("A day with no plan")
check(plants(app.webView, land: "gardenLand").isEmpty, "no plan, no plants on the widget")
let lostAt = screenTime()["ranges"] as? [String: [String: Any]]
equal((lostAt?["day"]?["totals"] as? [String: Int])?["distraction"], 1200, "20 minutes were lost")

let done = [task("Poster sketch", -200, 60), task(long, -140, 20), task("Read", -40, 20)]
let walk = task("Walk", 70, 30)
setPlan(done + [walk])
agree("A plan, matched with what was used")
equal(text(app.webView, "gardenDoing"), "Free time", "a gap is not the foreground app")
equal(text(app.webView, "gardenNext"), "Walk", "the next task has its own line")
check(text(app.webView, "gardenTimer").hasSuffix("until next task"), "the gap counts down to the next task")
let past = plants(app.webView, land: "gardenLand")
equal(past["Poster sketch"], picture(1), "an hour of work grew the tree that had just opened")
equal(past[long], picture(28) + " dead", "a flower lost to YouTube is a dead flower, under its whole name")
equal(past["Read"], picture(19), "20 minutes grew the flower that had just opened")
check(past["Walk"] == nil, "a task to come has no plant")
equal(text(timeMap, "fOpensName"), "Azalea", "the next plant")
equal(animals(timeMap, land: "fLand"), ["Butterfly", "Rabbit"], "four plants alive brought two animals")
equal(text(timeMap, "fOpensLeft"), "4 of 5 plants alive", "two from yesterday and two from today are alive")
equal(text(app.webView, "gardenNow"), "Lost to YouTube", "the dead flower says where its time went")
_ = ask(app.webView, "document.getElementById('gardenNow').click(), true")
check(text(app.webView, "gardenLost").contains(long), "a click names the task, in full")

setPlan(done + [task("Walk", 70, 30, done: true)])
agree("A task away from the Mac, ticked off")
equal(text(timeMap, "fOpensName"), "Lilac tree", "the fifth plant opened the Azalea")
equal(text(timeMap, "fOpensLeft"), "5 of 7 plants alive", "and counts towards the next")

// Now: a task that began ten minutes ago, on its own app.
let now = Double(minuteNow - base), current = task("Map study", -10, 60)
setPlan(done + [current, walk])
app.handleTaskApps(["task": "Map study", "keys": [claude]])
use(claude, "claude.ai", -10, now + 1)
agree("A task that is on")
equal(ask(app.webView, "document.documentElement.dataset.garden") as? String, "calm", "the widget is calm")
equal(text(app.webView, "gardenDoing"), "Map study", "and names the task")
equal(text(app.webView, "shortDate"), "Now", "the clock is labelled")
check(text(app.webView, "clockTime").contains(":"), "the live clock includes minutes")
equal(text(app.webView, "gardenNext"), "Walk", "the next task has no clock times attached")
check(text(app.webView, "gardenTimer").hasSuffix(" left"), "the countdown belongs to the task")
check(plants(app.webView, land: "gardenLand")["Map study"] != nil, "its plant grows on the widget")
equal(text(app.webView, "gardenNow"), "I am growing", "the active plant keeps its original message")
check(ask(app.webView, "document.getElementById('gardenNow').offsetWidth > 0") as? Bool == true, "the growing bubble is visible")
check(plants(timeMap, land: "fLand")["Map study"] == nil, "and is not in the forest before it is over")
equal(text(timeMap, "fOpensLeft"), "4 of 5 plants alive", "nor counted")

// The same ten minutes on something else: rebuilt, as time only goes one way.
func again(_ key: String, _ name: String, videoBeside: Bool = false, handsOff: Bool = false) {
    let start = midnight.addingTimeInterval(Double(base - 10) * 60)
    var today = app.activity.today
    let gone = today.segments.filter { $0.start >= start }
    for each in gone {
        let seconds = each.end.timeIntervalSince(each.start)
        today.apps[each.key]?.seconds -= seconds
        expectedSeconds -= seconds
    }
    today.segments.removeAll { $0.start >= start }
    app.activity = ActivityTracker(today: today)
    use(key, name, -10, now + 1, videoBeside: videoBeside, handsOff: handsOff)
}
again(code, "Antigravity")
agree("The same task, on an app that is not one of its own")
let mood = ask(app.webView, "document.documentElement.dataset.garden") as? String ?? ""
check(mood == "asking" || mood == "lost", "the widget asks or says it is lost, though the app is work elsewhere (\(mood))")
check(text(app.webView, "gardenStatus").contains("Antigravity"), "and names the app")
equal(text(app.webView, "gardenDoing"), "Map study", "a warning leaves the current task visible")
equal(text(app.webView, "gardenNext"), "Walk", "a warning leaves the next task visible")
let miniAdd =
    ask(
        app.webView,
        """
        (() => {
          const add = document.getElementById('gardenAdd'), form = document.getElementById('addTask');
          document.getElementById('resizeLeft').ondblclick();
          const visible = add.offsetWidth > 0;
          add.click();
          const expanded = !form.hidden && document.documentElement.dataset.stage !== 'mini';
          form.querySelector('[data-add="cancel"]').click();
          const restored = form.hidden && document.documentElement.dataset.stage === 'mini';
          document.getElementById('resizeGrip').ondblclick();
          __tpSetPanel(250);
          return visible && expanded && restored;
        })()
        """) as? Bool
check(miniAdd == true, "+ works during a warning at mini size and Cancel restores the size")
wait(1.2) { beeps > 0 }
check(beeps > 0, "and beeps (\(beeps))")
equal(text(timeMap, "fOpensLeft"), "4 of 5 plants alive", "the count waits for the end of the task")

app.handleSlipAnswer("work")
agree("Answered with: it is work")
equal(ask(app.webView, "document.documentElement.dataset.garden") as? String, "calm", "the widget is calm again")

again(tube, "youtube.com")
agree("The same task, on YouTube")
check((ask(app.webView, "document.documentElement.dataset.garden") as? String ?? "calm") != "calm", "YouTube still counts against it")

// Two screens: the task's own app in front, YouTube playing on the other one.
func distraction() -> Int {
    ((screenTime()["ranges"] as? [String: [String: Any]])?["day"]?["totals"] as? [String: Int])?["distraction"] ?? -1
}
again(claude, "claude.ai", videoBeside: true)
agree("Typing in Claude with YouTube on the other screen")
equal(ask(app.webView, "document.documentElement.dataset.garden") as? String, "calm", "the widget is calm")
equal(app.videoBeside, tube, "the app knows the video is on")
equal(distraction(), 1200, "and no more time is lost than before")

again(claude, "claude.ai", videoBeside: true, handsOff: true)
agree("Watching YouTube on the other screen, Claude still in front")
check((ask(app.webView, "document.documentElement.dataset.garden") as? String ?? "calm") != "calm", "the widget sees it")
check(text(app.webView, "gardenStatus").contains("YouTube"), "and names YouTube")
check(abs(Double(distraction() - 1200) - (now + 10) * 60) <= 61, "the time since the hands stopped is lost (\(distraction() - 1200) s)")

// MARK: - The user corrects the sorting

func topicOnPage(_ name: String) -> String {
    ask(
        timeMap,
        """
        [...document.querySelectorAll('#aTopics .a-topic')].filter(row => [...row.querySelectorAll('.a-chip b')].some(app => app.textContent === '\(name)'))
          .map(row => row.querySelector('.a-name').textContent).join()
        """) as? String ?? ""
}
_ = ask(timeMap, "window.__tpShowTab('apps'), true")
equal(topicOnPage("Adobe After Effects 2026"), "Design", "the topic the sorting gave")
app.handleScreenTime(["action": "topic", "key": effects, "topic": "Learning"])
agree("A changed topic")
equal(topicOnPage("Adobe After Effects 2026"), "Learning", "the app moved to the topic that was picked")
equal(topicOnPage("youtube.com · Learning"), "Learning", "a page judged by itself keeps its own")
let keys = ((screenTime()["ranges"] as? [String: [String: Any]])?["day"]?["logKeys"] as? [[String: Any]] ?? [])
equal(keys.first { $0["key"] as? String == effects }?["topic"] as? String, "Learning", "the story of the day moved with it")

app.handleScreenTime(["action": "kind", "key": effects, "kind": "distraction"])
agree("A changed verdict")
equal(plants(app.webView, land: "gardenLand")["Poster sketch"], picture(14) + " dead", "its tree is dead now, on the widget")
equal(plants(timeMap, land: "fLand")["Poster sketch"], picture(14) + " dead", "and in the forest")
equal(text(timeMap, "fOpensLeft"), "3 of 5 plants alive", "and no longer counted")

// Names stay whole on the narrow widget.
setPlan([task(long, -10, 60)])
agree("A long name on the narrow widget")
let cut =
    ask(
        app.webView,
        """
        [...document.querySelectorAll('.day-overview :is(strong, p, button)')].filter(e => e.offsetParent && !e.closest('.garden-land')
          && (e.scrollWidth > e.clientWidth + 1 || e.scrollHeight > e.clientHeight + 2)).map(e => e.textContent)
        """) as? [String]
equal(cut, [], "nothing is cut off")
// MARK: - The Week page

/// Two weeks of the same day: work from 9 to 12, YouTube from 3 to 4.
for back in 1...14 {
    let date = calendar.date(byAdding: .day, value: -back, to: midnight)!, name = ActivityTracker.dayKey(date)
    func at(_ minute: Double) -> Date { date.addingTimeInterval(minute * 60) }
    let visits = [
        ActivitySegment(key: code, start: at(540), end: at(720)), ActivitySegment(key: code, start: at(840), end: at(900)),
        ActivitySegment(key: tube, start: at(900), end: at(960)), ActivitySegment(key: code, start: at(960), end: at(1020)),
    ]
    var day = ActivityDay(day: name, segments: visits)
    for each in visits {
        day.apps[each.key, default: AppUse(name: each.key == code ? "Antigravity" : "youtube.com", seconds: 0)].seconds += each.end
            .timeIntervalSince(each.start)
    }
    app.activityStore.save(day)
}
print("\nThe Week page")
_ = ask(timeMap, "window.__tpSetHabits(\(app.habitsJSON)), window.__tpShowTab('rules'), true")
check(
    text(timeMap, "wStats").contains("worked") && text(timeMap, "wStats").contains("drift"),
    "last week in four numbers: \(text(timeMap, "wStats"))")
check(text(timeMap, "wTips").contains("Deep work, 9 to 10:30 AM"), "it names the best hours: \(text(timeMap, "wTips"))")
check(text(timeMap, "wLong").contains("Antigravity") && text(timeMap, "wPlaces").contains("YouTube"), "with the real apps")
/// The plan the panel saves, or nothing if it had no reason to.
func saved() -> [[String: Any]]? { ask(app.webView, "window.SAVED || null") as? [[String: Any]] }
func ids(_ tasks: [[String: Any]]?) -> [String] { (tasks ?? []).compactMap { $0["id"] as? String } }
_ = ask(app.webView, "window.webkit = { messageHandlers: { taskStore: { postMessage: message => { SAVED = message.tasks; } } } }, true")
/// Clicks the first button that begins with this text and hands the app the tasks the page
/// asked for. Gives back the site rules it wanted, which are not saved: they would block.
@discardableResult func click(_ button: String) -> [SiteRule] {
    _ = ask(
        timeMap,
        """
        window.SENT = null; window.RULES = [];
        window.webkit = { messageHandlers: { screenTime: { postMessage: message => { SENT = message; } },
                                             siteRules: { postMessage: message => { RULES = message.rules; } } } };
        [...document.querySelectorAll('#wTips button')].find(node => node.textContent.startsWith('\(button)'))?.click(); true
        """)
    guard let sent = ask(timeMap, "SENT") as? [String: Any] else { check(false, "\(button) asks the app for something"); return [] }
    app.handleScreenTime(sent)
    wait(0.2)
    if let plan = saved() { setPlan(plan) }
    push()
    let rules = (ask(timeMap, "JSON.stringify(RULES)") as? String)?.data(using: .utf8)
    return rules.flatMap { try? JSONDecoder().decode([SiteRule].self, from: $0) } ?? []
}
let before = [long]
let rule = click("Add for").first { $0.name == "Deep work" }
let after = ids(saved())
check(
    Array(after.prefix(before.count)) == before && after.count > before.count,
    "a suggestion is in the panel's plan, and nothing else changed")
check(
    rule?.sites == ["youtube.com"] && rule?.mode == .deny && rule?.window.startMin == 540,
    "YouTube is blocked with it: \(String(describing: rule))")
equal(rule?.onlyOn, ids(saved()).last.map { String($0.dropFirst(5).prefix(10)) }, "on that date alone")
check(text(timeMap, "wTips").contains("Added"), "and the Week page says so: \(text(timeMap, "wTips"))")
check(!app.plannedAhead(from: Date(), days: 8).values.joined().filter { $0.name != long }.isEmpty, "the app plans with it")
check(!click("Undo").contains { $0.name == "Deep work" }, "Undo takes the rule away too")
equal(ids(saved()), before, "undone, and the rest of the plan is still there")
app.handleScreenTime(["action": "removeTasks", "ids": before])
wait(0.2)
equal(ids(saved()), before, "a task the page did not add stays")

// MARK: - Every visit, and the ways to keep one out

print("\nA page by its name")
func visitsText() -> String {
    ask(timeMap, "__tpShowTab('today'), document.getElementById('vAll').click(), document.getElementById('nVisits').textContent") as? String
        ?? ""
}
func seconds(_ key: String) -> Double { app.activity.today.apps[key]?.seconds ?? 0 }
func visit(_ key: String, _ name: String, _ title: String?) {
    app.record(.init(now: Date(), idle: 0, key: key, name: name, title: title, address: title))
    wait(1.1)
    app.record(.init(now: Date(), idle: 0, key: key, name: name, title: title, address: title))
}
app.record(.init(now: Date(), idle: 0, key: claude, name: "claude.ai"))
let tubeBefore = seconds(tube)
visit(tube, "youtube.com", "Desk setup tour")
visit(claude, "claude.ai", nil)
app.activityStore.save(app.activity.today)
push()
check(visitsText().contains("Desk setup tour"), "the list names the page")
check(seconds(tube) - tubeBefore >= 1, "a visit of a second counts")
check(ask(app.webView, "document.documentElement.innerHTML.includes('Desk setup tour')") as? Bool == false, "the widget is not told")
check(!app.habitsJSON.contains("Desk setup tour"), "nor is the Week page")
let file = home + "/Library/Application Support/TimepassPanel/activity/\(dayKey).json"
func savedDay() -> String { (try? String(contentsOfFile: file, encoding: .utf8)) ?? "" }
check(savedDay().contains("Desk setup tour"), "it is in the day's file")
_ = ask(
    timeMap,
    """
    window.SENT = null;
    window.webkit = { messageHandlers: { screenTime: { postMessage: message => { SENT = message; } } } };
    [...document.querySelectorAll('#nVisits .v-row')].find(row => row.textContent.includes('Desk setup tour')).querySelector('.v-dots').click();
    [...document.querySelectorAll('.v-menu button')].find(node => node.textContent === 'Delete this visit').click(); true
    """)
if let sent = ask(timeMap, "SENT") as? [String: Any] { app.handleScreenTime(sent) } else { check(false, "the page asks to delete it") }
push()
check(!visitsText().contains("Desk setup tour"), "deleted, it is gone from the list")
check(!savedDay().isEmpty && !savedDay().contains("Desk setup tour"), "and from the file, which the planning link reads")
check(abs(seconds(tube) - tubeBefore) < 0.1, "and its time from the site's total")

defaults.set(Date().addingTimeInterval(60), forKey: "activityPausedUntil")
app.record(.init(now: Date(), idle: 0, key: tube, name: "youtube.com", title: "Lo-fi mix", address: "b"))
visit(tube, "youtube.com", "Lo-fi mix")
push()
check(abs(seconds(tube) - tubeBefore) < 0.1 && !visitsText().contains("Lo-fi mix"), "nothing is saved in a pause")
check(text(timeMap, "vPause").hasPrefix("Nothing is saved until"), "and the page says so")
defaults.removeObject(forKey: "activityPausedUntil")
equal(ask(timeMap, "PAGE_ERRORS") as? [String], [], "no page errors")

// MARK: - Add to Structured

print("\nA task for Structured")
/// Stands in for Structured's service, so nothing leaves the Mac.
final class Service: @unchecked Sendable {
    var online = false, made: [[String: Any]] = []
    let id = "ABCDEF00-0000-4000-8000-00000000000A"
    func fetch(_ request: URLRequest) throws -> (Data, HTTPURLResponse) {
        guard online else { throw URLError(.notConnectedToInternet) }
        var answer: [String: Any] = ["access_token": "t", "refresh_token": "k", "expires_in": 3600]
        if request.url!.path == "/mcp" {
            let asked = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
            let params = asked["params"] as? [String: Any] ?? [:]
            if params["name"] as? String == "create_task" {
                made.append((params["arguments"] as! [String: Any]).merging(["id": id]) { $1 })
            }
            answer = ["jsonrpc": "2.0", "id": asked["id"] ?? 0, "result": ["structuredContent": ["tasks": made]]]
        }
        return (
            try JSONSerialization.data(withJSONObject: answer),
            HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        )
    }
}
let service = Service()
var structuredKey: String? = "k"
app.structuredAccount = StructuredAccount(
    keep: .init(
        key: { structuredKey }, setKey: { structuredKey = $0 },
        client: { ["id": "c", "token": "https://sign.example/token"] }, setClient: { _ in }
    ), fetch: service.fetch
) { _ in check(false, "no sign-in page opens") }
setPlan([])
let form =
    ask(
        app.webView,
        """
        (() => {
          window.PLAN = null; window.ASKED = null;
          window.webkit = { messageHandlers: { taskStore: { postMessage: message => { PLAN = message.tasks; } },
                                               structuredTask: { postMessage: message => { ASKED = message; } } } };
          const add = document.getElementById('gardenAdd');
          if (!add.offsetWidth) return false;
          add.click();
          const field = name => document.querySelector(`[data-add="${name}"]`);
          const open = !document.getElementById('addTask').hidden && field('send').disabled;
          field('name').value = 'Cut the intro';
          field('name').dispatchEvent(new Event('input'));
          field('send').click();
          return open && document.getElementById('addTask').hidden;
        })()
        """) as? Bool
check(form == true, "+ opens the form, and it closes when the task is sent")
let asked = ask(app.webView, "ASKED") as? [String: Any], taskID = asked?["id"] as? String ?? ""
app.savePlannerTasks(ask(app.webView, "PLAN") ?? [])
app.handleStructuredTask("send", id: taskID)
wait(10) { app.sendQueue.isEmpty }
wait(0.3)
check(text(app.webView, "addTold").hasPrefix("Not in Structured yetThere is no internet."), "without internet the widget says so")
equal(app.localPlannerTasks.compactMap { $0["name"] as? String }, ["Cut the intro"], "and keeps the task")
service.online = true
app.handleStructuredTask("send", id: taskID)
wait(10) { app.sendQueue.isEmpty }
wait(0.3)
equal(service.made.count, 1, "trying again sends it once")
check(text(app.webView, "addTold").hasPrefix("Added to Structured"), "and the widget says it is there")
equal(app.localPlannerTasks.count, 0, "it left the panel's own list")
equal(app.waitingTasks.compactMap { $0["id"] as? String }, ["structured:\(service.id.lowercased())"], "and waits under its Structured id")
check(app.plannedAhead(from: Date(), days: 2).values.joined().filter { $0.name == "Cut the intro" }.count == 1, "the plan has it once")
app.savePlannerTasks(ask(app.webView, "PLAN") ?? [])
equal(app.localPlannerTasks.count, 0, "a late save from the page does not bring it back")
/// Hands the app a task and waits until it was sent, or was not.
func send(_ id: String) {
    app.handleStructuredTask("send", id: id)
    wait(10) { app.sendQueue.isEmpty }
    wait(0.3)
}
service.online = false
setPlan([task("One", 0, 30), task("Two", 40, 30)])
send("One")
send("Two")
check(
    app.unsentTaskJSON.contains("\"Two\"") && app.unsentTaskJSON.contains("failed"),
    "after a restart the panel still tells of an unsent task")
setPlan([task("One", 0, 30)])
check(app.unsentTaskJSON.contains("\"One\""), "with one of two deleted, it tells of the other")
send("Two")
check(ask(app.webView, "document.getElementById('addTold').hidden") as? Bool == true, "a deleted task leaves no message that never ends")
setPlan([task("One", 0, 30, done: true)])
equal(app.unsentTaskJSON, "null", "a task ticked off needs no sending")
setPlan([task("One", 0, 30), task("Two", 40, 30)])
app.handleStructuredTask("keep", id: "One")
app.handleStructuredTask("keep", id: "Two")
equal(app.unsentTaskJSON, "null", "Keep here ends it for good")
setPlan([])
// Exercise the widget's three live plant messages with a short countdown.
// The two warning colours must override the white final-ten-minute cue.
let stages =
    ask(
        app.webView,
        """
        (() => {
          const now = new Date(), minute = now.getHours() * 60 + now.getMinutes();
          __tpSetTasks([{id: "plant", name: "Map study", start: minute - 22, duration: 30}]);
          return [0, 1, 2, 0].map(warning => {
            __tpSetActivity({warning, distractedFor: warning * 120, distractedBy: "Example"});
            const bubble = document.getElementById('gardenNow');
            const ring = getComputedStyle(document.getElementById('dayOverview')).getPropertyValue('--left').trim();
            return [bubble.offsetWidth ? bubble.textContent : 'hidden', ring].join(' ');
          });
        })()
        """) as? [String]
equal(
    stages,
    [
        "I am growing #ffffff", "Come back to me #ffc800",
        "Go back, or I will wither #ff4b4b", "I am growing #ffffff",
    ],
    "plant messages and ring colours change and recover together")

print("\nResizing the floating panel")
let screenArea = NSRect(x: 0, y: 0, width: 1416, height: 922)
let smallFrame = NSRect(x: 1258, y: 400, width: 158, height: 436)
let largerFrame = AppDelegate.fittedFrame(
    smallFrame, size: NSSize(width: 388, height: 680),
    visible: screenArea, fromLeft: true)
equal(largerFrame, NSRect(x: 1028, y: 156, width: 388, height: 680), "expanding left keeps the top right fixed")
equal(
    AppDelegate.fittedFrame(
        smallFrame, size: NSSize(width: 1456, height: 1600), visible: screenArea,
        fromLeft: false), screenArea, "a zoomed panel stays on the visible screen")
equal(
    AppDelegate.draggedSize(largerFrame, scale: 2), NSSize(width: 227, height: 332),
    "zoom cannot drag below the normal width")
equal(
    AppDelegate.draggedSize(NSRect(x: 0, y: 0, width: 2000, height: 2000), scale: 1),
    NSSize(width: 540, height: 640), "edge drags stop at the Garden maximum")
equal(
    AppDelegate.draggedSize(NSRect(x: 0, y: 0, width: 10, height: 10), scale: 1),
    NSSize(width: 227, height: 150), "edge drags stop at the Garden minimum")
equal(
    AppDelegate.panelMaximum(visible: screenArea.size, scale: 2), NSSize(width: 540, height: 453),
    "zoomed limits account for the menu bar, Dock and panel padding")
equal(
    AppDelegate.panelMaximum(visible: NSSize(width: 760, height: 675), scale: 1.5),
    NSSize(width: 498, height: 442), "fractional zoom rounds down inside the display")
equal(
    AppDelegate.draggedSize(largerFrame.insetBy(dx: 0, dy: 30), scale: 1), NSSize(width: 380, height: 612),
    "a vertical edge drag changes only height")
let drags =
    ask(
        app.webView,
        """
        (() => {
          __tpSetPanel(380, false, 500);
          const saved = [], frames = [], handlers = window.webkit.messageHandlers;
          handlers.panelScale = {postMessage: m => saved.push([m.size, m.height])};
          handlers.panelSize = {postMessage: m => frames.push(m)};
          const right = document.getElementById('resizeGrip'), left = document.getElementById('resizeLeft');
          function drag(grip, x, y) {
            grip.setPointerCapture = () => {};
            const e = {pointerId: 7, button: 0, screenX: 0, screenY: 0, preventDefault() {}};
            grip.onpointerdown(e);
            // Move and release before the queued animation frame has run.
            grip.onpointermove({...e, screenX: x / 2, screenY: y / 2});
            grip.onpointerup({...e, type: 'pointerup', screenX: x, screenY: y});
          }
          drag(right, -70, 0);
          drag(right, 0, -80);
          drag(left, -120, 0);
          window.TIMEPASS_ZOOM = 2;
          drag(right, 120, 0);
          window.TIMEPASS_ZOOM = 1;
          right.ondblclick();
          left.ondblclick();
          drag(right, -900, 0);
          drag(left, -900, 0);
          drag(right, -160, -39);
          drag(left, 900, -900);
          left.ondblclick();
          right.ondblclick();
          drag(right, 900, 900);
          if (frames.length !== saved.length || frames.some((m, i) => !m.committed || m.w !== saved[i][0] + 8 || m.h !== saved[i][1] + 8)
              || !frames[2].fromLeft || frames[0].fromLeft) return [];
          return saved;
        })()
        """) as? [[Int]]
equal(
    drags,
    [
        [310, 500], [310, 420], [430, 420], [490, 420], [150, 150], [490, 420], [227, 420], [540, 420], [380, 381], [227, 150], [150, 150],
        [227, 150], [540, 640],
    ],
    "corner drags support zoom and preserve both dimensions even near a square")
let squares =
    ask(
        app.webView,
        """
        (() => {
          const el = id => document.getElementById(id), panel = document.querySelector('.panel');
          for (const width of [227, 230, 260, 320, 380, 540]) {
            __tpSetPanel(width);
            el('gardenMenuButton').click();
            el('makeSquare').click();
            __tpRepaint();
            if (panel.offsetHeight !== width || panel.offsetWidth !== width) return 'size ' + width;
            for (const id of ['gardenAdd', 'resizeGrip', 'resizeLeft', 'gardenMenuButton']) {
              const rect = el(id).getBoundingClientRect();
              if (document.elementFromPoint(rect.x + rect.width / 2, rect.y + rect.height / 2) !== el(id))
                return 'covered ' + id + ' ' + width;
            }
          }
          const limits = {minWidth:227, minHeight:150, maxWidth:540, maxHeight:640, mini:150};
          __tpSetLimits({...limits,maxHeight:453}, 2);
          if (panel.offsetWidth !== 453 || panel.offsetHeight !== 453) return 'zoom lost square';
          __tpSetLimits(limits,1);
          if (panel.offsetWidth !== 540 || panel.offsetHeight !== 540) return 'zoom reset lost size';
          __tpSetPanel(351, true, 351);
          el('resizeLeft').ondblclick();
          el('gardenAdd').click();
          if (panel.offsetWidth < 250 || panel.offsetHeight <= 150) return 'add did not expand';
          el('addTask').querySelector('[data-add="cancel"]').click();
          if (panel.offsetWidth !== 150 || panel.offsetHeight !== 150) return 'cancel changed square';
          el('resizeGrip').ondblclick();
          if (panel.offsetWidth !== 351 || panel.offsetHeight !== 351) return 'mini did not restore square';
          __tpSetPanel(351, false, 300);
          __tpSetPanel(351, true, null);
          if (panel.offsetHeight !== 351) return 'returning to start changed height';
          el('gardenMenuButton').click();
          el('fitHeight').click();
          return panel.offsetHeight > 150 ? 'ok' : 'fit content';
        })()
        """) as? String
equal(squares, "ok", "square survives updates, keeps grips and + usable, and can return to auto height")
let clipped =
    ask(
        app.webView,
        """
        (() => {
          const errors = [], el = id => document.getElementById(id);
          const now = new Date(), minute = now.getHours() * 60 + now.getMinutes();
          __tpSetTasks([{id: "plant", name: "Reading a book", start: minute - 22, duration: 30},
                        {id: "later", name: "Write down what I did today and plan tomorrow", start: minute + 15, duration: 10}]);
          __tpSetActivity({warning: 2, distractedFor: 240, distractedBy: "Example"});
          for (const width of [227, 229, 230, 250, 299, 300, 359, 360, 380, 540]) {
            __tpSetPanel(width);
            const panel = document.querySelector('.panel').getBoundingClientRect();
            const content = el('dayOverview'), scroller = content.parentElement;
            scroller.scrollTop = 0;
            if (panel.bottom > innerHeight) errors.push(width + ' off screen');
            for (const id of ['shortDate','clockTime','gardenDoing','gardenTimer','gardenNext','gardenNow',
                              'gardenFace','gardenAdd','gardenHours','resizeLeft','resizeGrip']) {
              const node = el(id), box = node.getBoundingClientRect();
              if (!box.width || box.left < panel.left - 1 || box.right > panel.right + 1 ||
                  box.bottom > (content.contains(node) ? content.getBoundingClientRect().bottom : panel.bottom) + 1 ||
                  node.scrollWidth > node.clientWidth + 1)
                errors.push(width + ' ' + id);
              if (id.startsWith('resize') && document.elementFromPoint(box.x + 16, box.y + 15) !== node)
                errors.push(width + ' blocked grip ' + id);
            }
            if (el('gardenTimer').getBoundingClientRect().bottom > el('gardenNow').getBoundingClientRect().top)
              errors.push(width + ' timer overlaps bubble');
            scroller.scrollTop = scroller.scrollHeight;
            if (el('gardenHours').getBoundingClientRect().bottom > el('resizeGrip').getBoundingClientRect().top + 1)
              errors.push(width + ' day strip unreachable');
            scroller.scrollTop = 0;
          }
          return errors;
        })()
        """) as? [String]
equal(clipped, [], "clock, countdown, next task, garden, + and grips fit at every size boundary")
equal(ask(app.webView, "PAGE_ERRORS") as? [String], [], "no page errors")

defaults.removePersistentDomain(forName: settings)
finish()
