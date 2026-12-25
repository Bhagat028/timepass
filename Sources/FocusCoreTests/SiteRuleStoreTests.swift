import Foundation
import FocusCore

func runSiteRuleStoreTests() {
    print("\n-- site rule store --")

    let dir = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("focuscore-tests-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }

    let store = SiteRuleStore(directory: dir)

    // The deliberate divergence from BlockStore, which seeds defaults here.
    // Defaults would mean arriving to find your browser restricted by rules you
    // never wrote.
    equal(store.load().count, 0, "a fresh store is EMPTY — unlike BlockStore, it seeds nothing")
    equal(store.status(), .missing, "a fresh store reports missing rather than empty")

    let rule = SiteRule(name: "Learning",
                        window: RuleWindow(startMin: 6 * 60, endMin: 9 * 60, days: [1, 2, 3, 4, 5]),
                        activation: .insideWindow,
                        mode: .allow,
                        sites: ["arxiv.org", "youtube.com/shorts"],
                        blockedApps: ["com.apple.MobileSMS"],
                        onlyOn: "2026-12-24")

    do { try store.save([rule]) } catch { check(false, "save should not throw: \(error)") }

    let loaded = store.load()
    equal(loaded.count, 1, "round-trips one rule")
    equal(loaded.first?.id, rule.id, "round-trips the id")
    equal(loaded.first?.name, "Learning", "round-trips the name")
    equal(loaded.first?.enabled, true, "round-trips enabled")
    equal(loaded.first?.window.startMin, 360, "round-trips the window start")
    equal(loaded.first?.window.endMin, 540, "round-trips the window end")
    equal(loaded.first?.window.days, [1, 2, 3, 4, 5], "round-trips the days")
    equal(loaded.first?.activation, .insideWindow, "round-trips the activation")
    equal(loaded.first?.mode, .allow, "round-trips the mode")
    equal(loaded.first?.sites, ["arxiv.org", "youtube.com/shorts"],
          "round-trips the sites as typed")
    equal(loaded.first?.blockedApps, ["com.apple.MobileSMS"], "round-trips the apps")
    equal(loaded.first?.tracksFocus, true, "round-trips tracksFocus")
    equal(loaded.first?.onlyOn, "2026-12-24", "round-trips the one date")
    equal(store.status(), .loaded(count: 1), "a populated store reports its count")

    // Sites stay raw on disk; parsing happens at the point of use.
    equal(loaded.first?.patterns.count, 2, "both sites parse into patterns")
    equal(loaded.first?.patterns.last?.pathPrefix, "/shorts", "a path prefix survives the round trip")

    // An intentionally empty list has to be expressible, which is exactly what
    // BlockStore's !isEmpty guard would have prevented.
    do { try store.save([]) } catch { check(false, "saving an empty list should not throw: \(error)") }
    equal(store.load().count, 0, "an intentionally empty rule list round-trips")
    equal(store.status(), .empty, "an empty file reports empty, not missing")

    // Corrupt must be distinguishable from empty, or a JSON typo looks exactly
    // like "no rules yet" and blocking silently stops with no signal.
    try? "{ not json".write(to: store.fileURL, atomically: true, encoding: .utf8)
    equal(store.load().count, 0, "a corrupt file arms nothing rather than crashing")
    if case .unreadable = store.status() {
        check(true, "a corrupt file reports unreadable, so the menu can say so")
    } else {
        check(false, "a corrupt file must NOT be reported as merely empty")
    }

    print("\n-- site rule decoding defaults --")

    // Hand-written fixtures, not re-encodings of the current type: a re-encode
    // would prove nothing about a file somebody typed by hand.
    func decode(_ json: String, _ label: String) -> SiteRule? {
        guard let data = json.data(using: .utf8),
              let rules = try? JSONDecoder().decode([SiteRule].self, from: data),
              let first = rules.first else {
            check(false, "\(label) — fixture failed to decode at all")
            return nil
        }
        return first
    }

    let minimal = """
    [{"id":"6E5B2C1A-0000-4000-8000-000000000001","name":"Bare",
      "window":{"startMin":360,"endMin":540},"mode":"deny"}]
    """
    if let bare = decode(minimal, "minimal rule") {
        equal(bare.enabled, true, "an absent `enabled` defaults to on")
        equal(bare.activation, .insideWindow, "an absent `activation` defaults to inside")
        equal(bare.window.days, [0, 1, 2, 3, 4, 5, 6], "an absent `days` means every day")
        equal(bare.sites, [], "an absent `sites` decodes as empty")
        equal(bare.blockedApps, [], "an absent `blockedApps` decodes as empty")
        equal(bare.tracksFocus, true, "an absent `tracksFocus` follows inside activation")
    }

    let guardrail = """
    [{"id":"6E5B2C1A-0000-4000-8000-000000000002","name":"Social",
      "window":{"startMin":1200,"endMin":1260,"days":[0,1,2,3,4,5,6]},
      "activation":"outside","mode":"deny","sites":["x.com"]}]
    """
    if let social = decode(guardrail, "guardrail rule") {
        equal(social.tracksFocus, false,
              "an absent `tracksFocus` on an outside rule follows outside activation")
        equal(social.activation, .outsideWindow, "the outside activation decodes")
    }

    // Unsorted days written by hand must normalise, so save/load/save is stable.
    let unsorted = """
    [{"id":"6E5B2C1A-0000-4000-8000-000000000003","name":"Jumbled",
      "window":{"startMin":360,"endMin":540,"days":[5,1,3,1]},"mode":"deny"}]
    """
    if let jumbled = decode(unsorted, "unsorted days") {
        equal(jumbled.window.days, [1, 3, 5], "hand-written days are deduped and sorted on decode")
    }

    print("\n-- the editor's wire format --")

    // Captured verbatim from time-map.html's `siteRules` save payload, by driving
    // the real form. This is the contract between the editor and this decoder, and
    // nothing else checks it — the two live in different languages with no shared
    // type. If someone renames a field on either side, this is what notices.
    let fromEditor = """
    [{
      "id": "FBF48DD1-CCC7-4A0B-A0B1-84C40A803F2C",
      "name": "Learning",
      "enabled": true,
      "window": { "startMin": 360, "endMin": 540, "days": [1,2,3,4,5] },
      "activation": "inside",
      "mode": "allow",
      "sites": ["arxiv.org", "youtube.com/shorts"],
      "blockedApps": [],
      "tracksFocus": true
    }]
    """
    if let posted = decode(fromEditor, "the editor's payload") {
        equal(posted.name, "Learning", "the editor's payload decodes as a SiteRule")
        equal(posted.window.startMin, 360, "its window start survives")
        equal(posted.window.days, [1, 2, 3, 4, 5], "its Mon-Fri selection survives")
        equal(posted.activation, .insideWindow, "its activation spelling matches the enum")
        equal(posted.mode, .allow, "its mode spelling matches BlockMode")
        equal(posted.patterns.count, 2, "its sites parse into patterns")
        equal(posted.tracksFocus, true, "its tracksFocus survives")
        // The armer has to accept it, not just the decoder.
        var monday = Calendar(identifier: .gregorian)
        monday.timeZone = TimeZone(identifier: "America/New_York")!
        let at0712 = monday.date(from: DateComponents(year: 2026, month: 8, day: 3,
                                                      hour: 7, minute: 12))!
        check(ScheduleArmer.decide(rules: [posted], now: at0712, calendar: monday) != nil,
              "and a rule saved from the editor actually arms")
    }

    // Byte-stability: two saves of the same rules must produce identical files, or
    // a file watcher would see phantom changes.
    let stable = SiteRule(name: "Stable",
                          window: RuleWindow(startMin: 60, endMin: 120, days: [3, 1, 2]),
                          mode: .deny, sites: ["a.example"])
    try? store.save([stable])
    let first = try? Data(contentsOf: store.fileURL)
    try? store.save(store.load())
    let second = try? Data(contentsOf: store.fileURL)
    check(first != nil && first == second, "save, load, save produces a byte-identical file")
}
