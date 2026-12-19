import XCTest

/// Phase 2 regressions: the contextual Workout tab, name-swipe ownership, scrolling on cards, state kept across
/// tabs. Runs against the synthetic "training" launch (180 generated Push sessions, Bench Press in progress).
/// Never run against a real log: trace.py swaps the log for synthetic data in a temporary copy.
final class Phase2: XCTestCase {
    private var a: XCUIApplication!

    override func setUp() {
        continueAfterFailure = true
        a = XCUIApplication()
        a.launchArguments = ["training"]
        a.launch()
        sleep(2)
    }

    private func tab(_ name: String) -> XCUIElement { a.tabBars.buttons[name] }
    private func snap(_ name: String) {
        let t = XCTAttachment(screenshot: a.screenshot()); t.name = name; t.lifetime = .keepAlways; add(t)
    }
    private func p(_ x: Double, _ y: Double) -> XCUICoordinate { a.coordinate(withNormalizedOffset: .init(dx: x, dy: y)) }
    private var exerciseName: XCUIElement { a.staticTexts["Bench Press"].firstMatch }
    private var weight: XCUIElement { a.buttons["Weight"].firstMatch }
    private var reps: XCUIElement { a.buttons["Reps"].firstMatch }

    /// Start opens Workout; the tab sits after Today; the bar stays visible while logging.
    @MainActor func testWorkoutTabAppearsAndIsSelected() {
        XCTAssertTrue(tab("Workout").waitForExistence(timeout: 5))
        XCTAssertTrue(tab("Workout").isSelected)
        XCTAssertTrue(a.tabBars.firstMatch.isHittable, "tab bar hidden while logging")
        let order = a.tabBars.buttons.allElementsBoundByIndex.map(\.label)
        XCTAssertEqual(order, ["Today", "Workout", "History", "Progress", "Settings"])
        snap("workout-tab")
    }

    /// Today during a session shows In progress and Back to workout, which returns to the same exercise.
    @MainActor func testTodayShowsResumeAndReturns() {
        tab("Today").tap(); sleep(1)
        XCTAssertTrue(a.staticTexts["In progress"].exists || a.staticTexts.containing(NSPredicate(format: "label BEGINSWITH 'In progress'")).firstMatch.exists)
        let back = a.buttons.containing(NSPredicate(format: "label BEGINSWITH 'Back to workout'")).firstMatch
        XCTAssertTrue(back.exists)
        snap("today-during-session")
        back.tap(); sleep(1)
        XCTAssertTrue(tab("Workout").isSelected)
        XCTAssertTrue(exerciseName.exists)
    }

    /// The working-set draft, selected exercise and a running rest survive every tab.
    @MainActor func testStateSurvivesEveryTab() {
        let plus = a.buttons["Increase weight"].firstMatch
        XCTAssertTrue(plus.waitForExistence(timeout: 5))
        plus.tap(); plus.tap()
        a.buttons["Increase reps"].firstMatch.tap()
        let draftWeight = weight.value as? String
        let draftReps = reps.value as? String
        for name in ["Today", "History", "Progress", "Settings", "Workout"] { tab(name).tap(); sleep(1) }
        XCTAssertEqual(weight.value as? String, draftWeight)
        XCTAssertEqual(reps.value as? String, draftReps)
        XCTAssertTrue(exerciseName.exists)

        a.buttons["Log set"].firstMatch.tap(); sleep(1)
        let rest = a.buttons["Rest timer"].firstMatch
        if rest.exists {
            let before = rest.value as? String
            tab("History").tap(); sleep(3)
            tab("Workout").tap(); sleep(1)
            XCTAssertTrue(rest.exists, "rest countdown lost across tabs")
            XCTAssertNotEqual(rest.value as? String, before, "rest countdown restarted or froze")
        }
        snap("state-after-tabs")
    }

