import Foundation

// The periods the Progress chart can show, and the stretch of time it is zoomed into. Pure: no UIKit, no SwiftUI.

public enum ProgressPeriod: String, CaseIterable, Hashable, Sendable {
    case oneWeek, twoWeeks, oneMonth, threeMonths, sixMonths, nineMonths, ytd, oneYear, twoYears, threeYears
    case fourYears, fiveYears, sevenYears, tenYears, all

    public var title: String {
        switch self {
        case .oneWeek: return "1W"
        case .twoWeeks: return "2W"
        case .oneMonth: return "1M"
        case .threeMonths: return "3M"
        case .sixMonths: return "6M"
        case .nineMonths: return "9M"
        case .ytd: return "YTD"
        case .oneYear: return "1Y"
        case .twoYears: return "2Y"
        case .threeYears: return "3Y"
        case .fourYears: return "4Y"
        case .fiveYears: return "5Y"
        case .sevenYears: return "7Y"
        case .tenYears: return "10Y"
        case .all: return "All"
        }
    }

    /// Whole months back from now, for the fixed periods of a month or more.
    public var months: Int? {
        switch self {
        case .oneMonth: return 1
        case .threeMonths: return 3
        case .sixMonths: return 6
        case .nineMonths: return 9
        case .oneYear: return 12
        case .twoYears: return 24
        case .threeYears: return 36
        case .fourYears: return 48
        case .fiveYears: return 60
        case .sevenYears: return 84
        case .tenYears: return 120
        case .oneWeek, .twoWeeks, .ytd, .all: return nil
        }
    }

    /// Days back from now, for the week periods.
    public var days: Int? {
        switch self {
        case .oneWeek: return 7
        case .twoWeeks: return 14
        default: return nil
        }
    }

    /// "in 3 months", "this year"; empty for All (the caller says "since <first>").
    public var phrase: String {
        switch self {
        case .oneWeek: return "in a week"
        case .twoWeeks: return "in 2 weeks"
        case .oneMonth: return "in a month"
        case .threeMonths: return "in 3 months"
        case .sixMonths: return "in 6 months"
        case .nineMonths: return "in 9 months"
        case .ytd: return "this year"
        case .oneYear: return "in a year"
        case .twoYears: return "in 2 years"
        case .threeYears: return "in 3 years"
        case .fourYears: return "in 4 years"
        case .fiveYears: return "in 5 years"
        case .sevenYears: return "in 7 years"
        case .tenYears: return "in 10 years"
        case .all: return ""
        }
    }

    /// The fixed periods, shortest first (YTD and All move, so they are not here).
    static let fixed: [ProgressPeriod] = [.oneWeek, .twoWeeks, .oneMonth, .threeMonths, .sixMonths, .nineMonths,
                                          .oneYear, .twoYears, .threeYears, .fourYears, .fiveYears, .sevenYears,
                                          .tenYears]
}

/// Where the period starts. All starts at `first` (the first workout in the whole log), so it really is all of it.
public func periodStart(_ period: ProgressPeriod, now: Date, first: Date?, calendar: Calendar = .log) -> Date {
    if let months = period.months {
        return calendar.date(byAdding: .month, value: -months, to: now) ?? now
    }
    if let days = period.days {
        return calendar.date(byAdding: .day, value: -days, to: now) ?? now
    }
    if period == .ytd {
        let year = calendar.component(.year, from: now)
        return calendar.date(from: DateComponents(year: year, month: 1, day: 1)) ?? now
    }
    return min(first ?? now, now)
}

/// One period to choose: the period and its place among them by length, 0 the shortest, 1 the longest.
public struct PeriodStop: Equatable, Sendable {
    public let period: ProgressPeriod
    public let position: Double

    public init(period: ProgressPeriod, position: Double) {
        self.period = period
        self.position = position
    }
}

