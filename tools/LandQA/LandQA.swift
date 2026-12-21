import XCTest

/// Landscape screenshots (tools/LandQA/run-ci.sh): every tab, an exercise chart and a workout, with the phone turned
/// both ways. Not a pass/fail check: the pictures go into the job log for a person to look at.
final class LandQA: XCTestCase {
    private let app = XCUIApplication()
    private var n = 0
    private var prefix: String { ProcessInfo.processInfo.environment["QA_PREFIX"] ?? "phone" }

    private func shot(_ name: String) {
        let dir = "/tmp/landqa/shots"
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let path = "\(dir)/\(prefix)-\(String(format: "%02d", n))-\(name).png"
        n += 1
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: path))
        print("QA shot \(path) screen \(Int(app.frame.width))x\(Int(app.frame.height))")
    }

    private func tab(_ id: String) {
        let t = app.buttons["tab.\(id)"]
        if t.waitForExistence(timeout: 5) { t.tap() } else { print("QA no tab \(id)") }
        sleep(2)
    }

    private func tapFirst(_ labels: [String]) -> Bool {
        for label in labels {
            let b = app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@", label)).firstMatch
            if b.waitForExistence(timeout: 2) && b.isHittable { b.tap(); sleep(2); return true }
        }
        print("QA none of \(labels)")
        return false
    }

    func testLandscape() {
        continueAfterFailure = true
        app.launch()
        _ = app.buttons["tab.today"].waitForExistence(timeout: 60)
        sleep(3)
        shot("portrait-today")
        XCUIDevice.shared.orientation = .landscapeLeft
        sleep(3)
        shot("today")
        app.swipeUp(velocity: .slow); sleep(1); shot("today-scrolled"); app.swipeDown(velocity: .fast); sleep(1)
        tab("history"); shot("history")
        app.swipeUp(velocity: .slow); sleep(1); shot("history-scrolled")
        tab("progress"); shot("progress")
        app.swipeUp(velocity: .slow); sleep(1); shot("progress-scrolled"); app.swipeDown(velocity: .fast); sleep(1)
        if tapFirst(["Bench", "Squats", "RDLs"]) {
            sleep(1); shot("chart")
            _ = tapFirst(["Close", "Back"])
        }
        tab("settings"); shot("settings")
        app.swipeUp(velocity: .slow); sleep(1); shot("settings-scrolled")
        tab("today")
        if tapFirst(["Start ", "Continue workout", "New workout"]) {
            let field = app.textFields.firstMatch
            if field.waitForExistence(timeout: 1.5) { field.tap(); field.typeText("Push"); _ = tapFirst(["Start"]) }
            shot("workout-start")
            if tapFirst(["Choose exercise"]) { _ = tapFirst(["Bench"]); sleep(1) }
            shot("workout")
            app.swipeUp(velocity: .slow); sleep(1); shot("workout-scrolled"); app.swipeDown(velocity: .fast); sleep(1)
            tab("today"); shot("today-during")
        }
        XCUIDevice.shared.orientation = .landscapeRight
        sleep(3)
        shot("today-turned-other-way")
        tab("history"); shot("history-turned-other-way")
        XCUIDevice.shared.orientation = .portrait
        sleep(3)
        shot("portrait-back")
    }
}
