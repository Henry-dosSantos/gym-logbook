import XCTest

/// Drives the app for the App Store pictures and for the once-over on other systems (tools/StoreShots/run.sh). Pictures
/// go to STORE_SHOTS, named STORE_PREFIX-<name>.png. Prints QA PASS / QA FAIL for the few things that have to work.
final class StoreShots: XCTestCase {
    private let app = XCUIApplication()
    private let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    private var env: [String: String] { ProcessInfo.processInfo.environment }

    override func setUp() {
        continueAfterFailure = true
        // The clock the app shows times by, so a set logged in the afternoon says morning like the status bar.
        if let zone = env["STORE_TZ"], !zone.isEmpty { app.launchEnvironment["TZ"] = zone }
    }

    /// The app's window. On the open iPhone Duo the app's own frame is that of the screen turned on its side.
    private var page: XCUIElement { app.windows.firstMatch }

    /// The open iPhone Duo shows the app on its inner display, which is not `XCUIScreen.main`: the largest one is it.
    private lazy var screen: XCUIScreen = {
        guard env["STORE_SCREEN"] == "largest" else { return .main }
        func area(_ s: XCUIScreen) -> CGFloat { let z = s.screenshot().image.size; return z.width * z.height }
        return XCUIScreen.screens.max { area($0) < area($1) } ?? .main
    }()

    private func wait(_ s: Double) { Thread.sleep(forTimeInterval: s) }

