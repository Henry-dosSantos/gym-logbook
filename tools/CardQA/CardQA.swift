import XCTest

/// Temporary: screenshots of the cards that replaced system sheets and menus (PR 77).
final class CardQA: XCTestCase {
    let app = XCUIApplication()
    var n = 0
    var prefix: String { ProcessInfo.processInfo.environment["PREFIX"] ?? "phone" }

    override func setUp() {
        continueAfterFailure = true
        try? FileManager.default.createDirectory(atPath: "/tmp/cardshots", withIntermediateDirectories: true)
    }

    func shot(_ name: String) {
        n += 1
        let png = XCUIScreen.main.screenshot().pngRepresentation
        let path = "/tmp/cardshots/\(prefix)-\(String(format: "%02d", n))-\(name).png"
        do { try png.write(to: URL(fileURLWithPath: path)) } catch { print("QA shot failed \(path) \(error)") }
        print("QA shot \(path)")
    }

    func pause(_ s: Double = 0.9) { Thread.sleep(forTimeInterval: s) }

    func find(_ label: String, wait: Double = 3) -> XCUIElement? {
        let p = NSPredicate(format: "label BEGINSWITH[c] %@", label)
        let buttons = app.buttons.matching(p)
        if buttons.firstMatch.waitForExistence(timeout: wait) {
            // Skip a card's full-screen backdrop (also labelled Close).
            if let b = buttons.allElementsBoundByIndex.first(where: { $0.frame.height < 300 }) { return b }
        }
        let t = app.staticTexts.matching(p).firstMatch
        if t.exists { return t }
        let o = app.otherElements.matching(p).firstMatch
        if o.exists { return o }
        print("QA MISSING \(label)")
        return nil
    }

    @discardableResult
    func tap(_ label: String, wait: Double = 3) -> Bool {
        guard let e = find(label, wait: wait) else { return false }
        if e.isHittable { e.tap() } else { e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        print("QA tapped \(label)")
        pause()
        return true
    }

    @discardableResult
    func hold(_ label: String, wait: Double = 3) -> Bool {
        guard let e = find(label, wait: wait) else { return false }
        e.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5)).press(forDuration: 0.8)
        print("QA held \(label)")
        pause(1.1)
        return true
    }

    func dump(_ title: String) {
        print("QA DUMP \(title)")
        var count = 0
        for line in app.debugDescription.split(separator: "\n") where line.contains("Button") || line.contains("StaticText") || line.contains("TextField") {
            print("QA   " + String(line.trimmingCharacters(in: .whitespaces).prefix(170)))
            count += 1
            if count > 90 { break }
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

    func back() { if !tap("Back", wait: 1) { app.swipeRight(); pause() } }

    func testCards() {
        app.launch()
        pause(4)
        let skip = app.buttons["Skip"]
        if skip.waitForExistence(timeout: 3) { skip.tap(); pause(1.5) }
        allowAlerts()

        // Progress: hold a group header, the organizer in its three forms.
        tab("progress", 2)
        shot("progress")
        if tap("Chest", wait: 1) { pause() }  // the first group starts open: close it
        if hold("Chest") { shot("progress-group-hold") } else { dump("progress") }
        if tap("Add exercises", wait: 2) {
            pause(1); shot("organizer-add")
            let field = app.textFields.firstMatch
            if field.exists { field.tap(); field.typeText("press"); pause(); shot("organizer-add-search") }
            if let b = find("Leg Press", wait: 1) { b.tap(); pause(); shot("organizer-add-picked") }
            tap("Close")
        }
        if hold("Chest") { tap("Edit pins", wait: 2); pause(1); shot("organizer-pins"); tap("Close") }
        // The hold must not also toggle the group: still closed here.
        shot("progress-after-holds")
        if !app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@", "Actions for")).firstMatch.exists { tap("Chest", wait: 1) }
        if tap("Actions for", wait: 2) { tap("Groups", wait: 2); pause(1); shot("organizer-groups"); tap("Close") }

        // Settings > Schedule: the weekday card.
        tab("settings", 3)
        shot("settings")
        if !tap("Schedule", wait: 2) { dump("settings") }
        do {
            pause(1)
            tap("Weekly", wait: 2)
            pause(1)
            dump("schedule")
            if tap("Monday", wait: 2) { pause(0.6); shot("settings-weekday-card"); tap("Cancel", wait: 1) } else { dump("schedule") }
            back()
        }

        // Today: plan editor options and rep range.
        tab("today", 0)
        shot("today")
        if tap("Train anyway", wait: 1) { pause(1); shot("train-today-card"); tap("Keep rest day", wait: 1) }
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.55)).tap(); pause()
        if tap("Edit plan", wait: 2) {
            pause(1)
            tap("Deadlift,", wait: 2)
            pause(0.8)
            shot("plan-editor-expanded")
            if tap("Options for", wait: 2) {
                pause(0.6); shot("plan-exercise-options")
                if tap("Rep range", wait: 2) { pause(0.8); shot("plan-rep-range") }
                tap("Cancel", wait: 1)
            } else { dump("plan editor") }
            pause()
            if !tap("Close", wait: 1) { tap("Cancel", wait: 1) }
            tap("Discard", wait: 1)
        } else { dump("today") }

        // A workout: picker hold, then a warm-up's hold.
        tab("today", 0)
        tap("Train anyway", wait: 1)
        tap("Start ", wait: 2)
        pause(1.5)
        allowAlerts()
        if tap("Deadlift", wait: 2) {
            pause(1)
            shot("picker")
            if hold("Bench Press") { shot("picker-hold-options"); if tap("Rename", wait: 1) { pause(0.8); shot("picker-rename-swap") }; tap("Cancel", wait: 1) }
            if !tap("Close", wait: 1) { app.swipeDown(); pause() }
        }
        if tap("Warm-up", wait: 2) {
            tap("Log warm-up", wait: 2)
            pause(1)
            if hold("Warm-up,", wait: 2) { shot("warmup-hold-options"); tap("Cancel", wait: 1) } else { dump("warm-up") }
            tap("Done warming up", wait: 1)
        }
    }

    /// The cooldown routine's ring, opened with the debug hook.
    func testCooldown() {
        app.launchArguments = ["-qaCooldown"]
        app.launch()
        pause(4)
        let skip = app.buttons["Skip"]
        if skip.waitForExistence(timeout: 2) { skip.tap(); pause(1.5) }
        if tap("Stretching", wait: 3) {
            tap("Start", wait: 2)
            pause(4)
            shot("cooldown-ring")
        } else { dump("cooldown") }
    }
}
