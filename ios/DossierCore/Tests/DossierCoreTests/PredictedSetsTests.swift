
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

    func testTopOfRepRangeAddsWeightAndDropsToBottom() {
        let range = repRange(defaultSettings, "Bench")
        XCTAssertEqual(range, 6...10)
        XCTAssertEqual(nextSetTarget(n(135, 10), range: range), n(140, 6))
        XCTAssertEqual(nextSetTarget(n(135, 8), range: range), n(135, 9))
        XCTAssertEqual(nextSetTarget(SetInput(weight: nil, reps: 12), range: range), SetInput(weight: nil, reps: 13))
        XCTAssertEqual(nextSetTarget(SetInput(weight: .max, reps: 3), range: range), SetInput(weight: .max, reps: 3))
    }

    func testAgreesWithTheTryHintOnTheTopSet() throws {
        let log = "12/8/26\nPull\nChin Ups-210-2/185-4/\n"
        let doc = parseDoc(log)
        let now = local(2026, 12, 15, 9)
        let hint = try XCTUnwrap(progressionHint(doc, defaultSettings, "Chin Ups", now))
        let predicted = try XCTUnwrap(predictedSets(doc, defaultSettings, "Chin Ups", now))
        XCTAssertEqual(predicted.first, hint.next)
    }
}
