import AppKit
import WebKit

/// Gives the pages the icons of the apps on this Mac: `timepass-icon://app/<bundle id>`.
/// An app that is gone answers with an error, and the page draws its own sign.
final class AppIcons: NSObject, WKURLSchemeHandler {
    static let scheme = "timepass-icon"
    private static let side = 64
    private static var drawn = [String: Data]()

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url, let png = Self.png(url.lastPathComponent) else {
            task.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        task.didReceive(URLResponse(url: url, mimeType: "image/png", expectedContentLength: png.count, textEncodingName: nil))
        task.didReceive(png)
        task.didFinish()
    }

    /// Everything is answered at once, so there is nothing to stop.
    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}

    private static func png(_ bundleID: String) -> Data? {
        if let done = drawn[bundleID] { return done }
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID),
              let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8,
                                            samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSWorkspace.shared.icon(forFile: app.path).draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()
        drawn[bundleID] = bitmap.representation(using: .png, properties: [:])
        return drawn[bundleID]
    }
}