/// The periods worth offering for a log that starts at `first`. A period is offered only when the log goes back
/// past it with room to spare (it must be at most 85% of the whole log), so the longest stop is never a near copy
/// of All, and no stop shows empty time before the first workout. Week stops are offered only for logs under a
/// year, so a long log's slider is not crowded. Without `first`: 1M to 3Y, as before.
public func availablePeriods(now: Date, first: Date?, calendar: Calendar = .log) -> [ProgressPeriod] {
    guard let first else {
        return [.oneMonth, .threeMonths, .sixMonths, .ytd, .nineMonths, .oneYear, .twoYears, .threeYears, .all]
    }
    let span = max(0, now.timeIntervalSince(first))
    func fits(_ period: ProgressPeriod) -> Bool {
        let length = now.timeIntervalSince(periodStart(period, now: now, first: first, calendar: calendar))
        return length > 0 && length <= span * 0.85
    }
    let year = 365.2425 * 86400
    var periods = ProgressPeriod.fixed.filter { period in
        guard fits(period) else { return false }
        if period.days != nil && span >= year { return false }
        // Past 4 years of log, 9M sits too close to 6M and 1Y to earn a label.
        if period == .nineMonths && span >= 4 * year { return false }
        return true
    }
    if fits(.ytd) { periods.append(.ytd) }
    periods.append(.all)
    return periods
}

/// The slider's stops, left to right. The fixed periods are evenly spaced; YTD sits between them where its length
/// falls (on Dec 14 it is 11.4 months, so it sits most of the way from 9M to 1Y; in mid-January it sits before
/// 1M). All is the right end, and is the whole log, however long. With `first`, only the periods the log goes back
/// past are stops (see `availablePeriods`): three months of log gives 1W, 2W, 1M and All.
public func periodStops(now: Date, first: Date? = nil, calendar: Calendar = .log) -> [PeriodStop] {
    let periods = availablePeriods(now: now, first: first, calendar: calendar)
    let fixed = periods.filter { $0 != .ytd && $0 != .all }
    func length(_ period: ProgressPeriod) -> Double {
        max(0, now.timeIntervalSince(periodStart(period, now: now, first: first, calendar: calendar)))
    }
    // Index scale: fixed stops at 0, 1, 2...; All one past the last.
    let allIndex = Double(fixed.count)
    var indexed: [(ProgressPeriod, Double)] = fixed.enumerated().map { ($1, Double($0)) }
    indexed.append((.all, allIndex))

    if periods.contains(.ytd) {
        let ytd = length(.ytd)
        // Anchors by length: each fixed stop, then All (the whole log, or past 3Y without a first date).
        var anchors = fixed.enumerated().map { (length: length($1), index: Double($0)) }
        let allLength = first == nil ? length(.threeYears) * 1.5 : length(.all)
        anchors.append((allLength, allIndex))
        let index: Double
        if let lowest = anchors.first, ytd <= lowest.length {
            // Before the first stop: from -1 (no time) up to the first stop's index.
            index = lowest.length > 0 ? ytd / lowest.length - 1 : -1
        } else {
            var found = allIndex
            for (a, b) in zip(anchors, anchors.dropFirst()) where ytd <= b.length {
                found = a.index + (ytd - a.length) / max(1, b.length - a.length) * (b.index - a.index)
                break
            }
            index = found
        }
        indexed.append((.ytd, index))
    }
    let low = min(0, indexed.map(\.1).min() ?? 0)
    let high = allIndex
    func position(_ index: Double) -> Double { high > low ? (index - low) / (high - low) : 1 }
    return indexed.map { PeriodStop(period: $0.0, position: position($0.1)) }
        .stableSorted { $0.position < $1.position }
}

/// How long the log runs, down to the day: "2 years, 3 months, 5 days", "3 months", "12 days", "1 day". Counts
/// calendar days from the day of `from` to the day of `to`, so a log started this morning is "Today". `most`: only the
/// first so many, "2 years, 3 months" with two.
public func spanText(from: Date, to: Date, most: Int = 3, calendar: Calendar = .log) -> String {
    let start = calendar.startOfDay(for: min(from, to))
    let end = calendar.startOfDay(for: max(from, to))
    let parts = calendar.dateComponents([.year, .month, .day], from: start, to: end)
    func unit(_ value: Int?, _ name: String) -> String? {
        guard let value, value > 0 else { return nil }
        return "\(value) \(name)\(value == 1 ? "" : "s")"
    }
    let words = [unit(parts.year, "year"), unit(parts.month, "month"), unit(parts.day, "day")].compactMap { $0 }
    return words.isEmpty ? "Today" : words.prefix(most).joined(separator: ", ")
}

