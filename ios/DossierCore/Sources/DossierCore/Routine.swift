import Foundation

// What a workout lists before anything is logged, learned from the user's own log. No UIKit.

/// The exercises of a day type, and the ones it could also hold.
public struct Routine: Equatable, Sendable {
    /// Listed when the workout opens, in the order they are done.
    public let list: [String]
    /// Done on this day lately but not part of it (any more, or not yet): offered under the list, never in it.
    public let extras: [String]

    public init(list: [String], extras: [String]) {
        self.list = list
        self.extras = extras
    }

    static let empty = Routine(list: [], extras: [])
}

/// The most extras offered at once.
public let routineExtras = 3

/// The exercises of one workout that a list can hold, once each, in order.
private struct Done {
    var order: [String] = []
    var names: [String: String] = [:]
    var keys: Set<String> { Set(order) }
}

/// What a day type holds at `place`, going by its workouts there (by its workouts anywhere until it has one there).
/// It takes two in a row to change it: an exercise skipped once stays, skipped twice in a row it leaves; one done once
/// is an extra, done twice in a row it joins. The first workout of a day is its list.
///
/// Someone who goes back and forth between versions of a day (Push A, Push B) gets the version whose turn it is, and
/// two in a row are counted within that version (`versions`).
///
/// An exercise marked as one that couldn't be done (`NotDone`) counts as done here when the workout before had it: a
/// machine that is taken two weeks in a row doesn't take it off the day.
///
/// An exercise left out and done in the next workout instead (`Guest`) counts as done here, and not as done there.
///
/// Nil when the day was never done. An empty list when all it ever had was planks or carries (see `measuredLastTime`).
/// `unavailable` (exercise keys) are what the place has no equipment for; the gym has everything.
func routine(_ doc: Doc, _ settings: Settings, dayKey: String, before: Int, place: Place = .gym,
             unavailable: Set<String> = []) -> Routine? {
    doc.cache.earlier(before, .routine(day: dayKey, place: place, unavailable: unavailable, aliasIndex(settings.aliases),
                                        guests: settings.guests ?? [])) {
        workedOutRoutine(doc, settings, dayKey: dayKey, before: before, place: place, unavailable: unavailable)
    }
}

private func workedOutRoutine(_ doc: Doc, _ settings: Settings, dayKey: String, before: Int, place: Place,
                              unavailable: Set<String>) -> Routine? {
    let aliases = settings.aliases

    var measured: [String: Bool] = [:]
    func done(_ entry: Entry) -> Done {
        var out = Done()
        for line in ownLines(entry, settings) {
            guard let name = line.name else { continue }
            let key = exerciseKey(name, aliases)
            if out.names[key] != nil || (place != .gym && unavailable.contains(key)) { continue }
            let skip = measured[key] ?? measuredLastTime(doc, key, before, aliases)
            measured[key] = skip
            if skip { continue }
            out.order.append(key)
            out.names[key] = name
        }
        return out
    }
    let all = latestWorkouts(doc, before, 100) { $0.dayKey == dayKey && !$0.counting.isEmpty }
    guard !all.isEmpty else { return nil }
    /// The newest workouts that have anything to list, newest first. Two years of a day done weekly is plenty.
    func newest(_ entries: [Entry]) -> [Done] {
        var out: [Done] = []
        for entry in entries {
            var workout = done(entry)
            guard !workout.order.isEmpty else { continue }
            // What it left and was done elsewhere, where it stood the time before.
            let missed = notDone(entry, settings).map(\.name).filter { out.last?.names[exerciseKey($0, aliases)] != nil }
            for name in doneElsewhere(doc, settings, entry, before: before) + missed {
                let key = exerciseKey(name, aliases)
                guard workout.names[key] == nil, place == .gym || !unavailable.contains(key) else { continue }
                let earlier = out.last?.order ?? []
                var at = workout.order.count
                if let i = earlier.firstIndex(of: key) {
                    at = earlier[..<i].reversed().lazy.compactMap { workout.order.firstIndex(of: $0) }.first.map { $0 + 1 } ?? 0
                }
                workout.order.insert(key, at: at)
                workout.names[key] = name
            }
            out.append(workout)
        }
        return out.reversed()
    }

    var past = newest(latestWorkouts(doc, before, 100) { $0.dayKey == dayKey && !$0.counting.isEmpty && $0.tags.place == place })
    if past.isEmpty { past = newest(all) }
    guard !past.isEmpty else { return .empty }

    // The turn that comes next: with two versions, every other workout, starting with the one before the last.
    let turns = versions(past.map(\.keys))
    let mine = stride(from: turns - 1, to: past.count, by: turns).map { past[$0] }

    let last = mine[0]
    // Two in a row settle it, so the list can only hold what one of the last two workouts had.
    let previous = mine.count > 1 ? mine[1] : Done()
    func belongs(_ key: String) -> Bool {
        for i in 0..<(mine.count - 1) {
            let now = mine[i].names[key] != nil
            if now == (mine[i + 1].names[key] != nil) { return now }
        }
        return mine[mine.count - 1].names[key] != nil
    }
    var list = last.order.filter(belongs)
    // One skipped last time goes back where it was: after the exercise it used to follow.
    for (i, key) in previous.order.enumerated() where last.names[key] == nil && belongs(key) {
        let after = previous.order[..<i].reversed().lazy.compactMap { list.firstIndex(of: $0) }.first
        list.insert(key, at: after.map { $0 + 1 } ?? 0)
    }

    // Extras: from the last few workouts, the ones done most first, then the latest.
    var count: [String: Int] = [:]
    var seen: [String] = []
    var names: [String: String] = [:]
    for workout in past.prefix(max(6, turns * 2)) {
        for key in workout.order {
            if count[key] == nil { seen.append(key); names[key] = workout.names[key] }
            count[key, default: 0] += 1
        }
    }
    for key in list where names[key] == nil { names[key] = last.names[key] ?? previous.names[key] }
    let extras = seen.enumerated().filter { !list.contains($0.element) }
        .sorted { count[$0.element]! != count[$1.element]! ? count[$0.element]! > count[$1.element]! : $0.offset < $1.offset }
        .prefix(routineExtras).map { names[$0.element]! }
    return Routine(list: list.map { names[$0]! }, extras: extras)
}

/// How many versions of a day the user goes round (1 when it is always about the same workout), newest first: 2 when
/// each of the last workouts is much more like the one two back than like the one just before it. Looking at eight of
/// them, so one odd day neither starts nor ends it.
private func versions(_ workouts: [Set<String>]) -> Int {
    func alike(_ step: Int) -> Double? {
        let recent = Array(workouts.prefix(8 + step))
        // Seen to repeat at least twice.
        guard recent.count >= step + 2 else { return nil }
        let pairs = (0..<(recent.count - step)).map { i -> Double in
            Double(recent[i].intersection(recent[i + step]).count) / Double(recent[i].union(recent[i + step]).count)
        }
        return pairs.reduce(0, +) / Double(pairs.count)
    }
    guard let one = alike(1) else { return 1 }
    var best = (step: 1, alike: one + 0.25)
    for step in 2...3 {
        if let a = alike(step), a > best.alike { best = (step, a) }
    }
    return best.step
}
