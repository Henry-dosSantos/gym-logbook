import XCTest

/// Phase 3 regressions: warm-up edit, swipe-to-delete with Undo, and direct plan editing.
/// Warm-ups are logged in warm-up mode on the workout screen itself (no sheet): "Warm-up" switches the screen,
/// "Log warm-up" logs from the same tiles, tapping a warm-up row edits it in place ("Save warm-up" / "Cancel edit").
/// "training" launch: 180 synthetic Push sessions, Bench Press in progress. "evidence": a saved synthetic plan.
final class Phase3: XCTestCase {
    private var a: XCUIApplication!

    private func launch(_ mode: String) {
        continueAfterFailure = true
        a = XCUIApplication()
        a.launchArguments = [mode]
        a.launch()
        sleep(2)
    }
    private func snap(_ name: String) {
        let t = XCTAttachment(screenshot: a.screenshot()); t.name = name; t.lifetime = .keepAlways; add(t)
    }
    private var warmups: XCUIElementQuery { a.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Warm-up,'")) }

    private func logWarmup() {
        if !a.buttons["Log warm-up"].firstMatch.exists { a.buttons["Warm-up"].firstMatch.tap(); sleep(1) }
        a.buttons["Log warm-up"].firstMatch.tap(); sleep(1)
    }

    /// Warm-up mode keeps the layout: the same tiles, and the warm-up button sits where Log set was.
    @MainActor func testWarmupModeReplacesTheSheet() {
        launch("training")
        let log = a.buttons["Log set"].firstMatch
        XCTAssertTrue(log.waitForExistence(timeout: 5))
        let frame = log.frame
        a.buttons["Warm-up"].firstMatch.tap(); sleep(1)
        let warm = a.buttons["Log warm-up"].firstMatch
        XCTAssertTrue(warm.exists)
        XCTAssertFalse(a.buttons["Log set"].exists)
        XCTAssertEqual(warm.frame.midY, frame.midY, accuracy: 4, "the button moved")
        XCTAssertTrue(a.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'WARM\u{2011}UP'")).firstMatch.exists)
        snap("warmup-mode")
        warm.tap(); sleep(1)
        XCTAssertEqual(warmups.count, 1)
        XCTAssertTrue(a.buttons["Log warm-up"].exists, "warm-up mode ended after one warm-up")
        a.buttons["Done warming up"].firstMatch.tap(); sleep(1)
        XCTAssertTrue(a.buttons["Log set"].exists)
    }

    @MainActor func testEditAWarmupOnce() {
        launch("training")
        logWarmup()
        XCTAssertEqual(warmups.count, 1)
        let rest = a.buttons["Rest timer"].firstMatch
        let restBefore = rest.exists ? rest.value as? String : nil
        warmups.element(boundBy: 0).tap(); sleep(1)
        XCTAssertTrue(a.buttons["Save warm-up"].exists)
        XCTAssertFalse(a.buttons["Log warm-up"].exists)
        a.buttons["Increase reps"].firstMatch.tap()
        a.buttons["Increase weight"].firstMatch.tap()
        snap("edit-in-place")
        a.buttons["Save warm-up"].firstMatch.tap(); sleep(1)
        XCTAssertTrue(a.buttons["Log set"].exists, "saving one warm-up stayed in warm-up mode")
        XCTAssertEqual(warmups.count, 1, "editing appended a warm-up")
        if let restBefore { XCTAssertNotEqual(rest.value as? String, restBefore, "rest froze") }
        // Working-set draft untouched.
        XCTAssertTrue(a.buttons["Weight"].firstMatch.exists)
    }

    @MainActor func testCancelEditingChangesNothing() {
        launch("training")
        logWarmup()
        let before = warmups.element(boundBy: 0).label
        warmups.element(boundBy: 0).tap(); sleep(1)
        a.buttons["Increase reps"].firstMatch.tap()
        a.buttons["Cancel edit"].firstMatch.tap(); sleep(1)
        XCTAssertEqual(warmups.element(boundBy: 0).label, before)
    }

    @MainActor func testEditTheMiddleOfIdenticalWarmups() {
        launch("training")
        logWarmup(); logWarmup(); logWarmup()
        XCTAssertEqual(warmups.count, 3)
        let same = warmups.element(boundBy: 0).label
        warmups.element(boundBy: 1).tap(); sleep(1)
        a.buttons["Increase weight"].firstMatch.tap()
        a.buttons["Save warm-up"].firstMatch.tap(); sleep(1)
        XCTAssertEqual(warmups.element(boundBy: 0).label, same)
        XCTAssertNotEqual(warmups.element(boundBy: 1).label, same)
        XCTAssertEqual(warmups.element(boundBy: 2).label, same)
    }

    @MainActor func testSwipeRevealCancelDeleteAndUndo() {
        launch("training")
        logWarmup(); logWarmup()
        let row = warmups.element(boundBy: 0)
        let start = row.coordinate(withNormalizedOffset: .init(dx: 0.8, dy: 0.5))
        // Reveal, then swipe back: nothing deleted, still on Workout.
        start.press(forDuration: 0.02, thenDragTo: row.coordinate(withNormalizedOffset: .init(dx: 0.55, dy: 0.5)))
        sleep(1)
        XCTAssertTrue(a.buttons["Delete warm-up"].firstMatch.exists)
        snap("delete-revealed")
        row.coordinate(withNormalizedOffset: .init(dx: 0.4, dy: 0.5))
            .press(forDuration: 0.02, thenDragTo: row.coordinate(withNormalizedOffset: .init(dx: 0.95, dy: 0.5)))
        sleep(1)
        XCTAssertEqual(warmups.count, 2)
        XCTAssertTrue(a.tabBars.buttons["Workout"].isSelected, "revealing Delete changed tabs")
        // Full swipe deletes; Undo restores it in place.
        let first = warmups.element(boundBy: 0).label
        start.press(forDuration: 0.02, thenDragTo: row.coordinate(withNormalizedOffset: .init(dx: -0.3, dy: 0.5)),
                    withVelocity: .init(rawValue: 1500), thenHoldForDuration: 0)
        sleep(1)
        XCTAssertEqual(warmups.count, 1)
        a.buttons["Undo"].firstMatch.tap(); sleep(1)
        XCTAssertEqual(warmups.count, 2)
        XCTAssertEqual(warmups.element(boundBy: 0).label, first)
    }

    @MainActor func testVerticalDragOnAWarmupScrolls() {
        launch("training")
        logWarmup()
        let row = warmups.element(boundBy: 0)
        let top = row.frame.minY
        row.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.02, thenDragTo: row.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: -4)),
                   withVelocity: .init(rawValue: 1200), thenHoldForDuration: 0)
        sleep(1)
        XCTAssertEqual(warmups.count, 1, "a scroll deleted a warm-up")
        XCTAssertLessThan(row.frame.minY, top, "a drag starting on a warm-up did not scroll")
        XCTAssertFalse(a.buttons["Save warm-up"].exists, "a scroll opened the editor")
    }

    @MainActor func testWarmupEditSurvivesRelaunch() {
        launch("training")
        logWarmup()
        warmups.element(boundBy: 0).tap(); sleep(1)
        a.buttons["Increase reps"].firstMatch.tap()
        a.buttons["Save warm-up"].firstMatch.tap(); sleep(1)
        let label = warmups.element(boundBy: 0).label
        XCUIDevice.shared.press(.home); sleep(1)
        a.terminate()
        // Relaunch without the "training" bootstrap so the saved (synthetic) log is read back.
        a.launchArguments = ["relaunch"]
        a.launch(); sleep(2)
        if a.tabBars.buttons["Workout"].exists { a.tabBars.buttons["Workout"].tap(); sleep(1) }
        XCTAssertEqual(warmups.firstMatch.label, label)
    }

    @MainActor func testTapAPlannedExerciseOpensItInTheEditor() {
        launch("evidence")
        let row = a.buttons.containing(NSPredicate(format: "label BEGINSWITH 'Leg Curls'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap(); sleep(1)
        snap("plan-focus")
        XCTAssertTrue(a.navigationBars.firstMatch.exists)
        a.buttons["Cancel"].firstMatch.tap(); sleep(1)
        XCTAssertTrue(a.buttons["Edit plan"].firstMatch.exists, "Edit plan button went away")
    }
}
