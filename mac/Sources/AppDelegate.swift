import AppKit
import FocusCore
import ServiceManagement
import WebKit

private let kDayStartMin = "dayStartMin"
private let kDayEndMin = "dayEndMin"
private let kGreyWeekends = "greyWeekends"
private let kShowText = "showCountdownText"
private let kVisualCue = "fiveMinuteVisualCue"
private let kWarningSounds = "warningSounds"
private let kGlassBackground = "glassBackground"
private let kKeepStructuredRunning = "keepStructuredRunning"
private let kPanelOrigin = "panelOrigin"
private let kPanelVisible = "panelVisible"
private let kPanelZoom = "panelZoom"
private let kLoginItemAsked = "loginItemRegistered"
private let kPlannerTasks = "plannerTasksJSON"
private let kPanelWidth = "panelWidthCSS"
private let kGardenHeight = "gardenHeightCSS"
private let kPanelMini = "panelMini"

final class AppDelegate: NSObject, NSApplicationDelegate {

    private var statusItem: NSStatusItem!
    // Not private: the chain test puts its own page here.
    var webView: WKWebView!
    private var panel: NSPanel!
    private var dragOverlay: DragOverlay!
    /// Native blur behind the page card, shown only while Glass background is on.
    private let blurView = NSVisualEffectView()
    private let structuredKeepAlive = StructuredKeepAlive()
    private var panelCornerRadius: CGFloat = 28
    private var timer: Timer?
    private var activityToken: NSObjectProtocol?
    private var liveResizeStart: NSRect?
    private var lastDraggedSize: NSSize?
    private var waitingForResize = false
    private var sizedOnce = false
    private var showingMini = false
    /// Whether the current page load has proved it can receive tasks. Unlike
    /// `sizedOnce`, this resets on every load.
    private var pageAcceptedTasks = false
    /// Last size the page reported, in CSS pixels — scaled by `zoom` for the window.
    private var lastReportedSize: NSSize?
    private var headerDragSize = NSSize.zero
    private var reportedGripHeight: CGFloat = 0
    // Not private: Welcome.swift is a separate file.
    lazy var structuredSync = StructuredSync(defaults: defaults) { [weak self] in
        self?.settleSentTasks()
        self?.pushMergedPlannerTasks()
    }
    /// The Mac's Calendar and Reminders, and Todoist. Not private: the tests reach in.
    lazy var outsidePlans = OutsidePlans(defaults: defaults) { [weak self] in
        self?.pushMergedPlannerTasks()
        // The set-up screen counts what each planner holds, so it hears of changes too.
        if self?.welcomeWindow.isOpen == true { self?.welcomeWindow.push() }
    }
    /// The first run. Not private: Welcome.swift is a separate file.
    lazy var welcomeWindow = WelcomeWindowController(stateJSON: { [weak self] in self?.welcomeStateJSON ?? "{}" },
                                                     onMessage: { [weak self] in self?.handleWelcome($0) })
    // Not private: AppDelegate+Structured.swift is a separate file.
    lazy var structuredAccount = makeStructuredAccount()
    /// Tasks on their way to Structured, the first one now.
    var sendQueue: [String] = []
    /// Tasks that left this list, so a late save from the page can't bring one back.
    var sentIDs: Set<String> = []
    // Not private: AppDelegate+Focus.swift is a separate file.
    lazy var timeMapWindow = TimeMapWindowController(
        propsJSON: { [weak self] in self?.timeMapPropsJSON ?? "{}" },
        rulesJSON: { [weak self] in self?.siteRulesJSON ?? "[]" },
        onRules: { [weak self] rules in self?.saveSiteRules(rules) },
        screenTimeJSON: { [weak self] in self?.screenTimeJSON ?? "null" },
        habitsJSON: { [weak self] in self?.habitsJSON ?? "null" },
        onScreenTime: { [weak self] body in self?.handleScreenTime(body) }
    )

    // MARK: - Focus blocks
    // Not private: AppDelegate+Focus.swift is a separate file.
    var engine = SessionEngine()
    lazy var blockStore = BlockStore(directory: BlockStore.defaultDirectory)
    lazy var sessionLog = SessionLog(directory: SessionLog.defaultDirectory)
    lazy var appWatcher = AppWatcher { [weak self] bundleID in
        self?.raiseIntervention(trigger: bundleID)
    }
    lazy var browserWatchers: BrowserWatchers = {
        let watchers = BrowserWatchers { [weak self] targets in
            self?.reportAutomationDenied(targets)
        }
        // So each redirect carries the session's banked focus rather than a
        // snapshot taken when the block was armed.
        watchers.currentSession = { [weak self] in
            guard case .running(let session) = self?.engine.state else { return nil }
            return session
        }
        return watchers
    }()
    lazy var intervention = InterventionWindow(
        onStop: { [weak self] in self?.stopBlock(confirmed: true) },
        onBack: { [weak self] in self?.backToWork() })
    /// The blocked app the cover is hiding, so that going back can put it away.
    var coveredBundleID: String?

    // MARK: - Scheduled site rules
    lazy var siteRuleStore = SiteRuleStore(directory: SiteRuleStore.defaultDirectory)
    /// Reloaded when the file changes or the editor saves, not on every tick.
    var cachedSiteRules: [SiteRule] = []
    /// What the watchers are currently armed with, when the schedule armed it.
    var armedDecision: ArmDecision?
    var presence = PresenceMonitor()
    let siteReader = SiteReader()
    /// The last answer to the panel's "is this work?", while it still holds.
    var slipAnswer: SlipAnswer?
    /// The warning the panel last showed, so that it sounds once as it gets worse.
    private var warned = DriftWarning.none
    /// One beep. The tests put their own here, to stay quiet and to count.
    var beep: () -> Void = {
        // A copy, as the shared sound will not start again while it still plays.
        if let sound = NSSound(named: "Ping")?.copy() as? NSSound { sound.play() } else { NSSound.beep() }
    }
    /// Where "Go back" leads, and what it puts away.
    var lastUsefulApp: NSRunningApplication?
    var lastDistractingApp: NSRunningApplication?
    /// What is in front, a step ahead of the record.
    var place = LivePlace()
    /// The tab in front when it was last read, and the timer that rereads it.
    var tab: (address: String, title: String?)?
    var tabTimer: Timer?
    /// The video on any screen, and whether it is being watched.
    var videoWatch = VideoWatch()
    var stillHere = StillHere()
    /// Whether the last sample found the user here, a watched video included.
    var seenHere = false
    /// The site of the video playing beside the work right now.
    var videoBeside: String?
    let autoSorter = AutoSorter()
    lazy var activityStore = ActivityStore(directory: BlockStore.defaultDirectory)
    let planStore = PlanStore(directory: BlockStore.defaultDirectory)
    lazy var labelStore = LabelStore(directory: BlockStore.defaultDirectory)
    lazy var labels = labelStore.load()
    lazy var labelStamp = labelStore.stamp
    var savedPlan: [PlannedTask] = []
    var savedUpcoming: [String: [PlannedTask]] = [:]
    /// The last week as saved, so that imported days get sorted too. Today has its own.
    lazy var pastWeek = loadPastWeek()
    /// The trees of the days before `day`, once they have been asked for.
    var pastTrees: (day: String, trees: [(String, [TaskTree])])?
    lazy var activity = ActivityTracker(today: activityStore.load(day: ActivityTracker.dayKey(Date())))
    var wasPresent = false
    /// Rules the user just walked away from, and until when. See `stopBlock`.
    var suppressedRuleIDs: [UUID] = []
    var suppressedUntil: Date?
    private var ruleFileWatcher: FileWatcher?

