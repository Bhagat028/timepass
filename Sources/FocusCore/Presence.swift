import Foundation

/// Accrues only the time the user was actually at the machine.
///
/// Pure by design: it is handed a verdict and a timestamp and knows nothing about
/// CoreGraphics, screen locks, or how "present" was decided. That lives in
/// PresenceMonitor, on the AppKit side.
public struct PresenceAccumulator: Equatable {
    /// The most a single sample may credit, whatever the gap says.
    ///
    /// This is required, not defensive padding, and for two independent reasons.
    /// A `Timer` does not fire while the Mac is asleep, so a ninety-minute sleep
    /// arrives as one ninety-minute delta on the wake tick. And the HID idle
    /// counter does not advance during sleep either, so on wake it reads near zero
    /// and would cheerfully claim the user was present for all of it.
    ///
    /// Twice the fifteen-second tick, so an ordinary sample is never clipped.
    public static let maxCreditPerSample: TimeInterval = 30

    public private(set) var activeSeconds: TimeInterval
    public private(set) var lastSampleAt: Date?

    public init(activeSeconds: TimeInterval = 0, lastSampleAt: Date? = nil) {
        self.activeSeconds = activeSeconds
        self.lastSampleAt = lastSampleAt
    }

    /// Folds one observation in and returns the seconds credited.
    @discardableResult
    public mutating func sample(now: Date, present: Bool) -> TimeInterval {
        // Advances even when absent, so the next present sample credits only its
        // own interval rather than retroactively paying for the whole absence.
        defer { lastSampleAt = now }
        guard let last = lastSampleAt else { return 0 }
        guard present else { return 0 }
        let delta = now.timeIntervalSince(last)
        // Non-positive means the clock stepped backwards under us — NTP, or a
        // manual change. Credit nothing rather than something negative.
        guard delta > 0 else { return 0 }
        let credited = min(delta, Self.maxCreditPerSample)
        activeSeconds += credited
        return credited
    }

    /// Takes back seconds credited to a stretch that turned out to be idle.
    ///
    /// Presence is sampled every fifteen seconds against a three-minute threshold,
    /// so the accumulator keeps paying for up to three minutes after someone walks
    /// away. On the tick where idle first crosses the threshold, handing that idle
    /// time back here removes exactly what was over-credited.
    public mutating func rewind(by seconds: TimeInterval) {
        activeSeconds = max(0, activeSeconds - max(0, seconds))
    }
}
