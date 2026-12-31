import FocusCore
import Foundation

// Speaks MCP over stdin and stdout, one JSON message per line.
// Shipped inside the panel's bundle it shares the panel's settings domain, which
// macOS refuses to open by name from within.
let panelID = "com.bhagat.timepasspanel"
let panel = Bundle.main.bundleIdentifier == panelID ? UserDefaults.standard : UserDefaults(suiteName: panelID)
func saved(_ key: String) -> [String: ActivityKind] {
    (panel?.dictionary(forKey: key) as? [String: String] ?? [:]).compactMapValues(ActivityKind.init(rawValue:))
}

func topics(_ key: String) -> [String: Topic] {
    (panel?.dictionary(forKey: key) as? [String: String] ?? [:]).compactMapValues(Topic.init(rawValue:))
}

let planner = PlanningFacts(
    scripts: PlanningFacts.files.compactMap { Bundle.main.url(forResource: $0, withExtension: "js") },
    topics: { Topic.of($0, known: topics("activityTopics"), chosen: topics("activityChosenTopics")) })
let server = TimeMCP(
    directory: BlockStore.defaultDirectory,
    kinds: {
        ActivityKinds(
            overrides: saved("activityKinds"),
            suggested: panel?.bool(forKey: "sortWithAI") == true ? saved("activitySuggestedKinds") : [:])
    }, planner: planner)
while let line = readLine() {
    guard !line.isEmpty, let reply = server.reply(to: line) else { continue }
    FileHandle.standardOutput.write(Data((reply + "\n").utf8))
}
