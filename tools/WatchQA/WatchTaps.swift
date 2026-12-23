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

    /// The weight or reps read-out ("185 lb", "8 reps"), not the buttons beside it ("Fewer reps").
    private func value(_ unit: String) -> String? {
        app.buttons.allElementsBoundByIndex.map(\.label).first { $0.contains(unit) && $0.first?.isNumber == true }
    }

    private func set(_ prefix: String, _ wait: Double) -> Bool {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefix)).firstMatch.waitForExistence(timeout: wait)
    }

    private func changes(_ unit: String, _ button: String) {
        let before = value(unit)
        guard tap(button) else { check(false, "\(button) is there"); return }
        let end = Date().addingTimeInterval(30)
        while value(unit) == before, Date() < end { usleep(200_000) }
        check(before != nil && value(unit) != before, "\(button): \(before ?? "none") to \(value(unit) ?? "none")")
    }

    func testFlow() {
        app.launch()
        check(set("Set 2", 90), "shows the workout open on the iPhone")
        shot("first"); dump()
        changes(" lb", "More weight")
        changes(" lb", "Less weight")
        if let reps = value(" rep") { app.buttons[reps].tap() }
        changes(" rep", "More reps")
        changes(" rep", "Fewer reps")
        for n in 1...3 {
            let log = app.buttons["Log set"]
            guard log.waitForExistence(timeout: 10) else { dump(); break }
            log.tap()
            check(app.buttons["Skip rest"].waitForExistence(timeout: 30), "set \(n) logged, rest starts")
            if n <= 2 { dump(); shot("rest-\(n)") }
            if n == 1 { check(text("Rest · then set 3", 3), "one tap logged one set") }
            if n == 2 { _ = tap("Add 30 seconds"); sleep(1); shot("rest-plus30") }
            check(tap("Skip rest"), "Skip rest works")
            _ = app.buttons["Log set"].waitForExistence(timeout: 30)
            print("QA watch after set \(n): \(app.staticTexts.allElementsBoundByIndex.map(\.label))")
        }
        shot("later")
        // The rest runs out by itself: the set comes back.
        if tap("Log set") {
            check(app.buttons["Skip rest"].waitForExistence(timeout: 30), "last rest starts")
            let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: app.buttons["Skip rest"])
            check(XCTWaiter.wait(for: [gone], timeout: 120) == .completed, "the rest ends by itself and the set comes back")
            shot("rest-over")
        }
    }

    /// "1 set to send": a line of text on the rest screen, but a button to a test when it sits beside the clock.
    private var toSend: XCUIElementQuery {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "to send"))
    }
    private func waiting(_ wait: Double) -> Bool { toSend.firstMatch.waitForExistence(timeout: wait) }

    /// The iPhone is switched off: two sets are logged and kept, with their rests. pair.sh switches it on again.
    func testAway() {
        app.launch()
        check(set("Set ", 60) || app.buttons["Skip rest"].exists, "iPhone off: the workout still shows")
        if app.buttons["Skip rest"].exists { sleep(80) }
        for n in 1...2 {
            check(tap("Log set") && app.buttons["Skip rest"].waitForExistence(timeout: 12), "iPhone off: tap \(n) is kept, its rest runs")
            check(waiting(3), "iPhone off: says what waits"); shot("kept-\(n)"); dump()
            check(tap("Skip rest"), "iPhone off: Skip works")
            sleep(2); shot("after-\(n)"); dump()
            if !app.buttons["Log set"].exists { print("QA watch: held after tap \(n)"); break }
        }
    }

    /// The iPhone is back, its app still closed, and the watch app was closed in between.
    func testBack() {
        app.launch()
        print("QA watch, just opened: \(waiting(8) ? "still waiting" : "nothing waits")")
        shot("back"); dump()
        let began = Date()
        while toSend.count > 0, Date().timeIntervalSince(began) < 300 { sleep(2) }
        check(toSend.count == 0, "iPhone back: nothing waits any more (\(Int(Date().timeIntervalSince(began))) s)")
        shot("sent"); dump()
    }

    /// The iPhone app is not running: a tap has to wake it.
    func testClosed() {
        app.launch()
        check(set("Set ", 90) || app.buttons["Skip rest"].exists, "iPhone app closed: the workout still shows")
        shot("first"); dump()
        if app.buttons["Skip rest"].exists { _ = tap("Skip rest") }
        check(tap("Log set") && app.buttons["Skip rest"].waitForExistence(timeout: 60), "iPhone app closed: Log set logs")
        shot("logged")
    }
}
