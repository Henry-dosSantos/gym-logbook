import Foundation

// A cardio bout, stored on its own log line. It is not an exercise line, so it never feeds sets, records,
// bests or predictions. Every field except the activity, where it was done, and the minutes is optional, so a
// line written before a field existed still reads.

public enum CardioActivity: String, Codable, CaseIterable, Hashable, Sendable {
    case walk, jog, row, cycling, stairClimber, elliptical, other
    /// Studio classes. They are logged like a cardio bout (a time, on their own line) but are their own workout
    /// name, carry a class type, and have no indoor or outdoor.
    case solidCore, pilates

    /// A studio class (Solid Core, Pilates) rather than a cardio machine or outing.
    public var isClass: Bool { self == .solidCore || self == .pilates }

    public var title: String {
        switch self {
        case .walk: return "Walk"
        case .jog: return "Jog"
        case .row: return "Row"
        case .cycling: return "Cycling"
        case .stairClimber: return "Stair Climber"
        case .elliptical: return "Elliptical"
        case .other: return "Other cardio"
        case .solidCore: return "Solid Core"
        case .pilates: return "Pilates"
        }
    }
}

public enum CardioPlace: String, Codable, CaseIterable, Hashable, Sendable {
    case indoor, outdoor

    public var title: String { self == .indoor ? "Indoor" : "Outdoor" }
}

public struct CardioEntry: Codable, Equatable, Sendable {
    public var activity: CardioActivity
    public var place: CardioPlace
    /// Minutes. The one number every bout has.
    public var minutes: Double
    public var incline: Double?
    public var speed: Double?
    /// "mph" or "km/h", as logged. Nil when there is no speed.
    public var speedUnit: String?
    public var milePaceSeconds: Int?
    /// Time per kilometre, for metric users. Nil in lines logged before it existed.
    public var kmPaceSeconds: Int?
    public var distance: Double?
    /// "mi" or "km", as logged.
    public var distanceUnit: String?
    /// 500 m pace, in seconds.
    public var paceSeconds: Int?
    /// Machine level. Cycling, stairs and the elliptical share it.
    public var resistance: Int?
    public var cadence: Int?
    /// The studio's class name for a class ("Signature50: Full Body", "Reformer Flow"). Nil for cardio.
    public var classType: String?
    /// The Pilates class level ("1.5", "All levels"). Nil for cardio, Solid Core, and a class logged without one.
    public var level: String?
    /// Average and highest heart rate in beats per minute, read from Apple Health (an Apple Watch) when the bout was
    /// logged. Nil when Health had none or the option is off.
    public var avgHeartRate: Int?
    public var maxHeartRate: Int?

    public init(activity: CardioActivity, place: CardioPlace, minutes: Double, incline: Double? = nil,
                speed: Double? = nil, speedUnit: String? = nil, milePaceSeconds: Int? = nil, distance: Double? = nil, distanceUnit: String? = nil,
                paceSeconds: Int? = nil, resistance: Int? = nil, cadence: Int? = nil, kmPaceSeconds: Int? = nil,
                classType: String? = nil, level: String? = nil, avgHeartRate: Int? = nil, maxHeartRate: Int? = nil) {
        self.activity = activity
        self.place = place
        self.minutes = minutes
        self.incline = incline
        self.speed = speed
        self.speedUnit = speedUnit
        self.milePaceSeconds = milePaceSeconds
        self.kmPaceSeconds = kmPaceSeconds
        self.distance = distance
        self.distanceUnit = distanceUnit
        self.paceSeconds = paceSeconds
        self.resistance = resistance
        self.cadence = cadence
        self.classType = classType
        self.level = level
        self.avgHeartRate = avgHeartRate
        self.maxHeartRate = maxHeartRate
    }

    /// "Indoor Walk".
    public var name: String { cardioName(activity, place) }

