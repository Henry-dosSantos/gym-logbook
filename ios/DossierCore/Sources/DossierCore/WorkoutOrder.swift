import Foundation

/// One exercise in the order you move through a workout. `sets` is how many are logged.
public struct WorkoutStep: Equatable, Sendable {
    public var name: String
    public var sets: Int

    public init(name: String, sets: Int) {
        self.name = name
        self.sets = sets
    }
}

/// Today's list in a fixed order: the plan (or last session) first, then anything logged or suggested that
/// was not already in it. Swiping does not move names around.
public func fixedWorkoutOrder(
    template: [String],
    logged: [WorkoutStep],
    upcoming: [String],
    current: String?,
    aliases: [[String]] = []
) -> [WorkoutStep] {
    var sets: [String: Int] = [:]
    for step in logged {
        let key = exerciseKey(step.name, aliases)
        sets[key] = (sets[key] ?? 0) + step.sets
    }
    var names: [String] = []
    var seen = Set<String>()
    func add(_ name: String) {
        let key = exerciseKey(name, aliases)
        guard seen.insert(key).inserted else { return }
        names.append(name)
    }
    for name in template { add(name) }
    for step in logged { add(step.name) }
    if let current { add(current) }
    for name in upcoming { add(name) }
    return names.map { WorkoutStep(name: $0, sets: sets[exerciseKey($0, aliases)] ?? 0) }
}

/// The session's order, with anything new appended and anything gone dropped.
/// Logged exercises keep their set counts. A saved order from another day is passed in empty.
public func reconcileWorkoutOrder(
    saved: [String],
    logged: [WorkoutStep],
    upcoming: [String],
    current: String?
) -> [WorkoutStep] {
    var sets: [String: Int] = [:]
    for step in logged { sets[step.name] = step.sets }
    var allowed = Set(logged.map(\.name) + upcoming)
    if let current { allowed.insert(current) }

    var names: [String] = []
    var seen = Set<String>()
    func add(_ name: String) {
        guard allowed.contains(name), seen.insert(name).inserted else { return }
        names.append(name)
    }
    for name in saved { add(name) }
    for step in logged { add(step.name) }
    if let current { add(current) }
    for name in upcoming { add(name) }
    return names.map { WorkoutStep(name: $0, sets: sets[$0] ?? 0) }
}

/// A horizontal page, or nil when the drag is a scroll. `true` means the finger moved left (next exercise).
/// A drag has to travel farther sideways than down, and at least 48 pt, before it turns the page.
public func horizontalPage(dx: Double, dy: Double) -> Bool? {
    guard abs(dx) > 48, abs(dx) > abs(dy) * 1.5 else { return nil }
    return dx < 0
}

/// Move one step along `order`. The names stay where they are. Either direction stops at the ends.
public func swipeWorkout(
    _ order: [WorkoutStep],
    from index: Int,
    forward: Bool
) -> (order: [WorkoutStep], index: Int) {
    guard order.count > 1, order.indices.contains(index) else {
        return (order, order.isEmpty ? 0 : min(max(index, 0), order.count - 1))
    }
    // Stops at the ends instead of wrapping around.
    let next = forward ? min(index + 1, order.count - 1) : max(index - 1, 0)
    return (order, next)
}
