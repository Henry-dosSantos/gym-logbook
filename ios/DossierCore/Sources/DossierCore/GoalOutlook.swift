import Foundation

/// What the sessions of the last three months say about reaching a goal: the days it is likely to happen, and how far a
/// normal session stands from the trend. Only with 8 sessions or more over at least 3 weeks.
///
/// Tried on Henry's own log (2026-12-30): the next session stood inside `swing` 77 to 79% of the time, against the 80%
/// meant. The two weeks (2026-12-31, 595 goals set at past sessions) held the day the set was really done 8% of the time,
/// 17% for a goal at most 2.5% off; 9% were done sooner. First passage of a random walk with drift, a slowing trend and a
/// drift learned from the other lifts all came within a point or two of that, so the straight line stays. The words on
/// screen say what it is, the days at this pace, never that they are likely; the day set for the goal stays.
public struct GoalOutlook: Equatable, Sendable {
    /// How far above or below the trend 8 of 10 sessions stand, on the measure of `pacePoints`.
    public let swing: Double
    /// The two weeks around the day the trend is at the goal, none before today; fewer when the trend is that sure.
    /// Nil when it isn't clearly going up, when it may take over 26 weeks, or when the lift is there already on paper.
    public let likely: ClosedRange<Date>?
    private let level: Double
    private let slope: Double
    private let today: Date

    /// Where the trend stands on `date`.
    public func trend(on date: Date) -> Double { level + slope * date.timeIntervalSince(today) / Self.week }

    private static let week: TimeInterval = 7 * 86400
    static let fewest = 8
    /// Weeks on either side of the trend's day.
    static let either = 1.0

    /// `pace`: the exercise's sessions as `pacePoints` measures them, oldest first.
    public init?(_ goal: Goal, _ pace: [ProgressPoint], now: Date, calendar: Calendar = .log) {
        let today = calendar.startOfDay(for: now)
        let since = calendar.date(byAdding: .month, value: -3, to: today) ?? today
        let recent = pace.filter { $0.date >= since && $0.date <= now }
        guard recent.count >= Self.fewest, let first = recent.first, let last = recent.last,
              last.date.timeIntervalSince(first.date) >= 3 * Self.week - 7200 else { return nil }

        // A straight line through them. What a set is worth at the goal's reps is less sure the further its own are from
        // those, so it pulls less. A real count or time, and help, need no estimate.
        let weighs = goal.repsOf == nil && last.assisted == false
        let points = recent.map { p -> (x: Double, y: Double, pull: Double) in
            let from = goal.mode == .estimated ? 1 : Double(goal.reps)
            let apart = weighs ? (p.best.count - from) / 4 : 0
            return (p.date.timeIntervalSince(today) / Self.week, p.oneRm, 1 / (1 + apart * apart))
        }
        let n = Double(points.count), total = points.reduce(0.0) { $0 + $1.pull }
        let scale = n / total
        let mx = points.reduce(0.0) { $0 + $1.pull * $1.x } / total, my = points.reduce(0.0) { $0 + $1.pull * $1.y } / total
        let sxx = scale * points.reduce(0.0) { sum, p in sum + p.pull * (p.x - mx) * (p.x - mx) }
        guard sxx > 0 else { return nil }
        let slope = scale * points.reduce(0.0) { sum, p in sum + p.pull * (p.x - mx) * (p.y - my) } / sxx
        let level = my - slope * mx
        let left = scale * points.reduce(0.0) { sum, p in
            let off = p.y - level - slope * p.x
            return sum + p.pull * off * off
        }
        let variance = left / (n - 2), t = student80(n - 2)
        self.slope = slope
        self.level = level
        self.today = today
        swing = t * variance.squareRoot()

        // Where the goal lies inside the trend's own uncertainty (Fieller): |level + slope x - goal| <= t * its error at x.
        let target = goal.repsOf != nil ? goal.target : last.assisted ? 0 - goal.weight : goal.target
        let a = slope * slope - t * t * variance / sxx
        guard slope > 0, a > 0, last.oneRm < target else {
            likely = nil
            return
        }
        // Around the middle of the sessions, where the line's two errors don't pull on each other.
        let gap = target - my, b = -2 * gap * slope, c = gap * gap - t * t * variance / n
        let root = max(0, b * b - 4 * a * c).squareRoot()
        let early = mx + (-b - root) / (2 * a), late = mx + (-b + root) / (2 * a)
        // Judged by the whole range: how sure the trend is decides whether to say anything at all.
        guard late >= 0, late <= 26 else {
            likely = nil
            return
        }
        func day(_ weeks: Double) -> Date { calendar.date(byAdding: .day, value: Int((weeks * 7).rounded()), to: today) ?? today }
        // Never wider than two weeks (Henry, 2026-12-31): the week on either side of the trend's own day, moved on when
        // some of it is over already.
        let from = max(0, early, mx + gap / slope - Self.either)
        likely = day(from)...day(max(from, min(late, from + 2 * Self.either)))
    }
}

/// Between which bounds 8 of 10 fall with `freedom` degrees of freedom (Student's t). Within 0.002 from 6 on.
func student80(_ freedom: Double) -> Double {
    let z = 1.281552
    return z + (z * z * z + z) / (4 * freedom) + (5 * pow(z, 5) + 16 * z * z * z + 3 * z) / (96 * freedom * freedom)
}
