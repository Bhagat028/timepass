import AppKit
import FocusCore

private let kTrackActivity = "trackActivity"
private let kActivityKinds = "activityKinds"
private let kChosenTopics = "activityChosenTopics"
private let kTaskApps = "taskApps"
private let kKeptOut = "activityKeptOut"
private let kNoPageNames = "activityNoPageNames"
private let kPausedUntil = "activityPausedUntil"
private let kImportStatus = "screenTimeImportLastStatus"
private let kImportedDays = "screenTimeImportedDays"
private let kImportWaiting = "screenTimeImportWaiting"

/// "Where did my time go?" answered from the app in front and the presence
/// monitor. Nothing leaves this Mac unless sorting with AI is on, and then only
/// what AutoSorter describes.
extension AppDelegate {
    private var store: UserDefaults { .standard }

    private var tracksActivity: Bool {
        (store.object(forKey: kTrackActivity) as? Bool) ?? true
    }

    private var activityKinds: ActivityKinds {
        let saved = store.dictionary(forKey: kActivityKinds) as? [String: String] ?? [:]
        var kinds = ActivityKinds(
            overrides: saved.compactMapValues(ActivityKind.init(rawValue:)),
            suggested: autoSorter.enabled ? autoSorter.answers : [:])
        kinds.agreed = labels.rules
        return kinds
    }

    /// Today as it is shown and added up: what was recorded, with the user's labels on it.
    /// Recording and saving stay on `activity.today`.
    var labeledToday: ActivityDay { labels.applied(to: activity.today, plan: plannedToday) }

    func labeledDay(_ day: String) -> ActivityDay {
        labels.applied(to: activityStore.load(day: day), plan: planStore.load(day: day))
    }

    /// Takes in what was labelled through an AI since the last look.
    private func readLabels() {
        let stamp = labelStore.stamp
        guard stamp != labelStamp else { return }
        labelStamp = stamp
        labels = labelStore.load()
        pastWeek = loadPastWeek()
        pastTrees = nil
        timeMapWindow.pushHabits()
    }

    /// Apps and sites the user wants no record of.
    private var keptOut: Set<String> { Set(store.stringArray(forKey: kKeptOut) ?? []) }
    /// Sites whose pages are saved without their names.
    private var noPageNames: Set<String> { Set(store.stringArray(forKey: kNoPageNames) ?? []) }

    /// While it lasts nothing is saved. It ends by itself, so that a forgotten pause
    /// does not cost a day.
    private var pausedUntil: Date? {
        store.object(forKey: kPausedUntil).flatMap { $0 as? Date }.flatMap { $0 > Date() ? $0 : nil }
    }

    /// What the user said an app or site is about. Always wins.
    private var chosenTopics: [String: Topic] {
        (store.dictionary(forKey: kChosenTopics) as? [String: String] ?? [:]).compactMapValues(Topic.init(rawValue:))
    }

    private var taskApps: TaskApps {
        get {
            store.data(forKey: kTaskApps).flatMap { try? JSONDecoder().decode(TaskApps.self, from: $0) } ?? TaskApps()
        }
        set {
            store.set(try? JSONEncoder().encode(newValue), forKey: kTaskApps)
            pastTrees = nil
        }
    }

    /// Says whether time in an app or site now is time lost: to a distraction, or to
    /// something that does not belong to the planned task.
    private func slipRule(_ kinds: ActivityKinds) -> (String) -> Bool {
        let own = taskApps, task = plannedTask?.name, day = activity.today.day
        return { own.kind(of: $0, during: task, on: day, kinds: kinds) == .distraction }
    }

    /// What a look at the screens finds.
    struct Look {
        var now: Date
        /// Seconds since the last key, click or move of the mouse.
        var idle: TimeInterval
        /// The screen is on and unlocked.
        var open = true
        /// The app or site in front.
        var key: String
        var name: String
        /// The page's name as it is saved, and its address, which never is.
        var title: String?
        var address: String?
        var app: NSRunningApplication?
        /// The video playing in view, and whether that is the page in front.
        var video: (page: BrowserPage, bundleID: String, isInFront: Bool)?
        /// Whether the app in front keeps the screen on or fills it.
        var hold = ScreenHold.none
    }

    /// Runs every fifteen seconds and the moment another app or site comes to the front.
    /// `front` is the app macOS just named, which `frontmostApplication` may still lag behind.
    /// `samePlace` says that only the page changed: the AI is not asked about each page that
    /// is passed through, only about one still open at the next regular look.
    func sampleActivity(front: NSRunningApplication? = nil, samePlace: Bool = false) {
        guard tracksActivity, let app = front ?? NSWorkspace.shared.frontmostApplication,
            let bundleID = app.bundleIdentifier
        else { return }
        readLabels()
        var look = Look(now: Date(), idle: presence.idleSeconds, key: bundleID, name: app.localizedName ?? bundleID, app: app)
        // The lock screen is an app too, and never time spent.
        look.open = presence.screenIsOpen && bundleID != "com.apple.loginwindow"
        // While paused nothing is even looked at, so that no page name goes anywhere.
        let looks = look.open && pausedUntil == nil
        if looks { look.video = siteReader.videoInView(frontBundleID: bundleID) }
        // Only asked once hands have rested: before that it makes no difference.
        if look.open, look.idle >= StillHere.idle - 60 { look.hold = PresenceMonitor.hold(by: app) }
        tab = nil
        let keptOut = self.keptOut
        // A site that is kept out counts as its browser, like a private window.
        if let video = look.video, keptOut.contains(video.page.site) { look.video = nil }
        // A browser is not an answer to "what am I doing"; the site is.
        if looks, look.idle < StillHere.patience(look.hold) || look.video != nil,
            let url = siteReader.currentURL(bundleID: bundleID), let site = ActivityDay.siteKey(url)
        {
            let title = keptOut.contains(site) ? nil : siteReader.currentTitle(bundleID: bundleID)
            tab = (url, title)
            if !keptOut.contains(site) {
                (look.key, look.name) = judged(site, title: title, address: url, ask: !samePlace)
                look.address = url
                look.title = title.flatMap { pageName($0, site: site, address: url) }
            }
        } else if let video = look.video, video.isInFront {
            (look.key, look.name) = judged(video.page.site, title: video.page.title)
            look.title = pageName(video.page.title, site: video.page.site)
        }
        record(look)
        activityStore.save(activity.today)
        savePlan()
        sortUnknown(in: activity.today)
        sortUnknown(in: pastWeek)
        pushActivity()
    }

