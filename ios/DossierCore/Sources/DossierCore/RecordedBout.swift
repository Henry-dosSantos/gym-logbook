import Foundation

// Walks, runs and rides an Apple Watch recorded, as Apple Health hands them over (HealthSync in the app), and how they
// get into the log: which are still to be offered, and the line one becomes. No HealthKit here.

public struct RecordedBout: Equatable, Hashable, Sendable, Identifiable {
    /// Health's own id for the workout. It goes on the log line, so the bout is never offered again while it is there.
    public let id: String
    public let start: Date
    public let activity: CardioActivity
    public let place: CardioPlace
    /// As the Watch counted them, pauses left out.
    public let minutes: Double
    public let meters: Double?

    public init(id: String, start: Date, activity: CardioActivity, place: CardioPlace, minutes: Double, meters: Double?) {
        self.id = id
        self.start = start
        self.activity = activity
        self.place = place
        self.minutes = minutes
        self.meters = meters
    }

    /// The bout as the log keeps it: whole minutes, and the distance to a tenth.
    public func entry(metric: Bool) -> CardioEntry {
        let far = meters.map { ($0 / (metric ? 1000 : 1609.344) * 10).rounded() / 10 }.flatMap { $0 > 0 ? $0 : nil }
        var entry = CardioEntry(activity: activity, place: place, minutes: max(1, minutes.rounded()), distance: far,
                                distanceUnit: far == nil ? nil : metric ? "km" : "mi")
        entry.healthID = id
        return entry
    }
}

/// The recorded bouts still to be offered, newest first: not in the log yet, nor typed in by hand. Typed by hand is the
/// same activity that day, within three minutes.
public func boutsToOffer(_ bouts: [RecordedBout], _ doc: Doc, _ now: Date, calendar: Calendar = .log) -> [RecordedBout] {
    guard !bouts.isEmpty else { return [] }
    let dates = entryDays(doc, now, calendar: calendar)
    let first = bouts.map { DayDate($0.start, calendar: calendar) }.min()!
    var added = Set<String>()
    var typed: [DayDate: [CardioEntry]] = [:]
    for entry in doc.entries.reversed() {
        // Past midnight a workout goes on under the day it began.
        if dates[entry.index] < first.adding(days: -1, calendar) { break }
        for bout in cardioEntries(entry) {
            if let id = bout.healthID { added.insert(id) } else { typed[dates[entry.index], default: []].append(bout) }
        }
    }
    return bouts.sorted { $0.start > $1.start }.filter { bout in
        guard !added.contains(bout.id) else { return false }
        return typed[DayDate(bout.start, calendar: calendar)]?.contains {
            $0.activity == bout.activity && abs($0.minutes - bout.minutes) <= 3
        } != true
    }
}

/// Where the bout with this id stands in the log: its workout, and its place among that workout's cardio lines.
public func recordedBout(_ doc: Doc, id: String) -> (entry: Int, bout: Int)? {
    for entry in doc.entries.reversed() {
        if let bout = cardioEntries(entry).firstIndex(where: { $0.healthID == id }) { return (entry.index, bout) }
    }
    return nil
}

/// `text` (a whole log) as it may leave for iCloud. App Review Guideline 5.1.3(ii): no health information in iCloud. So
/// what was read from Apple Health is taken off: heart rates, and the bouts added from the Watch. A workout with nothing
/// else in it goes with them. Everything else is left exactly as it was.
public func logForICloud(_ text: String) -> String {
    let text = CardioEntry.withoutHeartRate(text)
    guard CardioEntry.mentionsHealth(text) else { return text }
    var out = text
    for entry in parseDoc(text).entries.reversed() {
        let recorded = entry.lines.filter { $0.cardio?.healthID != nil }
        guard !recorded.isEmpty else { continue }
        let nothingElse = entry.lines.allSatisfy { line in
            line === entry.dateLine || line === entry.dayLine || line.kind == .blank || line.kind == .superset
                || line.cardio?.healthID != nil
        }
        if nothingElse {
            let last = entry.lines.last ?? entry.dateLine
            out = splice(out, entry.dateLine.from, min(last.to + 1, out.jsLength), "")
        } else {
            for line in recorded.reversed() { out = splice(out, max(0, line.from - 1), line.to, "") }
        }
    }
    return out
}
