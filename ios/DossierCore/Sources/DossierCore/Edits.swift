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
                    _ now: Date, calendar: Calendar = .log) -> String {
    guard let entry = todayEntry(parseDoc(text), now, calendar: calendar) else { return text }
    return editSet(text, entry: entry.index, name, index, set, settings)
}

/// `editSet` for any workout: `entry` is its position in `Doc.entries` (as `WorkoutDay.entry` gives it).
public func editSet(_ text: String, entry entryIndex: Int, _ name: String, _ index: Int, _ set: SetInput?,
                    _ settings: Settings) -> String {
    rewriteSet(text, entryIndex, name, index, settings) { sets, notes, i in
        if let set { sets[i] = set } else {
            sets.remove(at: i)
            notes.remove(at: i)
        }
    }
}

/// Writes `note` on set `index` (0-based, in that workout's order for `name`); an empty note removes it. The note
/// is kept in brackets after the set ("290-3 (paused)/"), which the parser ignores.
public func setSetNote(_ text: String, entry entryIndex: Int, _ name: String, _ index: Int, _ note: String,
                       _ settings: Settings) -> String {
    let clean = cleanNote(note)
    // The set's RPE is kept in the same brackets ("@8; paused"); writing the note never drops it.
    return rewriteSetNote(text, entry: entryIndex, name, index, settings) { old in
        RPE.join(RPE.split(old).rpe, clean.isEmpty ? nil : clean)
    }
}

/// Rewrites the whole bracketed note on set `index` (RPE and words together) from what it was.
func rewriteSetNote(_ text: String, entry entryIndex: Int, _ name: String, _ index: Int, _ settings: Settings,
                    _ change: (String?) -> String?) -> String {
    rewriteSet(text, entryIndex, name, index, settings) { _, notes, i in
        notes[i] = change(notes[i])
    }
}

/// An exercise line as the buttons write it: "Name (note)-135-8 (paused)/135-8/".
private func writeLine(_ name: String, note: String?, _ sets: [String], _ notes: [String?]) -> String {
    let head = name + (note.map { " (\($0))" } ?? "")
    let body = sets.enumerated().map { i, set in
        set + ((i < notes.count ? notes[i] : nil).map { " (\($0))" } ?? "")
    }
    return head + "-" + body.joined(separator: "/") + "/"
}

/// The sets of `line` as they stand in the log, after `change` turned `old` into `new` at `index` (replaced, removed or
/// put in). Only the set that changed is written again: the others keep their own words, some of which the buttons
/// have no value for ("light-15", "135-8-2").
private func setTexts(_ line: Line, _ old: [SetInput], _ new: [SetInput], at index: Int) -> [String] {
    var raw = (line.setsText ?? "").jsSplit("/")
    guard raw.count == old.count else { return new.map(\.logText) }
    if new.count < old.count { raw.remove(at: index) }
    if new.count > old.count { raw.insert("", at: index) }
    return new.indices.map { i in
        i == index && (new.count > old.count || (new.count == old.count && new[i] != old[i])) ? new[i].logText : raw[i]
    }
}

/// Rewrites a warm-up line after `change`: its other sets, their notes and the line's own note stay. Nil when a set on
/// it can't be read.
func rewrittenWarmups(_ line: Line, _ name: String, at index: Int, _ change: (inout [SetInput]) -> Void) -> String? {
    let sets = (line.sets ?? []).compactMap(SetInput.logged)
    guard sets.count == line.sets?.count else { return nil }
    var edited = sets
    change(&edited)
    let read = lineNotes(line.text) ?? LineNotes()
    var notes = read.sets.count == sets.count ? read.sets : Array(repeating: nil, count: sets.count)
    if edited.count < sets.count { notes.remove(at: index) }
    if edited.count > sets.count { notes.insert(nil, at: index) }
    let own = read.exercise.filter { !["warm-up", "warmup", "warm up"].contains($0.lowercased()) }
    return writeLine((line.name ?? cleanExerciseName(name)) + " (warm-up)",
                     note: own.isEmpty ? nil : own.joined(separator: "; "),
                     setTexts(line, sets, edited, at: index), notes)
}

