import Foundation

// An exercise a workout did not get to, done once in the next workout: rows left on Pull, done on Push on Monday. It is
// a guest there. Push never learns it, however often that happens, and Pull counts it as done, so it stays on Pull. Its
// sets are sets like any other: they count for the exercise's weights, records and goals. No UIKit.

/// An exercise brought along from another workout, on the plan of the day it was put on.
public struct Carried: Codable, Equatable, Hashable, Sendable {
    public var name: String
    /// The workout it was left in.
    public var dayName: String
    public var from: DayDate
    /// Which workout of that day (`Entry.session`).
    public var session: Int

    public init(name: String, dayName: String, from: DayDate, session: Int) {
        self.name = name
        self.dayName = dayName
        self.from = from
        self.session = session
    }
}

/// A carried exercise that was done, and the workout it was done in.
public struct Guest: Codable, Equatable, Hashable, Sendable {
    public var carried: Carried
    public var day: DayDate
    public var session: Int

    public init(carried: Carried, day: DayDate, session: Int) {
        self.carried = carried
        self.day = day
        self.session = session
    }
}

extension Entry {
    /// The date as written: one without a year is of any year.
    fileprivate func isOn(_ date: DayDate, _ session: Int) -> Bool {
        month == date.month && day == date.day && self.session == session && (year ?? date.year) == date.year
    }
}

/// The exercises (keys) that were guests in `entry`.
public func guestKeys(_ settings: Settings, in entry: Entry) -> Set<String> {
    guard let guests = settings.guests, !guests.isEmpty else { return [] }
    return Set(guests.lazy.filter { entry.isOn($0.day, $0.session) }.map { exerciseKey($0.carried.name, settings.aliases) })
}

/// The guests of `entry` as they were carried there.
public func guests(_ settings: Settings, in entry: Entry) -> [Carried] {
    (settings.guests ?? []).filter { entry.isOn($0.day, $0.session) }.map(\.carried)
}

/// The counting lines of the exercises that belong to the workout's own day: what the day is learned from.
func ownLines(_ entry: Entry, _ settings: Settings) -> [Line] {
    let away = guestKeys(settings, in: entry)
    guard !away.isEmpty else { return countingLines(entry) }
    return countingLines(entry).filter { !away.contains(exerciseKey($0.name!, settings.aliases)) }
}

/// What `entry` left and was done elsewhere since, in one of the first `before` workouts.
func doneElsewhere(_ doc: Doc, _ settings: Settings, _ entry: Entry, before: Int) -> [String] {
    (settings.guests ?? []).filter { guest in
        entry.isOn(guest.carried.from, guest.carried.session)
            && doc.cache.groups(doc, settings.aliases)[exerciseKey(guest.carried.name, settings.aliases)]?
                .contains { $0.entry.index < before && $0.entry.index > entry.index && $0.entry.isOn(guest.day, guest.session) } == true
    }.map(\.carried.name)
}

/// `settings` with every carried exercise of `carried` that is logged in `entry` marked as a guest there. In a workout of
/// the day it was left in, it is at home.
public func markingGuests(_ settings: Settings, _ carried: [Carried], in entry: Entry, _ now: Date,
                          calendar: Calendar = .log) -> Settings {
    guard !carried.isEmpty else { return settings }
    let known = guestKeys(settings, in: entry)
    let logged = Set(countingLines(entry).map { exerciseKey($0.name!, settings.aliases) })
    let new = carried.filter {
        let key = exerciseKey($0.name, settings.aliases)
        return logged.contains(key) && !known.contains(key) && normalizeDay($0.dayName).key != entry.dayKey
    }
    guard !new.isEmpty else { return settings }
    var out = settings
    out.guests = (settings.guests ?? []) + new.map {
        Guest(carried: $0, day: loggedDay(entry, now, calendar), session: entry.session)
    }
    return out
}

/// `settings` after a workout was moved: its guests go along, and so does what it left.
public func movingGuests(_ settings: Settings, from old: (day: DayDate, session: Int),
                         to new: (day: DayDate, session: Int)) -> Settings {
    guard let guests = settings.guests else { return settings }
    var out = settings
    out.guests = guests.map { guest in
        var guest = guest
        if guest.day == old.day, guest.session == old.session { (guest.day, guest.session) = new }
        if guest.carried.from == old.day, guest.carried.session == old.session {
            (guest.carried.from, guest.carried.session) = new
        }
        return guest
    }
    return out
}

extension PlannedWorkout {
    /// Where the exercise was left, when it is on this plan for once.
    public func carried(_ name: String, _ aliases: [[String]]) -> Carried? {
        guard let carried, !carried.isEmpty else { return nil }
        let key = exerciseKey(name, aliases)
        return carried.first { exerciseKey($0.name, aliases) == key }
    }

    /// With `exercises` at the end, for once: they were left in the workout `from` says. One the plan has already stays
    /// as it is.
    public func carrying(_ exercises: [PlannedExercise], from dayName: String, on day: DayDate, session: Int,
                         _ aliases: [[String]]) -> PlannedWorkout {
        var out = self
        for ex in exercises where out.exercise(ex.name, aliases) == nil {
            out.exercises.append(ex)
            out.carried = (out.carried ?? []) + [Carried(name: ex.name, dayName: dayName, from: day, session: session)]
        }
        return out
    }

    /// Without the carried exercises that pass.
    public func dropping(_ aliases: [[String]], where test: (Carried) -> Bool) -> PlannedWorkout {
        guard let carried, carried.contains(where: test) else { return self }
        let gone = Set(carried.filter(test).map { exerciseKey($0.name, aliases) })
        var out = self
        out.exercises.removeAll { gone.contains(exerciseKey($0.name, aliases)) }
        let left = carried.filter { !test($0) }
        out.carried = left.isEmpty ? nil : left
        return out
    }
}

/// `plans` without the carried exercises that were done since, in whatever workout.
public func plansWithoutDoneCarries(_ plans: [DayDate: PlannedWorkout], _ doc: Doc, _ settings: Settings, _ now: Date,
                                    calendar: Calendar = .log) -> [DayDate: PlannedWorkout] {
    guard plans.values.contains(where: { $0.carried?.isEmpty == false }) else { return plans }
    let groups = doc.cache.groups(doc, settings.aliases)
    let today = DayDate(now, calendar: calendar)
    return plans.mapValues { plan in
        // Today's own workout may be the one it is done in.
        guard plan.date > today else { return plan }
        return plan.dropping(settings.aliases) { carried in
            guard let last = groups[exerciseKey(carried.name, settings.aliases)]?.last?.entry else { return false }
            // The same workout counts too: gone back to after all.
            let day = loggedDay(last, now, calendar)
            return day > carried.from || (day == carried.from && last.session >= carried.session)
        }
    }
}
