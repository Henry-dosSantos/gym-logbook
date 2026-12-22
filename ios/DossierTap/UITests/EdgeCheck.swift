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

    func testEdgeSetup() {
        app.launch()
        guard app.buttons["Continue"].waitForExistence(timeout: 90) else { XCTFail("LAUNCH: no setup"); dump("setup"); shot("no setup"); return }
        pause(2)
        guard press(["Continue"], "welcome"), press(["Import with AI, ", "Import with AI"], "history"), press(["Continue"], "history next") else { return }
        let table = "Date,Exercise,Weight,Reps\n2026-12-01,Row,100,8\n2026-12-01,Plank,0,0\n2026-12-02,Squats,140,5\n"
        guard type(table, into: app.textViews.firstMatch, "table") else { return }
        shot("table typed")
        guard press(["Review"], "review") else { return }
        shot("import preview")
        XCTAssert(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '1 row left out: it has no reps'")).firstMatch.exists,
                  "the row without reps is not mentioned")
        guard press(["Import"], "import") else { return }
        shot("unit question")
        XCTAssert(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'your imported weights are in'")).firstMatch.exists,
                  "the unit is not asked")
        guard press(["Kilograms, ", "Kilograms"], "kg"), press(["Continue"], "units next") else { return }
        // Back and on again must not convert anything either.
        guard press(["Back"], "back to units"), press(["Continue"], "units again") else { return }
        for _ in 0..<8 where !app.buttons["tab.today"].exists {
            guard press(["Start", "Continue"], "rest of setup") else { break }
        }
        shot("after setup")
    }

    func testEdgeNames() {
        app.launch()
        guard app.buttons["tab.today"].waitForExistence(timeout: 90) else { XCTFail("LAUNCH: no tab bar"); dump("launch"); return }
        pause(2.5)
        guard open("name list", ["Change workout"]), open("new workout", ["New workout"]) else { return }
        guard type("Push [heavy] - 2", into: app.textFields.firstMatch, "workout name") else { return }
        shot("workout name typed")
        guard press(["Start"], "start") else { return }
        shot("workout started")
        // Add exercise starts under the floating tab bar.
        guard open("add exercise", ["Add exercise"], scroll: true) else { shot("no add exercise"); return }
        guard type("21s", into: app.textFields.firstMatch, "exercise name") else { shot("no search field"); return }
        shot("exercise typed")
        guard press(["Add 21s"], "add") else { return }
        shot("exercise added")
        workoutTop()
        guard press(["Log set"], "log set") else { return }
        if app.keyboards.firstMatch.waitForExistence(timeout: 3) {
            // A new exercise asks for its weight first.
            app.typeText("55")
            pause(0.5)
            shot("weight typed")
            guard press(["Log set"], "log set from the card") else { return }
        }
        shot("after log set")
        dump("after log set")
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        if ask.waitForExistence(timeout: 3) { ask.tap(); pause(1) }
        tab("history")
        shot("history")
        dump("history")
    }

    /// A picture of Today, History and Progress as they are, with nothing touched but the tabs.
    func testEdgeLook() {
        app.launch()
        guard app.buttons["tab.today"].waitForExistence(timeout: 90) else { XCTFail("LAUNCH: no tab bar"); dump("launch"); shot("no tab bar"); return }
        pause(2.5)
        shot("today")
        tab("history")
        shot("history")
        tab("progress")
        shot("progress")
    }
}
