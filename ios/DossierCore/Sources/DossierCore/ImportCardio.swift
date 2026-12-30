import Foundation

// Rows of another app's export that have a time or a distance instead of reps: which are cardio (a line of their own
// in the log) and which are sets (a plank, a carry).

/// A distance in an export and its unit: "m", "km", "ft", "yd" or "mi".
struct ImportedDistance: Equatable {
    var value: Double
    var unit: String

    private static let meters: [String: Double] = ["m": 1, "km": 1000, "ft": 0.3048, "yd": 0.9144, "mi": 1609.344]
    var inMeters: Double { value * (Self.meters[unit] ?? 1) }

    func converted(to other: String, places: Double) -> Double {
        (inMeters / (Self.meters[other] ?? 1) * places).rounded() / places
    }

    /// "km", "Miles", "(meters)", "mi.": nil when it names no unit.
    static func unit(_ word: String) -> String? {
        switch word.lowercased().trimmingCharacters(in: CharacterSet.letters.inverted) {
        case "m", "meter", "meters", "metre", "metres": return "m"
        case "km", "kms", "kilometer", "kilometers", "kilometre", "kilometres": return "km"
        case "ft", "feet", "foot": return "ft"
        case "yd", "yds", "yard", "yards": return "yd"
        case "mi", "mile", "miles": return "mi"
        default: return nil
        }
    }

    /// As a set's distance. Hevy gives a 40 meter carry as 0.04 km, so a short distance goes to meters or yards.
    var setMeasure: SetMeasure {
        if unit == "km", inMeters < 1000 { return .distance(converted(to: "m", places: 1), "m") }
        if unit == "mi", inMeters < 1000 { return .distance(converted(to: "yd", places: 1), "yd") }
        return .distance((value * 100).rounded() / 100, unit)
    }
}

private let cardioNames: [CardioActivity: Set<String>] = [
    .walk: ["walk", "walking", "hike", "hiking", "treadmill walk", "treadmill walking", "incline walk",
            "incline walking", "incline treadmill", "incline treadmill walk", "outdoor walk", "indoor walk", "rucking"],
    .jog: ["run", "running", "jog", "jogging", "treadmill", "treadmill run", "treadmill running", "outdoor run",
           "outdoor running", "indoor run", "indoor running", "trail run", "trail running", "sprint", "sprints",
           "sprinting"],
    .row: ["rowing", "rower", "rowing machine", "indoor rowing", "row erg", "rowerg"],
    .cycling: ["cycling", "bike", "biking", "indoor cycling", "outdoor cycling", "stationary bike", "exercise bike",
               "air bike", "assault bike", "echo bike", "spin bike", "spinning", "recumbent bike", "upright bike",
               "bike erg", "mountain biking"],
    .stairClimber: ["stair machine", "stair climber", "stairclimber", "stairmaster", "stair master", "stair stepper",
                    "stair climbing", "stairs"],
    .elliptical: ["elliptical", "elliptical machine", "elliptical trainer", "cross trainer"],
    .pilates: ["pilates"],
    .other: ["aerobics", "boxing", "climbing", "rock climbing", "hiit", "jump rope", "jumping rope", "skipping rope",
             "skating", "ice skating", "skiing", "ski erg", "ski machine", "snowboarding", "snow shoeing",
             "snowshoeing", "swimming", "swim", "yoga", "stretching", "warm up", "cool down", "dancing", "basketball",
             "soccer", "tennis", "cardio"],
]
/// The bout a row of the app's own spreadsheet stands for: its exercise is the bout's name ("Indoor Walk", "BJJ") and its
/// note the bout's `summary`, which is where the file says how it was done ("Incline 6% · 3.5 mph · 20 min"). Nil for any
/// other row. Seconds and distance changed in the file count over what the note says.
func exportedCardio(_ name: String, note: String, seconds: Double, distance: ImportedDistance?) -> CardioEntry? {
    let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    let known = cardioSpec(name)
    var entry = CardioEntry(activity: known?.activity ?? .other, place: known?.place ?? .indoor, minutes: 0)
    var parts = note.components(separatedBy: " \u{00B7} ")
    guard seconds > 0, !name.isEmpty, let last = parts.popLast(), last.hasSuffix(" min"),
          let minutes = Double(last.dropLast(4)), minutes > 0 else { return nil }
    // Unchanged, the note is the finer one: the file holds whole seconds.
    entry.minutes = abs((minutes * 60).rounded() - seconds) < 1 ? minutes : (seconds / 60 * 100).rounded() / 100

    /// The number before or after its word.
    func number(_ part: String, before word: String) -> Double? {
        part.hasSuffix(word) ? Double(part.dropLast(word.count)).flatMap { $0.isFinite ? $0 : nil } : nil
    }
    func number(_ part: String, after word: String) -> Int? { part.hasPrefix(word) ? Int(part.dropFirst(word.count)) : nil }
    func pace(_ part: String, _ word: String) -> Int? {
        guard part.hasSuffix(word) else { return nil }
        let time = part.dropLast(word.count).split(separator: ":", omittingEmptySubsequences: false).map { Int($0) }
        guard time.count == 2, let minutes = time[0], let seconds = time[1], (0..<60).contains(seconds),
              (0..<1000).contains(minutes) else { return nil }
        return minutes * 60 + seconds
    }
    /// From the end, as `summary` puts them one after the other: what is left is a class's own words, dots and all.
    func take<T>(_ read: (String) -> T?) -> T? {
        guard let part = parts.last, let value = read(part) else { return nil }
        parts.removeLast()
        return value
    }
    if let heart: (avg: Int?, max: Int?) = take({ part in
        if let max = number(part, before: " bpm max") { return (nil, Int(exactly: max)) }
        if let avg = number(part, before: " bpm avg") { return (Int(exactly: avg), nil) }
        let both = part.components(separatedBy: " bpm avg, ")
        guard both.count == 2, let avg = Int(both[0]), let max = number(both[1], before: " max") else { return nil }
        return (avg, Int(exactly: max))
    }) { (entry.avgHeartRate, entry.maxHeartRate) = heart }
    for unit in ["mi", "km"] where entry.distance == nil {
        entry.distance = take { number($0, before: " " + unit) }
        if entry.distance != nil { entry.distanceUnit = unit }
    }
    entry.cadence = take { number($0, before: " rpm").flatMap { Int(exactly: $0) } }
    entry.resistance = take { number($0, after: entry.activity == .stairClimber ? "Level " : "Resistance ") }
    entry.paceSeconds = take { pace($0, " /500 m") }
    entry.kmPaceSeconds = take { pace($0, " min/km") }
    entry.milePaceSeconds = take { pace($0, " min/mi") }
    for unit in ["mph", "km/h"] where entry.speed == nil {
        entry.speed = take { number($0, before: " " + unit) }
        if entry.speed != nil { entry.speedUnit = unit }
    }
    entry.incline = take { $0.hasPrefix("Incline ") ? number(String($0.dropFirst(8)), before: "%") : nil }
    if entry.activity == .pilates {
        entry.level = take { part in
            let bare = part.hasPrefix("Level ") ? String(part.dropFirst(6)) : part
            return pilatesLevels.contains(bare) || bare != part ? bare : nil
        }
    }
    if !parts.isEmpty {
        // Words the app didn't write, on a name it doesn't know: somebody's own note.
        guard known != nil else { return nil }
        entry.classType = parts.joined(separator: " \u{00B7} ")
    }
    if known == nil || isSport(name) { entry.sport = name }

    if let distance, ["mi", "km"].contains(distance.unit),
       distance.unit != entry.distanceUnit || abs(distance.value - (entry.distance ?? 0)) > 1e-6 {
        (entry.distance, entry.distanceUnit) = (distance.value, distance.unit)
    }
    return entry
}

