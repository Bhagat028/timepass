import Foundation
import FocusCore

func runVideoWatchTests() {
    print("\n-- video on another screen --")
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "UTC")!
    let t0 = cal.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 10))!
    let kinds = ActivityKinds(), youtube = "site:youtube.com", claude = "com.anthropic.claudefordesktop"

    /// A work app in front all along, sampled like the app does. `hands` says when
    /// a key was last pressed, `plays` whether YouTube plays on the other screen.
    func day(minutes: Int, plays: (Int) -> Bool, hands: (Int) -> Int) -> ActivityTracker {
        var t = ActivityTracker(today: ActivityDay(day: "2026-12-15"), calendar: cal), watch = VideoWatch(), place = LivePlace()
        for second in stride(from: 0, through: minutes * 60, by: 15) {
            let now = t0.addingTimeInterval(Double(second)), idle = Double(second - hands(second)), on = plays(second)
            watch.see(on ? youtube : nil, now: now, idleSeconds: idle)
            let watched = watch.watchedSince(now: now, idleSeconds: idle)
            let present = idle < 180 || watched != nil
            let quiet = watch.quietSeconds(now: now, idleSeconds: idle)
            if !present {
                place = LivePlace()
                t.sample(now: now, present: false, idleSeconds: quiet, bundleID: claude, name: "x")
            } else {
                let filed = place.move(to: watched == nil ? claude : youtube, name: "x", now: now)
                t.sample(now: now, present: true, idleSeconds: quiet, bundleID: filed.key, name: filed.name)
            }
            if let watched { t.moveTime(since: watched, to: youtube, name: "youtube.com") }
            if present, watched == nil, on { t.noteBeside(youtube, now: now) }
        }
        return t
    }

    let typing = day(minutes: 30, plays: { _ in true }, hands: { $0 }).today
    equal(typing.seconds(.work, kinds: kinds), 1800, "typing with a video on is work")
    equal(typing.seconds(.distraction, kinds: kinds), 0, "and none of it is lost")
    equal(typing.besideSeconds[youtube], 1800, "the video is noted beside it")
    equal(typing.total, 1800, "and not added to the day")

    // Hands stop at ten minutes and the video goes on for twenty more.
    let watching = day(minutes: 30, plays: { _ in true }, hands: { min($0, 600) })
    equal(watching.today.apps[claude]?.seconds, 600, "work ends when the hands stop")
    equal(watching.today.apps[youtube]?.seconds, 1200, "and the video has the time from that moment")
    equal(watching.today.total, 1800, "no minute is counted twice")
    equal(watching.today.segments.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) }, 1800, "in the timeline neither")
    equal(
        watching.today.currentRun(of: .distraction, kinds: kinds, now: t0.addingTimeInterval(1800)), 1200,
        "the panel knows how long it has been")

    // From the samples to the tree: a task from 10:00 to 10:30 with each of the two days.
    let task = PlannedTask(start: 600, end: 630, name: "Course", done: false)
    func dead(_ day: ActivityDay) -> [Bool] {
        day.trees(plan: [task], taskApps: TaskApps(), kinds: kinds, until: 630, calendar: cal).map(\.dead)
    }
    equal(dead(typing), [false], "working with a video on keeps the tree alive")
    equal(dead(watching.today), [true], "watching it instead kills the tree")
    equal(
        String(Array(watching.today.slots(kinds: kinds, plan: [task], calendar: cal))[60...62]), "wdd",
        "and the day shows work, then lost time")
    var course = TaskApps()
    course.set([claude, youtube], for: "Course", on: "2026-12-15")
    equal(
        watching.today.trees(plan: [task], taskApps: course, kinds: kinds, until: 630, calendar: cal).map(\.dead), [false],
        "unless YouTube belongs to the task")

    let back = day(minutes: 30, plays: { _ in true }, hands: { $0 < 600 ? $0 : $0 < 1200 ? 600 : $0 }).today
    equal(back.apps[youtube]?.seconds, 600, "back at the keyboard, back to work")
    equal(back.total, 1800, "with nothing lost on the way")

    let pauses = day(minutes: 30, plays: { _ in true }, hands: { $0 / 90 * 90 }).today
    equal(pauses.seconds(.distraction, kinds: kinds), 0, "a short pause to think is still work")

    let silent = day(minutes: 30, plays: { _ in false }, hands: { min($0, 600) }).today
    equal(silent.total, 600, "without a video, hands off is away, as before")

    let paused = day(minutes: 30, plays: { $0 <= 1200 }, hands: { min($0, 600) }).today
    equal(paused.apps[youtube]?.seconds, 600, "a paused video stops counting, and what was watched stays")

    let late = day(minutes: 10, plays: { $0 >= 120 }, hands: { _ in 0 }).today
    equal(late.apps[claude]?.seconds, 120, "time before the video began is not the video's")

    let asleep = day(minutes: 240, plays: { _ in true }, hands: { _ in 0 }).today
    check((10740...10800).contains(asleep.total), "a video in an empty room stops counting after three hours")

    /// One app in front, last touched at the start. `hold` says what it does to the screen.
    func untouched(minutes: Int, hold: (Int) -> ScreenHold) -> TimeInterval {
        var t = ActivityTracker(today: ActivityDay(day: "2026-12-15"), calendar: cal), here = StillHere()
        for second in stride(from: 0, through: minutes * 60, by: 15) {
            let now = t0.addingTimeInterval(Double(second)), idle = Double(second)
            let present = here.see(hold(second), now: now, idleSeconds: idle)
            t.sample(now: now, present: present, idleSeconds: here.quietSeconds(now: now, idleSeconds: idle), bundleID: claude, name: "x")
        }
        return t.today.total
    }
    equal(untouched(minutes: 60) { _ in .none }, 0, "left alone, an app gets nothing")
    equal(untouched(minutes: 60) { _ in .awake }, 3600, "a call counts without a touch")
    equal(untouched(minutes: 60) { $0 <= 1800 ? .awake : .none }, 1800, "until it ends")
    equal(untouched(minutes: 9) { _ in .fullScreen }, 540, "ten minutes of reading in full screen count")
    equal(untouched(minutes: 60) { _ in .fullScreen }, 0, "but a Mac left in full screen does not")
    check((10740...10800).contains(untouched(minutes: 240) { _ in .awake }), "nor a call left open all day")
    equal(
        StillHere.hold(by: "net.whatsapp.WhatsApp", keepsScreenOn: true, fillsScreen: false), .awake,
        "a call keeps the screen on for someone")
    equal(StillHere.hold(by: claude, keepsScreenOn: true, fillsScreen: false), .fullScreen, "an AI app at work may do so for nobody")
    equal(StillHere.hold(by: claude, keepsScreenOn: false, fillsScreen: false), ScreenHold.none, "most apps do nothing")

    let old = #"{"day":"2026-12-15","apps":{}}"#
    equal((try? JSONDecoder().decode(ActivityDay.self, from: Data(old.utf8)))?.beside, [], "reads files from before")
    equal(
        (try? JSONEncoder().encode(typing)).flatMap { try? JSONDecoder().decode(ActivityDay.self, from: $0) }, typing,
        "a day with a video beside it is kept")
    equal(typing.slice(from: t0, to: t0.addingTimeInterval(600)).besideSeconds[youtube], 600, "and can be cut to an hour")

    func pages(_ urls: String...) -> [BrowserPage?] { BrowserPage.windows(urls.map { $0 + "\nTitle\n" }.joined()) }
    equal(
        pages("https://github.com/a", "https://www.youtube.com/watch?v=1").map { $0?.site },
        ["site:github.com", youtube], "one page per window")
    equal(
        BrowserPage.video(in: pages("https://github.com/a", "https://www.youtube.com/watch?v=1"))?.window, 1,
        "the video is in the second window")
    equal(BrowserPage.video(in: pages("", "https://m.youtube.com/watch"))?.window, 1, "a private window keeps its place")
    check(
        BrowserPage.video(in: pages("https://meet.google.com/x", "https://music.youtube.com/")) == nil,
        "a call or music is not a video being watched")
    equal(
        BrowserPage.video(in: pages("https://www.linkedin.com/feed"))?.page.site, "site:linkedin.com",
        "with one window it can only be there, on any site")
    let hidden = pages("https://github.com/a", "https://www.youtube.com/watch?v=1")
    let mini = BrowserPage.video(in: pages("https://github.com/a"), floating: hidden)
    equal(mini?.page.site, youtube, "a mini player belongs to the hidden tab it came from")
    check(mini != nil && mini?.window == nil, "and to no window")
    check(
        BrowserPage.video(in: pages("https://github.com/a"), floating: pages("https://github.com/a")) == nil,
        "a mini player from nowhere known is not blamed on the page that shows")
    equal(BrowserPage.windows("").count, 0, "no windows, no pages")
    for target in BrowserTarget.all where target != .safari {
        for script in [target.windowsScript, target.tabsScript] {
            check(script.contains("is not \"incognito\""), "\(target.appName) keeps private windows private")
        }
    }

    let start = BrowserPage.windows("favorites://\nFavourites\n"), film = BrowserPage(site: youtube, title: "A film")
    let other = BrowserPage(site: "site:netflix.com", title: "A show"), mail = BrowserPage(site: "site:mail.google.com", title: "Mail")
    equal(BrowserPage.video(in: start, tabs: [nil, mail, film])?.page, film, "behind Safari's start page the video is the one video tab")
    equal(BrowserPage.video(in: start, tabs: [nil, mail, film])?.window, 0, "in the window in front")
    check(BrowserPage.video(in: start, tabs: [film, other]) == nil, "with two video sites it stays unknown")
    check(BrowserPage.video(in: start, tabs: [mail]) == nil, "and mail is not a video")
    check(BrowserPage.video(in: start + start, tabs: [film]) == nil, "nor is it guessed with several windows")
}
