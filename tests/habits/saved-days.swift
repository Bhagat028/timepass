// Tells the habits in the days this Mac has saved, on this Mac: sh tests/habits/saved-days.sh
// Reads only. What it prints is app names, times and counts, never a page or a title.
import FocusCore
import Foundation
import JavaScriptCore

let repo = CommandLine.arguments[1]
let support = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/TimepassPanel")
let saved = UserDefaults(suiteName: ownBundleID)!
func words(_ key: String) -> [String: String] { saved.dictionary(forKey: key) as? [String: String] ?? [:] }
let kinds = ActivityKinds(
    overrides: words("activityKinds").compactMapValues(ActivityKind.init(rawValue:)),
    suggested: words("activitySuggestedKinds").compactMapValues(ActivityKind.init(rawValue:)))
let topics = words("activityTopics").compactMapValues(Topic.init(rawValue:))
let chosen = words("activityChosenTopics").compactMapValues(Topic.init(rawValue:))
let store = ActivityStore(directory: support)
let names = ((try? FileManager.default.contentsOfDirectory(atPath: support.appendingPathComponent("activity").path)) ?? [])
    .filter { $0.hasSuffix(".json") }.map { String($0.dropLast(5)) }.sorted()
let read = DateFormatter()
read.locale = Locale(identifier: "en_US_POSIX")
read.dateFormat = "yyyy-MM-dd"
let past = names.compactMap { name -> [String: Any]? in
    guard let date = read.date(from: name) else { return nil }
    return [
        "day": name,
        "rows": store.load(day: name).rows(kinds: kinds, topics: { Topic.of($0, known: topics, chosen: chosen) }, midnight: date),
    ]
}
let page = JSContext()!
page.exceptionHandler = { print("problem:", $1?.toString() ?? "") }
page.evaluateScript("var window = globalThis")
for file in ["story.js", "habits.js", CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "tests/habits/tell-saved.js"] {
    page.evaluateScript(try! String(contentsOfFile: "\(repo)/\(file)", encoding: .utf8))
}
let input: [String: Any] = [
    "days": past, "today": ActivityTracker.dayKey(Date()), "imported": saved.stringArray(forKey: "screenTimeImportedDays") ?? [],
]
page.setObject(String(data: try! JSONSerialization.data(withJSONObject: input), encoding: .utf8), forKeyedSubscript: "input" as NSString)
print(page.evaluateScript("tellSaved(JSON.parse(input))")?.toString() ?? "nothing")
