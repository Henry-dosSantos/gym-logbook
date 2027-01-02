import Foundation

/// Between which weights a lift usually stood around a day.
public struct UsualRange: Equatable, Sendable {
    public let low: Double
    public let high: Double
}

/// For each of `points` (as charted, oldest first), the usual range around its day (Henry's pick "Dotted edges",
/// 2026-12-30). It follows the lift: a line through the sessions of the 9 weeks before and after, the near ones pulling
/// most, and how far they stand from it. So it is the same for a day whatever period is shown.
///
/// Nil with fewer than 8 sessions there, for a day the chart's line passes by (`easier`, see `easierDays`), and on a line
/// with the whole stack on it, whose reps stand over the weights and are no weights.
public func usualRanges(_ points: [ProgressPoint], easier: [Bool]) -> [UsualRange?] {
    guard !points.contains(where: \.isMax) else { return points.map { _ in nil } }
    let near = 63.0
    let line = points.indices.filter { !easier[$0] }
    let days: [Double] = points.map { $0.date.timeIntervalSinceReferenceDate / 86400 }
    var out: [UsualRange?] = points.map { _ in nil }
    var from = 0, to = 0
    for i in line {
        let day = days[i]
        while days[line[from]] <= day - near { from += 1 }
        while to < line.count, days[line[to]] < day + near { to += 1 }
        guard to - from >= 8 else { continue }
        // Sums of the pulls, and of the days and weights with them.
        var w = 0.0, ww = 0.0, wx = 0.0, wy = 0.0
        let around = line[from..<to].map { j -> (x: Double, y: Double, pull: Double) in
            let x = days[j] - day, share = abs(x) / near
            let rest = 1 - share * share * share
            return (x, points[j].load, rest * rest * rest)
        }
        for p in around {
            w += p.pull
            ww += p.pull * p.pull
            wx += p.pull * p.x
            wy += p.pull * p.y
        }
        let mx = wx / w, my = wy / w
        var sxx = 0.0, sxy = 0.0
        for p in around {
            sxx += p.pull * (p.x - mx) * (p.x - mx)
            sxy += p.pull * (p.x - mx) * (p.y - my)
        }
        // As many sessions as pull in full.
        let count = w * w / ww
        guard sxx > 0, count > 4 else { continue }
        let slope = sxy / sxx, middle = my - slope * mx
        var left = 0.0
        for p in around {
            let off = p.y - middle - slope * p.x
            left += p.pull * off * off
        }
        let swing = student80(count - 2) * (left / w * count / (count - 2)).squareRoot()
        // Always the same weight: still a little room, or both edges would lie on the line.
        let room = max(swing, abs(middle) * 0.01)
        out[i] = UsualRange(low: middle - room, high: middle + room)
    }
    return out
}

/// How strongly the usual range's edges are drawn with that many days on the chart: in full for a year and a goal nine months
/// ahead, gone by two years, where the line goes up and down so often that they only run through it. Between the two by
/// degrees, as the chart zooms.
public func usualStrength(days: Double) -> Double { max(0, min(1, (720 - days) / 80)) }
