import XCTest
@testable import DossierCore

final class PlatesTests: XCTestCase {
    func testManualLoadDoesNotFollowADifferentBarOrUnit() {
        let side = BuiltSide(plates: [45], unit: "lb", bar: 45, weightUnit: "lb")
        XCTAssertEqual(Plates.load(135, in: "lb", unit: "lb", bar: 35, built: side).loaded, 135)
        XCTAssertEqual(Plates.load(135, in: "kg", unit: "lb", bar: 45, built: side).loaded, 295)
        XCTAssertEqual(Plates.load(165, unit: "lb").plates, [45, 10, 5])
        XCTAssertEqual(Plates.load(260, unit: "lb").plates, [45, 45, 10, 5, 2.5])
        XCTAssertEqual(Plates.change(to: 184.99, after: [165, 185], unit: "lb")?.changes, false)
    }

    func testInvalidWeightsCannotOverflowTheLoader() {
        XCTAssertEqual(Plates.load(-Double.greatestFiniteMagnitude, unit: "lb").plates, [])
        XCTAssertEqual(Plates.load(135, unit: "lb", bar: .nan, plates: [.infinity, .nan, 45]).plates, [45])
    }

    func testStandardRacksMatchAnIndependentMinimumPlateCount() {
        // 2 racks, 4 bars and 12,500 targets each. Compare with every smaller solution,
        // including targets between two possible weights.
        for unit in ["lb", "kg"] {
            let sizes = Plates.standard(unit)
            let smallest = sizes.min()!
            let steps = sizes.map { Int($0 / smallest) }
            var minimum = [0]
            for i in 1...500 {
                minimum.append(1 + steps.filter { $0 <= i }.map { minimum[i - $0] }.min()!)
            }
            for bar in Plates.bars(unit) {
                for tenths in 0..<12_500 {
                    let load = Plates.load(bar + Double(tenths) / 10, unit: unit, bar: bar)
                    let index = tenths / Int(smallest * 20)
                    XCTAssertEqual(load.loaded, bar + 2 * smallest * Double(index))
                    // In pounds the 45 goes on first: a side of 60 to 62.5 over any 45s takes one more than it could.
                    let side = Double(index) * smallest
                    let more = unit == "lb" && side >= 60 && [15, 17.5].contains(side.truncatingRemainder(dividingBy: 45))
                    XCTAssertEqual(load.plates.count, minimum[index] + (more ? 1 : 0))
                }
            }
        }
    }

    func testPoundsExact() {
        XCTAssertEqual(Plates.load(225, unit: "lb").plates, [45, 45])
        XCTAssertEqual(Plates.load(245, unit: "lb").plates, [45, 45, 10])
        XCTAssertEqual(Plates.load(220, unit: "lb").plates, [45, 35, 5, 2.5])
        XCTAssertEqual(Plates.load(220, unit: "lb").short, 0)
    }

    func testEmptyBarAndUnderBar() {
        XCTAssertEqual(Plates.load(45, unit: "lb").plates, [])
        XCTAssertFalse(Plates.load(45, unit: "lb").underBar)
        let light = Plates.load(30, unit: "lb")
        XCTAssertEqual(light.plates, [])
        XCTAssertTrue(light.underBar)
        XCTAssertEqual(light.short, 0)
    }

    func testRoundsDownWhenNotLoadable() {
        let l = Plates.load(227, unit: "lb")
        XCTAssertEqual(l.plates, [45, 45])
        XCTAssertEqual(l.loaded, 225)
        XCTAssertEqual(l.short, 2)
    }

    func testKilograms() {
        XCTAssertEqual(Plates.load(100, unit: "kg").plates, [25, 15])
        XCTAssertEqual(Plates.load(102.5, unit: "kg").plates, [25, 15, 1.25])
        // 245 lb in kg loads 110 and is 1.13 short.
        let l = Plates.load(245 * 0.45359237, unit: "kg")
        XCTAssertEqual(l.plates, [25, 20])
        XCTAssertEqual(l.loaded, 110)
        XCTAssertEqual(l.short, 1.13, accuracy: 0.0005)
    }

    func testFloatNoise() {
        // 132.277357 is 60 kg typed in lb and back; 60 kg must still be 20 per side.
        XCTAssertEqual(Plates.load(132.277357 * 0.45359237, unit: "kg").plates, [20])
        XCTAssertEqual(Plates.load(135.0000001, unit: "lb").plates, [45])
    }

    func testNonFinite() {
        XCTAssertEqual(Plates.load(.nan, unit: "lb").plates, [])
    }

    // MARK: From one set to the next

    private func change(_ next: Double, _ done: [Double], _ unit: String = "lb") -> [[Double]]? {
        Plates.change(to: next, after: done, unit: unit).map { [$0.off, $0.on, $0.after] }
    }

    func testChangeBetweenSets() {
        XCTAssertEqual(change(385, [405]), [[45], [35], [45, 45, 45, 35]])
        XCTAssertEqual(change(275, [225, 275, 295]), [[10], [], [45, 45, 25]])
        XCTAssertEqual(change(135, [45]), [[], [45], [45]])
        XCTAssertEqual(change(45, [135]), [[45], [], []])
        XCTAssertEqual(change(100, [60], "kg"), [[], [20], [20, 20]])
    }