    private func shot(_ name: String) {
        let dir = env["STORE_SHOTS"] ?? "/tmp/storeshots/shots"
        try? screen.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: "\(dir)/\(env["STORE_PREFIX"] ?? "shot")-\(name).png"))
    }

    @discardableResult
    private func check(_ ok: Bool, _ what: String) -> Bool {
        print("QA \(ok ? "PASS" : "FAIL") \(env["STORE_PREFIX"] ?? ""): \(what)")
        if !ok {
            XCTFail(what); shot("fail-\(what.prefix(30).replacingOccurrences(of: " ", with: "-"))")
            print("QA   buttons \(app.buttons.allElementsBoundByIndex.prefix(40).map(\.label))")
        }
        return ok
    }

    /// The first button starting with one of `labels` that a finger can reach (not the dimming layer behind a card).
    private func button(_ labels: [String], _ timeout: Double = 4) -> XCUIElement? {
        let end = Date().addingTimeInterval(timeout)
        let tall = min(app.frame.height, page.frame.height) * 0.8
        repeat {
            for label in labels {
                let all = app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@ OR identifier == %@", label, label))
                if let b = all.allElementsBoundByIndex.first(where: {
                    $0.exists && $0.isHittable && $0.frame.height < tall }) { return b }
            }
            wait(0.3)
        } while Date() < end
        return nil
    }

    @discardableResult
    private func tap(_ labels: [String], _ timeout: Double = 4, required: Bool = true) -> Bool {
        guard let b = button(labels, timeout) else {
            if required { check(false, "\(labels[0]) is there") } else { print("QA skipped \(labels)") }
            return false
        }
        b.tap(); wait(1.6)
        return true
    }

    private func tab(_ id: String) {
        let t = app.buttons["tab.\(id)"].exists ? app.buttons["tab.\(id)"]
            : app.buttons.matching(NSPredicate(format: "label ==[c] %@", id)).firstMatch
        guard check(t.waitForExistence(timeout: 6), "tab \(id)") else { return }
        t.tap(); wait(2)
    }

    private func launch() -> Bool {
        app.launch()
        // The side tabs of an iPhone Duo can come without their identifiers.
        let up = app.buttons.matching(NSPredicate(format: "identifier == 'tab.today' OR label == 'Today'")).firstMatch
            .waitForExistence(timeout: 150)
        wait(4)
        return check(up, "opens")
    }

    /// The question iOS asks when the first rest starts.
    private func notifications(_ answer: String) {
        let b = home.alerts.buttons[answer]
        if b.waitForExistence(timeout: 6) { b.tap(); wait(1); print("QA notifications: \(answer)") }
    }

    /// iOS asks about the Lock Screen timer the first time it shows there.
    private func liveActivities() {
        let b = home.buttons["Allow"]
        if b.waitForExistence(timeout: 4) { b.tap(); wait(1.5); print("QA live activity: Allow") }
    }

    /// Closes the card on top: its own button, else a pull on the bar at its top.
    private func closeCard() {
        if tap(["Close", "Cancel", "Done"], 1, required: false) { return }
        let bar = app.buttons["Dismiss"]
        guard check(bar.exists, "a way to close the card") else { return }
        let start = page.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: bar.frame.midX, dy: bar.frame.midY + 15))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 600)))
        wait(1.6)
        check(!app.buttons["Dismiss"].exists, "the card closes")
    }

    /// Today, a workout with its rest, the Lock Screen, the plates, Progress with a goal, History.
    func testStore() {
        guard launch() else { return }
        shot("today")
        guard tap(["Start ", "Train anyway"]) else { return }
        tap(["Start "], 2, required: false)
        shot("workout-start")
        tap(["Log set"]); notifications("Allow")
        check(button(["Rest timer"], 6) != nil, "a set starts the rest")
        shot("workout")
        XCUIDevice.shared.press(.home); wait(2)
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.005))
            .press(forDuration: 0.1, thenDragTo: home.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.85)))
        wait(3); liveActivities(); shot("lockscreen")
        XCUIDevice.shared.press(.home); wait(2); shot("island"); app.activate(); wait(3)
        check(button(["Log set"], 10) != nil, "comes back to the workout")
        tap(["Log set"])
        shot("workout-2")
        if tap(["Rest timer"], required: false) { shot("rest"); closeCard() }
        if tap(["Plates"], required: false) { shot("plates"); closeCard() }
        tab("today"); shot("today-during")
        tab("progress"); shot("progress")
        if tap(["Bench Press"], 2, required: false) || (tap(["Chest"]) && tap(["Bench Press"])) {
            wait(2); shot("chart")
            let period = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Period'")).firstMatch
            if period.exists {
                period.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap(); wait(2.5); shot("chart-all")
            } else { print("QA no Period") }
        }
        tab("history"); shot("history")
        let days = app.buttons.matching(NSPredicate(format: "label CONTAINS ', Legs' AND NOT (label CONTAINS 'Planned') AND NOT (label CONTAINS 'Suggested')"))
        if let day = days.allElementsBoundByIndex.last(where: { $0.isHittable }) { day.tap(); wait(2); shot("history-day") }
        tab("settings"); shot("settings")
    }

    /// The same screens on an iPhone Duo, in the pose it is in: no Lock Screen, which is pulled down differently there.
    func testDuo() {
        guard launch() else { return }
        shot("today")
        guard tap(["Start ", "Train anyway"]) else { return }
        tap(["Log set"]); notifications("Allow")
        check(button(["Rest timer"], 6) != nil, "a set starts the rest")
        shot("workout")
        if tap(["Plates"], required: false) { shot("plates"); closeCard() }
        tab("progress"); shot("progress")
        if tap(["Bench Press"], 2, required: false) || (tap(["Chest"]) && tap(["Bench Press"])) {
            wait(2); shot("chart")
            let period = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Period'")).firstMatch
            if period.exists {
                period.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap(); wait(2.5); shot("chart-all")
            } else { print("QA no Period") }
        }
        tab("history"); shot("history")
        let days = app.buttons.matching(NSPredicate(format: "label CONTAINS ', Legs' AND NOT (label CONTAINS 'Planned') AND NOT (label CONTAINS 'Suggested')"))
        if let day = days.allElementsBoundByIndex.last(where: { $0.isHittable }) { day.tap(); wait(2); shot("history-day") }
    }

    /// Every exercise already logged: Finish, the summary, and Today afterwards.
    func testDone() {
        guard launch() else { return }
        notifications("Allow")
        shot("today-all-logged")
        if button(["Finish workout"], 2) == nil { tap(["Continue workout", "Back to workout", "tab.workout"]) }
        shot("workout-all-logged")
        guard tap(["Finish workout"]) else { return }
        tap(["Finish"], 2, required: false)
        wait(3); shot("summary")
        check(tap(["Close"]), "the summary closes")
        tab("today"); shot("today-after")
    }

    /// A brand new phone that says no to everything: setup, then a first set, with notifications denied.
    func testFresh() {
        app.launch()
        wait(20)  // the first launch on a new simulator is slow, and a question asked too early times out
        guard check(app.buttons["Continue"].waitForExistence(timeout: 150), "setup opens on a new phone") else { return }
        wait(3); shot("setup")
        for _ in 0..<12 where !app.buttons["tab.today"].isHittable {
            // The guided tour is on by default; saying no is the shorter way to the app.
            for choice in ["Start fresh", "Skip the tour", "Skip"] {
                if let b = button([choice], 0.3) { b.tap(); wait(0.8) }
            }
            if let go = button(["Start logging", "Continue", "Start", "Next"], 2) { go.tap(); wait(1.4) }
        }
        guard check(app.buttons["tab.today"].isHittable, "setup ends on Today") else { return }
        shot("new-today")
        guard tap(["Start ", "New workout", "Train anyway"]) else { return }
        if app.textFields.firstMatch.waitForExistence(timeout: 2) {
            app.textFields.firstMatch.tap(); app.textFields.firstMatch.typeText("Push"); tap(["Start"], required: false)
        }
        if button(["Log set"], 2) == nil, tap(["Choose exercise", "Add exercise"], 2, required: false) {
            shot("picker"); tap(["Bench"]); wait(1)
        }
        shot("new-workout")
        tap(["Log set"])
        // A first set has no weight yet, so the weight card asks for it.
        if app.buttons["1"].exists, app.buttons["5"].exists {
            for k in ["1", "3", "5"] { app.buttons[k].tap() }
            tap(["Log set", "Done"])
        } else if app.textFields.firstMatch.exists, app.textFields.firstMatch.isHittable {
            app.textFields.firstMatch.typeText("135"); tap(["Log set", "Done"])
        }
        notifications("Don\u{2019}t Allow")
        shot("new-logged")
        check(button(["Set 1", "Undo last set", "Rest timer"], 6) != nil, "a first set is logged with notifications denied")
        check(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'of 4'")).firstMatch.exists,
              "the rest of the preset plan is still there after the first set")
        for id in ["history", "progress", "settings", "today"] { tab(id); shot("new-\(id)") }
        check(app.state == .runningForeground, "still running at the end")
    }
}
