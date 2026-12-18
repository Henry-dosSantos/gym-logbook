import Foundation

// A cardio bout, stored on its own log line. It is not an exercise line, so it never feeds sets, records,
// bests or predictions. Every field except the activity, where it was done, and the minutes is optional, so a
// line written before a field existed still reads.

public enum CardioActivity: String, Codable, CaseIterable, Hashable, Sendable {
    case walk, jog, row, cycling, stairClimber, elliptical, other

    public var title: String {
        switch self {
        case .walk: return "Walk"
        case .jog: return "Jog"
        case .row: return "Row"
        case .cycling: return "Cycling"
        case .stairClimber: return "Stair Climber"
        case .elliptical: return "Elliptical"
        case .other: return "Other cardio"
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

    public init(activity: CardioActivity, place: CardioPlace, minutes: Double, incline: Double? = nil,
                speed: Double? = nil, speedUnit: String? = nil, milePaceSeconds: Int? = nil, distance: Double? = nil, distanceUnit: String? = nil,
                paceSeconds: Int? = nil, resistance: Int? = nil, cadence: Int? = nil, kmPaceSeconds: Int? = nil) {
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
    }

    /// "Indoor Walk".
    public var name: String { cardioName(activity, place) }

    /// "Incline 6% · 3.5 mph · 20 min".
    public var summary: String {
        var parts: [String] = []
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
        let mins = minutes == minutes.rounded() ? jsNumber(minutes) : jsNumber(minutes)
        parts.append("\(mins) min")
        return parts.joined(separator: " \u{00B7} ")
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
}

/// "Indoor Walk", "Outdoor Other cardio".
public func cardioName(_ activity: CardioActivity, _ place: CardioPlace) -> String {
    "\(place.title) \(activity.title)"
}

/// The catalogue order: each activity, indoor then outdoor.
public let cardioCatalogue: [String] = CardioActivity.allCases.flatMap { activity in
    CardioPlace.allCases.map { cardioName(activity, $0) }
}

/// Nil when `name` is not one of the cardio catalogue names.
public func cardioSpec(_ name: String) -> (activity: CardioActivity, place: CardioPlace)? {
    let key = normName(name)
    for activity in CardioActivity.allCases {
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