/// The stop nearest `position`.
public func nearestStop(_ stops: [PeriodStop], to position: Double) -> PeriodStop? {
    stops.min { abs($0.position - position) < abs($1.position - position) }
}

/// A continuously zoomable time scale. Interpolate the span proportionally so a movement
/// near 1M has the same feel as one near 3Y. Named stops keep their exact calendar dates.
public struct PeriodScale: Sendable {
    public let stops: [PeriodStop]
    public let first: Date?
    public let last: Date?
    private let starts: [Date]
    private let now: Date

    /// `first` and `last`: the first and last session charted.
    public init(now: Date, first: Date?, last: Date? = nil, calendar: Calendar = .log) {
        self.now = now
        self.first = first
        self.last = last
        stops = periodStops(now: now, first: first, calendar: calendar)
        starts = stops.map { periodStart($0.period, now: now, first: first, calendar: calendar) }
    }

    public func start(at position: Double) -> Date {
        guard let hi = stops.firstIndex(where: { $0.position >= position }) else { return starts.last ?? now }
        guard hi > 0, position < stops[hi].position else { return starts[hi] }
        let lo = hi - 1
        let fraction = (position - stops[lo].position) / (stops[hi].position - stops[lo].position)
        let a = log1p(max(0, now.timeIntervalSince(starts[lo])) / 86400)
        let b = log1p(max(0, now.timeIntervalSince(starts[hi])) / 86400)
        return now.addingTimeInterval(-86400 * expm1(a + (b - a) * fraction))
    }

    /// The right edge: today for every period, the last session for All, and gliding from one to the other between
    /// All and the stop before it. Never before `start(at:)`.
    public func end(at position: Double) -> Date {
        guard let last, let all = stops.last else { return now }
        let before = stops.dropLast().last?.position ?? all.position
        let part = all.position > before ? min(1, max(0, (position - before) / (all.position - before))) : 1
        let sinceLast = max(0, now.timeIntervalSince(last))
        return now.addingTimeInterval(-part * min(sinceLast, max(0, now.timeIntervalSince(start(at: position)))))
    }
}

/// The closest the chart zooms in: 10 days across.
public let closestZoom: TimeInterval = 10 * 86400

/// The stretch of time a zoom shows: `base` made `span` long around the day at `fraction` of it (0 left, 1 right), which
/// stays where it is on the chart. Never closer than `closestZoom`: there `base` comes back untouched, so more zooming
/// moves nothing. Kept inside `bounds`.
public func zoomedWindow(_ base: ClosedRange<Date>, to span: TimeInterval, at fraction: Double,
                         within bounds: ClosedRange<Date>) -> ClosedRange<Date> {
    let shown = base.upperBound.timeIntervalSince(base.lowerBound)
    let total = bounds.upperBound.timeIntervalSince(bounds.lowerBound)
    let span = min(total, max(closestZoom, span))
    if shown <= closestZoom + 1, span <= shown + 1 { return base }
    let start = base.lowerBound.addingTimeInterval(fraction * (shown - span))
    return placed(start, span, within: bounds)
}

/// The stretch two fingers show, pinching and sliding at once: `base` made `span` long, the day that was under the point
/// between them at `from` (0 left, 1 right) now at `to`. Never closer than `closestZoom`; there it only slides. Kept inside
/// `bounds`.
public func heldWindow(_ base: ClosedRange<Date>, to span: TimeInterval, from: Double, at to: Double,
                       within bounds: ClosedRange<Date>) -> ClosedRange<Date> {
    let shown = base.upperBound.timeIntervalSince(base.lowerBound)
    let total = bounds.upperBound.timeIntervalSince(bounds.lowerBound)
    let span = min(total, max(min(shown, closestZoom), span))
    return placed(base.lowerBound.addingTimeInterval(from * shown - to * span), span, within: bounds)
}

