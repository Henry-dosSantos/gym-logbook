import XCTest
@testable import DossierCore

/// Goals in reps: with the whole stack, and without weight.
final class RepGoalTests: XCTestCase {
    private let now = local(2026, 12, 28, 9)
    private let log = """
    11/8/26
    Legs
    Leg Extensions-max-8/max-7/
    Pull Ups-8/7/

    12/13/26
    Legs
    Leg Extensions-max-10/230-12/
    Pull Ups-9/8/

    """
    private var by: Date { local(2027, 3, 28, 9) }

    private func sessions(_ goal: Goal, _ name: String) -> [ProgressPoint] {
        goalSessions(parseDoc(log), defaultSettings, exerciseKey(name, defaultSettings.aliases), goal, now)
    }

    func testOnlySetsAtMaxCount() {
        let goal = Goal(reps: 15, of: .max, date: by)
        let points = goalPoints(sessions(goal, "Leg Extensions"), goal)
        XCTAssertEqual(points.map(\.oneRm), [8, 10])
        XCTAssertNotEqual(goalStatus(goal, points, now), .reached)
        XCTAssertEqual(goalStatus(Goal(reps: 10, of: .max, date: by), points, now), .reached)
    }

    func testBodyweight() {
        let goal = Goal(reps: 9, of: .bodyweight, date: by), points = goalPoints(sessions(goal, "Pull Ups"), goal)
        XCTAssertEqual(points.map(\.oneRm), [8, 9])
        XCTAssertEqual(goalStatus(goal, points, now), .reached)
    }

    func testReachedDayFollowsTheLog() throws {
        let key = exerciseKey("Leg Extensions", defaultSettings.aliases)
        var goal = Goal(reps: 10, of: .max, date: by)
        let day = try XCTUnwrap(reachedChanges(parseDoc(log), defaultSettings, [key: goal], now)[key] ?? nil)
        XCTAssertEqual(DayDate(day, calendar: .log), DayDate(year: 2026, month: 12, day: 13))
        goal.reachedOn = day
        let edited = log.replacingOccurrences(of: "max-10", with: "max-9")
        let opened = reachedChanges(parseDoc(edited), defaultSettings, [key: goal], now)
        XCTAssertTrue(opened.keys.contains(key))
        XCTAssertNil(opened[key] ?? nil)
    }

    func testNextGoalIsTwoRepsPastTheMostDone() {
        let goal = Goal(reps: 9, of: .max, date: by), scale = WeightScale(from: "lb", to: "lb")
        let next = nextGoal(after: goal, sessions(goal, "Leg Extensions"), scale: scale, units: "lb", now)
        XCTAssertEqual(next?.reps, 12)
        XCTAssertEqual(next?.repsOf, .max)
    }

    func testPathAndSteps() throws {
        let goal = Goal(reps: 15, of: .max, date: by)
        let path = GoalPath(goal, sessions(goal, "Leg Extensions"), now: now)
        XCTAssertEqual(path.toGo, 5)
        XCTAssertEqual(path.target, 15)
        let steps = GoalSteps(sessions: [.init(date: local(2026, 12, 13, 9), value: 10)], goal: 15, by: by, today: now,
                              units: GoalSteps.reps)
        XCTAssertEqual(steps.stops.map(\.weight), [10, 11, 13, 15])
        XCTAssertEqual(steps.now, 10)
    }

    func testStepsAreWholeReps() {
        for goal in 2...40 {
            let steps = GoalSteps(sessions: [.init(date: now, value: 1)], goal: Double(goal), by: by, today: now, units: GoalSteps.reps)
            XCTAssertLessThanOrEqual(steps.marks.count, 4)
            XCTAssertTrue(steps.marks.allSatisfy { $0 == $0.rounded() }, "\(goal)")
        }
    }

    func testSavedAndReadAgain() throws {
        let goal = Goal(reps: 15, of: .max, date: by)
        XCTAssertEqual(try JSONDecoder().decode(Goal.self, from: JSONEncoder().encode(goal)), goal)
        let old = Goal(weight: 225, reps: 5, date: by, mode: .actual)
        XCTAssertNil(try JSONDecoder().decode(Goal.self, from: JSONEncoder().encode(old)).repsOf)
        XCTAssertFalse(goal.sameTarget(as: Goal(reps: 15, of: .bodyweight, date: by)))
    }
}
