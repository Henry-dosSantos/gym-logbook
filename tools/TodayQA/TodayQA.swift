import XCTest

final class TodayQA: XCTestCase {
    private let app = XCUIApplication()
    private var env: [String: String] { ProcessInfo.processInfo.environment }
    override func setUp() { continueAfterFailure = true }

    private func shot(_ name: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/todayqa/shots/\(env["QA_NAME"] ?? "x")-\(name).png"))
    }
    private func start() {
        app.launch()
        _ = app.buttons["tab.today"].waitForExistence(timeout: 120)
        sleep(3)
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons["Allow"]
        if allow.exists { allow.tap(); sleep(1) }
    }
    private func drag(_ a: Double, _ b: Double) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: a)).press(forDuration: 0.02,
            thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.34, dy: b)), withVelocity: .default, thenHoldForDuration: 0.05)
        usleep(1_200_000)
    }
    @discardableResult private func tap(_ labels: [String], top: Bool = false) -> Bool {
        for label in labels {
            let all = app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@ OR identifier == %@", label, label))
            guard all.firstMatch.waitForExistence(timeout: 3) else { continue }
            if let b = all.allElementsBoundByIndex.first(where: { $0.isHittable && $0.frame.height < app.frame.height * 0.8
                && (!top || $0.frame.midY < app.frame.height * 0.6) }) {
                print("QA tap \(b.label.prefix(90)) \(b.frame)"); b.tap(); usleep(1_800_000); return true
            }
        }
        print("QA none of \(labels)"); return false
    }

    func testToday() {
        if env["QA_LAND"] == "1" { XCUIDevice.shared.orientation = .landscapeLeft }
        start(); shot("1")
        drag(0.6, 0.15); drag(0.6, 0.15); shot("2")
        for b in app.buttons.allElementsBoundByIndex.prefix(40) where b.label.contains("target") || b.label.contains("sets") {
            print("QA row \(b.label.prefix(160)) \(b.frame)")
        }
    }

    func testSettings() {
        start(); tap(["tab.settings"])
        for _ in 0..<8 {
            let b = app.buttons.matching(NSPredicate(format: "label BEGINSWITH \"Today's workout\"")).firstMatch
            if b.exists, b.isHittable, b.frame.midY < app.frame.height - 110 { shot("list"); b.tap(); break }
            drag(0.7, 0.4)
        }
        sleep(2); shot("line")
        tap(["Set by set"]); shot("rows")
    }

    /// Filmed: the plan editor opened from the first exercise, then from a lower one.
    func testEditor() {
        start()
        for n in [0, 2] {
            let rows = app.buttons.matching(NSPredicate(format: "label CONTAINS 'target' OR label CONTAINS 'top set'")).allElementsBoundByIndex.filter { $0.isHittable }
            guard rows.count > n else { print("QA only \(rows.count) plan rows"); return }
            print("QA row tap \(rows[n].label.prefix(60))"); rows[n].tap(); sleep(2); shot("editor\(n + 1)"); tap(["Cancel", "Close", "Done"])
        }
    }
}
