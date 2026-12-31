import Foundation

// Tab paging and row reordering math, kept here so it can be tested without UIKit.

/// Whether a released tab swipe commits to the next page. `travel` is how far the page moved toward the
/// destination (negative when dragged back past the start), `velocity` the release speed toward it (pt/s).
/// A flick projects 0.16 s ahead; the page commits once the projection passes 24% of the width.
public func pageCommits(travel: Double, velocity: Double, width: Double, released: Bool = true) -> Bool {
    guard released, travel > 0, width > 0 else { return false }
    return travel + velocity * 0.16 > width * 0.24
}

/// The speed factor for the settle after release (UIPercentDrivenInteractiveTransition.completionSpeed).
/// `progress` is 0...1 toward the destination, `duration` the full transition length in seconds.
/// The settle takes about 1.6x the time the finger's own speed would need, clamped to 0.2...0.42 s, so a flick
/// lands quickly and a slow release eases in a little slower. With no usable speed it takes 0.36 s.
public func pageSettleSpeed(progress: Double, commit: Bool, velocity: Double, width: Double,
                            duration: Double) -> Double {
    let fraction = max(0, min(1, commit ? 1 - progress : progress))
    let natural = duration * fraction
    guard natural > 0, width > 0 else { return 1 }
    let remaining = fraction * width
    let speed = max(0, commit ? velocity : -velocity)
    let wanted = min(0.42, max(0.2, speed > 1 ? remaining / speed * 1.6 : 0.36))
    return max(0.4, min(2.5, natural / wanted))
}

/// How long the settle after release takes, in seconds, for a critically damped spring that starts at the finger's
/// speed (the Home Screen feel). `progress` is 0...1 toward the destination and `velocity` is in points per second
/// toward it. A flick lands in about 0.2 s; a slow or still release takes 0.34 s (a touch longer than before, so
/// the landing eases in instead of stopping short); the spring carries the finger's speed so the page never slows
/// down at the moment of release.
public func pageSettleDuration(progress: Double, commit: Bool, velocity: Double, width: Double) -> Double {
    let fraction = max(0, min(1, commit ? 1 - progress : progress))
    guard fraction > 0, width > 0 else { return 0.2 }
    let remaining = fraction * width
    let speed = max(0, commit ? velocity : -velocity)
    // A critically damped spring covers its distance in about 2.2x the time the starting speed alone would need.
    guard speed > 1 else { return 0.34 }
    // Never under 0.24 s: a fast flick that landed in 0.2 s read as the page jumping with no slide at all.
    return min(0.34, max(0.24, remaining / speed * 2.4))
}

/// The spring's starting speed for `UISpringTimingParameters`: the finger's speed as a fraction of the distance left
/// per second, never negative (a release moving away from the destination starts the spring from rest).
public func pageSettleVelocity(progress: Double, commit: Bool, velocity: Double, width: Double) -> Double {
    let fraction = max(0, min(1, commit ? 1 - progress : progress))
    guard fraction > 0.001, width > 0 else { return 0 }
    let speed = max(0, commit ? velocity : -velocity)
    // Capped at 6 lengths a second: a fast flick (up to 40 before) threw the page almost all the way in the first
    // frame or two, so a quick swipe looked like a cut instead of a slide.
    return min(6, speed / (fraction * width))
}

/// The `durationFactor` for `UIViewPropertyAnimator.continueAnimation` so the settle takes `seconds`. UIKit scales what
/// is left of the animator (`duration` times the part still to run: 1 - `fractionComplete` going forward,
/// `fractionComplete` going back), not its whole length.
public func pageSettleFactor(seconds: Double, duration: Double, fractionComplete: Double, commit: Bool) -> Double {
    let part = max(0, min(1, commit ? 1 - fractionComplete : fractionComplete))
    return seconds / max(0.01, duration * part)
}

