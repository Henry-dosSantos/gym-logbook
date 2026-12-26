import Foundation

/// An exercise's way to a goal, for the small chart on the goal sheet: where it has been, where it is and what is left.
public struct GoalPath: Equatable, Sendable {
    public struct Step: Equatable, Sendable {
        public let date: Date
        /// The session on the goal's own measure: the weight for the goal's reps. For an estimated goal that is what the
        /// session's estimate is worth at those reps, for a real-set goal what its best set is (`worth`); for an assisted exercise the help, below zero.
        public let value: Double
    }

    /// The sessions to draw, oldest first: as far back as the goal lies ahead, and 12 weeks at least. Empty when no
    /// session can be measured against the goal.
    public let steps: [Step]
    public let target: Double
    public let date: Date
    /// What is left to the target, in the log's unit. Nil once there (a real-set goal: on paper, `reached` or not), or with nothing to measure.
    public let toGo: Double?
    /// The same for each week left. Nil when less than a week is.
    public let perWeek: Double?
    public let reached: Bool

    /// `points` are the exercise's sessions as charted (`progressPoints`), not yet on the goal's measure.
    public init(_ goal: Goal, _ points: [ProgressPoint], now: Date) {
        let week: TimeInterval = 7 * 86400
        let assisted = points.last?.assisted == true
        let measured = pacePoints(points, goal)
        let share = assisted ? 1 : goal.share
        let since = now.addingTimeInterval(-max(12 * week, goal.date.timeIntervalSince(now)))
        let recent = measured.filter { $0.date >= since }
        steps = (recent.isEmpty ? Array(measured.suffix(1)) : recent).map { Step(date: $0.date, value: $0.oneRm * share) }
        target = goal.repsOf != nil ? Double(goal.reps) : assisted ? 0 - goal.weight : goal.weight
        date = goal.date
        var open = goal
        open.reachedOn = nil
        reached = goalStatus(open, goalPoints(points, goal), pace: measured, now) == .reached
        if !reached, let latest = steps.last, target > latest.value {
            let left = target - latest.value
            let weeks = goal.date.timeIntervalSince(now) / week
            toGo = left
            perWeek = weeks >= 1 ? left / weeks : nil
        } else {
            toGo = nil
            perWeek = nil
        }
    }

    /// The line of `steps` at `count` even moments from its first session to its last.
    public func sampled(_ count: Int) -> [Double] {
        guard count > 0, let first = steps.first, let last = steps.last else { return [] }
        let length = last.date.timeIntervalSince(first.date)
        guard length > 0, count > 1 else { return Array(repeating: last.value, count: count) }
        var next = 1
        return (0..<count).map { i in
            if i == count - 1 { return last.value }
            let time = length * Double(i) / Double(count - 1)
            while next < steps.count - 1, steps[next].date.timeIntervalSince(first.date) < time { next += 1 }
            let a = steps[next - 1], b = steps[next]
            let from = a.date.timeIntervalSince(first.date), to = b.date.timeIntervalSince(first.date)
            let part = to > from ? min(1, max(0, (time - from) / (to - from))) : 1
            return a.value + (b.value - a.value) * part
        }
    }
}
