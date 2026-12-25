import Foundation
import FocusCore

// MARK: - Fixtures

private func uuidBytes(_ byte: UInt8) -> Data {
    Data(repeating: byte, count: 16)
}

private func makeTask(
    pk: Int64 = 1,
    entity: Int64 = 7,
    id: Data = uuidBytes(0xAB),
    title: String? = "Write report",
    startHours: Double? = 9.0,
    durationMinutes: Int? = 30,
    allDay: Bool = false,
    completed: Bool = false,
    dayIndex: Int? = 20668,
    colorHex: String? = "#FF0000",
    icon: String? = nil,
    customIcon: Bool = false,
    type: Int64 = 0,
    deleted: Bool = false,
    hidden: Bool = false,
    inbox: Bool = false
) -> StructuredTaskRow {
    StructuredTaskRow(pk: pk, entity: entity, id: id, title: title, startHours: startHours,
                      durationMinutes: durationMinutes, allDay: allDay, completed: completed,
                      dayIndex: dayIndex, colorHex: colorHex, icon: icon, customIcon: customIcon,
                      type: type, deleted: deleted, hidden: hidden, inbox: inbox)
}

// MARK: - Dict field extractors ([String: Any] isn't Equatable)

private func str(_ d: [String: Any], _ key: String) -> String? { d[key] as? String }
private func int(_ d: [String: Any], _ key: String) -> Int? { d[key] as? Int }
private func bool(_ d: [String: Any], _ key: String) -> Bool? { d[key] as? Bool }
private func subsOf(_ d: [String: Any]) -> [[String: Any]] { (d["subs"] as? [[String: Any]]) ?? [] }

