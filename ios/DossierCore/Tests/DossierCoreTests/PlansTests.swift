import XCTest
@testable import DossierCore

// The calendar's planning side in Plans.swift.

private let s = defaultSettings

private let log = """
11/24/26
Push
Bench-285-4/270-5/

11/28/26
Legs
Squat-315-5/
"""

final class InsertWorkoutTests: XCTestCase {
    private let now = local(2026, 12, 14, 9)
    private let bench = PlannedExercise(name: "Bench", sets: [SetInput(weight: .number(135), reps: 8)])

    func testGoesBetweenEntriesByDate() {
        let out = insertWorkout(log, on: DayDate(year: 2026, month: 11, day: 26), dayName: "Pull",
                                [PlannedExercise(name: "Rows", sets: [SetInput(weight: .number(180), reps: 8),
                                                                      SetInput(weight: .number(180), reps: 7)])], now)
        XCTAssertEqual(out, """
        11/24/26
        Push
        Bench-285-4/270-5/

        11/26/26
        Pull
        Rows-180-8/180-7/

        11/28/26
        Legs
        Squat-315-5/
        """)
        let days = workoutDays(parseDoc(out), s, now)
        XCTAssertEqual(days.map(\.day), [24, 26, 28])
        XCTAssertEqual(days[1].dayName, "Pull")
    }

    func testAfterTheLastAndIntoAnEmptyLog() {
        let out = insertWorkout(log, on: DayDate(year: 2026, month: 12, day: 1), dayName: "", [bench], now)
        XCTAssertTrue(out.hasSuffix("Squat-315-5/\n\n12/1/26\nBench-135-8/\n"))
        XCTAssertEqual(insertWorkout("", on: DayDate(year: 2026, month: 12, day: 1), dayName: "Push", [bench], now),
                       "12/1/26\nPush\nBench-135-8/\n")
    }

    func testSameDateAddsToThatEntry() {
        let out = insertWorkout(log, on: DayDate(year: 2026, month: 11, day: 24), dayName: "Pull", [bench], now)
        XCTAssertTrue(out.hasPrefix("11/24/26\nPush\nBench-285-4/270-5/\nBench-135-8/\n\n11/28/26"))
    }

    func testNothingToWrite() {
        XCTAssertEqual(insertWorkout(log, on: DayDate(year: 2026, month: 11, day: 26), dayName: "Pull",
                                     [PlannedExercise(name: "Rows", sets: [])], now), log)
    }

    func testOlderYearlessDatesStayInPlace() {
        let old = "11/24\nPush\nBench-285-4/\n\n11/28\nLegs\nSquat-315-5/\n"
        let out = insertWorkout(old, on: DayDate(year: 2026, month: 11, day: 26), dayName: "Pull", [bench], now)
        XCTAssertEqual(workoutDays(parseDoc(out), s, now).map { "\($0.month)/\($0.day)/\($0.year)" },
                       ["11/24/2026", "11/26/2026", "11/28/2026"])
    }
}

final class PlanCodingTests: XCTestCase {
    func testRoundTrip() throws {
        let plan = PlannedWorkout(date: DayDate(year: 2027, month: 1, day: 4), dayName: "Push", exercises: [
            PlannedExercise(name: "Bench", sets: [SetInput(weight: .number(225), reps: 5), SetInput(weight: .max, reps: 3)]),
            PlannedExercise(name: "Incline db", sets: [SetInput(weight: .number(70), pair: true, reps: 10)]),
            PlannedExercise(name: "Dips", sets: [SetInput(weight: nil, reps: 12)]),
        ])
        let data = try JSONEncoder().encode([plan])
        XCTAssertEqual(try JSONDecoder().decode([PlannedWorkout].self, from: data), [plan])
    }

    func testSupersetsRoundTripAndOlderPlansHaveNone() throws {
        let day = DayDate(year: 2027, month: 1, day: 4)
        let pair = PlannedWorkout(date: day, dayName: "Push", exercises: [], supersets: [["Bench", "Dips"]])
        XCTAssertEqual(try JSONDecoder().decode(PlannedWorkout.self, from: JSONEncoder().encode(pair)), pair)
        let old = try JSONEncoder().encode(PlannedWorkout(date: day, dayName: "Push", exercises: []))
        XCTAssertNil(try JSONDecoder().decode(PlannedWorkout.self, from: old).supersets)
    }
}

