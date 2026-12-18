import XCTest

/// Phase 4 regressions: hold-to-repeat and hold-and-drag numbers, and that neither breaks scrolling, tab paging,
/// the keypad or reordering. "training" launch: 180 synthetic Push sessions, Bench Press in progress.
final class Phase4: XCTestCase {
    private var a: XCUIApplication!

    override func setUp() {
        continueAfterFailure = true
        a = XCUIApplication()
        a.launchArguments = ["training"]
        a.launch()
        sleep(2)
    }

    private var weight: XCUIElement { a.buttons["Weight"].firstMatch }
    private var reps: XCUIElement { a.buttons["Reps"].firstMatch }
    private func number(_ e: XCUIElement) -> Double {
        let text = (e.value as? String) ?? ""
        return Double(text.components(separatedBy: CharacterSet(charactersIn: "0123456789.").inverted).joined()) ?? -1
    }
    private func snap(_ name: String) {
        let t = XCTAttachment(screenshot: a.screenshot()); t.name = name; t.lifetime = .keepAlways; add(t)
    }

    @MainActor func testTapIsExactlyOneStep() {
        let before = number(reps)
        a.buttons["Increase reps"].firstMatch.tap(); sleep(1)
        XCTAssertEqual(number(reps), before + 1)
        a.buttons["Decrease reps"].firstMatch.tap(); sleep(1)
        XCTAssertEqual(number(reps), before)
    }

    @MainActor func testShortHoldIsStillOneStep() {
        let before = number(reps)
        a.buttons["Increase reps"].firstMatch.press(forDuration: 0.25); sleep(1)
        XCTAssertEqual(number(reps), before + 1)
    }

    @MainActor func testLongHoldRepeatsAndAccelerates() {
        let before = number(reps)
        a.buttons["Increase reps"].firstMatch.press(forDuration: 1.0); sleep(1)
        let short = number(reps) - before
        XCTAssertGreaterThan(short, 3, "a 1 s hold should repeat")
        let mid = number(reps)
        a.buttons["Increase reps"].firstMatch.press(forDuration: 2.5); sleep(1)
        let long = number(reps) - mid
        XCTAssertGreaterThan(long, short * 2, "repeat should speed up")
        a.buttons["Decrease reps"].firstMatch.press(forDuration: 6); sleep(1)
        XCTAssertEqual(number(reps), 1, "minimum not respected")
    }

    @MainActor func testWeightHoldUsesTheUnitStep() {
        let before = number(weight)
        a.buttons["Increase weight"].firstMatch.press(forDuration: 0.9); sleep(1)
        let after = number(weight)
        XCTAssertGreaterThan(after, before)
        XCTAssertEqual(after.truncatingRemainder(dividingBy: 5), 0, accuracy: 0.001, "lb step is 5")
    }

    @MainActor func testHoldAndDragUpThenBackToStart() {
        let start = number(weight)
        let from = weight.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5))
        from.press(forDuration: 0.6, thenDragTo: weight.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: -1.5)),
                   withVelocity: .init(rawValue: 150), thenHoldForDuration: 0.3)
        sleep(1)
        let up = number(weight)
        XCTAssertGreaterThan(up, start, "drag up did not raise the weight")
        XCTAssertFalse(a.buttons["Done"].exists, "keypad opened after a drag")
        snap("after-drag-up")
        // Down past the start: lower than where it began.
        from.press(forDuration: 0.6, thenDragTo: weight.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 2)),
                   withVelocity: .init(rawValue: 150), thenHoldForDuration: 0.3)
        sleep(1)
        XCTAssertLessThan(number(weight), up)
    }

    @MainActor func testQuickVerticalDragOnANumberScrolls() {
        let start = number(weight)
        let top = weight.frame.minY
        weight.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.02, thenDragTo: weight.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: -2.5)),
                   withVelocity: .init(rawValue: 1200), thenHoldForDuration: 0)
        sleep(1)
        XCTAssertEqual(number(weight), start, "a scroll changed the weight")
        XCTAssertLessThan(weight.frame.minY, top, "a drag starting on the number did not scroll")
    }

    @MainActor func testQuickSidewaysDragOnANumberPagesTabs() {
        let start = number(reps)
        reps.coordinate(withNormalizedOffset: .init(dx: 0.2, dy: 0.5))
            .press(forDuration: 0.02, thenDragTo: a.coordinate(withNormalizedOffset: .init(dx: 0.02, dy: reps.frame.midY / a.frame.height)),
                   withVelocity: .init(rawValue: 1200), thenHoldForDuration: 0)
        sleep(1)
        XCTAssertTrue(a.tabBars.buttons["History"].isSelected || a.tabBars.buttons["Today"].isSelected)
        a.tabBars.buttons["Workout"].tap(); sleep(1)
        XCTAssertEqual(number(reps), start)
    }

    @MainActor func testSidewaysDriftDuringAdjustmentNeverChangesTabs() {
        let from = reps.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5))
        from.press(forDuration: 0.6, thenDragTo: reps.coordinate(withNormalizedOffset: .init(dx: -1.5, dy: -0.5)),
                   withVelocity: .init(rawValue: 300), thenHoldForDuration: 0.2)
        sleep(1)
        XCTAssertTrue(a.tabBars.buttons["Workout"].isSelected, "a hold-and-drag changed tabs")
    }

    @MainActor func testTapOnTheNumberStillOpensTheKeypad() {
        weight.tap(); sleep(1)
        XCTAssertTrue(a.buttons["Done"].firstMatch.exists || a.buttons["Log set"].firstMatch.exists)
        snap("keypad")
    }

    @MainActor func testBackgroundingDuringAHoldStopsTheRepeat() {
        let plus = a.buttons["Increase reps"].firstMatch
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.8) { XCUIDevice.shared.press(.home) }
        plus.press(forDuration: 1.2)
        sleep(1)
        a.activate(); sleep(2)
        let settled = number(reps)
        sleep(2)
        XCTAssertEqual(number(reps), settled, "repeat kept running after backgrounding")
    }
}
