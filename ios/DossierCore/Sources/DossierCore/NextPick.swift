import Foundation

/// The weight picked in one workout for the next time the exercise is done ("90 next time"). It says which workout it
/// was picked in, so it counts until the exercise is done again and is over by itself after that; taking those sets
/// back brings it back.
public struct NextPick: Codable, Equatable, Hashable, Sendable {
    /// In the log's own unit. For an assisted exercise the help.
    public var weight: Double
    public var day: DayDate
    /// Which workout of that day (`Entry.session`).
    public var session: Int

    public init(weight: Double, day: DayDate, session: Int) {
        self.weight = weight
        self.day = day
        self.session = session
    }

    func isFrom(_ entry: Entry, _ now: Date, _ calendar: Calendar) -> Bool {
        entry.session == session && loggedDay(entry, now, calendar) == day
    }
}

/// `settings` with `weight` picked for the next time `name` is done, in workout `entry`. Nil takes a pick back.
public func settingNextPick(_ settings: Settings, _ name: String, _ weight: Double?, in entry: Entry, _ now: Date,
                            calendar: Calendar = .log) -> Settings {
    var out = settings
    let key = exerciseKey(name, settings.aliases)
    var rule = out.exercises[key] ?? ExerciseSetting()
    rule.nextPick = weight.map { NextPick(weight: $0, day: loggedDay(entry, now, calendar), session: entry.session) }
    out.exercises[key] = rule.isEmpty ? nil : rule
    return out
}

/// `settings` without a pick for `name`.
public func droppingNextPick(_ settings: Settings, _ name: String) -> Settings {
    var out = settings
    let key = exerciseKey(name, settings.aliases)
    guard var rule = out.exercises[key], rule.nextPick != nil else { return settings }
    rule.nextPick = nil
    out.exercises[key] = rule.isEmpty ? nil : rule
    return out
}

/// The weight picked in workout `entry` for the time after it.
public func nextPick(_ settings: Settings, _ name: String, in entry: Entry, _ now: Date,
                     calendar: Calendar = .log) -> Double? {
    guard let pick = settings.exercises[exerciseKey(name, settings.aliases)]?.nextPick,
          pick.isFrom(entry, now, calendar) else { return nil }
    return pick.weight
}

/// `settings` after a workout was moved: what was picked in it goes along.
public func movingPicks(_ settings: Settings, from old: (day: DayDate, session: Int),
                        to new: (day: DayDate, session: Int)) -> Settings {
    var out = settings
    for (key, rule) in settings.exercises {
        guard let pick = rule.nextPick, pick.day == old.day, pick.session == old.session else { continue }
        out.exercises[key]?.nextPick = NextPick(weight: pick.weight, day: new.day, session: new.session)
    }
    return out
}

/// The pick that counts for `name` now, and the workout it was made in: the last one the exercise was done in before
/// today's. A machine is another one at another place, so there only the workouts at `place` count.
private func activePick(_ doc: Doc, _ settings: Settings, _ name: String, _ now: Date, place: Place,
                        calendar: Calendar) -> (weight: Double, session: Session)? {
    let key = exerciseKey(name, settings.aliases)
    guard let pick = settings.exercises[key]?.nextPick, !usesBand(settings, name), !usesTime(doc, settings, name) else { return nil }
    let free = isFreeWeight(key)
    let earlier = sessionsOf(doc, key, beforeIndex(doc, now, calendar), settings.aliases, true)
    guard let last = earlier.last(where: { free || tagsOf($0.entry).place == place }),
          pick.isFrom(last.entry, now, calendar) else { return nil }
    return (pick.weight, last)
}

/// The weight picked last time for `name` today; nil when none was, or once it was done again.
public func pickedWeight(_ doc: Doc, _ settings: Settings, _ name: String, _ now: Date, place: Place = .gym,
                         calendar: Calendar = .log) -> Double? {
    activePick(doc, settings, name, now, place: place, calendar: calendar)?.weight
}

/// The heaviest weight of `sets`, the least help for an assisted exercise. Nil when none has a number.
public func leadWeight(_ sets: [SetInput], assisted: Bool = false) -> Double? {
    let weights = sets.compactMap { $0.weight?.value }
    return assisted ? weights.min() : weights.max()
}

