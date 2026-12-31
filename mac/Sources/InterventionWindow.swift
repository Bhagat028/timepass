import AppKit
import FocusCore
import WebKit

/// `WKUserContentController` retains its message handler strongly, and the
/// window owns the web view that owns the controller — so handing it `self`
/// directly builds a cycle nothing can break. This proxy holds the real
/// handler weakly.
private final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?

    init(_ target: WKScriptMessageHandler) {
        self.target = target
    }

    func userContentController(
        _ controller: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        target?.userContentController(controller, didReceive: message)
    }
}

/// Borderless windows refuse key status by default, which would swallow the
/// Escape hatch below.
private final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}

/// A full-screen cover shown when a blocked app comes forward.
///
/// It always has a visible exit: a focus tool that can lock someone out of their
/// own Mac is a bug, not a feature, so there is no path here that traps the user.
/// "Back to work" is the ordinary one and costs nothing; ending the block fails
/// the session, so the page asks twice. The Escape key (also back to work) and the
/// navigation-failure handler below are what keep that promise when the page
/// itself does not load.
final class InterventionWindow: NSObject {
    private var window: NSWindow?
    private var webView: WKWebView?
    private var escapeMonitor: Any?
    private let onStop: () -> Void
    private let onBack: () -> Void

    init(onStop: @escaping () -> Void, onBack: @escaping () -> Void) {
        self.onStop = onStop
        self.onBack = onBack
        super.init()
    }

    /// `startedAt`/`activeSeconds`/`requiredSeconds` are what let the page draw a
    /// tree that reflects banked focus rather than wall clock. A guardrail with no
    /// session has none of that and passes zeros, which the page reads as an
    /// honest wall-clock fallback. `endingFails` is false for it too: there is no
    /// session to fail, so the page need not ask twice.
    func show(
        blockName: String, endsAt: Date, startedAt: Date = Date(),
        activeSeconds: TimeInterval = 0, requiredSeconds: TimeInterval = 0,
        paused: Bool = false, endingFails: Bool = false, trigger: String? = nil
    ) {
        if window == nil { build() }
        guard let window, let webView,
            let url = Bundle.main.url(forResource: "block", withExtension: "html")
        else {
            // No page means no exit button, so never raise a bare cover.
            NSLog("TimepassPanel: block.html missing from bundle — not showing the overlay")
            onStop()
            return
        }

        let required = requiredSeconds > 0 ? requiredSeconds : endsAt.timeIntervalSince(startedAt)
        let script = """
            window.BLOCK_PROPS = {
                blockName: \(jsString(blockName)),
                startedAtMs: \(ms(startedAt)),
                endsAtMs: \(ms(endsAt)),
                activeMs: \(Int(activeSeconds * 1000)),
                asOfMs: \(ms(Date())),
                totalActiveMs: \(Int(max(60, required) * 1000)),
                paused: \(paused ? "true" : "false"),
                trigger: \(trigger.map(jsString) ?? "null"),
                endingFails: \(endingFails ? "true" : "false"),
                canStop: true
            };
            """
        let controller = webView.configuration.userContentController
        controller.removeAllUserScripts()
        controller.addUserScript(
            WKUserScript(
                source: script,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: true))
        webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())

        if let screen = NSScreen.main { window.setFrame(screen.frame, display: true) }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        installEscapeHatch()
    }

    func hide() {
        removeEscapeHatch()
        window?.orderOut(nil)
    }

    /// The overlay can sit on screen for an hour, so re-anchor its numbers on the
    /// app's own tick. Between pushes the page extrapolates, which is exact while
    /// the user is here and frozen while they are not.
    func refresh(session: Session, paused: Bool) {
        guard let webView, window?.isVisible == true else { return }
        let js = """
            if (window.BLOCK_PROPS) {
                window.BLOCK_PROPS.activeMs = \(Int(session.activeSeconds * 1000));
                window.BLOCK_PROPS.asOfMs = \(ms(Date()));
                window.BLOCK_PROPS.endsAtMs = \(ms(session.endsAt));
                window.BLOCK_PROPS.paused = \(paused ? "true" : "false");
            }
            window.__tpBlockRepaint && window.__tpBlockRepaint();
            """
        webView.evaluateJavaScript(js)
    }

    private func ms(_ date: Date) -> Int { Int(date.timeIntervalSince1970 * 1000) }

    private func build() {
        let config = WKWebViewConfiguration()
        config.userContentController.add(WeakScriptHandler(self), name: "blockAction")
        let web = WKWebView(frame: .zero, configuration: config)
        web.autoresizingMask = [.width, .height]
        web.navigationDelegate = self
        webView = web

        let w = OverlayWindow(
            contentRect: NSScreen.main?.frame ?? .zero,
            styleMask: [.borderless],
            backing: .buffered, defer: false)
        w.level = .screenSaver
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        w.isOpaque = true
        w.hasShadow = false
        web.frame = w.contentLayoutRect
        w.contentView = web
        window = w
    }

    /// Belt and braces for the safety rule: if the page ever fails to render its
    /// own exit, Escape still takes the cover down.
    private func installEscapeHatch() {
        guard escapeMonitor == nil else { return }
        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53 else { return event }  // Escape
            self?.onBack()
            return nil
        }
    }

    private func removeEscapeHatch() {
        guard let escapeMonitor else { return }
        NSEvent.removeMonitor(escapeMonitor)
        self.escapeMonitor = nil
    }

    /// JSON-encodes so a block name with a quote in it can't break the script.
    private func jsString(_ value: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [value]),
            let array = String(data: data, encoding: .utf8)
        else { return "\"\"" }
        return String(array.dropFirst().dropLast())
    }
}

extension InterventionWindow: WKScriptMessageHandler {
    func userContentController(
        _ controller: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        guard message.name == "blockAction",
            let body = message.body as? [String: Any]
        else { return }
        switch body["action"] as? String {
        case "back": onBack()
        case "stop": onStop()
        default: break
        }
    }
}

extension InterventionWindow: WKNavigationDelegate {
    /// A cover with no page in it has no exit button. End the session rather
    /// than leave a blank screen the user cannot dismiss.
    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        failed(error)
    }

    func webView(
        _ webView: WKWebView,
        didFail navigation: WKNavigation!,
        withError error: Error
    ) {
        failed(error)
    }

    private func failed(_ error: Error) {
        // Cancelled means a newer `show` replaced this load, not that the page is
        // broken. Ending the block for that would record a failure nobody chose.
        guard (error as NSError).code != NSURLErrorCancelled else { return }
        NSLog("TimepassPanel: block page failed to load — \(error.localizedDescription)")
        onStop()
    }
}
