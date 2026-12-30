import Foundation

// How far up and down the exercise chart reaches for the stretch of time it shows. Pure: no UIKit, no SwiftUI.

/// How far past each side of the chart a session still counts while fingers move it, in charts. See `chartReach`.
public let reachMargin = 0.2

/// How the chart follows the fingers that zoom it. Zooming out fast, a finger adds as much as the whole chart shows between
/// two frames: sessions were on it before its height had made any room, and the line was thrown to where they fit. So on the
/// way out the time glides too, evenly by how many times longer the stretch gets, and the height looks further ahead.
public struct ZoomGlide: Sendable {
    /// Longer or shorter by this much is a zoom, less only a finger that trembles.
    static let turn = 1.05

    /// It is getting longer, or did last.
    public private(set) var widens = false
    /// It got longer at some point since the fingers came down.
    public private(set) var widened = false
    /// How far across the chart the day that stands still is while it gets longer: 0 the left side, 1 the right.
    public private(set) var still = 1.0
    /// The time glides by its ratio, else by its length. Going out by length, the first frames did nearly all of it.
    public private(set) var byRatio = true
    /// The shortest stretch since it last got shorter, and the longest since it last got longer.
    private var shortest: ClosedRange<Date>
    private var longest: ClosedRange<Date>

    /// `window`: the stretch shown when the fingers came down.
    public init(_ window: ClosedRange<Date>) {
        shortest = window
        longest = window
    }

    /// How far past its sides sessions count for its height (`chartReach`).
    public var margin: Double { max(widens ? 0.7 : reachMargin, speed * Self.ahead) }

    /// How long the time takes to come after the fingers, and the height after what it has to fit, in seconds (the response
    /// of their springs). In a race along the strip, as on the way out, the time takes longer and the height less: the
    /// height is on its way before the sessions it makes room for are there. As quick as at rest, the time threw them onto
    /// the chart first and the line jumped after them.
    public var timeResponse: Double { 0.12 + (0.3 - 0.12) * hurry }
    public var heightResponse: Double { Self.calmHeight + (0.25 - Self.calmHeight) * hurry }
    /// The height's under a finger on the chart itself, where the time stays exactly under it.
    public static let calmHeight = 0.4

    /// 0: the finger moves the chart as slowly as a hand does; 1: it zooms out, or slides two charts a second or more.
    private var hurry: Double { widens ? 1 : max(0, min(1, (speed * Self.ahead - 0.25) / 0.45)) }

    /// While the window races along the strip the chart shows a longer stretch, always at least what passes in a fifth of a
    /// second, and comes back to `window` as it slows down (Henry's pick, 2026-12-30). At its own zoom most of what was on
    /// it was gone by the next frame, which no glide makes even. How many times longer, as a logarithm: 0 is `window` itself.
    public func opening(of window: ClosedRange<Date>, within whole: ClosedRange<Date>) -> Double {
        guard !widens else { return 0 }
        return log(max(1, min(speed * 0.2, Self.length(whole) / Self.length(window))))
    }

    /// How far ahead the height looks while the window slides, in seconds at its speed.
    static let ahead = 0.3
    /// How fast it slides, in charts a second. A zoom by one end is no slide.
    private var speed = 0.0
    private var last: (window: ClosedRange<Date>, time: TimeInterval)?

    /// The fingers show `window` now, at `time` in seconds.
    public mutating func move(to window: ClosedRange<Date>, at time: TimeInterval = 0) {
        slide(to: window, at: time)
        let length = Self.length(window)
        if widens {
            if length > Self.length(longest) {
                longest = window
            } else if length * Self.turn < Self.length(longest) {
                widens = false
                shortest = window
            }
        } else if length < Self.length(shortest) {
            shortest = window
            if !widened, length * Self.turn < Self.length(longest) { byRatio = false }
        } else if length > Self.length(shortest) * Self.turn {
            widens = true
            widened = true
            byRatio = true
            longest = window
        }
        if length > Self.length(shortest) * 1.01 {
            let left = max(0, shortest.lowerBound.timeIntervalSince(window.lowerBound))
            let right = max(0, window.upperBound.timeIntervalSince(shortest.upperBound))
            if left + right > 0 { still = left / (left + right) }
        }
    }

    /// The fingers have stopped where they are.
    public mutating func rest() { speed = 0 }

    private mutating func slide(to window: ClosedRange<Date>, at time: TimeInterval) {
        defer { last = (window, time) }
        guard let last, time > last.time else { return }
        let left = window.lowerBound.timeIntervalSince(last.window.lowerBound)
        let right = window.upperBound.timeIntervalSince(last.window.upperBound)
        let slid = left * right > 0 ? min(abs(left), abs(right)) / Self.length(window) : 0, passed = time - last.time
        // Over the last tenth of a second: one late frame is no stop, and none is a rush.
        speed += (slid / passed - speed) * (1 - exp(-passed / 0.1))
    }

    private static func length(_ window: ClosedRange<Date>) -> TimeInterval {
        max(1, window.upperBound.timeIntervalSince(window.lowerBound))
    }
}

/// How far a height still gliding gives way to what is on the chart now (1: all of it has to fit), by how far ahead it
/// looks. While the window races along the strip a session is there for a frame or two, and making room for each threw
/// the whole line up and down; then it may run off the top for those.
public func chartGive(_ margin: Double) -> Double { max(0, min(1, (3 - margin) / 2)) }

/// The stretch drawn partway through a glide: its length by the ratio (`length`), with the day `still` across standing where
/// it is. `end` and `linear`: the right edge and the length, glided evenly. The length by the ratio is never the longer one, so
/// what is drawn is always inside what the even glide shows: never past today or the first session.
public func glidedEnd(_ end: Double, linear: Double, length: Double, still: Double) -> Double {
    end - (1 - still) * (linear - length)
}

/// The stretch `opening` times longer (`ZoomGlide.opening`) than the one that ends at `end` and is `length` long, around its
/// middle and never past either end of `whole`. All in seconds since the reference date.
public func openedStretch(end: Double, length: Double, opening: Double, within whole: ClosedRange<Double>) -> (end: Double, length: Double) {
    let most = whole.upperBound - whole.lowerBound
    guard opening > 0, length < most else { return (end, length) }
    let long = min(most, length * exp(opening))
    return (max(whole.lowerBound + long, min(whole.upperBound, end - length / 2 + long / 2)), long)
}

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
