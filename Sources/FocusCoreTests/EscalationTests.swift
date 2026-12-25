import FocusCore

func runEscalationTests() {
    print("\n-- escalation --")

    // A 6a–9p window: 360 to 1260, 900 minutes long.
    let s = 360, e = 1260

    equal(escalation(nowMinutes: 360, startMin: s, endMin: e).scale, 1.00, "start of day: base scale")
    equal(escalation(nowMinutes: 360, startMin: s, endMin: e).treatment, .normal, "start of day: normal")

    // 810 = 1:30p, exactly half the window gone, 50% left.
    equal(escalation(nowMinutes: 811, startMin: s, endMin: e).scale, 1.15, "just under half left: +15%")
    equal(escalation(nowMinutes: 1000, startMin: s, endMin: e).treatment, .normal, "25-50% left stays normal")

    // 25% of 900 is 225 minutes, so 1035 onwards is under a quarter left.
    equal(escalation(nowMinutes: 1050, startMin: s, endMin: e).scale, 1.30, "under a quarter left: +30%")
    equal(escalation(nowMinutes: 1050, startMin: s, endMin: e).treatment, .warm, "under a quarter left: warm")

    // 10% of 900 is 90 minutes, so 1170 onwards is under a tenth left.
    equal(escalation(nowMinutes: 1200, startMin: s, endMin: e).scale, 1.40, "under a tenth left: +40%")
    equal(escalation(nowMinutes: 1200, startMin: s, endMin: e).treatment, .urgent, "under a tenth left: urgent")

    // Outside the window
    equal(escalation(nowMinutes: 1300, startMin: s, endMin: e).treatment, .urgent, "after the window: urgent")
    equal(escalation(nowMinutes: 100, startMin: s, endMin: e).scale, 1.00, "before the window: base")

    // Degenerate window must not divide by zero
    equal(escalation(nowMinutes: 500, startMin: 600, endMin: 600).scale, 1.00, "zero-length window is safe")

    // CSS class names the panel will use
    equal(Escalation.Treatment.normal.rawValue, "esc-normal", "normal class name")
    equal(Escalation.Treatment.warm.rawValue, "esc-warm", "warm class name")
    equal(Escalation.Treatment.urgent.rawValue, "esc-urgent", "urgent class name")
}
