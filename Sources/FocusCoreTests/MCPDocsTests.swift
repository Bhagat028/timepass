import FocusCore
import Foundation

/// The two files that describe the MCP server must not fall behind it.
/// docs/mcp-tools.json is the server's own answer, saved. docs/mcp.md is written by
/// hand, and has to name every tool, every argument and every value an argument takes.
func runMCPDocsTests() {
    // The real files, from the folder the tests run in.
    let folder = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("tp-mcp-docs-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }
    let server = TimeMCP(directory: dir, kinds: { ActivityKinds() })

    func result(_ method: String, _ params: [String: Any] = [:]) -> [String: Any] {
        let data = try! JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": 1, "method": method, "params": params])
        let reply = server.reply(to: String(decoding: data, as: UTF8.self)) ?? "{}"
        return ((try? JSONSerialization.jsonObject(with: Data(reply.utf8))) as? [String: Any])?["result"] as? [String: Any] ?? [:]
    }
    let listed = result("tools/list")
    let tools = listed["tools"] as? [[String: Any]] ?? []
    let names = tools.compactMap { $0["name"] as? String }
    check(!names.isEmpty, "the server lists its tools")

    // The list as a file. UPDATE_DOCS=1 swift run FocusCoreTests writes it again.
    let file = folder.appendingPathComponent("docs/mcp-tools.json")
    if ProcessInfo.processInfo.environment["UPDATE_DOCS"] == "1",
        let data = try? JSONSerialization.data(withJSONObject: listed, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    {
        try? (data + Data("\n".utf8)).write(to: file)
    }
    let saved = (try? Data(contentsOf: file)).flatMap { try? JSONSerialization.jsonObject(with: $0) } as? NSDictionary
    check(
        saved == listed as NSDictionary,
        "docs/mcp-tools.json is the server's own list (UPDATE_DOCS=1 swift run FocusCoreTests writes it again)")

    // The page: one row of its table for each tool, starting with the tool's name.
    let page = (try? String(contentsOf: folder.appendingPathComponent("docs/mcp.md"), encoding: .utf8)) ?? ""
    let rows = page.split(separator: "\n").filter { $0.hasPrefix("| `") }.map(String.init)
    func named(_ word: String, in text: String) -> Bool { text.contains("`\(word)`") }

    for tool in tools {
        guard let name = tool["name"] as? String else { continue }
        let row = rows.first { $0.hasPrefix("| `\(name)` |") } ?? ""
        let arguments = (tool["inputSchema"] as? [String: Any])?["properties"] as? [String: [String: Any]] ?? [:]
        check(!row.isEmpty, "docs/mcp.md has a row for \(name)")
        equal(arguments.keys.sorted().filter { !named($0, in: row) }, [], "the row for \(name) names its arguments")
        let values = arguments.values.flatMap { $0["enum"] as? [String] ?? [] }
        equal(values.filter { !named($0, in: page) }, [], "docs/mcp.md names every value the arguments of \(name) take")
    }
    let told = rows.compactMap { $0.split(separator: "`").dropFirst().first.map(String.init) }
    equal(told.filter { !names.contains($0) }, [], "docs/mcp.md has no tool the server lacks")

    let newest = result("initialize", ["protocolVersion": "none"])["protocolVersion"] as? String ?? ""
    check(!newest.isEmpty && named(newest, in: page), "docs/mcp.md names the newest protocol version")
}
