import AppKit
import FocusCore
import WebKit

/// Hosts the imported Timepass year/day map in a separate shallow floating window.
/// The compact analog clock stays visible while this window is open.
final class TimeMapWindowController: NSObject, WKScriptMessageHandler {
    private let propsJSON: () -> String
    private let rulesJSON: () -> String
    private let onRules: ([SiteRule]) -> Void
    private let screenTimeJSON: () -> String
    private let habitsJSON: () -> String
    private let onScreenTime: ([String: Any]) -> Void
    private let defaults = UserDefaults.standard

    private var panel: InteractivePanel!
    private var webView: WKWebView!
    private var dragOverlay: DragOverlay!
    private var lastSize = NSSize(width: 1170, height: 430)
    /// Where the window was before it was expanded to fill the screen. Nil at its usual size.
    private var frameBeforeZoom: NSRect?
    /// Bumps each time the page asks, so a slow week cannot paint over a newer one.
    /// Kept per view: asking for the week must not drop the answer about the day.
    private var dashboardTickets: [String: Int] = [:]

    init(propsJSON: @escaping () -> String,
         rulesJSON: @escaping () -> String,
         onRules: @escaping ([SiteRule]) -> Void,
         screenTimeJSON: @escaping () -> String,
         habitsJSON: @escaping () -> String,
         onScreenTime: @escaping ([String: Any]) -> Void) {
        self.propsJSON = propsJSON
        self.rulesJSON = rulesJSON
        self.onRules = onRules
        self.screenTimeJSON = screenTimeJSON
        self.habitsJSON = habitsJSON
        self.onScreenTime = onScreenTime
        super.init()
        buildWebView()
        buildPanel()
    }

    func show(rules: Bool = false) {
        pushProps()
        pushRules(rulesJSON())
        pushScreenTime(force: true)
        pushHabits(force: true)
        webView.evaluateJavaScript("window.__tpShowTab && window.__tpShowTab('\(rules ? "rules" : "today")')")
        if panel.isMiniaturized { panel.deminiaturize(nil) }
        panel.orderFrontRegardless()
        // The editor has text fields, so the window has to be able to take key
        // focus for typing to land anywhere.
        panel.makeKey()
    }

    func pushProps() {
        let props = propsJSON()
        webView.evaluateJavaScript("window.TIMEPASS_PROPS = \(props); window.__tpRepaint && window.__tpRepaint()")
    }

    /// Separate from `pushProps` on purpose: props go through `__tpRepaint`, which
    /// redraws the whole page, and doing that to an open rules form would discard
    /// whatever was being typed into it. The page's own `__tpSetRules` declines a
    /// push while its editor is open.
    func pushRules(_ json: String) {
        webView.evaluateJavaScript("window.__tpSetRules && window.__tpSetRules(\(json))")
    }

    /// Skipped while the window is closed; `show()` pushes a fresh copy.
    func pushScreenTime(force: Bool = false) {
        guard force || panel.isVisible else { return }
        webView.evaluateJavaScript("window.__tpSetScreenTime && window.__tpSetScreenTime(\(screenTimeJSON()))")
    }

    /// The last four weeks, for the Week page. Those days are over, so this is only
    /// needed when the window opens and when something is sorted differently.
    func pushHabits(force: Bool = false) {
        guard force || panel.isVisible else { return }
        webView.evaluateJavaScript("window.__tpSetHabits && window.__tpSetHabits(\(habitsJSON()))")
    }

    /// The page asked, so the answer goes out even while the window is hidden.
    func beginDashboard(_ view: String) -> Int {
        dashboardTickets[view, default: 0] += 1
        return dashboardTickets[view] ?? 0
    }

    func pushDashboard(_ json: String, view: String, ticket: Int) {
        guard ticket == dashboardTickets[view] else { return }
        webView.evaluateJavaScript("window.__tpSetDashboard && window.__tpSetDashboard(\(json))")
    }

    func pushAnswer(_ text: String, worked: Bool) {
        guard let json = try? JSONEncoder().encode(text) else { return }
        webView.evaluateJavaScript("window.__tpSetAnswer && window.__tpSetAnswer(\(String(decoding: json, as: UTF8.self)), \(worked))")
    }

