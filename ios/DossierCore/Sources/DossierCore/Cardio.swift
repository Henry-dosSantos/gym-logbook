import Foundation

// A cardio bout, stored on its own log line. It is not an exercise line, so it never feeds sets, records,
// bests or predictions. Every field except the activity, where it was done, and the minutes is optional, so a
// line written before a field existed still reads.

public enum CardioActivity: String, Codable, CaseIterable, Hashable, Sendable {
    case walk, jog, row, cycling, stairClimber, elliptical, other
    /// Studio classes. They are logged like a cardio bout (a time, on their own line) but are their own workout
    /// name, carry a class type, and have no indoor or outdoor. `solidCore` is the core class (its raw value stays
    /// as first written, so old lines still read); the app shows it by a generic name, never a studio's brand.
    case solidCore, pilates

    /// A studio class (core class, Pilates) rather than a cardio machine or outing.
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
        case .solidCore: return "Core class"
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
    /// The class's type ("Full body 50", "Reformer"). Nil for cardio. Free text: older lines keep whatever was logged.
    public var classType: String?
    /// The Pilates class level ("1.5", "All levels"). Nil for cardio, a core class, and a class logged without one.
    public var level: String?
    /// A class's average and highest heart rate in beats per minute, and its time in each zone, read from Apple Health
    /// (`ClassHeart`). Nil when Health had none or the option is off. Never in iCloud (`withoutHeartRate`).
    public var avgHeartRate: Int?
    public var maxHeartRate: Int?
    public var heartRateZones: [HeartZone]?
    /// When a class began, "18:00" (24-hour, local). Nil for cardio and lines logged before it existed.
    public var startTime: String?
    /// The user's own word for a sport ("BJJ"). Its activity is `other`, which is what a line without this reads as.
    public var sport: String?
    /// Apple Health's id of the workout this was added from (`RecordedBout`). Nil for a bout logged by hand. A line with
    /// one never goes to iCloud (`logForICloud`).
    public var healthID: String?

    public init(activity: CardioActivity, place: CardioPlace, minutes: Double, incline: Double? = nil,
                speed: Double? = nil, speedUnit: String? = nil, milePaceSeconds: Int? = nil, distance: Double? = nil, distanceUnit: String? = nil,
                paceSeconds: Int? = nil, resistance: Int? = nil, cadence: Int? = nil, kmPaceSeconds: Int? = nil,
                classType: String? = nil, level: String? = nil, avgHeartRate: Int? = nil, maxHeartRate: Int? = nil,
                startTime: String? = nil, sport: String? = nil) {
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
        self.startTime = startTime
        self.sport = sport
    }

    /// "Indoor Walk", "BJJ".
    public var name: String { sport ?? cardioName(activity, place) }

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

