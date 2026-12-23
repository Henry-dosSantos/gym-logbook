import XCTest

/// Assisted pull-ups through a workout, their chart and a goal, and where Log set stands over the tab bar.
final class AssistQA: XCTestCase {
    private let app = XCUIApplication()
    private var n = 0
    private var env: [String: String] { ProcessInfo.processInfo.environment }

    private func shot(_ name: String) {
        let file = String(format: "%@-%02d-%@", env["QA_PREFIX"] ?? "x", n, name)
        n += 1
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(env["QA_SHOTS"] ?? "/tmp")/\(file).png"))
        let log = app.buttons["Log set"].firstMatch
        if log.exists {
            print("QA \(file) Log set \(log.frame.minY)-\(log.frame.maxY) tab bar \(app.tabBars.firstMatch.exists ? app.tabBars.firstMatch.frame.minY : -1) tab button \(app.buttons["tab.today"].frame.minY)")
        }
    }

    @discardableResult
    private func tap(_ label: String, wait: Double = 4) -> Bool {
        let all = app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@ OR identifier == %@", label, label))
        guard all.firstMatch.waitForExistence(timeout: wait),
              let b = all.allElementsBoundByIndex.first(where: { $0.isHittable && $0.frame.height < app.frame.height * 0.8 }) else {
            print("QA none of \(label); buttons: \(app.buttons.allElementsBoundByIndex.prefix(24).map(\.label).joined(separator: " | ").prefix(400))")
            return false
        }
        b.tap(); usleep(1_500_000); return true
    }

    private func scroll() {
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.78))
        from.press(forDuration: 0.02, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.35)),
                   withVelocity: .default, thenHoldForDuration: 0.1)
        usleep(600_000)
    }

    private func reach(_ label: String) -> Bool {
        for _ in 0..<6 {
            let all = app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@", label))
            if let b = all.allElementsBoundByIndex.first(where: {
                $0.isHittable && $0.frame.midY > 70 && $0.frame.midY < app.frame.height - 100 }) {
                b.tap(); usleep(1_800_000); return true
            }
            scroll()
        }
        print("QA did not reach \(label)"); return false
    }

    func testAssisted() {
        continueAfterFailure = true
        app.launch()
        _ = app.buttons["tab.today"].waitForExistence(timeout: 120)
        sleep(3)
        shot("today")
        // A rest day asks first ("Train anyway"), then shows the plan with its own Start.
        if tap("Train anyway", wait: 2) { shot("train-anyway") }
        guard tap("Start "), app.buttons["Log set"].firstMatch.waitForExistence(timeout: 8) else { return XCTFail("no workout") }
        sleep(1); shot("workout")
        if tap("Fill warm-up ramp") { shot("ramp"); _ = tap("Undo") }
        if tap("Rep range") { shot("range"); _ = tap("Rep range") }
        _ = tap("Log set"); shot("logged")
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons["Allow"]
        if allow.waitForExistence(timeout: 2) { allow.tap(); sleep(1); shot("logged-again") }
        _ = tap("Undo last set"); shot("undone")
        _ = tap("Log set")
        // The next exercise: a three-line name.
        app.descendants(matching: .any)["workout.exercise"].firstMatch.swipeLeft(); sleep(2)
        shot("long-name")
        _ = tap("Log set"); shot("long-name-logged")
        scroll(); shot("scrolled")
        app.buttons["tab.progress"].tap(); sleep(2); shot("progress")
        for b in app.buttons.matching(NSPredicate(format: "value ENDSWITH 'collapsed'")).allElementsBoundByIndex.reversed()
        where b.isHittable { b.tap(); usleep(900_000) }
        guard reach("Assisted Pull Ups") else { return }
        shot("chart")
        let mid = app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.45))
        mid.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.45)))
        sleep(1); shot("chart-dragged")
        guard reach("Set a goal") else { return }
        shot("goal")
        for _ in 0..<3 { _ = tap("Less weight") }
        shot("goal-less"); _ = tap("Save"); sleep(1); shot("goal-saved")
        if reach("Goal: ") {
            for _ in 0..<9 { _ = tap("Less weight", wait: 1) }
            shot("goal-none"); _ = tap("Save"); sleep(1); shot("goal-none-saved")
        }
    }
}
