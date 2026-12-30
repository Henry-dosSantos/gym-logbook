import Foundation

// A catalog of common exercise names to pick from, and the "did you mean" check for a typed name. Names are
// compared by their exercise key (case and spacing ignored), so a catalog name and the same name in the log are
// one exercise.

/// One body part's names in the catalog, title-cased (`properName`).
public struct CatalogGroup: Equatable, Sendable {
    public let title: String
    public let names: [String]

    public init(_ title: String, _ names: [String]) {
        self.title = title
        self.names = names.map(properName)
    }
}

/// Common exercises by body part, in the order the picker shows them. Each stands where Progress puts it (`bodyPart`).
public let catalogGroups: [CatalogGroup] = [
    CatalogGroup("Chest", [
        "Bench press", "Incline bench press", "Decline bench press", "Dumbbell bench press", "Incline dumbbell press",
        "Machine chest press", "Cable fly", "Dumbbell fly", "Pec deck", "Push ups", "Dips",
    ]),
    CatalogGroup("Back", [
        "Deadlift", "Sumo deadlift", "Trap bar deadlift", "Pull ups", "Chin ups", "Lat pulldown",
        "Close grip lat pulldown", "Barbell row", "Dumbbell row", "Seated cable row", "T bar row", "Chest supported row",
        "Machine row", "Straight arm pulldown", "Shrugs", "Back extension",
    ]),
    CatalogGroup("Shoulders", [
        "Overhead press", "Dumbbell shoulder press", "Machine shoulder press", "Arnold press", "Lateral raises",
        "Cable lateral raises", "Front raises", "Rear delt fly", "Reverse pec deck", "Face pulls", "Upright row",
    ]),
    CatalogGroup("Arms", [
        "Barbell curl", "Dumbbell curl", "Hammer curl", "Preacher curl", "Incline dumbbell curl", "Cable curl",
        "Concentration curl", "Tricep pushdowns", "Rope pushdowns", "Overhead tricep extension", "Skull crushers",
        "Close grip bench press", "Tricep dips", "Wrist curls",
    ]),
    CatalogGroup("Legs", [
        "Squat", "Front squat", "Hack squat", "Leg press", "Bulgarian split squat", "Lunges", "Walking lunges",
        "Goblet squat", "Romanian deadlift", "Leg extension", "Lying leg curl", "Seated leg curl",
        "Hip thrust", "Glute bridge", "Standing calf raises", "Seated calf raises", "Hip abduction", "Hip adduction",
        "Step ups", "Good mornings",
    ]),
    CatalogGroup("Core", [
        "Plank", "Hanging leg raises", "Cable crunch", "Ab wheel", "Sit ups", "Crunches", "Russian twists",
        "Pallof press", "Decline sit ups",
    ]),
    CatalogGroup("Full Body", [
        "Power clean", "Kettlebell swings", "Farmer's carry", "Sled push", "Burpees", "Box jumps",
    ]),
]

/// The same names in one list.
public let exerciseCatalog: [String] = catalogGroups.flatMap(\.names)

/// The closest name to `typed` among `names` when `typed` looks like a typo of it: within one edit for a short
/// name, two for a medium one, three for a long one, spaces ignored ("Pullups" matches "Pull ups"). Nil when the
/// typed name is already one of them (same key), too short to judge, or nothing is close. Earlier names win ties,
/// so pass the user's own exercises first.
public func closeMatch(_ typed: String, among names: [String]) -> String? {
    let n = normName(typed)
    guard n.count >= 3 else { return nil }
    if names.contains(where: { normName($0) == n }) { return nil }
    let limit = n.count <= 5 ? 1 : n.count <= 10 ? 2 : 3
    let squeezed = Array(n.replacingOccurrences(of: " ", with: ""))
    var best: (name: String, distance: Int)?
    for name in names {
        let other = Array(normName(name).replacingOccurrences(of: " ", with: ""))
        if abs(other.count - squeezed.count) > limit { continue }
        let d = editDistance(squeezed, other, cap: limit)
        if d <= limit, best == nil || d < best!.distance { best = (name, d) }
    }
    return best?.name
}

/// Levenshtein distance with adjacent swaps counted as one edit; stops early once every path is over `cap`.
func editDistance(_ a: [Character], _ b: [Character], cap: Int) -> Int {
    if a.isEmpty { return b.count }
    if b.isEmpty { return a.count }
    var prev2 = [Int](repeating: 0, count: b.count + 1)
    var prev = Array(0...b.count)
    var row = [Int](repeating: 0, count: b.count + 1)
    for i in 1...a.count {
        row[0] = i
        var low = row[0]
        for j in 1...b.count {
            let cost = a[i - 1] == b[j - 1] ? 0 : 1
            var v = min(prev[j] + 1, row[j - 1] + 1, prev[j - 1] + cost)
            if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { v = min(v, prev2[j - 2] + 1) }
            row[j] = v
            low = min(low, v)
        }
        if low > cap { return low }
        (prev2, prev, row) = (prev, row, prev2)
    }
    return prev[b.count]
}