    private let defaults = UserDefaults.standard
    private var startMin: Int { defaults.integer(forKey: kDayStartMin) }
    private var endMin: Int { defaults.integer(forKey: kDayEndMin) }
    private var greyWeekends: Bool { defaults.bool(forKey: kGreyWeekends) }
    private var showText: Bool { defaults.bool(forKey: kShowText) }
    private var visualCue: Bool { defaults.bool(forKey: kVisualCue) }
    /// On unless turned off.
    private var warningSounds: Bool { (defaults.object(forKey: kWarningSounds) as? Bool) ?? true }
    /// On unless turned off: the panel is only as current as Structured's local copy.
    private var keepStructuredRunning: Bool {
        (defaults.object(forKey: kKeepStructuredRunning) as? Bool) ?? true
    }
    private var reduceTransparency: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency }
    private var glassBackground: Bool {
        (defaults.object(forKey: kGlassBackground) as? Bool) ?? !reduceTransparency
    }
    private var zoom: CGFloat {
        let z = defaults.double(forKey: kPanelZoom)
        return z > 0 ? CGFloat(z) : 1.0
    }
    private var timeMapPropsJSON: String {
        let weekends = greyWeekends ? "true" : "false"
        return "{\"dayStartMin\":\(startMin),\"dayEndMin\":\(endMin)," +
               "\"greyWeekends\":\(weekends),\"sessions\":\(forestJSON)}"
    }

    /// Not private: invalidated from AppDelegate+Focus.swift when a session ends.
    var forestCache: String?

    /// The forest, oldest first.
    ///
    /// Cached, because `all()` re-reads and re-parses the entire history and this
    /// is built every time the time map opens or its props change. Capped too: the
    /// page draws about a year of weeks, so a multi-year backlog would cross into
    /// JavaScript to be counted and then never drawn.
    private var forestJSON: String {
        if let forestCache { return forestCache }
        let records: [[String: Any]] = sessionLog.all().suffix(1200).map { record in
            ["name": record.blockName,
             "start": Int(record.startedAt.timeIntervalSince1970 * 1000),
             "end": Int(record.endedAt.timeIntervalSince1970 * 1000),
             "active": Int(record.activeSeconds * 1000),
             "outcome": record.outcome.rawValue]
        }
        guard JSONSerialization.isValidJSONObject(records),
              let data = try? JSONSerialization.data(withJSONObject: records),
              let json = String(data: data, encoding: .utf8) else { return "[]" }
        forestCache = json
        return json
    }

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        defaults.register(defaults: [
            kDayStartMin: 6 * 60, kDayEndMin: 21 * 60,
            kGreyWeekends: true, kShowText: false, kPanelVisible: true, kPanelZoom: 1.0,
            kPlannerTasks: "[]", kVisualCue: true
        ])
        migrateHourDefaults()

        // Before buildWebView(): the first refresh is synchronous, so the page's
        // initial TIMEPASS_TASKS injection already carries the Structured tasks.
        // Pushing them afterwards instead races the page load — __tpSetTasks isn't
        // defined until the script runs, so that push silently does nothing.
        structuredSync.start()
        outsidePlans.start()
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.finishImportIfWaiting() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.showWelcomeIfNew() }
        structuredKeepAlive.isEnabled = keepStructuredRunning
        // Also before buildWebView(), and for the same reason: the page's
        // document-start injection is synchronous, so rules loaded afterwards
        // would leave both pages believing there are none.
        cachedSiteRules = siteRuleStore.load()
        startWatchingRules()
        buildWebView()
        buildPanel()
        buildStatusItem()
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(displayAccessibilityChanged),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil
        )
        registerLoginItemOnFirstRun()

        beginBackgroundActivity()

        // Strictly BEFORE the first tick. The tick now runs reconcile(), which
        // can open a scheduled session and write active.json on the spot — and
        // recovery reads that same file. Run the other way round, every launch
        // inside an armed window "recovered" its own freshly opened session as
        // an orphan and planted a phantom stump. Caught live, 2026-08-08.
        recoverOrphanedSession()

        tick()
        // .common, not the .default mode Timer.scheduledTimer installs: a
        // .default-mode timer is suspended while a menu is tracking, while the
        // panel is being dragged, and inside runModal. This tick drives the menu
        // bar countdown and the session, so a stall is directly visible.
        let ticker = Timer(timeInterval: 15, repeats: true) { [weak self] _ in self?.tick() }
        ticker.tolerance = 1.5
        RunLoop.main.add(ticker, forMode: .common)
        timer = ticker
        watchSwitches()

        if defaults.bool(forKey: kPanelVisible) { showPanel() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        timer?.invalidate()
        structuredSync.stop()
        outsidePlans.stop()
        if let activityToken { ProcessInfo.processInfo.endActivity(activityToken) }
    }

    /// Opts out of App Nap. An accessory app with no visible window — which is
    /// exactly what this is whenever the panel is hidden — is a prime candidate for
    /// having its timers deferred indefinitely, and every timer here exists to keep
    /// something honest about the current time.
    ///
    /// `.userInitiatedAllowingIdleSystemSleep`, NOT `.userInitiated`: the latter
    /// includes `.idleSystemSleepDisabled` and would stop the Mac ever sleeping on
    /// its own. A clock is not a reason to keep a machine awake.
    private func beginBackgroundActivity() {
        activityToken = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep,
            reason: "Timepass Panel keeps a live clock and enforces focus blocks")
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        structuredSync.refresh()
        outsidePlans.refresh()
    }

    /// Earlier builds stored whole hours under dayStart/dayEnd.
    private func migrateHourDefaults() {
        if defaults.object(forKey: kDayStartMin) == nil, let h = defaults.object(forKey: "dayStart") as? Int {
            defaults.set(h * 60, forKey: kDayStartMin)
        }
        if defaults.object(forKey: kDayEndMin) == nil, let h = defaults.object(forKey: "dayEnd") as? Int {
            defaults.set(h * 60, forKey: kDayEndMin)
        }
    }

    // MARK: - Floating panel

    private func buildPanel() {
        // .resizable on a borderless window is what gives the native edge and
        // corner resize cursors. Garden accepts both dimensions independently.
        panel = InteractivePanel(contentRect: NSRect(x: 0, y: 0, width: 388, height: 461),
                                 styleMask: [.borderless, .resizable],
                                 backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false // the panel's own CSS drop shadow is part of the design
        panel.isMovableByWindowBackground = false
        panel.hidesOnDeactivate = false

        let container = NSView(frame: panel.contentLayoutRect)
        container.autoresizingMask = [.width, .height]
        // A translucent card with nothing behind it lets text from other windows
        // read straight through. Blur it, the way system panels do.
        blurView.material = .popover
        blurView.blendingMode = .behindWindow
        blurView.state = .active
        blurView.isHidden = true
        blurView.frame = container.bounds
        blurView.autoresizingMask = [.width, .height]
        container.addSubview(blurView)

        webView.frame = container.bounds
        webView.autoresizingMask = [.width, .height]
        container.addSubview(webView)

        // The web page reports the free space beside its header controls, so
        // the drag surface can extend into the header without covering buttons.
        dragOverlay = DragOverlay(frame: .zero)
        dragOverlay.autoresizingMask = [.width, .minYMargin]
        dragOverlay.onRightClick = { [weak self] event, view in
            guard let self else { return }
            NSMenu.popUpContextMenu(self.buildMenu(), with: event, for: view)
        }
        container.addSubview(dragOverlay)

        panel.contentView = container
        restoreOrigin()
        showingMini = defaults.bool(forKey: kPanelMini)
        updateResizeLimits()
        NotificationCenter.default.addObserver(self, selector: #selector(screenChanged),
                                               name: NSWindow.didChangeScreenNotification, object: panel)
        NotificationCenter.default.addObserver(self, selector: #selector(screenChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)

        NotificationCenter.default.addObserver(self, selector: #selector(panelMoved),
                                               name: NSWindow.didMoveNotification, object: panel)
        NotificationCenter.default.addObserver(self, selector: #selector(panelResizeStarted),
                                               name: NSWindow.willStartLiveResizeNotification, object: panel)
        NotificationCenter.default.addObserver(self, selector: #selector(panelResized),
                                               name: NSWindow.didResizeNotification, object: panel)
        NotificationCenter.default.addObserver(self, selector: #selector(panelResizeEnded),
                                               name: NSWindow.didEndLiveResizeNotification, object: panel)
    }

    /// The right padding html.embed.framed puts around the page card, in CSS px —
    /// the difference between the window's width and the panel's. Subtracted when
    /// mapping a dragged frame back to a PANEL width, or every resize gesture
    /// would quietly grow the window by this much.
    private static let stagePadding: Double = 8

    // The content limits exclude the transparent band around the card.
    static let minimumPanel = NSSize(width: 227, height: 150)
    static let maximumPanel = NSSize(width: 540, height: 640)
    static let miniSide: CGFloat = 150

    static func panelMaximum(visible: NSSize?, scale: CGFloat) -> NSSize {
        guard let visible else { return maximumPanel }
        return NSSize(width: min(maximumPanel.width, floor(visible.width / scale) - stagePadding),
                      height: min(maximumPanel.height, floor(visible.height / scale) - stagePadding))
    }

    private var currentMaximum: NSSize {
        let screen = panel?.screen ?? NSScreen.main
        return Self.panelMaximum(visible: screen?.visibleFrame.size, scale: webView.pageZoom)
    }

    private var limitsJSON: String {
        let maximum = currentMaximum
        return """
        {minWidth:\(Self.minimumPanel.width), minHeight:\(Self.minimumPanel.height), maxWidth:\(maximum.width), maxHeight:\(maximum.height), mini:\(Self.miniSide)}
        """
    }

    private func updateResizeLimits() {
        let maximum = currentMaximum
        let minimumWidth = showingMini ? Self.miniSide : Self.minimumPanel.width
        func points(_ value: CGFloat) -> CGFloat { ceil((value + Self.stagePadding) * webView.pageZoom) }
        panel.minSize = NSSize(width: points(min(minimumWidth, maximum.width)),
                               height: points(min(Self.minimumPanel.height, maximum.height)))
        panel.maxSize = NSSize(width: points(maximum.width), height: points(maximum.height))
    }

    @objc private func screenChanged() {
        updateResizeLimits()
        webView.evaluateJavaScript("window.__tpSetLimits?.(\(limitsJSON), \(webView.pageZoom))")
    }

    @objc private func panelResizeStarted() {
        liveResizeStart = panel.frame
        waitingForResize = false
        lastDraggedSize = nil
    }

    static func draggedSize(_ frame: NSRect, scale: CGFloat) -> NSSize {
        let width = (frame.width / scale - stagePadding).rounded()
        let height = (frame.height / scale - stagePadding).rounded()
        return NSSize(width: min(maximumPanel.width, max(minimumPanel.width, width)),
                      height: min(maximumPanel.height, max(minimumPanel.height, height)))
    }

    private func sendPanelSize(from start: NSRect, commit: Bool) {
        let size = Self.draggedSize(panel.frame, scale: webView.pageZoom)
        guard commit || size != lastDraggedSize else { return }
        lastDraggedSize = size
        // Preserve automatic height on horizontal drags. Pass null when a
        // vertical drag returns to its starting point to restore the old setting.
        let height = panel.frame.height == start.height ? "null" : String(Int(size.height))
        webView.evaluateJavaScript("window.__tpSetPanel?.(\(Int(size.width)), \(commit), \(height))")
    }

    @objc private func panelResized() {
        guard panel.inLiveResize, let start = liveResizeStart else { return }
        sendPanelSize(from: start, commit: false)
    }

    @objc private func panelResizeEnded() {
        guard let start = liveResizeStart else { return }
        liveResizeStart = nil
        // Ignore stale measurements until the page reports the release size.
        waitingForResize = true
        sendPanelSize(from: start, commit: true)
    }

    private func restoreOrigin() {
        if let saved = defaults.string(forKey: kPanelOrigin) {
            let origin = NSPointFromString(saved)
            if NSScreen.screens.contains(where: { $0.visibleFrame.contains(origin) }) {
                panel.setFrameOrigin(origin)
                return
            }
        }
        guard let screen = NSScreen.main else { return }
        let f = screen.visibleFrame
        panel.setFrameOrigin(NSPoint(x: f.maxX - panel.frame.width - 24,
                                     y: f.maxY - panel.frame.height - 24))
    }

    @objc private func panelMoved() {
        // The temporary startup frame can be clamped before WebKit has
        // measured the saved panel. Don't overwrite its actual position.
        guard sizedOnce else { return }
        defaults.set(NSStringFromPoint(panel.frame.origin), forKey: kPanelOrigin)
    }

    private func showPanel() {
        // Repainting alone re-renders the task array the page already holds, which
        // after a long spell hidden is exactly the stale data the user came to
        // check. Showing the panel is the one moment fresh tasks are most expected.
        structuredSync.refresh()
        webView.evaluateJavaScript("window.__tpRepaint && window.__tpRepaint()")
        panel.orderFrontRegardless()
        defaults.set(true, forKey: kPanelVisible)
    }

    private func togglePanel() {
        if panel.isVisible {
            panel.orderOut(nil)
            defaults.set(false, forKey: kPanelVisible)
        } else {
            showPanel()
        }
    }

    // MARK: - Open at login

    /// `.enabled` is the only status that actually launches us; `.requiresApproval`
    /// means we're registered but switched off in System Settings.
    private var loginStatus: SMAppService.Status { SMAppService.mainApp.status }

    /// The panel is meant to sit on screen all day, so it signs itself up at login
    /// the first time it runs. Only once: turning it off from the menu has to stick.
    private func registerLoginItemOnFirstRun() {
        guard !defaults.bool(forKey: kLoginItemAsked) else { return }
        defaults.set(true, forKey: kLoginItemAsked)
        do { try SMAppService.mainApp.register() } catch {
            NSLog("TimepassPanel: couldn't register login item — \(error.localizedDescription)")
        }
    }

    @objc private func toggleOpenAtLogin() {
        // Registered but disabled by the user in System Settings: only they can undo
        // that, so send them there instead of failing silently.
        if loginStatus == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
            return
        }
        do {
            if loginStatus == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "Couldn't change the login item"
            alert.informativeText = """
            \(error.localizedDescription)

            macOS often refuses this for an app running from a temporary folder. \
            Move Timepass Panel to your Applications folder and try again.
            """
            alert.runModal()
        }
    }

    // MARK: - Status item

    private func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        guard let button = statusItem.button else { return }
        button.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        if let icon = NSImage(systemSymbolName: "hourglass", accessibilityDescription: "Timepass Panel") {
            icon.isTemplate = true
            button.image = icon
            button.imagePosition = .imageLeading
        }
        button.target = self
        button.action = #selector(statusItemClicked(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let wantsMenu = event?.type == .rightMouseUp
            || event?.modifierFlags.contains(.control) == true
        if wantsMenu {
            statusItem.menu = buildMenu()
            statusItem.button?.performClick(nil)
            statusItem.menu = nil
        } else {
            togglePanel()
        }
    }

    // MARK: - Menu

    private func buildMenu() -> NSMenu {
        // The status line below reports when the last sync happened. Asking for a
        // fresh one first is what stops that line being days old at the exact
        // moment somebody reads it. It's async, so this doesn't delay the menu —
        // the line shows the previous result and the next one lands behind it.
        structuredSync.refresh()

        let menu = NSMenu()

        let show = NSMenuItem(title: panel.isVisible ? "Hide panel" : "Show panel",
                              action: #selector(menuTogglePanel), keyEquivalent: "")
        show.target = self
        menu.addItem(show)
        menu.addItem(.separator())

        for item in focusMenuItems() { menu.addItem(item) }
        menu.addItem(.separator())

        let rulesItem = NSMenuItem(title: "Site rules", action: nil, keyEquivalent: "")
        rulesItem.submenu = siteRulesMenu()
        menu.addItem(rulesItem)

        let activityItem = NSMenuItem(title: "My time today", action: nil, keyEquivalent: "")
        activityItem.submenu = activityMenu()
        menu.addItem(activityItem)

        let structuredItem = NSMenuItem(title: "Structured Sync", action: nil, keyEquivalent: "")
        structuredItem.submenu = structuredSyncMenu()
        menu.addItem(structuredItem)

        let plannersItem = NSMenuItem(title: "Other planners", action: nil, keyEquivalent: "")
        plannersItem.submenu = otherPlannersMenu()
        menu.addItem(plannersItem)
        menu.addItem(.separator())

        let startItem = NSMenuItem(title: "Day starts", action: nil, keyEquivalent: "")
        startItem.submenu = timeMenu(from: 0, to: 12 * 60, current: startMin,
                                     action: #selector(setStart(_:)), custom: #selector(customStart))
        menu.addItem(startItem)

        let endItem = NSMenuItem(title: "Day ends", action: nil, keyEquivalent: "")
        endItem.submenu = timeMenu(from: 13 * 60, to: 24 * 60, current: endMin,
                                   action: #selector(setEnd(_:)), custom: #selector(customEnd))
        menu.addItem(endItem)

        let cueItem = NSMenuItem(title: "Five-minute visual cue",
                                 action: #selector(toggleVisualCue), keyEquivalent: "")
        cueItem.target = self
        cueItem.state = visualCue ? .on : .off
        menu.addItem(cueItem)

        let soundItem = NSMenuItem(title: "Warning sounds",
                                   action: #selector(toggleWarningSounds), keyEquivalent: "")
        soundItem.target = self
        soundItem.state = warningSounds ? .on : .off
        menu.addItem(soundItem)

        let glassItem = NSMenuItem(title: reduceTransparency ? "Glass background (override Reduce Transparency)" : "Glass background",
                                   action: #selector(toggleGlassBackground), keyEquivalent: "")
        glassItem.target = self
        glassItem.state = glassBackground ? .on : .off
        menu.addItem(glassItem)

        let sizeItem = NSMenuItem(title: "Panel size", action: nil, keyEquivalent: "")
        sizeItem.submenu = zoomMenu()
        menu.addItem(sizeItem)

        let weekends = NSMenuItem(title: "Grey out weekends",
                                  action: #selector(toggleWeekends), keyEquivalent: "")
        weekends.target = self
        weekends.state = greyWeekends ? .on : .off
        menu.addItem(weekends)

        let textItem = NSMenuItem(title: "Show countdown text",
                                  action: #selector(toggleText), keyEquivalent: "")
        textItem.target = self
        textItem.state = showText ? .on : .off
        menu.addItem(textItem)

        let needsApproval = loginStatus == .requiresApproval
        let login = NSMenuItem(title: needsApproval ? "Open at login (needs approval…)" : "Open at login",
                               action: #selector(toggleOpenAtLogin), keyEquivalent: "")
        login.target = self
        login.state = loginStatus == .enabled ? .on : (needsApproval ? .mixed : .off)
        menu.addItem(login)

        menu.addItem(.separator())
        let again = NSMenuItem(title: "Set up again…", action: #selector(showWelcome), keyEquivalent: "")
        again.target = self
        menu.addItem(again)
        menu.addItem(NSMenuItem(title: "Quit Timepass Panel",
                                action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        return menu
    }

    private func structuredSyncMenu() -> NSMenu {
        let menu = NSMenu()

        let status = NSMenuItem(title: structuredSync.statusDescription, action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)

        let refresh = NSMenuItem(title: "Refresh now", action: #selector(refreshStructuredSync), keyEquivalent: "")
        refresh.target = self
        menu.addItem(refresh)

        let keepAlive = NSMenuItem(title: "Keep Structured running in background",
                                   action: #selector(toggleKeepStructuredRunning), keyEquivalent: "")
        keepAlive.target = self
        keepAlive.state = keepStructuredRunning ? .on : .off
        keepAlive.toolTip = "Structured only syncs from iCloud while it runs. This keeps it open, hidden, so the panel stays up to date."
        menu.addItem(keepAlive)

        menu.addItem(.separator())
        let connect = NSMenuItem(title: "Connect Structured data folder…",
                                 action: #selector(connectStructuredFolder), keyEquivalent: "")
        connect.target = self
        menu.addItem(connect)

        if structuredClient != nil {
            let leave = NSMenuItem(title: "Sign out of Structured",
                                   action: #selector(signOutOfStructured), keyEquivalent: "")
            leave.target = self
            leave.toolTip = "Timepass then stops adding tasks to Structured. Tasks already there stay."
            menu.addItem(leave)
        }

        return menu
    }

    /// Calendar, Reminders and Todoist: each with what it holds now, or why it holds nothing.
    private func otherPlannersMenu() -> NSMenu {
        let menu = NSMenu()
        for source in [PlanSource.calendar, .reminders] {
            let item = NSMenuItem(title: "Tasks from \(source.name)", action: #selector(togglePlanner(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = source.rawValue
            item.state = outsidePlans.isOn(source) ? .on : .off
            item.toolTip = source == .calendar ? "Events with a time become tasks. Nothing is written to your calendar."
                : "Reminders with a time of day become tasks of half an hour. Nothing is written to Reminders."
            menu.addItem(item)
            if outsidePlans.isOn(source) || outsidePlans.access(to: source) == .denied { menu.addItem(note(outsidePlans.status(of: source))) }
        }
        menu.addItem(.separator())
        let connected = outsidePlans.isOn(.todoist)
        let todoist = NSMenuItem(title: connected ? "Disconnect Todoist" : "Connect Todoist…",
                                 action: connected ? #selector(disconnectTodoist) : #selector(connectTodoist), keyEquivalent: "")
        todoist.target = self
        menu.addItem(todoist)
        if connected { menu.addItem(note(outsidePlans.status(of: .todoist))) }
        menu.addItem(.separator())
        let refresh = NSMenuItem(title: "Refresh now", action: #selector(refreshOtherPlanners), keyEquivalent: "")
        refresh.target = self
        menu.addItem(refresh)
        return menu
    }

    private func note(_ text: String) -> NSMenuItem {
        let item = NSMenuItem(title: "  \(text)", action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    @objc private func togglePlanner(_ sender: NSMenuItem) {
        guard let source = (sender.representedObject as? String).flatMap(PlanSource.init) else { return }
        let on = !outsidePlans.isOn(source)
        outsidePlans.turn(source, on: on) { [weak self] isOn in
            // Asked for and not given: the Mac only asks once, so the way on from here is its settings.
            guard on, !isOn, self?.outsidePlans.access(to: source) == .denied else { return }
            let alert = NSAlert()
            alert.messageText = "The Mac does not let Timepass read \(source.name)"
            alert.informativeText = "Turn it on in System Settings → Privacy & Security → \(source == .calendar ? "Calendars" : "Reminders"), then pick this again."
            alert.addButton(withTitle: "Open System Settings")
            alert.addButton(withTitle: "Cancel")
            NSApp.activate(ignoringOtherApps: true)
            guard alert.runModal() == .alertFirstButtonReturn,
                  let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(source == .calendar ? "Calendars" : "Reminders")") else { return }
            NSWorkspace.shared.open(url)
        }
    }

    @objc func connectTodoist() {
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        field.placeholderString = "Your Todoist API token"
        let alert = NSAlert()
        alert.messageText = "Connect Todoist"
        alert.informativeText = "Paste your API token. You find it in Todoist under Settings → Integrations → Developer. It is kept in your Mac's Keychain. Timepass only reads your tasks: those with a time of day become tasks here."
        alert.accessoryView = field
        alert.addButton(withTitle: "Connect")
        alert.addButton(withTitle: "Open Todoist settings")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        NSApp.activate(ignoringOtherApps: true)
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            guard Secrets.saveTodoistToken(field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)) else {
                let failed = NSAlert()
                failed.messageText = "That token could not be saved"
                failed.informativeText = "Check that you copied all of it."
                failed.runModal()
                return
            }
            outsidePlans.refresh()
        case .alertSecondButtonReturn:
            if let url = URL(string: "https://app.todoist.com/app/settings/integrations/developer") { NSWorkspace.shared.open(url) }
        default: break
        }
    }

    @objc private func disconnectTodoist() {
        Secrets.saveTodoistToken(nil)
        outsidePlans.refresh()
    }

    @objc private func refreshOtherPlanners() { outsidePlans.refresh() }

    @objc private func toggleKeepStructuredRunning() {
        defaults.set(!keepStructuredRunning, forKey: kKeepStructuredRunning)
        structuredKeepAlive.isEnabled = keepStructuredRunning
    }

    @objc private func refreshStructuredSync() {
        // In front, so macOS can show its "access data from other apps" prompt.
        NSApp.activate(ignoringOtherApps: true)
        structuredSync.refresh()
    }

    @objc private func connectStructuredFolder() {
        structuredSync.connectDataFolder()
    }

    /// Half-hour steps, plus an exact-entry item.
    private func timeMenu(from: Int, to: Int, current: Int,
                          action: Selector, custom: Selector) -> NSMenu {
        let menu = NSMenu()
        var exactListed = false
        for minutes in stride(from: from, through: to, by: 30) {
            let item = NSMenuItem(title: timeLabel(minutes), action: action, keyEquivalent: "")
            item.target = self
            item.tag = minutes
            item.state = minutes == current ? .on : .off
            if minutes == current { exactListed = true }
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let customItem = NSMenuItem(title: exactListed ? "Exact time…" : "Exact time (\(timeLabel(current)))…",
                                    action: custom, keyEquivalent: "")
        customItem.target = self
        customItem.state = exactListed ? .off : .on
        menu.addItem(customItem)
        return menu
    }

    private func zoomMenu() -> NSMenu {
        let menu = NSMenu()
        for percent in [50, 60, 75, 90, 100, 125, 150, 200] {
            let item = NSMenuItem(title: "\(percent)%", action: #selector(setZoom(_:)), keyEquivalent: "")
            item.target = self
            item.tag = percent
            item.state = Int((zoom * 100).rounded()) == percent ? .on : .off
            menu.addItem(item)
        }
        return menu
    }

    @objc private func setZoom(_ sender: NSMenuItem) {
        defaults.set(Double(sender.tag) / 100.0, forKey: kPanelZoom)
        // Via applyEscalation, not pageZoom directly: setting the raw zoom here
        // would drop the escalation multiplier until the next 15s tick put it back.
        applyEscalation()
        if let css = lastReportedSize { resizePanel(toCSS: css) }
    }

    @objc private func menuTogglePanel() { togglePanel() }

    @objc private func setStart(_ sender: NSMenuItem) { applyStart(sender.tag) }
    @objc private func setEnd(_ sender: NSMenuItem) { applyEnd(sender.tag) }

    @objc private func customStart() {
        guard let minutes = askForTime(prompt: "Day starts at", current: startMin) else { return }
        applyStart(minutes)
    }

    @objc private func customEnd() {
        guard let minutes = askForTime(prompt: "Day ends at", current: endMin) else { return }
        applyEnd(minutes)
    }

    private func applyStart(_ minutes: Int) {
        let value = min(max(0, minutes), 23 * 60)
        defaults.set(value, forKey: kDayStartMin)
        if endMin < value + 60 { defaults.set(min(24 * 60, value + 60), forKey: kDayEndMin) }
        reload()
    }

    private func applyEnd(_ minutes: Int) {
        let value = min(max(60, minutes), 24 * 60)
        defaults.set(value, forKey: kDayEndMin)
        if startMin > value - 60 { defaults.set(max(0, value - 60), forKey: kDayStartMin) }
        reload()
    }

    @objc private func toggleWeekends() {
        defaults.set(!greyWeekends, forKey: kGreyWeekends)
        reload()
    }

    @objc private func toggleText() {
        defaults.set(!showText, forKey: kShowText)
        tick()
    }

    @objc private func toggleVisualCue() {
        defaults.set(!visualCue, forKey: kVisualCue)
        pushVisualCuePreference()
    }

    @objc private func toggleWarningSounds() {
        defaults.set(!warningSounds, forKey: kWarningSounds)
    }

    /// One beep when the ring turns yellow, two when it turns red, none on the way back.
    func sound(_ warning: DriftWarning) {
        defer { warned = warning }
        guard warning.rawValue > warned.rawValue, warningSounds else { return }
        for index in 0..<warning.beeps {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(index) * 0.45) { [weak self] in self?.beep() }
        }
    }

    private func pushVisualCuePreference() {
        webView.evaluateJavaScript("window.__tpSetVisualCue && window.__tpSetVisualCue(\(visualCue))")
    }

    @objc private func toggleGlassBackground() {
        defaults.set(!glassBackground, forKey: kGlassBackground)
        pushGlassBackgroundPreference()
    }

    @objc private func displayAccessibilityChanged(_ notification: Notification) {
        pushGlassBackgroundPreference()
    }

    /// Today's timed tasks, in order, in minutes since midnight.
    var plannedToday: [PlannedTask] {
        PlannedTask.planned(allPlannerTasks, on: Date())
    }

    /// The same for today and the days after it, by day. Days without a task are left out.
    func plannedAhead(from now: Date, days count: Int = 7) -> [String: [PlannedTask]] {
        let tasks = allPlannerTasks
        return (0..<count).reduce(into: [:]) { days, ahead in
            guard let date = Calendar.current.date(byAdding: .day, value: ahead, to: now) else { return }
            let plan = PlannedTask.planned(tasks, on: date)
            if !plan.isEmpty { days[ActivityTracker.dayKey(date)] = plan }
        }
    }

    /// The unfinished task that should be happening now.
    var plannedTask: PlannedTask? {
        let clock = Calendar.current.dateComponents([.hour, .minute], from: Date())
        let minute = (clock.hour ?? 0) * 60 + (clock.minute ?? 0)
        return plannedToday.last { minute >= $0.start && minute < $0.end && !$0.done }
    }

    /// Opens the panel's own task form, for the time map's Add button.
    func addTask() {
        panel.orderFrontRegardless()
        panel.makeKey()
        panel.makeFirstResponder(webView)
        callPage("__tpAddTask", json: "")
    }

    /// Called by name from AppDelegate+Activity, which cannot reach `webView`.
    func callPage(_ function: String, json: String) {
        webView?.evaluateJavaScript("window.\(function) && window.\(function)(\(json))")
    }

    private func pushGlassBackgroundPreference() {
        webView.evaluateJavaScript("window.__tpSetGlassBackground && window.__tpSetGlassBackground(\(glassBackground))")
    }

    // MARK: - Exact time entry

    /// Accepts 7:30, 7:30a, 7am, 19:05, 21.
    private func askForTime(prompt: String, current: Int) -> Int? {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = prompt
        alert.informativeText = "Examples: 7:30a · 9:45p · 19:05"
        alert.addButton(withTitle: "Set")
        alert.addButton(withTitle: "Cancel")

        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 200, height: 24))
        field.stringValue = timeLabel(current)
        alert.accessoryView = field
        alert.window.initialFirstResponder = field

        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        guard let minutes = Self.parseTime(field.stringValue) else {
            let bad = NSAlert()
            bad.messageText = "Couldn't read “\(field.stringValue)”"
            bad.informativeText = "Try something like 7:30a, 9:45p, or 19:05."
            bad.runModal()
            return nil
        }
        return minutes
    }

    static func parseTime(_ input: String) -> Int? {
        var text = input.trimmingCharacters(in: .whitespaces).lowercased()
        var meridiem: Character? = nil
        for suffix in ["am", "pm", "a", "p"] where text.hasSuffix(suffix) {
            meridiem = suffix.first
            text = String(text.dropLast(suffix.count)).trimmingCharacters(in: .whitespaces)
            break
        }
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard let first = parts.first, var hour = Int(first), hour >= 0, hour <= 24 else { return nil }
        var minute = 0
        if parts.count > 1 {
            guard let m = Int(parts[1]), m >= 0, m < 60 else { return nil }
            minute = m
        }
        if parts.count > 2 { return nil }
        if meridiem == "p", hour < 12 { hour += 12 }
        if meridiem == "a", hour == 12 { hour = 0 }
        let total = hour * 60 + minute
        return total <= 24 * 60 ? total : nil
    }

    private func timeLabel(_ minutes: Int) -> String {
        let hh = (minutes / 60) % 24, mm = minutes % 60
        let h12 = hh % 12 == 0 ? 12 : hh % 12
        return "\(h12)" + (mm > 0 ? ":\(String(format: "%02d", mm))" : "") + (hh < 12 ? "a" : "p")
    }

    // MARK: - Web view

    private func buildWebView() {
        let config = WKWebViewConfiguration()
        config.userContentController.add(self, name: "panelSize")
        config.userContentController.add(self, name: "timeMapAction")
        config.userContentController.add(self, name: "taskStore")
        config.userContentController.add(self, name: "emojiPicker")
        config.userContentController.add(self, name: "panelScale")
        config.userContentController.add(self, name: "slipAnswer")
        config.userContentController.add(self, name: "taskApps")
        config.userContentController.add(self, name: "structuredTask")
        config.setURLSchemeHandler(AppIcons(), forURLScheme: AppIcons.scheme)
        webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 388, height: 461), configuration: config)
        webView.setValue(false, forKey: "drawsBackground")
        webView.pageZoom = zoom
        loadPage()
    }

    /// Re-injects the current settings and reloads the bundled page.
    private func loadPage() {
        guard let url = Bundle.main.url(forResource: "index", withExtension: "html") else {
            NSLog("TimepassPanel: index.html missing from bundle")
            return
        }
        let script = """
        document.documentElement.classList.add('embed', 'framed');
        window.TIMEPASS_PROPS = { dayStartMin: \(startMin), dayEndMin: \(endMin), \
        greyWeekends: \(greyWeekends ? "true" : "false"), visualCue: \(visualCue), glassBackground: \(glassBackground) };
        window.TIMEPASS_TASKS = \(mergedPlannerTasksJSON);
        window.TIMEPASS_UNSENT = \(unsentTaskJSON);
        window.TIMEPASS_RULES = \(siteRulesJSON);
        window.TIMEPASS_PANEL = \(storedPanelWidth);
        window.TIMEPASS_GARDEN_HEIGHT = \(storedGardenHeight);
        window.TIMEPASS_MINI = \(defaults.bool(forKey: kPanelMini));
        window.TIMEPASS_LIMITS = \(limitsJSON);
        window.TIMEPASS_ZOOM = \(webView.pageZoom);
        """
        waitingForResize = false
        pageAcceptedTasks = false
        let controller = webView.configuration.userContentController
        controller.removeAllUserScripts()
        controller.addUserScript(WKUserScript(source: script,
                                              injectionTime: .atDocumentStart,
                                              forMainFrameOnly: true))
        webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
    }

    /// Dial width in CSS pixels, as last set by dragging the panel's corner.
    /// Clamped on read as well as on write: a value that survived from an older
    /// build, or a hand-edited default, should not be able to produce a window
    /// too small to use or larger than the screen.
    private var storedPanelWidth: Int {
        let stored = defaults.integer(forKey: kPanelWidth)
        return stored == 0 ? 380 : min(Int(Self.maximumPanel.width), max(Int(Self.minimumPanel.width), stored))
    }

    private var storedGardenHeight: Int {
        let height = defaults.integer(forKey: kGardenHeight)
        return height > 0 ? min(Int(Self.maximumPanel.height), max(Int(Self.minimumPanel.height), height)) : 0
    }

    /// The tasks the Week page added, which it can take out again.
    var weekTaskIDs: [String] {
        localPlannerTasks.compactMap { $0["id"] as? String }.filter { $0.hasPrefix("week-") }
    }

    /// Tasks made here, tasks on their way to this Mac's copy of Structured, and
    /// Structured's own.
    private var allPlannerTasks: [[String: Any]] {
        OutsidePlan.merged([localPlannerTasks + waitingTasks + structuredSync.projectedTasks, outsidePlans.projectedTasks])
    }

    var structuredTasks: [[String: Any]] { structuredSync.projectedTasks }

    var localPlannerTasks: [[String: Any]] {
        guard let json = defaults.string(forKey: kPlannerTasks),
              let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              let value = object as? [[String: Any]] else {
            return []
        }
        return value
    }

    private func tasksJSON(_ tasks: [[String: Any]]) -> String {
        guard JSONSerialization.isValidJSONObject(tasks),
              let data = try? JSONSerialization.data(withJSONObject: tasks),
              let json = String(data: data, encoding: .utf8) else { return "[]" }
        return json
    }

    private var mergedPlannerTasksJSON: String {
        tasksJSON(allPlannerTasks)
    }

    /// Hands the merged task list to the page, and retries if the page isn't ready
    /// for it yet.
    ///
    /// `__tpSetTasks` doesn't exist until index.html's script has run, so a push
    /// that lands mid-load used to evaluate to `undefined && …` and vanish with no
    /// error and no second attempt. The comma operator is what makes success
    /// distinguishable: `__tpSetTasks` returns `undefined`, and evaluateJavaScript
    /// reports the last expression's value, so we need an explicit `true` to tell
    /// "delivered" apart from "the function wasn't there".
    func pushMergedPlannerTasks(retriesLeft: Int = 5) {
        guard let webView else { return }
        let json = mergedPlannerTasksJSON
        let js = "(typeof window.__tpSetTasks === 'function') && (window.__tpSetTasks(\(json)), true)"
        webView.evaluateJavaScript(js) { [weak self] result, _ in
            if (result as? Bool) == true { return }
            guard retriesLeft > 0 else {
                NSLog("TimepassPanel: the panel never accepted a task push")
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                self?.pushMergedPlannerTasks(retriesLeft: retriesLeft - 1)
            }
        }
    }

    func savePlannerTasks(_ tasks: Any) {
        guard let submitted = tasks as? [[String: Any]] else { return }
        let local = submitted.filter { task in
            let source = task["source"] as? String
            let readOnly = task["readOnly"] as? Bool ?? false
            return source != "structured" && !readOnly && !sentIDs.contains(task["id"] as? String ?? "")
        }
        defaults.set(tasksJSON(local), forKey: kPlannerTasks)
        pushMergedPlannerTasks()
        timeMapWindow.pushScreenTime()
    }

    private func reload() {
        loadPage()
        timeMapWindow.pushProps()
        tick()
    }

    /// Escalation runs on the day window, independent of any session — it is the
    /// day-level time sense, and session content sits inside it.
    private func applyEscalation() {
        let cal = Calendar.current
        let now = Date()
        let nowMin = cal.component(.hour, from: now) * 60 + cal.component(.minute, from: now)
        let esc = escalation(nowMinutes: nowMin, startMin: startMin, endMin: endMin)

        let js = """
        document.documentElement.classList.remove('esc-normal','esc-warm','esc-urgent');
        document.documentElement.classList.add('\(esc.treatment.rawValue)');
        """
        webView.evaluateJavaScript(js)

        // The clock is a permanent desktop instrument. Keep its footprint stable;
        // urgency is carried by colour and the live task fade, not window growth.
        let effective = zoom
        if abs(webView.pageZoom - effective) > 0.001 {
            webView.pageZoom = effective
            screenChanged()
            if let css = lastReportedSize { resizePanel(toCSS: css) }
        }
    }

    // MARK: - Menu bar title

    /// Keeps the menu bar countdown current alongside block enforcement.
    /// The order here matters and is not obvious.
    ///
    /// Presence is sampled first, or the last fifteen seconds of focus are lost
    /// whenever `tickSession` closes the session on this same tick. Reconcile runs
    /// last of the three, so a window that just ended chains straight into the next
    /// one without waiting another fifteen seconds to notice.
    private func tick() {
        samplePresence()
        sampleActivity()
        tickSession()
        reconcile()
        applyEscalation()

        let now = Date()
        let cal = Calendar.current
        let nowMin = cal.component(.hour, from: now) * 60 + cal.component(.minute, from: now)
        let left = max(0, endMin - nowMin)
        let text = "\(left / 60)h \(String(format: "%02d", left % 60))m"
        let summary = left > 0 ? "\(text) left until \(timeLabel(endMin))" : "Day ended at \(timeLabel(endMin))"
        statusItem?.button?.title = showText ? text : ""
        statusItem?.button?.toolTip = "Timepass Panel · \(summary)"
        statusItem?.button?.setAccessibilityLabel("Timepass Panel, \(summary)")
    }

    // MARK: - Site rules

    /// Watches the rules file so a hand edit, or a save from the editor, takes
    /// effect without a relaunch. Watches the directory rather than the file — an
    /// atomic write replaces the inode, and a descriptor on the old one goes deaf.
    private func startWatchingRules() {
        ruleFileWatcher = FileWatcher(
            directory: siteRuleStore.fileURL.deletingLastPathComponent()
        ) { [weak self] in self?.reloadSiteRules() }
    }

    func saveSiteRules(_ rules: [SiteRule]) {
        do {
            try siteRuleStore.save(rules)
        } catch {
            NSLog("TimepassPanel: couldn't save site rules — \(error.localizedDescription)")
            return
        }
        cachedSiteRules = rules
        pushSiteRules()
        reconcile()
    }

    var siteRulesJSON: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(cachedSiteRules),
              let json = String(data: data, encoding: .utf8) else { return "[]" }
        return json
    }

    /// Pushed as its own message rather than folded into TIMEPASS_PROPS: props are
    /// re-pushed through __tpRepaint, which repaints everything, and that would
    /// redraw the rules editor out from under someone who is typing in it.
    func pushSiteRules() {
        let json = siteRulesJSON
        webView?.evaluateJavaScript("window.__tpSetRules && window.__tpSetRules(\(json))")
        timeMapWindow.pushRules(json)
    }

    private func siteRulesMenu() -> NSMenu {
        let menu = NSMenu()

        // load() collapses missing, empty, and corrupt into no rules. Saying which
        // it was is the difference between "you have not written any yet" and
        // "your rules file has a typo and nothing is being blocked".
        let status: String
        switch siteRuleStore.status() {
        case .missing: status = "No rules file yet"
        case .empty: status = "No rules"
        case .loaded(let count): status = "\(count) rule\(count == 1 ? "" : "s")"
        case .unreadable(let message): status = "Rules file unreadable — \(message)"
        }
        let statusItem = NSMenuItem(title: status, action: nil, keyEquivalent: "")
        statusItem.isEnabled = false
        menu.addItem(statusItem)

        if let decision = armedDecision {
            let live = NSMenuItem(
                title: "Now: \(decision.name) · \(decision.mode == .allow ? "allow-list" : "block-list")",
                action: nil, keyEquivalent: "")
            live.isEnabled = false
            menu.addItem(live)
        }

        if !cachedSiteRules.isEmpty {
            menu.addItem(.separator())
            for rule in cachedSiteRules {
                let item = NSMenuItem(title: "  \(rule.name) · \(ruleSummary(rule))",
                                      action: #selector(toggleSiteRule(_:)), keyEquivalent: "")
                item.target = self
                item.state = rule.enabled ? .on : .off
                item.representedObject = rule.id.uuidString
                menu.addItem(item)
            }
        }

        menu.addItem(.separator())
        let edit = NSMenuItem(title: "Edit rules…", action: #selector(editSiteRules), keyEquivalent: "")
        edit.target = self
        menu.addItem(edit)

        if case .loaded = siteRuleStore.status() {} else {
            let seed = NSMenuItem(title: "Add example rules",
                                  action: #selector(addExampleSiteRules), keyEquivalent: "")
            seed.target = self
            menu.addItem(seed)
        }

        return menu
    }

    private func ruleSummary(_ rule: SiteRule) -> String {
        let window = "\(timeLabel(rule.window.startMin))–\(timeLabel(rule.window.endMin % 1440))"
        let when = rule.activation == .outsideWindow ? "except \(window)" : window
        let what = rule.mode == .allow ? "only" : "block"
        return "\(when) · \(what) \(rule.sites.count) site\(rule.sites.count == 1 ? "" : "s")"
    }

    @objc private func toggleSiteRule(_ sender: NSMenuItem) {
        guard let idString = sender.representedObject as? String,
              let id = UUID(uuidString: idString),
              let index = cachedSiteRules.firstIndex(where: { $0.id == id }) else { return }
        var rules = cachedSiteRules
        rules[index].enabled.toggle()
        saveSiteRules(rules)
    }

    @objc private func editSiteRules() {
        // The editor lives in the time-map window; the JSON file is the fallback
        // for anything it cannot express.
        timeMapWindow.show(rules: true)
    }

    @objc private func addExampleSiteRules() {
        saveSiteRules(SiteRuleStore.exampleRules)
        timeMapWindow.show(rules: true)
    }
}

// MARK: - Panel size from the page

extension AppDelegate: WKScriptMessageHandler {
    func userContentController(_ controller: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        switch message.name {
        case "panelSize":
            guard let body = message.body as? [String: Any],
                  let w = body["w"] as? Double, let h = body["h"] as? Double,
                  w > 1, h > 1 else { return }
            if waitingForResize && body["committed"] as? Bool != true { return }
            waitingForResize = false
            let mini = body["mini"] as? Bool == true
            if mini != showingMini {
                showingMini = mini
                updateResizeLimits()
            }
            let css = NSSize(width: w, height: h)
            lastReportedSize = css
            let dragWidth = body["dragWidth"] as? Double ?? 0
            let dragHeight = body["dragHeight"] as? Double ?? 0
            reportedGripHeight = min(max(0, body["gripHeight"] as? Double ?? 0), h)
            headerDragSize = NSSize(width: min(max(0, dragWidth), w),
                                    height: min(max(0, dragHeight), h))
            if let radius = body["radius"] as? Double { panelCornerRadius = CGFloat(max(0, radius)) }
            blurView.isHidden = body["glass"] as? Bool != true
            blurView.appearance = NSAppearance(named: body["theme"] as? String == "dark" ? .darkAqua : .aqua)
            // While the user is dragging an edge, the drag owns the frame — a
            // programmatic setFrame mid-gesture fights the mouse. The remembered
            // size is applied the moment the drag ends.
            if liveResizeStart == nil && !panel.inLiveResize {
                resizePanel(toCSS: css, fromLeft: body["fromLeft"] as? Bool == true)
            }

            if !sizedOnce {
                restoreOrigin()
                resizePanel(toCSS: css)
                sizedOnce = true
                panelMoved()
                screenChanged()
            }

            // index.html posts this on requestAnimationFrame and again on load, so
            // its arrival is proof the page's script has run and __tpSetTasks now
            // exists. That makes it the exact readiness signal a task push needs,
            // and it costs no change to the HTML. Reset per page load, because
            // loadPage() replaces the world.
            if !pageAcceptedTasks {
                pageAcceptedTasks = true
                pushMergedPlannerTasks()
                pushVisualCuePreference()
                pushGlassBackgroundPreference()
                pushActivity()
            }

        case "timeMapAction":
            guard let body = message.body as? [String: Any],
                  body["action"] as? String == "open" else { return }
            timeMapWindow.show()

        case "slipAnswer":
            guard let body = message.body as? [String: Any],
                  let answer = body["answer"] as? String else { return }
            handleSlipAnswer(answer)

        case "taskApps":
            if let body = message.body as? [String: Any] { handleTaskApps(body) }

        case "emojiPicker":
            panel.makeKey()
            panel.makeFirstResponder(webView)
            NSApp.orderFrontCharacterPalette(nil)

        case "panelScale":
            guard let body = message.body as? [String: Any],
                  let size = body["size"] as? Double, size > 1 else { return }
            let mini = body["mini"] as? Bool == true
            defaults.set(mini, forKey: kPanelMini)
            // Mini is a toggle, not a replacement for the saved normal size.
            guard !mini else { return }
            defaults.set(Int(min(Self.maximumPanel.width, max(Self.minimumPanel.width, size.rounded()))), forKey: kPanelWidth)
            if let height = body["height"] as? Int {
                let clamped = min(Int(Self.maximumPanel.height), max(Int(Self.minimumPanel.height), height))
                defaults.set(height > 0 ? clamped : 0, forKey: kGardenHeight)
            }

        case "structuredTask":
            guard let body = message.body as? [String: Any], let action = body["action"] as? String else { return }
            handleStructuredTask(action, id: body["id"] as? String)

        case "taskStore":
            guard let body = message.body as? [String: Any],
                  body["action"] as? String == "save",
                  let tasks = body["tasks"] else { return }
            savePlannerTasks(tasks)

        default:
            break
        }
    }

    /// The page measures itself in CSS pixels; `pageZoom` decides what that is on screen.
    static func fittedFrame(_ frame: NSRect, size requested: NSSize, visible: NSRect?, fromLeft: Bool) -> NSRect {
        var size = requested
        if let visible {
            size.width = min(size.width, visible.width)
            size.height = min(size.height, visible.height)
        }
        var result = NSRect(x: fromLeft ? frame.maxX - size.width : frame.minX,
                            y: frame.maxY - size.height, width: size.width, height: size.height)
        if let visible {
            result.origin.x = min(max(visible.minX, result.minX), visible.maxX - size.width)
            result.origin.y = min(max(visible.minY, result.minY), visible.maxY - size.height)
        }
        return result
    }

    func resizePanel(toCSS css: NSSize, fromLeft: Bool = false) {
        let effective = webView.pageZoom
        let requested = NSSize(width: ceil(css.width * effective), height: ceil(css.height * effective))
        let frame = Self.fittedFrame(panel.frame, size: requested,
                                     visible: (panel.screen ?? NSScreen.main)?.visibleFrame, fromLeft: fromLeft)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        let size = frame.size

        let gripHeight = floor(reportedGripHeight * effective)
        let headerSize = NSSize(width: floor(headerDragSize.width * effective),
                                height: floor(headerDragSize.height * effective))
        let dragHeight = gripHeight + headerSize.height
        dragOverlay?.headerDragSize = headerSize
        layoutBlur(windowSize: size, zoom: effective)
        dragOverlay?.frame = NSRect(x: 0, y: size.height - dragHeight,
                                    width: size.width, height: dragHeight)
        if let dragOverlay { panel.invalidateCursorRects(for: dragOverlay) }
    }
}

extension AppDelegate {
    /// Fits the blur to the page card: the window also holds the card's shadow
    /// in an 8px band on the right and bottom.
    private func layoutBlur(windowSize size: NSSize, zoom: CGFloat) {
        let pad = CGFloat(Self.stagePadding) * zoom
        blurView.frame = NSRect(x: 0, y: pad, width: max(0, size.width - pad),
                                height: max(0, size.height - pad))
        let radius = panelCornerRadius * zoom
        let edge = radius * 2 + 1
        let mask = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        mask.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        mask.resizingMode = .stretch
        blurView.maskImage = mask
    }
}

// MARK: - Interactive floating panel

/// Borderless panels do not normally accept keyboard focus. The clock's editor
/// needs it for plain-text task entry while keeping the app out of the Dock.
final class InteractivePanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

// MARK: - Drag / right-click surface

/// A handle across the top and a second grab region to the left of the controls.
final class DragOverlay: NSView {
    var onRightClick: ((NSEvent, NSView) -> Void)?
    var headerDragSize = NSSize.zero

    private var gripRect: NSRect {
        NSRect(x: 0, y: headerDragSize.height, width: bounds.width,
               height: bounds.height - headerDragSize.height)
    }

    private var headerRect: NSRect { NSRect(origin: .zero, size: headerDragSize) }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        return gripRect.contains(local) || headerRect.contains(local) ? self : nil
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(gripRect, cursor: .openHand)
        if !headerRect.isEmpty { addCursorRect(headerRect, cursor: .openHand) }
    }

    override func mouseDown(with event: NSEvent) {
        NSCursor.closedHand.push()
        defer { NSCursor.pop() }
        window?.performDrag(with: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        onRightClick?(event, self)
    }
}
