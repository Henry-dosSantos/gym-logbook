import XCTest
@testable import DossierCore

private let s = defaultSettings

private func point(_ date: Date, _ oneRm: Double) -> ProgressPoint {
    ProgressPoint(date: date, oneRm: oneRm, best: SetInput(weight: .number(oneRm), reps: 1), setsText: "", dayLabel: "")
}

/// Weekly singles 200, 205, 210, 215 ending Nov 24.
private let weekly: [ProgressPoint] = [
    point(local(2026, 11, 3), 200), point(local(2026, 11, 10), 205),
    point(local(2026, 11, 17), 210), point(local(2026, 11, 24), 215),
]
private let now = local(2026, 12, 1)

final class GoalTests: XCTestCase {
    func testPointsAcrossAYearBoundary() {
        let doc = parseDoc("12/20\nPush\nBench-200-5/\n\n1/2\nPush\nBench-205-5/\n")
        let pts = progressPoints(doc, s, "bench", local(2026, 1, 5))
        XCTAssertEqual(pts.count, 2)
        XCTAssertEqual(pts[0].date, local(2025, 12, 20))
        XCTAssertEqual(pts[1].date, local(2026, 1, 2))
        XCTAssertEqual(pts[0].dayLabel, "Dec 20")
        XCTAssertEqual(pts[0].oneRm, estimate1RM(200, 5)!, accuracy: 0.0001)
        XCTAssertEqual(pts[1].best, SetInput(weight: .number(205), reps: 5))
    }

    func testBestSetIsHighestEstimateNotHeaviestWeight() {
        // Wathan: 200 x 5 estimates about 233, which beats a 225 single.
        let doc = parseDoc("1/2\nPush\nBench-200-5/225-1/\n")
        let pts = progressPoints(doc, s, "bench", local(2026, 1, 5))
        XCTAssertEqual(pts[0].best, SetInput(weight: .number(200), reps: 5))
        XCTAssertEqual(pts[0].setsText, "200-5/225-1")
        XCTAssertEqual(pts[0].sets, [SetInput(weight: .number(200), reps: 5), SetInput(weight: .number(225), reps: 1)])
    }

    func testLightAndApartmentSessionsAreLeftOutWhenFullOnesExist() {
        let doc = parseDoc("12/1\nPush\nBench-200-5/\n\n12/8\nPush (light)\nBench-170-5/\n\n12/15\nPush (apartment)\nBench-150-5/\n")
        XCTAssertEqual(progressPoints(doc, s, "bench", local(2026, 12, 20)).map(\.dayLabel), ["Dec 1"])
        let onlyLight = parseDoc("12/8\nPush (light)\nBench-170-5/\n")
        XCTAssertEqual(progressPoints(onlyLight, s, "bench", local(2026, 12, 20)).count, 1)
    }

    func testBodyweightHasNoPoints() {
        let doc = parseDoc("12/1\nPull\nPlank-60s/\nPull ups-10/9/\n")
        XCTAssertEqual(progressPoints(doc, s, "pull ups", local(2026, 12, 20)), [])
    }

    func testRepsPointsForBodyweight() {
        let doc = parseDoc("12/1\nPull\nPull ups-10/9/\n\n12/8\nPull\nPull ups-12/8/\nRows-135-8/\n")
        let pts = repsPoints(doc, s, "pull ups", local(2026, 12, 20))
        XCTAssertEqual(pts.map(\.reps), [10, 12])
        XCTAssertEqual(pts.map(\.dayLabel), ["Dec 1", "Dec 8"])
        XCTAssertEqual(repsPoints(doc, s, "rows", local(2026, 12, 20)), [])
        XCTAssertEqual(pts.last?.charted.best.repsPhrase, "12 reps")
        XCTAssertNil(pts.last?.charted.best.weight)
    }

    func testTrendOnACleanLine() throws {
        XCTAssertEqual(try XCTUnwrap(trendPerWeek(weekly)), 5, accuracy: 0.01)
        XCTAssertNil(trendPerWeek(Array(weekly.prefix(2))))
        XCTAssertNil(trendPerWeek([point(local(2026, 11, 20), 200), point(local(2026, 11, 22), 205), point(local(2026, 11, 24), 210)]),
                     "under 14 days")
    }

    func testTrendIgnoresPointsOlderThanEightWeeks() throws {
        let old = point(local(2026, 8, 1), 100)
        XCTAssertEqual(try XCTUnwrap(trendPerWeek([old] + weekly)), 5, accuracy: 0.01)
    }

