import Foundation

/// What should be enforced right now. A value, not an effect — deciding and acting
/// are separated so the deciding half can be tested without a Mac.
///
/// Equatability is load-bearing. `reconcile()` compares this tick's decision with
/// the one currently armed and does nothing when they match. If any field here
/// were derived from `now`, every tick would look like a change, the session would
/// restart every fifteen seconds, and each restart would burn a tree. That is why
/// `block` is computed rather than stored, and why `nominalDurationMinutes` comes
/// from the window rather than from the time remaining.
public struct ArmDecision: Equatable {
    /// The contributing rules, in store order. The identity of this stretch.
    public let ruleIDs: [UUID]
    /// The window's boundary in wall-clock time — never `now + duration`. Joining
    /// an 8:00–9:00 window at 8:40 arms twenty minutes, not sixty.
    ///
    /// When several rules are enforcing this is the *earliest* boundary among
    /// them, so a change in composition re-decides at the right instant rather
    /// than whenever the loudest rule happens to end.
    public let endsAt: Date
    public let name: String
    public let mode: BlockMode
    public let sites: [SitePattern]
    public let blockedApps: [String]
    /// True when any contributing rule tracks focus: this stretch opens a session.
    public let tracksFocus: Bool
    /// Stable across the stretch. Written into `Session.blockID`.
    public let syntheticBlockID: UUID
    /// The winning rule's window length. Stable across the stretch by
    /// construction — see the note on Equatable above.
    public let nominalDurationMinutes: Int

    public init(ruleIDs: [UUID], endsAt: Date, name: String, mode: BlockMode,
                sites: [SitePattern], blockedApps: [String], tracksFocus: Bool,
                syntheticBlockID: UUID, nominalDurationMinutes: Int) {
        self.ruleIDs = ruleIDs
        self.endsAt = endsAt
        self.name = name
        self.mode = mode
        self.sites = sites
        self.blockedApps = blockedApps
        self.tracksFocus = tracksFocus
        self.syntheticBlockID = syntheticBlockID
        self.nominalDurationMinutes = nominalDurationMinutes
    }

    /// A `Block` the existing watchers accept unchanged. `BrowserWatchers.arm` and
    /// `AppWatcher.arm` read mode, sites, blockedApps, and name, and never consult
    /// `durationMinutes` — the session's end comes from `endsAt`.
    public var block: Block {
        Block(id: syntheticBlockID, name: name, durationMinutes: nominalDurationMinutes,
              mode: mode, sites: sites, blockedApps: blockedApps)
    }
}

public enum ScheduleArmer {
    /// Nil when nothing is enforcing.
    ///
    /// `calendar` is injected so tests can pin a timezone; the app passes
    /// `Calendar.current`.
    public static func decide(rules: [SiteRule], now: Date,
                              calendar: Calendar = .current) -> ArmDecision? {
        let point = ClockPoint.at(now, calendar: calendar)
        let enforcing = rules.filter { $0.isEnforcing(at: now, calendar: calendar) }
        guard !enforcing.isEmpty else { return nil }
        guard let endsAt = boundary(of: enforcing, from: point, now: now, calendar: calendar)
        else { return nil }

        let mode: BlockMode
        let sites: [SitePattern]
        let name: String
        let anchor: SiteRule

        if let winner = enforcing.first(where: { $0.mode == .allow }) {
            // At most one allow-list can win, and it is the first one in store
            // order. Two simultaneous allow-lists have no defensible reading:
            // intersecting "arxiv only" with "docs only" shuts the entire web,
            // and unioning them makes both weaker than either rule asked for.
            // It is a configuration mistake; decide predictably and move on.
            //
            // The deny rules' sites are dropped because an allow-list already
            // blocks everything they name. Their apps are NOT dropped — see below.
            mode = .allow
            sites = winner.patterns
            name = winner.name
            anchor = winner
        } else {
            mode = .deny
            sites = dedupe(enforcing.flatMap(\.patterns))
            name = enforcing.map(\.name).joined(separator: " + ")
            anchor = enforcing[0]
        }

        return ArmDecision(
            ruleIDs: enforcing.map(\.id),
            endsAt: endsAt,
            name: name,
            mode: mode,
            sites: sites,
            // Always the union, whichever mode won. `appVerdict` ignores `mode`
            // entirely — apps are a deny-list in both — so dropping these
            // alongside the deny sites would silently unblock Slack.
            blockedApps: Array(Set(enforcing.flatMap(\.blockedApps))).sorted(),
            tracksFocus: enforcing.contains(where: \.tracksFocus),
            syntheticBlockID: anchor.id,
            nominalDurationMinutes: anchor.window.lengthMinutes)
    }

    /// The next instant at which any enforcing rule changes state.
    ///
    /// Resolved through `Calendar` rather than `now + minutes * 60`, because
    /// adding seconds across a daylight-saving transition lands an hour off twice
    /// a year and does so invisibly.
    private static func boundary(of rules: [SiteRule], from point: ClockPoint,
                                 now: Date, calendar: Calendar) -> Date? {
        let offsets = rules.compactMap { $0.window.minutesUntilChange(from: point) }
        guard let soonest = offsets.min() else {
            // Every enforcing rule is always-on. Nothing will ever change, so pick
            // a far horizon and let reconcile hold the decision steady by equality.
            return calendar.date(byAdding: .day, value: 1, to: now)
        }
        let total = point.minuteOfDay + soonest
        let target = ClockPoint(minuteOfDay: total % 1440, weekday: point.weekday + (total / 1440))
        let components = DateComponents(hour: target.minuteOfDay / 60,
                                        minute: target.minuteOfDay % 60,
                                        weekday: target.weekday + 1)
        // minutesUntilChange starts its scan at +1, so this can never resolve to
        // `now` itself and the session can never be handed a zero-length window.
        return calendar.nextDate(after: now, matching: components, matchingPolicy: .nextTime)
    }

    /// Order-preserving, unlike a Set round-trip — the first rule's sites should
    /// stay first so the encoded decision is stable and readable.
    private static func dedupe(_ patterns: [SitePattern]) -> [SitePattern] {
        var seen: [SitePattern] = []
        for pattern in patterns where !seen.contains(pattern) { seen.append(pattern) }
        return seen
    }
}
