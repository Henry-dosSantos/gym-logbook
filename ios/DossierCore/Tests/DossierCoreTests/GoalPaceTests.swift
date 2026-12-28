import XCTest
@testable import DossierCore

/// A goal that takes the real set, measured by sets of other reps.
final class GoalPaceTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func day(_ n: Double) -> Date { now.addingTimeInterval(n * 86400) }
    private func point(_ days: Double, _ weight: Double, _ reps: Int) -> ProgressPoint {
        let set = SetInput(weight: .number(weight), reps: reps)
        return ProgressPoint(date: day(days), oneRm: estimate1RM(weight, Double(reps)) ?? weight, best: set, setsText: "",
                             dayLabel: "", sets: [set])
    }
    private func status(_ goal: Goal, _ points: [ProgressPoint]) -> GoalStatus {
        goalStatus(goal, goalPoints(points, goal), pace: pacePoints(points, goal), now)
    }

    func testWorth() throws {
        XCTAssertEqual(try XCTUnwrap(worth(290, 4, at: 1)), 316.4, accuracy: 0.1)
        XCTAssertEqual(worth(205, 5, at: 5), 205)
        XCTAssertLessThan(try XCTUnwrap(worth(290, 3, at: 5)), 290)
        for reps in 1...30 {
            for goal in 1...30 {
                let value = try XCTUnwrap(worth(100, Double(reps), at: Double(goal)))
                // A set that has the goal's reps is never worth less than itself.
                if reps >= goal { XCTAssertGreaterThanOrEqual(value, 100) } else { XCTAssertLessThan(value, 100) }
            }
        }
    }

    /// 290 for 4 five days before a goal of 320 for 1: about 4 lb short, not 30.
    func testFourRepsTowardASingle() {
        let points = [point(-28, 280, 4), point(-14, 285, 4), point(-1, 290, 4)]
        guard case let .behind(perWeek) = status(Goal(weight: 320, reps: 1, date: day(5), mode: .actual), points) else {
            return XCTFail("not behind")
        }
        XCTAssertEqual(perWeek, 3.6, accuracy: 0.1)
    }

    /// An estimate past the goal is not the lift.
    func testNeverReachedOnPaper() {
        let points = [point(-28, 280, 4), point(-14, 285, 4), point(-1, 300, 4)]
        let goal = Goal(weight: 320, reps: 1, date: day(5), mode: .actual)
        XCTAssertEqual(status(goal, points), .onPace)
        XCTAssertNil(firstReached(goal, goalPoints(points, goal)))
        XCTAssertEqual(status(Goal(weight: 320, reps: 1, date: day(-2), mode: .actual), points), .past(toGo: nil))
        let path = GoalPath(goal, points, now: now)
        XCTAssertFalse(path.reached)
        XCTAssertNil(path.toGo)
        XCTAssertEqual(status(goal, points + [point(0, 320, 1)]), .reached)
    }

    func testBestSetOfTheSessionCounts() {
        let sets = [SetInput(weight: .number(300), reps: 1), SetInput(weight: .number(290), reps: 4)]
        let p = ProgressPoint(date: now, oneRm: 327, best: sets[1], setsText: "", dayLabel: "", sets: sets)
        XCTAssertEqual(pacePoints([p], Goal(weight: 320, reps: 1, date: day(5), mode: .actual)).last?.best, sets[1])
    }

    /// An assisted goal and an estimated one go by what they went by before.
    func testOthersUnchanged() {
        let goal = Goal(weight: 320, reps: 1, date: day(5))
        XCTAssertEqual(pacePoints([point(-1, 290, 4)], goal), goalPoints([point(-1, 290, 4)], goal))
        let help = SetInput(weight: .number(-35), reps: 8)
        let assisted = ProgressPoint(date: now, oneRm: -35, best: help, setsText: "", dayLabel: "", sets: [help], assisted: true)
        let less = Goal(weight: 20, reps: 8, date: day(50), mode: .actual)
        XCTAssertEqual(pacePoints([assisted], less), goalPoints([assisted], less))
    }

    // MARK: The bar's own numbers

    private func bar(_ goal: Goal, _ points: [ProgressPoint]) -> GoalSteps {
        let (sessions, target) = goalMoments(goal, points, now: now)
        return GoalSteps(sessions: sessions, goal: target, by: goal.date, today: now, units: "lb")
    }

    /// The bar said "290 for 4 is about 290 for 1" and "Needs 30 lb a week" while the status was right.
    func testBarStandsWhereTheSetIsWorth() throws {
        let goal = Goal(weight: 320, reps: 1, date: day(5), mode: .actual)
        let bench = bar(goal, [point(-28, 280, 4), point(-14, 285, 4), point(-1, 290, 4)])
        XCTAssertEqual(bench.now, 316)
        XCTAssertEqual(bench.goal, 320)
        XCTAssertEqual(try XCTUnwrap(bench.perWeek), 3.6, accuracy: 0.1)
        XCTAssertEqual(try XCTUnwrap(bench.start), 305, accuracy: 1)
        XCTAssertEqual(bench.stops.last?.done, false)

        let triple = bar(Goal(weight: 205, reps: 1, date: day(168), mode: .actual), [point(-14, 180, 3), point(-1, 185, 3)])
        XCTAssertEqual(triple.now, 196)
        XCTAssertLessThan(try XCTUnwrap(triple.perWeek), 1)
        // Worked out, so never a weight like 190.59.
        XCTAssertEqual(triple.start, 191)
        XCTAssertEqual(bar(Goal(weight: 240, reps: 1, date: day(168), mode: .actual), [point(-1, 200, 3)]).now, 212)
        // The real single stands at its own weight.
        XCTAssertEqual(bar(goal, [point(-1, 300, 1)]).now, 300)
    }

    /// Past the goal on paper: nothing left to add, and still not done.
    func testBarOnPaperIsNotDone() {
        let steps = bar(Goal(weight: 320, reps: 1, date: day(5), mode: .actual), [point(-14, 285, 4), point(-1, 300, 4)])
        XCTAssertNil(steps.perWeek)
        XCTAssertEqual(steps.stops.last, .init(weight: 320, date: Calendar.log.startOfDay(for: day(5)), done: false))
    }

    /// An estimated goal ends at its own weight, and a set of other reps stands at its estimate there.
    func testEstimatedBar() throws {
        let goal = Goal(weight: 225, reps: 5, date: day(84))
        let same = bar(goal, [point(-14, 200, 5), point(-1, 205, 5)])
        XCTAssertEqual(same.goal, 225)
        XCTAssertEqual(same.now, 205)
        let path = GoalPath(goal, [point(-1, 205, 6)], now: now)
        let more = goalMoments(goal, [point(-1, 205, 6)], now: now)
        XCTAssertEqual(try XCTUnwrap(more.sessions.last).value, try XCTUnwrap(path.steps.last).value, accuracy: 0.001)
        XCTAssertGreaterThan(try XCTUnwrap(more.sessions.last).value, 205)
    }

    func testAssistedAndRepsBars() {
        let help = SetInput(weight: .number(35), reps: 8)
        let assisted = ProgressPoint(date: day(-1), oneRm: -35, best: help, setsText: "", dayLabel: "", sets: [help], assisted: true)
        let less = goalMoments(Goal(weight: 20, reps: 8, date: day(50), mode: .actual), [assisted], now: now)
        XCTAssertEqual(less.sessions.map(\.value), [-35])
        XCTAssertEqual(less.target, -20)
        let ups = SetInput(weight: nil, count: 9)
        let pullUps = ProgressPoint(date: day(-1), oneRm: 9, best: ups, setsText: "", dayLabel: "", sets: [ups])
        let reps = goalMoments(Goal(reps: 12, of: .bodyweight, date: day(50)), [pullUps], now: now)
        XCTAssertEqual(reps.sessions.map(\.value), [9])
        XCTAssertEqual(reps.target, 12)
    }
}