/// Finds the line holding set `index` of `name` in an entry and rewrites it after `change` (which gets the line's
/// sets, their notes and the set's position on the line). The exercise's own note stays. A line left with no
/// sets is removed (and its note with it).
private func rewriteSet(_ text: String, _ entryIndex: Int, _ name: String, _ index: Int, _ settings: Settings,
                        _ change: (inout [SetInput], inout [String?], Int) -> Void) -> String {
    guard index >= 0 else { return text }
    let doc = parseDoc(text)
    guard doc.entries.indices.contains(entryIndex) else { return text }
    let entry = doc.entries[entryIndex]
    let key = exerciseKey(name, settings.aliases)
    var start = 0
    for line in countingLines(entry) where exerciseKey(line.name!, settings.aliases) == key {
        let sets = (line.sets ?? []).compactMap(SetInput.logged)
        guard index < start + sets.count else {
            start += sets.count
            continue
        }
        guard line.shorthand == nil, sets.count == line.sets?.count else { return text }
        let read = lineNotes(line.text) ?? LineNotes()
        var notes = read.sets.count == sets.count ? read.sets : Array(repeating: nil, count: sets.count)
        var edited = sets
        change(&edited, &notes, index - start)
        if edited.isEmpty {
            let from = line.from > 0 ? line.from - 1 : line.from
            let to = line.from > 0 ? line.to : min(line.to + 1, text.jsLength)
            return dropEmptyHeaders(splice(text, from, to, ""), entry: entryIndex)
        }
        let written = line.name!.isEmpty ? cleanExerciseName(name) : line.name!
        let own = read.exercise.isEmpty ? nil : read.exercise.joined(separator: "; ")
        return splice(text, line.from, line.to, writeLine(written, note: own,
                                                       setTexts(line, sets, edited, at: index - start), notes))
    }
    return text
}

/// Sets the note on `name` itself in a workout: written in brackets after the name on its first line
/// ("Bench (felt heavy)-290-3/"), and taken off its other lines, so there is one. An empty note removes it.
/// Returns the text unchanged when the exercise has no line the buttons can rewrite.
public func setExerciseNote(_ text: String, entry entryIndex: Int, _ name: String, _ note: String,
                            _ settings: Settings) -> String {
    let doc = parseDoc(text)
    guard doc.entries.indices.contains(entryIndex) else { return text }
    let key = exerciseKey(name, settings.aliases)
    let lines = countingLines(doc.entries[entryIndex])
        .filter { exerciseKey($0.name!, settings.aliases) == key && !$0.inherited }
    guard let first = lines.first else { return text }
    let clean = cleanNote(note)
    var out = text
    // Bottom up, so the offsets of the lines above stay right.
    for line in lines.reversed() {
        let sets = (line.sets ?? []).compactMap(SetInput.logged)
        let rewritable = line.shorthand == nil && sets.count == line.sets?.count && !sets.isEmpty
        let read = lineNotes(line.text) ?? LineNotes()
        let isFirst = line === first
        if !rewritable {
            // Leave a line the buttons cannot write back alone, unless it is the one the note goes on.
            guard isFirst else { continue }
            return text
        }
        if !isFirst && read.exercise.isEmpty { continue }
        let notes = read.sets.count == sets.count ? read.sets : Array(repeating: nil, count: sets.count)
        let new = writeLine(line.name!, note: isFirst && !clean.isEmpty ? clean : nil,
                            setTexts(line, sets, sets, at: 0), notes)
        if new != line.text { out = splice(out, line.from, line.to, new) }
    }
    return out
}

/// Removes every line of `name` from a workout: its sets, warm-ups and notes go, and nothing else changes.
public func deleteExercise(_ text: String, entry entryIndex: Int, _ name: String, _ settings: Settings) -> String {
    let doc = parseDoc(text)
    guard doc.entries.indices.contains(entryIndex) else { return text }
    let key = exerciseKey(name, settings.aliases)
    var out = text
    let lines = doc.entries[entryIndex].lines.filter { countsForHistory($0) || isWarmupLine($0) }
    for line in lines.reversed()
    where line.name.map({ exerciseKey($0, settings.aliases) == key }) == true {
        let from = line.from > 0 ? line.from - 1 : line.from
        let to = line.from > 0 ? line.to : min(line.to + 1, out.jsLength)
        out = splice(out, from, to, "")
    }
    return dropEmptyHeaders(out, entry: entryIndex)
}

/// Renames an exercise everywhere in the log: every line whose name has the same key as `from` gets `to` in its
/// place (continuation lines carry no name and follow along). A line whose name is not written plainly at its
/// start is left alone. If `to` is the name of another exercise, the two become one. Returns the text unchanged
/// when `to` is empty after cleaning.
public func renameExercise(_ text: String, from: String, to: String, _ settings: Settings) -> String {
    renamed(text, from: from, to: to, in: nil, settings)
}

/// Another exercise in place of `from` in one workout: its sets, warm-ups and notes there go under `to`. Every other
/// workout keeps them as they are.
public func switchExercise(_ text: String, entry entryIndex: Int, from: String, to: String, _ settings: Settings) -> String {
    renamed(text, from: from, to: to, in: entryIndex, settings)
}