    /// "Incline 6% · 3.5 mph · 20 min", "Reformer Flow · Level 1.5 · 50 min".
    public var summary: String {
        var parts: [String] = []
        if let classType, !classType.isEmpty { parts.append(classType) }
        if let level, !level.isEmpty { parts.append(level.first?.isNumber == true ? "Level \(level)" : level) }
        if let incline { parts.append("Incline \(jsNumber(incline))%") }
        if let speed { parts.append("\(jsNumber(speed)) \(speedUnit ?? "mph")") }
        if let milePaceSeconds { parts.append("\(CardioEntry.paceText(milePaceSeconds)) min/mi") }
        if let kmPaceSeconds { parts.append("\(CardioEntry.paceText(kmPaceSeconds)) min/km") }
        if let paceSeconds { parts.append("\(CardioEntry.paceText(paceSeconds)) /500 m") }
        if let resistance {
            let word = activity == .stairClimber ? "Level" : "Resistance"
            parts.append("\(word) \(resistance)")
        }
        if let cadence { parts.append("\(cadence) rpm") }
        if let distance { parts.append("\(jsNumber(distance)) \(distanceUnit ?? "mi")") }
        if let heart = CardioEntry.heartRateText(avg: avgHeartRate, max: maxHeartRate) { parts.append(heart) }
        let mins = minutes == minutes.rounded() ? jsNumber(minutes) : jsNumber(minutes)
        parts.append("\(mins) min")
        return parts.joined(separator: " \u{00B7} ")
    }

    /// "132 bpm avg, 168 max", "132 bpm avg", "168 bpm max". Nil with neither.
    public static func heartRateText(avg: Int?, max: Int?) -> String? {
        switch (avg, max) {
        case let (a?, m?): return "\(a) bpm avg, \(m) max"
        case let (a?, nil): return "\(a) bpm avg"
        case let (nil, m?): return "\(m) bpm max"
        default: return nil
        }
    }

    public static func paceText(_ seconds: Int) -> String {
        let s = max(0, seconds)
        return "\(s / 60):" + String(format: "%02d", s % 60)
    }

    /// The log line. A leading mark the exercise parser does not treat as a set.
    public var logText: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = (try? encoder.encode(self)) ?? Data("{}".utf8)
        return Self.mark + (String(data: data, encoding: .utf8) ?? "")
    }

    /// Nil when the line is not cardio, or the JSON cannot be read.
    public static func read(_ line: String) -> CardioEntry? {
        let trimmed = line.jsTrim()
        guard trimmed.hasPrefix(mark) else { return nil }
        let json = String(trimmed.dropFirst(mark.count))
        guard let data = json.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(CardioEntry.self, from: data)
    }

    private static let mark = "{cardio}"

    /// `text` (a whole log) with the heart rate taken off every cardio line, for copies that leave the device's own
    /// storage. Heart rate comes from Apple Health, and App Review Guideline 5.1.3(ii) says health data read from
    /// HealthKit may not be stored in iCloud. Every other line, and every cardio line without a heart rate, is left
    /// exactly as it was.
    public static func withoutHeartRate(_ text: String) -> String {
        guard text.contains("HeartRate") else { return text }
        var changed = false
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map { sub -> String in
            let line = String(sub)
            guard line.contains("HeartRate"), var entry = read(line),
                  entry.avgHeartRate != nil || entry.maxHeartRate != nil else { return line }
            entry.avgHeartRate = nil
            entry.maxHeartRate = nil
            changed = true
            let indent = line.prefix { $0 == " " || $0 == "\t" }
            let trailing = line.hasSuffix("\r") ? "\r" : ""
            return indent + entry.logText + trailing
        }
        return changed ? lines.joined(separator: "\n") : text
    }
}

/// "Indoor Walk", "Outdoor Other cardio". A class is just its name ("Pilates").
public func cardioName(_ activity: CardioActivity, _ place: CardioPlace) -> String {
    activity.isClass ? activity.title : "\(place.title) \(activity.title)"
}

/// The catalog order: each activity, indoor then outdoor. Classes are workouts of their own, so they are not here.
public let cardioCatalog: [String] = CardioActivity.allCases.filter { !$0.isClass }.flatMap { activity in
    CardioPlace.allCases.map { cardioName(activity, $0) }
}

