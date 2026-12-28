import Foundation

// A set logged on the Apple Watch, arriving at the iPhone: maybe at once, maybe hours later or twice, with the app
// possibly reopened or another workout underway by then. These edits put it in the workout it was done in.

/// Where a set logged on the watch belongs, and its numbers. The iPhone sends it with what the watch shows; the
/// watch gives it back untouched with the tap, so the set can be written even after the iPhone has moved on.
public struct WatchTicket: Codable, Equatable, Sendable {
    /// The workout: its date, which one of that date, and its name and tags, in case it has to be started again
    /// (one with nothing logged is not in the log yet, and is gone when iOS closes the app).
    public var date: DayDate
    public var session: Int
    public var day: String?
    public var effort: Effort
    public var place: Place
    public var exercise: String
    public var warmup: Bool
    /// Changes the warm-up that is already there instead of adding one.
    public var replaces: Bool
    /// In the log's unit.
    public var set: SetInput
    public var rpe: Double?
    /// `set` is this drop (1-based) of the set numbered with the tap, not a set of its own. Optional, so a ticket from an
    /// older build is read.
    public var drop: Int?

    public init(date: DayDate, session: Int, day: String?, effort: Effort = .full, place: Place = .gym,
                exercise: String, warmup: Bool = false, replaces: Bool = false, set: SetInput, rpe: Double? = nil, drop: Int? = nil) {
        self.date = date
        self.session = session
        self.day = day
        self.effort = effort
        self.place = place
        self.exercise = exercise
        self.warmup = warmup
        self.replaces = replaces
        self.set = set
        self.rpe = rpe
        self.drop = drop
    }
}

public enum WatchLogResult: Equatable, Sendable {
    /// The log with the set in it.
    case logged(String)
    /// That workout already has a set with this number for the exercise. Nothing to write.
    case already
    /// The log can't hold it: the name has nothing usable in it.
    case unusable
}

/// The position in `Doc.entries` of the workout `ticket` belongs to; nil when the log has none.
public func watchEntry(_ doc: Doc, _ ticket: WatchTicket, _ now: Date, calendar: Calendar = .log) -> Int? {
    let dates = entryDays(doc, now, calendar: calendar)
    return doc.entries.indices.last { dates[$0] == ticket.date && doc.entries[$0].session == ticket.session }
}

/// Writes set `number` (1-based) of a watch tap into its own workout, wherever that is in the log, starting the workout
/// when the log has none. A set with that number already there is never written again.
public func logFromWatch(_ text: String, _ ticket: WatchTicket, number: Int, superset: [String] = [],
                         _ settings: Settings, _ now: Date, calendar: Calendar = .log) -> WatchLogResult {
    guard !writtenName(ticket.exercise).isEmpty else { return .unusable }
    var text = text
    var doc = parseDoc(text)
    if watchEntry(doc, ticket, now, calendar: calendar) == nil {
        text = insertDay(text, doc, ticket, now, calendar)
        doc = parseDoc(text)
    }
    guard let index = watchEntry(doc, ticket, now, calendar: calendar) else { return .unusable }
    let entry = doc.entries[index]
    let revised: String
    if ticket.warmup {
        let count = warmups(entry, ticket.exercise, settings).count
        if number <= count {
            guard ticket.replaces else { return .already }
            revised = editWarmup(text, entry: index, ticket.exercise, number - 1, ticket.set, settings)
            // Changed to what it already says.
            if revised == text { return .already }
        } else {
            revised = logWarmup(text, entry: index, ticket.exercise, ticket.set, settings)
        }
    } else {
        let key = exerciseKey(ticket.exercise, settings.aliases)
        let sets = exercisesOf(entry, settings).first { $0.key == key }?.sets ?? []
        let count = sets.count
        // With its set taken back since, a drop is kept as a set of its own.
        if let drop = ticket.drop, number >= 1, number <= count {
            // Fewer drops there than this one's place: one before it was taken back, and this one still counts.
            guard sets[number - 1].drops.count < drop else { return .already }
            let revised = addDrop(text, entry: index, ticket.exercise, number - 1, ticket.set, settings)
            return revised == text ? .unusable : .logged(revised)
        }
        guard number > count else { return .already }
        revised = logSet(text, entry: index, ticket.exercise, ticket.set, settings, rpe: ticket.rpe, superset: superset)
    }
    return revised == text ? .unusable : .logged(revised)
}

/// An empty workout for `ticket`, where its date and session belong.
private func insertDay(_ text: String, _ doc: Doc, _ ticket: WatchTicket, _ now: Date, _ calendar: Calendar) -> String {
    let header = ticket.date.logText + (ticket.session > 1 ? " #\(ticket.session)" : "")
    let name = ticket.day.map(writtenDay) ?? ""
    let block = header + (name.isEmpty ? "" : "\n" + name + tagText(DayTags(effort: ticket.effort, place: ticket.place)))
    let dates = entryDays(doc, now, calendar: calendar)
    let next = doc.entries.indices.first {
        dates[$0] > ticket.date || (dates[$0] == ticket.date && doc.entries[$0].session > ticket.session)
    }
    if let next {
        let at = doc.entries[next].dateLine.from
        return text.jsSlice(0, at) + block + "\n\n" + text.jsSlice(at)
    }
    let body = text.jsTrimEnd()
    return (body.isEmpty ? "" : body + "\n\n") + block + "\n"
}
