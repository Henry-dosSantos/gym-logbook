import Foundation

// A catalogue of common exercise names to pick from, and the "did you mean" check for a typed name. Names are
// compared by their exercise key (case and spacing ignored), so a catalogue name and the same name in the log are
// one exercise.

/// Common exercises, grouped loosely by body part, in the spelling the app writes.
public let exerciseCatalogue: [String] = [
    // Chest
    "Bench press", "Incline bench press", "Decline bench press", "Dumbbell bench press", "Incline dumbbell press",
    "Machine chest press", "Cable fly", "Dumbbell fly", "Pec deck", "Push ups", "Dips",
    // Back
    "Deadlift", "Romanian deadlift", "Pull ups", "Chin ups", "Lat pulldown", "Close grip lat pulldown",
    "Barbell row", "Dumbbell row", "Seated cable row", "T bar row", "Chest supported row", "Machine row",
    "Straight arm pulldown", "Face pulls", "Shrugs", "Back extension",
    // Shoulders
    "Overhead press", "Dumbbell shoulder press", "Machine shoulder press", "Arnold press", "Lateral raises",
    "Cable lateral raises", "Front raises", "Rear delt fly", "Reverse pec deck", "Upright row",
    // Arms
    "Barbell curl", "Dumbbell curl", "Hammer curl", "Preacher curl", "Incline dumbbell curl", "Cable curl",
    "Concentration curl", "Tricep pushdowns", "Rope pushdowns", "Overhead tricep extension", "Skull crushers",
    "Close grip bench press", "Tricep dips", "Wrist curls",
    // Legs
    "Squat", "Front squat", "Hack squat", "Leg press", "Bulgarian split squat", "Lunges", "Walking lunges",
    "Goblet squat", "Leg extension", "Lying leg curl", "Seated leg curl", "Hip thrust", "Glute bridge",
    "Standing calf raises", "Seated calf raises", "Hip abduction", "Hip adduction", "Step ups", "Good mornings",
    "Sumo deadlift", "Trap bar deadlift",
    // Core
    "Plank", "Hanging leg raises", "Cable crunch", "Ab wheel", "Sit ups", "Crunches", "Russian twists",
    "Pallof press", "Decline sit ups",
    // Full body and conditioning
    "Power clean", "Kettlebell swings", "Farmer's carry", "Sled push", "Burpees", "Box jumps",
]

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
