import Foundation

// An exercise a workout had on its list that couldn't be done: the machine was taken, there was no time. One line in the
// log, "Calf Raises (couldn't do it: worker said we had to go)". It is no set and no exercise done: nothing is counted,
// learned or suggested from it, and a build from before it reads the line as a note. No UIKit.

public struct NotDone: Equatable, Hashable, Sendable {
    /// The exercise as written.
    public let name: String
    /// Empty when none was given.
    public let reason: String

    public init(name: String, reason: String) {
        self.name = name
        self.reason = reason
    }

    /// The reasons offered with one tap.
    public static let reasons = ["Machine taken", "Broken", "No time"]

    private static let mark = "(couldn't do it"

    /// As the log has it. The name and the reason are cleaned, so the line always reads back.
    var logText: String {
        let why = cleanNote(reason)
        return writtenName(name) + " " + Self.mark + (why.isEmpty ? "" : ": " + why) + ")"
    }

    /// Nil for every other line.
    static func read(_ line: String) -> NotDone? {
        // Nearly every line ends in a slash or a letter.
        guard line.utf8.contains(UInt8(ascii: "(")) else { return nil }
        let text = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.last == ")" else { return nil }
        let plain = text.replacingOccurrences(of: "\u{2019}", with: "'")
        guard let at = plain.range(of: mark, options: .caseInsensitive) else { return nil }
        // As written: one apostrophe took the place of the other, so the counts are the same.
        let name = text.prefix(plain.distance(from: plain.startIndex, to: at.lowerBound)).trimmingCharacters(in: .whitespaces)
        let after = text.dropFirst(plain.distance(from: plain.startIndex, to: at.upperBound)).dropLast()
        // The workout's own note can say it too, and a set's or an exercise's comes after a slash or before the sets.
        guard !name.isEmpty, !name.contains("/"), !name.lowercased().hasPrefix("note:"),
              after.isEmpty || after.first == ":" else { return nil }
        return NotDone(name: name, reason: after.dropFirst().trimmingCharacters(in: .whitespaces))
    }
}

/// What couldn't be done in `entry`, in the log's order, each exercise once. Not one with a set after all.
public func notDone(_ entry: Entry, _ settings: Settings) -> [NotDone] {
    let lines = entry.lines.compactMap(\.notDone)
    guard !lines.isEmpty else { return [] }
    var seen = Set(countingLines(entry).map { exerciseKey($0.name!, settings.aliases) })
    return lines.filter { seen.insert(exerciseKey($0.name, settings.aliases)).inserted }
}

/// Marks `name` as not done in workout `entry`, with `reason` (it can be empty), in place of an earlier mark. A nil
/// reason takes the mark away. Unchanged when it has a set there: it was done.
public func setNotDone(_ text: String, entry entryIndex: Int, _ name: String, reason: String?, _ settings: Settings) -> String {
    let doc = parseDoc(text)
    guard doc.entries.indices.contains(entryIndex) else { return text }
    let entry = doc.entries[entryIndex], key = exerciseKey(name, settings.aliases)
    if reason != nil, countingLines(entry).contains(where: { exerciseKey($0.name!, settings.aliases) == key }) { return text }
    let marks = entry.lines.filter { $0.notDone.map { exerciseKey($0.name, settings.aliases) == key } == true }
    let new = reason.map { NotDone(name: name, reason: $0).logText }
    var out = text
    // Bottom up, so the offsets of the lines above stay right. The first one is written over, where it stands.
    for line in marks.reversed() {
        if let new, line === marks.first {
            out = splice(out, line.from, line.to, new)
        } else {
            out = splice(out, line.from > 0 ? line.from - 1 : line.from, line.to, "")
        }
    }
    guard let new, marks.isEmpty else { return out }
    return insertLine(text, entry, name, new, group: [], settings.aliases)
}

/// `text`, `entry` with something just logged for `name`: no longer marked as not done.
func clearingNotDone(_ text: String, _ entry: Entry, _ name: String, _ settings: Settings) -> String {
    let key = exerciseKey(name, settings.aliases)
    guard entry.lines.contains(where: { $0.notDone.map { exerciseKey($0.name, settings.aliases) == key } == true }) else { return text }
    return setNotDone(text, entry: entry.index, name, reason: nil, settings)
}
