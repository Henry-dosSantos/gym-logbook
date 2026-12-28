import Foundation

/// The way to a goal in stops a lifter would name, each with its day: 185 Oct 4, 195 Nov 13, 205, 215 Mar 9, 225 May 22.
/// Behind the lift, the day the weight was first done; ahead of it, the day to do it by to reach the goal in time. Every value is in the unit shown and
/// at the goal's own reps (a goal in reps: the reps), higher for better: an assisted exercise's help stands below zero (`label` leaves the minus out).
public struct GoalSteps: Equatable, Sendable {
    /// A session on the goal's measure.
    public struct Moment: Equatable, Sendable {
        public let date: Date
        public let value: Double
        /// Worked out from a set of other reps, so no weight that was on the bar.
        public let estimated: Bool
        public init(date: Date, value: Double, estimated: Bool = false) {
            self.date = date
            self.value = value
            self.estimated = estimated
        }
    }

    /// One stop on the bar.
    public struct Stop: Equatable, Sendable {
        public let weight: Double
        /// Nil for a weight ahead once the goal's day is over.
        public let date: Date?
        public let done: Bool
    }

    /// Every stop from the start to the goal. The goal alone when there is no way to show.
    public let stops: [Stop]
    /// What to add each week from `today` to reach the goal in time. Nil once there, past its day, or with nothing
    /// measured. With less than a week left, all of it.
    public let perWeek: Double?
    /// Where the bar starts. Nil when it has no way to show: nothing measured yet, or the goal was behind the start.
    public let start: Double?
    /// The weights between the start and the goal, lowest first.
    public let marks: [Double]
    public let goal: Double
    /// Where the lift is, as the labels say it. Nil with nothing measured.
    public let now: Double?
    private let from: Double
    private let units: String

    /// `units` for a goal in reps.
    public static let reps = "reps"
    /// `units` for a goal in time, in seconds.
    public static let time = "sec"

    /// `sessions` oldest first, from the one the bar starts at to the latest, and `goal`, in the unit shown
    /// (`WeightScale.shown`). `reachedOn`: the day a reached goal was reached.
    public init(sessions: [Moment], goal: Double, by day: Date, reached: Bool = false, reachedOn: Date? = nil, today: Date,
                units: String, calendar: Calendar = .log) {
        self.goal = goal
        self.units = units
        let today = calendar.startOfDay(for: today)
        let end = calendar.startOfDay(for: day)
        let latest = sessions.last
        // Weaker than at the first of them: the lift stands at the start of the bar, so that is the start.
        let opening = [sessions.first, latest].compactMap { $0 }.min { $0.value < $1.value }
        let start = opening?.value ?? 0
        from = start
        // An estimate a hair under the goal must not read as the goal.
        let now = latest.map { $0.value < goal ? min(Self.tidy($0, units), goal - Self.unit(units)) : Self.tidy($0, units) }
        self.now = now
        /// The first session at a weight, as the labels say it.
        func firstDone(_ weight: Double) -> Date? {
            sessions.first { max($0.value, Self.tidy($0, units)) >= weight - 0.001 }?.date
        }
        guard let latest, let now, goal > start else {
            self.start = nil
            marks = []
            perWeek = nil
            stops = [Stop(weight: goal, date: reached ? reachedOn ?? firstDone(goal) : end, done: reached)]
            return
        }
        let first = opening.map { Self.tidy($0, units) } ?? start
        self.start = first
        let weeks = end.timeIntervalSince(today) / (7 * 86400)
        perWeek = !reached && weeks >= 0 && latest.value < goal ? (goal - latest.value) / max(1, weeks) : nil
        let span = goal - start
        let steps: [Double] = units == Self.reps ? [1, 2, 3, 5, 10, 25] : units == Self.time ? [5, 10, 15, 30, 60, 120, 300, 600, 1800, 3600] : units == "kg" ? [2.5, 5, 10, 25, 50, 100, 250] : [5, 10, 25, 50, 100, 250]
        var step = steps.first { span / $0 <= 4.001 } ?? span
        if units != Self.reps, units != Self.time, step == steps[0], span < step * 1.3 { step /= 2 }
        // Counted back from the goal, so the last step is a whole one. A goal set in the other unit (225 lb is
        // 102.06 kg) would give every mark its odd end: then the marks are round weights.
        let grid = steps[0] / 2
        let even = abs(goal / grid - (goal / grid).rounded()) < 0.001
        var mark = even ? goal - step : ((goal / step).rounded(.up) - 1) * step
        // A mark this near an end would only crowd it.
        let near = step * 0.3
        var found: [Double] = []
        while mark - start >= near {
            if goal - mark >= near { found.append(mark == 0 ? 0 : mark) }
            mark -= step
        }
        found.reverse()
        marks = found

        // The days ahead run straight from the latest session to the goal's day, so they stay put between workouts. Once
        // that puts a stop in the past, they run from today.
        func due(_ weight: Double, from origin: Date) -> Date {
            let part = min(1, max(0, (weight - latest.value) / (goal - latest.value)))
            let days = (end.timeIntervalSince(origin) / 86400 * part).rounded()
            return calendar.date(byAdding: .day, value: Int(days), to: origin) ?? end
        }
        let ahead = found.first { $0 > now + 0.001 }
        var origin = calendar.startOfDay(for: latest.date)
        if origin > today || ahead.map({ due($0, from: origin) < today }) == true { origin = today }
        let startDay = sessions.first { $0.value <= start }?.date
        stops = [Stop(weight: first, date: startDay, done: true)]
            + found.map { mark in
                let done = reached || mark <= now + 0.001
                return Stop(weight: mark, date: done ? firstDone(mark) : end < today ? nil : due(mark, from: origin), done: done)
            }
            + [Stop(weight: goal, date: reached ? reachedOn ?? firstDone(goal) : end, done: reached)]
    }

