import ActivityKit
import Foundation

enum WorkoutVisibility: String, Codable {
    case workout, timer, off

    func showsDetails(timerRunning: Bool) -> Bool {
        self == .workout || (self == .timer && timerRunning)
    }
}

/// The Live Activity's data. Compiled into the app and the widget extension (see project.yml).
struct WorkoutActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var exercise: String
        /// The set being built (1-based) and how many there are today.
        var setNumber: Int
        var targetSets: Int
        /// "275 lb", "60 lb each", "Max" or "Bodyweight".
        var weight: String
        var reps: Int
        var previous: String?
        var next: String?
        /// When the rest ends (nil when not resting) and how long it was, so the line can show progress.
        var restEnd: Date?
        var restTotal: TimeInterval
        var units: String
        /// Sets logged so far today.
        var setsLogged: Int
        /// True for a moment after a set is logged, to show the check.
        var justLogged: Bool
        /// The rest has just run out (it ran out within the last two minutes and no new one started): the green check.
        /// A rest that runs out while the app sleeps shows the same check through the activity going stale.
        var restDone: Bool = false
        // Optional so an activity started on an older build still decodes.
        var lockScreen: WorkoutVisibility?
        var island: WorkoutVisibility?
        var cardio: Bool?
        /// When the rest that is over ran out, to count on from there. Nil when none has.
        var restOver: Date?
    }

    /// The day, e.g. "Push". Fixed when the activity starts.
    var day: String
}
