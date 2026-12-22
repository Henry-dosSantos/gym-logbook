import XCTest

/// Real taps on the Apple Watch app, paired with an iPhone simulator that has a workout open (tools/WatchQA/pair.sh).
final class WatchTaps: XCTestCase {
    private let app = XCUIApplication()
    private var n = 0

    override func setUp() { continueAfterFailure = true }

    private func check(_ ok: Bool, _ what: String) {
        print("QA \(ok ? "PASS" : "FAIL") watch: \(what)")
        if !ok { XCTFail(what); dump() }
    }

    private func dump() {
        let texts = app.staticTexts.allElementsBoundByIndex.map(\.label)
        let buttons = app.buttons.allElementsBoundByIndex.map(\.label)
        print("QA watch screen: texts \(texts) buttons \(buttons)")
    }

    private func shot(_ name: String) {
        n += 1
        let dir = ProcessInfo.processInfo.environment["QA_SHOTS"] ?? "/tmp/pairqa/shots"
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: "\(dir)/watch-\(self.name.contains("Closed") ? "closed" : "open")-\(n)-\(name).png"))
    }

    private func text(_ prefix: String, _ wait: Double = 10) -> Bool {
        app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch.waitForExistence(timeout: wait)
    }

    private func tap(_ label: String) -> Bool {
        let b = app.buttons[label]
        guard b.waitForExistence(timeout: 8), b.isHittable else { print("QA no button \(label)"); dump(); return false }
        b.tap()
        return true
    }

    /// The weight or reps read-out ("185 lb", "8 reps").
    private func value(_ unit: String) -> String? {
        app.buttons.allElementsBoundByIndex.map(\.label).first { $0.contains(unit) }
    }

    private func changes(_ unit: String, _ button: String) {
        let before = value(unit)
        guard tap(button) else { check(false, "\(button) is there"); return }
        let end = Date().addingTimeInterval(6)
        while value(unit) == before, Date() < end { usleep(200_000) }
        check(before != nil && value(unit) != before, "\(button): \(before ?? "none") to \(value(unit) ?? "none")")
    }

    func testFlow() {
        app.launch()
        check(text("Set 2", 40), "shows the workout open on the iPhone")
        shot("first"); dump()
        changes(" lb", "More weight")
        changes(" lb", "Less weight")
        if let reps = value(" rep") { app.buttons[reps].tap() }
        changes(" rep", "More reps")
        changes(" rep", "Fewer reps")
        for set in 1...6 {
            let log = app.buttons["Log set"]
            guard log.waitForExistence(timeout: 10) else { dump(); break }
            log.tap()
            check(app.buttons["Skip rest"].waitForExistence(timeout: 8), "set \(set) logged, rest starts")
            if set <= 2 { dump(); shot("rest-\(set)") }
            if set == 1 { check(text("Rest · then set 3", 3), "one tap logged one set") }
            if set == 2 { _ = tap("Add 30 seconds"); sleep(1); shot("rest-plus30") }
            check(tap("Skip rest"), "Skip rest works")
            _ = app.buttons["Log set"].waitForExistence(timeout: 8)
            print("QA watch after set \(set): \(app.staticTexts.allElementsBoundByIndex.map(\.label))")
        }
        shot("later")
        // The rest runs out by itself: the set comes back.
        if tap("Log set") {
            check(app.buttons["Skip rest"].waitForExistence(timeout: 8), "last rest starts")
            let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: app.buttons["Skip rest"])
            check(XCTWaiter.wait(for: [gone], timeout: 45) == .completed, "the rest ends by itself and the set comes back")
            shot("rest-over")
        }
    }

    /// The iPhone app is not running: a tap has to wake it.
    func testClosed() {
        app.launch()
        check(text("Set ", 40), "iPhone app closed: the workout still shows")
        shot("first"); dump()
        if app.buttons["Skip rest"].exists { _ = tap("Skip rest") }
        check(tap("Log set") && app.buttons["Skip rest"].waitForExistence(timeout: 25), "iPhone app closed: Log set logs")
        shot("logged")
    }
}
