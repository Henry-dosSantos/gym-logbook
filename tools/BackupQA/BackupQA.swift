import XCTest

/// Drives the iCloud backup through its screens (tools/BackupQA/run-ci.sh), with a plain folder standing in for iCloud.
/// What is in the files before and after is checked outside, by check.py.
final class BackupQA: XCTestCase {
    private let app = XCUIApplication()
    private var n = 0
    private var env: [String: String] { ProcessInfo.processInfo.environment }

    override func setUp() { continueAfterFailure = false }

    private func start() {
        app.launchArguments = ["-qaCloud", env["BACKUP_CLOUD"] ?? "/tmp/backupqa/cloud"]
        app.launch()
    }

    private func shot(_ name: String) {
        let folder = env["BACKUP_SHOTS"] ?? "/tmp/backupqa/shots"
        let file = "\(env["BACKUP_PREFIX"] ?? "se")-\(String(format: "%02d", n))-\(name)"
        n += 1
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(folder)/\(file).png"))
    }

    private func button(_ text: String) -> XCUIElement? {
        let all = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", text))
        guard all.firstMatch.waitForExistence(timeout: 10) else { return nil }
        return all.allElementsBoundByIndex.first { $0.isHittable && $0.frame.height < app.frame.height * 0.5 }
    }

    private func scroll() {
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.75))
        from.press(forDuration: 0.02, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.4)),
                   withVelocity: .default, thenHoldForDuration: 0.1)
        usleep(500_000)
    }

    /// Scrolls to the button and taps it.
    private func tap(_ text: String, picture: String? = nil) {
        for _ in 0..<10 {
            if let b = button(text), b.frame.midY > 60, b.frame.midY < app.frame.height - 90 {
                if let picture { shot(picture) }
                b.tap(); usleep(1_300_000); return
            }
            scroll()
        }
        shot("missing")
        XCTFail("MISSING: \(text)")
    }

    private func confirm(_ title: String) {
        app.buttons[title].firstMatch.tap(); sleep(3)
    }

    private func openBackups() {
        start()
        let tab = app.buttons["tab.settings"]
        XCTAssert(tab.waitForExistence(timeout: 120))
        tab.tap(); sleep(2)
        tap("Backups", picture: "settings")
    }

    /// Every setup page with Continue alone, as someone in a hurry does.
    func testNewPhone() {
        start()
        XCTAssert(app.buttons["Continue"].waitForExistence(timeout: 120))
        sleep(6)
        for i in 1...2 {
            shot("setup-\(i)")
            app.buttons["Continue"].tap(); usleep(1_500_000)
        }
        shot("setup-3")
        // Settings that came back can have the tutorial done already.
        let last = env["BACKUP_TOUR"] != "keep" ? ["Skip the tutorial", "Done"] : ["Start the tutorial", "Done"]
        last.map { app.buttons[$0] }.first(where: \.exists)?.tap(); sleep(4)
        shot("today")
        XCTAssert(app.buttons["tab.today"].waitForExistence(timeout: 20))
        app.buttons["tab.progress"].tap(); sleep(2); shot("progress")
        XCUIDevice.shared.press(.home); sleep(4)
    }

    /// Opens and leaves, so whatever happens on opening has happened.
    func testOpen() {
        start()
        XCTAssert(app.buttons["tab.today"].waitForExistence(timeout: 120))
        sleep(8); shot("open")
        XCUIDevice.shared.press(.home); sleep(4)
    }

    /// A change in Settings alone, with nothing logged.
    func testChangeSetting() {
        start()
        let tab = app.buttons["tab.settings"]
        XCTAssert(tab.waitForExistence(timeout: 120))
        tab.tap(); sleep(2)
        let lb = app.buttons["lb"].firstMatch
        for _ in 0..<6 where !lb.isHittable { scroll() }
        lb.tap(); sleep(5); shot("unit-changed")
    }

    func testRestoreDailyCopy() {
        openBackups(); shot("backups")
        tap("iCloud copies"); shot("copies")
        tap("Dec 10"); shot("copy-log-only"); confirm("Cancel")
        tap("Dec 12"); shot("copy-full"); confirm("Restore")
        shot("restored")
    }

    func testUndoRestore() {
        openBackups()
        tap("Earlier versions"); shot("versions")
        tap("Before restore"); shot("version-card"); confirm("Restore")
        shot("undone")
    }

    /// The cards alone, for the other iPhone and look. The old build has no iCloud folder to list.
    func testPictures() {
        openBackups(); shot("backups")
        tap("iCloud copies"); shot("copies")
        tap("Dec 10"); shot("copy-first"); confirm("Cancel")
        tap("Dec 12"); shot("copy-second"); confirm("Cancel")
        app.navigationBars.buttons.firstMatch.tap()
        sleep(2)
        tap("Earlier versions"); shot("versions")
        tap("Dec "); shot("version-card"); confirm("Cancel")
    }
}