    private func pageName(_ title: String, site: String, address: String = "") -> String? {
        noPageNames.contains(site) ? nil : PageName.saved(title, site: site, address: address)
    }

    /// Files the time up to a look.
    func record(_ look: Look) {
        guard !activity.isLate(look.now) else { return }
        let now = look.now, isPaused = pausedUntil != nil
        let video = isPaused ? nil : look.video
        videoWatch.see(video?.page.site, now: now, idleSeconds: look.idle)
        let watched = videoWatch.watchedSince(now: now, idleSeconds: look.idle)
        let beside = video.flatMap { $0.isInFront ? nil : $0 }
        videoBeside = nil
        // Watching needs no hands.
        let isHere = stillHere.see(look.hold, now: now, idleSeconds: look.idle)
        seenHere = look.open && (isHere || watched != nil)
        let quiet = min(
            videoWatch.quietSeconds(now: now, idleSeconds: look.idle),
            stillHere.quietSeconds(now: now, idleSeconds: look.idle))
        guard seenHere else {
            place = LivePlace()
            activity.sample(now: now, present: false, idleSeconds: quiet, bundleID: look.key, name: look.name)
            return
        }
        func file(_ visit: LivePlace.Visit) {
            activity.sample(now: now, present: true, idleSeconds: quiet, bundleID: visit.key, name: visit.name)
            if let title = visit.title {
                activity.name(title, site: ActivityDay.plainKey(visit.key), from: visit.pageSince, to: now)
            }
        }

        if isPaused || (keptOut.contains(ActivityDay.plainKey(look.key)) && (beside == nil || watched == nil)) {
            file(place.move(to: ActivityDay.unsavedKey, name: "", shown: false, now: now))
            place.hide()
            seenHere = false
            return
        }

        let kinds = activityKinds, isSlip = slipRule(kinds)
        let plan = plannedToday
        // Judged with the user's labels on it, but filed as it was seen.
        func slips(_ key: String) -> Bool { isSlip(labels.key(key, at: now, plan: plan)) }
        func refiled(_ key: String) -> String {
            slipAnswer?.refile(key, kinds: kinds, slipping: slips(key), now: now) ?? key
        }
        func remember(_ app: NSRunningApplication?, _ key: String) {
            if slips(key) { lastDistractingApp = app } else { lastUsefulApp = app }
        }
        var key = refiled(look.key), name = look.name, title = look.title, address = look.address
        // Time in this window is saved like any other, but opening it to ask "am I
        // distracted?" must not become the answer.
        var isOwn = look.key == Bundle.main.bundleIdentifier
        if !isOwn { remember(look.app, key) }
        if let beside, watched != nil {
            (key, name) = judged(beside.page.site, title: beside.page.title)
            key = refiled(key)
            title = pageName(beside.page.title, site: beside.page.site)
            address = nil
            isOwn = false
            remember(NSRunningApplication.runningApplications(withBundleIdentifier: beside.bundleID).first, key)
        }
        let filed = place.move(to: key, name: name, title: title, address: address, shown: !isOwn, now: now)
        file(filed)
        // The verdict on a page comes a moment after it opens. All of its time is the same.
        if filed.key != key, let page = place.current, page.key == key, page.pageSince == filed.pageSince,
            ActivityDay.judgedKind(filed.key) ?? .unsorted == .unsorted, ActivityDay.judgedKind(key) ?? .unsorted != .unsorted
        {
            activity.moveTime(since: page.pageSince, from: filed.key, to: key, name: name)
        }
        if let beside {
            if let watched {
                activity.moveTime(since: watched, to: key, name: name)
                if let title { activity.name(title, site: ActivityDay.plainKey(key), from: watched, to: now) }
            } else {
                videoBeside = beside.page.site
                activity.noteBeside(beside.page.site, now: now)
            }
        }
    }

