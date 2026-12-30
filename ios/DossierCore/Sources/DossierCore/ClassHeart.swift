import Foundation

// The heart rate of a studio class (core class, Pilates), read from Apple Health after it (HealthSync in the app): which
// classes still need one, which of the Watch's workouts was that class, and how it gets on the class's line. Everything
// here is health information: `logForICloud` takes it off. No HealthKit here.

/// The time spent in one heart rate zone.
public struct HeartZone: Codable, Equatable, Hashable, Sendable {
    /// Where it begins, in beats per minute. Nil for the lowest.
    public var from: Int?
    public var seconds: Int

    public init(from: Int?, seconds: Int) {
        self.from = from
        self.seconds = seconds
    }

    /// For the spreadsheet: "Zone 1: 4:10; Zone 2 (118+ bpm): 12:05".
    static func text(_ zones: [HeartZone]) -> String {
        zones.enumerated().map { i, zone in
            "Zone \(i + 1)" + (zone.from.map { " (\($0)+ bpm)" } ?? "") + ": " + CardioEntry.paceText(zone.seconds)
        }.joined(separator: "; ")
    }

    private static let written = Re(#"^Zone [0-9]+(?: \(([0-9]{1,3})\+ bpm\))?: ([0-9]{1,4}):([0-5][0-9])$"#)

    /// Reads `text` back. Nil when any of it says something else.
    static func read(_ text: String) -> [HeartZone]? {
        guard !text.isEmpty else { return nil }
        var zones: [HeartZone] = []
        for part in text.components(separatedBy: ";") {
            guard let m = written.exec(part.trimmingCharacters(in: .whitespaces)), let minutes = m[2].flatMap({ Int($0) }),
                  let seconds = m[3].flatMap({ Int($0) }) else { return nil }
            zones.append(HeartZone(from: m[1].flatMap { Int($0) }, seconds: minutes * 60 + seconds))
        }
        return zones
    }
}

public struct ClassHeart: Equatable, Sendable {
    public var average: Int
    public var highest: Int
    /// Lowest first. Empty when the phone doesn't know this person's zones.
    public var zones: [HeartZone]

    public init(average: Int, highest: Int, zones: [HeartZone]) {
        self.average = average
        self.highest = highest
        self.zones = zones
    }
}

/// A workout an Apple Watch recorded, as far as it tells which class it was.
public struct ClassRecording: Equatable, Sendable {
    public let id: String
    public let start: Date
    public let end: Date
    /// Recorded as Pilates, core training or barre.
    public let studio: Bool

    public init(id: String, start: Date, end: Date, studio: Bool) {
        self.id = id
        self.start = start
        self.end = end
        self.studio = studio
    }
}

/// A logged class without a heart rate.
public struct ClassToRead: Equatable, Sendable {
    public let day: DayDate
    /// Nil for one logged without its time.
    public let start: Date?
    public let bout: CardioEntry
}

extension CardioEntry {
    /// Without anything read from Apple Health about the heart, for whatever leaves the phone.
    public var withoutHeart: CardioEntry {
        var out = self
        out.avgHeartRate = nil
        out.maxHeartRate = nil
        out.heartRateZones = nil
        return out
    }

    public func with(_ heart: ClassHeart) -> CardioEntry {
        var out = self
        out.avgHeartRate = heart.average
        out.maxHeartRate = heart.highest
        out.heartRateZones = heart.zones.isEmpty ? nil : heart.zones
        return out
    }
}

/// When a class on `day` that says "18:05" began. Before 4 am it was the night after that day, as `todayEntry` has it.
func classStart(_ clock: String?, on day: DayDate, calendar: Calendar = .log) -> Date? {
    guard let parts = clock?.split(separator: ":").map({ Int($0) }), parts.count == 2,
          let hour = parts[0], let minute = parts[1], (0..<24).contains(hour), (0..<60).contains(minute) else { return nil }
    let date = hour < 4 ? day.adding(days: 1, calendar) : day
    return calendar.date(from: DateComponents(year: date.year, month: date.month, day: date.day, hour: hour, minute: minute))
}

/// The classes since `first` that have no heart rate yet, newest first. All of them without `first`.
public func classesToRead(_ doc: Doc, _ now: Date, since first: DayDate? = nil, calendar: Calendar = .log) -> [ClassToRead] {
    let dates = entryDays(doc, now, calendar: calendar)
    var out: [ClassToRead] = []
    for entry in doc.entries.reversed() {
        let day = dates[entry.index]
        if let first, day < first { break }
        for bout in cardioEntries(entry) where bout.activity.isClass && bout.avgHeartRate == nil {
            var start = classStart(bout.startTime, on: day, calendar: calendar)
            // "23:30" logged just after midnight as the new day's.
            if let late = start, late > now { start = calendar.date(byAdding: .day, value: -1, to: late) }
            out.append(ClassToRead(day: day, start: start, bout: bout))
        }
    }
    return out
}

/// The recording that was the class: the one that shares the most time with it, and at least half of the shorter of the
/// two. A class logged without its time takes the day's only studio workout of about its length.
public func recording(of recordings: [ClassRecording], start: Date?, minutes: Double, on day: DayDate,
                      calendar: Calendar = .log) -> ClassRecording? {
    guard let start else {
        let fits = recordings.filter {
            $0.studio && DayDate($0.start, calendar: calendar) == day
                && abs($0.end.timeIntervalSince($0.start) / 60 - minutes) <= 15
        }
        return fits.count == 1 ? fits[0] : nil
    }
    let end = start.addingTimeInterval(minutes * 60)
    func shared(_ one: ClassRecording) -> TimeInterval { min(end, one.end).timeIntervalSince(max(start, one.start)) }
    return recordings.filter {
        shared($0) >= max(5 * 60, min(minutes * 60, $0.end.timeIntervalSince($0.start)) / 2)
    }.max { shared($0) < shared($1) }
}

/// Seconds in each zone, from single readings in order. `lows` is where each zone but the lowest begins. A reading holds
/// until the next one, a minute at most: a Watch that lost the wrist says nothing about the time in between.
public func heartZones(_ readings: [(at: Date, bpm: Double)], lows: [Double], until end: Date) -> [HeartZone] {
    guard !lows.isEmpty, !readings.isEmpty else { return [] }
    var seconds = [Double](repeating: 0, count: lows.count + 1)
    for (i, reading) in readings.enumerated() {
        let next = i + 1 < readings.count ? readings[i + 1].at : end
        seconds[lows.filter { $0 <= reading.bpm }.count] += min(60, max(0, next.timeIntervalSince(reading.at)))
    }
    return seconds.enumerated().map {
        HeartZone(from: $0.offset == 0 ? nil : Int(lows[$0.offset - 1].rounded()), seconds: Int($0.element.rounded()))
    }
}

/// Puts the heart rate on that class's line. The log comes back as it was when the class is no longer in it, or has one.
public func addHeart(_ text: String, _ heart: ClassHeart, to one: ClassToRead, _ now: Date, calendar: Calendar = .log) -> String {
    let doc = parseDoc(text)
    let dates = entryDays(doc, now, calendar: calendar)
    for entry in doc.entries.reversed() where dates[entry.index] == one.day {
        if let line = entry.lines.first(where: { $0.kind == .cardio && $0.cardio == one.bout }) {
            return splice(text, line.from, line.to, one.bout.with(heart).logText)
        }
    }
    return text
}
