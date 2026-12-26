import XCTest
@testable import DossierCore

/// Settings > Progression, the rest kept for one exercise, and what to do in place of an exercise.
final class ProgressionSettingsTests: XCTestCase {
    private let now = local(2026, 12, 28, 9)
    private func n(_ w: Double, _ r: Int) -> SetInput { SetInput(weight: .number(w), reps: r) }
    private func log(_ reps: Int) -> Doc {
        parseDoc("12/16/26\nPull\nCurls-85-\(reps)/\n\n12/23/26\nPull\nCurls-85-\(reps)/\n")
    }

    func testRepsToMoveUp() {
        XCTAssertEqual(defaultRepRange(defaultSettings), 6...10)
        let eight = settingTopReps(defaultSettings, 8)
        XCTAssertEqual(repRange(eight, "Curls"), 4...8)
        XCTAssertEqual(predictedSets(log(8), defaultSettings, "Curls", now), [n(85, 9)])
        XCTAssertEqual(predictedSets(log(8), eight, "Curls", now), [n(90, 7)])
        XCTAssertEqual(defaultRepRange(settingTopReps(eight, 10)), 6...10)
        XCTAssertEqual(defaultRepRange(settingTopReps(defaultSettings, 1)), 1...1)
    }

    func testAnExercisesOwnRangeWins() {
        let own = settingRepRange(defaultSettings, "Curls", 8...12)
        XCTAssertEqual(repRange(settingTopReps(own, 5), "Curls"), 8...12)
    }

    func testWeightToAdd() {
        let ten = setGlobal(defaultSettings, .increment, 10)
        XCTAssertEqual(predictedSets(log(10), defaultSettings, "Curls", now), [n(90, 9)])
        XCTAssertEqual(predictedSets(log(10), ten, "Curls", now), [n(95, 9)])
        XCTAssertEqual(firstSetRaise(log(10), ten, "Curls", now)?.to, n(95, 9))
    }

    func testRestKeptForOneExercise() {
        XCTAssertNil(ExerciseRest.offer(90, now: 90))
        XCTAssertEqual(ExerciseRest.offer(180, now: 90), 180)
        XCTAssertNil(ExerciseRest.offer(1, now: 90))
        let kept = ExerciseRest.keeping(180, for: "rdls", in: [:], usual: 90)
        XCTAssertEqual(kept, ["rdls": 180])
        XCTAssertEqual(ExerciseRest.keeping(90, for: "rdls", in: kept, usual: 90), [:])
    }

    func testInsteadOfAnExercise() {
        let doc = parseDoc("12/16/26\nPull\nUnderhand Rows-400-8/\nLat Pulldown-150-10/\nCable Rows-180-9/\nHammer Curls-40-8/\n")
        let names = ["Underhand Rows", "Lat Pulldown", "Cable Rows", "Hammer Curls", "T Bar Rows"]
        let found = substitutes(doc, defaultSettings, for: "Underhand Rows", among: names, now)
        // Another row first, no curls, and nothing that was never done.
        XCTAssertEqual(found.map(\.name), ["Cable Rows", "Lat Pulldown"])
        XCTAssertEqual(found.first?.last, n(180, 9))
        XCTAssertEqual(found.first?.day, DayDate(year: 2026, month: 12, day: 16))
        let skipped = substitutes(doc, defaultSettings, for: "Underhand Rows", among: names,
                                  excluding: [exerciseKey("Cable Rows", defaultSettings.aliases)], now)
        XCTAssertEqual(skipped.map(\.name), ["Lat Pulldown"])
    }

    func testClosestToALiftNeverDone() {
        let doc = parseDoc("12/16/26\nPull\nEZ Bar Curls-115-3/\nHammer Curls-40s-8/\nLat Pulldown-150-10/\nCable Rows-max-9/\n"
            + "Assisted Chin Ups-60-8/\nSquats-315-5/\n")
        func closest(_ name: String) -> Substitute? { closestLift(doc, defaultSettings, to: name, now) }
        XCTAssertEqual(closest("Curl Bench")?.name, "EZ Bar Curls")
        XCTAssertEqual(closest("Curl Bench")?.last, n(115, 3))
        XCTAssertEqual(closest("Curl Bench")?.day, DayDate(year: 2026, month: 12, day: 16))
        // Max is no weight to start from, a squat is no leg extension, and help is no weight lifted.
        XCTAssertNil(closest("T Bar Rows"))
        XCTAssertNil(closest("Leg Extensions"))
        XCTAssertNil(closest("Weighted Chin Ups"))
    }
}
