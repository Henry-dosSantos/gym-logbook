import XCTest

/// iPhone Duo screenshots (tools/DuoQA/run.sh): every tab, an exercise chart, a workout and the main cards, in
/// whatever pose the simulator is in (closed, open, turned). Not a pass/fail check: the pictures are for a person to
/// look at. QA_PREFIX names the pose in the file names.
final class DuoQA: XCTestCase {
    private let app = XCUIApplication()
    private var n = 0
    private var prefix: String { ProcessInfo.processInfo.environment["QA_PREFIX"] ?? "duo" }
    private var dir: String { ProcessInfo.processInfo.environment["QA_SHOTS"] ?? "/tmp/duoqa/shots" }

    private func shot(_ name: String) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let path = "\(dir)/\(prefix)-\(String(format: "%02d", n))-\(name).png"
        n += 1
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: path))
        let bar = app.buttons["tab.today"]
        print("QA shot \(path) app \(Int(app.frame.width))x\(Int(app.frame.height)) tab.today \(bar.exists ? "\(bar.frame)" : "none")")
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

    private func scrolled(_ name: String) {
        app.swipeUp(velocity: .slow); sleep(1); shot("\(name)-scrolled"); app.swipeDown(velocity: .fast); sleep(1)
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

    func testPose() { pose() }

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
        shot("today"); scrolled("today")
        tab("history"); shot("history"); scrolled("history")
        if tapFirst(["Edit plan", "Plan day", "Plan"]) { shot("plan-editor"); tapFirst(["Cancel", "Done", "Close"]) }
        tab("progress"); shot("progress"); scrolled("progress")
        if tapFirst(["Bench", "Squats", "RDLs"]) {
            sleep(1); shot("chart"); scrolled("chart")
            if tapFirst(["Set a goal"]) { shot("goal"); tapFirst(["Close", "Cancel"]) }
            tapFirst(["Close", "Back"])
        }
        tab("settings"); shot("settings")
        for i in 1...3 { app.swipeUp(velocity: .slow); sleep(1); shot("settings-scrolled-\(i)") }
        tab("today")
        if tapFirst(["Start ", "Continue workout", "New workout"]) {
            let field = app.textFields.firstMatch
            if field.waitForExistence(timeout: 1.5) { field.tap(); field.typeText("Push"); tapFirst(["Start"]) }
            shot("workout-start")
            if tapFirst(["Choose exercise"]) { shot("picker"); tapFirst(["Bench"]); sleep(1) }
            shot("workout"); scrolled("workout")
            if tapFirst(["Log set"]) { shot("workout-rest") ; scrolled("workout-rest") }
            // The two cards that stand on the keypad with the bar loader in them: the Weight card (the Weight tile)
            // and the set card (a logged set's row, "Set 1, 265 lb for 3 reps").
            if tapFirst(["Weight"]) { shot("weight-card"); tapFirst(["Cancel", "Done", "Close"]) }
            if tapFirst(["Set 1,"]) { shot("set-card"); tapFirst(["Cancel", "Close"]) }
            if tapFirst(["Plate calculator", "Bar loader", "Plates"]) { shot("bar-loader"); tapFirst(["Close", "Done"]) }
            if tapFirst(["Add exercise"]) { shot("picker-add"); tapFirst(["Close", "Cancel", "Back"]) }
            tab("today"); shot("today-during"); scrolled("today-during")
            tab("workout")
            if tapFirst(["Finish"]) { shot("finish"); tapFirst(["Finish workout", "Finish", "Save"]); shot("summary"); tapFirst(["Done", "Close"]) }
            tab("today"); shot("today-after"); scrolled("today-after")
        }
    }
}