func runStructuredMappingTests() {
    print("\n-- coreDataDate / uuidString --")

    equal(coreDataDate(nil), nil, "coreDataDate(nil) is nil")
    // Core Data's reference date (seconds == 0) is 2001-01-01 00:00:00 UTC,
    // i.e. 978307200 seconds after the Unix epoch — verified with
    // `date -u -r 978307200` -> "2001-01-01 00:00:00 UTC".
    equal(coreDataDate(0)!.timeIntervalSince1970, 978307200.0, "coreDataDate(0) lands on the Core Data reference date")
    equal(coreDataDate(100)!.timeIntervalSince1970, 978307300.0, "coreDataDate offsets by the given seconds")

    equal(uuidString(fromRawBytes: Data([0x12, 0x34, 0x56, 0x78, 0x9a, 0xbc, 0xde, 0xf0,
                                          0x12, 0x34, 0x56, 0x78, 0x9a, 0xbc, 0xde, 0xf0])),
          "12345678-9abc-def0-1234-56789abcdef0", "16-byte data formats as a canonical UUID string")
    equal(uuidString(fromRawBytes: Data([0xab, 0xcd])), "abcd", "non-16-byte data falls back to plain hex")

    print("\n-- dateString(forDayIndex:) / weekday(forDayIndex:) --")

    // Fixture verified against the real tool, not hand-derived:
    //   date -u -r $(( 20668 * 86400 )) "+%w %a %Y-%m-%d"  ->  "1 Mon 2026-08-03"
    equal(dateString(forDayIndex: 20668), "2026-08-03", "day 20668 is 2026-08-03 (verified with date -u -r)")
    equal(weekday(forDayIndex: 20668), 1, "day 20668 is a Monday (weekday 1)")
    // date -u -r 0 -> "Thu Jan 01 1970"
    equal(dateString(forDayIndex: 0), "1970-01-01", "day 0 is the Unix epoch date")
    equal(weekday(forDayIndex: 0), 4, "1970-01-01 is a Thursday (weekday 4)")

    print("\n-- ZSTART hours -> minutes conversion --")

    equal(int(projectStructuredTask(makeTask(startHours: 22.5), subtasks: [])!, "start"), 1350,
          "22.5 hours -> 1350 minutes")
    equal(int(projectStructuredTask(makeTask(startHours: 21.25), subtasks: [])!, "start"), 1275,
          "21.25 hours -> 1275 minutes")
    equal(projectStructuredTask(makeTask(startHours: 24.0), subtasks: []) == nil, true,
          "24.0 hours (1440 minutes) is out of the 0...1439 range -> excluded")
    equal(projectStructuredTask(makeTask(startHours: -0.5), subtasks: []) == nil, true,
          "negative hours -> excluded")

    print("\n-- projectStructuredTask exclusion guards --")

    equal(projectStructuredTask(makeTask(type: 1), subtasks: []) == nil, true, "type != 0 excluded")
    equal(projectStructuredTask(makeTask(deleted: true), subtasks: []) == nil, true, "deleted excluded")
    equal(projectStructuredTask(makeTask(hidden: true), subtasks: []) == nil, true, "hidden excluded")
    equal(projectStructuredTask(makeTask(inbox: true), subtasks: []) == nil, true, "inbox excluded")
    equal(projectStructuredTask(makeTask(allDay: true), subtasks: []) == nil, true, "allDay excluded")
    equal(projectStructuredTask(makeTask(title: nil), subtasks: []) == nil, true, "missing title excluded")
    equal(projectStructuredTask(makeTask(title: ""), subtasks: []) == nil, true, "empty title excluded")
    equal(projectStructuredTask(makeTask(startHours: nil), subtasks: []) == nil, true, "missing startHours excluded")
    equal(projectStructuredTask(makeTask(dayIndex: nil), subtasks: []) == nil, true, "missing dayIndex excluded")

    // Sanity: the same fixture with none of the exclusions set does project.
    equal(projectStructuredTask(makeTask(), subtasks: []) != nil, true, "a clean row does project")

    print("\n-- projectStructuredTask duration clamp / color passthrough --")

    equal(int(projectStructuredTask(makeTask(durationMinutes: 2), subtasks: [])!, "duration"), 5,
          "duration below 5 clamps up to 5")
    equal(int(projectStructuredTask(makeTask(durationMinutes: 1000), subtasks: [])!, "duration"), 720,
          "duration above 720 clamps down to 720")
    equal(int(projectStructuredTask(makeTask(durationMinutes: nil), subtasks: [])!, "duration"), 60,
          "missing duration defaults to 60")
    equal(int(projectStructuredTask(makeTask(durationMinutes: 45), subtasks: [])!, "duration"), 45,
          "an in-range duration passes through unchanged")

    equal(str(projectStructuredTask(makeTask(colorHex: "#123ABC"), subtasks: [])!, "color"), "#123ABC",
          "ZCD_COLOR carries through unchanged")
    equal(str(projectStructuredTask(makeTask(colorHex: nil), subtasks: [])!, "color"), "#6F9FC5",
          "missing color falls back to the default swatch")

    // Structured stores named palette entries instead of hex for a sizeable
    // share of tasks. A bare name must never reach the returned dict's "color"
    // field (it would render as an invalid SVG fill/stroke, i.e. black), but it
    // must keep its hue rather than collapsing to one fallback swatch — the
    // names map to the colors Structured's own App Intents metadata declares.
    // Every name below was observed in the live store.
    let namedHues: [(String, String)] = [
        ("day", "#EE7A8F"), ("dawn", "#E8944A"), ("sunshine", "#E9C46A"),
        ("nature", "#7FBF6A"), ("night", "#5B9BD5"), ("forest", "#4E8B5A"),
        ("twilight", "#9B7EC8"), ("midnight", "#3F5E96"), ("classic", "#8A8A94"),
    ]
    for (name, hex) in namedHues {
        equal(str(projectStructuredTask(makeTask(colorHex: name), subtasks: [])!, "color"), hex,
              "the named color \"\(name)\" resolves to its own hue \(hex)")
    }
    equal(Set(namedHues.map(\.1)).count, namedHues.count,
          "each named color resolves to a distinct hue, so the palette stays readable")
    equal(str(projectStructuredTask(makeTask(colorHex: "NIGHT"), subtasks: [])!, "color"), "#5B9BD5",
          "named color lookup is case-insensitive")
    equal(str(projectStructuredTask(makeTask(colorHex: "unheard-of"), subtasks: [])!, "color"), "#6F9FC5",
          "an unrecognised non-hex value still falls back to the default swatch")
    equal(str(projectStructuredTask(makeTask(colorHex: "#9fe1e7"), subtasks: [])!, "color"), "#9fe1e7",
          "a real hex value observed in the live database still passes through unchanged")

    print("\n-- projectStructuredTask subtasks --")

    let subtasks = [
        StructuredSubtaskRow(taskPK: 1, title: "Draft outline", completed: true, deleted: false),
        StructuredSubtaskRow(taskPK: 1, title: "Gone", completed: false, deleted: true),
        StructuredSubtaskRow(taskPK: 1, title: "Get feedback", completed: false, deleted: false),
    ]
    let subs = subsOf(projectStructuredTask(makeTask(), subtasks: subtasks)!)
    equal(subs.count, 2, "deleted subtasks are filtered out")
    equal(subs.map { $0["title"] as? String }, ["Draft outline", "Get feedback"], "remaining subtasks keep their order")
    equal(subs.map { $0["done"] as? Bool }, [true, false], "subtask completion carries through")

    print("\n-- emoji(forIcon:custom:) --")

    equal(emoji(forIcon: "calendar", custom: false), "", "custom == false always yields the empty sentinel")
    equal(emoji(forIcon: "book.fill", custom: false), "", "even a known icon name yields \"\" when custom is false")
    equal(emoji(forIcon: "not.a.real.icon", custom: true), "", "unrecognized custom icon yields \"\"")
    equal(emoji(forIcon: "book.fill", custom: true), "📖", "a known custom icon maps to its emoji")
    equal(emoji(forIcon: nil, custom: true), "", "nil icon name yields \"\"")

    print("\n-- expandRecurringOccurrences --")

    // Sun .. Sat mask: Mon/Wed/Fri only.
    let mwfMask: [Bool] = [false, true, false, true, false, true, false]
    let template = makeTask(pk: 10, entity: 8, id: uuidBytes(0xCD), title: "Standup",
                            startHours: 9.5, durationMinutes: 30, allDay: false, completed: false,
                            dayIndex: nil, colorHex: "#00AA00", icon: nil, customIcon: false, type: 0)
    let templateUUID = uuidString(fromRawBytes: uuidBytes(0xCD))
    let rule = StructuredRecurrenceRule(recurringType: 1, interval: 1, weekdayMask: mwfMask,
                                        startDay: nil, endDayNumber: nil)

    // Two-week range starting on the Monday 20668. Mon/Wed/Fri hits verified
    // with `date -u -r $(( d * 86400 )) +%w` for each day in range:
    //   20668 Mon, 20670 Wed, 20672 Fri, 20675 Mon, 20677 Wed, 20679 Fri.
    let twoWeeks = expandRecurringOccurrences(template: template, rule: rule, occurrencesByDay: [:],
                                              detachedTasks: [:], subtasksByTask: [:],
                                              dayRange: 20668...20681)
    equal(twoWeeks.map { int($0, "structuredDay") }, [20668, 20670, 20672, 20675, 20677, 20679],
          "Mon/Wed/Fri mask over 2 weeks produces exactly the expected day hits")
    equal(twoWeeks.map { str($0, "name") }, Array(repeating: "Standup", count: 6),
          "each hit carries the template's title")
    equal(twoWeeks.map { int($0, "start") }, Array(repeating: 570, count: 6),
          "each hit carries the template's start time (9.5h -> 570 minutes)")
    equal(str(twoWeeks[0], "id"), "structured:\(templateUUID):20668",
          "occurrence id is the template UUID plus the day index")
    equal(str(twoWeeks[0], "structuredID"), templateUUID, "structuredID is the template's own UUID")

    // Named palette colors must resolve on the template path too, not just in
    // projectStructuredTask — every recurring task in the live store uses one.
    let themeColorTemplate = makeTask(pk: 11, entity: 8, id: uuidBytes(0xDD), title: "Evening walk",
                                      startHours: 18.0, durationMinutes: 30, dayIndex: nil,
                                      colorHex: "twilight")
    let themeColorResult = expandRecurringOccurrences(template: themeColorTemplate, rule: rule,
                                                      occurrencesByDay: [:], detachedTasks: [:],
                                                      subtasksByTask: [:], dayRange: 20668...20668)
    equal(themeColorResult.count, 1, "the theme-color template still produces one occurrence (day 20668 is a Monday)")
    equal(str(themeColorResult[0], "color"), "#9B7EC8",
          "a named template color (\"twilight\") resolves to Purple, matching the plain-row path")

    // Suppression flags must bite on templates exactly as they do on ordinary
    // rows. Structured soft-deletes for CloudKit, so deleting or hiding a
    // repeating task only flips these flags on the template — the row stays in
    // ZTASK. Without the guard the template kept expanding and its occurrences
    // never left the clock (reproduced against a copy of the live store).
    for (label, suppressed) in [
        ("deleted", makeTask(pk: 12, entity: 8, id: uuidBytes(0xDE), title: "Standup",
                             startHours: 9.5, dayIndex: nil, deleted: true)),
        ("hidden", makeTask(pk: 13, entity: 8, id: uuidBytes(0xDF), title: "Standup",
                            startHours: 9.5, dayIndex: nil, hidden: true)),
        ("inbox", makeTask(pk: 14, entity: 8, id: uuidBytes(0xE0), title: "Standup",
                           startHours: 9.5, dayIndex: nil, inbox: true)),
        ("all-day", makeTask(pk: 15, entity: 8, id: uuidBytes(0xE1), title: "Standup",
                             startHours: 9.5, allDay: true, dayIndex: nil)),
    ] {
        equal(expandRecurringOccurrences(template: suppressed, rule: rule, occurrencesByDay: [:],
                                         detachedTasks: [:], subtasksByTask: [:],
                                         dayRange: 20668...20681).count, 0,
              "a \(label) recurring template expands to no occurrences")
    }

    // Cancelled occurrence: the Wednesday of week 1 is marked deleted.
    let oneWeekRange = 20668...20674
    let cancelledOccurrences: [Int: StructuredRecurringOccurrenceRow] = [
        20670: StructuredRecurringOccurrenceRow(recurringPK: 10, dayIndex: 20670, deleted: true,
                                                detached: false, detachedTaskPK: nil, completed: false),
    ]
    let withCancellation = expandRecurringOccurrences(template: template, rule: rule,
                                                      occurrencesByDay: cancelledOccurrences,
                                                      detachedTasks: [:], subtasksByTask: [:],
                                                      dayRange: oneWeekRange)
    equal(withCancellation.map { int($0, "structuredDay") }, [20668, 20672],
          "a cancelled (deleted) occurrence produces no task that day")

    // Detached occurrence: Friday of week 1 was moved to its own standalone task.
    let detachedTask = makeTask(pk: 55, entity: 7, id: uuidBytes(0xEE), title: "Special Meeting",
                                startHours: 14.0, durationMinutes: 45, dayIndex: 20672,
                                colorHex: "#123456")
    let detachedSubtasks = [StructuredSubtaskRow(taskPK: 55, title: "Prep slides", completed: false, deleted: false)]
    let detachedOccurrences: [Int: StructuredRecurringOccurrenceRow] = [
        20672: StructuredRecurringOccurrenceRow(recurringPK: 10, dayIndex: 20672, deleted: false,
                                                detached: true, detachedTaskPK: 55, completed: false),
    ]
    let withDetachment = expandRecurringOccurrences(template: template, rule: rule,
                                                    occurrencesByDay: detachedOccurrences,
                                                    detachedTasks: [55: detachedTask],
                                                    subtasksByTask: [55: detachedSubtasks],
                                                    dayRange: 20672...20672)
    equal(withDetachment.count, 1, "the detached day still produces exactly one task")
    equal(str(withDetachment[0], "name"), "Special Meeting",
          "a detached occurrence uses the detached task's own title, not the template's")
    equal(int(withDetachment[0], "start"), 840,
          "a detached occurrence uses the detached task's own start time (14.0h), not the template's")
    let detachedUUID = uuidString(fromRawBytes: uuidBytes(0xEE))
    equal(str(withDetachment[0], "structuredID"), detachedUUID,
          "a detached occurrence's structuredID is the detached task's own UUID")
    equal(subsOf(withDetachment[0]).map { $0["title"] as? String }, ["Prep slides"],
          "a detached occurrence carries the detached task's own subtasks")

    // Completed occurrence: Friday of week 2 was checked off without detaching.
    let completedOccurrences: [Int: StructuredRecurringOccurrenceRow] = [
        20679: StructuredRecurringOccurrenceRow(recurringPK: 10, dayIndex: 20679, deleted: false,
                                                detached: false, detachedTaskPK: nil, completed: true),
    ]
    let withCompletion = expandRecurringOccurrences(template: template, rule: rule,
                                                    occurrencesByDay: completedOccurrences,
                                                    detachedTasks: [:], subtasksByTask: [:],
                                                    dayRange: 20679...20679)
    equal(withCompletion.count, 1, "the completed day still produces one task")
    equal(bool(withCompletion[0], "done"), true, "a completed occurrence sets done: true")

    // startDay / endDayNumber bounds.
    let allDaysMask: [Bool] = Array(repeating: true, count: 7)
    let boundedRule = StructuredRecurrenceRule(recurringType: 1, interval: 1, weekdayMask: allDaysMask,
                                               startDay: 20670, endDayNumber: 20677)
    let bounded = expandRecurringOccurrences(template: template, rule: boundedRule, occurrencesByDay: [:],
                                             detachedTasks: [:], subtasksByTask: [:],
                                             dayRange: 20668...20681)
    equal(bounded.map { int($0, "structuredDay") }, Array(20670...20677),
          "startDay/endDayNumber bounds exclude days outside the recurrence's own range")

    // recurringType != 1 is not (yet) a verified rule shape.
    let unknownRule = StructuredRecurrenceRule(recurringType: 2, interval: 1, weekdayMask: mwfMask,
                                               startDay: nil, endDayNumber: nil)
    let unknown = expandRecurringOccurrences(template: template, rule: unknownRule, occurrencesByDay: [:],
                                             detachedTasks: [:], subtasksByTask: [:],
                                             dayRange: 20668...20681)
    equal(unknown.isEmpty, true, "recurringType != 1 returns no occurrences")

    // interval != 1 ("every N weeks") is not (yet) a verified rule shape either.
    let biweeklyRule = StructuredRecurrenceRule(recurringType: 1, interval: 2, weekdayMask: mwfMask,
                                                startDay: nil, endDayNumber: nil)
    let biweekly = expandRecurringOccurrences(template: template, rule: biweeklyRule, occurrencesByDay: [:],
                                              detachedTasks: [:], subtasksByTask: [:],
                                              dayRange: 20668...20681)
    equal(biweekly.isEmpty, true, "interval != 1 returns no occurrences")
}
