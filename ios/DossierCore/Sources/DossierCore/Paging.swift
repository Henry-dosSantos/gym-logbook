import Foundation

// Tab paging and row reordering math, kept here so it can be tested without UIKit.

/// Which page a finger lets go to: 1 the next one, -1 the one before, 0 the page it is on (or already on its way to).
/// `offset`: how far that page is from its place, right of it above zero. `travel` and `speed` (points a second) are the
/// finger's own, right above zero. What counts is where the page would be 0.16 s on: past 24% of the width it turns.
/// A page caught on its way in and flicked on the same way turns too, though it never reached its place: as on the Home
/// Screen, every flick in a row counts.
public func pageTurn(offset: Double, travel: Double, speed: Double, width: Double, released: Bool = true) -> Int {
    guard released, width > 0 else { return 0 }
    let ahead = speed * 0.16, enough = width * 0.24
    let way = abs(speed) > 1 ? speed : offset
    guard way != 0, travel * way > 0 else {
        // Flicked against the drag, it goes back. Let go as it hardly moves back any more, where it is decides.
        guard travel * offset > 0, abs(offset + ahead) > enough, (offset + ahead) * offset > 0 else { return 0 }
        return offset < 0 ? 1 : -1
    }
    let reach = offset * way > 0 ? abs(offset + ahead) : abs(ahead) > width * 0.16 ? abs(travel + ahead) : 0
    guard reach > enough else { return 0 }
    return way < 0 ? 1 : -1
}

/// The critically damped spring a released page lands with: its pace, and its speed as it starts. `left`: how far the page
/// that comes is from its place; `speed`: the finger's (points a second). Measured on the Home Screen of an iPhone 16 Pro
/// (January 2, 2027): a pace of about 23, from the finger's own speed. It never runs past its place and back.
public func pageLanding(left: Double, speed: Double, width: Double) -> (pace: Double, speed: Double) {
    let usual = 24.0, most = 36.0
    guard left != 0, width > 0 else { return (usual, 0) }
    // Ten pages a second: any faster and a page is there without having been seen to move.
    let held = max(-10 * width, min(10 * width, speed))
    // Moving away from where it lands, the spring turns it round.
    guard held * left < 0 else { return (usual, held) }
    let pace = min(most, max(usual, abs(held / left)))
    return (pace, held < 0 ? max(held, -pace * abs(left)) : min(held, pace * abs(left)))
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

/// How far a finger has pulled a page that stands `moved` points past the end: `edgePull` the other way round.
public func edgeReach(_ moved: Double, width: Double) -> Double {
    guard width > 0, moved != 0 else { return 0 }
    let limit = width * 0.55
    let pull = (1 / (1 - min(0.95, abs(moved) / limit)) - 1) * limit / 0.55
    return moved < 0 ? -pull : pull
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
