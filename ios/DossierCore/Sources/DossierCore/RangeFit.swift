import Foundation

/// The day an exercise's rep range was changed and what it was before. Sets lifted up to that day were aimed at the
/// old range, so the next target is moved into the new one (`fittingRange`). After a workout in the new range the
/// usual progression goes on from there.
public struct RangeChange: Codable, Equatable, Hashable, Sendable {
    public var day: DayDate
    public var low: Int
    public var high: Int

    public init(day: DayDate, from range: ClosedRange<Int>) {
        self.day = day
        low = range.lowerBound
        high = range.upperBound
    }

    public var range: ClosedRange<Int> { min(low, high)...max(low, high) }
}

/// `set` moved into `range` when the change from `old` left it outside: over a top that came down it gets the top's
/// reps and more weight, under a floor that went up the floor's reps and less weight. The weight is the one that asks
/// the same strength (the 1RM formulas), rounded down to a 5 lb or 2.5 kg step. Where that would add nothing it is the
/// nearest step, which can be the same weight. Anything else stays: a set inside the range, one that was already
/// outside a limit that did not move, Max, failure, a time or a distance.
///
/// Bodyweight has no weight to change: it takes a lower top, and a raised floor leaves it as it is. For an assisted
/// exercise (`assisted`) the weight is help, and each rep is worth about one step of it.
public func fittingRange(_ set: SetInput, to range: ClosedRange<Int>, from old: ClosedRange<Int>,
                         units: String = "lb", assisted: Bool = false) -> SetInput {
    guard !set.failure, set.measure == nil, set.count > 0, set.weight != .max else { return set }
    let goal: Int
    if set.count > Double(range.upperBound), range.upperBound < old.upperBound {
        goal = range.upperBound
    } else if set.count < Double(range.lowerBound), range.lowerBound > old.lowerBound {
        goal = range.lowerBound
    } else {
        return set
    }
    let harder = Double(goal) < set.count
    var out = set
    out.reps = goal
    guard case let .number(w)? = set.weight, w > 0 else { return harder ? out : set }
    let step = loadableStep(units)
    if assisted {
        let help = w - step * Double(set.reps - goal)
        out.weight = help > 0 ? .number(help) : nil
        return out
    }
    let reps = max(1, set.reps)
    guard goal != reps, let formula = OneRMFormula.recommended(reps: max(reps, goal)),
          let oneRM = formula.estimate(w, reps), let exact = formula.weight(forOneRM: oneRM, reps: goal) else { return out }
    let under = (exact / step + 1e-9).rounded(.down) * step
    if harder {
        out.weight = .number(under > w ? under : max(w, (exact / step).rounded() * step))
    } else {
        out.weight = .number(min(w, max(step, under)))
    }
    return out
}

/// The day an entry was logged; a date written without a year is the latest one that is not after `now`.
func loggedDay(_ entry: Entry, _ now: Date, _ calendar: Calendar) -> DayDate {
    let today = DayDate(now, calendar: calendar)
    let year = entry.year ?? ((entry.month, entry.day) > (today.month, today.day) ? today.year - 1 : today.year)
    return DayDate(year: year, month: entry.month, day: entry.day)
}

/// One set of the last session moved on by `nextSetTarget`, and into the exercise's rep range when that was changed
/// since. `previous` is the same set in the session before.
func movedOn(_ set: SetInput, on day: DayDate, previous: (set: SetInput, day: DayDate)?, _ settings: Settings,
             _ key: String, units: String, assisted: Bool) -> SetInput {
    let range = repRange(settings, key), step = exerciseRule(settings, key, units: units).increment
    func next(_ previous: SetInput?, _ range: ClosedRange<Int>) -> SetInput {
        nextSetTarget(set, previous: previous, range: range, units: units, step: step, assisted: assisted)
    }
    guard let change = settings.exercises[key]?.rangeChange else { return next(previous?.set, range) }
    // Logged on the day of the change and inside the new range: already done the new way.
    if day > change.day || (day == change.day && set.count >= Double(range.lowerBound) && set.count <= Double(range.upperBound)) {
        // More reps than the new top, before it was the top, are not a workout at the new top.
        if let previous, previous.day <= change.day, previous.set.reps > range.upperBound { return next(nil, range) }
        return next(previous?.set, range)
    }
    let top = max(range.upperBound, change.range.upperBound)
    return fittingRange(next(previous?.set, min(range.lowerBound, top)...top), to: range, from: change.range,
                        units: units, assisted: assisted)
}
