import Foundation

// MARK: - Row types (decoded from SQLite by StructuredSync; see that file for
// the exact column list each field comes from — kept here so this module has
// no SQLite3 dependency and stays testable with plain values).

public struct StructuredTaskRow {
    public let pk: Int64
    public let entity: Int64          // 7 = Task, 8 = Recurring template (normalised by StructuredSync)
    public let id: Data               // ZID, 16-byte raw UUID
    public let title: String?
    public let startHours: Double?    // ZSTART — fractional hours since local midnight
    public let durationMinutes: Int?  // ZDURATION — minutes
    public let allDay: Bool
    public let completed: Bool
    public let dayIndex: Int?         // ZCD_DAY — days since Unix epoch
    public let colorHex: String?
    public let icon: String?
    public let customIcon: Bool
    public let type: Int64
    public let deleted: Bool
    public let hidden: Bool
    public let inbox: Bool

    public init(pk: Int64, entity: Int64, id: Data, title: String?, startHours: Double?,
                durationMinutes: Int?, allDay: Bool, completed: Bool, dayIndex: Int?,
                colorHex: String?, icon: String?, customIcon: Bool, type: Int64,
                deleted: Bool, hidden: Bool, inbox: Bool) {
        self.pk = pk; self.entity = entity; self.id = id; self.title = title
        self.startHours = startHours; self.durationMinutes = durationMinutes
        self.allDay = allDay; self.completed = completed; self.dayIndex = dayIndex
        self.colorHex = colorHex; self.icon = icon; self.customIcon = customIcon
        self.type = type; self.deleted = deleted; self.hidden = hidden; self.inbox = inbox
    }
}

public struct StructuredRecurringOccurrenceRow {
    public let recurringPK: Int64     // ZCD_RECURRING
    public let dayIndex: Int          // ZCD_DAY
    public let deleted: Bool
    public let detached: Bool
    public let detachedTaskPK: Int64?
    public let completed: Bool        // ZCD_COMPLETION_DATE != nil

    public init(recurringPK: Int64, dayIndex: Int, deleted: Bool, detached: Bool,
                detachedTaskPK: Int64?, completed: Bool) {
        self.recurringPK = recurringPK; self.dayIndex = dayIndex; self.deleted = deleted
        self.detached = detached; self.detachedTaskPK = detachedTaskPK; self.completed = completed
    }
}

public struct StructuredSubtaskRow {
    public let taskPK: Int64          // ZCD_TASK
    public let title: String
    public let completed: Bool        // ZCD_COMPLETION_DATE != nil
    public let deleted: Bool

    public init(taskPK: Int64, title: String, completed: Bool, deleted: Bool) {
        self.taskPK = taskPK; self.title = title; self.completed = completed; self.deleted = deleted
    }
}

/// Only `recurringType == 1` (weekly day-of-week mask, interval in weeks) is
/// verified against real data. `weekdayMask[0]` is Sunday, matching
/// `Calendar.component(.weekday:) - 1`.
public struct StructuredRecurrenceRule {
    public let recurringType: Int64
    public let interval: Int64
    public let weekdayMask: [Bool]    // index 0 = Sunday ... 6 = Saturday
    public let startDay: Int?
    public let endDayNumber: Int?

    public init(recurringType: Int64, interval: Int64, weekdayMask: [Bool],
                startDay: Int?, endDayNumber: Int?) {
        self.recurringType = recurringType; self.interval = interval
        self.weekdayMask = weekdayMask; self.startDay = startDay; self.endDayNumber = endDayNumber
    }
}

// MARK: - Conversions

private let coreDataEpochOffset: TimeInterval = 978307200

public func coreDataDate(_ seconds: Double?) -> Date? {
    guard let seconds else { return nil }
    return Date(timeIntervalSince1970: seconds + coreDataEpochOffset)
}

private let utcCalendar: Calendar = {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "UTC")!
    return cal
}()

public func dateString(forDayIndex day: Int) -> String {
    let date = Date(timeIntervalSince1970: Double(day) * 86400)
    let c = utcCalendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", c.year ?? 1970, c.month ?? 1, c.day ?? 1)
}

