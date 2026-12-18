import Foundation

// The periods the Progress chart can show, and where each sits on the period slider. Pure: no UIKit, no SwiftUI.

public enum ProgressPeriod: String, CaseIterable, Hashable, Sendable {
    case oneMonth, threeMonths, sixMonths, nineMonths, ytd, oneYear, twoYears, threeYears, all

    public var title: String {
        switch self {
        case .oneMonth: return "1M"
        case .threeMonths: return "3M"
        case .sixMonths: return "6M"
        case .nineMonths: return "9M"
        case .ytd: return "YTD"
        case .oneYear: return "1Y"
        case .twoYears: return "2Y"
        case .threeYears: return "3Y"
        case .all: return "All"
        }
    }

    /// Whole months back from now, for the fixed periods.
    public var months: Int? {
        switch self {
        case .oneMonth: return 1
        case .threeMonths: return 3
        case .sixMonths: return 6
        case .nineMonths: return 9
        case .oneYear: return 12
        case .twoYears: return 24
        case .threeYears: return 36
        case .ytd, .all: return nil
        }
    }

    /// "in 3 months", "this year"; empty for All (the caller says "since <first>").
    public var phrase: String {
        switch self {
        case .oneMonth: return "in a month"
        case .threeMonths: return "in 3 months"
        case .sixMonths: return "in 6 months"
        case .nineMonths: return "in 9 months"
        case .ytd: return "this year"
        case .oneYear: return "in a year"
        case .twoYears: return "in 2 years"
        case .threeYears: return "in 3 years"
        case .all: return ""
        }
    }
}

/// Where the period starts. All starts at `first` (the first workout in the whole log), so it really is all of it.
public func periodStart(_ period: ProgressPeriod, now: Date, first: Date?, calendar: Calendar = .current) -> Date {
    if let months = period.months {
        return calendar.date(byAdding: .month, value: -months, to: now) ?? now
    }
    if period == .ytd {
        let year = calendar.component(.year, from: now)
        return calendar.date(from: DateComponents(year: year, month: 1, day: 1)) ?? now
    }
    return min(first ?? now, now)
}

/// One stop of the period slider: the period and its position along the track, 0 at the left end, 1 at the right.
public struct PeriodStop: Equatable, Sendable {
    public let period: ProgressPeriod
    public let position: Double

    public init(period: ProgressPeriod, position: Double) {
        self.period = period
        self.position = position
    }
}

/// The slider's stops, left to right. The fixed periods are evenly spaced; YTD sits between them where its length
/// in months falls (on Dec 14 it is 11.4 months, so it sits most of the way from 9M to 1Y; in mid-January it sits
/// before 1M). All is the right end.
public func periodStops(now: Date, calendar: Calendar = .current) -> [PeriodStop] {
    let fixed: [ProgressPeriod] = [.oneMonth, .threeMonths, .sixMonths, .nineMonths, .oneYear, .twoYears,
                                   .threeYears, .all]
    // Months of each fixed stop, on an index scale 0...7 (All is index 7, past 3Y).
    let anchors: [(months: Double, index: Double)] = [(1, 0), (3, 1), (6, 2), (9, 3), (12, 4), (24, 5), (36, 6)]
    let start = periodStart(.ytd, now: now, first: nil, calendar: calendar)
    let ytdMonths = max(0, now.timeIntervalSince(start) / (365.2425 / 12 * 86400))

    let ytdIndex: Double
    if ytdMonths <= 1 {
        // Before 1M: from -1 (Jan 1) up to 0 (1M).
        ytdIndex = ytdMonths - 1
    } else {
        var index = 4.0
        for (a, b) in zip(anchors, anchors.dropFirst()) where ytdMonths <= b.months {
            index = a.index + (ytdMonths - a.months) / (b.months - a.months) * (b.index - a.index)
            break
        }
        ytdIndex = index
    }
    let low = min(0, ytdIndex)
    let high = 7.0
    func position(_ index: Double) -> Double { (index - low) / (high - low) }

    var stops = fixed.enumerated().map { PeriodStop(period: $1, position: position(Double($0))) }
    stops.append(PeriodStop(period: .ytd, position: position(ytdIndex)))
    return stops.stableSorted { $0.position < $1.position }
}

/// The stop nearest `position`.
public func nearestStop(_ stops: [PeriodStop], to position: Double) -> PeriodStop? {
    stops.min { abs($0.position - position) < abs($1.position - position) }
}

/// A continuously zoomable time scale. Interpolate the span proportionally so a movement
/// near 1M has the same feel as one near 3Y. Named stops keep their exact calendar dates.
public struct PeriodScale: Sendable {
    public let stops: [PeriodStop]
    private let starts: [Date]
    private let now: Date

    public init(now: Date, first: Date?, calendar: Calendar = .current) {
        self.now = now
        stops = periodStops(now: now, calendar: calendar)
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
}
