import Foundation

// Port of src/core/onerm.ts: the Wathan formula.

/// Estimated one-rep max for `reps` at `weight`, or nil when it cannot be estimated.
public func estimate1RM(_ weight: Double, _ reps: Double) -> Double? {
    if weight <= 0 || reps < 1 { return nil }
    if reps == 1 { return weight }
    return (100 * weight) / (48.8 + 53.8 * exp(-0.075 * reps))
}

/// The estimated 1RM to show beside a set: a single is the weight itself; 2 to 12 reps use `estimate1RM`. Nil for
/// bodyweight, "max", or more than 12 reps (the estimate drifts too far to be useful there).
public func shownOneRM(_ set: SetInput) -> Double? {
    guard case let .number(w)? = set.weight, (1...12).contains(set.reps) else { return nil }
    return estimate1RM(w, Double(set.reps))
}
