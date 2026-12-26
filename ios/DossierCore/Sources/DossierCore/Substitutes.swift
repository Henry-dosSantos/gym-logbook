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
    let ranked = same.enumerated().map { (at: $0.offset, name: $0.element, shared: movementWords($0.element).intersection(words).count) }
        .sorted { $0.shared != $1.shared ? $0.shared > $1.shared : $0.at < $1.at }
    var out: [Substitute] = []
    for item in ranked where out.count < limit {
        let sessions = sessionsOf(doc, exerciseKey(item.name, settings.aliases), doc.entries.count, settings.aliases, true)
        guard let session = sessions.last, let set = session.sets.compactMap(SetInput.init).last else { continue }
        out.append(Substitute(name: item.name, last: set, day: loggedDay(session.entry, now, calendar)))
    }
    return out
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
