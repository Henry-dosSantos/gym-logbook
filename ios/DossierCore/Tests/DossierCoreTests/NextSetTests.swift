import XCTest
@testable import DossierCore

/// The next set moves with the one just logged, and the best set at a weight.
final class NextSetTests: XCTestCase {
    private let now = local(2026, 12, 20, 9)

    private func n(_ w: Double, _ r: Double, _ pair: Bool = false) -> SetInput {
        SetInput(weight: .number(w), pair: pair, count: r)
    }

    private func next(_ last: String, _ today: [SetInput], name: String = "Bench", effort: Effort = .full,
                      settings: Settings = defaultSettings, units: String = "lb") -> SetInput? {
        predictedNextSet(parseDoc("12/8/26\nPush\n\(name)-\(last)/\n"), settings, name, today: today, now, effort: effort, units: units)
    }

    func testSameWeightKeepsThePrediction() {
        XCTAssertEqual(next("275-5/255-7", []), n(275, 6))
        XCTAssertEqual(next("275-5/255-7", [n(275, 6)]), n(255, 8))
        XCTAssertEqual(next("275-5/255-7", [n(275, 2)]), n(255, 8))
    }

    func testMovesByTheSameAmount() {
        // The two pictures Henry picked this from.
        XCTAssertEqual(next("205-3/180-4", [n(210, 3)], name: "Chin Ups"), n(185, 4))
        XCTAssertEqual(next("410-5/390-6", [n(430, 5)], name: "Rows"), n(410, 6))
        XCTAssertEqual(next("275-5/255-7", [n(265, 5)]), n(245, 7))
        // Each set by the one right before it.
        XCTAssertEqual(next("275-5/275-5/275-5", [n(285, 5), n(275, 5)]), n(275, 6))
        XCTAssertEqual(next("275-5/275-5/275-5", [n(275, 5), n(225, 9)]), n(225, 5))
        XCTAssertEqual(next("62.5-5/60-5", [n(65, 5)], units: "kg"), n(62.5, 5))
    }

    func testAfterASetToFailureLastTime() {
        // It counts as one more set like the one before it: the third and fourth set here have none of their own.
        XCTAssertEqual(next("200-8/180-8/180-failure", [n(200, 9), n(180, 9)]), n(180, 9))
        XCTAssertEqual(next("200-8/180-8/180-failure", [n(200, 9), n(190, 8)]), n(190, 8))
        XCTAssertEqual(next("200-8/180-8/180-failure/180-failure", [n(200, 9), n(180, 9), n(190, 8)]), n(190, 8))
        XCTAssertNil(next("200-8/180-8/180-failure", [n(200, 9), n(190, 8)], effort: .maintain))
        XCTAssertNil(next("200-8/180-8/180-failure", [n(200, 9), n(190, 8), n(190, 8)]))
    }

    func testAlreadyMovedOnIsNotMovedTwice() {
        // 10 reps twice in a row: every set goes up 5, and today's first did.
        let doc = parseDoc("12/1/26\nPush\nBench-135-10/135-10/\n\n12/8/26\nPush\nBench-135-10/135-10/\n")
        XCTAssertEqual(predictedNextSet(doc, defaultSettings, "Bench", today: [n(140, 9)], now), n(140, 9))
        XCTAssertEqual(predictedNextSet(doc, defaultSettings, "Bench", today: [n(145, 8)], now), n(145, 10))
    }

    func testNothingToCompare() {
        XCTAssertNil(next("275-5", [n(285, 5)]))
        XCTAssertNil(predictedNextSet(parseDoc(""), defaultSettings, "Bench", today: [], now))
        XCTAssertEqual(next("max-5/275-5", [n(285, 5)]), n(275, 6))
        XCTAssertEqual(next("275-5/275-5", [SetInput(weight: .max, reps: 3)]), n(275, 6))
        // Bodyweight last time, a belt today.
        XCTAssertEqual(next("12/10", [n(45, 5)], name: "Dips"), SetInput(weight: nil, reps: 11))
        // One in each hand against a total.
        XCTAssertEqual(next("60s-10/60s-10", [n(120, 10)], name: "Incline DB"), n(60, 10, true))
        XCTAssertEqual(next("60s-8/60s-8", [n(65, 7, true)], name: "Incline DB"), n(65, 8, true))
    }

    func testNeverBelowOneStep() {
        XCTAssertEqual(next("100-5/20-12", [n(50, 5)]), n(5, 12))
    }

    func testLightDay() {
        // Last time eased is 235 and 215; today's 225 was 10 under that.
        XCTAssertEqual(next("275-5/255-7/255-7", [n(235, 5)], effort: .light), n(215, 8))
        XCTAssertEqual(next("275-5/255-7/255-7", [n(225, 5)], effort: .light), n(205, 7))
    }