/// 0 = Sunday ... 6 = Saturday.
public func weekday(forDayIndex day: Int) -> Int {
    let date = Date(timeIntervalSince1970: Double(day) * 86400)
    return utcCalendar.component(.weekday, from: date) - 1
}

public func uuidString(fromRawBytes data: Data) -> String {
    guard data.count == 16 else {
        return data.map { String(format: "%02x", $0) }.joined()
    }
    let b = [UInt8](data)
    func hex(_ range: Range<Int>) -> String { range.map { String(format: "%02x", b[$0]) }.joined() }
    return "\(hex(0..<4))-\(hex(4..<6))-\(hex(6..<8))-\(hex(8..<10))-\(hex(10..<16))"
}

/// Best-effort SF-Symbol-name to emoji mapping. Unknown or non-custom icons
/// return "" so callers fall through to their own name-based guess — never
/// claim an icon mapping we haven't verified.
private let sfSymbolToEmoji: [String: String] = [
    "book.fill": "📖", "book.closed.fill": "📖",
    "fork.knife": "🍽️",
    "figure.walk": "🏃", "figure.walk.motion": "🏃",
    "custom.github": "💻", "chevron.left.slash.chevron.right": "💻",
    "pills.fill": "💊",
    "sun.max.fill": "☀️",
    "moon.fill": "🌙",
    "leaf.fill": "🌱",
    "banknote.fill": "💰",
    "text.badge.checkmark": "✅",
    "play.rectangle.fill": "▶️",
    "custom.biology": "🧬",
]

public func emoji(forIcon icon: String?, custom: Bool) -> String {
    guard custom, let icon, let mapped = sfSymbolToEmoji[icon] else { return "" }
    return mapped
}

/// Structured stores `ZCD_COLOR` as either a `#RRGGBB` hex string or one of its
/// own named palette entries. A bare name is not a CSS color — it would flow
/// through to the SVG's fill/stroke and render as black — but it is not junk
/// either: Structured's App Intents metadata
/// (`Structured.app/Contents/Resources/Metadata.appintents/extract.actionsdata`,
/// read from 4.5.3) declares what each identifier means to the user. Verified
/// there: day = Pink, dawn = Orange, sunshine = Yellow, nature = Green,
/// night = Blue, forest = Dark Green, twilight = Purple, midnight = Dark Blue,
/// classic = Monochrome, pride = Pride.
///
/// About a sixth of this store's tasks use names rather than hex, so mapping
/// them all to one fallback swatch loses most of the schedule's color coding.
/// Structured keeps the exact RGB values in compiled code (they are not in the
/// store, in `ZTASKCOLOR` — which is empty — or in `Assets.car`), so these
/// hexes preserve the hue Structured names rather than being byte-identical to
/// its rendering. `pride` is a gradient in Structured; a single stand-in is the
/// best a flat arc can do.
private let structuredNamedColors: [String: String] = [
    "day": "#EE7A8F",       // Pink
    "dawn": "#E8944A",      // Orange
    "sunshine": "#E9C46A",  // Yellow
    "nature": "#7FBF6A",    // Green
    "night": "#5B9BD5",     // Blue
    "forest": "#4E8B5A",    // Dark Green
    "twilight": "#9B7EC8",  // Purple
    "midnight": "#3F5E96",  // Dark Blue
    "classic": "#8A8A94",   // Monochrome
    "pride": "#C86FB0",     // Pride
]

private func isHexColor(_ value: String) -> Bool {
    value.range(of: "^#[0-9A-Fa-f]{6}$", options: .regularExpression) != nil
}

private func resolvedColor(_ colorHex: String?) -> String {
    guard let colorHex else { return "#6F9FC5" }
    if isHexColor(colorHex) { return colorHex }
    return structuredNamedColors[colorHex.lowercased()] ?? "#6F9FC5"
}

// MARK: - Projection

private func taskDict(id: String, name: String, start: Int, duration: Int, color: String,
                      day: Int, emoji: String, done: Bool,
                      subs: [[String: Any]], structuredID: String) -> [String: Any] {
    [
        "id": id, "name": name, "start": start, "duration": duration, "color": color,
        "date": dateString(forDayIndex: day), "weekday": weekday(forDayIndex: day),
        "repeat": "none", "lane": "major", "scheduled": true, "emoji": emoji,
        "done": done, "completions": [], "subs": subs,
        "source": "structured", "readOnly": true,
        "structuredID": structuredID, "structuredDay": day,
    ]
}