    /// The seconds of a pace typed on the number pad, never more than `most`. "8:30" and "830" are the same, and "8" is
    /// eight minutes. What makes no such time is seconds: "90" where 90 minutes is too much, or "575". Nil for nothing
    /// usable.
    public static func typedPace(_ text: String, most: Int) -> Int? {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        let seconds: Int
        if parts.count == 2 {
            // "8:" on its way to "8:30" is eight minutes.
            guard let m = Int(parts[0]), let s = parts[1].isEmpty ? 0 : Int(parts[1]), (0..<60).contains(s) else { return nil }
            seconds = m * 60 + s
        } else if let n = Int(text) {
            if text.count > 2, n % 100 < 60 {
                seconds = n / 100 * 60 + n % 100
            } else {
                seconds = text.count < 3 && n * 60 <= most ? n * 60 : n
            }
        } else {
            return nil
        }
        return seconds > 0 ? min(most, seconds) : nil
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

    /// The bout in one system's units, for a form that opens on it: 3.4 mph logged before a change to metric is
    /// 5.5 km/h. Speeds and distances to a tenth, paces to the second. What is in the right unit already stays as it is.
    public func inUnits(metric: Bool) -> CardioEntry {
        var out = self
        let perMile = 1.609344
        func tenth(_ n: Double) -> Double { (n * 10).rounded() / 10 }
        if let speed, (speedUnit == "km/h") != metric {
            out.speed = tenth(metric ? speed * perMile : speed / perMile)
        }
        if speed != nil { out.speedUnit = metric ? "km/h" : "mph" }
        if let distance, (distanceUnit == "km") != metric {
            out.distance = tenth(metric ? distance * perMile : distance / perMile)
        }
        if distance != nil { out.distanceUnit = metric ? "km" : "mi" }
        if metric, let pace = milePaceSeconds {
            out.kmPaceSeconds = kmPaceSeconds ?? Int((Double(pace) / perMile).rounded())
            out.milePaceSeconds = nil
        } else if !metric, let pace = kmPaceSeconds {
            out.milePaceSeconds = milePaceSeconds ?? Int((Double(pace) * perMile).rounded())
            out.kmPaceSeconds = nil
        }
        return out
    }

    /// `text` (a whole log) with the heart rate taken off every cardio line, for copies that leave the device's own
    /// storage. Heart rate comes from Apple Health, and App Review Guideline 5.1.3(ii) says health data read from
    /// HealthKit may not be stored in iCloud. Every other line, and every cardio line without a heart rate, is left
    /// exactly as it was.
    public static func withoutHeartRate(_ text: String) -> String {
        guard contains(text, "eartRate") else { return text }
        var changed = false
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map { sub -> String in
            let line = String(sub)
            guard contains(line, "eartRate"), let entry = read(line), entry.withoutHeart != entry else { return line }
            changed = true
            let indent = line.prefix { $0 == " " || $0 == "\t" }
            let trailing = line.hasSuffix("\r") ? "\r" : ""
            return indent + entry.withoutHeart.logText + trailing
        }
        return changed ? lines.joined(separator: "\n") : text
    }

    /// Whether any line was added from Apple Health.
    static func mentionsHealth(_ text: String) -> Bool { contains(text, "healthID") }

    /// Looked for byte by byte: `String.contains` takes 80 times as long on a long log.
    private static func contains(_ text: String, _ word: StaticString) -> Bool {
        var text = text
        return text.withUTF8 { bytes in
            guard let start = bytes.baseAddress else { return false }
            return memmem(start, bytes.count, word.utf8Start, word.utf8CodeUnitCount) != nil
        }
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

/// Nil when `name` is not one of the cardio catalog names, a class ("Core class", "Solid Core", "Pilates") or a sport
/// the log has.
public func cardioSpec(_ name: String) -> (activity: CardioActivity, place: CardioPlace)? {
    let key = normName(name)
    // A class by any of its names: "Core class", a user's own "Solid Core", "Pilates".
    if let activity = classActivity(name) { return (activity, .indoor) }
    for activity in CardioActivity.allCases where !activity.isClass {
        for place in CardioPlace.allCases where normName(cardioName(activity, place)) == key {
            return (activity, place)
        }
    }
    return isSport(name) ? (.other, .indoor) : nil
}

/// Whether `name` is a sport on some cardio line of the log ("BJJ"). It is never a lift.
public func isSport(_ name: String) -> Bool { RenamedActivities.shared.hasSport(normName(name)) }

/// The workout's name on a day with nothing but this sport. Nil when the word would read as a lifting day or a class.
func sportDay(_ sport: String) -> String? {
    // The log ends a workout's name at a dash or a comma: "Jiu-Jitsu" would be "Jiu".
    let name = normalizeDashes(sport).map { "-/:().,".contains($0) ? " " : String($0) }.joined()
        .split(separator: " ").joined(separator: " ")
    return isCardioDay(name) || renamedActivity("Cardio", to: name) != nil ? name : nil
}

/// The log is what says which names are sports, so that is known on every device and after a restore.
func learnSport(_ sport: String) {
    guard !isSport(sport) else { return }
    let day = sportDay(sport).flatMap { normalizeDay($0).key }
    RenamedActivities.shared.learn(sport: normName(sport), day: day)
}

/// Cardio lines in one workout, in order.
public func cardioEntries(_ entry: Entry) -> [CardioEntry] {
    entry.lines.compactMap { $0.kind == .cardio ? $0.cardio : nil }
}

// MARK: - Studio classes

/// One class a studio runs: its name and how long it usually is.
public struct StudioClass: Equatable, Hashable, Sendable, Identifiable {
    public let name: String
    public let minutes: Double
    public var id: String { name }

    public init(_ name: String, _ minutes: Double) {
        self.name = name
        self.minutes = minutes
    }
}

/// Core class types, generic on purpose: studios' own class names are their branding, so the app ships none.
/// One for one, in the same order, with the lineup of the best-known core studio (2025), named by what each works
/// and its length, so a member can tell which is which: a short code (letter for the format, then the minutes)
/// before what it works. Users can add or rename types to their studio's exact names.
public let solidCoreClasses: [StudioClass] = [
    StudioClass("I 50 · Intro", 50),
    StudioClass("B 50 · Basics", 50),
    StudioClass("S 50 · Full body", 50),
    StudioClass("F 50 · Core + obliques + upper", 50),
    StudioClass("F 50 · Core + obliques + lower", 50),
    StudioClass("F 50 · Core + lower + upper", 50),
    StudioClass("P 30 · Core + lower", 30),
    StudioClass("P 30 · Core + obliques", 30),
    StudioClass("P 30 · Core + upper", 30),
    StudioClass("A 50 · Full body", 50),
    StudioClass("A 65 · Full body", 65),
]

/// Pilates class types by equipment and style, the words most studios use. No chain's own format names.
public let pilatesClasses: [StudioClass] = [
    StudioClass("Reformer", 50),
    StudioClass("Mat", 50),
    StudioClass("Tower", 50),
    StudioClass("Chair", 50),
    StudioClass("Cardio reformer", 50),
    StudioClass("Barre", 50),
    StudioClass("Hot Pilates", 50),
    StudioClass("Stretch", 50),
    StudioClass("Intro", 30),
]

/// Pilates levels: the numbered scale many studios use (1 beginner, 2 intermediate, 3 advanced)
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

/// The class a workout name stands for: "Core class", a user's own "Solid Core" / "[solidcore]", "Pilates",
/// "Pilates day".
public func classActivity(_ dayName: String?) -> CardioActivity? {
    guard let dayName, let key = normalizeDay(dayName).key else { return nil }
    return builtInClass(dayName) ?? RenamedActivities.shared[key].flatMap(CardioActivity.init).flatMap { $0.isClass ? $0 : nil }
}

/// The class `dayName` stands for by its words alone.
func builtInClass(_ dayName: String) -> CardioActivity? {
    guard let key = normalizeDay(dayName).key else { return nil }
    let bare = key.replacingOccurrences(of: "[", with: "").replacingOccurrences(of: "]", with: "")
        .replacingOccurrences(of: " day", with: "").replacingOccurrences(of: " ", with: "")
    switch bare {
    case "solidcore", "coreclass": return .solidCore
    case "pilates": return .pilates
    default: return nil
    }
}

/// Whether a workout name is a studio class (core class or Pilates).
public func isClassDay(_ name: String?) -> Bool { classActivity(name) != nil }

/// A workout with no lifting by default: cardio or a class. It plans no exercises and starts on its own card.
public func isActivityDay(_ name: String?) -> Bool { isCardioDay(name) || isClassDay(name) }

/// What a renamed cardio day or class still is. Its new name ("Reformer" for Pilates) doesn't say it, and without this
/// it would plan sets like a lifting day. The app keeps the names in its preferences and hands them over here.
final class RenamedActivities: @unchecked Sendable {
    static let shared = RenamedActivities()
    static let cardio = "cardio"
    private let lock = NSLock()
    private var kinds: [String: String] = [:]
    private var sports: Set<String> = []

    subscript(key: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return kinds[key]
    }

    func learn(_ more: [String: String]) {
        lock.lock()
        defer { lock.unlock() }
        kinds.merge(more) { $1 }
    }

    func hasSport(_ key: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return sports.contains(key)
    }

    func learn(sport: String, day: String?) {
        lock.lock()
        defer { lock.unlock() }
        sports.insert(sport)
        if let day, kinds[day] == nil { kinds[day] = Self.cardio }
    }

    func forget(_ key: String) {
        lock.lock()
        defer { lock.unlock() }
        kinds[key] = nil
    }
}

/// Tells every check for a class or a cardio day about names given by a rename (day key to kind).
public func learnRenamedActivities(_ kinds: [String: String]) { RenamedActivities.shared.learn(kinds) }

public func forgetRenamedActivity(_ key: String) { RenamedActivities.shared.forget(key) }

/// The entry to remember when `old` is renamed to `new`, a name no workout has yet. Nil when the new name says what it
/// is by itself ("Pilates", "Leg day", "Arms") or `old` is a lifting day.
public func renamedActivity(_ old: String, to new: String) -> (key: String, kind: String)? {
    guard let key = normalizeDay(new).key, !isActivityDay(new), !isRestDay(new), muscleParts(for: key) == nil,
          liftingWords.isDisjoint(with: key.split(separator: " ").map(String.init)) else { return nil }
    if let activity = classActivity(old) { return (key, activity.rawValue) }
    return isCardioDay(old) ? (key, RenamedActivities.cardio) : nil
}

private let liftingWords: Set<String> = ["chest", "back", "arm", "arms", "shoulder", "shoulders", "biceps", "triceps", "glutes", "full"]
