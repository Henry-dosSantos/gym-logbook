import Foundation

// Renaming and merging workout names (day types) in the log. A merge writes the new name on each workout and keeps
// a record of exactly which workouts it changed, so it can be undone later ("unmerge") without touching a workout
// that was already called by the name it was merged into.

/// One workout a rename touched: where it was in the log and its date ("12/5/26", "12/5/26 #2"), to find it again
/// later. The date alone, since a date line can hold the day name too ("12/5/26 Upper").
public struct RenamedWorkout: Codable, Equatable, Hashable, Sendable {
    public var entry: Int
    public var dateLine: String

    public init(entry: Int, dateLine: String) {
        self.entry = entry
        self.dateLine = dateLine
    }
}

/// A merge of one workout name into another, kept so it can be undone.
public struct DayMerge: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    /// The name that went away, as it was written ("Upper").
    public var from: String
    /// The name it became ("Push").
    public var into: String
    public var workouts: [RenamedWorkout]
    public var date: Date
    /// The user's own split and weekly schedule as they were before the merge, when it changed them.
    public var split: [String]?
    public var weekly: [String]?
    /// The user's own list of workouts (`DayList`) before the merge, when it changed it.
    public var listed: [String]?

    public init(from: String, into: String, workouts: [RenamedWorkout], date: Date) {
        self.from = from
        self.into = into
        self.workouts = workouts
        self.date = date
    }
}

/// A list of day names (a split, a weekly schedule) after `old` became `new`. In a split (`once`) a day already
/// there is not listed a second time.
public func renamedDays(_ days: [String], from old: String, to new: String, once: Bool) -> [String] {
    guard let oldKey = normalizeDay(old).key, let newKey = normalizeDay(new).key else { return days }
    if once, oldKey != newKey, days.contains(where: { normalizeDay($0).key == newKey }) {
        return days.filter { normalizeDay($0).key != oldKey }
    }
    return days.map { normalizeDay($0).key == oldKey ? new : $0 }
}

/// A workout's date as an id: "12/5/26", "12/5/26 #2", "12/5" for an older date with no year.
func dateID(_ entry: Entry) -> String {
    "\(entry.month)/\(entry.day)" + (entry.dateLine.year.map { "/\($0)" } ?? "") + (entry.session > 1 ? " #\(entry.session)" : "")
}

/// The day-type part of a day line: where it starts and ends (UTF-16 offsets in the whole text).
private func dayNameRange(_ entry: Entry) -> (from: Int, to: Int)? {
    guard let line = entry.dayLine, let raw = entry.dayRaw, !raw.isEmpty else { return nil }
    let isDate = line === entry.dateLine
    // A date line's day starts after the date ("12/2/26 Push"); its `rest` is the trimmed text after the date.
    let body = isDate ? (line.rest ?? "") : line.text
    let lineText = normalizeDashes(line.text)
    guard !body.isEmpty else { return nil }
    let start: Int
    if isDate {
        let at = normalizeDashes(lineText).jsIndexOf(normalizeDashes(body))
        guard at >= 0 else { return nil }
        start = at
    } else {
        start = lineText.utf16.prefix { $0 == 0x20 || $0 == 0x09 }.count
    }
    guard lineText.jsSlice(start, start + raw.jsLength) == raw else { return nil }
    return (line.from + start, line.from + start + raw.jsLength)
}

/// Writes `to` as the day name of every workout called `from` (by day key), keeping tags and anything after the
/// name. `only`, when given, limits it to those workouts. Returns the new text and the workouts changed.
public func renameDay(_ text: String, from: String, to: String,
                      only: [RenamedWorkout]? = nil) -> (text: String, changed: [RenamedWorkout]) {
    let name = writtenDay(to)
    guard let fromKey = normalizeDay(from).key, !name.isEmpty else { return (text, []) }
    let doc = parseDoc(text)
    var targets: [Entry]
    if let only {
        targets = only.compactMap { w in
            // The same position when its date line still matches, else the first workout with that date line.
            if doc.entries.indices.contains(w.entry), dateID(doc.entries[w.entry]) == w.dateLine {
                return doc.entries[w.entry]
            }
            return doc.entries.first { dateID($0) == w.dateLine && $0.dayKey == fromKey }
        }.filter { $0.dayKey == fromKey }
    } else {
        targets = doc.entries.filter { $0.dayKey == fromKey }
    }
    var out = text
    var changed: [RenamedWorkout] = []
    // Bottom up, so earlier offsets stay right.
    for entry in targets.sorted(by: { $0.index > $1.index }) {
        guard let range = dayNameRange(entry) else { continue }
        out = out.jsSlice(0, range.from) + name + out.jsSlice(range.to)
        changed.append(RenamedWorkout(entry: entry.index, dateLine: dateID(entry)))
    }
    return (out, changed.reversed())
}

/// Renames one workout only (entry `index`), keeping its tags and anything after the name. Every other workout
/// with the same name stays as it is. Unchanged when the entry has no workout name to replace.
public func renameWorkout(_ text: String, entry index: Int, to: String) -> String {
    let doc = parseDoc(text)
    guard doc.entries.indices.contains(index), let old = doc.entries[index].dayRaw else { return text }
    let entry = doc.entries[index]
    return renameDay(text, from: old, to: to, only: [RenamedWorkout(entry: index, dateLine: dateID(entry))]).text
}

/// Merges every workout called `from` into `into`. The record undoes exactly this merge.
public func mergeDays(_ text: String, from: String, into: String, _ now: Date) -> (text: String, merge: DayMerge?) {
    guard normalizeDay(from).key != normalizeDay(into).key else { return (text, nil) }
    let result = renameDay(text, from: from, to: into)
    guard !result.changed.isEmpty else { return (text, nil) }
    return (result.text, DayMerge(from: from, into: into, workouts: result.changed, date: now))
}

/// Undoes a merge: the workouts it changed get their old name back. A workout that was renamed again since, or is
/// gone, is left as it is.
public func unmergeDays(_ text: String, _ merge: DayMerge) -> String {
    renameDay(text, from: merge.into, to: merge.from, only: merge.workouts).text
}
