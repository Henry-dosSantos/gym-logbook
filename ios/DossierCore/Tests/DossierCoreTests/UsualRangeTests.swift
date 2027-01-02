import XCTest
@testable import DossierCore

final class UsualRangeTests: XCTestCase {
    private let calendar = Calendar.log
    private lazy var today = calendar.startOfDay(for: Date(timeIntervalSince1970: 1_800_000_000))
    private func point(_ days: Int, _ weight: Weight) -> ProgressPoint {
        let set = SetInput(weight: weight, reps: 5)
        return ProgressPoint(date: calendar.date(byAdding: .day, value: days, to: today)!, oneRm: 0, best: set, setsText: "", dayLabel: "", sets: [set])
    }
    /// One a week, the last today, 2 lb more each time, `off` over and under in turn.
    private func climbing(off: Double, _ count: Int = 30) -> [ProgressPoint] {
        (0..<count).map { (i: Int) -> ProgressPoint in
            let ago = count - 1 - i, sway = i % 2 == 0 ? off : -off
            return point(-ago * 7, .number(220 - Double(ago) * 2 + sway))
        }
    }
    private func none(_ points: [ProgressPoint]) -> [Bool] { points.map { _ in false } }

    func testItFollowsTheLift() throws {
        let points = climbing(off: 5)
        let ranges = usualRanges(points, easier: none(points))
        XCTAssertEqual(ranges.count, 30)
        for (i, range) in ranges.enumerated() {
            let range = try XCTUnwrap(range), trend = 220 - Double(29 - i) * 2
            XCTAssertEqual((range.low + range.high) / 2, trend, accuracy: 2, "\(i)")
            // Every session is 5 lb off, so the range is a little wider, and more so at the ends, with half as many.
            XCTAssertEqual((range.high - range.low) / 2, 7.5, accuracy: 1.5, "\(i)")
        }
    }

    func testAnUnusualDayStandsOutAndItsNeighborsDont() throws {
        var points = climbing(off: 2)
        points[20] = point(-63, .number(230))
        let ranges = usualRanges(points, easier: none(points))
        XCTAssertGreaterThan(230, try XCTUnwrap(ranges[20]).high)
        for i in 0..<30 where i != 20 { XCTAssertLessThanOrEqual(points[i].load, try XCTUnwrap(ranges[i]).high, "\(i)") }
    }

    func testFewSessionsHaveNone() {
        let few = climbing(off: 2, 7)
        XCTAssertEqual(usualRanges(few, easier: none(few)), Array(repeating: nil, count: 7))
        XCTAssertEqual(usualRanges([], easier: []), [])
        // Eight, and then a long time with none: one alone has nothing to be usual among.
        let late = climbing(off: 2, 8) + [point(200, .number(250))]
        let ranges = usualRanges(late, easier: none(late))
        XCTAssertNotNil(ranges[0])
        XCTAssertNil(ranges[8])
    }

    func testEasierDaysDontCount() throws {
        var points = climbing(off: 2)
        let plain = usualRanges(points.enumerated().filter { $0.offset != 20 }.map(\.element), easier: Array(repeating: false, count: 29))
        points[20] = point(-63, .number(120))
        let ranges = usualRanges(points, easier: easierDays(points))
        XCTAssertNil(ranges[20])
        XCTAssertEqual(ranges[19], plain[19])
        XCTAssertEqual(ranges[21], plain[20])
    }

    func testTheSameWeightStillHasRoom() throws {
        let points = (0..<12).map { point($0 * 7 - 77, .number(100)) }
        let range = try XCTUnwrap(usualRanges(points, easier: none(points))[6])
        XCTAssertEqual(range.low, 99, accuracy: 0.001)
        XCTAssertEqual(range.high, 101, accuracy: 0.001)
    }

    func testTwoOnOneDayAndTheWholeStack() {
        let sameDay = (0..<10).map { _ in point(0, .number(100)) }
        XCTAssertEqual(usualRanges(sameDay, easier: none(sameDay)), Array(repeating: nil, count: 10))
        let stack = climbing(off: 2) + [point(7, .max)]
        XCTAssertTrue(usualRanges(stack, easier: none(stack)).allSatisfy { $0 == nil })
    }

    func testTheEdgesGoBeforeTwoYears() {
        // A year, and a goal nine months after it.
        XCTAssertEqual(usualStrength(days: 30), 1); XCTAssertEqual(usualStrength(days: 365 + 274), 1)
        XCTAssertEqual(usualStrength(days: 680), 0.5); XCTAssertEqual(usualStrength(days: 730), 0)
    }
}
