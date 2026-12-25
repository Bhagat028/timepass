import Foundation

public enum SessionOutcome: String, Codable, Equatable {
    case completed
    /// The user hit stop and confirmed.
    case userStopped = "user_stopped"
    /// The app was not running when the session should have ended.
    case interrupted
}

/// Who started this session. A manually started block always outranks a scheduled
/// one — see `endScheduled(now:)`.
public enum SessionOrigin: String, Codable, Equatable {
    case manual
    case scheduled
}

/// A block in flight.
///
/// The initializer is spelled out because a public struct's memberwise init is
/// internal — the test target is a separate module and could not construct one.
public struct Session: Codable, Equatable {
    public let blockID: UUID
    public let blockName: String
    public let startedAt: Date
    public let endsAt: Date
    public let origin: SessionOrigin
    /// Seconds the user was actually at the Mac. `endsAt - startedAt` is the
    /// window; this is what the tree is grown from. The two are deliberately
    /// different numbers — a three-hour window attended for forty minutes is a
    /// forty-minute tree, and saying so is the whole point.
    public internal(set) var activeSeconds: TimeInterval
    /// Carried on disk so presence survives a relaunch mid-session without the
    /// first sample after launch crediting the entire gap.
    public internal(set) var lastSampleAt: Date?

    public init(blockID: UUID, blockName: String, startedAt: Date, endsAt: Date,
                origin: SessionOrigin = .manual, activeSeconds: TimeInterval = 0,
                lastSampleAt: Date? = nil) {
        self.blockID = blockID
        self.blockName = blockName
        self.startedAt = startedAt
        self.endsAt = endsAt
        self.origin = origin
        self.activeSeconds = activeSeconds
        self.lastSampleAt = lastSampleAt
    }

    private enum CodingKeys: String, CodingKey {
        case blockID, blockName, startedAt, endsAt, origin, activeSeconds, lastSampleAt
    }

    /// Hand-written so an `active.json` from a build that predates these fields
    /// still decodes. It would otherwise fail, `SessionLog.loadActive` would
    /// swallow the error with `try?`, and `recoverOrphanedSession()` would lose the
    /// record without a crash or a log line to show for it.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        blockID = try container.decode(UUID.self, forKey: .blockID)
        blockName = try container.decode(String.self, forKey: .blockName)
        startedAt = try container.decode(Date.self, forKey: .startedAt)
        endsAt = try container.decode(Date.self, forKey: .endsAt)
        origin = try container.decodeIfPresent(SessionOrigin.self, forKey: .origin) ?? .manual
        activeSeconds = try container.decodeIfPresent(TimeInterval.self, forKey: .activeSeconds) ?? 0
        lastSampleAt = try container.decodeIfPresent(Date.self, forKey: .lastSampleAt)
    }
}

/// A finished session, for the log.
public struct SessionRecord: Codable, Equatable {
    public let blockName: String
    public let startedAt: Date
    public let endedAt: Date
    public let outcome: SessionOutcome
    public let origin: SessionOrigin
    /// What the tree is grown from. See `Session.activeSeconds`.
    public let activeSeconds: TimeInterval

    public init(blockName: String, startedAt: Date, endedAt: Date, outcome: SessionOutcome,
                origin: SessionOrigin = .manual, activeSeconds: TimeInterval = 0) {
        self.blockName = blockName
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.outcome = outcome
        self.origin = origin
        self.activeSeconds = activeSeconds
    }

    private enum CodingKeys: String, CodingKey {
        case blockName, startedAt, endedAt, outcome, origin, activeSeconds
    }

    /// Same back-compatibility contract as `Session`, and it matters more here:
    /// `sessions.json` is the whole forest, and a decode failure would wipe every
    /// tree the user has grown.
    ///
    /// A record written before presence was measured falls back to its wall-clock
    /// length, which is what it meant at the time — those sessions were counted as
    /// attended in full because nothing knew any better.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        blockName = try container.decode(String.self, forKey: .blockName)
        startedAt = try container.decode(Date.self, forKey: .startedAt)
        endedAt = try container.decode(Date.self, forKey: .endedAt)
        outcome = try container.decode(SessionOutcome.self, forKey: .outcome)
        origin = try container.decodeIfPresent(SessionOrigin.self, forKey: .origin) ?? .manual
        activeSeconds = try container.decodeIfPresent(TimeInterval.self, forKey: .activeSeconds)
            ?? endedAt.timeIntervalSince(startedAt)
    }
}

public enum SessionState: Equatable {
    case idle
    case running(Session)
}

public enum SessionError: Error, Equatable {
    case alreadyRunning
}

/// The single source of truth for session timing. Every method takes `now`
/// rather than reading the clock, so sleep, wake, and DST are testable — and so
/// nothing here can drift the way an accumulated tick count would.
public struct SessionEngine {
    public private(set) var state: SessionState
    private var block: Block?

