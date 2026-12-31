import XCTest
@testable import DossierCore

final class GoalOutlookTests: XCTestCase {
    private let calendar = Calendar.log
    private lazy var today = calendar.startOfDay(for: Date(timeIntervalSince1970: 1_800_000_000))
    private func day(_ n: Int) -> Date { calendar.date(byAdding: .day, value: n, to: today)! }
    private func point(_ days: Int, _ weight: Double, _ reps: Int = 1) -> ProgressPoint {
        let set = SetInput(weight: .number(weight), reps: reps)
        return ProgressPoint(date: day(days), oneRm: estimate1RM(weight, Double(reps)) ?? weight, best: set, setsText: "", dayLabel: "", sets: [set])
    }
    private func goal(_ weight: Double, _ days: Int, _ mode: GoalMode = .actual) -> Goal { Goal(weight: weight, reps: 1, date: day(days), mode: mode) }
    /// A single every week, 2 lb more each time, `off` over and under in turn. The trend stands near 220 today.
    private func climbing(off: Double, _ count: Int = 12) -> [ProgressPoint] {
        (0..<count).map { (i: Int) -> ProgressPoint in
            let ago = count - 1 - i, sway = i % 2 == 0 ? off : -off
            return point(-ago * 7, 220 - Double(ago) * 2 + sway)
        }
    }
    private func status(_ goal: Goal, _ points: [ProgressPoint]) -> GoalStatus {
        goalStatus(goal, goalPoints(points, goal), pace: pacePoints(points, goal), today)
    }

    func testAPerfectLineHitsTheDay() throws {
        let o = try XCTUnwrap(GoalOutlook(goal(230, 100), climbing(off: 0), now: today))
        XCTAssertEqual(o.swing, 0, accuracy: 0.001)
        XCTAssertEqual(o.trend(on: day(35)), 230, accuracy: 0.001)
        let likely = try XCTUnwrap(o.likely)
        XCTAssertEqual(likely.lowerBound, day(35))
        XCTAssertEqual(likely.upperBound, day(35))
    }

    /// The trend crosses 230 on `cross`, worked out apart from the code by trying every day.
    private func crossing(_ o: GoalOutlook, _ weight: Double) throws -> Int {
        try XCTUnwrap((-100...400).min { abs(o.trend(on: day($0)) - weight) < abs(o.trend(on: day($1)) - weight) })
    }

    func testTwoWeeksAroundTheDay() throws {
        let o = try XCTUnwrap(GoalOutlook(goal(230, 100), climbing(off: 3), now: today))
        let likely = try XCTUnwrap(o.likely), cross = try crossing(o, 230)
        XCTAssertGreaterThan(cross, 20)
        XCTAssertEqual(likely.lowerBound.timeIntervalSince(day(cross - 7)) / 86400, 0, accuracy: 1.1)
        XCTAssertEqual(likely.upperBound.timeIntervalSince(day(cross + 7)) / 86400, 0, accuracy: 1.1)
        // Student's t for 10 sessions of freedom is 1.372; sessions 3 off a line leave about 3.2.
        XCTAssertEqual(o.swing, 1.372 * 3.27, accuracy: 0.15)
    }

    /// Whatever the lift does, never more than two weeks, never upside down and never before today.
    func testNeverWiderThanTwoWeeks() throws {
        var shown = 0
        for off in [0, 0.5, 1, 2, 3, 4, 5, 6] {
            for weight in stride(from: 214.0, through: 270, by: 2) {
                let points = climbing(off: off)
                guard let likely = GoalOutlook(goal(weight, 100), points, now: today)?.likely else { continue }
                shown += 1
                XCTAssertGreaterThanOrEqual(likely.lowerBound, day(0))
                XCTAssertLessThanOrEqual(likely.upperBound.timeIntervalSince(likely.lowerBound) / 86400, 15.1, "\(off) \(weight)")
            }
        }
        XCTAssertGreaterThan(shown, 80)
    }

    /// A trend that may well take half a year says nothing, however near its own day is.
    func testStillSilentWhenUnsure() throws {
        let o = try XCTUnwrap(GoalOutlook(goal(245, 100), climbing(off: 12), now: today))
        XCTAssertLessThan(try crossing(o, 245), 26 * 7)
        XCTAssertNil(o.likely)
    }

