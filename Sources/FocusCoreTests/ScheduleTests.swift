import Foundation
import FocusCore

/// A calendar pinned to one zone, so window arithmetic is asserted against fixed
/// wall-clock times rather than against wherever this happens to run.
private func pinnedCalendar(_ zone: String = "America/New_York") -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: zone)!
    return calendar
}

/// 2026-08-03 is a Monday, checked against `date -u -r`.
private func aug2026(
    _ day: Int, _ hour: Int, _ minute: Int,
    _ calendar: Calendar = pinnedCalendar()
) -> Date {
    calendar.date(
        from: DateComponents(
            year: 2026, month: 8, day: day,
            hour: hour, minute: minute))!
}

private func point(_ minuteOfDay: Int, _ weekday: Int) -> ClockPoint {
    ClockPoint(minuteOfDay: minuteOfDay, weekday: weekday)
}

private let MON = 1, TUE = 2, SAT = 6, SUN = 0

func runScheduleTests() {
    print("\n-- rule windows --")

    equal(
        RuleWindow(startMin: 360, endMin: 540, days: [5, 1, 1, 9, -1]).days, [1, 5],
        "days are deduped, sorted, and clamped to 0...6")
    equal(
        RuleWindow(startMin: 360, endMin: 540, days: [1]).lengthMinutes, 180,
        "a same-day window measures its span")
    equal(
        RuleWindow(startMin: 22 * 60, endMin: 2 * 60, days: [1]).lengthMinutes, 240,
        "a midnight-crossing window measures the wrapped span")

    // 6:00-9:00, Mon-Fri.
    let learning = RuleWindow(startMin: 6 * 60, endMin: 9 * 60, days: [1, 2, 3, 4, 5])
    check(!learning.isActive(at: point(5 * 60 + 59, MON)), "05:59 Monday is outside a 6-9 window")
    check(learning.isActive(at: point(6 * 60, MON)), "06:00 Monday is inside")
    check(learning.isActive(at: point(8 * 60 + 59, MON)), "08:59 Monday is inside")
    check(
        !learning.isActive(at: point(9 * 60, MON)),
        "09:00 is OUTSIDE — the window is half-open, so back-to-back windows never overlap")
    check(!learning.isActive(at: point(7 * 60, SAT)), "Saturday is outside a Mon-Fri window")

    let allDay = RuleWindow(startMin: 0, endMin: 1440, days: Array(0...6))
    check(allDay.isActive(at: point(0, MON)), "an all-day window contains minute 0")
    check(allDay.isActive(at: point(1439, MON)), "an all-day window contains minute 1439")

    let zeroLength = RuleWindow(startMin: 540, endMin: 540, days: Array(0...6))
    check(!zeroLength.isActive(at: point(540, MON)), "a zero-length window is never active")
    check(!zeroLength.isActive(at: point(0, MON)), "a zero-length window is not always active either")

    check(
        !RuleWindow(startMin: 360, endMin: 540, days: []).isActive(at: point(400, MON)),
        "a window with no days never fires")

    // 22:00-02:00 on Mondays only. The window belongs to the day it starts.
    let night = RuleWindow(startMin: 22 * 60, endMin: 2 * 60, days: [MON])
    check(!night.isActive(at: point(21 * 60 + 59, MON)), "21:59 Monday is before the night window")
    check(night.isActive(at: point(22 * 60, MON)), "22:00 Monday is inside")
    check(night.isActive(at: point(23 * 60 + 59, MON)), "23:59 Monday is inside")
    check(night.isActive(at: point(30, TUE)), "Tuesday 00:30 is inside — it is Monday's leg")
    check(!night.isActive(at: point(2 * 60, TUE)), "Tuesday 02:00 is past the end")
    check(!night.isActive(at: point(22 * 60, TUE)), "Tuesday 22:00 does not start a second window")

    // Saturday's leg has to wrap around the end of the week into Sunday.
    let weekend = RuleWindow(startMin: 23 * 60, endMin: 60, days: [SAT])
    check(weekend.isActive(at: point(30, SUN)), "Sunday 00:30 is inside Saturday's wrapped leg")

    // Two spellings of "10pm to midnight" must agree.
    let toMidnight = RuleWindow(startMin: 22 * 60, endMin: 1440, days: [MON])
    let pastMidnight = RuleWindow(startMin: 22 * 60, endMin: 0, days: [MON])
    equal(
        toMidnight.isActive(at: point(23 * 60, MON)),
        pastMidnight.isActive(at: point(23 * 60, MON)),
        "1320-1440 and 1320-0 agree at 23:00")
    equal(
        toMidnight.isActive(at: point(30, TUE)),
        pastMidnight.isActive(at: point(30, TUE)),
        "1320-1440 and 1320-0 agree at 00:30 the next day")

    print("\n-- minutes until change --")

    equal(
        learning.minutesUntilChange(from: point(7 * 60 + 12, MON)), 108,
        "inside a 6-9 window at 07:12, the change is 108 minutes away")
    equal(
        learning.minutesUntilChange(from: point(5 * 60, MON)), 60,
        "outside at 05:00 Monday, the window opens in an hour")
    equal(
        learning.minutesUntilChange(from: point(9 * 60, 5)), 4140,
        "Friday 09:00 waits until Monday 06:00")
    equal(
        RuleWindow(startMin: 360, endMin: 540, days: []).minutesUntilChange(from: point(0, MON)),
        nil, "a window with no days never changes")
    equal(
        allDay.minutesUntilChange(from: point(0, MON)), nil,
        "an always-on window never changes")

    print("\n-- rule activation --")

    let inside = SiteRule(
        name: "Learning", window: learning, activation: .insideWindow,
        mode: .allow, sites: ["arxiv.org"])
    check(inside.isEnforcing(at: point(7 * 60, MON)), "an inside rule enforces inside its window")
    check(!inside.isEnforcing(at: point(10 * 60, MON)), "an inside rule is off outside its window")

    let outside = SiteRule(
        name: "Social",
        window: RuleWindow(startMin: 20 * 60, endMin: 21 * 60, days: Array(0...6)),
        activation: .outsideWindow, mode: .deny, sites: ["x.com"])
    check(
        !outside.isEnforcing(at: point(20 * 60 + 30, MON)),
        "an outside rule is OFF inside its window — that is the hour it lets through")
    check(
        outside.isEnforcing(at: point(15 * 60, MON)),
        "an outside rule enforces the rest of the day")

    // `activation` inverts the hours; `days` still gates the rule entirely.
    let weekdayOnly = SiteRule(
        name: "Weekday social",
        window: RuleWindow(startMin: 20 * 60, endMin: 21 * 60, days: [1, 2, 3, 4, 5]),
        activation: .outsideWindow, mode: .deny, sites: ["x.com"])
    check(
        !weekdayOnly.isEnforcing(at: point(15 * 60, SAT)),
        "an outside rule on Mon-Fri does not enforce on Saturday")
    check(
        weekdayOnly.isEnforcing(at: point(15 * 60, MON)),
        "but it does enforce on a weekday outside its window")

    // The day scope is a separate question from the hours, which is the only
    // thing stopping an inverted rule from being STRICTER on its off days.
    let monFri = RuleWindow(startMin: 20 * 60, endMin: 21 * 60, days: [1, 2, 3, 4, 5])
    check(monFri.coversDay(MON), "Monday is in scope for a Mon-Fri window")
    check(!monFri.coversDay(SAT), "Saturday is not")
    check(!night.coversDay(SUN), "a Monday-night window does not reach Sunday")
    check(
        night.coversDay(TUE),
        "but it does reach Tuesday — its small hours are Monday's leg")
    check(
        !RuleWindow(startMin: 540, endMin: 540, days: Array(0...6)).coversDay(MON),
        "a zero-length window covers no day at all")

    var disabled = inside
    disabled.enabled = false
    check(!disabled.isEnforcing(at: point(7 * 60, MON)), "a disabled rule never enforces")

    equal(inside.tracksFocus, true, "an inside rule tracks focus by default")
    equal(
        outside.tracksFocus, false,
        "an outside rule does not — a guardrail armed all day is not an achievement")

    print("\n-- schedule armer --")

    let cal = pinnedCalendar()
    let monday0712 = aug2026(3, 7, 12)

    equal(
        ScheduleArmer.decide(rules: [], now: monday0712, calendar: cal) == nil, true,
        "no rules means nothing is armed")
    equal(
        ScheduleArmer.decide(rules: [disabled], now: monday0712, calendar: cal) == nil, true,
        "a disabled rule inside its window arms nothing")

    guard let learn = ScheduleArmer.decide(rules: [inside], now: monday0712, calendar: cal) else {
        check(false, "a rule inside its window should arm"); return
    }
    equal(learn.mode, .allow, "the allow rule's mode wins")
    equal(learn.sites.map(\.host), ["arxiv.org"], "the allow rule's sites are used")
    equal(learn.name, "Learning", "the decision takes the rule's name")
    equal(learn.tracksFocus, true, "an inside rule opens a session")
    equal(learn.endsAt, aug2026(3, 9, 0), "endsAt is the window's end, not now plus a duration")

    // The trap the whole design is built around.
    let joinedLate = aug2026(3, 8, 40)
    let lateWindow = SiteRule(
        name: "Late", window: RuleWindow(startMin: 8 * 60, endMin: 9 * 60, days: [MON]),
        mode: .allow, sites: ["arxiv.org"])
    if let late = ScheduleArmer.decide(rules: [lateWindow], now: joinedLate, calendar: cal) {
        equal(
            late.endsAt.timeIntervalSince(joinedLate), 20 * 60,
            "joining an 8-9 window at 8:40 arms twenty minutes, not sixty")
    } else {
        check(false, "an 8-9 window should be armed at 8:40")
    }

    // The anti-thrash property. If this fails, reconcile restarts the session
    // every tick and burns a tree each time.
    check(
        ScheduleArmer.decide(rules: [inside], now: monday0712, calendar: cal)
            == ScheduleArmer.decide(rules: [inside], now: monday0712.addingTimeInterval(60), calendar: cal),
        "the decision is stable from one tick to the next")
    check(
        ScheduleArmer.decide(rules: [inside], now: aug2026(3, 8, 59), calendar: cal)
            != ScheduleArmer.decide(rules: [inside], now: aug2026(3, 9, 0), calendar: cal),
        "the decision changes at the window boundary")

    // An outside rule at 15:00 is armed and ends when its let-through hour opens.
    if let social = ScheduleArmer.decide(rules: [outside], now: aug2026(3, 15, 0), calendar: cal) {
        equal(social.mode, .deny, "an outside/deny rule arms as a block-list")
        equal(social.tracksFocus, false, "a guardrail does not open a session")
        equal(social.endsAt, aug2026(3, 20, 0), "it ends when its permitted window opens")
    } else {
        check(false, "an outside rule should be armed at 15:00")
    }
    equal(
        ScheduleArmer.decide(rules: [outside], now: aug2026(3, 20, 30), calendar: cal) == nil, true,
        "inside its permitted hour, the outside rule arms nothing")
    if let after = ScheduleArmer.decide(rules: [outside], now: aug2026(3, 21, 0), calendar: cal) {
        equal(after.endsAt, aug2026(4, 20, 0), "after the hour closes it re-arms until tomorrow")
    } else {
        check(false, "the outside rule should re-arm at 21:00")
    }

    print("\n-- armer composition --")

    // Ordered so the winner is not also first alphabetically: this pins what
    // "first" means.
    let zebra = SiteRule(name: "Zebra", window: learning, mode: .allow, sites: ["zebra.example"])
    let apple = SiteRule(name: "Apple", window: learning, mode: .allow, sites: ["apple.example"])
    if let both = ScheduleArmer.decide(rules: [zebra, apple], now: monday0712, calendar: cal) {
        equal(both.name, "Zebra", "with two allow rules the FIRST IN STORE ORDER wins")
    } else {
        check(false, "two allow rules should still arm something")
    }

    let denyApps = SiteRule(
        name: "Noise", window: learning, mode: .deny,
        sites: ["reddit.com"], blockedApps: ["com.tinyspeck.slackmacgap"])
    let allowApps = SiteRule(
        name: "Learning", window: learning, mode: .allow,
        sites: ["arxiv.org"], blockedApps: ["com.apple.MobileSMS"])
    if let mixed = ScheduleArmer.decide(rules: [allowApps, denyApps], now: monday0712, calendar: cal) {
        equal(mixed.mode, .allow, "an allow rule beats a deny rule")
        equal(
            mixed.sites.map(\.host), ["arxiv.org"],
            "the deny rule's sites are dropped — an allow-list already blocks them")
        equal(
            mixed.blockedApps, ["com.apple.MobileSMS", "com.tinyspeck.slackmacgap"],
            "but its APPS are kept: appVerdict ignores mode, so dropping them would unblock Slack")
    } else {
        check(false, "a mixed pair should arm")
    }

    let denyA = SiteRule(name: "A", window: learning, mode: .deny, sites: ["a.example"])
    let denyB = SiteRule(name: "B", window: learning, mode: .deny, sites: ["b.example", "a.example"])
    if let denies = ScheduleArmer.decide(rules: [denyA, denyB], now: monday0712, calendar: cal) {
        equal(denies.mode, .deny, "two deny rules compose as a deny-list")
        equal(
            denies.sites.map(\.host), ["a.example", "b.example"],
            "their sites union, in order, without duplicates")
        equal(denies.name, "A + B", "the name names both")
    } else {
        check(false, "two deny rules should arm")
    }

    // A ends at 09:00, B at 12:00. The stretch must end at the earlier one, or
    // reconcile cannot notice the composition changing.
    let endsNine = SiteRule(name: "Nine", window: learning, mode: .deny, sites: ["a.example"])
    let endsTwelve = SiteRule(
        name: "Twelve",
        window: RuleWindow(startMin: 6 * 60, endMin: 12 * 60, days: [1, 2, 3, 4, 5]),
        mode: .deny, sites: ["b.example"])
    if let staggered = ScheduleArmer.decide(rules: [endsNine, endsTwelve], now: monday0712, calendar: cal) {
        equal(
            staggered.endsAt, aug2026(3, 9, 0),
            "endsAt is the EARLIEST boundary among enforcing rules")
    } else {
        check(false, "staggered rules should arm")
    }

    let tracking = SiteRule(name: "Work", window: learning, mode: .deny, sites: ["a.example"])
    if let anyTracks = ScheduleArmer.decide(rules: [outside, tracking], now: monday0712, calendar: cal) {
        equal(anyTracks.tracksFocus, true, "a stretch tracks focus if any contributing rule does")
    } else {
        check(false, "a tracking rule should arm")
    }

    // A rule for one date: that Monday, and not the one a week later.
    let once = SiteRule(
        name: "Deep work", window: RuleWindow(startMin: 6 * 60, endMin: 9 * 60, days: [MON]),
        mode: .deny, sites: ["youtube.com"], tracksFocus: false, onlyOn: "2026-08-03")
    if let armed = ScheduleArmer.decide(rules: [once], now: monday0712, calendar: cal) {
        equal(armed.endsAt, aug2026(3, 9, 0), "a rule for one date ends with its window")
    } else {
        check(false, "a rule for one date should arm on that date")
    }
    equal(
        ScheduleArmer.decide(rules: [once], now: aug2026(10, 7, 12), calendar: cal) == nil, true,
        "a week later it arms nothing")

    // Midnight crossing through the armer, not just the window.
    let nightRule = SiteRule(name: "Night", window: night, mode: .deny, sites: ["x.com"])
    if let late = ScheduleArmer.decide(rules: [nightRule], now: aug2026(3, 23, 50), calendar: cal) {
        equal(late.endsAt, aug2026(4, 2, 0), "a midnight-crossing window ends the next morning")
    } else {
        check(false, "a night window should arm at 23:50")
    }

    // 2026-03-08 is the US spring-forward. Adding 180 * 60 seconds to 06:00 lands
    // at 10:00, not 09:00 — which is why the boundary goes through Calendar.
    let dstCal = pinnedCalendar()
    let dstRule = SiteRule(
        name: "DST",
        window: RuleWindow(startMin: 6 * 60, endMin: 9 * 60, days: Array(0...6)),
        mode: .deny, sites: ["x.com"])
    let dstMorning = dstCal.date(
        from: DateComponents(
            year: 2026, month: 3, day: 8,
            hour: 6, minute: 30))!
    if let dst = ScheduleArmer.decide(rules: [dstRule], now: dstMorning, calendar: dstCal) {
        equal(
            dstCal.component(.hour, from: dst.endsAt), 9,
            "across the spring-forward, a 6-9 window still ends at 9 o'clock")
    } else {
        check(false, "the DST rule should arm")
    }
}
