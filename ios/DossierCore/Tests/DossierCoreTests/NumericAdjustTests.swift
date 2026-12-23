import XCTest
@testable import DossierCore

final class NumericAdjustTests: XCTestCase {
    func testRepeatStartsCountableAndSpeedsUp() {
        XCTAssertEqual(repeatInterval(step: 0), 0.13, accuracy: 1e-9)
        XCTAssertEqual(repeatInterval(step: 20), 0.04, accuracy: 1e-9)
        XCTAssertEqual(repeatInterval(step: 500), 0.04, accuracy: 1e-9)
        XCTAssertEqual(repeatInterval(step: -3), 0.13, accuracy: 1e-9)
        for step in 0..<30 { XCTAssertLessThanOrEqual(repeatInterval(step: step + 1), repeatInterval(step: step)) }
        XCTAssertGreaterThanOrEqual(repeatHoldDelay, 0.35)
        XCTAssertLessThanOrEqual(repeatHoldDelay, 0.45)
    }

    func testRepeatReachesFullSpeedInAboutTwoSeconds() {
        let seconds = (0..<20).reduce(0) { $0 + repeatInterval(step: $1) }
        XCTAssertGreaterThan(seconds, 1.5)
        XCTAssertLessThan(seconds, 2.6)
    }

    func testWeightStepsFromTheStart() {
        XCTAssertEqual(dragAdjustedValue(start: 185, steps: 3, increment: 5, lower: 0, upper: 2000), 200)
        XCTAssertEqual(dragAdjustedValue(start: 185, steps: -2, increment: 5, lower: 0, upper: 2000), 175)
        XCTAssertEqual(dragAdjustedValue(start: 185, steps: 0, increment: 5, lower: 0, upper: 2000), 185)
    }

    func testKilogramStepsStayOnTheGrid() {
        var values: [Double] = []
        for steps in 1...40 { values.append(dragAdjustedValue(start: 60, steps: steps, increment: 2.5, lower: 0, upper: 1000)) }
        XCTAssertEqual(values.last, 160)
        for v in values { XCTAssertEqual((v / 2.5).rounded() * 2.5, v, accuracy: 1e-12) }
    }

    func testAnOffGridStartSnapsOnTheFirstStep() {
        XCTAssertEqual(dragAdjustedValue(start: 122, steps: 1, increment: 5, lower: 0, upper: 2000), 125)
        XCTAssertEqual(dragAdjustedValue(start: 122, steps: 2, increment: 5, lower: 0, upper: 2000), 130)
        XCTAssertEqual(dragAdjustedValue(start: 122, steps: -1, increment: 5, lower: 0, upper: 2000), 120)
        XCTAssertEqual(dragAdjustedValue(start: 122, steps: -2, increment: 5, lower: 0, upper: 2000), 115)
        XCTAssertEqual(dragAdjustedValue(start: 122, steps: 0, increment: 5, lower: 0, upper: 2000), 122)
    }

    func testButtonsGoToTheNextStep() {
        XCTAssertEqual(steppedValue(122, up: true, step: 5), 125)
        XCTAssertEqual(steppedValue(122, up: false, step: 5), 120)
        XCTAssertEqual(steppedValue(125, up: true, step: 5), 130)
        XCTAssertEqual(steppedValue(125, up: false, step: 5), 120)
        XCTAssertEqual(steppedValue(137.5, up: true, step: 2.5), 140)
        // Kept in the other unit and rounded, 100 can come back as 99.99: still on the grid.
        XCTAssertEqual(steppedValue(99.99, up: true, step: 2.5, converted: true), 102.5)
        XCTAssertEqual(steppedValue(99.99, up: true, step: 2.5), 100)
    }

    func testBoundsHold() {
        XCTAssertEqual(dragAdjustedValue(start: 3, steps: -10, increment: 1, lower: 1, upper: 100), 1)
        XCTAssertEqual(dragAdjustedValue(start: 98, steps: 10, increment: 1, lower: 1, upper: 100), 100)
        XCTAssertEqual(dragAdjustedValue(start: 30, steps: -5, increment: 15, lower: 0, upper: 5999), 0)
        XCTAssertEqual(dragAdjustedValue(start: 5, steps: -1, increment: 0, lower: 0, upper: 10), 5)
    }

    func testRestDurationsMoveInFifteenSeconds() {
        XCTAssertEqual(dragAdjustedValue(start: 90, steps: 2, increment: 15, lower: 0, upper: 5999), 120)
        XCTAssertEqual(dragAdjustedValue(start: 100, steps: 1, increment: 15, lower: 0, upper: 5999), 105)
    }

    func testDeadZoneIgnoresJitter() {
        for t in [-6.0, -3, 0, 2, 6] { XCTAssertEqual(dragStep(travel: t, current: 0), 0) }
    }

    func testStepsFollowTravel() {
        XCTAssertEqual(dragStep(travel: 6 + 14 + 3.1, current: 0), 1)
        XCTAssertEqual(dragStep(travel: 6 + 28 + 3.1, current: 0), 2)
        XCTAssertEqual(dragStep(travel: -(6 + 42 + 3.1), current: 0), -3)
    }

    func testHysteresisHoldsAStepAtItsBoundary() {
        // Just past the 1-step boundary but inside the margin: stay on 0.
        XCTAssertEqual(dragStep(travel: 6 + 14 + 1, current: 0), 0)
        // On step 1, sliding back just under the boundary keeps 1 until the margin is passed.
        XCTAssertEqual(dragStep(travel: 6 + 14 - 1, current: 1), 1)
        XCTAssertEqual(dragStep(travel: 6 + 14 - 3.5, current: 1), 0)
    }

    func testReturningToTheStartReturnsTheValue() {
        var step = 0
        for t in stride(from: 0.0, through: 120, by: 2) { step = dragStep(travel: t, current: step) }
        XCTAssertGreaterThan(step, 5)
        for t in stride(from: 120.0, through: 0, by: -2) { step = dragStep(travel: t, current: step) }
        XCTAssertEqual(step, 0)
        XCTAssertEqual(dragAdjustedValue(start: 185, steps: step, increment: 5, lower: 0, upper: 2000), 185)
    }

    func testReversingWithoutLiftingIsExact() {
        var step = 0
        for t in stride(from: 0.0, through: 80, by: 1) { step = dragStep(travel: t, current: step) }
        let up = step
        for t in stride(from: 80.0, through: -80, by: -1) { step = dragStep(travel: t, current: step) }
        XCTAssertEqual(step, -up)
    }
}
