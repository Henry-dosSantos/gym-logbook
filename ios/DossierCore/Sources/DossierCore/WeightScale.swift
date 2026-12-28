/// Conversion at the display and input boundaries. A change of units never rewrites the log.
/// What is shown has at most two decimal places; the log keeps the full value (six places), and an edit that
/// leaves the shown number alone hands back the stored one, so switching units back and forth never drifts.
public struct WeightScale: Sendable, Equatable {
    private let factor: Double

    public init(from: String, to: String) {
        factor = from == to ? 1 : to == "kg" ? 0.45359237 : 1 / 0.45359237
    }

    /// Two decimal places at most, also in the log's own unit: a weight typed in the other unit is stored with
    /// six ("132.277357"), and must not show them all when the display switches back.
    public func shown(_ n: Double) -> Double {
        (n * factor * 100).rounded() / 100
    }

    public func stored(_ n: Double, original: Double? = nil) -> Double {
        if let original, shown(original) == n { return original }
        return factor == 1 ? n : (n / factor * 1_000_000).rounded() / 1_000_000
    }

    public func weight(_ w: Weight?) -> Weight? {
        guard case let .number(n)? = w else { return w }
        return .number(shown(n))
    }

    public func input(_ w: Weight?, original: Weight? = nil) -> Weight? {
        guard case let .number(n)? = w else { return w }
        return .number(stored(n, original: original?.value))
    }

    public func set(_ s: SetInput) -> SetInput {
        var value = s
        value.weight = weight(s.weight)
        if !s.drops.isEmpty { value.drops = s.drops.map(set) }
        return value
    }

    public func edit(_ s: SetInput?, original: SetInput) -> SetInput? {
        guard var s else { return nil }
        s.weight = input(s.weight, original: original.weight)
        return s
    }
}

/// Only unambiguous barbell movements and established short names opt in.
private let barbellLifts: Set<String> = [
    "squat", "squats", "back squat", "front squat", "barbell squat", "barbell back squat",
    "barbell front squat", "low bar squat", "high bar squat", "pause squat",
    "bench", "bench press", "barbell bench press", "flat bench press", "paused bench press",
    "incline barbell bench press", "close grip bench press", "deadlift", "deadlifts",
    "barbell deadlift", "conventional deadlift", "sumo deadlift", "romanian deadlift",
    "barbell romanian deadlift", "rdl", "rdls", "overhead press", "ohp", "barbell overhead press",
    "military press", "barbell row", "barbell rows", "bent over barbell row", "pendlay row"
]

public func exerciseUnit(_ name: String, aliases: [[String]], overrides: [String: String],
                         powerlifter: Bool, general: String) -> String {
    let key = exerciseKey(name, aliases)
    if let explicit = overrides[key] { return explicit }
    let group = aliases.first { $0.first.map(normName) == key } ?? []
    for member in group {
        if let explicit = overrides[normName(member)] { return explicit }
    }
    return powerlifter && (barbellLifts.contains(key) || group.contains { barbellLifts.contains(normName($0)) })
        ? "kg" : general
}