    func testGoalStatus() {
        XCTAssertEqual(goalStatus(Goal(weight: 210, reps: 1, date: local(2026, 12, 22)), weekly, now), .reached)
        XCTAssertEqual(goalStatus(Goal(weight: 230, reps: 1, date: local(2026, 12, 22)), weekly, now), .onPace)
        if case let .behind(needed) = goalStatus(Goal(weight: 300, reps: 1, date: local(2026, 12, 22)), weekly, now) {
            XCTAssertEqual(needed, 85.0 / 3, accuracy: 0.01)
        } else { XCTFail("expected behind") }
        XCTAssertEqual(goalStatus(Goal(weight: 300, reps: 1, date: local(2026, 11, 30)), weekly, now), .past(toGo: 85))
        XCTAssertEqual(goalStatus(Goal(weight: 210, reps: 1, date: local(2026, 11, 30)), weekly, now), .reached)
        XCTAssertEqual(goalStatus(Goal(weight: 300, reps: 1, date: local(2026, 11, 30)), [], now), .past(toGo: nil))
        XCTAssertEqual(goalStatus(Goal(weight: 300, reps: 1, date: local(2026, 12, 22)), Array(weekly.prefix(2)), now), .noTrend)
        XCTAssertEqual(goalStatus(Goal(weight: 300, reps: 1, date: local(2026, 12, 22)), [], now), .noTrend)
    }

    func testAGoalsOwnDayIsNotPast() {
        let goal = Goal(weight: 225, reps: 1, date: local(2026, 12, 1))
        XCTAssertEqual(goalStatus(goal, weekly, local(2026, 12, 1, 21)), .behind(perWeekNeeded: 10))
        XCTAssertEqual(goalStatus(goal, weekly, local(2026, 12, 2, 0)), .past(toGo: 10))
    }

    func testPastEstimatedGoalSaysWhatIsLeftAtItsReps() throws {
        let goal = Goal(weight: 200, reps: 5, date: local(2026, 11, 30))
        guard case let .past(toGo?) = goalStatus(goal, weekly, now) else { return XCTFail("expected past") }
        let left = try XCTUnwrap(GoalPath(goal, weekly, now: now).toGo)
        XCTAssertEqual(toGo, left, accuracy: 0.001)
        XCTAssertLessThan(toGo, goal.oneRm - 215)
    }

    func testNextGoalIsTheNextStepNotReached() {
        let lb = WeightScale(from: "lb", to: "lb")
        let reached = Goal(weight: 210, reps: 1, date: local(2026, 11, 20), reachedOn: local(2026, 11, 17))
        // 215 was already done.
        XCTAssertEqual(nextGoal(after: reached, weekly, scale: lb, units: "lb", now),
                       Goal(weight: 220, reps: 1, date: local(2027, 2, 23)))
        let odd = Goal(weight: 216, reps: 1, date: local(2026, 11, 20), mode: .actual)
        XCTAssertEqual(nextGoal(after: odd, weekly, scale: lb, units: "lb", now)?.weight, 220)
        XCTAssertEqual(nextGoal(after: odd, weekly, scale: lb, units: "lb", now)?.mode, .actual)
    }

    func testNextGoalStepsInTheUnitShown() throws {
        let kg = WeightScale(from: "lb", to: "kg")
        let goal = Goal(weight: kg.stored(100), reps: 1, date: local(2026, 11, 20))
        let next = try XCTUnwrap(nextGoal(after: goal, weekly, scale: kg, units: "kg", now))
        XCTAssertEqual(kg.shown(next.weight), 102.5)
    }

    func testNextAssistedGoalTakesLessHelpThenOneMoreRep() throws {
        let lb = WeightScale(from: "lb", to: "lb")
        func done(_ help: Double) -> [ProgressPoint] {
            let set = SetInput(weight: .number(help), reps: 8)
            return [ProgressPoint(date: local(2026, 11, 24), oneRm: -help, best: set, setsText: "", dayLabel: "",
                                  sets: [set], assisted: true)]
        }
        let less = try XCTUnwrap(nextGoal(after: Goal(weight: 20, reps: 8, date: now), done(20), scale: lb, units: "lb", now))
        XCTAssertEqual([less.weight, Double(less.reps)], [15, 8])
        let more = try XCTUnwrap(nextGoal(after: Goal(weight: 0, reps: 8, date: now), done(0), scale: lb, units: "lb", now))
        XCTAssertEqual([more.weight, Double(more.reps)], [0, 9])
        XCTAssertNil(nextGoal(after: Goal(weight: 0, reps: 30, date: now), done(0), scale: lb, units: "lb", now))
    }

    func testChangeSince() {
        XCTAssertEqual(change(weekly, since: local(2026, 11, 10)), 10)
        XCTAssertEqual(change(weekly, since: local(2026, 1, 1)), 15)
        XCTAssertNil(change(weekly, since: local(2026, 11, 24)))
    }

