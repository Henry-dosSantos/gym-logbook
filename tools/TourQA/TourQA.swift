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

    func skipTutorial() {
        let skip = app.buttons["Skip"]
        if skip.waitForExistence(timeout: 3) { shot("tutorial-first-page"); skip.tap(); pause(1.5) }
    }

    func rotate(_ o: UIDeviceOrientation) { XCUIDevice.shared.orientation = o; pause(1.6) }

    func closeCard() {
        if tap("Cancel", wait: 1) { return }
        if tap("Close", wait: 1) { return }
        if tap("Dismiss", wait: 1) { return }
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.06)).tap(); pause()
    }

    /// Fresh install, no log: the whole setup, the empty Home, then a first workout from nothing.
    func testFresh() {
        app.launch()
        pause(4)
        shot("setup-welcome")
        tap("Continue")
        shot("setup-history")
        dump("setup history")
        tap("Start fresh")
        for page in ["units", "split", "rest", "tracking", "look", "tour"] {
            tap("Continue")
            allowAlerts()
            shot("setup-\(page)")
            if page == "split" || page == "look" { app.swipeUp(); shot("setup-\(page)-scrolled"); app.swipeDown(); pause() }
        }
        tap("Skip the tour")
        shot("setup-tour-skip")
        tap("Start")
        pause(2.5)
        allowAlerts()
        skipTutorial()
        shot("home-empty")
        dump("home empty")
        tab("history", 1); shot("history-empty")
        tab("progress", 2); shot("progress-empty")
        tab("today", 0)
        workout("fresh")
    }

    func workout(_ tag: String) {
        if tap("Train anyway", wait: 1) { shot("\(tag)-train-anyway-sheet") }
        tap("Start ")
        pause(1.5)
        allowAlerts()
        shot("\(tag)-workout-first")
        dump("\(tag) workout first")
        if !tap("Start ", wait: 1) {
            if tap("Choose exercise", wait: 1) {
                shot("\(tag)-picker")
                dump("\(tag) picker")
                if !tap("Bench Press", wait: 2) { app.cells.firstMatch.tap(); pause() }
            }
        }
        shot("\(tag)-workout-exercise")
        tap("Log set")
        allowAlerts()
        pause(1)
        shot("\(tag)-after-log-1")
        dump("\(tag) after log")
        tap("Log set")
        shot("\(tag)-after-log-2")
        app.swipeUp()
        shot("\(tag)-workout-scrolled")
        app.swipeDown(); pause()
        if tap("Plates", wait: 1) { pause(1); shot("\(tag)-plates-card"); dump("\(tag) plates"); if tap("kg", wait: 1) { pause(1); shot("\(tag)-plates-kg") }; closeCard() }
        if tap("Weight", wait: 1) { shot("\(tag)-weight-card"); closeCard() }
        if tap("Reps", wait: 1) { shot("\(tag)-reps-card"); closeCard() }
        if tap("Rest timer", wait: 1) { shot("\(tag)-rest-card"); closeCard() }
        if tap("Workout options", wait: 1) { shot("\(tag)-options-card"); closeCard() }
        if tap("1RM calculator", wait: 1) { shot("\(tag)-calculator"); closeCard() }
        if tap("Progress for", wait: 1) { pause(1); shot("\(tag)-progress-card"); closeCard() }
        if tap("Add exercise", wait: 1) { shot("\(tag)-add-exercise"); closeCard() }
        if tap("Warm-up", wait: 1) { shot("\(tag)-warmup-mode"); tap("Done warming up", wait: 1) }
        rotate(.landscapeLeft)
        shot("\(tag)-workout-landscape")
        rotate(.portrait)
        tab("today", 0)
        shot("\(tag)-home-in-workout")
        tap("Back to workout", wait: 2)
        tap("Finish workout")
        shot("\(tag)-finish-1")
        dump("\(tag) finish")
        if tap("Finish", wait: 1) { pause(2.5); shot("\(tag)-finish-2") }
        pause(2)
        shot("\(tag)-after-finish")
        if tap("Done", wait: 1) { pause(1.5) }
        shot("\(tag)-home-finished")
    }

    func tabs(_ tag: String, deep: Bool) {
        tab("today", 0)
        shot("\(tag)-today")
        if deep {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.1)).tap(); pause()
            shot("\(tag)-today-name-menu")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.55)).tap(); pause()
            if tap("Edit plan", wait: 1) { pause(1); shot("\(tag)-plan-editor"); dump("plan editor"); closeCard(); tap("Discard", wait: 1) }
            if tap("Log cardio", wait: 1) { pause(1); shot("\(tag)-cardio-card"); closeCard() }
            rotate(.landscapeLeft); shot("\(tag)-today-landscape"); rotate(.portrait)
        }
        tab("history", 1)
        shot("\(tag)-history")
        let day = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", ", Push")).firstMatch
        if day.exists { day.tap(); pause(1); shot("\(tag)-history-day") ; app.swipeUp(); shot("\(tag)-history-day-scrolled")
            if deep, tap("Edit workout", wait: 1) { pause(1); shot("\(tag)-edit-workout"); closeCard(); tap("Discard", wait: 1) }
            app.swipeDown(); pause()
        }
        if deep { rotate(.landscapeLeft); shot("\(tag)-history-landscape"); rotate(.portrait) }
        tab("progress", 2)
        shot("\(tag)-progress")
        if deep { dump("progress") }
        if tap("Chest", wait: 1) { pause() }
        if !app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@", "Bench")).firstMatch.exists { tap("Chest", wait: 1) }
        shot("\(tag)-progress-open-group")
        if tap("Bench", wait: 2) {
            pause(1.2)
            shot("\(tag)-chart")
            if deep { dump("chart") }
            app.swipeUp(); shot("\(tag)-chart-scrolled"); app.swipeDown(); pause()
            if deep, tap("Set a goal", wait: 1) { pause(1); shot("\(tag)-goal-card"); closeCard() }
            rotate(.landscapeLeft)
            shot("\(tag)-chart-landscape")
            if deep, tap("Full screen", wait: 1) { pause(1); shot("\(tag)-chart-full"); if !tap("Exit full screen", wait: 1) { tap("Close", wait: 1) } }
            rotate(.portrait)
            if !tap("Back", wait: 1) { app.swipeRight() }
        }
        tab("settings", 3)
        shot("\(tag)-settings")
        if deep { dump("settings") }
        app.swipeUp()
        shot("\(tag)-settings-scrolled")
        if deep {
            for row in ["Backups", "Feedback", "Your log", "Apple Health", "Apple Watch", "Workout colors"] {
                if tap(row, wait: 1) { pause(1); shot("\(tag)-settings-\(row.replacingOccurrences(of: " ", with: "-"))"); if !tap("Back", wait: 1) { app.swipeRight(); pause() } }
            }
        }
        app.swipeDown(); pause()
        if deep, tap("Schedule", wait: 1) { pause(1); shot("\(tag)-settings-Schedule"); app.swipeUp(); shot("\(tag)-settings-Schedule-2"); if !tap("Back", wait: 1) { app.swipeRight(); pause() } }
    }

    /// A seeded log: every tab in depth, then a workout.
    func testSeeded() {
        app.launch()
        pause(4)
        skipTutorial()
        tabs("dark", deep: true)
        tab("today", 0)
        workout("seeded")
    }

    /// The tabs only, in Dark: the quick check after a fix.
    func testDark() {
        app.launch()
        pause(4)
        skipTutorial()
        tabs("dark", deep: false)
    }

    /// Same install in Light, then back to Dark.
    func testLight() {
        app.launch()
        pause(4)
        skipTutorial()
        tab("settings", 3)
        if tap("Light", wait: 2) {
            pause(1)
            tabs("light", deep: false)
            tab("today", 0)
            tap("Back to workout", wait: 1)
            shot("light-workout-or-home")
            tab("settings", 3)
            tap("Dark", wait: 2)
        }
    }

    /// Same install at whatever text size the shell set.
    func testBig() {
        app.launch()
        pause(4)
        skipTutorial()
        tabs("big", deep: false)
        tab("today", 0)
        shot("big-home")
        app.swipeUp(); shot("big-home-scrolled")
    }
}
