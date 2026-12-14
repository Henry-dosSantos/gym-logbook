import Foundation

// Edits to sets already logged today, and renaming an exercise across the whole log.

private func splice(_ text: String, _ from: Int, _ to: Int, _ with: String) -> String {
    text.jsSlice(0, from) + with + text.jsSlice(to)
}

/// Replaces set number `index` (0-based, in today's order for `name`) with `set`, or removes it when `set` is nil.
/// The line holding it is rewritten as "Name-135-8/135-8/"; a line left with no sets is removed. Returns the text
/// unchanged when there is no such set, or when the line is shorthand ("3x8") or has a set the buttons cannot
/// show (no reps), since rewriting it would lose what was written.
public func editSet(_ text: String, _ name: String, _ index: Int, _ set: SetInput?, _ settings: Settings,
                    _ now: Date, calendar: Calendar = .current) -> String {
    guard let entry = todayEntry(parseDoc(text), now, calendar: calendar) else { return text }
    return editSet(text, entry: entry.index, name, index, set, settings)
}

/// `editSet` for any workout: `entry` is its position in `Doc.entries` (as `WorkoutDay.entry` gives it).
public func editSet(_ text: String, entry entryIndex: Int, _ name: String, _ index: Int, _ set: SetInput?,
                    _ settings: Settings) -> String {
    guard index >= 0 else { return text }
    let doc = parseDoc(text)
    guard doc.entries.indices.contains(entryIndex) else { return text }
    let entry = doc.entries[entryIndex]
    let key = exerciseKey(name, settings.aliases)
    var start = 0
    for line in countingLines(entry) where exerciseKey(line.name!, settings.aliases) == key {
        let sets = (line.sets ?? []).compactMap(SetInput.init)
        guard index < start + sets.count else {
            start += sets.count
            continue
        }
        guard line.shorthand == nil, sets.count == line.sets?.count else { return text }
        var edited = sets
        if let set { edited[index - start] = set } else { edited.remove(at: index - start) }
        if edited.isEmpty {
            let from = line.from > 0 ? line.from - 1 : line.from
            let to = line.from > 0 ? line.to : min(line.to + 1, text.jsLength)
            return splice(text, from, to, "")
        }
        let written = line.name!.isEmpty ? cleanExerciseName(name) : line.name!
        let new = written + "-" + edited.map(\.logText).joined(separator: "/") + "/"
        return splice(text, line.from, line.to, new)
    }
    return text
}

/// Renames an exercise everywhere in the log: every line whose name has the same key as `from` gets `to` in its
/// place (continuation lines carry no name and follow along). A line whose name is not written plainly at its
/// start is left alone. If `to` is the name of another exercise, the two become one. Returns the text unchanged
/// when `to` is empty after cleaning.
public func renameExercise(_ text: String, from: String, to: String, _ settings: Settings) -> String {
    let name = cleanExerciseName(to)
    guard !name.isEmpty else { return text }
    let key = exerciseKey(from, settings.aliases)
    let doc = parseDoc(text)
    var out = text
    for line in doc.lines.reversed() {
        guard line.kind == .exercise, !line.inherited, let old = line.name, !old.isEmpty,
              exerciseKey(old, settings.aliases) == key else { continue }
        let lead = line.text.utf16.prefix(while: { $0 == 0x20 || $0 == 0x09 }).count
        guard line.text.jsSlice(lead).hasPrefix(old) else { continue }
        let from = line.from + lead
        out = splice(out, from, from + old.jsLength, name)
    }
    return out
}

/// Removes a whole workout: its date line and every line up to the next date line. Returns the text unchanged when
/// there is no such entry.
public func deleteWorkout(_ text: String, entry entryIndex: Int) -> String {
    let doc = parseDoc(text)
    guard doc.entries.indices.contains(entryIndex) else { return text }
    let entry = doc.entries[entryIndex]
    let from = entry.dateLine.from
    let last = entry.lines.last ?? entry.dateLine
    let to = min(last.to + 1, text.jsLength)
    return splice(text, from, to, "")
}

// MARK: - Past workouts

/// One workout in the log, for the calendar: its date (the year worked out when the date line has none), day type,
/// and each exercise with its sets.
public struct WorkoutDay: Equatable, Sendable {
    /// Position in `Doc.entries`.
    public let entry: Int
    public let year: Int
    public let month: Int
    public let day: Int
    public let dayName: String?
    public let exercises: [TodayExercise]
}

/// Every workout with at least one set, oldest first. A date written without a year ("12/2") takes the year of
/// the workout after it, one less when it falls later in the year than that one (the log runs oldest first); the
/// last one takes `now`'s year, or the one before if it would be in the future.
public func workoutDays(_ doc: Doc, _ settings: Settings, _ now: Date, calendar: Calendar = .current) -> [WorkoutDay] {
    let today = calendar.dateComponents([.year, .month, .day], from: now)
    var later = (year: today.year ?? 2026, month: today.month ?? 12, day: today.day ?? 31)
    var out: [WorkoutDay] = []
    for entry in doc.entries.reversed() {
        let year: Int
        if let y = entry.year {
            year = y
        } else {
            year = (entry.month, entry.day) > (later.month, later.day) ? later.year - 1 : later.year
        }
        later = (year, entry.month, entry.day)
        let exercises = exercisesOf(entry, settings)
        if exercises.isEmpty { continue }
        out.append(WorkoutDay(entry: entry.index, year: year, month: entry.month, day: entry.day,
                              dayName: entry.dayRaw, exercises: exercises))
    }
    return out.reversed()
}

/// An entry's exercises in order, lines of the same exercise merged.
func exercisesOf(_ entry: Entry, _ settings: Settings) -> [TodayExercise] {
    var order: [String] = []
    var names: [String: String] = [:]
    var sets: [String: [SetInput]] = [:]
    for line in countingLines(entry) {
        let key = exerciseKey(line.name!, settings.aliases)
        if names[key] == nil {
            order.append(key)
            names[key] = line.name!
        }
        sets[key, default: []] += (line.sets ?? []).compactMap(SetInput.init)
    }
    return order.map { TodayExercise(key: $0, name: names[$0]!, sets: sets[$0]!) }
}