// MARK: - Names

/// Joining words and prepositions, lower case inside a name. Left out are the ones that are part of a movement: "Bent
/// Over Row", "Step Up", "Pull Through".
private let smallWords: Set<String> = [
    "a", "an", "and", "the", "or", "nor", "but", "as", "at", "by", "for", "from", "in", "into", "of", "on", "onto",
    "per", "to", "toward", "towards", "vs", "via", "with", "within", "without", "against", "behind", "between",
    "beneath", "under",
]
private let abbreviations: Set<String> = ["db", "bb", "kb", "ez", "rdl", "ohp", "sldl", "ghr", "jm", "bw", "rfe", "ss"]

/// A name as it should read: each word capitalized ("Bench Press"), joining words and prepositions lower case after
/// the first ("Row with Pause"), gym abbreviations in capitals ("DB Row", "RDL"). A word already written with
/// capitals inside it ("McGill") or with a digit is left as it is. Spacing is tidied; nothing else changes, so the
/// exercise key stays the same.
public func properName(_ name: String) -> String {
    let words = name.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
    return words.enumerated().map { i, word in
        if word.dropFirst().contains(where: \.isUppercase) || word.contains(where: \.isNumber) { return word }
        let lower = word.lowercased()
        if abbreviations.contains(lower) { return lower.uppercased() }
        // The letter of "Upper A" is a name, not an article.
        let letter = lower == "a" && (i == 0 || i == words.count - 1 || (word == "A" && !smallWords.contains(words[i - 1].lowercased())))
        if i > 0, smallWords.contains(lower), !letter { return lower }
        // The first letter, also behind a bracket: "(Heavy)".
        guard let first = lower.firstIndex(where: \.isLetter) else { return word }
        return lower[..<first] + lower[first].uppercased() + lower[lower.index(after: first)...]
    }.joined(separator: " ")
}

/// A workout name typed by hand, ready for the log. One you already have keeps its spelling, so typing it again never
/// makes a second one; a new one is capitalized (`properName`). `old` is the name being changed: left as it was it
/// stays, and changing only its capitals works too.
public func typedDayName(_ typed: String, known: [String], renaming old: String? = nil) -> String {
    let name = cleanDayName(typed)
    guard !name.isEmpty, name != old, !known.contains(name) else { return name }
    let key = normalizeDay(name).key
    if let old, normalizeDay(old).key == key { return properName(name) }
    return known.first { normalizeDay($0).key == key } ?? properName(name)
}

// MARK: - Bodyweight

private let bodyweightWords = [
    "pull up", "pullup", "chin up", "chinup", "push up", "pushup", "press up", "dip", "plank", "sit up", "situp",
    "crunch", "leg raise", "knee raise", "burpee", "lunge", "air squat", "bodyweight squat", "pistol", "box jump",
    "jump", "back extension", "hyperextension", "glute bridge", "step up", "inverted row", "muscle up",
    "mountain climber", "russian twist", "ab wheel", "rollout", "hollow", "v up", "flutter kick", "bird dog",
    "dead bug", "superman", "calf raise", "nordic", "l sit", "handstand", "bear crawl", "jumping jack", "sprint",
    "run", "skip", "wall sit", "hanging", "toes to bar", "dragon flag",
]

/// Whether a set of `name` can be bodyweight (no weight): it has been logged that way before, or the name is a
/// bodyweight movement ("Pull ups", "Dips", "Plank"). A cable, machine or barbell lift ("Tricep extension") is not.
public func bodyweightPossible(_ doc: Doc, _ settings: Settings, _ name: String) -> Bool {
    let key = exerciseKey(name, settings.aliases)
    let n = " " + key.replacingOccurrences(of: "-", with: " ") + " "
    let squeezed = key.replacingOccurrences(of: " ", with: "")
    if bodyweightWords.contains(where: { n.contains(" " + $0) || squeezed.contains($0.replacingOccurrences(of: " ", with: "")) }) {
        return true
    }
    // For a time a weight is an extra: battle ropes, a stretch.
    if usesTime(doc, settings, name) { return true }
    return sessionsOf(doc, key, doc.entries.count, settings.aliases, true)
        .contains { session in session.sets.contains { ($0.reps != nil || $0.measure != nil) && $0.weight == nil } }
}
