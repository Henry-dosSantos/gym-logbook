import Foundation

// How far up and down the exercise chart reaches for the stretch of time it shows. Pure: no UIKit, no SwiftUI.

/// How far past each side of the chart a session still counts while fingers move it, in charts. See `chartReach`.
public let reachMargin = 0.2

/// The lowest and highest weight the chart has to fit. `loads`: every session, oldest first; `places`: how far across the
/// chart each stands (0 the left side, 1 the right); `easier`: those the line passes by (`easierDays`). `goal`: where the
/// goal stands, and how much of the way there from the line's last session is shown (0 to 1).
///
/// Everything drawn is inside it: the sessions on the chart, and the line where it leaves through a side. With a `margin`
/// a session just past a side counts too, less and less over that much more of the chart. Without one it counts until the
/// moment it leaves and not at all from then on: right for a chart that stands still, but under a finger zooming four
/// years by one end a session leaves nearly every frame, and with each low or high one the whole line jumped to a new
/// height.
public func chartReach(_ loads: [Double], at places: [Double], easier: [Bool],
                       goal: (load: Double, shown: Double) = (0, 0), margin: Double = 0) -> (low: Double, high: Double) {
    var low = Double.infinity, high = -Double.infinity
    func include(_ value: Double) {
        low = min(low, value)
        high = max(high, value)
    }
    for i in loads.indices where places[i] >= 0 && places[i] <= 1 { include(loads[i]) }
    var first: Int?, last: Int?
    for i in loads.indices where !easier[i] {
        if let before = last, places[before] < 0 || places[i] > 1 {
            for side in [0.0, 1.0] where places[before] < side && places[i] > side {
                include(chartLine(at: side, from: (places[before], loads[before]), to: (places[i], loads[i])))
            }
        }
        first = first ?? i
        last = i
    }
    // The goal's line comes out of the last session, so that stays in even off to the left.
    if let last, places[last] <= 1 {
        include(loads[last])
        include(loads[last] + (goal.load - loads[last]) * goal.shown)
    }
    // Only days before the first session: nothing to fit yet but the one the line will begin with.
    if let first, places[first] > 1 { include(loads[first]) }
    guard low <= high else { return (0, 0) }
    guard margin > 0 else { return (low, high) }

    // What the chart would have to fit if it reached a little further, for every little up to the margin, averaged. That is
    // never less than what is drawn, and it changes no faster than the chart moves.
    var before = places.lastIndex { $0 < 0 } ?? -1, after = places.firstIndex { $0 > 1 } ?? places.count
    var lowSum = 0.0, highSum = 0.0, left = 1.0
    while true {
        let toLeft = before >= 0 ? -places[before] : .infinity, toRight = after < places.count ? places[after] - 1 : .infinity
        let far = min(toLeft, toRight) / margin
        guard far < 1 else { break }
        let rest = 1 - far * far * (3 - 2 * far)
        lowSum += low * (left - rest)
        highSum += high * (left - rest)
        left = rest
        if toLeft <= toRight {
            include(loads[before])
            before -= 1
        } else {
            include(loads[after])
            after += 1
        }
    }
    return (lowSum + low * left, highSum + high * left)
}

/// The drawn line's height at `x` across, between two sessions. Each stretch is a cubic Bézier whose handles sit a quarter
/// of the way in, level with their ends, so x(t) and y(t) are both "ease" curves: solve x(t) = x by bisection, then read
/// y(t).
public func chartLine(at x: Double, from a: (x: Double, load: Double), to b: (x: Double, load: Double)) -> Double {
    let span = b.x - a.x
    guard span > 0 else { return b.load }
    let target = (x - a.x) / span
    // x(t) with control points 0, 0.25, 0.75, 1.
    func across(_ t: Double) -> Double {
        let u = 1 - t
        return 3 * u * u * t * 0.25 + 3 * u * t * t * 0.75 + t * t * t
    }
    var low = 0.0, high = 1.0
    for _ in 0..<30 {
        let middle = (low + high) / 2
        if across(middle) < target { low = middle } else { high = middle }
    }
    let t = (low + high) / 2
    return a.load + (b.load - a.load) * t * t * (3 - 2 * t)
}
