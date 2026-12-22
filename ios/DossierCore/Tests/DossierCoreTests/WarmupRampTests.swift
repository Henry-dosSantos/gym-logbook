import XCTest
@testable import DossierCore

// The one-tap warm-up ramp: typed warm-ups are the truth, a recommendation only with nothing typed.

private let s = defaultSettings
private let same = WeightScale(from: "lb", to: "lb")

final class WarmupRampTests: XCTestCase {
    private func ramp(_ log: String, _ name: String, _ weight: Double, scale: WeightScale = same,
                      unit: String = "lb") -> WarmupRamp? {
        let doc = parseDoc(log)
        return warmupRamp(doc, s, name, toward: SetInput(weight: .number(weight), reps: 5),
                          before: doc.entries.count, scale: scale, unit: unit)
    }

    private func pairs(_ r: WarmupRamp?) -> [String] { r?.sets.map(\.logText) ?? [] }

    func testSameWeightCopiesTheTypedWarmupsExactly() {
        let log = "11/30\nPush\nBench (warm-up)-45-12/95-6/135-3/\nBench-185-5/185-5/\n"
        let r = ramp(log, "Bench", 185)
        XCTAssertEqual(pairs(r), ["45-12", "95-6", "135-3"])
        XCTAssertEqual(r?.source, .yours(entry: 0))
    }

    func testHeavierDayScalesTheTypedShape() {
        let log = "11/30\nPush\nBench (warm-up)-45-12/100-6/150-3/\nBench-200-5/\n"
        // 50% and 75% of 240, the bar stays the bar.
        XCTAssertEqual(pairs(ramp(log, "Bench", 240)), ["45-12", "120-6", "180-3"])
    }

    func testNewestTypedWarmupsWin() {
        let log = "11/28\nPush\nBench (warm-up)-45-10/\nBench-185-5/\n\n11/30\nPush\nBench (warm-up)-95-8/135-4/\nBench-185-5/\n"
        let r = ramp(log, "Bench", 185)
        XCTAssertEqual(pairs(r), ["95-8", "135-4"])
        XCTAssertEqual(r?.source, .yours(entry: 1))
    }

    func testWorkoutsWithoutWarmupsAreSkipped() {
        let log = "11/28\nPush\nBench (warm-up)-95-5/\nBench-185-5/\n\n11/30\nPush\nBench-185-5/\n"
        XCTAssertEqual(pairs(ramp(log, "Bench", 185)), ["95-5"])
    }

    func testTodayIsNotLearnedFrom() {
        let log = "11/30\nPush\nBench-185-5/\n\n12/2\nPush\nBench (warm-up)-60-5/\n"
        let doc = parseDoc(log)
        let r = warmupRamp(doc, s, "Bench", toward: SetInput(weight: .number(185), reps: 5), before: 1,
                           scale: same, unit: "lb")
        XCTAssertEqual(r?.source, .suggested)
    }

    func testAnotherLiftsShapeCarriesOver() {
        let log = "11/30\nLegs\nSquat (warm-up)-45-10/150-5/\nSquat-300-5/\n"
        let r = ramp(log, "Bench", 200)
        XCTAssertEqual(pairs(r), ["45-10", "100-5"])
        XCTAssertEqual(r?.source, .another(exercise: "Squat", entry: 0))
    }

    func testAnotherLiftMustUseTheSameEquipment() {
        let log = "11/30\nArms\nCable curl (warm-up)-20-15/\nCable curl-40-10/\n"
        XCTAssertEqual(ramp(log, "Bench", 200)?.source, .suggested)
    }

    func testRecommendationForABarbellLift() {
        let r = ramp("11/30\nPush\nBench-135-5/\n", "Bench", 315)
        XCTAssertEqual(r?.source, .suggested)
        XCTAssertEqual(pairs(r), ["45-10", "125-5", "190-3", "250-2"])
    }

    func testRecommendationDropsStepsTooCloseTogether() {
        XCTAssertEqual(pairs(ramp("", "Bench", 135)), ["45-10", "80-3", "110-2"])
    }

    func testRecommendationForADumbbellLift() {
        let doc = parseDoc("")
        let r = warmupRamp(doc, s, "DB press", toward: SetInput(weight: .number(60), pair: true, reps: 8),
                           before: 0, scale: same, unit: "lb")
        XCTAssertEqual(pairs(r), ["30s-10", "45s-5"])
    }

    func testNothingToWarmUpFor() {
        XCTAssertNil(ramp("", "Bench", 45))
        let doc = parseDoc("")
        XCTAssertNil(warmupRamp(doc, s, "Pull ups", toward: SetInput(weight: nil, reps: 8), before: 0,
                                scale: same, unit: "lb"))
        XCTAssertNil(warmupRamp(doc, s, "Leg press", toward: SetInput(weight: .max, reps: 8), before: 0,
                                scale: same, unit: "lb"))
    }

    func testKilogramsRoundToTwoAndAHalf() {
        let r = ramp("", "Squat", 140, unit: "kg")
        XCTAssertEqual(pairs(r), ["20-10", "55-5", "85-3", "112.5-2"])
    }

    func testLogInPoundsShownInKilograms() {
        // 225 lb typed last time = 102.06 kg shown; today 100 kg.
        let log = "11/30\nLegs\nSquat (warm-up)-45-10/135-5/\nSquat-225-5/\n"
        let r = ramp(log, "Squat", 100, scale: WeightScale(from: "lb", to: "kg"), unit: "kg")
        XCTAssertEqual(pairs(r), ["20-10", "60-5"])
    }

    func testRampedWarmupsStayOutOfTheStats() {
        var text = startDay("11/30\nPush\nBench-185-5/\n", "Push", local(2026, 12, 2, 18))
        for set in ramp(text, "Bench", 185)?.sets ?? [] {
            text = logWarmup(text, "Bench", set, s, local(2026, 12, 2, 18))
        }
        let today = parseDoc(text).entries.last!
        XCTAssertEqual(exercisesOf(today, s).first?.sets ?? [], [])
        XCTAssertFalse(todayWarmups(parseDoc(text), s, "Bench", local(2026, 12, 2, 18)).isEmpty)
    }
}
