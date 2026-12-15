import Foundation

// What a lifter needs between sets, read off the log. The Live Activity shows it. Rest timing lives in RestClock:
// the document has no timestamps, so the clock starts when the completed-set count changes.

public struct WorkoutGlance: Equatable, Sendable {
    public var exercise: String
    /// Sets on this line that have reps (a weight still being typed does not count).
    public var setCount: Int
    /// The set just completed, e.g. "225 × 5". Empty when nothing is completed.
    public var lastDetail: String
    /// What to load next, e.g. "205 × 8". From history when there is some, else the set just done.
    public var nextTarget: String

    public init(exercise: String, setCount: Int, lastDetail: String, nextTarget: String) {
        self.exercise = exercise
        self.setCount = setCount
        self.lastDetail = lastDetail
        self.nextTarget = nextTarget
    }
}

/// The countdown for one rest. `end` is `start` plus the rest length, so a settings change moves the end
/// without restarting the rest.
public struct RestClock: Equatable, Sendable {
    public var exercise: String
    public var setCount: Int
    public var start: Date
    public var end: Date

    public init(exercise: String, setCount: Int, start: Date, end: Date) {
        self.exercise = exercise
        self.setCount = setCount
        self.start = start
        self.end = end
    }
}

/// The exercise being logged in the active entry (today, or yesterday before 4 am — the same window as
/// suggestions). Nil when there is nothing to put on the Lock Screen.
public func workoutGlance(
    _ doc: Doc,
    _ cursor: Int?,
    _ now: Date,
    _ settings: Settings = defaultSettings,
    _ calendar: Calendar = .current
) -> WorkoutGlance? {
    guard let entry = doc.entries.last(where: { isActive($0, now, calendar) }) else { return nil }
    guard let line = glanceLine(doc, entry, cursor), let name = line.name, !name.isEmpty else { return nil }
    let done = completeSets(line)
    let last = done.last.map(formatSet) ?? ""
    return WorkoutGlance(
        exercise: name,
        setCount: done.count,
        lastDetail: last,
        nextTarget: nextTarget(doc, entry, line, name, done, settings)
    )
}

/// Keeps the current rest while the same exercise still has the same number of completed sets.
/// A new set, or a different exercise, starts a new rest. No completed set means no rest.
public func restClock(previous: RestClock?, glance: WorkoutGlance, now: Date, duration: TimeInterval) -> RestClock? {
    guard glance.setCount > 0 else { return nil }
    let length = max(0, duration)
    if let previous, previous.exercise == glance.exercise, previous.setCount == glance.setCount {
        return RestClock(
            exercise: previous.exercise,
            setCount: previous.setCount,
            start: previous.start,
            end: previous.start.addingTimeInterval(length)
        )
    }
    return RestClock(exercise: glance.exercise, setCount: glance.setCount, start: now, end: now.addingTimeInterval(length))
}

// MARK: - Reading the line

private func glanceLine(_ doc: Doc, _ entry: Entry, _ cursor: Int?) -> Line? {
    if let cursor, let line = lineContaining(doc, cursor),
       entry.lines.contains(where: { $0 === line }),
       line.kind == .exercise, let name = line.name, !name.isEmpty {
        return line
    }
    return entry.lines.last { $0.kind == .exercise && !($0.name ?? "").isEmpty }
}

private func lineContaining(_ doc: Doc, _ pos: Int) -> Line? {
    guard let last = doc.lines.last else { return nil }
    let p = max(0, min(pos, doc.length))
    for line in doc.lines where p >= line.from && p <= line.to { return line }
    return last
}

/// A set counts once it has reps. The weight of the next set, half typed, does not.
private func completeSets(_ line: Line) -> [SetEntry] {
    (line.sets ?? []).filter { $0.reps != nil || $0.seconds != nil }
}

private func nextTarget(
    _ doc: Doc,
    _ entry: Entry,
    _ line: Line,
    _ name: String,
    _ done: [SetEntry],
    _ settings: Settings
) -> String {
    let key = exerciseKey(name, settings.aliases)
    let sessions = sessionsOf(doc, key, entry.index, settings.aliases, true)
    let opts = settings.exercises[key] ?? ExerciseSetting()
    let suggested = suggestWeight(sessions, done.count + 1, opts, settings.defaults)
    let history = sessions.last.flatMap { done.count < $0.sets.count ? $0.sets[done.count] : nil }
    let reps = (history ?? done.last).flatMap(repsText)
    if let suggested {
        return joinLoad(suggested, reps)
    }
    if let last = done.last, !formatSet(last).isEmpty { return formatSet(last) }
    if let shorthand = line.shorthand { return formatShorthand(shorthand) }
    return ""
}

private func repsText(_ set: SetEntry) -> String? {
    if let seconds = set.seconds { return jsNumber(seconds) + "s" }
    if let reps = set.reps { return jsNumber(reps) }
    return nil
}

private func formatSet(_ set: SetEntry) -> String {
    let load: String? = {
        switch set.weight {
        case .max: return "max"
        case let .number(n): return jsNumber(n) + (set.pair ? "s" : "")
        case nil: return nil
        }
    }()
    return joinLoad(load, repsText(set))
}

private func joinLoad(_ load: String?, _ reps: String?) -> String {
    switch (load, reps) {
    case let (l?, r?): return "\(l) × \(r)"
    case let (l?, nil): return l
    case let (nil, r?): return r
    default: return ""
    }
}

private func formatShorthand(_ shorthand: Shorthand) -> String {
    let sets = shorthand.sets.map(String.init) ?? ""
    let reps: String = {
        guard let min = shorthand.repsMin else { return "" }
        if let max = shorthand.repsMax, max != min { return "\(min)–\(max)" }
        return "\(min)"
    }()
    if sets.isEmpty { return reps }
    if reps.isEmpty { return sets }
    return "\(sets) × \(reps)"
}
