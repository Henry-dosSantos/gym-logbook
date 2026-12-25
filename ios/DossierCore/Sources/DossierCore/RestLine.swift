import Foundation

/// What the voice says when a rest is over: that it is ("Time's up."), the exercise, then its set. "Time's up. Bench.
/// 275 for 5." The opening words are the user's own when they typed some; without an exercise they are all there is.
public func restLine(opening: String, exercise: String?, set: SetInput?, warmup: Bool = false) -> String {
    var parts = [opening, exercise].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
    if let set { parts.append((warmup ? "Warm-up, " : "") + spokenSet(set)) }
    return parts.filter { !$0.isEmpty }
        .map { ".!?\u{2026}".contains($0.last ?? ".") ? $0 : $0 + "." }
        .joined(separator: " ")
}

/// A set the way a lifter says it: "275 for 5", "one hundred tens for 8", "Max for 3", "12 reps", "95 to failure".
func spokenSet(_ set: SetInput) -> String {
    let reps = set.failure ? "to failure" : set.measure == nil ? "for \(set.countText)" : "for \(set.measure!.phrase)"
    switch set.weight {
    case nil: return set.failure ? "To failure" : set.repsPhrase
    case .max: return "Max \(reps)"
    case let .band(band): return "\(band.phrase) \(reps)"
    // A voice can read "110s" as seconds, or as a decade.
    case let .number(n): return "\(set.pair ? spokenPair(n) : jsNumber(n)) \(reps)"
    }
}

/// 110 in each hand: "one hundred tens". 60: "sixties".
private func spokenPair(_ n: Double) -> String {
    let words = NumberFormatter()
    words.locale = Locale(identifier: "en_US")
    words.numberStyle = .spellOut
    guard let said = words.string(from: NSNumber(value: n)) else { return "\(jsNumber(n)) each" }
    if said.hasSuffix("y") { return said.dropLast() + "ies" }
    return said + (said.hasSuffix("x") ? "es" : "s")
}
