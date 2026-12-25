
import XCTest
@testable import DossierCore

final class PredictedSetsTests: XCTestCase {
    private func n(_ w: Double, _ r: Int) -> SetInput { SetInput(weight: .number(w), reps: r) }

    func testChinUps210For2Predicts210For3() {
        let log = "12/8/26\nPull\nChin Ups-210-2/\n"
        let doc = parseDoc(log)
        let plan = suggestedWorkout(doc, defaultSettings, dayName: "Pull", on: DayDate(year: 2026, month: 12, day: 17), local(2026, 12, 15, 9))
        XCTAssertEqual(plan.exercises.first?.sets, [n(210, 3)])
    }

    func testPyramidIsPredictedSetBySet() {
        let log = "12/8/26\nPull\nRows-210-2/185-4/185-4/\n"
        let doc = parseDoc(log)
        let sets = predictedSets(doc, defaultSettings, "Rows", local(2026, 12, 15, 9))
        XCTAssertEqual(sets, [n(210, 3), n(185, 5), n(185, 5)])
        let plan = suggestedWorkout(doc, defaultSettings, dayName: "Pull", on: DayDate(year: 2026, month: 12, day: 17), local(2026, 12, 15, 9))
        XCTAssertEqual(plan.exercises.first?.sets, [n(210, 3), n(185, 5), n(185, 5)])
    }

    func testTopOfRepRangeAddsWeightOnlyAfterTwoSessions() {
        let range = 6...10
        XCTAssertEqual(repRange(defaultSettings, "Bench"), 6...10)
        XCTAssertEqual(repRange(defaultSettings, "Incline Bench Press"), 6...10)
        XCTAssertEqual(repRange(defaultSettings, "DB Bench Press"), 6...10)
        XCTAssertNil(defaultSettings.exercises["bench"])
        XCTAssertEqual(nextSetTarget(n(135, 10), range: range), n(135, 10))
        XCTAssertEqual(nextSetTarget(n(135, 10), previous: n(135, 10), range: range), n(140, 9))
        XCTAssertEqual(nextSetTarget(n(135, 8), range: range), n(135, 9))
        XCTAssertEqual(nextSetTarget(SetInput(weight: nil, reps: 12), range: range), SetInput(weight: nil, reps: 13))
        XCTAssertEqual(nextSetTarget(SetInput(weight: .max, reps: 3), range: range), SetInput(weight: .max, reps: 3))
    }

    func testBenchMovesUpOnlyAfterTwoTops() {
        let now = local(2026, 12, 15, 9)
        let miss = """
        12/1/26
        Push
        Bench-290-4/

        12/8/26
        Push
        Bench-290-3/
        """
        let old = keepingOldBenchRange(defaultSettings, parseDoc(miss))
        XCTAssertEqual(predictedSets(parseDoc(miss), old, "Bench", now)?.first, n(290, 4))
        let both = """
        12/1/26
        Push
        Bench-290-4/

        12/8/26
        Push
        Bench-290-4/
        """
        XCTAssertEqual(predictedSets(parseDoc(both), old, "Bench", now)?.first, n(295, 3))
    }

    func testANewLiftersBenchIsNotSentToLowReps() {
        let doc = parseDoc("12/8/26\nPush\nBench-135-8/\n")
        XCTAssertEqual(predictedSets(doc, defaultSettings, "Bench", local(2026, 12, 15, 9)), [n(135, 9)])
    }

    /// The range bench had before is written down for a log that has bench, and nothing else is touched.
    func testOldBenchRangeIsKeptForAnExistingLog() {
        let logged = parseDoc("12/8/26\nPush\nBench-290-4/\nIncline Bench Press-185-8/\n")
        let kept = keepingOldBenchRange(defaultSettings, logged)
        XCTAssertEqual(repRange(kept, "Bench"), 1...4)
        XCTAssertEqual(repRange(kept, "Incline Bench Press"), 6...10)
        XCTAssertEqual(keepingOldBenchRange(defaultSettings, parseDoc("")), defaultSettings)
        let own = settingRepRange(defaultSettings, "Bench", 4...6)
        XCTAssertEqual(keepingOldBenchRange(own, logged), own)
    }

    func testAgreesWithTheTryHintOnTheTopSet() throws {
        let log = "12/8/26\nPull\nChin Ups-210-2/185-4/\n"
        let doc = parseDoc(log)
        let now = local(2026, 12, 15, 9)
        let hint = try XCTUnwrap(progressionHint(doc, defaultSettings, "Chin Ups", now))
        let predicted = try XCTUnwrap(predictedSets(doc, defaultSettings, "Chin Ups", now))
        XCTAssertEqual(predicted.first, hint.next)
    }

    func testLightEasesTheWeightAndDropsTheLastSet() {
        let log = "12/8/26\nPull\nRows-200-8/180-8/\n"
        let doc = parseDoc(log)
        let now = local(2026, 12, 15, 9)
        XCTAssertEqual(predictedSets(doc, defaultSettings, "Rows", now), [n(200, 9), n(180, 9)])
        // 200 × 0.85 is 170 on a 5 lb step. A light day also drops the last set.
        XCTAssertEqual(predictedSets(doc, defaultSettings, "Rows", now, effort: .light), [n(170, 9)])
    }

    /// Today said "3 sets" during a workout and "2 sets" before it: a set to failure was left out of the plan.
    func testAsManySetsAsTheTotalsCount() {
        let now = local(2026, 12, 15, 9)
        for log in ["Rows-200-8/180-8/180-failure/", "Rows-200-8/180-failure/180-8/", "Rows-200-8/180-8/180-8/"] {
            let doc = parseDoc("12/8/26\nPull\n\(log)\n")
            for effort in Effort.allCases {
                XCTAssertEqual(predictedSets(doc, defaultSettings, "Rows", now, effort: effort)?.count,
                               targetSets(doc, defaultSettings, "Rows", now, effort: effort), "\(log) \(effort)")
            }
        }
        let doc = parseDoc("12/8/26\nPull\nRows-200-8/180-8/180-failure/\n")
        XCTAssertEqual(predictedSets(doc, defaultSettings, "Rows", now), [n(200, 9), n(180, 9), n(180, 9)])
        XCTAssertEqual(predictedSets(doc, defaultSettings, "Rows", now, effort: .maintain), [n(200, 9), n(180, 9)])
    }

    func testTheSetYouAreAboutToLogIsThatIndex() {
        let log = "12/8/26\nPull\nRows-210-2/185-4/\n"
        let sets = predictedSets(parseDoc(log), defaultSettings, "Rows", local(2026, 12, 15, 9))
        XCTAssertEqual(sets?[0], n(210, 3))
        XCTAssertEqual(sets?[1], n(185, 5))
    }

    func testApartmentUsesTheApartmentSessionAndStillAddsARep() {
        let log = """
        12/1/26
        Push (apartment)
        Bench-135-8/

        12/8/26
        Push
        Bench-225-5/
        """
        let doc = parseDoc(log)
        let now = local(2026, 12, 15, 9)
        XCTAssertEqual(predictedSets(doc, defaultSettings, "Bench", now)?.first, n(225, 6))
        XCTAssertEqual(predictedSets(doc, defaultSettings, "Bench", now, place: .apartment)?.first, n(135, 9))
    }
}
