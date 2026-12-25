import Foundation
import FocusCore

func runSessionLogTests() {
    print("\n-- session log --")

    let dir = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("focuslog-tests-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }

    let log = SessionLog(directory: dir)
    let t0 = Date(timeIntervalSince1970: 1_770_000_000)

    equal(log.all().count, 0, "a fresh log is empty")
    check(log.loadActive() == nil, "a fresh log has no active session")

    log.append(SessionRecord(blockName: "Learning", startedAt: t0,
                             endedAt: t0.addingTimeInterval(2700), outcome: .completed))
    log.append(SessionRecord(blockName: "Deep work", startedAt: t0,
                             endedAt: t0.addingTimeInterval(300), outcome: .userStopped))

    let all = log.all()
    equal(all.count, 2, "appends accumulate")
    equal(all.first?.outcome, .completed, "keeps append order")
    equal(all.last?.outcome, .userStopped, "keeps the failure too")

    // Active session round-trip — this is what makes orphan detection work.
    let session = Session(blockID: UUID(), blockName: "Learning",
                          startedAt: t0, endsAt: t0.addingTimeInterval(2700))
    log.saveActive(session)
    equal(log.loadActive(), session, "active session round-trips")
    log.saveActive(nil)
    check(log.loadActive() == nil, "clearing the active session removes it")

    // A scheduled session carries its origin and its banked focus to disk, so a
    // relaunch mid-window does not restart presence from zero.
    let scheduled = Session(blockID: UUID(), blockName: "Learning",
                            startedAt: t0, endsAt: t0.addingTimeInterval(10800),
                            origin: .scheduled, activeSeconds: 6480,
                            lastSampleAt: t0.addingTimeInterval(6480))
    log.saveActive(scheduled)
    equal(log.loadActive(), scheduled, "a scheduled session round-trips with its banked focus")
    log.saveActive(nil)

    // Corruption must not be fatal.
    try? "garbage".write(to: dir.appendingPathComponent("sessions.json"),
                         atomically: true, encoding: .utf8)
    equal(log.all().count, 0, "a corrupt log reads as empty rather than crashing")

    print("\n-- session log back-compatibility --")

    // Hand-written fixtures in the shape the CURRENT SHIPPED BUILD writes. A
    // re-encode of today's type would prove nothing: the risk is a file already on
    // a user's disk failing to decode, which SessionLog swallows with `try?` — so
    // the failure mode is not a crash, it is the whole forest silently vanishing.
    let oldDir = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("focuscore-tests-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: oldDir) }
    try? FileManager.default.createDirectory(at: oldDir, withIntermediateDirectories: true)
    let oldLog = SessionLog(directory: oldDir)

    let legacyHistory = """
    [
      {"blockName":"Learning","startedAt":"2026-08-03T06:00:00Z",
       "endedAt":"2026-08-03T06:45:00Z","outcome":"completed"},
      {"blockName":"Deep work","startedAt":"2026-08-03T09:00:00Z",
       "endedAt":"2026-08-03T09:10:00Z","outcome":"user_stopped"}
    ]
    """
    try? legacyHistory.write(to: oldDir.appendingPathComponent("sessions.json"),
                             atomically: true, encoding: .utf8)
    let recovered = oldLog.all()
    equal(recovered.count, 2, "a pre-presence sessions.json still decodes — the forest survives")
    equal(recovered.first?.origin, .manual, "an absent origin reads as manual")
    equal(recovered.first?.activeSeconds, 45 * 60,
          "an absent activeSeconds falls back to the wall clock, which is what it meant then")
    equal(recovered.last?.outcome, .userStopped, "the outcome still decodes")

    let legacyActive = """
    {"blockID":"6E5B2C1A-0000-4000-8000-00000000000A","blockName":"Learning",
     "startedAt":"2026-08-03T06:00:00Z","endsAt":"2026-08-03T06:45:00Z"}
    """
    try? legacyActive.write(to: oldDir.appendingPathComponent("active.json"),
                            atomically: true, encoding: .utf8)
    if let orphan = oldLog.loadActive() {
        equal(orphan.blockName, "Learning", "a pre-presence active.json still decodes")
        equal(orphan.origin, .manual, "an orphaned session reads as manual")
        equal(orphan.activeSeconds, 0, "an orphaned session starts with no banked focus")
    } else {
        check(false, "a pre-presence active.json MUST decode, or orphan recovery loses the record")
    }

    // One bad record used to make the whole history read as empty, and the next
    // finished session then saved over it.
    func damagedCopies(_ dir: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("sessions-damaged-") }
    }
    let next = SessionRecord(blockName: "Next", startedAt: t0, endedAt: t0.addingTimeInterval(60),
                             outcome: .completed)

    let badDir = dir.appendingPathComponent("bad-record")
    try? FileManager.default.createDirectory(at: badDir, withIntermediateDirectories: true)
    let badLog = SessionLog(directory: badDir)
    let oneBad = legacyHistory.replacingOccurrences(of: "\"user_stopped\"", with: "\"no_such_outcome\"")
    try? oneBad.write(to: badDir.appendingPathComponent("sessions.json"), atomically: true, encoding: .utf8)
    equal(badLog.all().map(\.blockName), ["Learning"], "a bad record is skipped and the good one is kept")
    badLog.append(next)
    equal(badLog.all().map(\.blockName), ["Learning", "Next"], "the next session is added to what was kept")
    equal(damagedCopies(badDir).compactMap { try? String(contentsOf: $0, encoding: .utf8) }, [oneBad],
          "the damaged file is copied aside untouched")
    badLog.append(next)
    equal(damagedCopies(badDir).count, 1, "and only once")

    let brokenDir = dir.appendingPathComponent("broken-file")
    try? FileManager.default.createDirectory(at: brokenDir, withIntermediateDirectories: true)
    let brokenLog = SessionLog(directory: brokenDir)
    try? "[{\"blockName\":".write(to: brokenDir.appendingPathComponent("sessions.json"),
                                  atomically: true, encoding: .utf8)
    equal(brokenLog.all().count, 0, "a file cut off halfway reads as empty")
    brokenLog.append(next)
    equal(brokenLog.all().count, 1, "a session is still saved after that")
    equal(damagedCopies(brokenDir).count, 1, "and the broken file is kept beside it")

    // A folder in the file's place: it exists, but cannot be read as a file.
    let lockedDir = dir.appendingPathComponent("unreadable")
    let inTheWay = lockedDir.appendingPathComponent("sessions.json")
    try? FileManager.default.createDirectory(at: inTheWay, withIntermediateDirectories: true)
    SessionLog(directory: lockedDir).append(next)
    var isFolder: ObjCBool = false
    check(FileManager.default.fileExists(atPath: inTheWay.path, isDirectory: &isFolder) && isFolder.boolValue,
          "a history that cannot be read is left alone")
}
