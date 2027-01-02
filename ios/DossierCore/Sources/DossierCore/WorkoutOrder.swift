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

/// Which way a finger that has just come down is going.
public enum DragWay: Equatable, Sendable {
    /// Too early to say.
    case undecided
    case sideways
    /// Up or down, or too slanted to be anything else: the page scrolls.
    case upright
}

/// The first few points of a drag, from where the finger landed. A thumb scrolls in an arc and rarely starts straight,
/// so `slack` points up or down settle it as a scroll unless the finger has gone `ratio` times as far across.
/// Sideways takes `reach` points across.
public func dragWay(dx: Double, dy: Double, reach: Double, slack: Double, ratio: Double) -> DragWay {
    let across = abs(dx), along = abs(dy)
    if along >= slack && along * ratio >= across { return .upright }
    return across >= reach ? .sideways : .undecided
}

/// Move one step along `order`, over the steps `passing` says. The names stay where they are. Either direction stops at
/// the ends.
public func swipeWorkout(
    _ order: [WorkoutStep],
    from index: Int,
    forward: Bool,
    passing: (WorkoutStep) -> Bool = { _ in false }
) -> (order: [WorkoutStep], index: Int) {
    guard order.count > 1, order.indices.contains(index) else {
        return (order, order.isEmpty ? 0 : min(max(index, 0), order.count - 1))
    }
    // Stops at the ends instead of wrapping around.
    var next = forward ? index + 1 : index - 1
    // Over the ones that couldn't be done; with only those left it stays where it is.
    while order.indices.contains(next), passing(order[next]) { next += forward ? 1 : -1 }
    return (order, order.indices.contains(next) ? next : index)
}

/// Keys are canonical. A manual move changes only the order, never the completion ledger.
///
/// `starting`: exercises whose first set, warm-up or bout was just logged. Each goes right after the last one with
/// anything logged (`begun`), so the list reads in the order things are done and the skipped ones wait below. Empty when
/// the user keeps their own order. Nothing moves again when its sets are finished.
///
/// `fixed`: exercises the user dragged into place that already have something logged. They never move, and one that
/// starts moves up around them. One dragged with nothing logged yet is not fixed: starting it can still move it up past
/// the ones skipped, never down from where it was dragged to.
///
/// `groups`: today's supersets. One goes up whole, in its own order, with the first of its exercises to start.
public struct SessionOrder: Equatable, Sendable {
    public var keys: [String]
    public var completed: [String]

    public init(saved: [String], available: [String], previous: [String], done: Set<String>, starting: [String] = [],
                begun: Set<String> = [], fixed: Set<String> = [], dragged: Set<String> = [], groups: [[String]] = []) {
        let valid = Set(available)
        var seen = Set<String>()
        keys = (saved + available).filter { valid.contains($0) && seen.insert($0).inserted }
        seen.removeAll()
        completed = (previous + available).filter { valid.contains($0) && done.contains($0) && seen.insert($0).inserted }

        let new = Set(starting), fixed = fixed.subtracting(new)
        var above = begun.subtracting(new)
        // A superset begun is up there whole.
        for group in groups where !above.isDisjoint(with: group) { above.formUnion(group) }
        for key in keys where new.contains(key) && !above.contains(key) {
            let group = groups.first { $0.contains(key) } ?? [key]
            defer { above.formUnion(group) }
            // Its superset is up there already.
            guard above.isDisjoint(with: group) else { continue }
            let moving = keys.filter { group.contains($0) && !fixed.contains($0) }
            // Pinned exercises keep their exact positions; everything else is reordered around them.
            let anchored = keys.enumerated().filter { fixed.contains($0.element) }
            var loose = keys.filter { !moving.contains($0) && !fixed.contains($0) }
            loose.insert(contentsOf: moving, at: loose.lastIndex { above.contains($0) }.map { $0 + 1 } ?? 0)
            for (index, pinned) in anchored { loose.insert(pinned, at: min(index, loose.count)) }
            if dragged.contains(key), let from = keys.firstIndex(of: key), let to = loose.firstIndex(of: key), to > from { continue }
            keys = loose
        }
    }
}

public enum RestSource: Codable, Equatable, Sendable {
    case working
    case warmup(String, Int)

    public func duration(enabled: Bool, working: Int, warmup: Int) -> Int? {
        guard enabled else { return nil }
        let seconds = self == .working ? working : warmup
        return seconds > 0 ? seconds : nil
    }
}

/// The rest after a working set, exercise by exercise: the one kept for it, else the one for all, longer for a main lift.
public enum ExerciseRest {
    /// How much longer than a smaller lift a main one rests.
    public static let mainExtra = 30
    /// What can be kept for one exercise.
    public static let range = 15...1800

    /// The rest of an exercise with none of its own, where a smaller lift rests `base` seconds.
    public static func usual(_ name: String, base: Int) -> Int { base + (isMainLift(name) ? mainExtra : 0) }

    /// The exercise of `round` with the longest rest (the first of several), and the longest among the others. Nil when
    /// `round` is empty.
    public static func longest(_ round: [(name: String, seconds: Int)]) -> (name: String, seconds: Int, others: Int)? {
        guard let most = round.map(\.seconds).max(), let at = round.firstIndex(where: { $0.seconds == most }) else { return nil }
        let others = round.indices.filter { $0 != at }.map { round[$0].seconds }.max() ?? 0
        return (round[at].name, most, others)
    }

    /// To the next quarter minute that way, within `range`.
    public static func stepped(_ seconds: Int, up: Bool) -> Int {
        let next = up ? (seconds / 15 + 1) * 15 : ((seconds + 14) / 15 - 1) * 15
        return min(range.upperBound, max(range.lowerBound, next))
    }

    /// `total` seconds, the length −15 and +15 made this rest, when it can be kept for the exercise: not the one it has
    /// already.
    public static func offer(_ total: Double, now: Int) -> Int? {
        let seconds = Int(total.rounded())
        return range.contains(seconds) && seconds != now ? seconds : nil
    }

    /// `kept` with `seconds` for `key`. The rest it has anyway (`usual`) is nothing to keep.
    public static func keeping(_ seconds: Int, for key: String, in kept: [String: Int], usual: Int) -> [String: Int] {
        var out = kept
        out[key] = seconds == usual ? nil : seconds
        return out
    }
}

public enum WarmupRest {
    public static let initial = 60

    public static func parse(_ input: String) -> Int? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if text == "off" { return 0 }
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }),
              let first = Int(parts[0]) else { return nil }
        if parts.count == 1 { return text.count <= 4 && first <= 5999 ? first : nil }
        guard parts.count == 2, parts[0].count <= 2, parts[1].count == 2,
              let seconds = Int(parts[1]), seconds < 60 else { return nil }
        return 60 * first + seconds
    }
}
