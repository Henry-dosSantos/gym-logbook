import XCTest

/// The mini menus: every button that opens a few choices, opened, closed, turned round half way, and a choice tapped
/// before the opening is over. Run alone with TOUR_ONLY=final TOUR_PART=menus; same marks and films as the final review.
extension LaunchTour {
    func menuReview() {
        menusToday()
        menusProgress()
        menusSchedule()
        menusWorkout()
    }

    /// Opened, closed again, closed while it opens, and opened while it closes.
    /// `open` is the button's own place: it does not move while its menu does.
    private func turnRound(_ name: String, _ open: XCUICoordinate) {
        mark("morph \(name) opens"); open.tap(); pause(1.6)
        alive(name)
        shot("\(name) open")
        mark("morph \(name) closes"); open.tap(); pause(1.4)
        shot("\(name) closed")
        mark("drag \(name) turned round"); quickTaps([open, open]); pause(1.6)
        shot("\(name) turned round")
        mark("morph \(name) opens again"); open.tap(); pause(1.4)
        mark("drag \(name) turned round open"); quickTaps([open, open], gap: 0.3); pause(1.6)
        shot("\(name) turned round open")
        mark("morph \(name) closes at last"); open.tap(); pause(1.4)
        alive(name)
    }

    /// Taps `gap` seconds apart, for a menu that is still on its way: two `tap()`s come almost a second apart, and
    /// `doubleTap()` within a few hundredths. XCTest has no public way to say when a touch comes.
    private func quickTaps(_ places: [XCUICoordinate], gap: TimeInterval = 0.17) {
        typealias Make = @convention(c) (AnyObject, Selector) -> Unmanaged<AnyObject>
        typealias Named = @convention(c) (AnyObject, Selector, NSString, Int) -> Unmanaged<AnyObject>
        typealias Down = @convention(c) (AnyObject, Selector, CGPoint, TimeInterval) -> Unmanaged<AnyObject>
        typealias At = @convention(c) (AnyObject, Selector, TimeInterval) -> Void
        typealias Move = @convention(c) (AnyObject, Selector, CGPoint, TimeInterval) -> Void
        typealias Add = @convention(c) (AnyObject, Selector, AnyObject) -> Void
        typealias Send = @convention(c) (AnyObject, Selector, UnsafeMutableRawPointer?) -> Bool
        let alloc = NSSelectorFromString("alloc"), named = NSSelectorFromString("initWithName:interfaceOrientation:")
        let down = NSSelectorFromString("initForTouchAtPoint:offset:"), up = NSSelectorFromString("liftUpAtOffset:")
        let again = NSSelectorFromString("pressDownAtOffset:"), to = NSSelectorFromString("moveToPoint:atOffset:")
        let add = NSSelectorFromString("addPointerEventPath:"), send = NSSelectorFromString("synthesizeWithError:")
        guard let first = places.first,
              let records = NSClassFromString("XCSynthesizedEventRecord"), let paths = NSClassFromString("XCPointerEventPath"),
              let makeRecord = class_getClassMethod(records, alloc), let makePath = class_getClassMethod(paths, alloc),
              let nameIt = class_getInstanceMethod(records, named), let press = class_getInstanceMethod(paths, down),
              let lift = class_getInstanceMethod(paths, up), let repress = class_getInstanceMethod(paths, again),
              let move = class_getInstanceMethod(paths, to), let addIt = class_getInstanceMethod(records, add),
              let sendIt = class_getInstanceMethod(records, send) else {
            log("NOT FOUND timed taps: tapped one after the other")
            for place in places { place.tap() }
            return
        }
        func code<F>(_ method: Method, _ type: F.Type) -> F { unsafeBitCast(method_getImplementation(method), to: type) }
        let blank = code(makeRecord, Make.self)(records as AnyObject, alloc).takeUnretainedValue()
        let record = code(nameIt, Named.self)(blank, named, "taps", 1).takeUnretainedValue()
        // One finger for all of them: a path of its own for each tap is played right after the one before, whatever its
        // times say, and no finger is that fast.
        let empty = code(makePath, Make.self)(paths as AnyObject, alloc).takeUnretainedValue()
        let path = code(press, Down.self)(empty, down, first.screenPoint, 0).takeUnretainedValue()
        code(lift, At.self)(path, up, 0.05)
        for (i, place) in places.enumerated().dropFirst() {
            let at = Double(i) * gap
            if place.screenPoint != first.screenPoint { code(move, Move.self)(path, to, place.screenPoint, at - 0.02) }
            code(repress, At.self)(path, again, at)
            code(lift, At.self)(path, up, at + 0.05)
        }
        code(addIt, Add.self)(record, add, path)
        if !code(sendIt, Send.self)(record, send, nil) { log("NOT SENT timed taps") }
    }

    private func middle(_ e: XCUIElement) -> XCUICoordinate {
        let f = e.frame
        let c = point(f.midX, f.midY)
        _ = c.screenPoint
        return c
    }

    private func beginning(_ label: String, in type: XCUIElement.ElementType = .button) -> XCUIElement {
        app.descendants(matching: type).matching(NSPredicate(format: "label BEGINSWITH %@", label)).firstMatch
    }

