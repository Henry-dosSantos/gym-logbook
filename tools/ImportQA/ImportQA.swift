import XCTest

/// A Strong-style file (pasted, which reads the same as a file) imported into an empty log and into one that already
/// has a workout on one of its days; then the plank, carry and run in History, and fixing the plank's seconds.
final class ImportQA: XCTestCase {
    private let app = XCUIApplication()
    private var n = 0
    private var env: [String: String] { ProcessInfo.processInfo.environment }

    private func shot(_ name: String) {
        let file = String(format: "%@-%02d-%@", env["QA_PREFIX"] ?? "x", n, name)
        n += 1
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(env["QA_SHOTS"] ?? "/tmp")/\(file).png"))
    }

    private func dump(_ why: String) {
        print("QA stuck at \(why): " + app.buttons.allElementsBoundByIndex.prefix(60).map { $0.label.prefix(50) }.joined(separator: " | "))
        shot("stuck")
    }

    private func find(_ label: String) -> XCUIElement? {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@ OR identifier == %@", label, label))
            .allElementsBoundByIndex.last(where: { $0.isHittable && $0.frame.height < app.frame.height * 0.8 })
    }

    @discardableResult
    private func tap(_ label: String, wait: Double = 4) -> Bool {
        let end = Date().addingTimeInterval(wait)
        repeat {
            if let b = find(label) { b.tap(); usleep(1_300_000); return true }
            usleep(300_000)
        } while Date() < end
        dump(label); return false
    }

    private func reach(_ label: String) -> Bool {
        for _ in 0..<8 {
            if let b = find(label), b.frame.midY > 70, b.frame.midY < app.frame.height - 100 { b.tap(); usleep(1_500_000); return true }
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.75))
            from.press(forDuration: 0.02, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.4)),
                       withVelocity: .default, thenHoldForDuration: 0.1)
            usleep(500_000)
        }
        dump(label); return false
    }

    func testImport() throws {
        continueAfterFailure = true
        let csv = try String(contentsOfFile: env["QA_CSV"] ?? "", encoding: .utf8)
        app.launch()
        _ = app.buttons["tab.settings"].waitForExistence(timeout: 120)
        sleep(3)
        app.buttons["tab.settings"].tap(); sleep(2)
        guard reach("Your log") else { return }
        shot("your-log")
        guard reach("Import") else { return }
        shot("import")
        guard tap("Continue") else { return }
        let box = app.textViews["The chatbot's log"]
        guard box.waitForExistence(timeout: 5) else { return dump("box") }
        box.tap(); box.typeText(csv); sleep(1)
        guard tap("Review") else { return }
        shot("preview")
        if app.buttons["kg"].exists { _ = tap("kg"); shot("preview-kg"); _ = tap("lb"); _ = tap("kg") }
        app.swipeUp(); sleep(1); shot("preview-end")
        guard tap("Import") else { return }
        if app.staticTexts["Add these workouts?"].exists || app.staticTexts["Add these sessions?"].exists {
            shot("confirm")
            guard tap("Import") else { return }
        }
        sleep(2); shot("imported")
        app.buttons["tab.history"].tap(); sleep(2); shot("history")
        let day = env["QA_DAY"] ?? ""
        _ = tap(day, wait: 3); shot("history-day")
        for i in 0..<3 { app.swipeUp(); sleep(1); shot("history-down-\(i)") }
        if let plank = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '60 sec'")).allElementsBoundByIndex.first(where: \.isHittable) {
            plank.tap(); sleep(2); shot("plank-tapped")
            if app.keyboards.firstMatch.exists { app.typeText("0\n"); shot("plank-typed") }
        } else { dump("60 sec") }
        if app.buttons["Edit workout"].firstMatch.exists { app.buttons["Edit workout"].firstMatch.tap(); sleep(2); shot("edit-workout") }
    }
}
