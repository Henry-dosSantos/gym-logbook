import Foundation

/// The workouts Today offers, in the user's own order, once they have changed the list. Until then the app picks them
/// from the log (`dayChoices`) and there is no `DayList`. It only says what is offered: removing a name never touches
/// the log.
public struct DayList: Codable, Equatable, Sendable {
    /// What is offered, in order.
    public private(set) var names: [String]
    /// What the user took off, newest first, to put back with one tap.
    public private(set) var removed: [String]
    /// Every workout key that was in the log or on the list when the list was last changed. A workout logged for the
    /// first time after that isn't here, so it joins the list by itself; an old one stays off.
    public private(set) var known: Set<String>

    public init(names: [String], removed: [String] = [], known: Set<String> = []) {
        self.names = []
        self.removed = []
        self.known = known
        for name in names { add(name) }
        for name in removed.reversed() where !contains(name) { putAway(name) }
    }

    public func contains(_ name: String) -> Bool { Self.index(of: name, in: names) != nil }

    /// Whether `name` is kept off the list, for a name that is not on it.
    public func leavesOut(_ name: String) -> Bool {
        guard let key = normalizeDay(name).key else { return false }
        return !contains(name) && (known.contains(key) || Self.index(of: name, in: removed) != nil)
    }

    /// Puts `name` at the end of the list; one already there stays where it is. A rest day is not a workout.
    public mutating func add(_ name: String) {
        guard let key = normalizeDay(name).key, !isRestDay(name), !contains(name) else { return }
        names.append(name)
        removed.removeAll { Self.same($0, name) }
        known.insert(key)
    }

    /// Takes `name` off. The last one stays, so Today always has a workout to start.
    public mutating func remove(_ name: String) {
        guard names.count > 1, let i = Self.index(of: name, in: names) else { return }
        putAway(names.remove(at: i))
    }

    public mutating func move(_ name: String, to place: Int) {
        guard let from = Self.index(of: name, in: names) else { return }
        let moved = names.remove(at: from)
        names.insert(moved, at: min(max(0, place), names.count))
    }

    /// Follows a rename or a merge of `old` into `new`.
    public mutating func rename(_ old: String, to new: String) {
        guard let from = normalizeDay(old).key, let key = normalizeDay(new).key, from != key else { return }
        names = renamedDays(names, from: old, to: new, once: true)
        let listed = names
        removed.removeAll { name in Self.same(name, old) || listed.contains { Self.same($0, name) } }
        known.formUnion([from, key])
    }

    /// Remembers what the log holds now (see `known`).
    public mutating func learn(_ doc: Doc) { known.formUnion(doc.entries.compactMap(\.dayKey)) }

    private mutating func putAway(_ name: String) {
        guard let key = normalizeDay(name).key else { return }
        removed.removeAll { Self.same($0, name) }
        removed.insert(name, at: 0)
        known.insert(key)
    }

    private static func index(of name: String, in names: [String]) -> Int? { names.firstIndex { same($0, name) } }

    /// The same workout: the same name as the log reads it, or two names of the same studio class.
    static func same(_ a: String, _ b: String) -> Bool {
        guard let key = normalizeDay(a).key else { return false }
        return key == normalizeDay(b).key || (classActivity(a) != nil && classActivity(a) == classActivity(b))
    }
}

/// `dayChoices` through the user's list: the listed workouts, likeliest first, then the listed ones never logged.
/// Workouts new since the list was changed stay in. With no list, the usual ones without `hidden` (day keys).
/// Cardio and classes nobody logged yet are left to `offeredDays`.
public func listedChoices(_ doc: Doc, split: [String]?, list: DayList?, hidden: [String] = []) -> [DayChoice] {
    guard let list else { return dayChoices(doc, split: split).filter { !hidden.contains($0.key) } }
    let all = dayChoices(doc, split: split, limit: .max)
    let usual = Set(all.prefix(6).map(\.key))
    var out = all.filter { list.contains($0.name) || (usual.contains($0.key) && !list.leavesOut($0.name)) }
    for name in list.names where !isActivityDay(name) {
        guard let key = normalizeDay(name).key, !out.contains(where: { $0.key == key }) else { continue }
        out.append(DayChoice(key: key, name: name, last: nil, exerciseCount: 0))
    }
    return out
}

/// What Today's name list and its swipe go through, in order. With no list: `choices`, then Cardio and the studio
/// classes. With one: its order; a choice that isn't on it (today's plan, a new workout) goes first when it is the one
/// Today opens on, else last.
public func offeredDays(_ choices: [DayChoice], list: DayList?, hidden: [String] = []) -> [DayChoice] {
    var rest = choices.filter { !isRestDay($0.name) }
    guard let list else {
        if !rest.contains(where: { isCardioDay($0.name) }), !hidden.contains("cardio") {
            rest.append(DayChoice(key: "cardio", name: "Cardio", last: nil, exerciseCount: 0))
        }
        for activity in [CardioActivity.solidCore, .pilates] where !rest.contains(where: { classActivity($0.name) == activity }) {
            let key = normalizeDay(activity.title).key ?? activity.rawValue
            if !hidden.contains(key) { rest.append(DayChoice(key: key, name: activity.title, last: nil, exerciseCount: 0)) }
        }
        return rest
    }
    let listed = list.names.compactMap { name -> DayChoice? in
        guard let key = normalizeDay(name).key else { return nil }
        return rest.first { DayList.same($0.name, name) } ?? DayChoice(key: key, name: name, last: nil, exerciseCount: 0)
    }
    let extra = rest.filter { !list.contains($0.name) }
    guard let first = rest.first, extra.first == first else { return listed + extra }
    return [first] + listed + extra.dropFirst()
}

/// The rotation without the workouts the user took off the list, so none of them comes up as the next workout. Nil:
/// nothing was taken off it, go on as before. Never empty: with the whole rotation gone, the list itself goes round.
public func rotationWithout(_ doc: Doc, split: [String]?, list: DayList?, hidden: [String] = []) -> [String]? {
    if list == nil, hidden.isEmpty { return nil }
    let cycle = rotationCycle(doc, split: split, rotated: false)
    let kept = cycle.filter { name in
        if let list { return !list.leavesOut(name) }
        return !hidden.contains(normalizeDay(name).key ?? "")
    }
    if kept.count == cycle.count { return nil }
    if !kept.isEmpty { return kept }
    return list.flatMap { l in
        let workouts = l.names.filter { !isActivityDay($0) }
        return workouts.isEmpty ? l.names : workouts
    }
}