    func testChangesAsFewPlatesAsItCan() {
        // 185 is 45 + 25: a 10 goes on, no 35 for the 25.
        XCTAssertEqual(change(205, [185]), [[], [10], [45, 25, 10]])
        // Worked out from the bar as it stands after that.
        XCTAssertEqual(change(185, [185, 205]), [[10], [], [45, 25]])
        // As much work either way: the fewer plates on the bar.
        XCTAssertEqual(change(225, [185]), [[25], [45], [45, 45]])
        // Drawn heaviest first, whatever goes on.
        XCTAssertEqual(change(215, [195]), [[], [10], [45, 25, 10, 5]])
    }

    func testChangeOrder() {
        let steps = Plates.change(to: 385, after: [405], unit: "lb")?.steps
        XCTAssertEqual(steps?.map(\.size), [45, 45, 45, 45, 35])
        XCTAssertEqual(steps?.map(\.mark), [.stays, .stays, .stays, .off, .on])
    }

    func testChangeWithNothingToGoBy() {
        XCTAssertNil(change(225, []))
        XCTAssertNil(change(226, [225]))
        XCTAssertNil(change(30, [45]))
        XCTAssertNil(change(225, [226]))
        XCTAssertEqual(change(245, [225, 226]), [[], [10], [45, 45, 10]])
        XCTAssertEqual(Plates.change(to: 225, after: [225], unit: "lb")?.changes, false)
        XCTAssertNil(change(.infinity, [225]))
        XCTAssertNil(change(.nan, [225]))
    }

    /// Whatever the weights, the plates left on the bar make the next one, heaviest first.
    func testChangeAlwaysMakesTheWeight() {
        for (unit, step) in [("lb", 5.0), ("kg", 2.5)] {
            let bar = Plates.bar(unit)
            for a in stride(from: bar, through: 400, by: step * 3) {
                for b in stride(from: bar, through: 400, by: step) {
                    let after = Plates.change(to: b, after: [a], unit: unit)?.after ?? []
                    XCTAssertEqual(bar + 2 * after.reduce(0, +), b, accuracy: 0.001)
                    XCTAssertEqual(after, after.sorted(by: >))
                }
            }
        }
    }

    // MARK: Built by hand

    func testBuiltSideStaysAsItWasPutOn() {
        let side = BuiltSide(plates: [45, 10, 10, 5], unit: "lb", bar: 45, weightUnit: "lb", newest: 3)
        XCTAssertEqual(side.weight, 185)
        XCTAssertEqual(Plates.load(185, in: "lb", unit: "lb", bar: 45, built: side).plates, [45, 10, 10, 5])
        // Another weight typed, or the plates in kilograms: worked out again.
        XCTAssertEqual(Plates.load(225, in: "lb", unit: "lb", bar: 45, built: side).plates, [45, 45])
        XCTAssertEqual(Plates.load(185, in: "lb", unit: "kg", bar: 20, built: side).plates, [25, 5, 1.25])
        XCTAssertEqual(Plates.load(nil, in: "lb", unit: "lb", bar: 45, built: side).plates, [])
    }

    func testKilogramPlatesForAWeightInPounds() {
        for plates in [[25.0, 20], [20], [15, 1.25], [25, 25, 10, 2.5]] {
            let side = BuiltSide(plates: plates, unit: "kg", bar: 20, weightUnit: "lb")
            // Opened again later, from the weight alone.
            let later = Plates.load(side.weight, in: "lb", unit: "kg", bar: 20, built: nil)
            XCTAssertEqual(later.plates, plates)
            XCTAssertEqual(later.short, 0)
        }
        let pounds = BuiltSide(plates: [45], unit: "lb", bar: 45, weightUnit: "kg")
        XCTAssertEqual(pounds.weight, 61.23)
        XCTAssertEqual(Plates.load(61.23, in: "kg", unit: "lb", bar: 45, built: nil).plates, [45])
    }

    // MARK: The bar of an exercise

    func testAnotherBar() {
        XCTAssertEqual(Plates.load(115, unit: "lb", bar: 25).plates, [45])
        XCTAssertEqual(Plates.change(to: 135, after: [115], unit: "lb", bar: 25)?.on, [10])
        XCTAssertTrue(Plates.load(20, unit: "lb", bar: 25).underBar)
    }

    func testABarIsKeptForItsExercise() {
        let set = settingBar(defaultSettings, "EZ bar curls", 25, unit: "lb")
        XCTAssertEqual(barWeight(set, "ez bar curls", unit: "lb"), 25)
        XCTAssertEqual(barWeight(set, "EZ bar curls", unit: "kg"), 11.34)
        XCTAssertEqual(barWeight(set, "Bench", unit: "lb"), 45)
        XCTAssertEqual(settingBar(set, "EZ bar curls", 45, unit: "lb"), defaultSettings, "the usual bar leaves nothing behind")
    }

    func testOlympicBarsAreTheSameInBothUnits() {
        XCTAssertEqual(BarWeight(weight: 35, unit: "lb").weight(in: "kg"), 15)
        XCTAssertEqual(BarWeight(weight: 15, unit: "kg").weight(in: "lb"), 35)
        XCTAssertEqual(barWeight(defaultSettings, "Bench", unit: "kg"), 20)
    }
}
