import XCTest

/// Edge cases seen in the running app (tools/LaunchTour/edge-ci.sh): an import with no unit during setup, typed names
/// the log's own format can't hold, and a picture of whatever the script has just seeded.
extension LaunchTour {
    private func type(_ text: String, into field: XCUIElement, _ step: String) -> Bool {
        guard field.waitForExistence(timeout: 5) else { XCTFail("MISSING: no field for \(step)"); dump(step); return false }
        field.tap()
        pause(0.5)
        field.typeText(text)
        pause(0.8)
        return true
    }

    /// `find` leaves out what sits at the screen's foot when there is no tab bar (setup's Continue), so not used here.
    private func press(_ labels: [String], _ step: String) -> Bool {
        let end = Date().addingTimeInterval(6)
        repeat {
            for label in labels {
                let all = app.buttons.matching(NSPredicate(format: label.hasSuffix(" ") || label.hasPrefix("Add 21s") ? "label BEGINSWITH %@" : "label == %@", label))
                for i in 0..<min(all.count, 5) {
                    let e = all.element(boundBy: i)
                    guard e.exists, e.isHittable, e.frame.height < app.frame.height * 0.8 else { continue }
                    let bar = app.buttons["tab.today"]
                    if bar.exists, bar.isHittable, e.frame.maxY > bar.frame.minY {
                        // Under the floating tab bar: drag the page up by its margin.
                        app.coordinate(withNormalizedOffset: CGVector(dx: 0.015, dy: 0.7))
                            .press(forDuration: 0.03, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.015, dy: 0.45)))
                        pause(1)
                        if e.frame.maxY > bar.frame.minY { continue }
                    }
                    e.tap()
                    pause(1.5)
                    alive(step)
                    return true
                }
            }
            pause(0.3)
        } while Date() < end
        XCTFail("MISSING: no \(labels) for \(step)"); dump(step); shot("missing \(step)")
        return false
    }

    private var place: String {
        (app.descendants(matching: .any).matching(identifier: "workout.exercise").firstMatch.value as? String) ?? "none"
    }

    private func count(_ step: String) -> String {
        workoutTop()
        let p = place
        log("COUNT \(step): \(p)")
        return p.components(separatedBy: " of ").last ?? ""
    }

    private func ready() -> Bool {
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        let end = Date().addingTimeInterval(90)
        while !app.buttons["Log set"].exists, Date() < end { if ask.exists { ask.tap() }; pause(1) }
        pause(2)
        return app.buttons["Log set"].exists
    }

    private func rename(_ name: String) {
        workoutTop()
        guard press(["Workout options"], "options"), press(["Rename"], "rename") else { return }
        let field = app.textFields.firstMatch
        guard field.waitForExistence(timeout: 5) else { XCTFail("MISSING: no name field"); return }
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        pause(0.5)
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 24) + name)
        pause(0.5)
        shot("typed \(name)")
        guard press(["Save"], "save \(name)") else { return }
        // The options card may still be up under the name card.
        let close = app.buttons.matching(NSPredicate(format: "label == 'Dismiss'")).firstMatch
        if close.exists, !app.buttons["Log set"].isHittable { closeCard("options") }
        pause(1)
        shot("renamed \(name)")
    }

    /// Pull with one set logged: new names keep its list, also after the app is opened again; Push brings its own.
    func testEdgeRename() {
        app.launch()
        guard ready() else { XCTFail("LAUNCH: no Log set"); dump("launch"); return }
        shot("before")
        let before = count("Pull")
        rename("Pullb")
        XCTAssertEqual(count("Pullb"), before)
        dump("Pullb")
        app.terminate(); app.launch()
        guard ready() else { XCTFail("LAUNCH: no Log set again"); return }
        XCTAssertEqual(count("Pullb after restart"), before)
        shot("after restart")
        rename("Pullc")
        XCTAssertEqual(count("Pullc"), before)
        rename("Push")
        XCTAssertNotEqual(count("Push"), before)
        dump("Push")
        rename("Pull")
        XCTAssertEqual(count("Pull again"), before)
    }

    /// The same before anything is logged, then the first set. Last, another new name after leaving: no list.
    func testEdgeRenameStaged() {
        app.launch()
        guard app.buttons["tab.today"].waitForExistence(timeout: 90) else { XCTFail("LAUNCH: no tab bar"); return }
        pause(2.5)
        guard open("name list", ["Change workout"]), open("new workout", ["New workout"]) else { return }
        guard type("Pull", into: app.textFields.firstMatch, "workout name"), press(["Start"], "start") else { return }
        let before = count("Pull staged")
        rename("Pullb")
        XCTAssertEqual(count("Pullb staged"), before)
        guard press(["Log set"], "log set") else { return }
        _ = ready()
        XCTAssertEqual(count("Pullb first set"), before)
        shot("first set")
    }
}
