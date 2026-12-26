import XCTest

/// The user's own list of workouts: opened from the name list on Today, names taken off, put back, added, carried by
/// their handle, renamed and unmerged, then what Today's swipe, Settings and History offer. Run alone with
/// TOUR_ONLY=final TOUR_PART=days; same marks and films as the final review.
extension LaunchTour {
    func finalDayList() {
        tab("today")
        top(1)
        let name = workoutName
        guard name.waitForExistence(timeout: 4) else { broken("no workout name on Today", "days"); return }
        let title = point(name.frame.minX + 40, name.frame.midY)
        _ = title.screenPoint
        mark("morph names open"); title.tap(); pause(settle)
        shot("names")
        guard step("card edit list opens", ["Edit list"]) else { return }
        shot("list")
        for gone in ["Cardio", "Solid Core", "Pilates"] { step("morph \(gone) removed", ["Remove \(gone)"]) }
        shot("three removed")
        step("morph Pilates put back", ["Put Pilates back"], scroll: true)
        shot("one put back")
        add("Swimming")
        add("Upper Body Strength And Conditioning")
        shot("two added")
        // Carried by the handle, down past one and back up to the top.
        let push = handle("Push"), legs = handle("Legs"), pull = handle("Pull")
        if let push, let legs, let pull {
            let ends = [push, legs, pull].sorted { $0.frame.midY < $1.frame.midY }
            reorder("row down", middle(ends[0]), past: middle(ends[1]).withOffset(CGVector(dx: 0, dy: 14)))
            landed("row down", [push, legs, pull])
            let first = [push, legs, pull].min { $0.frame.midY < $1.frame.midY }!, last = [push, legs, pull].max { $0.frame.midY < $1.frame.midY }!
            reorder("row up", middle(last), past: middle(first).withOffset(CGVector(dx: 0, dy: -14)))
            landed("row up", [push, legs, pull])
            let y = legs.frame.midY
            mark("drag scroll from a handle")
            middle(legs).press(forDuration: 0.01, thenDragTo: point(app.frame.width - 40, y - 120), withVelocity: .fast, thenHoldForDuration: 0)
            pause(settle)
        } else { broken("no handles on the list", "handles") }
        if step("rename card", ["Rename Pilates"], scroll: true) {
            shot("rename card")
            retype("Reformer")
            step("morph renamed", ["Rename"])
            shot("renamed")
        }
        print("QA list:", order())
        mark("close edit list"); exact("Close")?.tap(); pause(closing)
        shot("today after")
        // Every name the swipe goes through.
        var names: [String] = []
        for i in 0..<8 {
            guard workoutName.exists else { broken("the swipe left Today", "swiped"); tab("today"); break }
            names.append(workoutName.label)
            // On the name itself: a swipe beside it turns the page.
            let f = workoutName.frame, y = f.midY
            drag(i == 0 ? "drag name swiped" : "scroll name swiped", from: point(f.maxX - 8, y),
                 to: point(max(4, f.maxX - 120), y), velocity: 600)
        }
        print("QA swiped:", names.joined(separator: " | "))
        // Pilates under its new name is still a class: it is logged, with no sets planned.
        for _ in 0..<8 where workoutName.exists && !workoutName.label.hasSuffix("Reformer") {
            let f = workoutName.frame
            drag("scroll to Reformer", from: point(f.maxX - 8, f.midY), to: point(max(4, f.maxX - 120), f.midY), velocity: 600)
        }
        shot("renamed class")
        if step("card renamed class", ["Log Reformer"]) {
            shot("renamed class card")
            closeCard("renamed class")
        } else { broken("a renamed class became a lifting day", "renamed class") }
        // Slid down from the name to Edit list, which stands still under the rows.
        mark("morph names again"); title.tap(); pause(settle)
        shot("names after")
        if let row = exact("Edit list") {
            let end = middle(row)
            title.tap(); pause(1.4)
            mark("card edit list by a slide")
            title.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.4)
            pause(1.8)
            if exact("Add a workout", wait: 1) == nil { broken("sliding down to Edit list did not open it", "slide") }
            shot("list by a slide")
            pullDown("edit list")
        } else { log("NOT FOUND Edit list"); dump("names after") }
        // Remove and Undo in the name list itself, then a merge, which the card takes apart again.
        title.tap(); pause(1.4)
        if let row = exact("Swimming") {
            sideways("name row", row, by: -150)
            step("morph name removed", ["Remove Swimming"])
            shot("name removed")
            step("morph name removed undo", ["Undo"])
        } else { log("NOT FOUND Swimming"); dump("names swimming") }
        if let row = exact("Legs") {
            sideways("name row again", row, by: -170)
            if step("morph merge question", ["Merge Legs"]), let into = exact("Pull") {
                tapMarked("morph merged", into)
                shot("merged")
            }
        }
        if exact("Edit list", wait: 0.5) == nil { title.tap(); pause(1.4) }
        if step("card list with a merge", ["Edit list"]) {
            shot("list with a merge")
            step("morph unmerged", ["Unmerge"], scroll: true)
            shot("unmerged")
            print("QA list after unmerge:", order())
            closeCard("edit list")
        }
        recover("day list")
        tab("settings")
        if step("Settings Schedule", ["Schedule"], scroll: true) {
            shot("schedule")
            if step("card list from settings", ["Edit your workouts"]) { shot("list from settings"); closeCard("list from settings") }
            back("Schedule")
        }
        recover("schedule page")
        tab("history")
        let upcoming = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Suggested' OR label CONTAINS 'Planned'"))
        if let day = reachable(upcoming).last {
            tapMarked("morph upcoming day", day)
            shot("upcoming day")
        }
    }

    private func handle(_ name: String) -> XCUIElement? {
        let e = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Move \(name)")).firstMatch
        return e.waitForExistence(timeout: 2) ? e : nil
    }

    /// A row still lifted is drawn larger and off its place, so its handle is out of line with the others.
    private func landed(_ name: String, _ handles: [XCUIElement]) {
        let spots = handles.map(\.frame).sorted { $0.midY < $1.midY }
        let gaps = zip(spots.dropFirst(), spots).map { $0.midY - $1.midY }
        print("QA DROP \(name): x \(spots.map(\.midX)), gaps \(gaps)")
        if abs(gaps[0] - gaps[1]) > 1 || abs((spots.map(\.midX).max() ?? 0) - (spots.map(\.midX).min() ?? 0)) > 1 {
            broken("\(name): a row is still lifted", name)
        }
    }

    private func middle(_ e: XCUIElement) -> XCUICoordinate {
        let c = point(e.frame.midX, e.frame.midY)
        _ = c.screenPoint
        return c
    }

    private func order() -> String {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Move '")).allElementsBoundByIndex
            .sorted { $0.frame.minY < $1.frame.minY }.map { String($0.label.dropFirst(5)) }.joined(separator: " | ")
    }

    private func retype(_ text: String) {
        let box = app.textFields.allElementsBoundByIndex.last { $0.isHittable } ?? app.textFields.firstMatch
        box.tap(); pause(1.5)
        let old = (box.value as? String) ?? ""
        box.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count) + text)
        pause(1)
        shot("typed \(text)")
    }

    private func add(_ name: String) {
        guard step("add card", ["Add a workout"]) else { return }
        shot("add card")
        retype(name)
        guard let go = exact("Add") else { log("NOT FOUND Add"); dump("add"); return }
        tapMarked("morph \(name) added", go)
    }
}