/// Nil when `name` is not one of the cardio catalog names or a class ("Solid Core", "Pilates").
public func cardioSpec(_ name: String) -> (activity: CardioActivity, place: CardioPlace)? {
    let key = normName(name)
    for activity in CardioActivity.allCases where activity.isClass && normName(activity.title) == key {
        return (activity, .indoor)
    }
    for activity in CardioActivity.allCases where !activity.isClass {
        for place in CardioPlace.allCases where normName(cardioName(activity, place)) == key {
            return (activity, place)
        }
    }
    return nil
}

/// Cardio lines in one workout, in order.
public func cardioEntries(_ entry: Entry) -> [CardioEntry] {
    entry.lines.compactMap { $0.kind == .cardio ? $0.cardio : nil }
}

// MARK: - Studio classes

/// One class a studio runs: its name and how long it usually is.
public struct StudioClass: Equatable, Hashable, Sendable {
    public let name: String
    public let minutes: Double

    public init(_ name: String, _ minutes: Double) {
        self.name = name
        self.minutes = minutes
    }
}

/// [solidcore]'s class names (renamed 2025; the number is the length in minutes), beginner first.
public let solidCoreClasses: [StudioClass] = [
    StudioClass("Starter50: Intro", 50),
    StudioClass("Foundation50: Basics", 50),
    StudioClass("Signature50: Full Body", 50),
    StudioClass("Focus50: Core + Obliques + Upper", 50),
    StudioClass("Focus50: Core + Obliques + Lower", 50),
    StudioClass("Focus50: Core + Lower + Upper", 50),
    StudioClass("Power30: Core + Lower", 30),
    StudioClass("Power30: Core + Obliques", 30),
    StudioClass("Power30: Core + Upper", 30),
    StudioClass("Advanced50: Full Body", 50),
    StudioClass("Advanced65: Full Body", 65),
]

/// The Pilates classes most studios run: by equipment first, then Club Pilates' formats (the largest US chain).
public let pilatesClasses: [StudioClass] = [
    StudioClass("Reformer", 50),
    StudioClass("Mat", 50),
    StudioClass("Reformer Flow", 50),
    StudioClass("Cardio Sculpt", 50),
    StudioClass("Center + Balance", 50),
    StudioClass("Control", 50),
    StudioClass("Suspend", 50),
    StudioClass("FIT", 50),
    StudioClass("Restore", 50),
    StudioClass("Tower", 50),
    StudioClass("Chair", 50),
    StudioClass("Barre", 50),
    StudioClass("Hot Pilates", 50),
    StudioClass("Intro", 30),
]

/// Pilates levels: the numbered scale (Club Pilates and many studios: 1 beginner, 2 intermediate, 3 advanced)
/// and All levels for an open class.
public let pilatesLevels = ["All levels", "1", "1.5", "2", "2.5", "3"]

/// The classes for a class activity, in the order to offer them. Empty for cardio.
public func studioClasses(_ activity: CardioActivity) -> [StudioClass] {
    switch activity {
    case .solidCore: return solidCoreClasses
    case .pilates: return pilatesClasses
    default: return []
    }
}

/// The class a workout name stands for: "Solid Core", "solidcore", "[solidcore]", "Pilates", "Pilates day".
public func classActivity(_ dayName: String?) -> CardioActivity? {
    guard let dayName, let key = normalizeDay(dayName).key else { return nil }
    let bare = key.replacingOccurrences(of: "[", with: "").replacingOccurrences(of: "]", with: "")
        .replacingOccurrences(of: " day", with: "").replacingOccurrences(of: " ", with: "")
    switch bare {
    case "solidcore": return .solidCore
    case "pilates": return .pilates
    default: return nil
    }
}

/// Whether a workout name is a studio class (Solid Core or Pilates).
public func isClassDay(_ name: String?) -> Bool { classActivity(name) != nil }

/// A workout with no lifting by default: cardio or a class. It plans no exercises and starts on its own card.
public func isActivityDay(_ name: String?) -> Bool { isCardioDay(name) || isClassDay(name) }