    // MARK: Today

    private func menusToday() {
        tab("today")
        top(1)
        let name = workoutName
        guard name.waitForExistence(timeout: 4) else { broken("no workout name on Today", "menus today"); return }
        let title = point(name.frame.minX + 40, name.frame.midY)
        _ = title.screenPoint
        turnRound("name list", title)
        // A name tapped once the list stands, then one tapped while it still opens.
        title.tap(); pause(1.4)
        if let pull = exact("Pull"), let legs = exact("Legs") {
            let a = middle(pull), b = middle(legs)
            mark("morph name picked"); a.tap(); pause(1.8)
            shot("name picked")
            mark("drag name picked while opening"); quickTaps([title, b]); pause(2)
            shot("name picked while opening")
        } else { log("NOT FOUND Pull and Legs"); dump("name rows") }
        if exact("New workout", wait: 0.5) != nil { title.tap(); pause(1.2) }
        // Slid down from the name: the list opens under the finger and lights the row.
        mark("drag name list by a slide")
        title.press(forDuration: 0.05, thenDragTo: title.withOffset(CGVector(dx: 20, dy: 150)), withVelocity: .slow,
                    thenHoldForDuration: 0.5)
        pause(1.8)
        shot("name slid to")
        if exact("New workout", wait: 0.5) != nil { title.tap(); pause(1.2) }
        // A row's own actions, the merge question and Undo change the list's height.
        title.tap(); pause(1.4)
        if let legs = exact("Legs") {
            sideways("name row", legs, by: -170)
            // On a slow Mac the swipe can come through as a tap, which picks the name and closes the list.
            if exact("New workout", wait: 0.5) == nil {
                title.tap(); pause(1.6)
                if let once = exact("Legs") { sideways("name row once more", once, by: -170) }
            }
            if step("morph name hidden", ["Hide", "Remove"]) {
                shot("name hidden")
                step("morph name hidden undo", ["Undo"])
            }
            if let again = exact("Legs") {
                sideways("name row again", again, by: -170)
                if step("morph merge question", ["Merge"]) {
                    shot("merge question")
                    step("morph merge cancelled", ["Cancel"])
                }
            }
        }
        if exact("New workout", wait: 0.5) != nil {
            mark("morph name list closes by a tap outside")
            point(app.frame.width - 14, app.frame.height * 0.7).tap(); pause(1.4)
            shot("name list closed outside")
        }
        for control in ["Place", "Effort"] {
            let icon = beginning("\(control), ")
            guard icon.waitForExistence(timeout: 2) else { log("NOT FOUND \(control)"); dump(control); continue }
            let at = middle(icon)
            turnRound(control.lowercased(), at)
            at.tap(); pause(1.4)
            let other = control == "Place" ? "Home" : "Light"
            if let choice = exact(other) {
                let c = middle(choice)
                mark("morph \(control.lowercased()) picked"); c.tap(); pause(1.8)
                shot("\(control.lowercased()) picked")
                at.tap(); pause(1.2)
                if let first = exact(control == "Place" ? "Gym" : "Normal") {
                    let f = middle(first)
                    f.tap(); pause(1.4)
                    mark("drag \(control.lowercased()) picked while opening"); quickTaps([at, f]); pause(1.8)
                    shot("\(control.lowercased()) picked while opening")
                }
            } else { log("NOT FOUND \(other)"); dump(other) }
            // One menu opens as the other closes.
        }
        let place = beginning("Place, "), effort = beginning("Effort, ")
        if place.exists, effort.exists {
            let p = middle(place), e = middle(effort)
            p.tap(); pause(1.2)
            mark("morph place gives way to effort"); e.tap(); pause(1.6)
            shot("place gives way to effort")
            mark("morph effort gives way to the name list"); title.tap(); pause(1.6)
            shot("effort gives way to the name list")
            title.tap(); pause(1.2)
        }
    }

    // MARK: Progress

    private func menusProgress() {
        tab("progress")
        top()
        if let filters = find(["Filters"], wait: 2) {
            let at = middle(filters)
            turnRound("filters", at)
            at.tap(); pause(1.2)
            step("morph filter on", ["Upper"])
            shot("filter on")
            step("morph filters closed with one on", ["Done"])
            step("morph filter cleared", ["Clear filters"])
        } else { log("NOT FOUND Filters"); dump("filters") }
        top(1)
        let dots = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Actions for '"))
        let rows = reachable(dots)
        if let first = rows.first {
            let at = middle(first)
            turnRound("row actions", at)
            if rows.count > 1 {
                let next = middle(rows[1])
                next.tap(); pause(1.4)
                mark("morph row actions swapped to the one above"); at.tap(); pause(1.6)
                shot("row actions swapped")
                // By its whole name: "Pin exercises" at the top opens a card that covers all the rest.
                if let pin = exact("Pin") {
                    let on = middle(pin)
                    mark("morph row pinned"); on.tap(); pause(1.8)
                    shot("row pinned")
                    step("morph row unpinned open", ["Actions for "])
                    if let unpin = exact("Unpin") {
                        let off = middle(unpin)
                        mark("morph row unpinned"); off.tap(); pause(1.8)
                        shot("row unpinned")
                    } else { log("NOT FOUND Unpin"); dump("unpin") }
                } else { log("NOT FOUND Pin"); dump("pin") }
                recover("row actions")
            }
        } else { log("NOT FOUND a row's actions"); dump("row actions") }
        let groups = app.buttons.matching(NSPredicate(format: "value ENDSWITH 'collapsed' AND NOT (label BEGINSWITH 'Actions for ')"))
        if let group = reachable(groups).first {
            // On a small iPhone it stands just over the tab bar: the page moves up with what opens.
            let at = middle(group)
            mark("drag group held"); at.press(forDuration: 0.8); pause(1.8)
            shot("group actions")
            mark("drag group held again"); at.press(forDuration: 0.8); pause(1.6)
            shot("group actions closed")
        } else { log("NOT FOUND a muscle group"); dump("muscle group") }
    }