    /// How far along the bar a weight stands, 0 to 1.
    public func position(_ value: Double) -> Double {
        goal > from ? min(1, max(0, (value - from) / (goal - from))) : 1
    }

    /// "205", "102.5". A time is "45", or "0:45" on the way to a goal of two minutes or more, so its stops all read alike.
    public func label(_ value: Double) -> String {
        if units == Self.time, goal >= 120 {
            let s = Int(value.rounded())
            return "\(s / 60):" + (s % 60 < 10 ? "0" : "") + "\(s % 60)"
        }
        return number(value)
    }

    private func number(_ value: Double) -> String { jsNumber((abs(value) * 100).rounded() / 100) }

    private static func unit(_ units: String) -> Double { units == "kg" || units == reps ? 0.5 : 1 }

    /// A weight that was loaded stays as it is (187.5, 101.25); one worked out from an estimate is a whole pound or half
    /// a kilo.
    private static func tidy(_ session: Moment, _ units: String) -> Double {
        let value = session.value, quarter = (value * 4).rounded() / 4
        if !session.estimated, abs(value - quarter) < 0.011 { return quarter }
        return (value / unit(units)).rounded() * unit(units)
    }
}

/// What a goal's bar goes by, in the log's units: the sessions of the last three months (all of them when none is that
/// new) and the goal, both at the goal's own reps. A session counts for what `pacePoints` says it is worth there, not
/// for the weight of its set: 290 for 4 stands at 316 on the way to 320 for 1.
public func goalMoments(_ goal: Goal, _ points: [ProgressPoint], now: Date,
                        calendar: Calendar = .log) -> (sessions: [GoalSteps.Moment], target: Double) {
    let assisted = points.last?.assisted == true
    let share = assisted ? 1 : goal.share
    let all = pacePoints(points, goal).map {
        GoalSteps.Moment(date: $0.date, value: $0.oneRm * share,
                         estimated: !assisted && goal.repsOf == nil && $0.best.count != Double(goal.reps))
    }
    let since = calendar.date(byAdding: .month, value: -3, to: now) ?? now
    let recent = all.filter { $0.date >= since }
    return (recent.isEmpty ? all : recent, goal.repsOf != nil ? Double(goal.reps) : assisted ? 0 - goal.weight : goal.weight)
}
