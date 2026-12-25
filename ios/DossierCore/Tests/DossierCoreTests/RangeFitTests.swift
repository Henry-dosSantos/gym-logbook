import XCTest
@testable import DossierCore

/// A changed rep range moves the next target into it.
final class RangeFitTests: XCTestCase {
    private func n(_ w: Double, _ r: Int) -> SetInput { SetInput(weight: .number(w), reps: r) }
    private let today = DayDate(year: 2026, month: 12, day: 15)
    private let now = local(2026, 12, 15, 9)
    private let bench = "12/8/26\nPush\nBench-290-3/290-3/\n"
    private var low: Settings { settingRepRange(defaultSettings, "Bench", 1...4) }

    private func change(_ s: Settings, _ range: ClosedRange<Int>, _ name: String = "Bench") -> Settings {
        settingRepRange(s, name, range, on: today)
    }

    func testALowerTopAsksForMoreWeight() {
        let doc = parseDoc(bench)
        XCTAssertEqual(predictedSets(doc, low, "Bench", now), [n(290, 4), n(290, 4)])
        let s = change(low, 1...3)
        XCTAssertEqual(predictedSets(doc, s, "Bench", now), [n(295, 3), n(295, 3)])
        XCTAssertEqual(progressionHint(doc, s, "Bench", now)?.next, n(295, 3))
    }

    func testAHigherFloorAsksForLessWeight() {
        XCTAssertEqual(predictedSets(parseDoc(bench), change(low, 6...8), "Bench", now)?.first, n(270, 6))
    }

    func testATargetStillInsideStays() {
        XCTAssertEqual(predictedSets(parseDoc(bench), change(low, 2...6), "Bench", now)?.first, n(290, 4))
    }

    /// Only the limit that moved counts: a heavy set under a floor that was always there is left alone.
    func testOnlyTheLimitThatMovedCounts() {
        let doc = parseDoc("12/8/26\nPull\nRows-210-2/185-9/\n")
        XCTAssertEqual(predictedSets(doc, change(defaultSettings, 6...8, "Rows"), "Rows", now), [n(210, 3), n(190, 8)])
    }

    func testGoingBackPutsTheTargetBack() {
        let back = change(change(change(low, 1...3), 1...2), 1...4)
        XCTAssertEqual(back, low)
        let same = change(change(defaultSettings, 6...8), 6...10)
        XCTAssertEqual(same, defaultSettings)
    }

    func testAfterAWorkoutInTheNewRangeItGoesOnAsUsual() {
        let s = change(low, 1...3)
        let later = local(2026, 12, 20, 9)
        // Done once at the new top: the four reps before do not count as a first time there.
        let once = "12/8/26\nPush\nBench-290-4/\n\n12/15/26\nPush\nBench-295-3/\n"
        XCTAssertEqual(predictedSets(parseDoc(once), s, "Bench", later), [n(295, 3)])
        let twice = once + "\n12/18/26\nPush\nBench-295-3/\n"
        XCTAssertEqual(predictedSets(parseDoc(twice), s, "Bench", later), [n(300, 2)])
    }

    func testWithoutADateNothingIsMoved() {
        let doc = parseDoc("12/8/26\nPull\nRows-210-2/\n")
        XCTAssertEqual(predictedSets(doc, settingRepRange(defaultSettings, "Rows", 8...12), "Rows", now), [n(210, 3)])
    }

    func testExtraSetsAndNewExercisesFollow() {
        let doc = parseDoc(bench + "\n12/15/26\nPush\nBench-290-4/290-4/\n")
        let s = change(low, 1...3)
        XCTAssertEqual(prefill(doc, s, "Bench", today: [n(290, 4), n(290, 4)], now), n(295, 3))
        XCTAssertEqual(prefill(doc, change(defaultSettings, 3...5, "Dips"), "Dips", today: [], now).reps, 5)
        XCTAssertEqual(prefill(doc, defaultSettings, "Dips", today: [], now).reps, 8)
    }

    func testWhatHasNoWeightToChange() {
        func fit(_ s: SetInput, _ to: ClosedRange<Int>, _ from: ClosedRange<Int>, assisted: Bool = false) -> SetInput {
            fittingRange(s, to: to, from: from, assisted: assisted)
        }
        let body = SetInput(weight: nil, reps: 12)
        XCTAssertEqual(fit(body, 6...10, 6...15), SetInput(weight: nil, reps: 10))
        XCTAssertEqual(fit(body, 15...20, 6...20), body)
        let max = SetInput(weight: .max, reps: 5)
        XCTAssertEqual(fit(max, 1...3, 1...6), max)
        let failure = SetInput(weight: .number(95), reps: 0, failure: true)
        XCTAssertEqual(fit(failure, 1...3, 1...6), failure)
        XCTAssertEqual(fit(n(50, 10), 6...8, 6...10, assisted: true), n(40, 8))
        XCTAssertEqual(fit(n(10, 10), 6...8, 6...10, assisted: true), SetInput(weight: nil, reps: 8))
        XCTAssertEqual(fit(n(50, 4), 6...8, 1...8, assisted: true), n(60, 6))
    }

    /// Whatever the numbers: inside the range, never lighter for fewer reps or heavier for more, and never far over
    /// the strength the set stood for.
    func testEveryFitHolds() {
        for w in stride(from: 5.0, through: 500, by: 5) {
            for r in 1...20 {
                for goal in 1...20 where goal != r {
                    let out = goal < r ? fittingRange(n(w, r), to: 1...goal, from: 1...20)
                                       : fittingRange(n(w, r), to: goal...20, from: 1...20)
                    guard case let .number(got)? = out.weight else { return XCTFail() }
                    XCTAssertEqual(out.reps, goal)
                    XCTAssertTrue(goal < r ? got >= w : got <= w, "\(w)x\(r) to \(goal): \(got)")
                    XCTAssertEqual(got.truncatingRemainder(dividingBy: 5), 0)
                    let f = OneRMFormula.recommended(reps: max(r, goal))!
                    if w > 5 { XCTAssertLessThanOrEqual(got, f.weight(forOneRM: f.estimate(w, r)!, reps: goal)! + 2.51) }
                }
            }
        }
    }

    func testAPlansUntouchedSetsFollowAndTypedOnesStay() {
        let doc = parseDoc(bench)
        let plan = PlannedWorkout(date: today.adding(days: 2), dayName: "Push",
                                  exercises: [PlannedExercise(name: "Bench", sets: [n(290, 4), n(280, 4)])])
        let out = refreshedPlan(plan, before: doc, after: doc, change(low, 1...3), now, beforeSettings: low)
        XCTAssertEqual(out?.exercises[0].sets, [n(295, 3), n(280, 4)])
    }

    func testTheChangeIsSavedAndOlderSettingsLoad() throws {
        let s = change(low, 1...3)
        XCTAssertEqual(try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(s)), s)
        let old = try JSONDecoder().decode(ExerciseSetting.self, from: Data(#"{"repLow":1,"repHigh":4}"#.utf8))
        XCTAssertNil(old.rangeChange)
    }
}