/// Mon Push, Wed Pull, Fri Legs for `weeks` weeks ending the week before Dec 14 2026 (a Monday).
private func weekly(_ weeks: Int, rotate: Bool = false) -> String {
    var out: [String] = []
    let cal = Calendar.current
    let names = ["Push", "Pull", "Legs"]
    var n = 0
    for w in stride(from: weeks, to: 0, by: -1) {
        let monday = cal.date(byAdding: .day, value: -7 * w, to: local(2026, 12, 14, 12))!
        for (i, offset) in [0, 2, 4].enumerated() {
            let d = DayDate(cal.date(byAdding: .day, value: offset, to: monday)!)
            let name = rotate ? ["Upper", "Lower"][n % 2] : names[i]
            n += 1
            out.append("\(d.logText)\n\(name)\n\(name == "Push" || name == "Upper" ? "Bench-225-5/" : name == "Pull" ? "Rows-180-8/" : "Squat-315-5/")")
        }
    }
    return out.joined(separator: "\n\n") + "\n"
}

final class TrainingPatternTests: XCTestCase {
    private let now = local(2026, 12, 14, 9)  // Monday

    func testWeekdaysWithTheirOwnDayType() throws {
        let p = try XCTUnwrap(trainingPattern(parseDoc(weekly(6)), s, now))
        XCTAssertEqual(p.weekdays, [2, 4, 6])
        XCTAssertEqual(p.byWeekday, [2: "Push", 4: "Pull", 6: "Legs"])
        XCTAssertEqual(p.from, DayDate(year: 2026, month: 12, day: 14))
        let days = suggestedDays(p, through: DayDate(year: 2026, month: 12, day: 20))
        XCTAssertEqual(days, [DayDate(year: 2026, month: 12, day: 14): "Push",
                              DayDate(year: 2026, month: 12, day: 16): "Pull",
                              DayDate(year: 2026, month: 12, day: 18): "Legs"])
    }

    func testRotationWhenWeekdaysDoNotFix() throws {
        // Mon/Wed/Fri alternating Upper and Lower, so no weekday keeps one day type.
        let p = try XCTUnwrap(trainingPattern(parseDoc(weekly(7, rotate: true)), s, now))
        XCTAssertEqual(p.byWeekday, [:])
        // The last (Fri Dec 11) was workout 21, Upper; Lower comes next.
        XCTAssertEqual(p.cycle, ["Lower", "Upper"])
        let days = suggestedDays(p, through: DayDate(year: 2026, month: 12, day: 18))
        XCTAssertEqual(days[DayDate(year: 2026, month: 12, day: 14)], "Lower")
        XCTAssertEqual(days[DayDate(year: 2026, month: 12, day: 16)], "Upper")
        XCTAssertEqual(days[DayDate(year: 2026, month: 12, day: 18)], "Lower")
        XCTAssertNil(days[DayDate(year: 2026, month: 12, day: 15)])
    }

    func testFixedSplitSetsTheOrder() throws {
        let p = try XCTUnwrap(trainingPattern(parseDoc(weekly(7, rotate: true)), s, now,
                                              split: ["Upper", "Arms", "Lower"]))
        XCTAssertEqual(p.cycle, ["Arms", "Lower", "Upper"])  // after Upper comes Arms
    }

    func testNotEnoughToGoOn() {
        XCTAssertNil(trainingPattern(parseDoc(log), s, now))
        XCTAssertNil(trainingPattern(parseDoc(weekly(2)), s, now))
        XCTAssertNil(trainingPattern(parseDoc(""), s, now))
    }

    func testTrainedTodayStartsTomorrow() throws {
        let text = startDay(weekly(6), "Push", now) + "Bench-225-5/\n"
        let p = try XCTUnwrap(trainingPattern(parseDoc(text), s, now))
        XCTAssertEqual(p.from, DayDate(year: 2026, month: 12, day: 15))
    }

    func testTwoYearsAheadIsQuick() throws {
        let p = try XCTUnwrap(trainingPattern(parseDoc(weekly(6)), s, now))
        let days = suggestedDays(p, through: DayDate(year: 2028, month: 12, day: 31))
        XCTAssertTrue(abs(days.count - 321) <= 3, "\(days.count)")
    }
}

final class SuggestedWorkoutTests: XCTestCase {
    func testLastSessionWithItsSets() {
        let now = local(2026, 12, 14, 9)
        let text = """
        12/1/26
        Push
        Bench-225-5/225-5/205-8/
        Dips-12/10/

        12/3/26
        Pull
        Rows-180-8/
        """
        let w = suggestedWorkout(parseDoc(text), s, dayName: "Push", on: DayDate(year: 2026, month: 12, day: 15), now)
        XCTAssertEqual(w.dayName, "Push")
        XCTAssertEqual(w.exercises.map(\.name), ["Bench", "Dips"])
        XCTAssertEqual(w.exercises[0].sets.count, 3)
        XCTAssertEqual(w.exercises[1].sets.map(\.reps), [13, 11])
        XCTAssertNil(w.exercises[1].sets[0].weight)
    }
}

