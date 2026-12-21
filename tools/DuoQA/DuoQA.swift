import XCTest

/// iPhone Duo screenshots (tools/DuoQA/run.sh): every tab, an exercise chart, a workout and the main cards, in
/// whatever pose the simulator is in (closed, open, turned). Not a pass/fail check: the pictures are for a person to
/// look at. QA_PREFIX names the pose in the file names.
final class DuoQA: XCTestCase {
    private let app = XCUIApplication()
    private var n = 0
    private var prefix: String { ProcessInfo.processInfo.environment["QA_PREFIX"] ?? "duo" }
    private var dir: String { ProcessInfo.processInfo.environment["QA_SHOTS"] ?? "/tmp/duoqa/shots" }

    /// Open, a Duo lights its inner display, which is not XCUIScreen.main (that stays the dark outer one): shoot the
    /// largest screen there is. Picked once per test, so per pose.
    private lazy var screen: XCUIScreen = {
        let all = XCUIScreen.screens.map { s -> (XCUIScreen, CGFloat) in let z = s.screenshot().image.size; return (s, z.width * z.height) }
        print("QA screens \(all.map { "\($0.1)" })")
        return all.max { $0.1 < $1.1 }?.0 ?? XCUIScreen.main
    }()

    private func shot(_ name: String) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let path = "\(dir)/\(prefix)-\(String(format: "%02d", n))-\(name).png"
        n += 1
        try? screen.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: path))
        let bar = app.buttons["tab.today"]
        print("QA shot \(path) app \(Int(app.frame.width))x\(Int(app.frame.height)) tab.today \(bar.exists ? "\(bar.frame)" : "none")")
        // Where the tab bar is: the system bar's frame, and any tab button not inside it (a rail or a top bar).
        let tabs = app.tabBars
        print("QA tabbar \(name) count \(tabs.count) \(tabs.count > 0 ? "\(tabs.firstMatch.frame)" : "none") window \(page.frame)")
    }

    /// Taps a tab and waits until its button reports selected; retries the tap once. A tap that lands while the
    /// previous page is still animating can be dropped, which made earlier tours shoot History as "progress".
    private func tab(_ id: String) {
        var t = app.buttons["tab.\(id)"]
        if !t.waitForExistence(timeout: 5) {
            // A tab added later (Workout) can come without its identifier: fall back to the tab bar's label.
            // (A vertical bar is not a TabBar element, so look among all buttons, skipping page buttons by width.)
            guard let found = app.buttons.matching(NSPredicate(format: "label == %@", id.capitalized))
                .allElementsBoundByIndex.first(where: { $0.frame.width < 100 }) else {
                print("QA no tab \(id)")
                return
            }
            t = found
            print("QA tab \(id) found by label, identifier \"\(t.identifier)\"")
        }
        let selected = NSPredicate(format: "isSelected == true")
        for attempt in 1...2 {
            t.tap()
            if XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: selected, object: t)], timeout: 4) == .completed {
                sleep(1); return
            }
            print("QA tab \(id) not selected after tap \(attempt)")
        }
        sleep(1)
    }

    /// Closes the finish summary with its own Close capsule: the hittable button labelled exactly "Close" that is
    /// not the full-window backdrop, the narrowest one if there are several. Never anything labelled Cooldown. If a
    /// Cooldown sheet is up afterwards, it is closed the same way.
    private func closeSummary() {
        func tapClose() -> Bool {
            let all = app.buttons.matching(NSPredicate(format: "label == %@", "Close")).allElementsBoundByIndex
                .filter { $0.isHittable && $0.frame != app.frame && $0.frame != page.frame }
            guard let b = all.min(by: { $0.frame.width < $1.frame.width }) else { print("QA no summary Close"); return false }
            print("QA close \(b.frame)"); b.tap(); usleep(1_500_000); return true
        }
        _ = app.buttons["Close"].waitForExistence(timeout: 3)
        guard tapClose() else { return }
        if app.staticTexts["Cooldown"].exists { print("QA cooldown sheet open after Close"); _ = tapClose() }
    }

    @discardableResult
    private func tapFirst(_ labels: [String], wait: Double = 2) -> Bool {
        for label in labels {
            let all = app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@ OR identifier == %@", label, label))
            _ = all.firstMatch.waitForExistence(timeout: wait)
            // Skip the whole-window dimming layer behind a sheet (it is also a "Close" button; its centre is the sheet).
            if let b = all.allElementsBoundByIndex.first(where: { $0.isHittable && $0.frame != app.frame }) {
                b.tap(); sleep(2); return true
            }
        }
        print("QA none of \(labels)")
        return false
    }

    /// What to swipe. On the open Duo XCUIApplication's frame is the screen turned on its side (669 x 951 for a 951 x 669
    /// window), so app.swipeUp() drags sideways and nothing scrolls; the window's own frame is the right way round.
    private var page: XCUIElement { app.windows.firstMatch }

    /// One swipe down the page, then three more to its end; back to the top afterwards.
    private func scrolled(_ name: String) {
        page.swipeUp(velocity: .slow); sleep(1); shot("\(name)-scrolled")
        for _ in 0..<3 { page.swipeUp(velocity: .fast) }
        sleep(1); shot("\(name)-bottom")
        for _ in 0..<5 { page.swipeDown(velocity: .fast) }
        sleep(1)
    }

    /// QA_HINGE (degrees: 0 closed, 180 open) and QA_ORIENT (portrait, landscapeLeft, landscapeRight) set the pose
    /// through Apple's own XCUIDevice API before anything else.
    private func pose() {
        let env = ProcessInfo.processInfo.environment
        if let deg = env["QA_HINGE"].flatMap(Double.init) {
            if let h = XCUIDevice.shared.hinge { h.angle = CGFloat(deg * .pi / 180); sleep(3) } else { print("QA no hinge") }
        }
        switch env["QA_ORIENT"] {
        case "landscapeLeft": XCUIDevice.shared.orientation = .landscapeLeft; sleep(2)
        case "landscapeRight": XCUIDevice.shared.orientation = .landscapeRight; sleep(2)
        case "portrait": XCUIDevice.shared.orientation = .portrait; sleep(2)
        default: break
        }
        // Reading the hinge angle fails the test on a simulator that cannot report it, so only when one was set.
        let hinge = (env["QA_HINGE"] ?? "").isEmpty ? "not asked" : XCUIDevice.shared.hinge.map { "\($0.angle * 180 / .pi)" } ?? "none"
        print("QA pose hinge \(hinge) orientation \(XCUIDevice.shared.orientation.rawValue)")
    }

    /// The Weight tile's big number. It is adjustable (swipe up and down), so XCUITest does not list it among
    /// buttons: look at every element for the label "Weight" with a value (the card's field has no value yet).
    private func tapWeightTile() -> Bool {
        let any = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Weight'"))
        var tiles: [XCUIElement] = []
        // The tour scrolled the workout down to its exercise list; the tile is at the top.
        for _ in 0..<4 {
            _ = any.firstMatch.waitForExistence(timeout: 2)
            tiles = any.allElementsBoundByIndex.filter { e in
                guard e.isHittable, let v = e.value as? String else { return false }
                return !v.isEmpty
            }
            if !tiles.isEmpty { break }
            page.swipeDown(velocity: .fast); sleep(1)
        }
        print("QA weight tile candidates \(tiles.map { "\($0.elementType.rawValue) \($0.frame) value \($0.value ?? "")" })")
        if let t = tiles.first { t.tap(); sleep(2); return true }
        // Fallback: the barbell button beside the unit opens the same card with the bar loader.
        let tree = app.debugDescription.split(separator: "\n").filter { $0.contains("Weight") || $0.contains("Plates") || $0.contains("265") }
        print("QA no Weight tile; tree lines: \(tree.prefix(20).joined(separator: " | "))")
        return tapFirst(["Plates"])
    }

    /// Waits for the number keypad; taps the card's number field if it is not up.
    private func keypad() {
        if app.keyboards.firstMatch.waitForExistence(timeout: 3) { sleep(1); return }
        print("QA no keypad; tapping the first text field")
        app.textFields.firstMatch.tap(); _ = app.keyboards.firstMatch.waitForExistence(timeout: 3); sleep(1)
    }

    /// Frames (points) of the keypad and of every element above it, to say where a card starts and ends.
    private func frames(_ name: String) {
        let kb = app.keyboards.firstMatch
        let kbTop = kb.exists ? kb.frame.minY : app.frame.maxY
        print("QA \(name) keypad \(kb.exists ? "\(kb.frame)" : "none")")
        var top = CGFloat.infinity, bottom = CGFloat(0)
        for type in [XCUIElement.ElementType.button, .staticText, .textField, .image, .switch, .segmentedControl] {
            for e in app.descendants(matching: type).allElementsBoundByIndex where e.exists {
                let f = e.frame
                guard !f.isEmpty, f.width < app.frame.width - 1 || f.height < app.frame.height - 1, f.minY >= 0 else { continue }
                if type != .other { print("QA \(name) el \(type.rawValue) \"\(e.label)\" \(f)") }
                if f.maxY <= kbTop + 0.5, type != .other { top = min(top, f.minY); bottom = max(bottom, f.maxY) }
            }
        }
        print("QA \(name) content above keypad y \(top)...\(bottom), keypad top \(kbTop)")
    }

    /// A slow drag from Today toward History, for `run.sh swipe`, which shoots the screen with simctl while it runs.
    func testSwipe() {
        app.launch()
        _ = app.buttons["tab.today"].waitForExistence(timeout: 90)
        sleep(3)
        tab("today")
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.13))
        let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.13))
        print("QA swipe start \(Date().timeIntervalSince1970)")
        from.press(forDuration: 0.1, thenDragTo: to, withVelocity: 25, thenHoldForDuration: 3)
        print("QA swipe end \(Date().timeIntervalSince1970)")
        sleep(2)
    }

    /// The same slow drag the other way: from History back to Today.
    func testSwipeBack() {
        app.launch()
        _ = app.buttons["tab.today"].waitForExistence(timeout: 90)
        sleep(3)
        tab("history")
        sleep(1)
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.13))
        let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.13))
        print("QA swipe start \(Date().timeIntervalSince1970)")
        from.press(forDuration: 0.1, thenDragTo: to, withVelocity: 25, thenHoldForDuration: 3)
        print("QA swipe end \(Date().timeIntervalSince1970)")
        sleep(2)
    }

    /// Taps History, then Progress, then Today in the tab bar a few seconds apart, for simctl to catch a slide.
    func testTabTaps() {
        app.launch()
        _ = app.buttons["tab.today"].waitForExistence(timeout: 90)
        sleep(3)
        for id in ["history", "progress", "today", "history", "today"] {
            print("QA tap \(id) \(Date().timeIntervalSince1970)")
            app.buttons["tab.\(id)"].tap()
            sleep(3)
        }
    }

    /// Closes a keypad card with its X ("Cancel"); says so if it is still up afterwards (a later step would then
    /// shoot the card again instead of its own screen), and tries once more.
    private func closeCard(_ name: String) {
        tapFirst(["Cancel"])
        for attempt in 1...2 where app.keyboards.firstMatch.exists || app.buttons["Save"].exists {
            print("QA \(name) still open after close \(attempt); alerts \(app.alerts.count), buttons \(app.buttons.allElementsBoundByIndex.filter { $0.isHittable }.map(\.label).prefix(12))")
            if !tapFirst(["Discard", "Don't save", "Cancel"], wait: 1) { page.swipeDown(velocity: .fast); sleep(1) }
        }
    }

    /// Only the workout cards, quicker than the whole tour: start, log a set, then the Weight card and the set card.
    func testCards() {
        continueAfterFailure = true
        app.launch()
        _ = app.buttons["tab.today"].waitForExistence(timeout: 90)
        sleep(3)
        guard tapFirst(["Start ", "Continue workout", "Back to workout"]) else { return }
        sleep(1)
        if tapFirst(["Log set"]) { sleep(1) }
        if tapWeightTile() { keypad(); shot("weight-card"); frames("weight-card"); closeCard("weight-card") }
        if tapFirst(["Set 1,"]) { keypad(); shot("set-card"); frames("set-card"); closeCard("set-card") }
        shot("after-cards")
    }

    func testPose() { pose() }

    /// Today only, in its three states (before, during and after a workout): the top of the page and its very end,
    /// with element frames at both.
    func testToday() {
        continueAfterFailure = true
        app.launch()
        _ = app.buttons["tab.today"].waitForExistence(timeout: 90)
        sleep(4)
        func both(_ name: String) {
            shot(name); frames(name)
            for _ in 0..<6 { page.swipeUp(velocity: .fast) }
            sleep(2); shot("\(name)-end"); frames("\(name)-end")
            for _ in 0..<7 { page.swipeDown(velocity: .fast) }
            sleep(1)
        }
        both("today-before")
        guard tapFirst(["Start ", "Continue workout"]) else { return }
        let field = app.textFields.firstMatch
        if field.waitForExistence(timeout: 1.5) { field.tap(); field.typeText("Push"); tapFirst(["Start"]) }
        sleep(1)
        for _ in 0..<2 { if tapFirst(["Log set"]) { sleep(1) } }
        tab("today"); both("today-during")
        tab("workout")
        let finish = app.buttons["Finish workout"]
        guard finish.waitForExistence(timeout: 3) else { print("QA no Finish workout button"); return }
        finish.tap(); sleep(3)
        tapFirst(["Close", "Done"]); sleep(2)
        tab("today"); both("today-after")
    }

    /// Which way of scrolling moves Today on this pose: prints a text's frame before and after each kind of swipe.
    func testScroll() {
        app.launch()
        _ = app.buttons["tab.today"].waitForExistence(timeout: 90)
        sleep(4)
        let probe = app.staticTexts["This week"]
        func y() -> String { probe.exists ? "\(probe.frame.minY)" : "gone" }
        print("QA scroll app \(app.frame) window \(app.windows.firstMatch.frame) scrollViews \(app.scrollViews.count) start \(y())")
        app.swipeUp(velocity: .slow); sleep(1); print("QA scroll after app.swipeUp \(y())")
        app.swipeDown(velocity: .fast); sleep(1); print("QA scroll after app.swipeDown \(y())")
        app.scrollViews.firstMatch.swipeUp(velocity: .slow); sleep(1); print("QA scroll after scrollView.swipeUp \(y())")
        app.scrollViews.firstMatch.swipeDown(velocity: .fast); sleep(1); print("QA scroll after scrollView.swipeDown \(y())")
        let w = app.windows.firstMatch
        w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)).press(forDuration: 0.05, thenDragTo: w.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)))
        sleep(1); print("QA scroll after window drag \(y())")
    }

    /// What the whole tour does not reach: the Plates (bar loader) card, finishing (the completion moment and the
    /// summary) and Today afterwards. Starts the planned workout, logs two sets, then finishes.
    func testFinish() {
        continueAfterFailure = true
        app.launch()
        _ = app.buttons["tab.today"].waitForExistence(timeout: 90)
        sleep(3)
        guard tapFirst(["Start ", "Continue workout", "Back to workout"]) else { return }
        let field = app.textFields.firstMatch
        if field.waitForExistence(timeout: 1.5) { field.tap(); field.typeText("Push"); tapFirst(["Start"]) }
        sleep(1)
        print("QA finish buttons \(app.buttons.allElementsBoundByIndex.filter { $0.isHittable }.map(\.label).prefix(30))")
        for _ in 0..<2 { if tapFirst(["Log set"]) { sleep(1) } }
        // The barbell beside the Weight tile's unit.
        let plates = app.buttons["Plates"]
        if plates.waitForExistence(timeout: 3), plates.isHittable {
            plates.tap(); sleep(2); shot("bar-loader"); frames("bar-loader"); scrolled("bar-loader")
            closeCard("bar-loader")
        } else { print("QA no Plates button") }
        let finish = app.buttons["Finish workout"]
        guard finish.waitForExistence(timeout: 3) else { print("QA no Finish workout button"); return }
        finish.tap()
        // The completion moment animates: a few frames of it, then the summary once it has settled.
        usleep(300_000); shot("finish-0.3s")
        usleep(700_000); shot("finish-1s")
        sleep(2); shot("summary"); frames("summary")
        for i in 1...2 { page.swipeUp(velocity: .slow); sleep(1); shot("summary-scrolled-\(i)") }
        closeSummary()
        sleep(1)
        tab("today"); shot("today-after"); frames("today-after"); scrolled("today-after")
        page.swipeUp(velocity: .slow); sleep(1); page.swipeUp(velocity: .slow); sleep(1); shot("today-after-bottom")
    }

    func testShots() {
        continueAfterFailure = true
        pose()
        app.launch()
        _ = app.buttons["tab.today"].waitForExistence(timeout: 90)
        sleep(4)
        // A dossier:// link opened earlier by `run.sh links` can leave an "Open in Dossier?" alert up.
        let cancel = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons["Cancel"]
        if cancel.exists { cancel.tap(); sleep(1); print("QA dismissed a system alert") }
        print("QA windows \(app.windows.allElementsBoundByIndex.map { "\($0.frame)" })")
        shot("today"); frames("today"); scrolled("today")
        tab("history"); shot("history"); scrolled("history")
        if tapFirst(["Edit plan", "Plan day", "Plan"]) { shot("plan-editor"); frames("plan-editor"); tapFirst(["Cancel", "Done", "Close"]) }
        tab("progress"); shot("progress"); frames("progress"); scrolled("progress")
        if tapFirst(["Bench", "Squats", "RDLs"]) {
            sleep(1); shot("chart"); frames("chart"); scrolled("chart")
            if tapFirst(["Set a goal"]) { shot("goal"); frames("goal"); tapFirst(["Close", "Cancel"]) }
            tapFirst(["Close", "Back"])
        }
        tab("settings"); shot("settings")
        for i in 1...3 { page.swipeUp(velocity: .slow); sleep(1); shot("settings-scrolled-\(i)") }
        tab("today")
        if tapFirst(["Start ", "Continue workout", "New workout"]) {
            let field = app.textFields.firstMatch
            if field.waitForExistence(timeout: 1.5) { field.tap(); field.typeText("Push"); tapFirst(["Start"]) }
            shot("workout-start")
            if tapFirst(["Choose exercise"]) { shot("picker"); tapFirst(["Bench"]); sleep(1) }
            shot("workout"); scrolled("workout")
            let logged = tapFirst(["Log set"])
            if logged { shot("workout-rest") }
            // The two cards that stand on the keypad with the bar loader in them: the Weight card (the Weight tile)
            // and the set card (a logged set's row, "Set 1, 265 lb for 3 reps"). Before scrolling: once the workout
            // is scrolled down to its list, the tile is not found again.
            if tapWeightTile() { keypad(); shot("weight-card"); frames("weight-card"); closeCard("weight-card") }
            if tapFirst(["Set 1,"]) { keypad(); shot("set-card"); frames("set-card"); closeCard("set-card") }
            if logged { scrolled("workout-rest") }
            if tapFirst(["Plate calculator", "Bar loader", "Plates"]) { shot("bar-loader"); closeCard("bar-loader") }
            if tapFirst(["Add exercise"]) { shot("picker-add"); tapFirst(["Close", "Cancel", "Back"]) }
            tab("today"); shot("today-during"); frames("today-during"); scrolled("today-during")
            tab("workout")
            if tapFirst(["Finish"]) { shot("finish"); tapFirst(["Finish workout", "Finish", "Save"]); shot("summary"); closeSummary() }
            tab("today"); shot("today-after"); frames("today-after"); scrolled("today-after")
        }
    }
}
