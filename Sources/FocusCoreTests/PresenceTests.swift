import Foundation
import FocusCore

func runPresenceTests() {
    print("\n-- presence --")

    let start = Date(timeIntervalSince1970: 1_785_000_000)

    var fresh = PresenceAccumulator()
    equal(
        fresh.sample(now: start, present: true), 0,
        "the first sample credits nothing — there is no interval yet")

    var counting = PresenceAccumulator(lastSampleAt: start)
    equal(
        counting.sample(now: start.addingTimeInterval(15), present: true), 15,
        "fifteen seconds present credits fifteen seconds")
    equal(counting.activeSeconds, 15, "and it accumulates")

    var absent = PresenceAccumulator(lastSampleAt: start)
    equal(
        absent.sample(now: start.addingTimeInterval(15), present: false), 0,
        "fifteen seconds away credits nothing")
    equal(
        absent.lastSampleAt, start.addingTimeInterval(15),
        "but the sample time still advances, so the next present tick pays only for itself")
    equal(
        absent.sample(now: start.addingTimeInterval(30), present: true), 15,
        "the tick after an absence credits its own interval, not the absence too")

    // The Mac slept. The timer did not fire, and the HID idle counter did not
    // advance either, so this arrives looking like an hour of solid presence.
    var slept = PresenceAccumulator(lastSampleAt: start)
    equal(
        slept.sample(now: start.addingTimeInterval(3600), present: true),
        PresenceAccumulator.maxCreditPerSample,
        "an hour-long gap credits the per-sample cap, not the hour")

    var stepped = PresenceAccumulator(lastSampleAt: start)
    equal(
        stepped.sample(now: start.addingTimeInterval(-60), present: true), 0,
        "a clock stepped backwards credits nothing rather than something negative")

    var rewound = PresenceAccumulator(activeSeconds: 600, lastSampleAt: start)
    rewound.rewind(by: 180)
    equal(rewound.activeSeconds, 420, "rewinding gives back exactly what it is handed")
    rewound.rewind(by: 1000)
    equal(rewound.activeSeconds, 0, "rewinding past zero floors at zero, never negative")

    print("\n-- presence over a real window --")

    // The requirement, stated verbatim: a 6:00-9:00 window sat down to at 7:12
    // records 1h48m, not 3h. Sampled every fifteen seconds, as the app does.
    let windowStart = Date(timeIntervalSince1970: 1_785_000_000)
    let satDownAfter: TimeInterval = 72 * 60  // 07:12
    var window = PresenceAccumulator(lastSampleAt: windowStart)
    for tick in stride(from: 15.0, through: 180 * 60, by: 15) {
        window.sample(now: windowStart.addingTimeInterval(tick), present: tick > satDownAfter)
    }
    equal(
        window.activeSeconds.rounded(), 6480,
        "sat down at 7:12 in a 6-9 window records 1h48m, not 3h")

    // One accumulator, one tree: a mid-window break shortens the tree rather than
    // splitting the session in two.
    var interrupted = PresenceAccumulator(lastSampleAt: windowStart)
    let breakStart: TimeInterval = 60 * 60, breakEnd: TimeInterval = 100 * 60
    for tick in stride(from: 15.0, through: 180 * 60, by: 15) {
        let away = tick > breakStart && tick <= breakEnd
        interrupted.sample(now: windowStart.addingTimeInterval(tick), present: !away)
    }
    equal(
        interrupted.activeSeconds.rounded(), (180 - 40) * 60,
        "a 40-minute break inside a 3-hour window leaves 2h20m in ONE accumulator")
}