    /// The panel shows a switch when it happens, not at the next fifteen-second look.
    /// macOS tells about apps by itself. It does not tell about tabs, so while a browser
    /// is in front its address is read each second for a moment after a click or a pause
    /// in typing. An idle browser costs nothing.
    func watchSwitches() {
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(appCameForward(_:)),
            name: NSWorkspace.didActivateApplicationNotification, object: nil)
        watchTabs(of: NSWorkspace.shared.frontmostApplication)
    }

    @objc private func appCameForward(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        sampleActivity(front: app)
        watchTabs(of: app)
    }

    private func watchTabs(of app: NSRunningApplication?) {
        tabTimer?.invalidate()
        tabTimer = nil
        guard let id = app?.bundleIdentifier, BrowserTarget.all.contains(where: { $0.bundleID == id }) else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            // Three seconds, as a page may take a moment to answer the click.
            guard let self, self.tracksActivity, self.pausedUntil == nil, self.presence.mayHaveChangedTab,
                let url = self.siteReader.currentURL(bundleID: id),
                url != self.tab?.address || self.siteReader.currentTitle(bundleID: id) != self.tab?.title
            else { return }
            self.sampleActivity(samePlace: self.tab.map { ActivityDay.siteKey($0.address) == ActivityDay.siteKey(url) } ?? false)
        }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        tabTimer = timer
    }

    /// The key and name a site's time is filed under. Google is neither work nor
    /// distraction; the page is. The user's own word on a site ends the matter.
    private func judged(_ site: String, title: String?, address: String = "", ask: Bool = true) -> (key: String, name: String) {
        let name = siteReader.displayName(site: site)
        guard autoSorter.enabled, !activityKinds.isSettled(site), KindClassifier.mixed.contains(site),
            let title, PageName.maySend(site: site, address: address),
            let judged = autoSorter.page(site: site, title: title, plan: plannedTask?.name, ask: ask)
        else { return (site, name) }
        let topic = judged.topic.flatMap { $0 == .other ? nil : " · \($0.rawValue)" } ?? ""
        return (ActivityDay.judgedKey(site, judged.kind, judged.topic), name + topic)
    }

    func loadPastWeek() -> ActivityDay {
        .merged(
            (1..<7).compactMap { back in
                Calendar.current.date(byAdding: .day, value: -back, to: Date())
                    .map { labeledDay(ActivityTracker.dayKey($0)) }
            })
    }

    /// Kept beside the activity so the past can be compared with its own plan.
    private func savePlan() {
        saveUpcoming()
        let plan = plannedToday
        // An empty list is more likely a failed sync than a cancelled day.
        guard !plan.isEmpty, plan != savedPlan else { return }
        savedPlan = plan
        planStore.save(plan, day: ActivityTracker.dayKey(Date()))
    }

    /// The week ahead, for an AI that helps to plan it: it must know what is already there.
    private func saveUpcoming() {
        let now = Date(), days = plannedAhead(from: now)
        guard !days.isEmpty, days != savedUpcoming else { return }
        savedUpcoming = days
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd HH:mm"
        planStore.saveUpcoming(PlanStore.Upcoming(saved: format.string(from: now), days: days))
    }

    private func answer(_ question: String) {
        let now = Date(), kinds = activityKinds
        let week = (0..<7).reversed().compactMap { back in
            Calendar.current.date(byAdding: .day, value: -back, to: now)
                .map { back == 0 ? labeledToday : labeledDay(ActivityTracker.dayKey($0)) }
        }
        let report = [
            TimeReport.lastHour(labeledToday, kinds: kinds, now: now),
            TimeReport.day(labeledToday, kinds: kinds, plan: plannedToday, now: now),
            TimeReport.days(week, kinds: kinds),
        ].joined(separator: "\n\n")
        autoSorter.answer(question, report: report) { [weak self] text, worked in
            self?.timeMapWindow.pushAnswer(text, worked: worked)
        }
    }

    private func sortUnknown(in day: ActivityDay) {
        guard autoSorter.enabled else { return }
        let kinds = activityKinds, chosen = chosenTopics
        let browsers = Set(BrowserTarget.all.map(\.bundleID))
        autoSorter.onAnswer = { [weak self] in
            guard let self else { return }
            self.sortUnknown(in: self.pastWeek)
            self.pushActivity()
            self.timeMapWindow.pushHabits()
        }
        autoSorter.nameTopics(
            day.apps.filter {
                $0.value.seconds >= 30 && !$0.key.contains("#") && chosen[$0.key] == nil && !browsers.contains($0.key)
                    && $0.key != Bundle.main.bundleIdentifier
            }
            .sorted { $0.value.seconds > $1.value.seconds }.map { ($0.key, $0.value.name) })
        autoSorter.sort(
            day.apps.filter {
                $0.value.seconds >= 30 && kinds.kind(of: $0.key) == .unsorted && kinds.overrides[$0.key] == nil
                    && !browsers.contains($0.key) && $0.key != Bundle.main.bundleIdentifier
            }
            .sorted { $0.value.seconds > $1.value.seconds }.map { ($0.key, $0.value.name) })
    }

    func pushActivity() {
        timeMapWindow.pushScreenTime()
        guard tracksActivity else { sound(.none); callPage("__tpSetActivity", json: "null"); return }
        let kinds = activityKinds
        let now = currentActivity
        let distracted = now?.slip == true ? now : nil
        let log = dayLog(kinds: kinds)
        let slots = labeledToday.slots(kinds: kinds, plan: plannedToday, taskApps: taskApps)
        let task = plannedTask
        // A break that was asked for is not warned about.
        let onBreak = slipAnswer.map { $0.kind == .planned && $0.until > Date() } ?? false
        let warning =
            onBreak
            ? DriftWarning.none
            : DriftWarning.level(
                drift: distracted?.seconds ?? 0, taskMinutes: task.map { $0.end - $0.start },
                treeDead: task.map { ActivityDay.killsTree(Array(slots), start: $0.start, end: $0.end) } ?? false)
        sound(warning)
        var state: [String: Any] = [
            "stretch": Int(activity.stretch),
            "distractedBy": distracted?.name ?? "", "distractedFor": Int(distracted?.seconds ?? 0),
            "warning": warning.rawValue,
            "slots": slots,
            "log": log.rows, "logKeys": log.keys, "paused": pausedUntil != nil,
            // Which plants are open, and which a task grows, follows from all of these.
            "grown": treesBefore(kinds: kinds).flatMap { $0.1.map { [$0.name, $0.minutes, $0.dead] as [Any] } },
        ]
        if let site = videoBeside {
            state["beside"] =
                ["name": siteReader.displayName(site: site), "seconds": Int(activity.today.besideSeconds[site] ?? 0)] as [String: Any]
        }
        if let now { state["now"] = ["name": now.name] }
        if let task { state["task"] = taskState(task, front: now?.key, kinds: kinds) }
        if let answer = slipAnswer, answer.kind == .planned, answer.until > Date() {
            state["breakUntil"] = Int(answer.until.timeIntervalSince1970 * 1000)
        }
        guard let data = try? JSONSerialization.data(withJSONObject: state) else { return }
        callPage("__tpSetActivity", json: String(decoding: data, as: UTF8.self))
    }

    // MARK: - Answering a slip

    /// The Garden's buttons. Every path ends in a push, so the face changes at once.
    func handleSlipAnswer(_ answer: String) {
        let now = Date()
        switch answer {
        case "work":
            guard let current = currentActivity, current.slip else { return }
            // Said during a task that has its apps, it is one of them from now on.
            if let task = plannedTask, let own = taskApps.keys(for: task.name, on: activity.today.day) {
                taskApps.set(own.union([current.key]), for: task.name, on: activity.today.day)
            }
            guard current.kind == .distraction else { break }
            let midnight = Calendar.current.startOfDay(for: now)
            let taskEnd = plannedTask.flatMap {
                Calendar.current.date(byAdding: .minute, value: $0.end, to: midnight)
            }
            slipAnswer = SlipAnswer(
                kind: .work, key: current.key,
                until: taskEnd ?? now.addingTimeInterval(SlipAnswer.unplannedWork))
            activity.refileDistraction(on: current.key, as: .work, kinds: activityKinds, now: now)
            place.refile(as: .work)
            activityStore.save(activity.today)
        case "break":
            slipAnswer = SlipAnswer(kind: .planned, key: nil, until: now.addingTimeInterval(SlipAnswer.breakLength))
            // Starts the break now; the minutes before it were not one.
            if let current = currentActivity, current.slip {
                activity.sample(now: now, present: true, idleSeconds: 0, bundleID: place.current?.key ?? current.key, name: current.name)
                activity.sample(
                    now: now.addingTimeInterval(0.001), present: true, idleSeconds: 0,
                    bundleID: ActivityDay.judgedKey(ActivityDay.plainKey(current.key), .planned),
                    name: current.name)
                place.refile(as: .planned)
            }
        case "back":
            slipAnswer = nil
            goBack()
        case "structured", "reminders", "todoist":
            // Where the task can be ticked off. Todoist need not be installed: it has a page too.
            let app =
                ["structured": "com.leomehlig.today", "reminders": "com.apple.reminders", "todoist": "com.todoist.mac.Todoist"][answer]
                ?? ""
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) {
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            } else if answer == "todoist", let page = URL(string: "https://app.todoist.com/app/today") {
                NSWorkspace.shared.open(page)
            }
            return
        default: return
        }
        pushActivity()
    }

    /// Puts the distraction away and brings the work forward. A browser that held
    /// both is only put away: which tab was the work is not known.
    private func goBack() {
        lastDistractingApp?.hide()
        if let app = lastUsefulApp, !app.isTerminated,
            app.processIdentifier != lastDistractingApp?.processIdentifier
        {
            app.activate(options: [.activateIgnoringOtherApps])
        }
        // Once the switch has landed, rather than up to fifteen seconds later.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.sampleActivity() }
    }

    /// What is in front now and how long this kind of thing has been going on,
    /// so hopping between two distractions does not reset the clock.
    private var currentActivity: (key: String, name: String, kind: ActivityKind, slip: Bool, seconds: TimeInterval)? {
        guard seenHere, let place = self.place.current else { return nil }
        let now = NSApp.isActive ? place.seen : Date()
        guard now.timeIntervalSince(place.seen) <= ActivityTracker.maxGap else { return nil }
        let kinds = activityKinds, key = labels.key(place.key, at: now, plan: plannedToday)
        let kind = kinds.kind(of: key)
        let isSlip = slipRule(kinds), slip = isSlip(key)
        // The record joins a few seconds after a switch; until then the visit itself is the run.
        let visit = now.timeIntervalSince(place.since)
        var seconds =
            kind == .unsorted && !slip
            ? visit : max(visit, labeledToday.currentRun(of: kind, kinds: kinds, now: now))
        if slip {
            seconds = max(visit, labeledToday.currentRun(now: now, while: isSlip))
            // An app that was fine before the task began is a slip only since then.
            if kind != .distraction, let start = plannedTask?.start {
                let began = Calendar.current.startOfDay(for: now).addingTimeInterval(Double(start) * 60)
                seconds = min(seconds, now.timeIntervalSince(began))
            }
        }
        return (key, place.name, kind, slip, seconds)
    }

    // MARK: - What the pages draw

    /// An app or site as the pages know it: what it is called, what it counts as,
    /// what it is about and, for an app, whose icon it has.
    private func item(_ key: String, name: String, kinds: ActivityKinds) -> [String: Any] {
        // Time from before its websites could be read.
        let browser = BrowserTarget.all.contains { $0.bundleID == key }
        return [
            "key": key, "name": browser ? "\(name) (site unknown)" : name, "kind": kinds.kind(of: key).rawValue,
            "topic": Topic.of(key, known: autoSorter.topics, chosen: chosenTopics).rawValue,
            "app": key.hasPrefix("site:") ? "" : ActivityDay.plainKey(key),
        ]
    }

    /// Today in order: rows of start, end and place in `keys`, in minutes since midnight,
    /// true to the second. `named` adds what each page was called, which only the Today
    /// page is given. The rows are as long as the day's totals.
    private func dayLog(kinds: ActivityKinds, named: Bool = false) -> (rows: [[Any]], keys: [[String: Any]]) {
        let day = labeledToday
        var places = [String: Int](), keys = [[String: Any]](), rows = [[Any]]()
        for visit in named ? day.visits() : day.segments.map({ Visit(key: $0.key, title: nil, start: $0.start, end: $0.end) }) {
            let place = places[visit.key] ?? keys.count
            if place == keys.count {
                places[visit.key] = place
                keys.append(item(visit.key, name: day.apps[visit.key]?.name ?? visit.key, kinds: kinds))
            }
            var row: [Any] = [minute(visit.start), minute(visit.end), place]
            if let title = visit.title { row.append(title) }
            rows.append(row)
        }
        return (rows, keys)
    }

    /// Minutes since midnight, to the whole second.
    private func minute(_ date: Date) -> Double {
        let seconds = date.timeIntervalSince(Calendar.current.startOfDay(for: Date())).rounded()
        return (seconds / 60 * 10000).rounded() / 10000
    }

    /// Deletes one visit from today: from the day's totals, the Week page and what the
    /// planning link reads. The page names it by its start, as its end may have moved on.
    private func forget(_ key: String, start: Double) {
        guard let visit = labeledToday.visits().first(where: { $0.key == key && abs(minute($0.start) - start) < 0.001 }) else { return }
        activity.forget(from: visit.start, to: visit.end)
        place.startAgain(now: Date())
        activityStore.save(activity.today)
        timeMapWindow.pushHabits()
    }

    /// The running task and the apps it could have: its own, the one in front, and
    /// what was used most this week.
    private func taskState(_ task: PlannedTask, front: String?, kinds: ActivityKinds) -> [String: Any] {
        let own = taskApps.keys(for: task.name, on: activity.today.day)
        let used = ActivityDay.merged([pastWeek, labeledToday]).apps
        var seconds = [String: TimeInterval](), names = [String: String]()
        for (key, use) in used {
            let plain = ActivityDay.plainKey(key)
            seconds[plain, default: 0] += use.seconds
            names[plain] = use.name.components(separatedBy: " · ")[0]
        }
        let first = (own ?? []).union(front.map { [ActivityDay.plainKey($0)] } ?? []).subtracting(TaskApps.neutral)
        let rest = seconds.filter { $0.value >= 600 && !first.contains($0.key) && !TaskApps.neutral.contains($0.key) }
            .sorted { $0.value > $1.value }.map(\.key)
        let choices = first.sorted() + rest.prefix(max(0, 8 - first.count))
        return [
            "name": task.name, "chosen": own != nil,
            "choices": choices.map { key -> [String: Any] in
                var row = item(key, name: names[key] ?? key.replacingOccurrences(of: "site:", with: ""), kinds: kinds)
                row["on"] = own?.contains(key) ?? (key == front.map(ActivityDay.plainKey) && kinds.kind(of: key) != .distraction)
                return row
            },
        ]
    }

    /// The panel's answer to "Which apps belong to this task?".
    func handleTaskApps(_ body: [String: Any]) {
        guard let task = body["task"] as? String, !task.isEmpty, let keys = body["keys"] as? [String],
            !keys.isEmpty, keys.count <= 40
        else { return }
        taskApps.set(Set(keys), for: task, on: activity.today.day)
        pushActivity()
    }

    /// The trees of every day before today, first to last. Those days do not change,
    /// so they are read once a day.
    private func treesBefore(kinds: ActivityKinds) -> [(String, [TaskTree])] {
        let today = activity.today.day
        if let pastTrees, pastTrees.day == today { return pastTrees.trees }
        let trees = planStore.days().filter { $0 < today }.map { day in
            (day, labeledDay(day).trees(plan: planStore.load(day: day), taskApps: taskApps, kinds: kinds))
        }
        pastTrees = (today, trees)
        return trees
    }

    /// Every tree since the first saved plan, by month, this month last.
    private func forest(kinds: ActivityKinds, now: Date) -> [[String: Any]] {
        let today = activity.today.day
        let minute = Int(now.timeIntervalSince(Calendar.current.startOfDay(for: now)) / 60)
        let days =
            treesBefore(kinds: kinds)
            + [(today, labeledToday.trees(plan: plannedToday, taskApps: taskApps, kinds: kinds, until: minute))]
        let read = DateFormatter(), monthName = DateFormatter(), dayName = DateFormatter()
        read.locale = Locale(identifier: "en_US_POSIX")
        read.dateFormat = "yyyy-MM-dd"
        dayName.dateFormat = "d MMM"
        var months: [(key: String, name: String, trees: [[String: Any]])] = []
        for (day, trees) in days where !trees.isEmpty || day == today {
            guard let date = read.date(from: day) else { continue }
            if months.last?.key != String(day.prefix(7)) {
                monthName.dateFormat = day.prefix(4) == today.prefix(4) ? "LLLL" : "LLLL yyyy"
                months.append((String(day.prefix(7)), monthName.string(from: date), []))
            }
            months[months.count - 1].trees += trees.map {
                ["name": $0.name, "minutes": $0.minutes, "color": $0.color, "dead": $0.dead, "day": dayName.string(from: date)]
            }
        }
        return months.map { ["name": $0.name, "trees": $0.trees] }
    }

    // MARK: - Time map window

    var screenTimeJSON: String {
        let kinds = activityKinds
        let today = labeledToday
        let ownID = Bundle.main.bundleIdentifier ?? ""
        let midnight = Calendar.current.startOfDay(for: Date())
        func totals(_ day: ActivityDay) -> [String: Any] {
            Dictionary(
                uniqueKeysWithValues: ActivityKind.allCases.map {
                    ($0.rawValue, Int(day.seconds($0, kinds: kinds)))
                })
        }

        func items(_ day: ActivityDay) -> [[String: Any]] {
            day.apps.filter { $0.value.seconds >= 30 }
                .sorted { $0.value.seconds > $1.value.seconds }.prefix(60)
                .map { key, use in
                    var row = item(key, name: use.name, kinds: kinds)
                    row["seconds"] = Int(use.seconds)
                    return row
                }
        }
        func range(_ day: ActivityDay, days: Int = 1) -> [String: Any] {
            let pattern = DistractionPattern(day, kinds: kinds)
            return [
                "totals": totals(day), "items": items(day),
                "pulls": [
                    "text": pattern.sentence(naming: pattern.visits > 2, days: days),
                    "byHour": pattern.byHour.map { Int($0) },
                ] as [String: Any],
            ]
        }

        let now = Date(), log = dayLog(kinds: kinds, named: true)
        var dayRange = range(today)
        dayRange["log"] = log.rows
        dayRange["logKeys"] = log.keys
        dayRange["beside"] = today.besideSeconds.filter { $0.value >= 60 }.sorted { $0.value > $1.value }.map {
            ["key": $0.key, "name": siteReader.displayName(site: $0.key), "seconds": Int($0.value)] as [String: Any]
        }
        dayRange["unsaved"] = today.unsaved.map { [minute($0.start), minute($0.end)] }
        // Earlier today visits were not saved to the second.
        if let exact = today.exactFrom, exact > midnight { dayRange["exactFrom"] = minute(exact) }
        let week = (0..<7).reversed().compactMap { back -> ActivityDay? in
            Calendar.current.date(byAdding: .day, value: -back, to: midnight).map {
                back == 0 ? today : labeledDay(ActivityTracker.dayKey($0))
            }
        }

        var blocker: [String: Any] = [
            "active": enforcingName != nil, "name": enforcingName ?? "",
            "targets": blockerTargets.names,
        ]
        if case .running(let session) = engine.state {
            blocker["startedAt"] = Int(session.startedAt.timeIntervalSince1970 * 1000)
            blocker["endsAt"] = Int(session.endsAt.timeIntervalSince1970 * 1000)
        } else if let decision = armedDecision {
            blocker["endsAt"] = Int(decision.endsAt.timeIntervalSince1970 * 1000)
        }

        var data: [String: Any] = [
            "tracking": tracksActivity, "forest": forest(kinds: kinds, now: now),
            "ranges": [
                "hour": range(today.slice(from: now.addingTimeInterval(-3600), to: now)), "day": dayRange,
                "week": range(.merged(week), days: week.filter { $0.total >= 60 }.count),
            ],
            "blocker": blocker,
            "plan": plannedToday.map { task -> [String: Any] in
                let from = midnight.addingTimeInterval(Double(task.start) * 60)
                let to = midnight.addingTimeInterval(Double(task.end) * 60)
                var row: [String: Any] = [
                    "start": task.start, "end": task.end,
                    "name": task.name, "done": task.done,
                ]
                for kind in ActivityKind.allCases {
                    row[kind.rawValue] = Int(today.seconds(kind, kinds: kinds, from: from, to: to))
                }
                return row
            },
            // What is planned for the days to come, up to the end of next week on a Sunday.
            "ahead": plannedAhead(from: now, days: 8).mapValues { $0.map { ["start": $0.start, "end": $0.end] } },
            "added": weekTaskIDs,
            // A browser merely left open in the background is not worth asking about.
            "canAsk": autoSorter.enabled, "sendsPageNames": autoSorter.sendsPageNames,
            "canImport": !(store.string(forKey: kImportStatus) ?? "").hasPrefix("found")
                && week.dropLast().contains { $0.total < 60 },
            "needsAccess": siteReader.blind.filter { (today.apps[$0.bundleID]?.seconds ?? 0) >= 60 }.map(\.appName),
            "ask": NSNull(), "now": NSNull(),
            "pausedUntil": pausedUntil.map { Int($0.timeIntervalSince1970 * 1000) as Any } ?? NSNull(),
            "keptOut": keptOut.sorted().map { ["key": $0, "name": placeTitle($0)] }, "noPageNames": noPageNames.sorted(),
            "chats": Array(PageName.personal),
        ]
        if let (key, use) = DayReading.question(today, kinds: kinds, excluding: KindClassifier.mixed.union([ownID])) {
            data["ask"] = ["key": key, "name": use.name, "seconds": Int(use.seconds)] as [String: Any]
        }
        data["askWeek"] = DayReading.questions(
            .merged([pastWeek, today]), kinds: kinds,
            excluding: KindClassifier.mixed.union([ownID]), atLeast: 600
        ).prefix(10)
            .map { ["key": $0.key, "name": $0.use.name, "seconds": Int($0.use.seconds)] as [String: Any] }
        if let now = currentActivity {
            data["now"] =
                [
                    "key": now.key, "name": now.name, "kind": now.kind.rawValue,
                    "minutes": Int(now.seconds / 60),
                    "plan": plannedTask?.name ?? NSNull(),
                    "planEnd": plannedTask?.end ?? NSNull(),
                ] as [String: Any]
        }
        guard let json = try? JSONSerialization.data(withJSONObject: data) else { return "null" }
        return String(decoding: json, as: UTF8.self)
    }

    /// The last four weeks for habits.js, today with them only for its hours after midnight.
    var habitsJSON: String {
        let now = Date(), kinds = activityKinds, known = autoSorter.topics, chosen = chosenTopics
        var days: [[String: Any]] = []
        if tracksActivity {
            for back in (0...28).reversed() {
                guard let date = Calendar.current.date(byAdding: .day, value: -back, to: now) else { continue }
                let key = ActivityTracker.dayKey(date), day = back == 0 ? labeledToday : labeledDay(key)
                let rows = day.rows(
                    kinds: kinds, topics: { Topic.of($0, known: known, chosen: chosen) },
                    midnight: Calendar.current.startOfDay(for: date))
                if !rows.isEmpty { days.append(["day": key, "rows": rows]) }
            }
        }
        let data: [String: Any] = ["today": ActivityTracker.dayKey(now), "days": days]
        guard let json = try? JSONSerialization.data(withJSONObject: data) else { return "null" }
        return String(decoding: json, as: UTF8.self)
    }

    private var blockerTargets: (sites: [SitePattern], apps: [String], names: [String]) {
        let found = activityKinds.distractions
        // Only apps that exist here: naming Steam to someone without it is noise.
        let apps = found.apps.compactMap { id -> (String, String)? in
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
            return (id, FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""))
        }
        return (found.sites.map { SitePattern(host: $0) }, apps.map(\.0), apps.map(\.1) + found.sites)
    }

    private func callPage(_ function: String, list: [Any]) {
        guard JSONSerialization.isValidJSONObject(list), let data = try? JSONSerialization.data(withJSONObject: list) else { return }
        callPage(function, json: String(decoding: data, as: UTF8.self))
    }

    func handleScreenTime(_ body: [String: Any]) {
        switch body["action"] as? String {
        // The time map is where people look first, so the way back to the
        // planners and to what the Mac allows starts there too.
        case "setup":
            showWelcome()
        case "kind":
            guard let key = body["key"] as? String, let raw = body["kind"] as? String,
                let kind = ActivityKind(rawValue: raw)
            else { return }
            saveKind(kind, for: key)
            timeMapWindow.pushHabits()
        case "topic":
            guard let key = body["key"] as? String, let raw = body["topic"] as? String,
                let topic = Topic(rawValue: raw)
            else { return }
            var saved = store.dictionary(forKey: kChosenTopics) as? [String: String] ?? [:]
            saved[ActivityDay.plainKey(key)] = topic.rawValue
            store.set(saved, forKey: kChosenTopics)
            timeMapWindow.pushHabits()
        case "block":
            guard let minutes = body["minutes"] as? Int, (1...240).contains(minutes) else { return }
            let targets = blockerTargets
            // Named after the task it is for, so the shut page says what to go back to.
            let task = (body["task"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            startBlock(
                Block(
                    name: task.isEmpty ? "Distraction block" : String(task.prefix(64)), durationMinutes: minutes, mode: .deny,
                    sites: targets.sites, blockedApps: targets.apps))
        case "stopBlock":
            stopBlockWithConfirmation()
        case "forget":
            guard let key = body["key"] as? String, let start = body["start"] as? Double else { return }
            forget(key, start: start)
        case "keepOut", "pageNames":
            // Both are lists of what is not wanted; `saved` takes it off again.
            guard let key = body["key"] as? String, !key.isEmpty, let saved = body["saved"] as? Bool else { return }
            let list = body["action"] as? String == "keepOut" ? kKeptOut : kNoPageNames
            let plain = ActivityDay.plainKey(key)
            // The time up to now is still filed the old way.
            sampleActivity()
            store.set(
                saved
                    ? (store.stringArray(forKey: list) ?? []).filter { $0 != plain }
                    : Array(Set((store.stringArray(forKey: list) ?? []) + [plain])).sorted(), forKey: list)
            // What is in front may be what was picked.
            place.forgetTitle()
            sampleActivity()
            return
        case "sendPageNames":
            guard let on = body["on"] as? Bool else { return }
            autoSorter.sendsPageNames = on
        case "pause":
            setPaused(body["on"] as? Bool == true)
            return
        case "addTask":
            addTask()
            return
        case "addTasks":
            // The panel keeps the plan, so it is the one to add to it.
            guard let tasks = body["tasks"] as? [[String: Any]], (1...40).contains(tasks.count),
                tasks.allSatisfy({ ($0["id"] as? String)?.hasPrefix("week-") == true })
            else { return }
            callPage("__tpAddTask", list: tasks)
            return
        case "removeTasks":
            guard let ids = body["ids"] as? [String], ids.allSatisfy({ $0.hasPrefix("week-") }) else { return }
            callPage("__tpRemoveTasks", list: ids)
            return
        case "importPast":
            importScreenTime()
            return
        case "ask":
            if let question = body["question"] as? String { answer(question) }
            return
        case "dashboard":
            answerDashboard(body)
            return
        case "allowSites":
            // After one refusal macOS never asks again; only Settings can undo it.
            let blind = siteReader.blind
            if blind.contains(where: siteReader.wasRefused) {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
                    NSWorkspace.shared.open(url)
                }
            } else {
                blind.forEach { siteReader.ask($0.bundleID) }
            }
        default: return
        }
        pushActivity()
    }

    /// A week is fourteen days, and the first and last saved day may be read too.
    /// That stays off the main thread; the page is answered on it.
    private func answerDashboard(_ body: [String: Any]) {
        let view = body["view"] as? String == "week" ? "week" : "day"
        let now = Date()
        let calendar = Calendar.current
        let today = ActivityTracker.dayKey(now, calendar: calendar)
        let date = Self.validDay(body["date"] as? String, calendar: calendar) ?? today
        let kinds = activityKinds
        let known = autoSorter.topics
        let chosen = chosenTopics
        let savedLabels = labels
        let store = activityStore
        let plans = planStore
        let todayDay = labeledToday
        let todayPlan = plannedToday
        let ticket = timeMapWindow.beginDashboard(view)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let upcoming = plans.loadUpcoming()
            let json = Dashboard.reply(
                view: view, on: date, today: today, now: now, calendar: calendar,
                load: { key in
                    if key == today { return todayDay }
                    return savedLabels.applied(to: store.load(day: key), plan: plans.load(day: key), calendar: calendar)
                },
                plan: { key in
                    if key == today, !todayPlan.isEmpty { return todayPlan }
                    let saved = plans.load(day: key)
                    if !saved.isEmpty { return saved }
                    return upcoming?.days[key] ?? []
                },
                saved: store.days(),
                kinds: kinds,
                topic: { Topic.of($0, known: known, chosen: chosen) })
            DispatchQueue.main.async {
                self?.timeMapWindow.pushDashboard(json, view: view, ticket: ticket)
            }
        }
    }

    /// nil when the text is not a real `yyyy-MM-dd`. The caller then uses today.
    private static func validDay(_ text: String?, calendar: Calendar) -> String? {
        guard let text, text.count == 10, text.split(separator: "-").count == 3 else { return nil }
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])),
            ActivityTracker.dayKey(date, calendar: calendar) == text
        else { return nil }
        return text
    }

    private static let pauseLength: TimeInterval = 3600

    private func setPaused(_ on: Bool) {
        // First the time up to now, which was not paused.
        sampleActivity()
        store.set(on ? Date().addingTimeInterval(Self.pauseLength) : nil, forKey: kPausedUntil)
        sampleActivity()
    }

    @objc private func togglePause() { setPaused(pausedUntil == nil) }

    /// What an app or site is called, for a list of names alone.
    private func placeTitle(_ key: String) -> String {
        if key.hasPrefix("site:") { return siteReader.displayName(site: key) }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: key) else { return key }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    func activityMenu() -> NSMenu {
        let menu = NSMenu()
        let kinds = activityKinds

        let hint = NSMenuItem(title: "Pick an app to say what it counts as", action: nil, keyEquivalent: "")
        hint.isEnabled = false
        menu.addItem(hint)

        let used = labeledToday.apps.filter { $0.value.seconds >= 60 }
            .sorted { $0.value.seconds > $1.value.seconds }.prefix(12)
        for (bundleID, use) in used {
            let minutes = Int(use.seconds / 60)
            let time = minutes < 60 ? "\(minutes)m" : "\(minutes / 60)h \(minutes % 60)m"
            let kind = kinds.kind(of: bundleID)
            let item = NSMenuItem(
                title: "\(use.name) · \(time) · \(kind.rawValue)",
                action: nil, keyEquivalent: "")
            let choices = NSMenu()
            for option in ActivityKind.allCases {
                let choice = NSMenuItem(
                    title: option == .planned ? "Planned break" : option.rawValue.capitalized,
                    action: #selector(setActivityKind(_:)), keyEquivalent: "")
                choice.target = self
                choice.representedObject = [bundleID, option.rawValue]
                choice.state = option == kind ? .on : .off
                choices.addItem(choice)
            }
            item.submenu = choices
            menu.addItem(item)
        }

        menu.addItem(.separator())
        let toggle = NSMenuItem(
            title: "Track my time",
            action: #selector(toggleTrackActivity), keyEquivalent: "")
        toggle.target = self
        toggle.state = tracksActivity ? .on : .off
        menu.addItem(toggle)

        let pause = NSMenuItem(
            title: pausedUntil == nil ? "Pause saving for 1 hour" : "Save again",
            action: #selector(togglePause), keyEquivalent: "")
        pause.target = self
        pause.isEnabled = tracksActivity
        menu.addItem(pause)

        let problem = autoSorter.problem.map { " (\($0))" } ?? ""
        let sorter = NSMenuItem(
            title: "Sort apps and sites with AI\(problem)",
            action: #selector(toggleAutoSort), keyEquivalent: "")
        sorter.target = self
        sorter.state = autoSorter.enabled ? .on : .off
        sorter.toolTip =
            "Sends app and site names to OpenRouter. On YouTube, Reddit, LinkedIn and X, also the page title and your planned task. Today → Every visit can turn that off."
        menu.addItem(sorter)
        let spent = autoSorter.spentToday, limit = DailySpend.limit
        let cost = NSMenuItem(
            title: spent >= limit
                ? String(format: "AI off until tomorrow: $%.0f limit reached", limit)
                : String(format: "AI cost today: $%.4f of $%.0f", spent, limit), action: nil, keyEquivalent: "")
        cost.isEnabled = false
        menu.addItem(cost)
        let keyItem = NSMenuItem(title: "Set OpenRouter key…", action: #selector(askForKey), keyEquivalent: "")
        keyItem.target = self
        menu.addItem(keyItem)
        let past = NSMenuItem(
            title: "Import past days from Mac Screen Time…",
            action: #selector(importScreenTime), keyEquivalent: "")
        past.target = self
        menu.addItem(past)
        return menu
    }

    @objc private func setActivityKind(_ sender: NSMenuItem) {
        guard let pair = sender.representedObject as? [String], pair.count == 2 else { return }
        guard let kind = ActivityKind(rawValue: pair[1]) else { return }
        saveKind(kind, for: pair[0])
        pushActivity()
    }

    private func saveKind(_ kind: ActivityKind, for key: String) {
        var saved = store.dictionary(forKey: kActivityKinds) as? [String: String] ?? [:]
        saved[key] = kind.rawValue
        store.set(saved, forKey: kActivityKinds)
    }

    @objc private func toggleAutoSort() {
        if !autoSorter.hasKey { askForKey(); return }
        autoSorter.enabled.toggle()
        sortUnknown(in: activity.today)
        pushActivity()
    }

    @objc private func askForKey() {
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        field.placeholderString = "sk-or-…"
        let alert = NSAlert()
        alert.messageText = "OpenRouter key"
        alert.informativeText =
            "Kept in your Mac's Keychain. App and site names are sent, plus the page title and planned task on YouTube, Reddit, LinkedIn and X."
        alert.accessoryView = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        guard autoSorter.setKey(field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            say("That key could not be saved", "Check that you copied all of it.")
            return
        }
        autoSorter.enabled = true
        sortUnknown(in: activity.today)
    }

    /// Granting the access restarts the app, which would otherwise leave the
    /// user to remember what they were in the middle of.
    func finishImportIfWaiting() {
        guard store.bool(forKey: kImportWaiting) else { return }
        let outcome = ScreenTimeImport.read()
        if case .denied = outcome { return }
        timeMapWindow.show()
        finishImport(outcome)
    }

    @objc private func importScreenTime() { finishImport(ScreenTimeImport.read()) }

    private func finishImport(_ outcome: ScreenTimeImport.Outcome) {
        store.set(false, forKey: kImportWaiting)
        switch outcome {
        case .denied:
            let alert = NSAlert()
            alert.messageText = "macOS is keeping this locked"
            alert.informativeText = """
                To read past days, Timepass needs Full Disk Access. That also covers your mail, messages and files, \
                so turn it off again after the import.

                1. Press Open Settings and turn on Timepass Panel. If it is not listed, press + and choose it from Applications.
                2. Choose Quit & Reopen when macOS asks. Timepass then carries on by itself.
                """
            alert.addButton(withTitle: "Open Settings")
            alert.addButton(withTitle: "Cancel")
            NSApp.activate(ignoringOtherApps: true)
            if alert.runModal() == .alertFirstButtonReturn,
                let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")
            {
                store.set(true, forKey: kImportWaiting)
                NSWorkspace.shared.open(url)
            }
            store.set("denied", forKey: kImportStatus)
        case .unreadable(let why):
            store.set("unreadable: \(why)", forKey: kImportStatus)
            say("Screen Time could not be read", why)
        case .days(let found, let websites):
            let today = ActivityTracker.dayKey(Date())
            // Days an earlier import wrote may be improved; days Timepass
            // recorded itself may not.
            let earlier = store.stringArray(forKey: kImportedDays)
            let new = found.filter { day in
                guard day.day < today else { return false }
                let saved = activityStore.load(day: day.day)
                return saved.total == 0
                    || earlier?.contains(day.day)
                        ?? !saved.apps.keys.contains { $0.hasPrefix("site:") }
            }
            new.forEach(activityStore.save)
            store.set(Array(Set((earlier ?? []) + new.map(\.day))).sorted(), forKey: kImportedDays)
            if let morning = found.first(where: { $0.day == today }) {
                activity = ActivityTracker(today: activity.today.preceded(by: morning))
                activityStore.save(activity.today)
            }
            store.set("found \(found.count) days, saved \(new.count), \(websites) website records", forKey: kImportStatus)
            pastWeek = loadPastWeek()
            sortUnknown(in: pastWeek)
            pushActivity()
            if found.isEmpty {
                say(
                    "No past days found",
                    "macOS let Timepass look, but has no app history for the last 30 days. You can turn Full Disk Access off again.")
            } else {
                say(
                    "\(new.count) past days added",
                    "See them under Week. Sorting them into work and distraction takes a minute. You can turn Full Disk Access off again now."
                )
            }
        }
    }

    private func say(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    @objc private func toggleTrackActivity() {
        store.set(!tracksActivity, forKey: kTrackActivity)
        pushActivity()
    }
}
