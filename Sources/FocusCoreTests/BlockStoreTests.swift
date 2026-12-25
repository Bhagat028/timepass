import Foundation
import FocusCore

func runBlockStoreTests() {
    print("\n-- block store --")

    let dir = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("focuscore-tests-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }

    let store = BlockStore(directory: dir)

    // An empty store seeds defaults rather than handing back nothing to start.
    let seeded = store.load()
    check(!seeded.isEmpty, "empty store seeds default blocks")
    check(seeded.contains { $0.name == "Learning" }, "defaults include a Learning block")

    let block = Block(
        name: "Deep work",
        durationMinutes: 50,
        mode: .allow,
        sites: [SitePattern(host: "github.com")],
        blockedApps: ["com.tinyspeck.slackmacgap"]
    )

    do {
        try store.save([block])
    } catch {
        check(false, "save should not throw: \(error)")
    }

    let loaded = store.load()
    equal(loaded.count, 1, "round-trips one block")
    equal(loaded.first?.name, "Deep work", "round-trips the name")
    equal(loaded.first?.durationMinutes, 50, "round-trips the duration")
    equal(loaded.first?.mode, .allow, "round-trips the mode")
    equal(loaded.first?.sites.first?.host, "github.com", "round-trips the sites")
    equal(loaded.first?.blockedApps, ["com.tinyspeck.slackmacgap"], "round-trips the apps")
    equal(loaded.first?.id, block.id, "round-trips the id")

    // A corrupt file must not take the app down with it.
    try? "{ not json".write(to: dir.appendingPathComponent("blocks.json"),
                            atomically: true, encoding: .utf8)
    check(!store.load().isEmpty, "corrupt file falls back to defaults instead of crashing")
}
