import Foundation

// The round days and weights a chart is marked at. As few as say enough, more as it zooms in, and one set gives way to the
// next by degrees while the chart moves. Pure: no UIKit, no SwiftUI.

/// A day along the bottom of a chart.
public struct DateMark: Equatable, Sendable {
    public enum Name: Equatable, Sendable {
        /// "22"
        case day
        /// "Dec 22"
        case monthAndDay
        /// "Dec"
        case month
        /// "2026"
        case year
    }

    public let date: Date
    public let name: Name
    /// 1: there. Less while it comes or goes.
    public let strength: Double
}

/// A weight up the side of a chart.
public struct WeightMark: Equatable, Sendable {
    public let value: Double
    public let strength: Double
}

/// How near a chart is to where it comes to rest, 0 to 1: `length` is what it shows now, `aim` what it is on its way to.
/// `margin`: fingers have it (`reachMargin`), or it glides after them.
public func chartRest(_ length: Double, aim: Double, margin: Double) -> Double {
    guard length > 0, aim > 0 else { return 1 }
    return (1 - min(1, abs(log(length / aim)) / 0.08)) * (1 - min(1, max(0, margin) / reachMargin))
}

/// How much marks `room` points apart are there, when they need `least`. At rest they are or they aren't: nothing stays half
/// drawn. `aim`: how far apart they will be at rest.
private func markStrength(_ room: Double, aim: Double, least: Double, rest: Double) -> Double {
    let t = max(0, min(1, (room / least - 0.92) / 0.16)), moving = t * t * (3 - 2 * t)
    return moving + ((aim >= least ? 1 : 0) - moving) * max(0, min(1, rest))
}

private enum DateStep: CaseIterable {
    case day, week, month, quarter, halfYear, year, twoYears, fiveYears

    var months: Int {
        switch self {
        case .day, .week: return 0
        case .month: return 1
        case .quarter: return 3
        case .halfYear: return 6
        case .year: return 12
        case .twoYears: return 24
        case .fiveYears: return 60
        }
    }

    var length: Double { self == .day ? 86400 : self == .week ? 7 * 86400 : Double(months) * 30.436875 * 86400 }

    /// The least room its marks need from one to the next, for their names to stand beside each other.
    var least: Double {
        switch self {
        case .day: return 20
        case .week: return 46
        case .month, .quarter, .halfYear: return 34
        case .year, .twoYears, .fiveYears: return 38
        }
    }
}

/// The days a chart from `start` to `end`, `width` points across, is marked at. `aim`: how long a stretch it is on its way
/// to, `rest`: `chartRest`. `scale`: how much larger than usual the names are.
public func dateMarks(from start: Date, to end: Date, width: Double, aim: Double, rest: Double, scale: Double = 1,
                      calendar: Calendar = .log) -> [DateMark] {
    let length = end.timeIntervalSince(start)
    guard length > 0, width > 0, aim > 0 else { return [] }
    var out: [Date: DateMark] = [:]
    // The finest first. Each has what is left of the room the finer ones don't take.
    var taken = 0.0
    for step in DateStep.allCases {
        let there = max(taken, step == .fiveYears ? 1 : markStrength(width * step.length / length, aim: width * step.length / aim,
                                                                      least: step.least * scale, rest: rest))
        let strength = there - taken
        taken = there
        guard strength > 0.001 else { continue }
        for date in days(step, from: start, to: end, calendar) {
            let old = out[date]
            // A name stays what the stronger of the two calls it.
            let name = old.map { $0.strength >= strength ? $0.name : dayName(date, step, calendar) } ?? dayName(date, step, calendar)
            out[date] = DateMark(date: date, name: name, strength: min(1, strength + (old?.strength ?? 0)))
        }
    }
    return out.values.sorted { $0.date < $1.date }
}

private func dayName(_ date: Date, _ step: DateStep, _ calendar: Calendar) -> DateMark.Name {
    if step == .week { return .monthAndDay }
    if step == .day, calendar.component(.day, from: date) != 1 { return .day }
    return calendar.component(.month, from: date) == 1 ? .year : .month
}

private func days(_ step: DateStep, from start: Date, to end: Date, _ calendar: Calendar) -> [Date] {
    var out: [Date] = []
    var date: Date?
    let add: DateComponents
    switch step {
    case .day:
        date = calendar.startOfDay(for: start)
        add = DateComponents(day: 1)
    case .week:
        date = calendar.dateInterval(of: .weekOfYear, for: start)?.start
        add = DateComponents(day: 7)
    default:
        let now = calendar.dateComponents([.year, .month], from: start)
        let months = (now.year ?? 0) * 12 + (now.month ?? 1) - 1, first = months / step.months * step.months
        date = calendar.date(from: DateComponents(year: first / 12, month: first % 12 + 1, day: 1))
        add = DateComponents(month: step.months)
    }
    while let next = date, next <= end, out.count < 60 {
        if next >= start { out.append(next) }
        // The start of the day, whatever the clocks did.
        date = calendar.date(byAdding: add, to: next).map { calendar.startOfDay(for: $0) }
    }
    return out
}

/// The round weights from `low` to `high` a chart `height` points tall is marked at: every 1, 2, 2.5, 5, 10, 25, 50
/// and so on (no 20s: plates make 25s), the least that leaves `least` points between them. `aim`: how many it is on its way to show, `rest`: `chartRest`.
public func weightMarks(from low: Double, to high: Double, height: Double, aim: Double, rest: Double, least: Double = 40) -> [WeightMark] {
    let span = high - low
    guard span > 0, span.isFinite, height > 0, aim > 0, aim.isFinite else { return [] }
    var out: [(value: Double, strength: Double)] = [], taken = 0.0
    // From well under the least that can fit, both now and at rest.
    var power = pow(10, floor(log10(min(span, aim) / height * least)) - 1)
    while taken < 0.999, power < max(span, aim) * 100 {
        for factor in power < 10 ? [1, 2, 2.5, 5] : [1, 2.5, 5] where taken < 0.999 {
            let step = factor * power
            let there = max(taken, markStrength(height * step / span, aim: height * step / aim, least: least, rest: rest))
            let strength = there - taken
            taken = there
            guard strength > 0.001 else { continue }
            var count = (low / step).rounded(.up)
            while count * step <= high {
                let value = count * step
                if let i = out.firstIndex(where: { abs($0.value - value) < step * 0.001 }) {
                    out[i].strength = min(1, out[i].strength + strength)
                } else {
                    out.append((value, strength))
                }
                count += 1
            }
        }
        power *= 10
    }
    return out.sorted { $0.value < $1.value }.map { WeightMark(value: $0.value, strength: $0.strength) }
}

/// Where `dates` stand between the first and the last, 0 to 1. A single day, or several at once, stand at the end.
public func datePlaces(_ dates: [Date]) -> [Double] {
    guard let first = dates.first, let last = dates.last, last > first else { return dates.map { _ in 1 } }
    let span = last.timeIntervalSince(first)
    return dates.map { $0.timeIntervalSince(first) / span }
}
