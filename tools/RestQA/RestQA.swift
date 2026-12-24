import XCTest

/// Rest notifications and the permission question, the way a person meets them: sets logged, the app sent to the
/// background, the banner timed. Run by tools/RestQA/run-ci.sh with a 45 second rest and the made-up log.
final class RestQA: XCTestCase {
    private let app = XCUIApplication()
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUp() { continueAfterFailure = true }

    private func log(_ text: String) { print("QA \(text)") }
    private func pause(_ s: Double) { Thread.sleep(forTimeInterval: s) }

    private func shot(_ name: String) {
        try? FileManager.default.createDirectory(atPath: "/tmp/restqa/shots", withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/restqa/shots/\(name).png"))
    }

    private func button(_ label: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@", label)).firstMatch
    }

    private var question: XCUIElement { springboard.buttons["Allow"] }

    /// "Rest timer" says "41 seconds left" or "1 minute 5 seconds left".
    private func left(_ e: XCUIElement) -> Double? {
        guard e.exists, let text = e.value as? String else { return nil }
        let words = text.split(separator: " ").map(String.init)
        var total = 0.0
        for (n, unit) in zip(words, words.dropFirst()) {
            guard let value = Double(n) else { continue }
            if unit.hasPrefix("minute") { total += value * 60 } else if unit.hasPrefix("second") { total += value }
        }
        return total > 0 ? total : nil
    }

    private var banner: XCUIElement {
        springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '× ' AND label CONTAINS 'Set '")).firstMatch
    }

    /// In the background until `end`: when the banner came, counted from `due` (nil: it never came), and how often.
    private func watch(due: Date, until end: Date) -> (late: Double?, times: Int) {
        var late: Double?, times = 0, shown = false
        while Date() < end {
            let now = banner.exists
            if now && !shown {
                times += 1
                if late == nil { late = Date().timeIntervalSince(due); shot("banner-\(Int(due.timeIntervalSince1970))") }
            }
            shown = now
            pause(0.3)
        }
        return (late, times)
    }

    private func logSet() {
        let b = button("Log set")
        XCTAssertTrue(b.waitForExistence(timeout: 20), "no Log set")
        b.tap()
        pause(1)
    }

    func testRest() {
        let start = Date()
        app.launch()
        XCTAssertTrue(app.buttons["tab.today"].waitForExistence(timeout: 240), "Today never came")
        log(String(format: "Today after %.1f s", Date().timeIntervalSince(start)))
        XCTAssertFalse(question.waitForExistence(timeout: 6), "asked about notifications before any set")
        let anyway = button("Train anyway")
        if anyway.exists { anyway.tap(); pause(2) }
        button("Start ").tap()
        logSet()
        // A simulator that has just started can take a minute to bring up its notification service, and iOS shows the
        // question only then.
        let logged = Date()
        let asked = question.waitForExistence(timeout: 180)
        log(String(format: "question %@ %.1f s after the first set", asked ? "came" : "still missing", Date().timeIntervalSince(logged)))
        shot("question")
        XCTAssertTrue(asked, "no question about notifications after the first set")
        guard asked else { return }
        question.tap()
        pause(1)

        // 1. A rest that runs out in the background.
        let timer = button("Rest timer")
        if (left(timer) ?? 0) < 25 { logSet() }
        guard let first = left(timer) else { XCTFail("no rest timer after a set"); return }
        var due = Date().addingTimeInterval(first)
        XCUIDevice.shared.press(.home)
        var seen = watch(due: due, until: due.addingTimeInterval(20))
        log("1 rest of \(Int(first)) s: banner \(seen.late.map { String(format: "%.1f s after its end", $0) } ?? "never"), \(seen.times) time(s)")
        XCTAssertEqual(seen.times, 1, "the rest's end was announced \(seen.times) times")
        if let late = seen.late { XCTAssertTrue(late > -3 && late < 10, "banner \(late) s from the end") }

        // 2. Skipped: nothing may come.
        app.activate(); pause(3)
        logSet()
        let whole = left(timer) ?? 45
        due = Date().addingTimeInterval(whole)
        timer.tap(); pause(1.5)
        button("Skip rest").tap(); pause(1.5)
        XCTAssertFalse(timer.exists, "the timer is still there after Skip")
        XCUIDevice.shared.press(.home)
        seen = watch(due: due, until: due.addingTimeInterval(15))
        log("2 skipped: banner \(seen.times) time(s)")
        XCTAssertEqual(seen.times, 0, "a skipped rest was announced")

        // 3. Fifteen seconds more: once, at the later time.
        app.activate(); pause(3)
        logSet()
        timer.tap(); pause(1.5)
        let more = button("15 seconds more")
        XCTAssertTrue(more.exists, "no +15"); more.tap(); pause(1)
        let ring = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Rest' AND value CONTAINS 'left'")).firstMatch
        guard let longer = left(ring) else { XCTFail("no time on the rest card"); return }
        due = Date().addingTimeInterval(longer)
        XCUIDevice.shared.press(.home)
        seen = watch(due: due, until: due.addingTimeInterval(20))
        log("3 with +15, \(Int(longer)) s: banner \(seen.late.map { String(format: "%.1f s after its end", $0) } ?? "never"), \(seen.times) time(s)")
        XCTAssertEqual(seen.times, 1, "the longer rest was announced \(seen.times) times")
        if let late = seen.late { XCTAssertTrue(late > -3 && late < 10, "banner \(late) s from the end") }

        // 4. Opened again with sets logged today: no second question.
        app.terminate(); app.launch()
        XCTAssertTrue(app.buttons["tab.today"].waitForExistence(timeout: 240), "Today never came the second time")
        XCTAssertFalse(question.waitForExistence(timeout: 12), "asked about notifications a second time")
        shot("reopened")
        log("done")
    }
}
