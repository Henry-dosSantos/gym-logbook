import Foundation

// Timing and arithmetic for hold-to-repeat buttons and hold-and-drag number cards, kept apart from UIKit so it
// can be tested.

/// How long a press must be held before a plus or minus button starts repeating.
public let repeatHoldDelay: Double = 0.4

/// Seconds between repeats once a hold has started repeating. `step` counts repeats so far (0 = the first).
/// Starts at about 8 a second and speeds up smoothly to 25 a second over roughly two seconds.
public func repeatInterval(step: Int) -> Double {
    let slow = 0.13, fast = 0.04
    let t = min(1, Double(max(0, step)) / 20)
    // Ease in: the first few repeats stay countable, then it runs.
    return slow - (slow - fast) * t * t
}

/// The most reps a set takes (rope skips, crunches).
public let mostReps: Double = 999

/// The value a hold-and-drag card shows after `steps` increments (negative = down) from the value at the start
/// of the hold. Always computed from the start, never from the last shown value, so reversing is exact and coming
/// back to step 0 shows the starting value again.
/// An off-grid start (a typed 122 lb with a 5 lb step) lands on the grid with its first step, like the plus and
/// minus buttons: 122 goes to 125 going up, 120 going down. The result stays within `lower...upper`.
public func dragAdjustedValue(start: Double, steps: Int, increment: Double, lower: Double, upper: Double) -> Double {
    let clamped = min(upper, max(lower, start))
    guard increment > 0, steps != 0 else { return clamped }
    let ratio = start / increment
    let onGrid = abs(ratio.rounded() - ratio) < 1e-9
    let n = Double(steps)
    let value: Double
    if onGrid {
        value = (ratio.rounded() + n) * increment
    } else if steps > 0 {
        value = (ratio.rounded(.up) + n - 1) * increment
    } else {
        value = (ratio.rounded(.down) + n + 1) * increment
    }
    return min(upper, max(lower, value))
}

/// The next multiple of `step` above `value`, or the one below it: 122 goes to 125 or 120, 125 to 130 or 120.
/// `converted`: the value was changed from another unit and rounded to two places, so a hundredth off the grid is on it.
public func steppedValue(_ value: Double, up: Bool, step: Double, converted: Bool = false) -> Double {
    guard step > 0 else { return value }
    var ratio = value / step
    if converted, abs(value - ratio.rounded() * step) <= 0.015 { ratio = ratio.rounded() }
    let next = up ? ratio.rounded(.down) + 1 : ratio.rounded(.up) - 1
    return (next * step * 100).rounded() / 100
}

/// Which whole step a vertical drag is on. `travel` is points moved upward since the hold began (down is
/// negative); `pointsPerStep` the travel per increment. A dead zone of `deadZone` points around the start ignores
/// finger jitter, and once on step `current` the finger must go `hysteresis` points past a boundary before the step
/// changes, so a finger resting on a boundary never flickers between two values.
public func dragStep(travel: Double, current: Int, pointsPerStep: Double = 14, deadZone: Double = 6,
                     hysteresis: Double = 3) -> Int {
    guard pointsPerStep > 0 else { return 0 }
    func raw(_ t: Double) -> Int {
        let effective = abs(t) <= deadZone ? 0 : (abs(t) - deadZone) * (t < 0 ? -1 : 1)
        return Int((effective / pointsPerStep).rounded(.towardZero))
    }
    let plain = raw(travel)
    guard plain != current else { return current }
    // Leaving the current step needs the extra margin in the direction of travel.
    let margin = plain > current ? -hysteresis : hysteresis
    let nudged = raw(travel + margin)
    return nudged == current ? current : nudged
}
