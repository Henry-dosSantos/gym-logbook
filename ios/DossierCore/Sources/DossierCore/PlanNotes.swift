import Foundation

// Notes on a plan: one on the whole workout (`PlannedWorkout.note`) and one on any of its exercises
// (`PlannedExercise.note`), written in Edit plan or brought by a coach's workout. They are read while the workout is done,
// and go into the log with what is logged, so they are in History and are "Last time" on the next one. No UIKit.

/// A note as a plan keeps it: one line, nil with nothing in it.
public func planNote(_ note: String?) -> String? {
    let line = (note ?? "").split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    return line.isEmpty ? nil : line
}

/// Whether two notes say the same. The log writes some signs in another way ("3/4" as "3 4"), so those don't count.
public func sameNote(_ a: String?, _ b: String?) -> Bool {
    func words(_ note: String?) -> String {
        (note ?? "").filter { !$0.isWhitespace && !"()[]/-–—:,.".contains($0) }
    }
    let (first, second) = (words(a), words(b))
    return first.isEmpty || second.isEmpty ? planNote(a) == planNote(b) : first == second
}

extension Entry {
    /// The text of its "Note:" line (the last one), if it has one with words in it.
    public var note: String? {
        guard let line = lines.last(where: isNoteLine) else { return nil }
        return planNote(String(line.text.trimmingCharacters(in: .whitespaces).dropFirst("note:".count)))
    }

    /// Nothing but its date, its name and the note its plan brought.
    func isBare(besides note: String?) -> Bool {
        isBare || note != nil && sameNote(self.note, note)
            && lines.allSatisfy { $0 === dateLine || $0 === dayLine || $0.kind == .blank || $0.kind == .superset || isNoteLine($0) }
    }
}

extension PlannedWorkout {
    /// Has something written on it or on one of its exercises.
    public var hasNotes: Bool { note != nil || exercises.contains { $0.note != nil } }

    func isPlan(of entry: Entry) -> Bool { hasNotes && normalizeDay(dayName).key == entry.dayKey }
}

/// `text`, just logged on top of `before`, with the notes of its plan on what is new in today's workout: an exercise's with
/// its first set, the workout's with the first thing logged in it. What has a note of its own keeps it, and a note changed
/// or deleted during the workout does not come back with the next set.
public func addPlanNotes(_ text: String, before: Doc, _ plan: PlannedWorkout?, _ settings: Settings, _ now: Date,
                         calendar: Calendar = .log) -> String {
    guard let plan, let entry = todayEntry(parseDoc(text), now, calendar: calendar), plan.isPlan(of: entry) else { return text }
    // The workout as it was: a second one that day is another.
    let old = todayEntry(before, now, calendar: calendar).flatMap { $0.session == entry.session ? $0 : nil }
    var out = text
    let known = Set((old.map { exercisesOf($0, settings) } ?? []).map(\.key))
    for done in exercisesOf(entry, settings) where !known.contains(done.key) && done.note == nil {
        guard let note = plan.exercise(done.name, settings.aliases)?.note else { continue }
        out = setExerciseNote(out, entry: entry.index, done.name, note, settings)
    }
    if let note = plan.note, old?.isBare ?? true, !entry.isBare, entry.note == nil {
        out = setWorkoutNote(out, note, now, calendar: calendar)
    }
    return out
}

/// `text` without the note its plan brought, once everything else in today's workout was taken back: the workout is then
/// as empty as before its first set.
public func droppingPlanNote(_ text: String, _ plan: PlannedWorkout?, _ now: Date, calendar: Calendar = .log) -> String {
    guard let plan, plan.note != nil, let entry = todayEntry(parseDoc(text), now, calendar: calendar), plan.isPlan(of: entry),
          !entry.isBare, entry.isBare(besides: plan.note) else { return text }
    return setWorkoutNote(text, "", now, calendar: calendar)
}
