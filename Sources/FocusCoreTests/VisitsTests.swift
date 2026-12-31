import Foundation
import FocusCore

func runVisitsTests() {
    print("\n-- every visit --")
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "UTC")!
    let t0 = cal.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 10))!
    let youtube = "site:youtube.com", claude = "com.anthropic.claudefordesktop", own = "com.bhagat.timepasspanel"
    func at(_ second: Double) -> Date { t0.addingTimeInterval(second) }

    /// What a look finds, filed the way the app files it.
    struct Recorder {
        var tracker: ActivityTracker, place = LivePlace()
        mutating func look(_ now: Date, _ key: String, _ title: String? = nil, _ address: String? = nil, shown: Bool = true) {
            guard !tracker.isLate(now) else { return }
            let filed = place.move(to: key, name: key, title: title, address: address, shown: shown, now: now)
            tracker.sample(now: now, present: true, idleSeconds: 0, bundleID: filed.key, name: filed.name)
            if let title = filed.title { tracker.name(title, site: ActivityDay.plainKey(filed.key), from: filed.pageSince, to: now) }
            if filed.key != key, let page = place.current, page.key == key, page.pageSince == filed.pageSince {
                tracker.moveTime(since: page.pageSince, from: filed.key, to: key, name: key)
            }
        }
    }
    func fresh() -> Recorder { Recorder(tracker: ActivityTracker(today: ActivityDay(day: "2026-12-15"), calendar: cal)) }
    func told(_ day: ActivityDay) -> [String] {
        day.visits().map { "\($0.title ?? $0.key) \(Int($0.start.timeIntervalSince(t0)))-\(Int($0.end.timeIntervalSince(t0)))" }
    }
    func length(_ day: ActivityDay) -> TimeInterval { day.visits().reduce(0) { $0 + $1.end.timeIntervalSince($1.start) } }

    var r = fresh()
    r.look(at(0), claude)
    r.look(at(20), youtube, "Desk tour", "a")
    r.look(at(35), youtube, "Desk tour", "a")
    // The next video is open, but still under the name of the last one.
    r.look(at(41), youtube, "Desk tour", "b")
    r.look(at(42), youtube, "Lo-fi mix", "b")
    r.look(at(57), youtube, "Lo-fi mix", "b")
    r.look(at(60), claude)
    r.look(at(75), claude)
    equal(
        told(r.tracker.today), ["\(claude) 0-20", "Desk tour 20-41", "Lo-fi mix 41-60", "\(claude) 60-75"],
        "each page by name, from the moment it opened")
    equal(r.tracker.today.apps[youtube]?.seconds, 40, "and the site has the time of its pages")
    equal(length(r.tracker.today), r.tracker.today.total, "the visits are as long as the day")

    var slow = fresh()
    slow.look(at(0), claude)
    slow.look(at(20.3), youtube)
    check(slow.tracker.isLate(at(20)), "a look that began before the last one is late")
    check(!slow.tracker.isLate(at(20.3)) && !slow.tracker.isLate(at(-3600)), "one at the same time is not, nor is a clock set back")
    slow.look(at(20), claude)
    slow.look(at(30), youtube)
    equal(told(slow.tracker.today), ["\(claude) 0-20", "\(youtube) 20-30"], "it changes nothing")
    check(abs(slow.tracker.today.total - 30) < 0.001, "so no second is counted twice")

    var same = fresh()
    same.look(at(0), youtube, "Home", "a")
    same.look(at(10), youtube, "Home", "b")
    same.look(at(20), youtube, "Home", "b")
    equal(told(same.tracker.today), ["Home 0-20"], "two pages may share a name")

    var late = fresh()
    late.look(at(0), "site:youtube.com#unsorted", "Talk", "a")
    late.look(at(15), "site:youtube.com#unsorted", "Tour", "b")
    late.look(at(30), "site:youtube.com#distraction", "Tour", "b")
    late.look(at(45), "site:youtube.com#distraction", "Tour", "b")
    equal(late.tracker.today.apps["site:youtube.com#distraction"]?.seconds, 30, "a late verdict counts from the start of its page")
    equal(late.tracker.today.apps["site:youtube.com#unsorted"]?.seconds, 15, "and leaves the page before it alone")
    equal(told(late.tracker.today), ["Talk 0-15", "Tour 15-45"], "so one page is one visit")

    var glanced = fresh()
    glanced.look(at(0), claude)
    glanced.look(at(30), own, shown: false)
    glanced.look(at(45), own, shown: false)
    equal(glanced.place.current?.key, claude, "looking at the panel does not change what it says")
    glanced.look(at(60), claude)
    glanced.look(at(70), claude)
    equal(glanced.tracker.today.apps[own]?.seconds, 30, "but is saved as what it was")
    equal(glanced.tracker.today.currentRun(of: .work, kinds: ActivityKinds(), now: at(70)), 70, "and does not end a run")

    var paused = fresh()
    paused.look(at(0), claude)
    paused.look(at(30), ActivityDay.unsavedKey, shown: false)
    paused.look(at(45), ActivityDay.unsavedKey, shown: false)
    paused.look(at(60), claude)
    paused.look(at(75), claude)
    equal(told(paused.tracker.today), ["\(claude) 0-30", "\(claude) 60-75"], "a pause leaves a hole that does not close")
    equal(paused.tracker.today.unsaved, [UnsavedSpan(start: at(30), end: at(60))], "and is known to be one")
    equal(paused.tracker.today.total, 45, "without any time")

    var day = r.tracker.today
    day.beside = [ActivitySegment(key: youtube, start: at(0), end: at(50))]
    day.forget(from: at(20), to: at(41))
    equal(told(day), ["\(claude) 0-20", "Lo-fi mix 41-60", "\(claude) 60-75"], "a deleted visit is gone")
    equal(day.apps[youtube]?.seconds, 19, "from the totals too")
    equal(day.besideSeconds[youtube], 29, "and from the videos beside")
    equal(length(day), day.total, "and the sums still agree")
    let saved = String(decoding: (try? JSONEncoder().encode(day)) ?? Data(), as: UTF8.self)
    check(!saved.contains("Desk tour") && saved.contains("Lo-fi mix"), "its name is in no file")
    equal(try? JSONDecoder().decode(ActivityDay.self, from: Data(saved.utf8)), day, "a day with pages round-trips")
    day.forget(from: at(41), to: at(60))
    check(day.apps[youtube] == nil, "a site without time is not listed")

    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("visits-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }
    ActivityStore(directory: dir).save(r.tracker.today)
    let link = TimeMCP(directory: dir, kinds: { ActivityKinds() }, now: { at(75) }, calendar: cal)
    for tool in ["get_last_hour", "get_day", "get_days"] {
        let answer = link.reply(to: #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"\#(tool)","arguments":{}}}"#) ?? ""
        check(!answer.isEmpty && !answer.contains("Lo-fi") && !answer.contains("Desk tour"), "\(tool) gives no page names away")
    }

    func name(_ title: String, _ host: String, _ path: String = "/") -> String? {
        PageName.saved(title, site: "site:" + host, address: "https://\(host)\(path)")
    }
    equal(name("(3) Desk tour - YouTube", "youtube.com"), "Desk tour", "a name without its site and counters")
    equal(name("swift date - Google Search", "google.com"), "swift date", "also when the site says more than its name")
    equal(name("Plan - part 2 | LinkedIn", "linkedin.com"), "Plan - part 2", "only the last part can be the site")
    equal(name("GitHub Actions", "github.com"), "GitHub Actions", "a name that begins like the site is a name")
    check(name("YouTube", "youtube.com") == nil, "the site alone is not one")
    check(name("(2) Asha", "web.whatsapp.com") == nil, "chats have no page names")
    check(name("Asha | LinkedIn", "linkedin.com", "/messaging/thread/1") == nil, "wherever they are")
    check(name("Inbox (3)", "mail.google.com") == nil, "nor has mail")
    check(PageName.maySend(site: youtube, address: "https://youtube.com/watch?v=1"), "the AI may sort a video by its name")
    check(!PageName.maySend(site: "site:google.com", address: "https://google.com/search?q=1"), "but is not told what was searched")
    check(!PageName.maySend(site: youtube, address: "https://youtube.com/results?search_query=1"), "wherever that was")
    check(!PageName.maySend(site: "site:x.com", address: "https://x.com/messages/1"), "nor who was written to")
}
