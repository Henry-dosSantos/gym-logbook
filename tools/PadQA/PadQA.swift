import XCTest

/// Temporary: iPad screenshots of Today in each layout, plus the rail, Progress and a floating card.
final class PadQA: XCTestCase {
    var app = XCUIApplication()
    var n = 0

    override func setUp() {
        continueAfterFailure = true
        try? FileManager.default.createDirectory(atPath: "/tmp/padshots", withIntermediateDirectories: true)
    }

    func shot(_ name: String) {
        n += 1
        let png = XCUIScreen.main.screenshot().pngRepresentation
        let path = "/tmp/padshots/\(String(format: "%02d", n))-\(name).png"
        try? png.write(to: URL(fileURLWithPath: path))
        print("QA shot \(path)")
    }

    func pause(_ s: Double = 1.0) { Thread.sleep(forTimeInterval: s) }

    @discardableResult
    func tap(_ label: String, wait: Double = 3) -> Bool {
        let p = NSPredicate(format: "label BEGINSWITH[c] %@", label)
        let b = app.buttons.matching(p).firstMatch
        if b.waitForExistence(timeout: wait) {
            if b.isHittable { b.tap() } else { b.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
            print("QA tapped \(label)"); pause(); return true
        }
        print("QA MISSING \(label)")
        return false
    }

    func allowAlerts() {
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for label in ["Allow", "OK"] {
            let b = board.buttons[label]
            if b.waitForExistence(timeout: 1) { b.tap(); pause() }
        }
    }

    func rotate(_ o: UIDeviceOrientation) { XCUIDevice.shared.orientation = o; pause(1.8) }

    func launch() {
        app.terminate()
        app = XCUIApplication()
        app.launch()
        pause(3)
        let skip = app.buttons["Skip"]
        if skip.waitForExistence(timeout: 2) { skip.tap(); pause(1.5) }
    }

    func both(_ name: String) {
        shot("\(name)-portrait")
        rotate(.landscapeLeft)
        shot("\(name)-landscape")
        rotate(.portrait)
    }

    func testPad() {
        rotate(.portrait)
        launch()
        both("before")
        app.buttons["tab.progress"].tap(); pause(1.5)
        shot("progress-portrait")
        app.buttons["tab.settings"].tap(); pause(1.5)
        if tap("Light", wait: 2) {
            pause(1)
            app.buttons["tab.today"].tap(); pause(1.5)
            both("before-light")
            app.buttons["tab.settings"].tap(); pause(1.5)
            tap("Dark", wait: 2)
        }
        app.buttons["tab.today"].tap(); pause(1.5)
        if tap("Log cardio", wait: 2) {
            pause(1.2)
            shot("cardio-card")
            tap("Close", wait: 2)
            pause(1.2)
        }
        if tap("Train anyway", wait: 1) { pause(1) }
        tap("Start ")
        pause(1.5)
        allowAlerts()
        tap("Log set"); allowAlerts(); pause(1)
        tap("Log set"); pause(1)
        shot("workout-portrait")
        app.buttons["tab.today"].tap(); pause(1.5)
        both("during")
        tap("Back to workout", wait: 2)
        tap("Finish workout")
        if tap("Finish", wait: 1) { pause(2.5) }
        pause(2)
        if tap("Done", wait: 1) { pause(1.5) }
        app.buttons["tab.today"].tap(); pause(1.5)
        both("after")
    }
}
