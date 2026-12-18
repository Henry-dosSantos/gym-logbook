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

/// The tab order: Workout sits right after Today and exists only while a session is underway.
public func tabOrder(sessionActive: Bool) -> [String] {
    sessionActive ? ["today", "workout", "history", "progress", "settings"] : ["today", "history", "progress", "settings"]
}
