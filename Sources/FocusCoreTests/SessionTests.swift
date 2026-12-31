import Foundation
import FocusCore

func runSessionTests() {
    print("\n-- session --")

    let block = Block(
        name: "Learning", durationMinutes: 45, mode: .deny,
        sites: [SitePattern(host: "youtube.com")])
    let t0 = Date(timeIntervalSince1970: 1_770_000_000)

    // Starting
    var engine = SessionEngine()
    equal(engine.state, .idle, "starts idle")
    guard let session = try? engine.start(block, now: t0) else {
        check(false, "start should succeed from idle"); return
    }
    equal(session.blockName, "Learning", "session carries the block name")
    equal(session.endsAt, t0.addingTimeInterval(45 * 60), "ends duration minutes later")
    equal(engine.state, .running(session), "state is running after start")
    equal(engine.activeBlock?.id, block.id, "exposes the active block")

    // Double start
    var threw = false
    do { _ = try engine.start(block, now: t0.addingTimeInterval(60)) } catch { threw = (error as? SessionError) == .alreadyRunning }
    check(threw, "starting while running throws alreadyRunning")

    // Remaining
    equal(engine.remaining(now: t0.addingTimeInterval(600)), 45 * 60 - 600, "remaining counts down")
    equal(engine.remaining(now: t0.addingTimeInterval(99 * 60)), 0, "remaining floors at zero")

    // Tick before expiry does nothing
    check(engine.tick(now: t0.addingTimeInterval(60)) == nil, "tick before expiry returns no record")
    check(engine.state != .idle, "tick before expiry leaves it running")

    // Tick at expiry completes
    let done = engine.tick(now: t0.addingTimeInterval(45 * 60))
    equal(done?.outcome, .completed, "tick at expiry completes the session")
    equal(done?.blockName, "Learning", "record carries the block name")
    equal(engine.state, .idle, "completing returns to idle")
    check(engine.tick(now: t0.addingTimeInterval(99 * 60)) == nil, "tick when idle returns nil")
    check(engine.remaining(now: t0) == nil, "remaining is nil when idle")

    // Stopping early
    var e2 = SessionEngine()
    _ = try? e2.start(block, now: t0)
    let bailed = e2.stop(now: t0.addingTimeInterval(300))
    equal(bailed?.outcome, .userStopped, "stopping early records a failure")
    equal(bailed?.endedAt, t0.addingTimeInterval(300), "record ends when the user stopped")
    equal(e2.state, .idle, "stopping returns to idle")
    check(e2.stop(now: t0) == nil, "stopping when idle returns nil")

    // Orphan recovery — the app died mid-session
    var e3 = SessionEngine()
    let orphan = try! e3.start(block, now: t0)
    var recovered = SessionEngine(state: .running(orphan))
    let record = recovered.recoverOrphan(now: t0.addingTimeInterval(10 * 60))
    equal(record?.outcome, .interrupted, "an orphaned session is recorded as interrupted")
    equal(recovered.state, .idle, "recovery returns to idle")

    // Sleep/wake: a session that expired while the Mac was asleep still completes
    var e4 = SessionEngine()
    _ = try? e4.start(block, now: t0)
    let afterSleep = e4.tick(now: t0.addingTimeInterval(6 * 3600))
    equal(afterSleep?.outcome, .completed, "expiry during sleep completes on the next tick")

    // DST: duration is wall-clock elapsed time, not calendar arithmetic
    var e5 = SessionEngine()
    // 2026-03-08 01:30 America/New_York — 30 min before the spring-forward jump
    let dstEve = Date(timeIntervalSince1970: 1_772_951_400)
    let dstSession = try! e5.start(block, now: dstEve)
    equal(
        dstSession.endsAt.timeIntervalSince(dstSession.startedAt), 45 * 60,
        "45 minutes across a DST boundary is still 45 real minutes")

    print("\n-- scheduled sessions --")

    // The scheduled overload takes an end time, not a length. Passing a block
    // whose duration disagrees proves the duration is genuinely unused rather
    // than quietly rounded into place.
    var e6 = SessionEngine()
    let windowEnd = t0.addingTimeInterval(20 * 60)
    let scheduled = try! e6.start(block, now: t0, endsAt: windowEnd, origin: .scheduled)
    equal(
        scheduled.endsAt, windowEnd,
        "a scheduled session ends at the window boundary, ignoring durationMinutes")
    equal(scheduled.origin, .scheduled, "and carries its origin")

    var manualEngine = SessionEngine()
    let manual = try! manualEngine.start(block, now: t0)
    equal(manual.origin, .manual, "the old start(_:now:) still means manual")
    equal(manual.endsAt, t0.addingTimeInterval(45 * 60), "and still ends a duration from now")

    // Precedence lives in the core, not only in the caller.
    var e7 = SessionEngine()
    _ = try! e7.start(block, now: t0)
    check(
        e7.endScheduled(now: t0.addingTimeInterval(60)) == nil,
        "endScheduled REFUSES a manual session — a manual block outranks the schedule")
    if case .running = e7.state {
        check(true, "and leaves it running")
    } else {
        check(false, "a refused endScheduled must not stop the session")
    }

    var e8 = SessionEngine()
    _ = try! e8.start(block, now: t0, endsAt: windowEnd, origin: .scheduled)
    let ended = e8.endScheduled(now: t0.addingTimeInterval(60))
    equal(
        ended?.outcome, .completed,
        "ending a scheduled session because the schedule changed costs nothing")
    equal(e8.state, .idle, "and returns to idle")

    // Presence accrues into the session and rides through into the record.
    var e9 = SessionEngine()
    _ = try! e9.start(block, now: t0, endsAt: windowEnd, origin: .scheduled)
    equal(
        e9.samplePresence(now: t0.addingTimeInterval(15), present: true), 15,
        "presence accrues into a running session")
    equal(
        e9.samplePresence(now: t0.addingTimeInterval(30), present: false), 0,
        "and stops while the user is away")
    var idle = SessionEngine()
    equal(idle.samplePresence(now: t0, present: true), 0, "sampling an idle engine is a no-op")

    let closed = e9.tick(now: windowEnd)
    equal(closed?.outcome, .completed, "a scheduled window completes itself at its boundary")
    equal(
        closed?.endedAt, windowEnd,
        "and records the boundary exactly, with no smear from the tick interval")
    equal(closed?.origin, .scheduled, "the record carries the origin")
    equal(closed?.activeSeconds, 15, "and the banked focus, which is what the tree grows from")
}
