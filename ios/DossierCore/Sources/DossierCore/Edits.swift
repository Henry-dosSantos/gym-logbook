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
    guard index >= 0 else { return text }
    let doc = parseDoc(text)
    guard let entry = todayEntry(doc, now, calendar: calendar) else { return text }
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