final class SuggestedFromUsualListTests: XCTestCase {
    func testOneOddWorkoutChangesNothingButTheOrder() {
        let now = local(2026, 12, 14, 9)
        // Bench, incline and pushdowns are the usual push; the last one was an odd one: Dips, then Bench, then flys.
        let text = """
        11/20/26
        Push
        Bench-225-5/
        Incline db-80s-8/
        Tricep pushdowns-100-10/

        11/24/26
        Push
        Bench-225-5/
        Incline db-80s-8/
        Tricep pushdowns-100-10/

        12/1/26
        Push
        Dips-12/10/
        Bench-225-5/
        Cable fly-40-12/
        """
        let w = suggestedWorkout(parseDoc(text), s, dayName: "Push", on: DayDate(year: 2026, month: 12, day: 15), now)
        XCTAssertEqual(w.exercises.map(\.name), ["Bench", "Incline DB", "Tricep Pushdowns"])
    }
}

final class RecentProgressTests: XCTestCase {
    func testRecentFirstAndSpellingVariantsMerge() {
        let now = local(2026, 12, 14, 9)
        var text = "1/5/26\nPush\nOld lift-100-5/\n"
        text += "\n11/1/26\nPush\nBench-200-5/\nDips-12/\n"
        text += "\n12/10/26\nPull\nRows-150-8/\n"
        text += "\n12/12/26\nPush\nbench-205-5/\n"
        let doc = parseDoc(text)
        let all = progressList(doc, s, now)
        let recent = recentProgress(all, doc, s, now, days: 30, sessions: 3)
        XCTAssertEqual(recent.map { $0.name.lowercased() }, ["bench", "rows", "dips"])
        XCTAssertFalse(recent.contains { $0.name == "Old lift" })
        XCTAssertEqual(all.count, 4)
    }

    func testABreakStillShowsTheLastSessions() {
        let now = local(2026, 12, 14, 9)
        let doc = parseDoc("9/1/26\nPush\nBench-200-5/\n\n9/3/26\nPull\nRows-150-8/\n")
        XCTAssertEqual(recentProgress(progressList(doc, s, now), doc, s, now).count, 2)
    }
}

final class RefreshedPlanTests: XCTestCase {
    private let now = local(2026, 12, 14, 9)
    private let before = """
    12/12/26
    Push
    Bench-225-5/225-5/
    Dips-12/10/
    """
    private let after = """
    12/12/26
    Push
    Bench-275-5/275-5/
    Dips-12/10/
    """
    private let day = DayDate(year: 2026, month: 12, day: 16)

    func testUntouchedSetsFollowTheEditedDay() throws {
        let plan = suggestedWorkout(parseDoc(before), s, dayName: "Push", on: day, now)
        let fresh = suggestedWorkout(parseDoc(after), s, dayName: "Push", on: day, now)
        XCTAssertNotEqual(plan.exercises[0].sets, fresh.exercises[0].sets)
        let out = try XCTUnwrap(refreshedPlan(plan, before: parseDoc(before), after: parseDoc(after), s, now))
        XCTAssertEqual(out.exercises[0].sets, fresh.exercises[0].sets)
        XCTAssertEqual(out.exercises[1].sets, plan.exercises[1].sets)
    }

    func testTypedSetsStay() throws {
        var plan = suggestedWorkout(parseDoc(before), s, dayName: "Push", on: day, now)
        let fresh = suggestedWorkout(parseDoc(after), s, dayName: "Push", on: day, now)
        let typed = SetInput(weight: .number(240), reps: 3)
        plan.exercises[0].sets[1] = typed
        let out = try XCTUnwrap(refreshedPlan(plan, before: parseDoc(before), after: parseDoc(after), s, now))
        XCTAssertEqual(out.exercises[0].sets[0], fresh.exercises[0].sets[0])
        XCTAssertEqual(out.exercises[0].sets[1], typed)
    }

    func testNoChangeIsNil() {
        let plan = suggestedWorkout(parseDoc(before), s, dayName: "Push", on: day, now)
        XCTAssertNil(refreshedPlan(plan, before: parseDoc(before), after: parseDoc(before), s, now))
        let edited = """
        12/12/26
        Push
        Bench-225-5/225-5/
        Dips-12/10/
        Curl-30-10/
        """
        XCTAssertNil(refreshedPlan(plan, before: parseDoc(before), after: parseDoc(edited), s, now))
    }

    func testEffortChangeOnTheSameLog() throws {
        let doc = parseDoc(before)
        let plan = suggestedWorkout(doc, s, dayName: "Push", on: day, now)
        let light = suggestedWorkout(doc, s, dayName: "Push", on: day, now, effort: .light)
        let out = try XCTUnwrap(refreshedPlan(plan, before: doc, after: doc, s, now, effort: .light, beforeEffort: .full))
        XCTAssertEqual(out.exercises[0].sets, light.exercises[0].sets)
    }
}