    func testProgressListAndRecent() {
        let doc = parseDoc("11/3\nPush\nBench-200-1/\nPull ups-10/\n\n11/10\nPush\nBench-205-1/\nPull ups-12/\n\n11/17\nPush\nBench-210-1/\n")
        let list = progressList(doc, s, local(2026, 11, 20))
        XCTAssertEqual(list.map(\.name), ["Bench", "Pull ups"])
        XCTAssertEqual(list[0].spark, [200, 205, 210])
        XCTAssertNil(list[1].latest)
        XCTAssertEqual(list[1].latestSets, [SetInput(weight: nil, reps: 12)])
        XCTAssertEqual(recentSessions(doc, s, "bench", local(2026, 11, 20), limit: 2).map(\.dayLabel), ["Nov 17", "Nov 10"])
    }

    func testRecentSessionsCarryDayAndTags() {
        let doc = parseDoc("11/10\nPush\nBench-205-1/\n\n11/17\nPush (light, apartment)\nBench-150-5/\n")
        let recent = recentSessions(doc, s, "bench", local(2026, 11, 20))
        XCTAssertEqual(recent.map(\.day), ["Push", "Push"])
        XCTAssertEqual(recent[0].tags, DayTags(effort: .light, apartment: true))
        XCTAssertEqual(recent[1].tags, DayTags())
    }

    func testGoalCodableRoundTrip() throws {
        let goal = Goal(weight: 315, reps: 3, date: local(2027, 5, 1))
        let back = try JSONDecoder().decode(Goal.self, from: JSONEncoder().encode(goal))
        XCTAssertEqual(back, goal)
        XCTAssertEqual(goal.oneRm, estimate1RM(315, 3)!, accuracy: 0.0001)
    }
}

final class ReachedTodayTests: XCTestCase {
    private let today = local(2026, 12, 2, 18)
    private let goals = ["bench": Goal(weight: 315, reps: 3, date: local(2026, 12, 31))]

    private func text(_ todaySets: String) -> String {
        "11/24\nPush\nBench-285-4/270-5/245-9/\n\n11/30\nPush\nBench-300-3/\n\n12/2/26\nPush\nSquat-300-5/\nBench-\(todaySets)/\n"
    }

    func testReachedByTodaysSession() {
        let doc = parseDoc(text("315-3"))
        let reached = goalsReachedToday(doc, s, goals, today)
        XCTAssertEqual(reached.map(\.name), ["Bench"])
        XCTAssertEqual(reached.first?.goal, goals["bench"])
    }

    func testAlreadyCelebratedIsLeftOut() {
        XCTAssertEqual(goalsReachedToday(parseDoc(text("315-3")), s, goals, today, skipping: ["bench"]), [])
    }

    func testNotReachedToday() {
        XCTAssertEqual(goalsReachedToday(parseDoc(text("305-3")), s, goals, today), [])
    }

    func testNothingWithoutAnEntryToday() {
        let doc = parseDoc("11/30\nPush\nBench-330-3/\n")
        XCTAssertEqual(goalsReachedToday(doc, s, goals, today), [])
    }

    func testReachedEarlierButTodayLighterIsLeftOut() {
        let doc = parseDoc("11/30\nPush\nBench-330-3/\n\n12/2/26\nPush\nBench-200-5/\n")
        XCTAssertEqual(goalsReachedToday(doc, s, goals, today), [])
    }

    func testExercisesWithoutAGoalAreLeftOut() {
        XCTAssertEqual(goalsReachedToday(parseDoc(text("315-3")), s, [:], today), [])
    }
}

final class GoalStaysReachedTests: XCTestCase {
    private let today = local(2026, 12, 16, 18)
    private let goal = Goal(weight: 315, reps: 3, date: local(2026, 12, 31))

    func testStampedGoalStaysReachedAfterALighterSession() {
        // Reached on 12/2, then a lighter session (or the 12/2 workout edited down) two weeks later.
        let doc = parseDoc("12/2/26\nPush\nBench-315-3/\n\n12/16/26\nPush\nBench-250-5/\n")
        let points = goalPoints(progressPoints(doc, s, "bench", today), goal)
        XCTAssertNotEqual(goalStatus(goal, points, today), .reached)
        var stamped = goal
        stamped.reachedOn = local(2026, 12, 2)
        XCTAssertEqual(goalStatus(stamped, points, today), .reached)
        XCTAssertEqual(goalStatus(stamped, [], today), .reached)
    }