    private func buildWebView() {
        let config = WKWebViewConfiguration()
        config.userContentController.add(self, name: "timeMapSize")
        config.userContentController.add(self, name: "timeMapAction")
        config.userContentController.add(self, name: "siteRules")
        config.userContentController.add(self, name: "screenTime")
        config.setURLSchemeHandler(AppIcons(), forURLScheme: AppIcons.scheme)
        webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 1170, height: 430), configuration: config)
        webView.setValue(false, forKey: "drawsBackground")
        loadPage()
    }

    private func buildPanel() {
        panel = InteractivePanel(contentRect: NSRect(x: 0, y: 0, width: 1170, height: 430),
                                 styleMask: [.borderless, .miniaturizable], backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.hidesOnDeactivate = false

        let container = NSView(frame: panel.contentLayoutRect)
        container.autoresizingMask = [.width, .height]
        webView.frame = container.bounds
        webView.autoresizingMask = [.width, .height]
        container.addSubview(webView)

        // The outer warm margin contains the grip; keep the close control clickable.
        dragOverlay = DragOverlay(frame: NSRect(x: 70, y: 406, width: 1022, height: 24))
        dragOverlay.autoresizingMask = [.width, .minYMargin]
        container.addSubview(dragOverlay)

        panel.contentView = container
        restoreOrigin()
        NotificationCenter.default.addObserver(self, selector: #selector(moved),
                                               name: NSWindow.didMoveNotification, object: panel)
    }

    private func loadPage() {
        guard let url = Bundle.main.url(forResource: "time-map", withExtension: "html") else {
            NSLog("TimepassPanel: time-map.html missing from bundle")
            return
        }
        let controller = webView.configuration.userContentController
        controller.removeAllUserScripts()
        let script = """
        window.TIMEPASS_PROPS = \(propsJSON());
        window.TIMEPASS_RULES = \(rulesJSON());
        window.TIMEPASS_SCREENTIME = \(screenTimeJSON());
        window.TIMEPASS_HABITS = \(habitsJSON());
        """
        controller.addUserScript(WKUserScript(source: script,
                                              injectionTime: .atDocumentStart,
                                              forMainFrameOnly: true))
        webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
    }

    private func restoreOrigin() {
        if let saved = defaults.string(forKey: "timeMapOrigin") {
            let origin = NSPointFromString(saved)
            if NSScreen.screens.contains(where: { $0.visibleFrame.contains(origin) }) {
                panel.setFrameOrigin(origin)
                return
            }
        }
        guard let screen = NSScreen.main else { return }
        let visible = screen.visibleFrame
        panel.setFrameOrigin(NSPoint(x: visible.midX - panel.frame.width / 2,
                                     y: visible.midY - panel.frame.height / 2))
    }

    @objc private func moved() {
        // Filling the screen is not a place the window was put: the next launch opens where it was before.
        guard frameBeforeZoom == nil else { return }
        defaults.set(NSStringFromPoint(panel.frame.origin), forKey: "timeMapOrigin")
    }

    /// Fills the screen the window is on, or goes back to where and how large it was.
    /// Expanded, the page follows the window; at its usual size the window follows the page.
    private func toggleZoom() {
        if let before = frameBeforeZoom {
            panel.setFrame(before, display: true)
            frameBeforeZoom = nil
            webView.evaluateJavaScript("window.__tpSetWide && window.__tpSetWide(false)")
            return
        }
        guard let visible = (panel.screen ?? NSScreen.main)?.visibleFrame else { return }
        frameBeforeZoom = panel.frame
        panel.setFrame(visible, display: true)
        webView.evaluateJavaScript("window.__tpSetWide && window.__tpSetWide(true)")
    }

    private func resize(width: Double, height: Double) {
        guard width > 1, height > 1, frameBeforeZoom == nil else { return }
        // The page can now grow — a rules editor opening, a forest paging in — so
        // the size itself is clamped, not just the origin. Without this a page
        // taller than the screen pushes the panel's bottom off the display and
        // takes the controls with it.
        let visible = (panel.screen ?? NSScreen.main)?.visibleFrame
        let cappedHeight = min(height, Double(visible?.height ?? 900) - 24)
        let cappedWidth = min(width, Double(visible?.width ?? 1200) - 24)

        lastSize = NSSize(width: cappedWidth, height: cappedHeight)
        var frame = panel.frame
        // Grows downward from the top-left, which is where an expanding editor is.
        frame.origin.y += frame.height - cappedHeight
        frame.size = lastSize
        if let visible {
            frame.origin.x = min(max(visible.minX, frame.origin.x), visible.maxX - frame.width)
            frame.origin.y = min(max(visible.minY, frame.origin.y), visible.maxY - frame.height)
        }
        panel.setFrame(frame, display: true)
        dragOverlay.frame = NSRect(x: 70, y: cappedHeight - 24,
                                   width: max(320, cappedWidth - 148), height: 24)
    }

    func userContentController(_ controller: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        switch message.name {
        case "timeMapSize":
            guard let body = message.body as? [String: Any],
                  let width = body["w"] as? Double,
                  let height = body["h"] as? Double else { return }
            resize(width: width, height: height)

        case "timeMapAction":
            guard let body = message.body as? [String: Any],
                  let action = body["action"] as? String else { return }
            switch action {
            case "close": panel.orderOut(nil)
            case "minimise": panel.miniaturize(nil)
            case "zoom": toggleZoom()
            // A text field inside a WKWebView does not reliably make a borderless
            // panel key on click, so the page asks explicitly when it opens a form.
            case "focus": panel.makeKey()
            default: break
            }

        case "screenTime":
            if let body = message.body as? [String: Any] { onScreenTime(body) }

        case "siteRules":
            guard let body = message.body as? [String: Any],
                  body["action"] as? String == "save",
                  let raw = body["rules"] else { return }
            // Round-tripped through JSON rather than unpacked by hand: the page's
            // objects use exactly the property names SiteRule encodes, so the
            // decoder is the whole bridge and there is one place to get it wrong.
            guard JSONSerialization.isValidJSONObject(raw),
                  let data = try? JSONSerialization.data(withJSONObject: raw),
                  let rules = try? JSONDecoder().decode([SiteRule].self, from: data) else {
                NSLog("TimepassPanel: the rules editor sent something undecodable")
                return
            }
            onRules(rules)

        default:
            break
        }
    }
}
