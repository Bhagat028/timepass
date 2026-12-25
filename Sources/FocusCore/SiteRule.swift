import Foundation

/// Which side of its window a rule is armed on.
///
/// Two switches, four meanings, and no third concept to explain: `mode` is the
/// polarity on *what* (allow-list or block-list), this is the polarity on *when*.
///
///     inside  + allow → "6–9am, nothing loads but arxiv.org"
///     outside + deny  → "social media blocked except 8–9pm"
///     inside  + deny  → "block x.com during work hours"
///     outside + allow → a hole in an all-day allow-list
///
/// This inverts the hours only. `days` still says which days the rule exists at
/// all, so an `outside` rule on Mon–Fri is not armed on Saturday.
public enum RuleActivation: String, Codable, Equatable {
    case insideWindow = "inside"
    case outsideWindow = "outside"
}

/// A weekday and a minute of the day. Window logic never touches a `Date`, which
/// is what keeps it testable without pinning a timezone in every assertion.
public struct ClockPoint: Equatable {
    /// 0...1439
    public let minuteOfDay: Int
    /// 0 = Sunday, matching JavaScript's `Date.getDay()` and this package's own
    /// `weekday(forDayIndex:)`.
    public let weekday: Int

    public init(minuteOfDay: Int, weekday: Int) {
        self.minuteOfDay = min(1439, max(0, minuteOfDay))
        self.weekday = ((weekday % 7) + 7) % 7
    }

    /// The one place the 1-based/0-based weekday conversion happens.
    /// `Calendar.component(.weekday:)` counts Sunday as 1; everything else in this
    /// project counts it as 0. Get this wrong anywhere and every rule silently
    /// shifts by a day, so it lives here and nowhere else.
    public static func at(_ date: Date, calendar: Calendar = .current) -> ClockPoint {
        let parts = calendar.dateComponents([.weekday, .hour, .minute], from: date)
        return ClockPoint(minuteOfDay: (parts.hour ?? 0) * 60 + (parts.minute ?? 0),
                          weekday: (parts.weekday ?? 1) - 1)
    }
}

/// A weekly recurring stretch of clock time. Minutes from local midnight, the
/// same idiom already used for `dayStartMin`/`dayEndMin` and for a planner task's
/// `start`.
public struct RuleWindow: Codable, Equatable {
    /// 0...1439
    public let startMin: Int
    /// 1...1440. `endMin <= startMin` crosses midnight, and the window belongs to
    /// the day it *starts* — "Mon 22:00–02:00" runs into Tuesday morning.
    public let endMin: Int
    /// 0 = Sunday ... 6 = Saturday. Deduped and sorted on init so the JSON file is
    /// byte-stable across saves. Empty means the rule never fires.
    public let days: [Int]

    public init(startMin: Int, endMin: Int, days: [Int]) {
        self.startMin = min(1439, max(0, startMin))
        self.endMin = min(1440, max(0, endMin))
        self.days = Set(days.filter { (0...6).contains($0) }).sorted()
    }

    private enum CodingKeys: String, CodingKey { case startMin, endMin, days }

    /// Routed through the memberwise init rather than synthesised, so a
    /// hand-written file gets the same clamping and sorting as a saved one — and
    /// so `days` is stable on disk however it was first written. An absent `days`
    /// means every day: a window with no days is silently dead, which is never
    /// what someone hand-writing a rule meant.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(startMin: try container.decode(Int.self, forKey: .startMin),
                  endMin: try container.decode(Int.self, forKey: .endMin),
                  days: try container.decodeIfPresent([Int].self, forKey: .days) ?? Array(0...6))
    }

    /// 1...1440. A window that crosses midnight measures the wrapped span.
    public var lengthMinutes: Int {
        startMin < endMin ? endMin - startMin : (1440 - startMin) + endMin
    }

    /// Half-open, `[startMin, endMin)`. Back-to-back windows — 6–9 and 9–12 — must
    /// not both claim minute 540, or a boundary would arm two rules at once.
    public func isActive(at point: ClockPoint) -> Bool {
        // A zero-length window would otherwise fall to the crossing branch below
        // and evaluate to `m >= s || m < s`, which is always true. "Never" is the
        // only defensible reading of a window with no length.
        guard startMin != endMin, !days.isEmpty else { return false }

        if startMin < endMin {
            return days.contains(point.weekday)
                && point.minuteOfDay >= startMin
                && point.minuteOfDay < endMin
        }
        // Tonight's leg, plus yesterday's leg spilling past midnight into today.
        // Note "10pm to midnight" spelled as endMin: 0 degenerates correctly — the
        // second leg becomes `m < 0`, which is never true.
        return (days.contains(point.weekday) && point.minuteOfDay >= startMin)
            || (days.contains((point.weekday + 6) % 7) && point.minuteOfDay < endMin)
    }

    /// Whether the rule exists at all on this weekday — a different question from
    /// whether the clock is inside the window right now.
    ///
    /// This is what keeps `days` from being inverted along with the hours. An
    /// outside-activated rule is armed on the complement of its window, and
    /// without this a "block social except 8–9pm, Mon–Fri" rule would enforce
    /// *around the clock* at the weekend — stricter on Saturday than on a
    /// workday, which is nobody's idea of "Mon–Fri".
    public func coversDay(_ weekday: Int) -> Bool {
        guard !days.isEmpty, startMin != endMin else { return false }
        let day = ((weekday % 7) + 7) % 7
        if days.contains(day) { return true }
        // A midnight-crossing window also occupies the small hours of the day
        // after each of its days, so that day is in scope too.
        return startMin > endMin && days.contains((day + 6) % 7)
    }

    /// Minutes until `isActive(at:)` would flip, or nil when it never does within a
    /// week — an always-on window, or one with no days.
    ///
    /// A brute-force scan of the week, deliberately. Closed-form boundary
    /// arithmetic across midnight crossing, day masks, and the outside-window
    /// inversion is exactly where this kind of bug hides, and 10,080 boolean
    /// evaluations per rule every fifteen seconds costs nothing measurable. Please
    /// do not "optimize" this.
    public func minutesUntilChange(from point: ClockPoint) -> Int? {
        let start = isActive(at: point)
        for offset in 1...(7 * 1440) {
            let total = point.minuteOfDay + offset
            let candidate = ClockPoint(minuteOfDay: total % 1440,
                                       weekday: point.weekday + (total / 1440))
            if isActive(at: candidate) != start { return offset }
        }
        return nil
    }
}