    // MARK: Settings > Schedule > Weekly

    private func menusSchedule() {
        tab("settings")
        guard step("Settings Schedule", ["Schedule"], scroll: true) else { return }
        marginDrag("scroll down the schedule", up: 260)
        step("morph weekly", ["Weekly"])
        for (name, day) in [("weekday near the top", "Monday"), ("weekday near the bottom", "Saturday")] {
            let e = beginning("\(day): ")
            guard e.waitForExistence(timeout: 2) else { log("NOT FOUND \(day)"); dump(day); continue }
            reveal(day, e)
            mark("card \(name) opens"); middle(e).tap(); pause(1.8)
            shot(name)
            // Beside it: near the bottom the menu opens upward and can reach the top bar.
            mark("card \(name) closes"); point(app.frame.width * 0.1, app.frame.height * 0.45).tap(); pause(1.6)
            if !tabBarReady { closeCard(name) }
            mark("card \(name) opens to pick"); middle(e).tap(); pause(1.6)
            step("card \(name) picked", ["Cardio", "Rest"])
            shot("\(name) picked")
        }
        step("morph rotation", ["Rotation"])
        back("Schedule")
        recover("schedule page")
    }

    // MARK: Workout

    private func menusWorkout() {
        tab("today")
        // The menus left a class chosen, which is logged and never started.
        if workoutName.waitForExistence(timeout: 3) {
            point(workoutName.frame.minX + 40, workoutName.frame.midY).tap(); pause(1.4)
            step("morph pull picked", ["Pull"])
            pause(0.8)
        }
        guard step("start workout", ["Start ", "Continue workout"], scroll: true) else { return }
        workoutTop()
        let place = beginning("Place, ")
        if place.waitForExistence(timeout: 2) {
            let at = middle(place)
            turnRound("workout place", at)
            at.tap(); pause(1.4)
            step("morph workout place picked", ["Apartment"])
            shot("workout place picked")
            at.tap(); pause(1.4)
            step("morph workout place back", ["Gym"])
        } else { log("NOT FOUND the workout's place"); dump("workout place") }
        if step("morph warm-up on", ["Do my own", "Add a warm-up", "Warm-up"]) {
            step("morph warm-up logged", ["Log warm-up", "Log set"])
            allowNotifications()
            // Clear of the top bar first: a tap on it there opened the chart instead.
            reveal("Done warming up", app.buttons["Done warming up"].firstMatch)
            step("morph warm-up off", ["Done warming up"])
            let row = beginning("Warm-up, ")
            if row.exists {
                reveal("the warm-up row", row)
                mark("card warm-up options opens"); row.press(forDuration: 0.8); pause(1.8)
                shot("warm-up options")
                mark("card warm-up options closes"); point(app.frame.midX, app.frame.height * 0.06).tap(); pause(1.6)
                if !tabBarReady { closeCard("warm-up options") }
                mark("card warm-up options opens again"); row.press(forDuration: 0.8); pause(1.6)
                step("card warm-up made regular", ["Make regular set"])
                shot("warm-up made regular")
                recover("warm-up options")
            } else { log("NOT FOUND the warm-up row"); dump("warm-up row") }
        }
        workoutTop()
        if step("exercise picker", ["Add exercise"], scroll: true) {
            let rows = app.buttons.matching(NSPredicate(format: "NOT (identifier BEGINSWITH 'workoutRow.') AND (label CONTAINS 'Chest Supported' OR label CONTAINS 'Hammer Curls' OR label CONTAINS 'Single Arm' OR label CONTAINS 'Face Pulls' OR label CONTAINS 'Weighted Chin Ups')"))
            if let row = reachable(rows).first {
                let at = middle(row)
                mark("card exercise options opens"); at.press(forDuration: 0.8); pause(1.8)
                shot("exercise options")
                step("card exercise rename", ["Rename"])
                shot("exercise rename")
                closeCard("exercise rename")
            } else { log("NOT FOUND a name in the picker"); dump("picker rows") }
            closeCard("picker")
            recover("picker")
        }
    }
}