/// `nil` means "exclude from the clock" — deleted/hidden/inbox/all-day/wrong-type
/// rows, or rows missing the fields the clock needs.
public func projectStructuredTask(_ row: StructuredTaskRow, subtasks: [StructuredSubtaskRow]) -> [String: Any]? {
    guard row.type == 0, !row.deleted, !row.hidden, !row.inbox, !row.allDay,
          let title = row.title, !title.isEmpty,
          let startHours = row.startHours, let dayIndex = row.dayIndex else { return nil }
    let startMinutes = Int((startHours * 60).rounded())
    guard (0...1439).contains(startMinutes) else { return nil }
    let duration = min(720, max(5, row.durationMinutes ?? 60))
    let subs = subtasks.filter { !$0.deleted }.map { ["title": $0.title, "done": $0.completed] }
    let uuid = uuidString(fromRawBytes: row.id)
    return taskDict(id: "structured:\(uuid)", name: title, start: startMinutes, duration: duration,
                    color: resolvedColor(row.colorHex), day: dayIndex,
                    emoji: emoji(forIcon: row.icon, custom: row.customIcon),
                    done: row.completed, subs: subs, structuredID: uuid)
}

/// Expands one recurring template across `dayRange`, consulting per-day
/// exceptions in `occurrencesByDay` first (cancelled / detached / completed),
/// then falling back to the template's own weekly-mask rule.
public func expandRecurringOccurrences(
    template: StructuredTaskRow,
    rule: StructuredRecurrenceRule,
    occurrencesByDay: [Int: StructuredRecurringOccurrenceRow],
    detachedTasks: [Int64: StructuredTaskRow],
    subtasksByTask: [Int64: [StructuredSubtaskRow]],
    dayRange: ClosedRange<Int>
) -> [[String: Any]] {
    guard rule.recurringType == 1 else { return [] } // only the weekly-mask rule is verified
    guard rule.interval == 1 else { return [] } // only "every week" is verified; every-N-weeks is unverified
    // Same suppression flags projectStructuredTask() applies to ordinary rows.
    // Structured soft-deletes for CloudKit, so deleting or hiding a repeating
    // task only sets these flags on the template — without this guard the
    // template keeps expanding across the whole day range and its occurrences
    // never disappear from the clock.
    guard !template.deleted, !template.hidden, !template.inbox, !template.allDay else { return [] }
    guard let title = template.title, !title.isEmpty,
          let startHours = template.startHours else { return [] }
    let startMinutes = Int((startHours * 60).rounded())
    guard (0...1439).contains(startMinutes) else { return [] }
    let duration = min(720, max(5, template.durationMinutes ?? 60))
    let color = resolvedColor(template.colorHex)
    let templateEmoji = emoji(forIcon: template.icon, custom: template.customIcon)
    let templateUUID = uuidString(fromRawBytes: template.id)

    var results: [[String: Any]] = []
    for day in dayRange {
        if let start = rule.startDay, day < start { continue }
        if let end = rule.endDayNumber, day > end { continue }

        if let occurrence = occurrencesByDay[day] {
            if occurrence.deleted { continue }
            if occurrence.detached, let detachedPK = occurrence.detachedTaskPK,
               let detachedRow = detachedTasks[detachedPK] {
                if let projected = projectStructuredTask(detachedRow, subtasks: subtasksByTask[detachedPK] ?? []) {
                    results.append(projected)
                }
                continue
            }
            results.append(taskDict(id: "structured:\(templateUUID):\(day)", name: title,
                                    start: startMinutes, duration: duration, color: color, day: day,
                                    emoji: templateEmoji, done: occurrence.completed, subs: [],
                                    structuredID: templateUUID))
            continue
        }

        let mask = rule.weekdayMask
        let dow = weekday(forDayIndex: day)
        if dow < mask.count, mask[dow] {
            results.append(taskDict(id: "structured:\(templateUUID):\(day)", name: title,
                                    start: startMinutes, duration: duration, color: color, day: day,
                                    emoji: templateEmoji, done: false, subs: [],
                                    structuredID: templateUUID))
        }
    }
    return results
}
