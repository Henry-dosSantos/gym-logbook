import Foundation

/// Takes a workout to another date with everything in it: its lines go as they are written, only the date is new. It
/// stands where it belongs by date. On a day that has a workout already it becomes the next one of that day ("#2").
/// Returns the new text and the workout's new place in `Doc.entries`; nil when there is nothing to move.
public func moveWorkout(_ text: String, entry index: Int, to date: DayDate, _ now: Date,
                        calendar: Calendar = .log) -> (text: String, entry: Int)? {
    let doc = parseDoc(text)
    guard doc.entries.indices.contains(index), entryDays(doc, now, calendar: calendar)[index] != date else { return nil }
    let entry = doc.entries[index]
    let last = entry.lines.last(where: { $0.kind != .blank }) ?? entry.dateLine
    let body = cut(text, entry.dateLine.to, max(entry.dateLine.to, last.to))
    // "8/12 push at 11 pm": what else the date line says stays on it.
    let rest = entry.dateLine.rest ?? ""

    // The log is read once: every other workout stays as it is, and only this one's lines change place. A date without a
    // year is read from the workout after it, so the dates are those without this one.
    let others = doc.entries.filter { $0 !== entry }
    var later = DayDate(now, calendar: calendar)
    var days: [DayDate] = []
    for other in others.reversed() {
        let year = other.year ?? ((other.month, other.day) > (later.month, later.day) ? later.year - 1 : later.year)
        later = DayDate(year: year, month: other.month, day: other.day)
        days.append(later)
    }
    days.reverse()
    let same = days.indices.filter { days[$0] == date }
    let session = same.isEmpty ? 1 : (same.map { others[$0].session }.max() ?? 0) + 1
    let block = date.logText + (rest.isEmpty ? "" : " " + rest) + (session > 1 ? " #\(session)" : "") + body

    let next = same.last.map { $0 + 1 } ?? days.firstIndex(where: { $0 > date }) ?? days.count
    let from = entry.dateLine.from, to = min((entry.lines.last ?? entry.dateLine).to + 1, doc.length)
    if others.indices.contains(next) {
        let at = others[next].dateLine.from
        // One change to the text, from the first of the two places to the last.
        return (at < from ? splice(text, at, to, block + "\n\n" + cut(text, at, from))
                    : splice(text, from, at, cut(text, to, at) + block + "\n\n"), next)
    }
    let kept = splice(text, from, to, "").jsTrimEnd()
    return ((kept.isEmpty ? "" : kept + "\n\n") + block + "\n", days.count)
}

/// Sets where a workout was done, on its day line. How hard it was and any words of the user's own stay. Unchanged for
/// one without a name, which has no line to say it on.
public func setPlace(_ text: String, entry index: Int, _ place: Place) -> String {
    let doc = parseDoc(text)
    guard doc.entries.indices.contains(index) else { return text }
    let entry = doc.entries[index]
    return settingTags(text, entry, DayTags(effort: tagsOf(entry).effort, place: place))
}

/// Sets how hard a workout was meant to be and keeps its place. One without a name has no line to write it on.
public func setEffort(_ text: String, entry index: Int, _ effort: Effort) -> String {
    let doc = parseDoc(text)
    guard doc.entries.indices.contains(index) else { return text }
    let entry = doc.entries[index]
    return settingTags(text, entry, DayTags(effort: effort, place: tagsOf(entry).place))
}
