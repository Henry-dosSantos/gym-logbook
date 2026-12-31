import XCTest
@testable import DossierCore

final class ChartAxisTests: XCTestCase {
    private let calendar = Calendar.log
    private lazy var now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 18))!
    /// The room between the first and the last session on an iPhone SE, a usual iPhone and a Pro Max.
    private let widths = [295.0, 322, 360]

    private func marks(_ period: ProgressPeriod, _ width: Double, rest: Double = 1) -> [DateMark] {
        let start = periodStart(period, now: now, first: calendar.date(byAdding: .year, value: -12, to: now))
        let length = now.timeIntervalSince(start)
        return dateMarks(from: start, to: now, width: width, aim: length, rest: rest)
    }

    func testEveryPeriodHasAFewWholeMarks() {
        for period in ProgressPeriod.allCases {
            for width in widths {
                let found = marks(period, width)
                XCTAssertGreaterThanOrEqual(found.count, 2, "\(period) \(width)")
                XCTAssertLessThanOrEqual(found.count, 14, "\(period) \(width)")
                XCTAssertTrue(found.allSatisfy { $0.strength == 1 }, "\(period) \(width)")
                XCTAssertTrue(found.allSatisfy { calendar.startOfDay(for: $0.date) == $0.date })
            }
        }
    }

    func testNames() {
        XCTAssertEqual(marks(.threeMonths, 322).map(\.name), [.month, .month, .month])
        XCTAssertEqual(marks(.oneYear, 322).map(\.name), [.year, .month, .month, .month].sorted { a, _ in a == .year })
        XCTAssertTrue(marks(.oneMonth, 322).allSatisfy { $0.name == .monthAndDay })
        XCTAssertTrue(marks(.fiveYears, 322).allSatisfy { $0.name == .year })
        XCTAssertTrue(marks(.oneWeek, 322).allSatisfy { $0.name == .day })
    }

    /// From a week to twelve years in small steps: nothing comes or goes in one.
    func testZoomingBringsThemInByDegrees() {
        var before: [Date: Double] = [:]
        for i in 0...4000 {
            let length = 7 * 86400 * pow(620, Double(i) / 4000)
            let found = dateMarks(from: now.addingTimeInterval(-length), to: now, width: 322, aim: length, rest: 0)
            let after = Dictionary(uniqueKeysWithValues: found.map { ($0.date, $0.strength) })
            if i > 0 {
                for (date, strength) in before { XCTAssertEqual(after[date] ?? 0, strength, accuracy: 0.05, "\(i)") }
            }
            before = after
        }
    }

    func testRestIsReachedByDegrees() {
        XCTAssertEqual(chartRest(100, aim: 100, margin: 0), 1)
        XCTAssertEqual(chartRest(100, aim: 100, margin: reachMargin), 0)
        XCTAssertEqual(chartRest(100, aim: 400, margin: 0), 0)
        XCTAssertEqual(chartRest(100, aim: 104, margin: 0), 0.51, accuracy: 0.01)
    }

    func testClocksChanging() {
        var york = Calendar(identifier: .gregorian)
        york.timeZone = TimeZone(identifier: "America/New_York")!
        let end = york.date(from: DateComponents(year: 2026, month: 11, day: 5))!, start = end.addingTimeInterval(-8 * 86400)
        let found = dateMarks(from: start, to: end, width: 322, aim: 8 * 86400, rest: 1, calendar: york)
        XCTAssertEqual(found.count, 8)
        XCTAssertTrue(found.allSatisfy { york.component(.hour, from: $0.date) == 0 })
    }

    func testWeights() {
        func at(_ low: Double, _ high: Double, _ height: Double = 222) -> [Double] {
            weightMarks(from: low, to: high, height: height, aim: high - low, rest: 1).map(\.value)
        }
        XCTAssertEqual(at(205, 335), [225, 250, 275, 300, 325])
        XCTAssertEqual(at(215, 320), [225, 250, 275, 300])
        XCTAssertEqual(at(-62, -8), [-60, -50, -40, -30, -20, -10])
        XCTAssertEqual(at(8, 13), [8, 9, 10, 11, 12, 13])
        XCTAssertEqual(at(5, 5), [])
        for low in stride(from: -100.0, to: 400, by: 7) {
            for span in stride(from: 2.0, to: 500, by: 3.7) {
                for height in [130.0, 222] {
                    let found = weightMarks(from: low, to: low + span, height: height, aim: span, rest: 1)
                    XCTAssertTrue(found.allSatisfy { $0.strength == 1 })
                    XCTAssertLessThanOrEqual(found.count, 6)
                    XCTAssertGreaterThanOrEqual(found.count, 1, "\(low) \(span) \(height)")
                }
            }
        }
    }

    func testWeightsComeByDegrees() {
        var before: [Double: Double] = [:]
        for i in 0...3000 {
            let span = 5 * pow(100, Double(i) / 3000)
            let found = weightMarks(from: 0, to: span, height: 222, aim: span, rest: 0)
            let after = Dictionary(uniqueKeysWithValues: found.map { (($0.value * 1000).rounded(), $0.strength) })
            if i > 0 {
                for (value, strength) in before where value / 1000 < span { XCTAssertEqual(after[value] ?? 0, strength, accuracy: 0.06, "\(i) \(value)") }
            }
            before = after
        }
    }

    func testPlacesGoByTheDays() {
        let day = { (n: Double) in Date(timeIntervalSince1970: n * 86400) }
        XCTAssertEqual(datePlaces([day(0), day(1), day(10)]), [0, 0.1, 1])
        XCTAssertEqual(datePlaces([day(3)]), [1])
        XCTAssertEqual(datePlaces([]), [])
    }
}
