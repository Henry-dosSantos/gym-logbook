import XCTest

/// The Apple Watch pictures: the set to log and the rest, with a workout open on the paired iPhone simulator.
final class WatchShots: XCTestCase {
    private let app = XCUIApplication()

    private func shot(_ name: String) {
        let dir = ProcessInfo.processInfo.environment["STORE_SHOTS"] ?? "/tmp/storeshots/shots"
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: "\(dir)/watch-\(name).png"))
    }

    func testWatch() {
        continueAfterFailure = true
        app.launch()
        let set = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Set 2'")).firstMatch
        let up = set.waitForExistence(timeout: 120)
        print("QA \(up ? "PASS" : "FAIL") watch: shows the workout open on the iPhone")
        sleep(2); shot("weight")
        print("QA watch buttons \(app.buttons.allElementsBoundByIndex.map(\.label))")
        guard up else { XCTFail("no workout on the watch"); shot("fail"); return }
        if let reps = app.buttons.allElementsBoundByIndex.first(where: { $0.label.contains(" rep") }) {
            reps.tap(); sleep(1); shot("reps")
        }
        let log = app.buttons["Log set"]
        guard log.waitForExistence(timeout: 10) else { XCTFail("no Log set"); return }
        // The answer comes from the iPhone app, which a busy Mac can hold up for half a minute.
        var resting = false
        for go in 1...3 where !resting {
            if log.exists { log.tap() }
            resting = app.buttons["Skip rest"].waitForExistence(timeout: 45)
            print("QA watch tap \(go): \(resting ? "resting" : "no answer") \(app.buttons.allElementsBoundByIndex.map(\.label))")
        }
        print("QA \(resting ? "PASS" : "FAIL") watch: Log set starts the rest")
        sleep(4); shot("rest")
    }
}