    /// Passing a `.running` state reconstructs an interrupted session for
    /// `recoverOrphan(now:)` and nothing else — `activeBlock` stays nil on such
    /// an engine, so it cannot be used to resume enforcement. Recover, record,
    /// and start fresh.
    public init(state: SessionState = .idle) {
        self.state = state
    }

    /// The block backing the running session — but only for an engine that was
    /// started with `start(_:now:)`. An engine reconstructed from disk via
    /// `init(state:)` reports `nil` here even while `state` is `.running`,
    /// because a persisted `Session` carries only the block's id and name.
    /// Read `state` to ask whether a session is running; read this only to ask
    /// what its rules are.
    public var activeBlock: Block? { block }

    /// The manual path: ends `durationMinutes` from now.
    @discardableResult
    public mutating func start(_ block: Block, now: Date) throws -> Session {
        try start(block, now: now,
                  endsAt: now.addingTimeInterval(TimeInterval(block.durationMinutes) * 60),
                  origin: .manual)
    }

    /// The scheduled path, where the end is a clock boundary rather than a length.
    ///
    /// A real overload rather than a computed `durationMinutes`: rounding a window
    /// boundary into whole minutes is wrong by up to fifty-nine seconds, and wrong
    /// in a way nothing would ever surface.
    @discardableResult
    public mutating func start(_ block: Block, now: Date, endsAt: Date,
                               origin: SessionOrigin) throws -> Session {
        guard case .idle = state else { throw SessionError.alreadyRunning }
        let session = Session(blockID: block.id, blockName: block.name,
                              startedAt: now, endsAt: endsAt, origin: origin,
                              activeSeconds: 0, lastSampleAt: now)
        state = .running(session)
        self.block = block
        return session
    }

    /// Seconds left, or nil when nothing is running. Never negative.
    public func remaining(now: Date) -> TimeInterval? {
        guard case .running(let s) = state else { return nil }
        return max(0, s.endsAt.timeIntervalSince(now))
    }

    /// Folds one presence observation into the running session. No-op when idle.
    /// Returns the seconds credited.
    @discardableResult
    public mutating func samplePresence(now: Date, present: Bool) -> TimeInterval {
        guard case .running(var s) = state else { return 0 }
        var meter = PresenceAccumulator(activeSeconds: s.activeSeconds, lastSampleAt: s.lastSampleAt)
        let credited = meter.sample(now: now, present: present)
        s.activeSeconds = meter.activeSeconds
        s.lastSampleAt = meter.lastSampleAt
        state = .running(s)
        return credited
    }

    /// Hands back focus credited to a stretch that turned out to be idle. See
    /// `PresenceAccumulator.rewind(by:)`.
    public mutating func rewindPresence(by seconds: TimeInterval) {
        guard case .running(var s) = state else { return }
        s.activeSeconds = max(0, s.activeSeconds - max(0, seconds))
        state = .running(s)
    }

    /// Completes the session if its end time has passed. Safe to call at any
    /// interval — a session that expired while the Mac slept completes on the
    /// next call, because the decision is a date comparison, not a countdown.
    ///
    /// For a scheduled session this is also how a window closes cleanly: `endsAt`
    /// *is* the window's boundary, so the record's `endedAt` lands exactly on it
    /// with no fifteen-second smear from the tick interval.
    public mutating func tick(now: Date) -> SessionRecord? {
        guard case .running(let s) = state, now >= s.endsAt else { return nil }
        state = .idle
        block = nil
        return record(s, endedAt: s.endsAt, outcome: .completed)
    }

    /// The user bailed out. Costs a tree.
    public mutating func stop(now: Date) -> SessionRecord? {
        guard case .running(let s) = state else { return nil }
        state = .idle
        block = nil
        return record(s, endedAt: now, outcome: .userStopped)
    }

    /// Ends a scheduled session because the schedule changed underneath it — not
    /// because the user gave up, so it costs nothing.
    ///
    /// Returns nil for a manual session, and leaves it running. Precedence is
    /// enforced here, in the core where it can be tested, rather than resting
    /// entirely on the caller remembering to check.
    public mutating func endScheduled(now: Date) -> SessionRecord? {
        guard case .running(let s) = state, s.origin == .scheduled else { return nil }
        state = .idle
        block = nil
        return record(s, endedAt: now, outcome: .completed)
    }

    /// A session found on disk at launch that the app was not running to finish.
    /// Recorded as a failure: quitting is the escape hatch, and it costs a tree.
    /// A reboot is recorded the same way — telling a crash from a deliberate quit
    /// is not worth the complexity, and the strict reading is the useful one.
    public mutating func recoverOrphan(now: Date) -> SessionRecord? {
        guard case .running(let s) = state else { return nil }
        state = .idle
        block = nil
        return record(s, endedAt: min(now, s.endsAt), outcome: .interrupted)
    }

    private func record(_ s: Session, endedAt: Date, outcome: SessionOutcome) -> SessionRecord {
        SessionRecord(blockName: s.blockName, startedAt: s.startedAt, endedAt: endedAt,
                      outcome: outcome, origin: s.origin, activeSeconds: s.activeSeconds)
    }
}