/// `sets` with the heaviest at `weight` and the others moved by as much, so a pyramid keeps its shape. A set without
/// a number (bodyweight, Max) stays.
func shifted(_ sets: [SetInput], to weight: Double, assisted: Bool, step: Double) -> [SetInput] {
    guard let lead = leadWeight(sets, assisted: assisted), lead != weight else { return sets }
    return sets.map { set in
        guard case let .number(w)? = set.weight else { return set }
        var out = set
        let moved = snapWeight(w + weight - lead)
        out.weight = assisted && moved <= 0 ? nil : .number(max(assisted ? 0 : min(step, w), moved))
        return out
    }
}

/// `sets` of a plan at the weight picked last time, when one was. A plan holds the numbers from the day it was made.
public func atPickedWeight(_ sets: [SetInput], _ doc: Doc, _ settings: Settings, _ name: String, _ now: Date,
                           place: Place = .gym, units: String = "lb", calendar: Calendar = .log) -> [SetInput] {
    guard let weight = pickedWeight(doc, settings, name, now, place: place, calendar: calendar) else { return sets }
    return shifted(sets, to: weight, assisted: isAssisted(exerciseKey(name, settings.aliases)),
                   step: weightStep(doc, settings, name, units: units))
}

/// Last time's sets at the weight picked for today; nil without a pick. At last time's weight the aim is one more rep,
/// as always; at another weight its reps are last time's, or what `usual`, the suggestion without a pick, has there.
func pickedSets(_ doc: Doc, _ settings: Settings, _ name: String, _ now: Date, usual: [SetInput]?, effort: Effort,
                place: Place, units: String, calendar: Calendar) -> [SetInput]? {
    guard let pick = activePick(doc, settings, name, now, place: place, calendar: calendar) else { return nil }
    let key = exerciseKey(name, settings.aliases)
    var last = counted(pick.session.sets.compactMap(SetInput.init))
    let assisted = isAssisted(key)
    guard leadWeight(last, assisted: assisted) != nil else { return nil }
    if effort != .full, last.count > 1 { last.removeLast() }
    let top = repRange(settings, name).upperBound
    let moved = shifted(last, to: pick.weight, assisted: assisted, step: weightStep(doc, settings, name, units: units))
    return moved.enumerated().map { i, set in
        if let usual, i < usual.count, usual[i].weight == set.weight { return usual[i] }
        guard set.weight == last[i].weight else { return set }
        var out = set
        out.reps = set.weight?.value == nil ? set.reps + 1 : min(top, set.reps + 1)
        return out
    }
}

/// Why the first set is heavier than last time: the same set reached the top of its range twice in a row
/// (`nextSetTarget`).
public struct Raise: Equatable, Sendable {
    public let from: SetInput
    public let to: SetInput
    /// What both times reached.
    public let reps: Int
}

/// Nil when the first set's weight was not raised, on an easier day, and when the weight was picked by hand.
public func firstSetRaise(_ doc: Doc, _ settings: Settings, _ name: String, _ now: Date, effort: Effort = .full,
                          place: Place = .gym, units: String = "lb", calendar: Calendar = .log) -> Raise? {
    guard effort == .full, !usesTime(doc, settings, name), pickedWeight(doc, settings, name, now, place: place, calendar: calendar) == nil else { return nil }
    let history = recentReferenceDays(doc, settings, name, now, place: place, calendar: calendar)
    guard history.count >= 2, let last = history.last, let set = last.sets.first,
          let before = history[history.count - 2].sets.first else { return nil }
    let key = exerciseKey(name, settings.aliases)
    // A range changed since moves the weight for its own reason.
    if let change = settings.exercises[key]?.rangeChange, last.day <= change.day { return nil }
    let top = repRange(settings, name).upperBound
    guard set.weight?.value != nil, before.weight?.value != nil, set.reps >= top, before.reps >= top,
          let next = predictedSets(doc, settings, name, now, effort: effort, place: place, units: units,
                                   calendar: calendar)?.first, next.weight != set.weight else { return nil }
    if case .band? = next.weight { return nil }
    return Raise(from: set, to: next, reps: min(set.reps, before.reps))
}