/// A named set of sites, bound to a stretch of the week.
///
/// Unlike `Block`, there is no duration — the window supplies it. A rule joined
/// part-way through arms until the window's end, not for its full length.
public struct SiteRule: Codable, Equatable, Identifiable {
    public let id: UUID
    public var name: String
    public var enabled: Bool
    public var window: RuleWindow
    public var activation: RuleActivation
    public var mode: BlockMode
    /// Raw, as the user typed them. Parsed at the point of use so there is exactly
    /// one parser in the system and the editor can always show back what was
    /// written — a round-trip through SitePattern would lose it.
    public var sites: [String]
    /// Always a deny-list, in both modes. See `appVerdict`.
    public var blockedApps: [String]
    /// True for a window you sit down to do: it opens a session, writes a record,
    /// and grows a tree. False for an ambient guardrail — "social media, always" —
    /// which enforces but is not an achievement.
    ///
    /// This is load-bearing, not decoration. An `outside`-activated rule is armed
    /// roughly twenty-three hours a day; without this flag it would log a day-long
    /// "completed" session every day and make the whole log meaningless.
    public var tracksFocus: Bool
    /// A date like "2026-12-24" for a rule that is for that day alone, such as the block
    /// that comes with one planned task. Nil means every week. The hours must lie within
    /// the day: the part of a window past midnight is another date, and stays off.
    public var onlyOn: String?

    public init(id: UUID = UUID(), name: String, enabled: Bool = true,
                window: RuleWindow, activation: RuleActivation = .insideWindow,
                mode: BlockMode, sites: [String],
                blockedApps: [String] = [], tracksFocus: Bool? = nil,
                onlyOn: String? = nil) {
        self.id = id
        self.name = name
        self.enabled = enabled
        self.window = window
        self.activation = activation
        self.mode = mode
        self.sites = sites
        self.blockedApps = blockedApps
        self.tracksFocus = tracksFocus ?? (activation == .insideWindow)
        self.onlyOn = onlyOn
    }

    /// The patterns this rule can actually enforce. Anything unparseable is
    /// dropped here rather than at the edit boundary, so a hand-written file with
    /// one bad line still works for its other lines.
    public var patterns: [SitePattern] { sites.compactMap(SitePattern.parse) }

    public func isEnforcing(at point: ClockPoint) -> Bool {
        guard enabled, window.coversDay(point.weekday) else { return false }
        let inside = window.isActive(at: point)
        return activation == .insideWindow ? inside : !inside
    }

    /// The hours of `point`, on the date the rule is for.
    public func isEnforcing(at now: Date, calendar: Calendar = .current) -> Bool {
        (onlyOn == nil || onlyOn == ActivityTracker.dayKey(now, calendar: calendar))
            && isEnforcing(at: ClockPoint.at(now, calendar: calendar))
    }

    // MARK: - Codable

    // Spelled out rather than synthesised. This file is hand-authored from day
    // one, and a rule missing one key must not take the whole list down with it.
    private enum CodingKeys: String, CodingKey {
        case id, name, enabled, window, activation, mode, sites, blockedApps, tracksFocus, onlyOn
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? "Rule"
        enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        window = try container.decode(RuleWindow.self, forKey: .window)
        activation = try container.decodeIfPresent(RuleActivation.self, forKey: .activation)
            ?? .insideWindow
        mode = try container.decode(BlockMode.self, forKey: .mode)
        sites = try container.decodeIfPresent([String].self, forKey: .sites) ?? []
        blockedApps = try container.decodeIfPresent([String].self, forKey: .blockedApps) ?? []
        // Omitted means "the obvious thing for this shape of rule": a window you
        // enter is work, a guardrail you live inside is not.
        tracksFocus = try container.decodeIfPresent(Bool.self, forKey: .tracksFocus)
            ?? (activation == .insideWindow)
        onlyOn = try container.decodeIfPresent(String.self, forKey: .onlyOn)
    }
}
