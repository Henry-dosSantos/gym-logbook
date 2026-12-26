import Foundation

// Port of src/core/onerm.ts: the Wathan formula.

/// Estimated one-rep max for `reps` at `weight`, or nil when it cannot be estimated.
public func estimate1RM(_ weight: Double, _ reps: Double) -> Double? {
    if weight <= 0 || reps < 1 { return nil }
    if reps == 1 { return weight }
    return (100 * weight) / (48.8 + 53.8 * exp(-0.075 * reps))
}

/// What `weight` for `reps` is worth at `goalReps`, for a goal that takes the real set: 290 for 4 is worth 316 for 1.
/// The lower of two estimates (`estimate1RM` and Brzycki's): this one says what is left to do, and must not promise a
/// lift that isn't there. Reps past 12 count as 12, unless the goal asks for more.
public func worth(_ weight: Double, _ reps: Double, at goalReps: Double) -> Double? {
    guard weight > 0, reps >= 1, goalReps >= 1 else { return nil }
    let done = min(reps, max(12, goalReps))
    if done == goalReps { return weight }
    guard let a = estimate1RM(1, done), let b = estimate1RM(1, goalReps) else { return nil }
    guard done < 37, goalReps < 37 else { return weight * a / b }
    return weight * min(a / b, (37 - goalReps) / (37 - done))
}

/// The estimated 1RM to show beside a set: a single is the weight itself; 2 to 12 reps use `estimate1RM`. Nil for
/// bodyweight, "max", or more than 12 reps (the estimate drifts too far to be useful there).
public func shownOneRM(_ set: SetInput) -> Double? {
    guard case let .number(w)? = set.weight, (1...12).contains(set.reps) else { return nil }
    return estimate1RM(w, Double(set.reps))
}

// MARK: - Calculator formulas

/// The published one-rep-max formulas the calculator offers. Every one gives the weight itself for a single: a
/// single is an actual 1RM, not an estimate (Epley would otherwise add 3.3%).
public enum OneRMFormula: String, CaseIterable, Codable, Sendable {
    case brzycki, epley, wathan, mayhew, oconner, lombardi, lander

    public var title: String {
        switch self {
        case .brzycki: return "Brzycki"
        case .epley: return "Epley"
        case .wathan: return "Wathan"
        case .mayhew: return "Mayhew"
        case .oconner: return "O'Conner"
        case .lombardi: return "Lombardi"
        case .lander: return "Lander"
        }
    }

    /// The formula suited to `reps`: 2 to 5 Brzycki, 6 to 10 Epley, 11 and up Mayhew. Nil for a single, which
    /// needs none.
    public static func recommended(reps: Int) -> OneRMFormula? {
        switch reps {
        case ...1: return nil
        case 2...5: return .brzycki
        case 6...10: return .epley
        default: return .mayhew
        }
    }

    /// The estimated 1RM for `reps` at `weight`; the weight itself for a single. Nil without a weight, below one
    /// rep, or where the formula breaks down (Brzycki at 37 reps or more, Lander at 38 or more).
    public func estimate(_ weight: Double, _ reps: Int) -> Double? {
        guard weight > 0, reps >= 1 else { return nil }
        if reps == 1 { return weight }
        let r = Double(reps)
        switch self {
        case .brzycki:
            return r < 37 ? weight * 36 / (37 - r) : nil
        case .epley:
            return weight * (1 + r / 30)
        case .wathan:
            return 100 * weight / (48.8 + 53.8 * exp(-0.075 * r))
        case .mayhew:
            return 100 * weight / (52.2 + 41.9 * exp(-0.055 * r))
        case .oconner:
            return weight * (1 + 0.025 * r)
        case .lombardi:
            return weight * pow(r, 0.10)
        case .lander:
            let d = 101.3 - 2.67123 * r
            return d > 0 ? 100 * weight / d : nil
        }
    }

    /// The weight this formula says goes for `reps` with a one-rep max of `oneRM`: the estimate run backwards, so
    /// `weight(forOneRM: estimate(w, r)!, reps: r)` gives back `w`. The 1RM itself for a single; nil where
    /// `estimate` is nil.
    public func weight(forOneRM oneRM: Double, reps: Int) -> Double? {
        guard oneRM > 0, reps >= 1 else { return nil }
        if reps == 1 { return oneRM }
        guard let factor = estimate(1, reps), factor > 0 else { return nil }
        return oneRM / factor
    }
}

/// The step the calculator rounds to, a pair of the smallest usual plates: 5 lb or 2.5 kg.
public func loadableStep(_ unit: String) -> Double { unit.lowercased().hasPrefix("kg") ? 2.5 : 5 }

extension OneRMFormula {
    /// What goes for `reps` after a set of `typed` for `typedReps`, rounded to a weight that can be loaded. The set
    /// typed comes back as it was, and rounding never puts fewer reps under it or more reps over it. Nil where
    /// `estimate` is.
    public func loadable(typed: Double, typedReps: Int, reps: Int, step: Double) -> Double? {
        if reps == typedReps { return typed > 0 && reps >= 1 ? typed : nil }
        guard step > 0, let oneRM = estimate(typed, typedReps), let exact = weight(forOneRM: oneRM, reps: reps) else { return nil }
        let rounded = max(step, (exact / step).rounded() * step)
        return reps < typedReps ? max(rounded, typed) : min(rounded, typed)
    }
}
