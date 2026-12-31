import AppKit
import WebKit

// Run from the repository root. The page and images are the ones shipped in the app.
_ = NSApplication.shared
let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let page = CommandLine.arguments.dropFirst().first.map { URL(fileURLWithPath: $0, isDirectory: true) } ?? root
let output = root.appendingPathComponent("build/garden-week")
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
let config = WKWebViewConfiguration()
config.websiteDataStore = .nonPersistent()
let fixtures = try String(contentsOf: root.appendingPathComponent("tests/garden-week/fixtures.js"), encoding: .utf8)
config.userContentController.addUserScript(WKUserScript(source: fixtures, injectionTime: .atDocumentStart, forMainFrameOnly: true))
let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 388, height: 388), configuration: config)
web.setValue(false, forKey: "drawsBackground")
func wait(_ ready: () -> Bool) {
    let limit = Date().addingTimeInterval(12)
    while !ready() && Date() < limit { RunLoop.main.run(until: Date().addingTimeInterval(0.002)) }
    if !ready() { print("WebKit did not finish"); exit(1) }
}
web.loadFileURL(page.appendingPathComponent("index.html"), allowingReadAccessTo: page)
wait { !web.isLoading && web.estimatedProgress == 1 }
// Decode the sprite sheets before the first capture, including on a cold start.
var decoded = false
web.callAsyncJavaScript(
    """
    window.sprites = ['garden-trees.webp', 'garden-animals.webp'].map(src => {
        const image = new Image();
        image.src = src;
        return image;
    });
    await Promise.all(sprites.map(image => image.decode()));
    return true;
    """, arguments: [:], in: nil, in: .page
) { result in
    if case let .failure(error) = result { print(error); exit(1) }
    decoded = true
}
wait { decoded }
let days = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
let scenarios = ["On task", "Between tasks", "Long title", "First warning", "Second warning", "Last task", "Day complete"]
let previews = [(227, 150), (539, 452), (150, 150), (260, 260), (320, 320), (380, 380), (380, 640)]
// Check around the layout breakpoints as well as the frames in the review.
let widths = [150, 200, 227, 229, 230, 250, 259, 260, 275, 300, 320, 350, 359, 360, 380, 450, 720]
let heights = [150, 200, 220, 234, 235, 240, 259, 260, 280, 300, 320, 350, 380, 400, 500, 610, 640]
let sizes =
    previews
    + widths.flatMap { w in
        heights.compactMap { h in
            previews.contains(where: { $0 == (w, h) }) ? nil : (w, h)
        }
    }
let template = try String(contentsOf: root.appendingPathComponent("tests/garden-week/review.html"), encoding: .utf8)
var failures = 0, options = "", panels = ""
for (n, size) in sizes.enumerated() {
    let (width, height) = size
    let capture = n < previews.count
    if capture {
        options += "<option value='\(n)'>\(width) × \(height)</option>"
        panels += "<section data-size='\(n)' style='--w:\(width)px' \(n == 0 ? "" : "hidden")>"
    }
    web.frame.size = NSSize(width: width + 8, height: height + 8)
    for (i, day) in days.enumerated() {
        var issues: [String]?
        web.evaluateJavaScript("sample(\(i),\(width),\(height))") { result, error in
            issues = result as? [String] ?? [error?.localizedDescription ?? "Missing results"]
        }
        wait { issues != nil }
        if !issues!.isEmpty {
            failures += 1
            print("\(day) \(width)×\(height)  " + issues!.joined(separator: ", "))
        }
        guard capture else { continue }
        RunLoop.main.run(until: Date().addingTimeInterval(0.06))
        let shot = WKSnapshotConfiguration()
        shot.rect = NSRect(x: 0, y: 0, width: width, height: height)
        var image: NSImage?
        web.takeSnapshot(with: shot) { value, error in
            if let error { print(error); exit(1) }
            image = value
        }
        wait { image != nil }
        let png = NSBitmapImageRep(data: image!.tiffRepresentation!)!.representation(using: .png, properties: [:])!
        panels += """
            <figure><figcaption><b>\(day)</b><span>\(scenarios[i])</span></figcaption>
            <img width="\(width)" height="\(height)" alt="\(day) · \(scenarios[i])" src="data:image/png;base64,\(png.base64EncodedString())"></figure>
            """
    }
    var breakIssues: [String]?
    web.evaluateJavaScript("checkBreak(\(width),\(height))") { result, error in
        breakIssues = result as? [String] ?? [error?.localizedDescription ?? "Missing break results"]
    }
    wait { breakIssues != nil }
    if !breakIssues!.isEmpty {
        failures += 1
        print("Break \(width)×\(height)  " + breakIssues!.joined(separator: ", "))
    }
    if capture { panels += "</section>" }
}
web.frame.size = NSSize(width: 560, height: 660)
var evening: [String]?
web.evaluateJavaScript("checkDayEnd()") { result, error in
    evening = result as? [String] ?? [error?.localizedDescription ?? "Missing end-of-day results"]
}
wait { evening != nil }
for issue in evening! { print(issue); failures += 1 }
web.frame.size = NSSize(width: 460, height: 490)
var sweep: [String]?
web.evaluateJavaScript("sweep()") { result, error in
    sweep = result as? [String] ?? [error?.localizedDescription ?? "Missing drag results"]
}
wait { sweep != nil }
for issue in sweep! { print(issue); failures += 1 }
let html = template.replacingOccurrences(of: "<!--sizes-->", with: options).replacingOccurrences(of: "<!--panels-->", with: panels)
try html.write(to: output.appendingPathComponent("index.html"), atomically: true, encoding: .utf8)
print(
    "\(days.count * sizes.count) Garden views and \(sizes.count) break sequences, \(failures) failed. Review build/garden-week/index.html")
exit(failures == 0 ? 0 : 1)
