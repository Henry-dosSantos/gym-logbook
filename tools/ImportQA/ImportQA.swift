import XCTest

/// A Strong-style file (pasted, which reads the same as a file) imported into an empty log and into one that already
/// has a workout on one of its days; then the plank, carry and run in History, and fixing the plank's seconds.
final class ImportQA: XCTestCase {
    private let app = XCUIApplication()
    private var n = 0
    private var env: [String: String] { ProcessInfo.processInfo.environment }

    private func shot(_ name: String) {
        let file = String(format: "%@-%02d-%@", env["QA_PREFIX"] ?? "x", n, name)
        n += 1
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(env["QA_SHOTS"] ?? "/tmp")/\(file).png"))
    }

    private func dump(_ why: String) {
        print("QA stuck at \(why): " + app.buttons.allElementsBoundByIndex.prefix(60).map { $0.label.prefix(50) }.joined(separator: " | "))
        shot("stuck")
    }

    private func find(_ label: String) -> XCUIElement? {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@ OR identifier == %@", label, label))
            .allElementsBoundByIndex.last(where: { $0.isHittable && $0.frame.height < app.frame.height * 0.8 })
    }

    @discardableResult
    private func tap(_ label: String, wait: Double = 4) -> Bool {
        let end = Date().addingTimeInterval(wait)
        repeat {
            if let b = find(label) { b.tap(); usleep(1_300_000); return true }
            usleep(300_000)
        } while Date() < end
        dump(label); return false
    }

    private func reach(_ label: String) -> Bool {
        for _ in 0..<24 {
            if let b = find(label), b.frame.midY > 70, b.frame.midY < app.frame.height - 100 { b.tap(); usleep(1_500_000); return true }
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.75))
            from.press(forDuration: 0.02, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.4)),
                       withVelocity: .default, thenHoldForDuration: 0.1)
            usleep(500_000)
        }
        dump(label); return false
    }

    func testImport() throws {
        continueAfterFailure = true
        let csv = try String(contentsOfFile: env["QA_CSV"] ?? "", encoding: .utf8)
        app.launch()
        _ = app.buttons["tab.settings"].waitForExistence(timeout: 120)
        sleep(3)
        app.buttons["tab.settings"].tap(); sleep(2)
        guard reach("Your log") else { return }
        shot("your-log")
        guard reach("Import") else { return }
        shot("import")
        guard tap("Continue") else { return }
        let box = app.textViews["The chatbot's log"]
        guard box.waitForExistence(timeout: 5) else { return dump("box") }
        sleep(1); shot("ask")
        // Large text puts the box under the buttons: scroll to it first, as a person would.
        for _ in 0..<4 where box.frame.minY > app.frame.height - 230 { app.swipeUp(); sleep(1) }
        shot("ask-box")
        box.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap(); sleep(1)
        app.typeText(csv); sleep(1); shot("ask-typed")
        // Back and in again with the keyboard up, then Review: it slides away both times.
        guard tap("Back"), tap("Continue") else { return }
        sleep(1)
        for _ in 0..<4 where box.frame.minY > app.frame.height - 230 { app.swipeUp(); sleep(1) }
        box.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap(); sleep(2)
        guard tap("Review") else { return }
        shot("preview")
        if app.buttons["kg"].exists { _ = tap("kg"); shot("preview-kg"); _ = tap("lb") }
        app.swipeUp(); sleep(1); shot("preview-end")
        if env["QA_DAY"] != "all" { return }
        guard tap("Import") else { return }
        if app.staticTexts["Add these workouts?"].exists || app.staticTexts["Add these sessions?"].exists {
            shot("confirm")
            guard tap("Import") else { return }
        }
        sleep(2); shot("imported")
        app.buttons["tab.history"].tap(); sleep(2); shot("history")
        let day = env["QA_DAY"] ?? ""
        _ = tap(day, wait: 3); shot("history-day")
        for i in 0..<3 { app.swipeUp(); sleep(1); shot("history-down-\(i)") }
        guard let edit = app.buttons.matching(NSPredicate(format: "label == 'Edit workout'")).allElementsBoundByIndex.last(where: \.isHittable)
        else { return dump("edit workout") }
        edit.tap(); sleep(2); shot("edit-workout")
        change("2 min 30 sec", field: "sec", to: "95", name: "seconds")
        change("40 m", field: "m", to: "55.5", name: "meters")
        guard tap("Save changes") else { return }
        sleep(1); shot("saved")
        app.buttons["tab.today"].tap(); sleep(2); shot("today")
    }

    /// Today's suggested lists: Pull with a rear delt row at the gym and at home, a day with planks and carries, a day of
    /// planks alone; then Pull started at home, and what is offered next.
    func testToday() {
        continueAfterFailure = true
        app.launch()
        _ = app.buttons["tab.settings"].waitForExistence(timeout: 120)
        sleep(3)
        var name: XCUIElement { app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Change workout, '")).firstMatch }
        func go(to day: String) -> Bool {
            for i in 0..<8 {
                guard name.waitForExistence(timeout: 6) else { print("QA no name after swipe", i); dump(day); return false }
                if name.label.hasSuffix(", " + day) { break }
                let from = app.coordinate(withNormalizedOffset: .zero)
                    .withOffset(CGVector(dx: name.frame.minX + 100, dy: name.frame.midY))
                from.press(forDuration: 0.02, thenDragTo: from.withOffset(CGVector(dx: -90, dy: 0)), withVelocity: .fast,
                           thenHoldForDuration: 0)
                sleep(2)
            }
            guard name.waitForExistence(timeout: 6) else { dump(day); return false }
            print("QA today shows", name.label, "| wanted", day)
            return name.label.hasSuffix(", " + day)
        }
        print("QA today opens on", name.label, name.frame); shot("today-first")
        for day in ["Core and carries", "Planks", "Pull"] {
            if go(to: day) { shot("today-" + day.replacingOccurrences(of: " ", with: "-")) } else { dump(day) }
        }
        guard tap("Place"), tap("Home") else { return }
        sleep(1); shot("today-Pull-at-home")
        guard tap("Start") else { return }
        sleep(2); shot("pull-started")
        for _ in 0..<2 { app.swipeUp(); sleep(1) }
        shot("up-next")
        print("QA rows:", app.buttons.allElementsBoundByIndex.map { $0.label.prefix(60) }.filter { $0.contains("Row") || $0.contains("Plank") })
    }

    private func change(_ set: String, field: String, to value: String, name: String) {
        func row() -> XCUIElement? {
            app.buttons.matching(NSPredicate(format: "label CONTAINS %@", set)).allElementsBoundByIndex
                .last { $0.isHittable && $0.frame.midY < app.frame.height - 130 }
        }
        for _ in 0..<4 where row() == nil {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
                .press(forDuration: 0.02, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.52, dy: 0.45)))
            sleep(1)
        }
        guard let row = row() else { return dump(set) }
        row.tap(); sleep(2); shot("\(name)-open")
        let box = app.textFields[field]
        guard box.exists else { return dump("field \(field)") }
        box.tap(); usleep(700_000)
        box.typeText(value); usleep(500_000); shot("\(name)-typed")
        guard tap("Save") else { return }
        sleep(1); shot("\(name)-saved")
    }
}
