import Foundation

/// One of the user's own exercises to do in place of another, with the set done last on it.
public struct Substitute: Equatable, Sendable {
    public let name: String
    public let last: SetInput
    /// When that was, for the row's "Oct 11".
    public let day: DayDate

    public init(name: String, last: SetInput, day: DayDate) {
        self.name = name
        self.last = last
        self.day = day
    }
}

/// The user's exercises for the same muscle as `name`, for when its machine is taken: those that are the same movement
/// first (another row for a row), each group in the order of `names`. Only ones done before, by body part (`bodyPart`),
/// and none at all where the name does not say what it works.
public func substitutes(_ doc: Doc, _ settings: Settings, for name: String, among names: [String],
                        excluding skipped: Set<String> = [], limit: Int = 5, _ now: Date,
                        calendar: Calendar = .log) -> [Substitute] {
    let part = bodyPart(name), own = exerciseKey(name, settings.aliases), words = movementWords(name)
    guard part != .other, limit > 0 else { return [] }
    var seen = skipped
    seen.insert(own)
    let same = names.filter { bodyPart($0) == part && seen.insert(exerciseKey($0, settings.aliases)).inserted }
    typealias Ranked = (at: Int, name: String, shared: Int)
    let counted: [Ranked] = same.enumerated().map { at, name -> Ranked in
        (at: at, name: name, shared: movementWords(name).intersection(words).count)
    }
    let ranked: [Ranked] = counted.sorted { (a: Ranked, b: Ranked) -> Bool in
        a.shared != b.shared ? a.shared > b.shared : a.at < b.at
    }
    var out: [Substitute] = []
    for item in ranked where out.count < limit {
        let sessions = sessionsOf(doc, exerciseKey(item.name, settings.aliases), doc.entries.count, settings.aliases, true)
        guard let session = sessions.last, let set = session.sets.compactMap(SetInput.init).last else { continue }
        out.append(Substitute(name: item.name, last: set, day: loggedDay(session.entry, now, calendar)))
    }
    return out
}

/// What a lift never done before can start from: the last set of the closest one that has a weight and reps. Only the same
/// movement (a curl for a curl): a squat's weight says nothing about a leg extension. An assisted lift, whose number is
/// help, goes only with another one, and a weight in each hand only with a lift that is done so.
public func closestLift(_ doc: Doc, _ settings: Settings, to name: String, _ now: Date, calendar: Calendar = .log) -> Substitute? {
    let words = movementWords(name), assisted = isAssisted(name), each = supportsEach(name, doc: doc, settings)
    let alike = allExercises(doc, settings).filter {
        cardioSpec($0) == nil && isAssisted($0) == assisted && !movementWords($0).isDisjoint(with: words)
    }
    return substitutes(doc, settings, for: name, among: alike, now, calendar: calendar).first {
        ($0.last.weight?.value ?? 0) > 0 && $0.last.count > 0 && (each || !$0.last.pair)
    }
}

/// What to add to a workout called `day`: the exercises done on it in its last 12 workouts, those done most often first
/// (ties: the latest first), each with the set done last on it, on whatever day that was. Done there only once is not
/// usual, unless the day is new. One moved there from a workout before it (`Guest`) isn't of this day.
public func usualOn(_ doc: Doc, _ settings: Settings, day: String, _ now: Date, calendar: Calendar = .log) -> [Substitute] {
    guard let dayKey = normalizeDay(day).key else { return [] }
    let workouts = latestWorkouts(doc, doc.entries.count, 12) { $0.dayKey == dayKey && !ownLines($0, settings).isEmpty }
    var count: [String: Int] = [:], names: [String: String] = [:], latest: [String: Int] = [:]
    for entry in workouts {
        var seen = Set<String>()
        for line in ownLines(entry, settings) {
            guard let name = line.name else { continue }
            let key = exerciseKey(name, settings.aliases)
            guard seen.insert(key).inserted else { continue }
            count[key, default: 0] += 1
            if latest[key].map({ $0 < entry.index }) ?? true {
                latest[key] = entry.index
                names[key] = name
            }
        }
    }
    let least = workouts.count < 4 ? 1 : 2
    let ranked = count.filter { $0.value >= least }.keys.sorted { a, b in
        if count[a]! != count[b]! { return count[a]! > count[b]! }
        return latest[a]! != latest[b]! ? latest[a]! > latest[b]! : a < b
    }
    return ranked.compactMap { key in
        let sessions = sessionsOf(doc, key, doc.entries.count, settings.aliases, true)
        guard let session = sessions.last, let set = session.sets.compactMap(SetInput.init).last else { return nil }
        return Substitute(name: names[key]!, last: set, day: loggedDay(session.entry, now, calendar))
    }
}

/// `names` without those that are only another way of doing one of `listed`: no "Calf Raises" for someone whose workout
/// has "Seated Calf Raises" (`related`, for the same muscle: "Leg Curls" don't rule out "Curls"). A name that is listed
/// itself stays.
public func leavingOutAlike(_ names: [String], listed: [String], _ aliases: [[String]]) -> [String] {
    let lifts = listed.filter { cardioSpec($0) == nil }
    let keys = Set(lifts.map { exerciseKey($0, aliases) })
    return names.filter { name in
        if keys.contains(exerciseKey(name, aliases)) { return true }
        let part = bodyPart(name)
        return !lifts.contains { lift in
            let other = bodyPart(lift)
            return (part == other || part == .other || other == .other) && related(name, lift)
        }
    }
}

/// The words of a name that say what the movement is: "underhand rows" is a row. How it is held, what it is done with and
/// where the body is leave it the same movement.
private func movementWords(_ name: String) -> Set<String> {
    let plain = normName(name).replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "'", with: "")
    return Set(plain.split { !$0.isLetter }.map { word -> String in
        let word = String(word)
        return word.count > 3 && word.hasSuffix("s") && !word.hasSuffix("ss") ? String(word.dropLast()) : word
    }.filter { $0.count > 2 && !heldWords.contains($0) })
}

private let heldWords: Set<String> = [
    "machine", "cable", "barbell", "dumbbell", "dumbell", "smith", "rope", "bar", "band", "plate", "weighted", "assisted",
    "single", "one", "arm", "seated", "standing", "lying", "incline", "decline", "flat", "bent", "over", "chest", "supported",
    "support", "wide", "close", "narrow", "neutral", "grip", "underhand", "overhand", "reverse", "high", "low", "the", "and",
    "with", "leg", "back", "shoulder", "horizontal", "vertical", "gym", "home",
]