    func testNewlyReachedStampsTheDay() {
        let doc = parseDoc("11/30/26\nPush\nBench-300-3/\n\n12/2/26\nPush\nBench-315-3/\n")
        let changes = reachedChanges(doc, s, ["bench": goal], local(2026, 12, 2, 18))
        XCTAssertEqual(changes.keys.sorted(), ["bench"])
        XCTAssertTrue(Calendar.current.isDate(changes["bench"]!!, inSameDayAs: local(2026, 12, 2)))
        var stamped = goal
        stamped.reachedOn = local(2026, 12, 2)
        XCTAssertTrue(reachedChanges(doc, s, ["bench": stamped], local(2026, 12, 2, 18)).isEmpty)
    }

    func testLaterLighterSessionKeepsItReached() {
        var stamped = goal
        stamped.reachedOn = local(2026, 12, 2)
        let doc = parseDoc("12/2/26\nPush\nBench-315-3/\n\n12/16/26\nPush\nBench-250-5/\n")
        XCTAssertTrue(reachedChanges(doc, s, ["bench": stamped], today).isEmpty)
    }

    func testEditingTheWorkoutBelowTheGoalOpensItAgain() {
        var stamped = goal
        stamped.reachedOn = local(2026, 12, 2)
        // The 12/2 workout edited two weeks later: 315 x 3 became 295 x 3.
        let doc = parseDoc("12/2/26\nPush\nBench-295-3/\n\n12/16/26\nPush\nBench-250-5/\n")
        let changes = reachedChanges(doc, s, ["bench": stamped], today)
        XCTAssertEqual(changes.keys.sorted(), ["bench"])
        XCTAssertNil(changes["bench"]!)
    }

    func testEditStillAtTheGoalStaysReached() {
        var stamped = goal
        stamped.reachedOn = local(2026, 12, 2)
        let doc = parseDoc("12/2/26\nPush\nBench-315-3/\nSquat-300-5/\n\n12/16/26\nPush\nBench-250-5/\n")
        XCTAssertTrue(reachedChanges(doc, s, ["bench": stamped], today).isEmpty)
    }

    func testEditedBelowButALaterSessionReachesItMovesTheDay() {
        let actual = Goal(weight: 315, reps: 3, date: local(2026, 12, 31), mode: .actual, reachedOn: local(2026, 12, 2))
        let doc = parseDoc("12/2/26\nPush\nBench-295-3/\n\n12/9/26\nPush\nBench-320-3/\n")
        let changes = reachedChanges(doc, s, ["bench": actual], today)
        XCTAssertTrue(Calendar.current.isDate(changes["bench"]!!, inSameDayAs: local(2026, 12, 9)))
    }

    func testRealSetGoalStampsTheFirstSessionWithTheSet() {
        let actual = Goal(weight: 315, reps: 3, date: local(2026, 12, 31), mode: .actual)
        let doc = parseDoc("12/2/26\nPush\nBench-315-3/\n\n12/9/26\nPush\nBench-320-3/\n")
        let reached = reachedChanges(doc, s, ["bench": actual], today)
        XCTAssertTrue(Calendar.current.isDate(reached["bench"]!!, inSameDayAs: local(2026, 12, 2)))
    }

    func testReachedOnAnEarlierDayIsNotCelebratedAgain() {
        var stamped = goal
        stamped.reachedOn = local(2026, 12, 2)
        let doc = parseDoc("12/2/26\nPush\nBench-315-3/\n\n12/16/26\nPush\nBench-330-3/\n")
        XCTAssertEqual(goalsReachedToday(doc, s, ["bench": stamped], today), [])
        stamped.reachedOn = local(2026, 12, 16)
        XCTAssertEqual(goalsReachedToday(doc, s, ["bench": stamped], today).map(\.key), ["bench"])
    }

    func testReachedOnRoundTripsAndOldGoalsDecodeUnreached() throws {
        var stamped = goal
        stamped.reachedOn = local(2026, 12, 2)
        XCTAssertEqual(try JSONDecoder().decode(Goal.self, from: JSONEncoder().encode(stamped)), stamped)
        let old = #"{"weight":315,"reps":3,"date":0}"#.data(using: .utf8)!
        XCTAssertNil(try JSONDecoder().decode(Goal.self, from: old).reachedOn)
    }

    func testSameTargetIgnoresTheDate() {
        XCTAssertTrue(goal.sameTarget(as: Goal(weight: 315, reps: 3, date: local(2027, 2, 1))))
        XCTAssertFalse(goal.sameTarget(as: Goal(weight: 320, reps: 3, date: local(2026, 12, 31))))
        XCTAssertFalse(goal.sameTarget(as: Goal(weight: 315, reps: 3, date: local(2026, 12, 31), mode: .actual)))
    }
}