/// `entryIndex` nil: the whole log.
private func renamed(_ text: String, from: String, to: String, in entryIndex: Int?, _ settings: Settings) -> String {
    let name = cleanExerciseName(to)
    guard !name.isEmpty else { return text }
    let key = exerciseKey(from, settings.aliases)
    let doc = parseDoc(text)
    if let entryIndex, !doc.entries.indices.contains(entryIndex) { return text }
    var out = text
    for line in (entryIndex.map { doc.entries[$0].lines } ?? doc.lines).reversed() {
        guard line.kind == .exercise, !line.inherited, let old = line.name, !old.isEmpty,
              exerciseKey(old, settings.aliases) == key else { continue }
        let lead = line.text.utf16.prefix(while: { $0 == 0x20 || $0 == 0x09 }).count
        guard line.text.jsSlice(lead).hasPrefix(old) else { continue }
        let from = line.from + lead
        out = splice(out, from, from + old.jsLength, name)
    }
    return out
}

/// Remove a single logged bout, including when two walks have the same duration.
public func deleteCardio(_ text: String, entry index: Int, bout: Int) -> String {
    let doc = parseDoc(text)
    guard doc.entries.indices.contains(index) else { return text }
    let lines = doc.entries[index].lines.filter { $0.kind == .cardio && $0.cardio != nil }
    guard lines.indices.contains(bout) else { return text }
    let line = lines[bout]
    return splice(text, max(0, line.from - 1), line.to, "")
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

extension Entry {
    /// Nothing was logged in it, or all of it was taken back: only its date and name are left. Warm-ups, cardio, a class
    /// and anything written by hand (a note) are something.
    public var isBare: Bool {
        lines.allSatisfy { $0 === dateLine || $0 === dayLine || $0.kind == .blank || $0.kind == .superset }
    }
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

/// How many workouts each month had, by `year * 12 + month - 1`. Two on one day count as two.
public func workoutsPerMonth(_ days: [WorkoutDay]) -> [Int: Int] {
    days.reduce(into: [:]) { $0[$1.year * 12 + $1.month - 1, default: 0] += 1 }
}

/// The note written on an exercise (by its key) in the last workout before entry `before` that had it. Only that one: a
/// note from longer ago was already read, and not written again.
public func lastExerciseNote(_ days: [WorkoutDay], _ key: String, before: Int? = nil) -> String? {
    days.last { day in
        day.entry < before ?? .max && day.exercises.contains { $0.key == key }
    }?.exercises.first { $0.key == key }?.note
}

/// Every workout with a working set or a cardio entry, oldest first. A date written without a year ("12/2") takes the year of
/// the workout after it, one less when it falls later in the year than that one (the log runs oldest first); the
/// last one takes `now`'s year, or the one before if it would be in the future.
public func workoutDays(_ doc: Doc, _ settings: Settings, _ now: Date, calendar: Calendar = .log) -> [WorkoutDay] {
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
        let exercises = exercisesOf(entry, settings, includeWarmups: true)
        if exercises.isEmpty && cardioEntries(entry).isEmpty { continue }
        out.append(WorkoutDay(entry: entry.index, year: year, month: entry.month, day: entry.day,
                              dayName: entry.dayRaw, exercises: exercises))
    }
    return out.reversed()
}

/// An entry's exercises in order, lines of the same exercise merged.
public func exercisesOf(_ entry: Entry, _ settings: Settings, includeWarmups: Bool = false) -> [TodayExercise] {
    var order: [String] = []
    var names: [String: String] = [:]
    var sets: [String: [SetInput]] = [:]
    var notes: [String: [String]] = [:]
    var setNotes: [String: [String?]] = [:]
    var rpes: [String: [Double?]] = [:]
    for line in countingLines(entry) {
        let key = exerciseKey(line.name!, settings.aliases)
        if names[key] == nil {
            order.append(key)
            names[key] = line.name!
        }
        let raw = line.sets ?? []
        sets[key, default: []] += raw.compactMap(SetInput.logged)
        // Only lines with brackets carry notes; the rest skip the second read.
        let read = line.text.utf16.contains(0x28) ? lineNotes(line.text) : nil
        notes[key, default: []] += read?.exercise ?? []
        let own = read?.sets ?? []
        for (i, set) in raw.enumerated() where SetInput.logged(set) != nil {
            let split = RPE.split(i < own.count ? own[i] : nil)
            setNotes[key, default: []].append(split.note)
            rpes[key, default: []].append(split.rpe)
        }
    }
    if includeWarmups {
        for line in entry.lines where isWarmupLine(line) {
            guard let name = line.name else { continue }
            let key = exerciseKey(name, settings.aliases)
            if names[key] == nil {
                order.append(key)
                names[key] = name
                sets[key] = []
            }
        }
    }
    return order.map { key in
        let all = notes[key] ?? []
        let perSet = setNotes[key] ?? []
        let perSetRPE = rpes[key] ?? []
        return TodayExercise(key: key, name: names[key]!, sets: sets[key]!,
                             note: all.isEmpty ? nil : all.joined(separator: "; "),
                             setNotes: perSet.contains(where: { $0 != nil }) ? perSet : [],
                             rpes: perSetRPE.contains(where: { $0 != nil }) ? perSetRPE : [])
    }
}

// MARK: - Warm-up <-> working set

/// Turns working set `index` of `name` in workout `entry` into a warm-up: it leaves the working sets (and stops
/// counting) and becomes the last warm-up of that exercise. The set's own note and RPE stay behind, since warm-ups
/// carry neither. With no warm-up line yet, a new one goes just above the exercise's first line. Returns the text
/// unchanged when there is no such set or its line can't be rewritten (shorthand like "3x8").
public func makeWarmup(_ text: String, entry entryIndex: Int, _ name: String, _ index: Int,
                       _ settings: Settings) -> String {
    let doc = parseDoc(text)
    guard doc.entries.indices.contains(entryIndex), index >= 0 else { return text }
    let entry = doc.entries[entryIndex]
    let key = exerciseKey(name, settings.aliases)
    let working = exercisesOf(entry, settings).first(where: { $0.key == key })?.sets ?? []
    guard working.indices.contains(index) else { return text }
    let set = working[index]
    let removed = editSet(text, entry: entryIndex, name, index, nil, settings)
    guard removed != text else { return text }
    let after = parseDoc(removed)
    guard after.entries.indices.contains(entryIndex) else { return text }
    let day = after.entries[entryIndex]
    let count = warmups(day, name, settings).count
    if !warmupLines(day, key, settings).isEmpty {
        let revised = insertWarmup(removed, entry: entryIndex, name, at: count, set, settings)
        return revised == removed ? text : revised
    }
    let written = writtenName(entry.lines.first(where: {
        countsForHistory($0) && exerciseKey($0.name!, settings.aliases) == key
    })?.name ?? name)
    let newLine = written + " (warm-up)-" + set.logText + "/"
    if let first = countingLines(day).first(where: { exerciseKey($0.name!, settings.aliases) == key }) {
        return splice(removed, first.from, first.from, newLine + "\n")
    }
    return insertLine(removed, day, name, newLine, group: [], settings.aliases)
}

/// Turns warm-up `index` of `name` in workout `entry` into a working set. Warm-ups come before working sets, so it
/// becomes set 1 (the front of the exercise's first line). With no working set yet, it gets its own line just
/// below the warm-ups. Returns the text unchanged when there is no such warm-up or the first line can't be rewritten.
public func makeWorkingSet(_ text: String, entry entryIndex: Int, _ name: String, warmup index: Int,
                           _ settings: Settings) -> String {
    let doc = parseDoc(text)
    guard doc.entries.indices.contains(entryIndex), index >= 0 else { return text }
    let entry = doc.entries[entryIndex]
    let key = exerciseKey(name, settings.aliases)
    let warm = warmups(entry, name, settings)
    guard warm.indices.contains(index) else { return text }
    let set = warm[index]
    let hasWorking = !(exercisesOf(entry, settings).first(where: { $0.key == key })?.sets.isEmpty ?? true)
    if hasWorking {
        // Put it in front first (the warm-up line's offsets may shift, but `deleteWarmup` parses again).
        let added = rewriteSet(text, entryIndex, name, 0, settings) { sets, notes, i in
            sets.insert(set, at: i)
            notes.insert(nil, at: i)
        }
        guard added != text else { return text }
        let revised = deleteWarmup(added, entry: entryIndex, name, index, settings)
        return revised == added ? text : revised
    }
    guard let lastLine = warmupLines(entry, key, settings).last else { return text }
    let newLine = writtenName(lastLine.name ?? name) + "-" + set.logText + "/"
    // Just below the warm-ups; `deleteWarmup` parses the text again, so the shifted offsets don't matter.
    let added = splice(text, lastLine.to, lastLine.to, "\n" + newLine)
    let revised = deleteWarmup(added, entry: entryIndex, name, index, settings)
    return revised == added ? text : revised
}
