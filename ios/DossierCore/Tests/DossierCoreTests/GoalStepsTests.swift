import XCTest
@testable import DossierCore

final class GoalStepsTests: XCTestCase {
    private let calendar = Calendar.log
    private lazy var today = calendar.startOfDay(for: Date(timeIntervalSince1970: 1_800_000_000))
    private func day(_ n: Int) -> Date { calendar.date(byAdding: .day, value: n, to: today)! }

    /// `sessions`: days from today and the value on each.
    private func steps(_ sessions: [(Int, Double)], _ goal: Double, by end: Int = 100, reached: Bool = false,
                       _ units: String = "lb") -> GoalSteps {
        GoalSteps(sessions: sessions.map { .init(date: day($0.0), value: $0.1) }, goal: goal, by: day(end), reached: reached,
                  today: today, units: units)
    }
    private func marks(_ start: Double, _ now: Double, _ goal: Double, _ units: String = "lb") -> [Double] {
        steps([(-60, start), (0, now)], goal, units).marks
    }
    private func steps(_ sessions: [(Int, Double)], _ goal: Double, _ units: String) -> GoalSteps {
        steps(sessions, goal, by: 100, reached: false, units)
    }

    func testStepsSuitTheDistance() {
        XCTAssertEqual(marks(185, 205, 225), [195, 205, 215])
        XCTAssertEqual(marks(210, 210, 215), [212.5])
        XCTAssertEqual(marks(205, 205, 215), [210])
        XCTAssertEqual(marks(225, 260, 315), [240, 265, 290])
        XCTAssertEqual(marks(80, 87.5, 100, "kg"), [85, 90, 95])
        XCTAssertEqual(marks(100, 100, 102.5, "kg"), [101.25])
    }

    /// Any distance: never crowded, always something between the ends of a goal worth the name.
    func testNeverMoreThanFourMarks() {
        for units in ["lb", "kg"] {
            for span in stride(from: 1.0, through: 600, by: 0.5) {
                let found = marks(50, 50, 50 + span, units)
                XCTAssertLessThanOrEqual(found.count, 4, "\(span) \(units)")
                XCTAssertEqual(found, found.sorted())
                XCTAssertTrue(found.allSatisfy { $0 > 50 && $0 < 50 + span })
                if span >= 5 { XCTAssertFalse(found.isEmpty, "\(span) \(units)") }
            }
        }
    }

    /// 225 lb shown in kilograms: round marks, not 97.06 and 92.06.
    func testGoalFromTheOtherUnit() {
        XCTAssertEqual(marks(83.91, 92.99, 102.06, "kg"), [90, 95, 100])
    }

    func testDaysDoneAndDaysToDoItBy() {
        let s = steps([(-60, 185), (-40, 190), (-30, 200), (-10, 195), (0, 205)], 225)
        XCTAssertEqual(s.stops.map(\.weight), [185, 195, 205, 215, 225])
        XCTAssertEqual(s.stops.map(\.date), [day(-60), day(-30), day(0), day(50), day(100)])
        XCTAssertEqual(s.stops.map(\.done), [true, true, true, false, false])
        XCTAssertEqual(try XCTUnwrap(s.perWeek), 20 / (100.0 / 7), accuracy: 0.02)
    }

    /// The days ahead stay where they are between workouts, and never lie in the past.
    func testDaysAheadHoldStill() {
        let s = steps([(-60, 185), (-20, 205)], 225)
        XCTAssertEqual(s.stops[3].date, day(40))
        let long = steps([(-200, 185), (-150, 205)], 225, by: 20)
        XCTAssertEqual(long.stops[3].date, day(10))
    }

    func testPastItsDay() {
        let s = steps([(-60, 185), (-20, 205)], 225, by: -3)
        XCTAssertNil(s.stops[3].date)
        XCTAssertEqual(s.stops.last?.date, day(-3))
        XCTAssertNil(s.perWeek)
    }

    /// Reached, with a lighter day since: every stop stays done.
    func testReached() {
        let s = steps([(-60, 185), (-20, 225), (0, 200)], 225, reached: true)
        XCTAssertTrue(s.stops.allSatisfy(\.done))
        XCTAssertEqual(s.stops.last?.date, day(-20))
        XCTAssertEqual(s.stops[3].date, day(-20))
        XCTAssertNil(s.perWeek)
    }

    func testAssistedCountsDownToNoHelp() {
        let s = steps([(-60, -60), (0, -35)], 0)
        XCTAssertEqual(s.stops.map { s.label($0.weight) }, ["60", "50", "25", "0"])
        XCTAssertEqual(s.position(-30), 0.5)
    }

    /// An estimate is said in whole pounds, and one just short of the goal never reads as the goal.
    func testEstimates() {
        XCTAssertEqual(steps([(-9, 186.7), (0, 211.3)], 225).now, 211)
        XCTAssertEqual(steps([(-9, 186.7), (0, 211.3)], 225).start, 187)
        XCTAssertEqual(steps([(-9, 186.7), (0, 224.8)], 225).now, 224)
        XCTAssertEqual(steps([(-9, 187.5), (0, 187.5)], 225).start, 187.5)
        // 214.8 is said as 215, so the stop at 215 is done, on that day.
        let s = steps([(-9, 185), (0, 214.8)], 225)
        XCTAssertEqual(s.stops[3].date, day(0))
        XCTAssertTrue(s.stops[3].done)
    }

    func testNothingToShow() {
        XCTAssertEqual(steps([], 225).stops.map(\.weight), [225])
        XCTAssertNil(steps([], 225).now)
        let ahead = steps([(-9, 230), (0, 230)], 225)
        XCTAssertNil(ahead.start)
        XCTAssertEqual(ahead.position(230), 1)
    }

    /// Weaker than three months ago: the bar starts at the lift.
    func testBelowTheStart() {
        let s = steps([(-60, 200), (0, 190)], 225)
        XCTAssertEqual(s.start, 190)
        XCTAssertEqual(s.stops.first?.date, day(0))
    }
}
