import Foundation

/// How loud the panel should be right now. The point is that a static readout
/// gets tuned out — this project already proved that — so visual weight tracks
/// how much of the day is left.
public struct Escalation: Equatable {
    public enum Treatment: String, Equatable {
        case normal = "esc-normal"
        case warm = "esc-warm"
        case urgent = "esc-urgent"
    }

    /// Multiplies the user's configured panel size.
    public let scale: Double
    public let treatment: Treatment
}

/// Thresholds are a starting point and expected to need tuning against real use.
public func escalation(nowMinutes: Int, startMin: Int, endMin: Int) -> Escalation {
    let total = endMin - startMin
    guard total > 0 else { return Escalation(scale: 1.00, treatment: .normal) }

    let remaining = Double(endMin - nowMinutes) / Double(total)

    switch remaining {
    case let r where r > 0.50: return Escalation(scale: 1.00, treatment: .normal)
    case let r where r > 0.25: return Escalation(scale: 1.15, treatment: .normal)
    case let r where r > 0.10: return Escalation(scale: 1.30, treatment: .warm)
    default:                   return Escalation(scale: 1.40, treatment: .urgent)
    }
}