/// The strip under the chart, `width` points wide and `bounds` long, and the window on it. The window is never narrower than
/// a finger needs (Henry, 2026-12-27), however short the stretch shown: it is `least` points wider than that stretch at the
/// closest, and as wide as the strip when all of it is shown. In between it is in proportion, so an end or the middle stays
/// under the finger all the way, and the stretch shown is always inside the window drawn.
public struct StripScale: Equatable, Sendable {
    public static let least = 56.0

    public let bounds: ClosedRange<Date>
    public let width: Double

    public init(bounds: ClosedRange<Date>, width: Double) {
        self.bounds = bounds
        self.width = max(1, width)
    }

    private var least: Double { min(Self.least, width / 2) }
    private var length: TimeInterval { max(1, bounds.upperBound.timeIntervalSince(bounds.lowerBound)) }

    /// How long a finger's way of `points` across the strip is.
    public func time(_ points: Double) -> TimeInterval { points / (width - least) * length }

    /// Where the window's ends are for the stretch shown.
    public func edges(_ window: ClosedRange<Date>) -> (left: Double, right: Double) {
        func place(_ date: Date) -> Double {
            min(1, max(0, date.timeIntervalSince(bounds.lowerBound) / length)) * (width - least)
        }
        return (place(window.lowerBound), least + place(window.upperBound))
    }

    /// What a finger that comes down `x` points across holds, with the window showing `window`. An end is held from well
    /// outside it, and the middle keeps 44 points in the narrowest window. All of the strip in the window has nowhere to
    /// move to: each half pulls its own end.
    public func grip(at x: Double, _ window: ClosedRange<Date>) -> StripGrip {
        let (left, right) = edges(window)
        if left < 2, right > width - 2 { return x < width / 2 ? .start : .end }
        let inside = min(22, max(6, (right - left - 44) / 2))
        if x > left - 28, x < left + inside { return .start }
        if x < right + 28, x > right - inside { return .end }
        return .middle
    }
}

/// What a finger on the strip holds: an end of the window (zooms) or its middle (moves it).
public enum StripGrip: Sendable {
    case start, middle, end
}

/// A finger on the strip, in points across it: where it came down, and where it is.
public struct StripFinger: Equatable, Sendable {
    public let id: Int
    public let landed: Double
    public let x: Double

    public init(id: Int, landed: Double, x: Double) {
        self.id = id
        self.landed = landed
        self.x = x
    }
}

/// The strip's window in one or two fingers, from the first that takes it until the last lifts. One holds an end (zooms) or
/// the middle (moves). Two hold an end each, the left one the start: together or apart they zoom, side by side they move.
/// What a finger holds stays under it. One that joins or lifts moves nothing: the others go on from what is shown then.
public struct StripPull: Equatable, Sendable {
    /// How far a finger goes across before it is a drag.
    public static let reach = 8.0

    private struct Hold: Equatable, Sendable {
        let id: Int
        let grip: StripGrip
        /// Where the finger took it, and the stretch shown then.
        let from: Double
        let window: ClosedRange<Date>
        /// What it had gone by the time it was a drag. Taken in one go that was a jump, so it is made up for over the next
        /// points: `made` of it so far, 0 to 1.
        var late = 0.0
        var made = 0.0

        /// How far the finger has pulled what it holds, now that it is at `x`.
        mutating func pulled(to x: Double) -> Double {
            let since = x - from - late
            if late != 0 { made = max(made, min(1, abs(since) / abs(late * 2))) }
            return since + late * made
        }
    }

    /// The stretch shown now.
    public private(set) var window: ClosedRange<Date>
    private let scale: StripScale
    private var holds: [Hold] = []
    /// The stretch shown when the fingers last changed: an end nobody holds stays there.
    private var rest: ClosedRange<Date>

    public init(_ window: ClosedRange<Date>, on scale: StripScale) {
        self.window = window.clamped(to: scale.bounds)
        self.scale = scale
        rest = self.window
    }