    func testSaysNothingWithoutEnough() {
        XCTAssertNil(GoalOutlook(goal(230, 100), climbing(off: 1, 7), now: today))
        XCTAssertNil(GoalOutlook(goal(230, 100), [], now: today))
        // Many, all in two weeks.
        XCTAssertNil(GoalOutlook(goal(230, 100), (0..<12).map { point($0 - 12, 200 + Double($0)) }, now: today))
        // Twelve, but most of them longer ago than three months.
        XCTAssertNil(GoalOutlook(goal(230, 100), (0..<12).map { point(($0 - 11) * 21, 200 + Double($0)) }, now: today))
    }

    func testNoDaysWhenNotClearlyGoingUp() throws {
        let flat = (0..<12).map { point(($0 - 11) * 7, $0 % 2 == 0 ? 203 : 197) }
        XCTAssertNil(try XCTUnwrap(GoalOutlook(goal(230, 100), flat, now: today)).likely)
        let down = (0..<12).map { point(($0 - 11) * 7, 230 - Double($0)) }
        XCTAssertNil(try XCTUnwrap(GoalOutlook(goal(240, 100), down, now: today)).likely)
        // Two years off at this rate.
        XCTAssertNil(try XCTUnwrap(GoalOutlook(goal(420, 100), climbing(off: 1), now: today)).likely)
        // There already on paper: only the lift itself is missing.
        XCTAssertNil(try XCTUnwrap(GoalOutlook(goal(215, 100), climbing(off: 1), now: today)).likely)
    }

    func testNeverBeforeToday() throws {
        // The trend is past the goal, the latest session is not.
        let points = climbing(off: 4)
        let likely = GoalOutlook(goal(219, 20), points, now: today)?.likely
        XCTAssertEqual(try XCTUnwrap(likely).lowerBound, day(0))
    }

    /// A set of 10 says less about one rep than a single does.
    func testHighRepsPullLess() throws {
        var singles = climbing(off: 0), tens = singles
        singles[11] = point(0, 240)
        tens[11] = point(0, 240 / (estimate1RM(1, 10) ?? 1), 10)
        let a = try XCTUnwrap(GoalOutlook(goal(300, 100, .estimated), singles, now: today))
        let b = try XCTUnwrap(GoalOutlook(goal(300, 100, .estimated), tens, now: today))
        XCTAssertGreaterThan(a.trend(on: today), b.trend(on: today) + 3)
    }

    func testBehindOnlyOutsideTheSwing() {
        // 5 lb a week is asked for, the lift gains 2: 3 short on the day, and sessions swing by more.
        let points = climbing(off: 4)
        guard case let .withinReach(left) = status(goal(224, 5), points) else { return XCTFail("\(status(goal(224, 5), points))") }
        XCTAssertEqual(left, 8, accuracy: 0.001)
        guard case .behind = status(goal(240, 5), points) else { return XCTFail("\(status(goal(240, 5), points))") }
        // Steady sessions have no swing to hide behind.
        guard case .behind = status(goal(224, 5), climbing(off: 0)) else { return XCTFail("steady") }
    }

    func testAssistedLessHelp() throws {
        let points = (0..<10).map { i -> ProgressPoint in
            let help = 60 - Double(i) * 3 + (i % 2 == 0 ? 1 : -1), set = SetInput(weight: .number(help), reps: 8)
            return ProgressPoint(date: day((i - 9) * 7), oneRm: 0 - help, best: set, setsText: "", dayLabel: "", sets: [set], assisted: true)
        }
        let likely = try XCTUnwrap(GoalOutlook(Goal(weight: 15, reps: 8, date: day(60)), points, now: today)?.likely)
        XCTAssertGreaterThan(likely.lowerBound, day(14))
        XCTAssertLessThan(likely.upperBound, day(60))
    }

    func testGraphRunsToTheLastLikelyDay() throws {
        let way = GoalSteps(sessions: [.init(date: day(-50), value: 200), .init(date: day(0), value: 215)], goal: 230, by: day(50), today: today, units: "lb")
        let s = try XCTUnwrap(GoalStairs(way, likely: day(20)...day(100)))
        XCTAssertEqual(s.to, day(100))
        XCTAssertEqual(s.goal.x, 100.0 / 150, accuracy: 0.001)
        XCTAssertEqual(s.across(day(100)), 1)
        XCTAssertNil(GoalStairs(way)?.likely)
        XCTAssertEqual(GoalStairs(way)?.to, day(50))
        // The day is over: nothing left to expect.
        let over = GoalSteps(sessions: [.init(date: day(-50), value: 200), .init(date: day(0), value: 215)], goal: 230, by: day(-1), today: today, units: "lb")
        XCTAssertNil(GoalStairs(over, likely: day(20)...day(100))?.likely)
    }
}
