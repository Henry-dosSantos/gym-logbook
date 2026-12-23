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