/// How far the first or last page follows a finger pulling past the end, in points (same sign as `pull`). It starts
/// at about half the finger's speed and slows the further it goes, never passing 55% of the width: the rubber band
/// of a scroll view at its edge.
public func edgePull(_ pull: Double, width: Double) -> Double {
    guard width > 0, pull != 0 else { return 0 }
    let distance = abs(pull)
    let limit = width * 0.55
    let moved = (1 - 1 / (distance * 0.55 / limit + 1)) * limit
    return pull < 0 ? -moved : moved
}

/// Where a lifted row lands. `mids` are the rows' resting mid-Y values in order, `from` the lifted row's index,
/// `current` its present destination and `center` the lifted row's mid-Y now. A row must pass a neighbour's
/// midpoint by 6 pt to move, which gives 12 pt of hysteresis when the finger reverses.
public func reorderDestination(mids: [Double], from: Int, current: Int, center: Double) -> Int {
    guard mids.indices.contains(from) else { return current }
    var next = max(0, min(mids.count - 1, current))
    while next + 1 < mids.count {
        let neighbor = next < from ? next : next + 1
        guard center > mids[neighbor] + 6 else { break }
        next += 1
    }
    while next > 0 {
        let neighbor = next > from ? next : next - 1
        guard center < mids[neighbor] - 6 else { break }
        next -= 1
    }
    return next
}

/// Where Move up or Move down takes `id`: past a whole superset beside it, never into the middle of one, and one that is in
/// a superset only within it. For taking it out of the list and putting it in there. Nil: it can't go that way.
public func shiftedPlace<ID: Equatable>(of id: ID, in ids: [ID], groups: [[ID]], up: Bool) -> Int? {
    guard let at = ids.firstIndex(of: id) else { return nil }
    let next = up ? at - 1 : at + 1
    guard ids.indices.contains(next) else { return nil }
    if let own = groups.first(where: { $0.count > 1 && $0.contains(id) }) { return own.contains(ids[next]) ? next : nil }
    let beside = (groups.first { $0.contains(ids[next]) } ?? []).compactMap { ids.firstIndex(of: $0) }
    return (up ? beside.min() : beside.max()) ?? next
}

/// The tab order: Workout sits right after Today and exists only while a session is underway.
public func tabOrder(sessionActive: Bool) -> [String] {
    sessionActive ? ["today", "workout", "history", "progress", "settings"] : ["today", "history", "progress", "settings"]
}

/// Where something let go at `speed` (points a second) would come to rest by itself, in points from here: UIScrollView's
/// normal deceleration, as Apple works it out in "Designing Fluid Interfaces" (WWDC 2018).
public func coasts(_ speed: Double) -> Double { speed / 1000 * 0.998 / (1 - 0.998) }

/// Whether a card pulled down `pulled` points and let go at `speed` (points a second, down) closes: where it was heading
/// decides, not only how far it had come. Pushed back up as it is let go, it stays. `way`: from its place to off the screen.
public func cardCloses(pulled: Double, speed: Double, way: Double) -> Bool {
    pulled > 30 && pulled + coasts(speed) > min(180, max(60, way / 2))
}

/// How a page let go by a finger goes on to its place at the finger's own speed: a curve with a real end, unlike a spring,
/// for what may only happen once it stands. `rate`: the finger's speed toward that place, as a share of what is left a
/// second. `slope` is how steep the curve starts, in ways per its own time.
public func letGoCurve(rate: Double) -> (seconds: Double, slope: Double) {
    guard rate.isFinite, rate > 0 else { return (0.34, 0) }
    // Steeper than 4 it is nearly there in the first frames, and looks like a cut.
    let seconds = min(0.34, max(0.2, 4 / rate))
    return (seconds, min(4, rate * seconds))
}

/// A switch under a finger that slides over it: 12 points turn it, either way, as often as the finger turns round. `from`:
/// where it was turned last, moved along while the finger goes further that way.
public func switchSlide(isOn: Bool, from: Double, across: Double) -> (isOn: Bool, from: Double) {
    let way = isOn ? across - from : from - across
    if way > 0 { return (isOn, across) }
    return way < -12 ? (!isOn, across) : (isOn, from)
}
