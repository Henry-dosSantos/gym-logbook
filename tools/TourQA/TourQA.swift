import XCTest

/// Temporary audit tour: walks the app in the simulator and saves a screenshot of each screen to /tmp/tourshots.
final class TourQA: XCTestCase {
    let app = XCUIApplication()
    var n = 0
    var prefix: String { ProcessInfo.processInfo.environment["PREFIX"] ?? "phone" }

    override func setUp() {
        continueAfterFailure = true
        try? FileManager.default.createDirectory(atPath: "/tmp/tourshots", withIntermediateDirectories: true)
    }

    func shot(_ name: String) {
        n += 1
        let png = XCUIScreen.main.screenshot().pngRepresentation
        let path = "/tmp/tourshots/\(prefix)-\(String(format: "%02d", n))-\(name).png"
        do { try png.write(to: URL(fileURLWithPath: path)) } catch { print("QA shot failed \(path) \(error)") }
        print("QA shot \(path)")
    }

    func pause(_ s: Double = 0.9) { Thread.sleep(forTimeInterval: s) }

    @discardableResult
    func tap(_ label: String, wait: Double = 4) -> Bool {
        let p = NSPredicate(format: "label BEGINSWITH[c] %@", label)
        let b = app.buttons.matching(p).firstMatch
        if b.waitForExistence(timeout: wait) {
            if b.isHittable { b.tap() } else { b.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
            print("QA tapped button \(label)")
            pause()
            return true
        }
        let t = app.staticTexts.matching(p).firstMatch
        if t.exists { t.tap(); print("QA tapped text \(label)"); pause(); return true }
        print("QA MISSING \(label)")
        return false
    }

    func dump(_ title: String) {
        print("QA DUMP \(title)")
        var count = 0
        for line in app.debugDescription.split(separator: "\n") where line.contains("Button") || line.contains("StaticText") || line.contains("TextField") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            print("QA   " + String(trimmed.prefix(170)))
            count += 1
            if count > 110 { break }
        }
    }

    func allowAlerts() {
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for label in ["Allow", "OK", "Allow While Using App"] {
            let b = board.buttons[label]
            if b.waitForExistence(timeout: 1) { b.tap(); pause() }
        }
    }

    func tab(_ id: String, _ index: Int) {
        let b = app.buttons["tab.\(id)"]
        if b.exists { b.tap() } else {
            let bar = app.tabBars.buttons
            if bar.count > index { bar.element(boundBy: index).tap() } else { print("QA MISSING tab \(id)") }
        }
        pause(1.2)
    }

    func testTour() {
        app.launch()
        pause(4)
        shot("setup-welcome")
        for page in ["history", "units", "split", "rest", "tracking", "look", "tour"] {
            tap("Continue")
            allowAlerts()
            shot("setup-\(page)")
            if page == "look" { app.swipeUp(); shot("setup-look-scrolled") }
        }
        tap("Skip the tour")
        shot("setup-tour-skip")
        tap("Start")
        pause(2)
        allowAlerts()
        shot("home-idle")
        dump("home idle")
        // Name menu
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.12)).tap()
        pause()
        shot("home-name-menu")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.6)).tap()
        pause()
        tap("Place")
        shot("home-place-open")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75)).tap()
        pause()
        XCUIDevice.shared.orientation = .landscapeLeft
        pause(1.5)
        shot("home-idle-landscape")
        XCUIDevice.shared.orientation = .portrait
        pause(1.5)
        // Workout
        tap("Start ")
        pause(1.5)
        allowAlerts()
        shot("workout-first")
        dump("workout first")
        if !tap("Start ", wait: 1) { tap("Choose exercise", wait: 1) }
        shot("workout-exercise")
        tap("Log set")
        allowAlerts()
        shot("workout-after-log-1")
        dump("workout after log")
        tap("Log set")
        shot("workout-after-log-2")
        app.swipeUp()
        shot("workout-scrolled")
        app.swipeDown()
        pause()
        XCUIDevice.shared.orientation = .landscapeLeft
        pause(1.5)
        shot("workout-landscape")
        XCUIDevice.shared.orientation = .portrait
        pause(1.5)
        if tap("Weight", wait: 1) { shot("workout-weight-card"); dump("weight card"); if !tap("Cancel", wait: 1) { tap("Close", wait: 1) } }
        if tap("Reps", wait: 1) { shot("workout-reps-card"); if !tap("Cancel", wait: 1) { tap("Close", wait: 1) } }
        if tap("Add exercise", wait: 1) { shot("workout-picker"); dump("picker"); if !tap("Cancel", wait: 1) { tap("Close", wait: 1) } }
        shot("workout-before-finish")
        tap("Finish workout")
        shot("workout-finish-1")
        dump("finish")
        if tap("Finish", wait: 1) { shot("workout-finish-2") }
        pause(3)
        shot("after-finish")
        if tap("Done", wait: 1) { shot("after-done") }
        tabs("dark")
    }

    func tabs(_ tag: String) {
        tab("today", 0)
        shot("\(tag)-today")
        tab("history", 1)
        shot("\(tag)-history")
        app.swipeUp()
        shot("\(tag)-history-scrolled")
        app.swipeDown()
        tab("progress", 2)
        shot("\(tag)-progress")
        if tag == "dark" { dump("progress") }
        if tap("Bench", wait: 2) {
            pause(1)
            shot("\(tag)-chart")
            if tag == "dark" { dump("chart") }
            XCUIDevice.shared.orientation = .landscapeLeft
            pause(1.5)
            shot("\(tag)-chart-landscape")
            XCUIDevice.shared.orientation = .portrait
            pause(1.5)
            if !tap("Back", wait: 1) { app.swipeRight() }
        }
        tab("settings", 3)
        shot("\(tag)-settings")
        if tag == "dark" { dump("settings") }
        app.swipeUp()
        shot("\(tag)-settings-scrolled")
        app.swipeDown()
        pause()
    }

    /// Second run on the same install: whatever text size and system look the shell set, then Light from Settings.
    func testAgain() {
        app.launch()
        pause(4)
        tabs("big")
        tab("settings", 3)
        if tap("Light", wait: 2) {
            pause(1)
            tabs("light")
        }
    }
}