    func testAssistedMovesByTheHelp() {
        XCTAssertEqual(next("50-8/60-8", [n(40, 8)], name: "Assisted Pull Ups"), n(50, 8))
        XCTAssertEqual(next("50-8/30-8", [n(10, 8)], name: "Assisted Pull Ups"), SetInput(weight: nil, reps: 8))
        XCTAssertEqual(next("20-8/40-8", [SetInput(weight: nil, reps: 8)], name: "Assisted Pull Ups"), n(20, 8))
    }

    func testRangeChange() {
        // Aimed at 6 to 10 last time, 1 to 5 from now on: compared with that set moved into the new range.
        var settings = defaultSettings
        settings.exercises["bench"] = ExerciseSetting()
        settings.exercises["bench"]?.repLow = 1
        settings.exercises["bench"]?.repHigh = 5
        settings.exercises["bench"]?.rangeChange = RangeChange(day: DayDate(year: 2026, month: 12, day: 10), from: 6...10)
        let first = next("200-8/200-8", [], settings: settings)!
        let heavier = n(first.weight!.value! + 10, 4)
        XCTAssertGreaterThan(first.weight!.value!, 200)
        XCTAssertEqual(next("200-8/200-8", [heavier], settings: settings)?.weight, heavier.weight)
    }

    // MARK: Best at a weight

    func testBestReps() {
        let doc = parseDoc("""
        11/1/26
        Push
        Bench (warm-up)-275-12/
        Bench-275-6.5/295-3/

        11/8/26
        Push (home)
        Bench-295-5/295-failure/

        11/15/26
        Push
        Bench-275-6/max-4/
        Incline DB-60s-10/60-12/

        """)
        func best(_ set: SetInput, _ name: String = "Bench") -> SetInput? { bestReps(doc, defaultSettings, name, at: set) }
        XCTAssertEqual(best(n(275, 1)), n(275, 6.5))
        XCTAssertEqual(best(n(295, 1)), n(295, 5))
        XCTAssertNil(best(n(300, 1)))
        XCTAssertNil(best(SetInput(weight: .max, reps: 1)))
        XCTAssertNil(best(SetInput(weight: nil, reps: 1)))
        XCTAssertEqual(best(n(60, 1, true), "Incline DB"), n(60, 10, true))
        XCTAssertEqual(best(n(60, 1), "Incline DB"), n(60, 12))
    }

    func testBestRepsAtAMachineIsThatPlaces() {
        let doc = parseDoc("11/1/26\nLegs\nLeg Press-400-8/\n\n11/8/26\nLegs (home)\nLeg Press-400-15/200-20/\n")
        XCTAssertEqual(bestReps(doc, defaultSettings, "Leg Press", at: n(400, 1)), n(400, 8))
        XCTAssertEqual(bestReps(doc, defaultSettings, "Leg Press", at: n(400, 1), place: .home), n(400, 15))
        XCTAssertNil(bestReps(doc, defaultSettings, "Leg Press", at: n(200, 1)))
    }

    // MARK: What the voice says

    func testRestLine() {
        XCTAssertEqual(restLine(opening: "Time's up.", exercise: "Bench", set: n(275, 5)), "Time's up. Bench. 275 for 5.")
        XCTAssertEqual(restLine(opening: "Let's go", exercise: "Bench", set: n(62.5, 1)), "Let's go. Bench. 62.5 for 1.")
        XCTAssertEqual(restLine(opening: "Go!", exercise: "Bench", set: n(135, 5), warmup: true), "Go! Bench. Warm-up, 135 for 5.")
        XCTAssertEqual(restLine(opening: "Time's up.", exercise: "Treadmill", set: nil), "Time's up. Treadmill.")
        XCTAssertEqual(restLine(opening: "Time's up.", exercise: nil, set: nil), "Time's up.")
        XCTAssertEqual(spokenSet(n(110, 5, true)), "one hundred tens for 5")
        XCTAssertEqual(spokenSet(n(60, 8, true)), "sixties for 8")
        XCTAssertEqual(spokenSet(n(65, 8, true)), "sixty-fives for 8")
        XCTAssertEqual(spokenSet(n(22.5, 8, true)), "twenty-two point fives for 8")
        XCTAssertEqual(spokenSet(SetInput(weight: nil, reps: 12)), "12 reps")
        XCTAssertEqual(spokenSet(SetInput(weight: .max, reps: 3)), "Max for 3")
    }

    func testHistoryCarriesTheNotes() {
        let text = "12/1/26\nPush\nBench-275-5/255-7/\n\n12/8/26\nPush\nBench-275-5 (paused)/255-7/ (narrow grip)\n"
        let rows = exerciseHistory(parseDoc(text), defaultSettings, "bench", now)
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows.first?.sets, [n(275, 5), n(255, 7)])
        XCTAssertEqual(rows.first?.note, "narrow grip")
        XCTAssertEqual(rows.first?.setNotes, [RecentSession.SetNote(set: n(275, 5), note: "paused")])
        XCTAssertNil(rows.last?.note)
        XCTAssertEqual(rows.last?.setNotes, [])
    }
}