private let outdoorByNature: Set<String> = [
    "run", "running", "jog", "jogging", "walk", "walking", "hike", "hiking", "cycling", "biking", "bike", "rucking",
    "mountain biking", "trail run", "trail running", "skiing", "snowboarding", "snow shoeing", "snowshoeing",
]

/// The cardio bout a row stands for, or nil when it is a set. `raw` is the exercise as the other app wrote it
/// ("Running (Treadmill)"). Ten minutes or more without a weight is taken as cardio whatever it is called.
func importedCardio(_ raw: String, seconds: Double, weighted: Bool, distance: ImportedDistance?,
                    metric: Bool) -> CardioEntry? {
    var base = raw.lowercased()
    var inside = ""
    while let open = base.firstIndex(of: "("), let close = base[open...].firstIndex(of: ")") {
        inside += " " + base[base.index(after: open)..<close]
        base.removeSubrange(open...close)
    }
    base = base.replacingOccurrences(of: "-", with: " ").split(whereSeparator: \.isWhitespace).joined(separator: " ")
    let known = cardioNames.first { $0.value.contains(base) }?.key
    guard seconds > 0, !weighted || known != nil, known != nil || seconds >= 600 else { return nil }
    let activity = known ?? .other
    let words = Set((base + inside).split { !$0.isLetter }.map(String.init))
    let indoor = !words.isDisjoint(with: ["treadmill", "machine", "indoor", "stationary"])
    let outdoor = words.contains("outdoor") || (outdoorByNature.contains(base) && !indoor)
    var entry = CardioEntry(activity: activity, place: outdoor ? .outdoor : .indoor,
                            minutes: max(0.01, (seconds / 60 * 100).rounded() / 100))
    if let distance {
        let unit = metric ? "km" : "mi"
        entry.distanceUnit = ["km", "mi"].contains(distance.unit) ? distance.unit : unit
        entry.distance = distance.converted(to: entry.distanceUnit ?? unit, places: 100)
    }
    // "Other cardio" alone would lose what it was.
    if activity == .other { entry.classType = cleanExerciseName(raw) }
    return entry
}