    /// A sideways swipe in the empty space right of the name changes tabs, never the exercise.
    @MainActor func testSwipeBesideTheNamePagesTabs() {
        let frame = exerciseName.frame
        let y = frame.midY / a.frame.height
        let start = min(0.95, (frame.maxX + 40) / a.frame.width)
        p(start, y).press(forDuration: 0.04, thenDragTo: p(0.98, y), withVelocity: .init(rawValue: 900), thenHoldForDuration: 0)
        sleep(1)
        XCTAssertTrue(tab("Today").isSelected, "swipe right from Workout should land on Today")
        tab("Workout").tap(); sleep(1)
        XCTAssertTrue(exerciseName.exists, "exercise changed by a swipe that started beside the name")
    }

    /// A sideways swipe that starts on the name changes the exercise and stays on Workout.
    @MainActor func testSwipeOnTheNameChangesExercise() {
        let name = exerciseName
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.04, thenDragTo: name.coordinate(withNormalizedOffset: .init(dx: -1.5, dy: 0.5)),
                   withVelocity: .init(rawValue: 900), thenHoldForDuration: 0)
        sleep(1)
        XCTAssertTrue(tab("Workout").isSelected)
        XCTAssertFalse(a.staticTexts["Bench Press"].firstMatch.isHittable && a.staticTexts["Bench Press"].frame.minY < 200,
                       "exercise did not change")
        snap("name-swipe")
    }

    /// A tab swipe that starts mid-screen (on a tile) never changes the exercise.
    @MainActor func testTabSwipeFromTilesKeepsExercise() {
        let tile = weight
        XCTAssertTrue(tile.waitForExistence(timeout: 5))
        tile.coordinate(withNormalizedOffset: .init(dx: 0.2, dy: 0.5))
            .press(forDuration: 0.04, thenDragTo: p(0.98, tile.frame.midY / a.frame.height),
                   withVelocity: .init(rawValue: 1100), thenHoldForDuration: 0)
        sleep(1)
        tab("Workout").tap(); sleep(1)
        XCTAssertTrue(exerciseName.exists)
        XCTAssertFalse(a.otherElements["Keypad"].exists)
    }

    /// Vertical drags that start on the weight tile and on the exercise list scroll the screen.
    @MainActor func testScrollStartsOnCards() {
        let tile = weight
        XCTAssertTrue(tile.waitForExistence(timeout: 5))
        let top = exerciseName.frame.minY
        tile.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.02, thenDragTo: tile.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: -2.5)),
                   withVelocity: .init(rawValue: 1200), thenHoldForDuration: 0)
        sleep(1)
        XCTAssertLessThan(exerciseName.frame.minY, top, "drag starting on the weight tile did not scroll")
        XCTAssertTrue(tab("Workout").isSelected)
        snap("scrolled-from-tile")

        // Now start on an exercise row in the list (it reorders only after a still hold).
        let row = a.buttons.containing(NSPredicate(format: "label BEGINSWITH 'Squat'")).firstMatch
        if row.exists {
            let rowTop = row.frame.minY
            row.coordinate(withNormalizedOffset: .init(dx: 0.4, dy: 0.5))
                .press(forDuration: 0.02, thenDragTo: row.coordinate(withNormalizedOffset: .init(dx: 0.4, dy: 3)),
                       withVelocity: .init(rawValue: 1200), thenHoldForDuration: 0)
            sleep(1)
            XCTAssertGreaterThan(row.frame.minY, rowTop, "drag starting on an exercise row did not scroll")
            XCTAssertTrue(exerciseName.exists, "a scroll on a row selected it")
        }
    }

    /// Repeat-tapping Workout returns to the top.
    @MainActor func testRepeatTapScrollsToTop() {
        let top = exerciseName.frame.minY
        a.swipeUp(); sleep(1)
        tab("Workout").tap(); sleep(1)
        XCTAssertEqual(exerciseName.frame.minY, top, accuracy: 2)
    }

    /// Finish removes the Workout tab and lands on Today.
    @MainActor func testFinishRemovesTheTab() {
        a.buttons["Log set"].firstMatch.tap(); sleep(1)
        a.buttons["Finish workout"].firstMatch.tap(); sleep(1)
        if a.buttons["Finish workout"].firstMatch.exists { a.buttons["Finish workout"].firstMatch.tap() }
        sleep(2)
        snap("after-finish")
        XCTAssertFalse(tab("Workout").exists)
        XCTAssertTrue(tab("Today").isSelected)
    }
}
