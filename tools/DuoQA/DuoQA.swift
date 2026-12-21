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

    private func tab(_ id: String) {
        let t = app.buttons["tab.\(id)"]
        if t.waitForExistence(timeout: 5) { t.tap() } else { print("QA no tab \(id)") }
        sleep(2)
    }

    @discardableResult
    private func tapFirst(_ labels: [String], wait: Double = 2) -> Bool {
        for label in labels {
            let b = app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@ OR identifier == %@", label, label)).firstMatch
            if b.waitForExistence(timeout: wait) && b.isHittable { b.tap(); sleep(2); return true }
        }
        print("QA none of \(labels)")
        return false
    }

    private func scrolled(_ name: String) {
        app.swipeUp(velocity: .slow); sleep(1); shot("\(name)-scrolled"); app.swipeDown(velocity: .fast); sleep(1)
    }

    func testShots() {
        continueAfterFailure = true
        app.launch()
        _ = app.buttons["tab.today"].waitForExistence(timeout: 90)
        sleep(4)
        print("QA windows \(app.windows.allElementsBoundByIndex.map { "\($0.frame)" })")
        shot("today"); scrolled("today")
        tab("history"); shot("history"); scrolled("history")
        if tapFirst(["Edit plan", "Plan day", "Plan"]) { shot("plan-editor"); tapFirst(["Close", "Done", "Cancel"]) }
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
            if tapFirst(["workout.weight", "Weight"]) { shot("weight-keypad"); tapFirst(["Done", "Close"]) }
            if tapFirst(["Plate calculator", "Bar loader", "Plates"]) { shot("bar-loader"); tapFirst(["Close", "Done"]) }
            if tapFirst(["Add exercise"]) { shot("picker-add"); tapFirst(["Close", "Cancel", "Back"]) }
            tab("today"); shot("today-during"); scrolled("today-during")
            tab("workout")
            if tapFirst(["Finish"]) { shot("finish"); tapFirst(["Finish workout", "Finish", "Save"]); shot("summary"); tapFirst(["Done", "Close"]) }
            tab("today"); shot("today-after"); scrolled("today-after")
        }
    }
}
