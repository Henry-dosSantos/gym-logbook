import ActivityKit
import Foundation

/// The workout on the Lock Screen and in the Dynamic Island. Everything that changes is content state,
/// so one local update can move the countdown or mark the rest over. The countdown itself is drawn by
/// the system from `restStart...restEnd` and does not need further updates to tick.
struct WorkoutAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var exercise: String
        var setCount: Int
        /// What to load next, e.g. "225 × 5". Empty when there is no target yet.
        var nextTarget: String
        var restStart: Date?
        var restEnd: Date?
        /// True after the rest interval has been marked over. The countdown view is then replaced.
        var ready: Bool
    }
}

extension WorkoutAttributes.ContentState {
    /// The interval the system timer and progress ring count, or nil when there is nothing to count.
    var restInterval: ClosedRange<Date>? {
        guard let restStart, let restEnd, restEnd > restStart else { return nil }
        return restStart...restEnd
    }

    var symbolName: String {
        if ready { return "bell.fill" }
        if restInterval != nil { return "timer" }
        return "dumbbell.fill"
    }
}
