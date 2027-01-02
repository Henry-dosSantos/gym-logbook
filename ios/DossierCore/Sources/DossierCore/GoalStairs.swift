import Foundation

/// The way to a goal as stairs: weight up, time across (Henry's pick, 2026-12-30). Each stop of `GoalSteps` is a step,
/// up on the day it was done; those still to do, on the day to do them by. Places are fractions: 0 to 1 across from the
/// first session to the goal's day, 0 to 1 up from the lowest weight to the goal.
public struct GoalStairs: Hashable, Sendable {
    public struct Step: Hashable, Sendable {
        public let weight: Double
        public let date: Date
        public let done: Bool
    }

    public struct Place: Hashable, Sendable {
        public let x: Double
        public let y: Double
    }

    /// Lowest first, those done and then those ahead. Without the goal, and empty when there is no climb to show.
    public let steps: [Step]
    /// Where the lift stands: the latest session, or the goal once it is reached. Nil with nothing measured.
    public let now: Place?
    public let goal: Place
    public let goalDate: Date
    public let reached: Bool
    /// The days the goal is likely to be reached (`GoalOutlook`). The graph runs on to the last of them.
    public let likely: ClosedRange<Date>?
    /// The first and the last day of the graph.
    public let from: Date
    public let to: Date
    private let low: Double
    private let high: Double
    private let over: Bool

    /// Nil when nothing says when: no session, and a goal without a day.
    public init?(_ way: GoalSteps, likely: ClosedRange<Date>? = nil) {
        guard let last = way.stops.last, let day = last.date ?? way.latest else { return nil }
        let reached = last.done
        let nowDate = reached ? day : way.latest
        // Stronger than the goal on paper, with the lift itself still to do: level with it.
        let nowWeight = reached ? way.goal : way.now.map { min($0, way.goal) }

        var steps: [Step] = []
        if way.start != nil, let nowDate {
            for stop in way.stops.dropLast() {
                guard let date = stop.date else { continue }
                if stop.done {
                    // A goal reached before the sessions shown began: no way up to it is left.
                    guard date <= nowDate, date >= steps.last?.date ?? date else { continue }
                    steps.append(Step(weight: stop.weight, date: date, done: true))
                } else {
                    steps.append(Step(weight: stop.weight, date: max(date, nowDate, steps.last?.date ?? nowDate), done: false))
                }
            }
        }
        let from = steps.first?.date ?? min(nowDate ?? day, day)
        // Nothing left to expect of a goal that is reached or whose day is over.
        let likely = reached || way.over ? nil : likely
        let to = max(day, nowDate ?? day, likely?.upperBound ?? day)
        let low = min(way.goal, nowWeight ?? way.goal, steps.first?.weight ?? way.goal)
        self.steps = steps
        self.reached = reached
        self.likely = likely
        self.from = from
        self.to = to
        self.low = low
        high = way.goal
        over = way.over
        goalDate = day
        goal = Place(x: Self.across(day, from, to), y: 1)
        now = nowDate.flatMap { date in nowWeight.map { Place(x: Self.across(date, from, to), y: Self.up($0, low, way.goal)) } }
    }

    private static func across(_ date: Date, _ from: Date, _ to: Date) -> Double {
        to > from ? min(1, max(0, date.timeIntervalSince(from) / to.timeIntervalSince(from))) : 1
    }
    private static func up(_ weight: Double, _ low: Double, _ high: Double) -> Double {
        high > low ? min(1, max(0, (weight - low) / (high - low))) : 1
    }

    public func across(_ date: Date) -> Double { Self.across(date, from, to) }
    public func up(_ weight: Double) -> Double { Self.up(weight, low, high) }
    public func place(_ step: Step) -> Place { Place(x: across(step.date), y: up(step.weight)) }

    /// The corners of what is climbed, up to `now`. Level all the way for a reached goal without a climb.
    public var climbed: [Place] {
        guard let now else { return [] }
        let done = steps.filter(\.done).map(place)
        guard let first = done.first else { return reached ? [Place(x: 0, y: 1), Place(x: 1, y: 1)] : [] }
        return Self.corners(from: first, through: Array(done.dropFirst()) + [now])
    }

    /// The corners of what is left, from `now` to the goal. None once it is reached or its day is over.
    public var ahead: [Place] {
        guard let now, !reached, !over, goal.x > now.x || goal.y > now.y else { return [] }
        return Self.corners(from: now, through: steps.filter { !$0.done }.map(place) + [goal])
    }

    /// Along to each place first, then up to it.
    private static func corners(from start: Place, through places: [Place]) -> [Place] {
        var corners = [start]
        for place in places {
            guard let last = corners.last else { break }
            if place.x != last.x { corners.append(Place(x: place.x, y: last.y)) }
            if place.y != last.y { corners.append(place) }
        }
        return corners
    }
}

/// A step on the way to a goal on the exercise's own chart.
public struct GoalStair: Hashable, Sendable {
    public let date: Date
    /// On the chart's scale.
    public let load: Double

    public init(date: Date, load: Double) {
        self.date = date
        self.load = load
    }
}

/// The steps still to do, as the goal's own graph has them (`GoalStairs.ahead`), from the chart's last session to the goal.
/// That chart can stand on another measure than the goal (the heaviest set of a day, not what it is worth at the goal's
/// reps): `load` puts a stop on its scale, and only those between the last session and the goal are steps up from there.
/// Without the goal itself. None once it is reached or its day is over.
public func goalStairs(_ way: GoalSteps, from last: GoalStair, to goal: Double, load: (Double) -> Double) -> [GoalStair] {
    guard !way.over, way.stops.last?.done == false else { return [] }
    var steps: [GoalStair] = []
    for stop in way.stops.dropLast() where !stop.done {
        guard let date = stop.date else { continue }
        let level = load(stop.weight)
        guard level > (steps.last?.load ?? last.load), level < goal else { continue }
        steps.append(GoalStair(date: max(date, steps.last?.date ?? last.date), load: level))
    }
    return steps
}
