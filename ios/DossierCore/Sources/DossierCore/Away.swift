import Foundation

// Time away: a trip until a day the user picks. Its days are rest days of their own kind in the plans, so the schedule
// waits behind them and nothing in the log changes. No UIKit.

extension PlannedWorkout {
    /// A day of a trip.
    public var isAway: Bool { away == true && isRest }
}

/// The days of the trip `day` belongs to, first to last. Nil when the user isn't away that day.
public func trip(_ plans: [DayDate: PlannedWorkout], on day: DayDate, calendar: Calendar = .log) -> ClosedRange<DayDate>? {
    guard plans[day]?.isAway == true else { return nil }
    var first = day, last = day
    while true {
        let before = first.adding(days: -1, calendar)
        guard plans[before]?.isAway == true else { break }
        first = before
    }
    while true {
        let after = last.adding(days: 1, calendar)
        guard plans[after]?.isAway == true else { break }
        last = after
    }
    return first...last
}

/// `plans` with every day from `start` through `end` away. In a rotation the workouts planned on those days wait for
/// their next turn after the trip, sets and all. What goes by its date (a weekly schedule's workout, a class, cardio, a
/// workout or Rest the user picked) is kept under its day, for `backEarly`. A trip `start` is already part of is taken
/// back first, so this moves its last day. Days already trained stay as they are.
public func goingAway(_ plans: [DayDate: PlannedWorkout], from start: DayDate, until end: DayDate, _ schedule: Schedule,
                      _ doc: Doc, _ now: Date, split: [String]? = nil,
                      calendar: Calendar = .log) -> [DayDate: PlannedWorkout] {
    let first = max(start, firstFreeDay(doc, now, calendar))
    guard first <= end else { return plans }
    var open = backEarly(plans, on: first, schedule, doc, now, split: split, calendar: calendar)
    let turns = rotationKeys(schedule, doc, split)
    var displaced: [PlannedWorkout] = []
    var day = first
    while day <= end {
        defer { day = day.adding(days: 1, calendar) }
        // Another trip begins before this one ends.
        guard open[day]?.isAway != true else { continue }
        var away = PlannedWorkout(date: day, dayName: restDayName, exercises: [], chosen: true)
        away.away = true
        if let held = open[day] {
            if !held.exercises.isEmpty || held.note != nil, !held.isAssigned, normalizeDay(held.dayName).key.map(turns.contains) ?? false {
                displaced.append(held)
            } else if !held.isRest || held.chosen == true {
                away.under = [held]
            }
        }
        open[day] = away
    }
    return plansFollowingSchedule(open, schedule, doc, now, split: split, displaced: displaced, calendar: calendar)
}

/// `plans` with `trip` taken back and a trip from `start` through `end` in its place, so its first day can move as well
/// as its last. The days of a trip that has begun stay away: only what is still to come changes.
public func movingTrip(_ plans: [DayDate: PlannedWorkout], _ trip: ClosedRange<DayDate>, from start: DayDate,
                       until end: DayDate, _ schedule: Schedule, _ doc: Doc, _ now: Date, split: [String]? = nil,
                       calendar: Calendar = .log) -> [DayDate: PlannedWorkout] {
    let open = backEarly(plans, on: max(trip.lowerBound, firstFreeDay(doc, now, calendar)), schedule, doc, now,
                         split: split, calendar: calendar)
    return goingAway(open, from: start, until: end, schedule, doc, now, split: split, calendar: calendar)
}

/// `plans` with the user back on `day`: it and the rest of its trip are ordinary days again, holding what they held
/// before it. In a rotation the workouts that waited behind the trip come forward by the days it gave back.
public func backEarly(_ plans: [DayDate: PlannedWorkout], on day: DayDate, _ schedule: Schedule, _ doc: Doc, _ now: Date,
                      split: [String]? = nil, calendar: Calendar = .log) -> [DayDate: PlannedWorkout] {
    guard let last = trip(plans, on: day, calendar: calendar)?.upperBound else { return plans }
    var open = plans
    var given = 0
    var next = day
    while next <= last {
        open[next] = plans[next]?.under?.first
        given += 1
        next = next.adding(days: 1, calendar)
    }
    let turns = rotationKeys(schedule, doc, split)
    var displaced: [PlannedWorkout] = []
    for plan in plans.values where plan.date > last && plan.chosen == nil && !plan.isAssigned && (!plan.exercises.isEmpty || plan.note != nil) {
        guard normalizeDay(plan.dayName).key.map(turns.contains) ?? false else { continue }
        open[plan.date] = nil
        var plan = plan
        plan.date = plan.date.adding(days: -given, calendar)
        displaced.append(plan)
    }
    return plansFollowingSchedule(open, schedule, doc, now, split: split, displaced: displaced, calendar: calendar)
}

/// The first workout after `day` and its date, planned or suggested, within three weeks. Nil when there is nothing to
/// suggest.
public func firstWorkout(after day: DayDate, _ plans: [DayDate: PlannedWorkout], _ schedule: Schedule, _ doc: Doc,
                         _ settings: Settings, _ now: Date, split: [String]? = nil,
                         calendar: Calendar = .log) -> (day: DayDate, name: String)? {
    let suggested = scheduleSuggestions(schedule, doc, settings, now, split: split, planned: plans.mapValues(\.dayName),
                                        through: day.adding(days: 21, calendar), calendar: calendar)
    for offset in 1...21 {
        let next = day.adding(days: offset, calendar)
        if let name = plans[next]?.dayName ?? suggested[next], !isRestDay(name) { return (next, name) }
    }
    return nil
}

/// Today, or tomorrow once today has a workout: the first day a trip can take.
public func firstFreeDay(_ doc: Doc, _ now: Date, _ calendar: Calendar = .log) -> DayDate {
    let today = DayDate(now, calendar: calendar)
    return doc.cache.worked(doc, on: today).has(today) ? today.adding(days: 1, calendar) : today
}

/// The workouts that come round in turn. None in a weekly schedule, which goes by dates.
private func rotationKeys(_ schedule: Schedule, _ doc: Doc, _ split: [String]?) -> Set<String> {
    guard schedule.mode == .rotation else { return [] }
    return Set(rotationCycle(doc, split: split).compactMap { normalizeDay($0).key })
}
