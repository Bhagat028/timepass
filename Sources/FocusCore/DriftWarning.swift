import Foundation

/// How loudly the panel warns about a distraction: yellow first, then red.
public enum DriftWarning: Int, Equatable {
    case none, first, second

    /// Long enough that answering one message is not an accusation.
    public static let firstAfter: TimeInterval = 120
    /// From here the time is gone, not slipping.
    public static let secondAfter: TimeInterval = 600
    /// The second never follows the first by less than this.
    public static let apart: TimeInterval = 60

    /// When the second warning comes for a task of this length. A tree dies when a
    /// quarter of its task is lost, and the red has to come before that: at half of it.
    public static func secondAfter(taskMinutes: Int?) -> TimeInterval {
        guard let minutes = taskMinutes, minutes > 0 else { return secondAfter }
        return min(secondAfter, max(firstAfter + apart, Double(minutes) * 60 / 8))
    }

    /// `drift` is how long the distraction has gone on, `taskMinutes` the length of the
    /// task it is taken from, and `treeDead` whether that task's tree is already lost.
    public static func level(drift: TimeInterval, taskMinutes: Int? = nil, treeDead: Bool = false) -> DriftWarning {
        guard drift >= firstAfter else { return .none }
        return treeDead || drift >= secondAfter(taskMinutes: taskMinutes) ? .second : .first
    }

    /// One beep for yellow, two for red.
    public var beeps: Int { rawValue }
}
