import XCTest

/// Debug-only checks on the cooldown card, opened straight away with `-qaCooldown` (no workout needed).
final class CooldownQA: XCTestCase {
    private func running(_ app: XCUIApplication, _ prefix: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch
    }

    func testSkipAndBack() {
        let app = XCUIApplication()
        app.launchArguments = ["-qaCooldown"]
        app.launch()
        let stretching = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Stretching'")).firstMatch
        XCTAssertTrue(stretching.waitForExistence(timeout: 15), "cooldown menu")
        stretching.tap()
        let start = app.buttons["Start"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()
        XCTAssertTrue(running(app, "1 of").waitForExistence(timeout: 5), "first move")
        let next = app.buttons["Next move"]
        print("QA next exists=\(next.exists) hittable=\(next.isHittable) enabled=\(next.isEnabled) frame=\(next.frame)")
        next.tap()
        let second = running(app, "2 of").waitForExistence(timeout: 3)
        print("QA after Next: second=\(second)")
        XCTAssertTrue(second, "Next move")
        let back = app.buttons.matching(NSPredicate(format: "label == 'Previous move' OR label == 'Restart move'")).firstMatch
        print("QA back label=\(back.label) hittable=\(back.isHittable) enabled=\(back.isEnabled)")
        let restarting = back.label == "Restart move"
        back.tap()
        let landed = running(app, restarting ? "2 of" : "1 of").waitForExistence(timeout: 3)
        print("QA after Back (\(back.label)): landed=\(landed)")
        XCTAssertTrue(landed, "Back")
    }

    /// Opens the card and closes it with its own Close button, with pauses so a screen recording shows both.
    func testCloseSlides() {
        let app = XCUIApplication()
        app.launchArguments = ["-qaCooldown"]
        app.launch()
        // The dimmed backdrop is also a "Close" button for VoiceOver: take the card's own (the lowest one).
        XCTAssertTrue(app.buttons["Close"].firstMatch.waitForExistence(timeout: 15))
        sleep(2)
        let close = app.buttons.matching(identifier: "Close").allElementsBoundByIndex.max { $0.frame.minY < $1.frame.minY }!
        print("QA tapping Close at \(Date().timeIntervalSince1970)")
        close.tap()
        sleep(2)
        XCTAssertFalse(close.exists)
    }
}
