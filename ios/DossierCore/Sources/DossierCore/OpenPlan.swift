import Foundation

/// Edit plan as it stands open: the plan with its changes and the set in the big boxes. Kept on the iPhone until the editor
/// is closed, so that it is there again after iOS closed the app while another one was used (Henry, 2026-12-28: a weight
/// typed there was gone after a look at Messages).
public struct OpenPlan: Codable, Equatable, Sendable {
    /// The day it was used on.
    public var used: DayDate
    /// The plan as it is on screen, changes included.
    public var plan: PlannedWorkout
    /// The exercise in the big boxes, by its place in the plan; nil with the boxes closed.
    public var exercise: Int?
    /// Its set there. Nil: all of them.
    public var set: Int?

    public init(used: DayDate, plan: PlannedWorkout, exercise: Int? = nil, set: Int? = nil) {
        self.used = used
        self.plan = plan
        self.exercise = exercise
        self.set = set
    }

    /// Whether it opens again by itself: on the day it was used only, and never for a day gone by. What was changed is in
    /// the plan either way.
    public func comesBack(on today: DayDate) -> Bool { used == today && plan.date >= today }
}
