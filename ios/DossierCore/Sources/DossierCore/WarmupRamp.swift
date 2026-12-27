import Foundation

// MARK: - Warm-up ramp

/// The warm-ups to do before the first working set, filled in with one tap. What the person typed is the truth:
/// the ramp copies the last warm-ups logged for this exercise (scaled to today's weight), then the shape of their
/// warm-ups on another lift with the same equipment, and only with nothing typed to learn from is it a plain
/// recommendation. Logged warm-ups keep their "(warm-up)" line, so they never count in any stat.
public struct WarmupRamp: Equatable, Sendable {
    public enum Source: Equatable, Sendable {
        /// This exercise's own warm-ups in workout `entry`, scaled to today's weight.
        case yours(entry: Int)
        /// No warm-ups of this exercise yet: shaped like the warm-ups of `exercise` in workout `entry`.
        case another(exercise: String, entry: Int)
        /// Nothing typed to learn from yet: a recommendation.
        case suggested
    }

    /// In the unit the ramp was asked in (the one shown), lightest first, every one under the working weight. For an
    /// assisted exercise, the most help first, every one with more than the working set.
    public let sets: [SetInput]
    public let source: Source

    public var learned: Bool { source != .suggested }
}

/// The ramp toward `working` (in `unit`, the unit shown; the log's weights are read through `scale`) for `name`,
/// learning only from workouts before `entryIndex`. Nil for a working set without a weight (bodyweight, Max), or
/// one too light to warm up for.
public func warmupRamp(_ doc: Doc, _ settings: Settings, _ name: String, toward working: SetInput,
                       before entryIndex: Int, scale: WeightScale, unit: String) -> WarmupRamp? {
    // The sets of a ramp are counted in reps.
    guard working.measure == nil, case let .number(target)? = working.weight, target > 0, target.isFinite else { return nil }
    let key = exerciseKey(name, settings.aliases)
    let barbell = equipment(name) == .barbell
    let step = unit == "kg" ? 2.5 : 5
    let lightest = barbell ? barWeight(settings, name, unit: unit) : step
    let assisted = isAssisted(key)
    let end = min(max(entryIndex, 0), doc.entries.count)
    let earlier = doc.entries[..<end].reversed()

    // 1. This exercise's own last warm-ups.
    for entry in earlier {
        let warm = warmups(entry, name, settings)
        guard !warm.isEmpty, let top = firstWorkingWeight(entry, key, settings) else { continue }
        let sets = scaled(warm, from: scale.shown(top), to: target, scale: scale, step: step, lightest: lightest,
                          pair: working.pair, assisted: assisted)
        if !sets.isEmpty { return WarmupRamp(sets: sets, source: .yours(entry: entry.index)) }
    }

    // Assisted: a warm-up is the same lift with more help, easiest first.
    if assisted {
        var sets: [SetInput] = []
        for (ratio, reps) in [(1.5, 8), (1.25, 5)] {
            let w = roundTo(ratio * target, step)
            guard w > target + 0.001, w < (sets.last?.weight?.value ?? .infinity) else { continue }
            sets.append(SetInput(weight: .number(w), pair: working.pair, reps: reps))
        }
        return sets.isEmpty ? nil : WarmupRamp(sets: sets, source: .suggested)
    }

    // 2. The shape of their warm-ups on another lift done with the same kind of equipment.
    for entry in earlier {
        var seen: Set<String> = []
        for line in entry.lines where isWarmupLine(line) && line.shorthand == nil {
            guard let other = line.name else { continue }
            let otherKey = exerciseKey(other, settings.aliases)
            guard otherKey != key, !isAssisted(otherKey), seen.insert(otherKey).inserted, (equipment(other) == .barbell) == barbell,
                  let top = firstWorkingWeight(entry, otherKey, settings) else { continue }
            let warm = warmups(entry, other, settings)
            // Another lift's weights mean nothing here: only its percentages and reps carry over.
            let sets = scaled(warm, from: scale.shown(top), to: target, scale: scale, step: step,
                              lightest: lightest, pair: working.pair, copyWhenSame: false)
            if !sets.isEmpty {
                return WarmupRamp(sets: sets, source: .another(exercise: displayName(other), entry: entry.index))
            }
        }
    }

    // 3. Nothing typed yet: a recommendation.
    let plan: [(ratio: Double, reps: Int)] = barbell ? [(0.4, 5), (0.6, 3), (0.8, 2)] : [(0.5, 10), (0.75, 5)]
    var sets: [SetInput] = []
    if barbell, target - lightest >= 0.15 * target {
        sets.append(SetInput(weight: .number(lightest), reps: 10))
    }
    for (ratio, reps) in plan {
        let w = max(lightest, roundTo(ratio * target, step))
        guard w < target - 0.001 else { continue }
        // Steps closer than 15% of the working weight are one warm-up too many.
        if let last = sets.last?.weight?.value, w - last < 0.15 * target { continue }
        sets.append(SetInput(weight: .number(w), pair: working.pair, reps: reps))
    }
    return sets.isEmpty ? nil : WarmupRamp(sets: sets, source: .suggested)
}

/// The weight of the first working set of `key` in `entry` that has one, in the log's unit.
private func firstWorkingWeight(_ entry: Entry, _ key: String, _ settings: Settings) -> Double? {
    guard let exercise = exercisesOf(entry, settings).first(where: { $0.key == key }) else { return nil }
    for set in exercise.sets {
        if case let .number(w)? = set.weight, w > 0 { return w }
    }
    return nil
}

/// Typed warm-ups moved from a working weight of `from` to `to` (both shown). The same working weight keeps
/// them exactly as typed; another one keeps each warm-up's share of it and its reps, rounded to the plate step,
/// never under the bar (or one step) and never at or over the working weight (at or under it when `assisted`).
private func scaled(_ warm: [SetInput], from: Double, to: Double, scale: WeightScale, step: Double,
                    lightest: Double, pair: Bool, copyWhenSame: Bool = true, assisted: Bool = false) -> [SetInput] {
    let shown = warm.map(scale.set)
    if copyWhenSame, abs(from - to) < 0.01 { return shown }
    guard from > 0 else { return [] }
    var out: [SetInput] = []
    for set in shown {
        switch set.weight {
        case let .number(w)?:
            // The empty bar (or anything at or under it) stays the empty bar.
            let moved = w <= lightest + 0.001 ? lightest : max(lightest, roundTo(w / from * to, step))
            guard assisted ? moved > to + 0.001 : moved < to - 0.001 else { continue }
            var copy = set
            copy.weight = .number(moved)
            copy.pair = pair
            out.append(copy)
        case nil:
            // A bodyweight warm-up (arm circles, a set of push-ups): as typed.
            out.append(set)
        case .max?, .band?:
            continue
        }
    }
    return out
}

private func roundTo(_ value: Double, _ step: Double) -> Double {
    ((value / step).rounded() * step * 100).rounded() / 100
}

/// "Squat (warm-up)" is written "Squat" in the ramp's source.
private func displayName(_ name: String) -> String {
    cleanExerciseName(name)
}