    /// The stretch shown with the fingers where they are now, the first to land first. More than two don't count.
    public mutating func move(_ fingers: [StripFinger]) -> ClosedRange<Date> {
        let fingers = Array(fingers.prefix(2))
        if fingers.map(\.id) != holds.map(\.id) { take(fingers) }
        guard !holds.isEmpty else { return window }
        let bounds = scale.bounds
        var start = rest.lowerBound, end = rest.upperBound
        for i in holds.indices {
            let time = scale.time(holds[i].pulled(to: fingers[i].x)), from = holds[i].window
            switch holds[i].grip {
            case .start: start = max(bounds.lowerBound, min(from.lowerBound.addingTimeInterval(time), bounds.upperBound))
            case .end: end = max(bounds.lowerBound, min(from.upperBound.addingTimeInterval(time), bounds.upperBound))
            case .middle:
                window = movedWindow(from, by: time, within: bounds)
                return window
            }
        }
        // Never closer than the closest zoom, or than it already was.
        let closest = min(closestZoom, rest.upperBound.timeIntervalSince(rest.lowerBound))
        if end.timeIntervalSince(start) >= closest {
            window = start...end
        } else if holds.count == 2 {
            window = placed(start.addingTimeInterval((end.timeIntervalSince(start) - closest) / 2), closest, within: bounds)
        } else if holds[0].grip == .start {
            window = end.addingTimeInterval(-closest)...end
        } else {
            window = start...start.addingTimeInterval(closest)
        }
        return window
    }

    /// Other fingers than before: who holds what from here on.
    private mutating func take(_ fingers: [StripFinger]) {
        let before = holds, left = fingers.min { $0.x < $1.x }?.id
        rest = window
        holds = fingers.map { finger in
            let grip: StripGrip = fingers.count == 2 ? (finger.id == left ? .start : .end)
                : scale.grip(at: before.isEmpty ? finger.landed : finger.x, window)
            // It keeps the end it has, unless it had gone on without it (past the closest zoom): the end would jump to it.
            if var was = before.first(where: { $0.id == finger.id }), was.grip == grip, grip != .middle {
                let time = scale.time(was.pulled(to: finger.x))
                let wanted = (grip == .start ? was.window.lowerBound : was.window.upperBound).addingTimeInterval(time)
                let shown = grip == .start ? window.lowerBound : window.upperBound
                if abs(min(max(wanted, scale.bounds.lowerBound), scale.bounds.upperBound).timeIntervalSince(shown)) < 1 { return was }
            }
            guard before.isEmpty, fingers.count == 1 else { return Hold(id: finger.id, grip: grip, from: finger.x, window: window) }
            return Hold(id: finger.id, grip: grip, from: finger.landed, window: window,
                        late: max(-Self.reach, min(Self.reach, finger.x - finger.landed)))
        }
    }
}

/// `base` moved `time` later (earlier: negative), as long as it is, inside `bounds`.
public func movedWindow(_ base: ClosedRange<Date>, by time: TimeInterval, within bounds: ClosedRange<Date>) -> ClosedRange<Date> {
    let base = base.clamped(to: bounds)
    return slidWindow(base, by: -time / max(1, base.upperBound.timeIntervalSince(base.lowerBound)), within: bounds)
}

/// How long a stretch of `span` is after the finger zooming it went `dy` points down (up: negative): twice as long every
/// 55 points down, half as long every 55 up, so a swipe feels the same at every zoom.
public func swipedSpan(_ span: TimeInterval, by dy: Double) -> TimeInterval {
    span * exp2(dy / 55)
}

/// `base` slid sideways by `shift` of its own length (right: earlier days), inside `bounds`.
public func slidWindow(_ base: ClosedRange<Date>, by shift: Double, within bounds: ClosedRange<Date>) -> ClosedRange<Date> {
    let shown = base.upperBound.timeIntervalSince(base.lowerBound)
    let span = min(shown, bounds.upperBound.timeIntervalSince(bounds.lowerBound))
    return placed(base.lowerBound.addingTimeInterval(-shift * shown), span, within: bounds)
}

private func placed(_ start: Date, _ span: TimeInterval, within bounds: ClosedRange<Date>) -> ClosedRange<Date> {
    let start = max(bounds.lowerBound, min(start, bounds.upperBound.addingTimeInterval(-span)))
    return start...max(start, min(bounds.upperBound, start.addingTimeInterval(span)))
}
