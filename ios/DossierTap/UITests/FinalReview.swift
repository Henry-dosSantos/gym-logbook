import XCTest

/// The movements no other film covers (typing on the number pad, warm-ups, rest buttons, month changes, plan editing,
/// goals, import, cards interrupted while they move). Run alone with TOUR_ONLY=final and TOUR_PART=workout, rows,
/// history, progress, settings, extras or finish; every step is marked, so the frames can be printed and read (TOUR_FILM). A control that is not found is
/// logged with what is on screen, and the rest still runs.
extension LaunchTour {
    func finalReview() {
        let part = ProcessInfo.processInfo.environment["TOUR_PART"] ?? ""
        if part.isEmpty || part == "workout" { finalToday(); finalWorkout() }
        if part.isEmpty || part == "rows" { finalRows(); finalFinish() }
        if part.isEmpty || part == "history" { finalHistory() }
        if part.isEmpty || part == "progress" { finalPlan(); finalProgress() }
        if part.isEmpty || part == "settings" { finalSettings(); finalInterruptions() }
        if part.isEmpty || part == "extras" { finalLists(); finalGroups() }
        if part.isEmpty || part == "extras" || part == "finish" { finalCardio(); finalNoSummary() }
        if part == "plan" { finalPlan() }
        if part.isEmpty || part == "typing" { finalPageFields() }
        if part == "turns" { finalTurns(); finalSchedule() }
        if part == "menus" { menuReview() }
        if part == "digits" { finalDigits() }
    }

    /// Every number box typed in and cleared, one key at a time and then fast. Each box's place is logged, so a film can
    /// be searched for digits drawn outside it.
    func finalDigits() {
        func box(_ name: String) {
            let f = app.textFields.matching(NSPredicate(format: "hasKeyboardFocus == true")).firstMatch
            guard f.waitForExistence(timeout: 2) else { log("NOT FOUND the typed box for \(name)"); dump(name); return }
            let r = f.frame
            log("BOX \(name.replacingOccurrences(of: " ", with: "_")) \(r.minX) \(r.minY) \(r.width) \(r.height) \(app.frame.width) \(app.frame.height)")
        }
        func enter(_ name: String, _ text: String) {
            box(name)
            keys(name, text)
            keys(name, String(repeating: "<", count: text.count))
            let f = app.textFields.matching(NSPredicate(format: "hasKeyboardFocus == true")).firstMatch
            guard f.exists else { return }
            mark("drag \(name) fast"); f.typeText(text); pause(1.2)
            mark("drag \(name) fastdel")
            f.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: text.count)); pause(1.2)
            keys(name, String(text.prefix(2)))
            shot("\(name) typed")
        }
        tab("today")
        guard step("start workout", ["Start ", "Continue workout"], scroll: true) else { return }
        workoutTop()
        if number("weight card opens", "Weight") { enter("weight", "142.5"); step("close weight card done", ["Done"]) }
        if number("reps card opens", "Reps") { enter("reps", "12"); step("close reps card done", ["Done"]) }
        step("morph log set a", ["Log set"])
        allowNotifications()
        workoutTop()
        let set1 = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Set 1, '")).firstMatch
        if set1.exists { tapMarked("set card opens", set1); enter("set", "95"); step("close set card", ["Save"]) }
        recover("set card")
        tab("settings")
        if step("Settings Rest timer", ["Rest timer"], scroll: true) {
            let f = app.textFields.matching(NSPredicate(format: "label BEGINSWITH 'Warm-up'")).firstMatch
            if f.waitForExistence(timeout: 2) { tapMarked("warm-up rest", f); enter("rest", "90"); f.typeText("\n"); pause(1) }
            back("Rest timer")
        }
        recover("rest page")
        tab("progress")
        if step("exercise chart", ["Bench", "Squats", "RDLs"], scroll: true),
           step("goal card opens", ["Set a goal", "Edit the goal", "Goal:"], scroll: true), let w = field("Weight in") {
            tapMarked("morph goal weight", w); enter("goal", "315")
        }
        recover("goal")
        tab("history")
        top()
        let upcoming = app.buttons.matching(NSPredicate(format: "(label CONTAINS[c] 'suggested' OR label CONTAINS[c] 'planned') AND NOT (label CONTAINS ', Today')")).firstMatch
        if upcoming.exists, upcoming.isHittable { tapMarked("morph upcoming day", upcoming) }
        if step("plan card opens", ["Plan day", "Edit plan"]) {
            let w = app.textFields["Set 1 weight"].firstMatch
            if w.waitForExistence(timeout: 3), w.isHittable { tapMarked("morph plan cell", w); enter("plan", "165") }
            else { log("NOT FOUND plan cell"); dump("plan cell") }
        }
    }

    /// Settings > Schedule from Rotation to Weekly and back: the rows take each other's place.
    func finalSchedule() {
        tab("settings")
        if step("Settings Schedule", ["Schedule"], scroll: true) {
            marginDrag("scroll down the schedule", up: 260)
            step("morph weekly", ["Weekly"])
            shot("weekly")
            if step("weekday card", ["Monday", "Tuesday"]) { shot("weekday card"); closeCard("weekday card") }
            step("morph rotation", ["Rotation"])
            back("Schedule")
        }
        recover("schedule page")
    }

    /// The exercise name swiped on, back and on again: each time the old one leaves by the side the new one doesn't use.
    func finalTurns() {
        tab("today")
        guard step("start workout", ["Start ", "Continue workout"], scroll: true) else { return }
        workoutGestures()
        workoutGestures()
    }

    /// Fields on a Settings page, tapped low on the screen: the page must glide up for the keyboard and back down.
    func finalPageFields() {
        tab("settings")
        for (page, label) in [("Rest timer", "phrase"), ("Schedule", "sport")] {
            guard step("Settings \(page)", [page], scroll: true) else { continue }
            let foot = app.frame.height - 100
            let low = NSPredicate(format: page == "Schedule" ? "label BEGINSWITH 'Sport' OR placeholderValue BEGINSWITH 'Sport'"
                                                              : "NOT (label BEGINSWITH 'Warm-up')")
            let f = app.textFields.matching(low).firstMatch
            for _ in 0..<8 where !(f.exists && f.isHittable && f.frame.maxY < foot) { marginDrag("scroll to the \(label) field", up: 120) }
            guard f.exists, f.isHittable else { log("NOT FOUND the \(label) field"); dump("\(label) field"); back(page); continue }
            log("the \(label) field at y \(Int(f.frame.minY)) to \(Int(f.frame.maxY))")
            tapMarked("morph \(label) field", f)
            pause(1)
            shot("\(label) field typing")
            mark("morph \(label) field done")
            f.typeText("\n")
            pause(settle)
            back(page)
            recover("\(page) page")
        }
    }

    // MARK: Helpers

    /// A marked tap on the first of `labels` in reach. Not found: logged, and false.
    @discardableResult
    func step(_ name: String, _ labels: [String], scroll: Bool = false, wait: Double = 2.5) -> Bool {
        // The tour's own scrolling is not the last step's movement.
        if scroll, find(labels, wait: 1) == nil { mark("scroll to \(name)") }
        guard let e = scroll ? findScrolling(labels) : find(labels, wait: wait) else {
            log("NOT FOUND \(labels) for \(name)")
            dump(name)
            return false
        }
        tapMarked(name, e)
        return true
    }

    /// The big number itself, by its tile: "Weight" alone also begins "Weighted Chin Ups".
    @discardableResult
    func number(_ name: String, _ label: String) -> Bool {
        guard let e = numberTile(label) else { log("NOT FOUND the \(label) number for \(name)"); dump(name); return false }
        tapMarked(name, e)
        return true
    }

    /// Keys pressed one at a time on the keypad, each marked, so every digit's roll is on film.
    func keys(_ name: String, _ text: String) {
        for (i, c) in text.enumerated() {
            let label = c == "<" ? "Delete" : String(c)
            // The first letter of a name: the keyboard shows capitals.
            let capital = app.keyboards.keys[label.uppercased()].firstMatch
            var k = app.keyboards.keys[label].firstMatch
            if label.count == 1, !k.waitForExistence(timeout: 1), capital.exists { k = capital }
            guard k.waitForExistence(timeout: 3), k.isHittable else {
                log("NOT FOUND key \(label) for \(name)"); dump("keypad \(name)"); return
            }
            let at = k.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            _ = at.screenPoint
            mark("drag \(name) key\(i) \(label == "Delete" ? "del" : label)")
            at.tap()
            pause(1.1)
        }
        alive(name)
    }

    /// The first few of a query's elements that a finger can reach.
    func reachable(_ query: XCUIElementQuery) -> [XCUIElement] {
        var found: [XCUIElement] = []
        for i in 0..<min(query.count, 12) {
            let e = query.element(boundBy: i)
            if e.isHittable, clear(e) { found.append(e) }
        }
        return found
    }

    func field(_ label: String) -> XCUIElement? {
        // The page behind a card can have a field of the same name.
        let all = app.textFields.matching(NSPredicate(format: "label BEGINSWITH[c] %@ OR placeholderValue BEGINSWITH[c] %@",
                                                      label, label))
        if all.firstMatch.waitForExistence(timeout: 2),
           let f = (0..<min(all.count, 6)).map({ all.element(boundBy: $0) }).first(where: { $0.isHittable }) { return f }
        log("NOT FOUND the field \(label)")
        dump("field \(label)")
        return nil
    }

    /// iOS asks about notifications at the first rest. Left standing, its question covers the next steps.
    func allowNotifications() {
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        if ask.waitForExistence(timeout: 4) { ask.tap(); pause(1) }
    }

    /// Pulls the page, slowly and in the left margin, until all of `e` stands between the top bar and the tab bar.
    func reveal(_ name: String, _ e: XCUIElement) {
        let y = app.frame.height * 0.5
        for _ in 0..<10 {
            let f = e.frame
            if f.minY > 90, f.maxY < app.frame.height - 130 { return }
            let want = f.minY - 130, half = (want < 0 ? -1 : 1) * min(120, max(20, abs(want) / 2))
            mark("scroll to \(name)")
            point(6, y + half).press(forDuration: 0.02, thenDragTo: point(6, y - half),
                                     withVelocity: XCUIGestureVelocity(rawValue: 250), thenHoldForDuration: 0.6)
            pause(0.8)
        }
        log("NOT IN VIEW \(name) \(e.frame)")
    }

    /// Sideways over an element, slowly enough to be a drag.
    func sideways(_ name: String, _ e: XCUIElement, by dx: CGFloat, from x: CGFloat = 0.7, velocity: CGFloat = 500) {
        let start = e.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5))
        drag("drag \(name)", from: start, to: start.withOffset(CGVector(dx: dx, dy: 0)), velocity: velocity)
    }

    /// Pulls the page, slowly and in the left margin, until `e` begins just under the top bar.
    func raise(_ name: String, _ e: XCUIElement) {
        let y = app.frame.height * 0.5
        for _ in 0..<8 {
            let want = e.frame.minY - 112
            if abs(want) < 20 { return }
            // The page glides on a little after the finger, and takes less than 40 points for a tap.
            let half = (want < 0 ? -1 : 1) * min(110, max(21, abs(want) * 0.4))
            mark("scroll to \(name)")
            point(6, y + half).press(forDuration: 0.02, thenDragTo: point(6, y - half),
                                     withVelocity: XCUIGestureVelocity(rawValue: 200), thenHoldForDuration: 0.6)
            pause(0.8)
        }
    }

    /// Holds a row, carries it to a height of the screen and keeps it there: at the page's edge the page must scroll
    /// under it while the row stays with the finger.
    func carry(_ name: String, _ e: XCUIElement, downTo y: CGFloat) {
        let grip = e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let x = grip.screenPoint.x
        mark("drag \(name)")
        grip.press(forDuration: 0.6, thenDragTo: point(x, y), withVelocity: .slow, thenHoldForDuration: 1.5)
        mark("drop \(name)")
        pause(settle)
        alive(name)
        shot(name)
    }

    /// Holds a row, carries it past the next one below and lets go: it must glide into place from where it is let go.
    func reorder(_ name: String, _ from: XCUICoordinate, past to: XCUICoordinate) {
        mark("drag \(name)")
        from.press(forDuration: 0.8, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.4)
        mark("drop \(name)")
        pause(settle)
        alive(name)
        shot(name)
    }

    func top(_ swipes: Int = 3) {
        mark("scroll to the top")
        for _ in 0..<swipes { app.swipeDown(velocity: .fast) }
        pause(1)
    }

    // MARK: Today

    func finalToday() {
        tab("today")
        let name = workoutName
        if name.waitForExistence(timeout: 4) {
            let at = point(name.frame.minX + 40, name.frame.midY)
            mark("morph names open"); at.tap(); pause(settle)
            // A name's own actions: swiped out, Hide, Undo.
            if let legs = exact("Legs") {
                sideways("name row", legs, by: -170)
                shot("name row actions")
                if step("morph name hidden", ["Hide"]) {
                    shot("name hidden")
                    step("morph name hidden undo", ["Undo"])
                }
            }
            if step("new workout card", ["New workout"]) {
                shot("new workout card")
                let box = app.textFields["Name"].firstMatch
                if box.exists, box.isHittable { tapMarked("keypad for a name", box) }
                keys("new workout name", "ar")
                shot("new workout typed")
                step("close new workout card", ["Cancel"])
            }
            recover("name list")
            if exact("New workout", wait: 0.5) != nil { at.tap(); pause(1) }
        }
    }

    // MARK: Workout

    func finalWorkout() {
        guard step("start workout", ["Start ", "Continue workout"], scroll: true) else { return }
        workoutTop()
        shot("workout")
        // The number pad: the card rises with it, the whole number is picked, each digit rolls.
        if number("weight card opens", "Weight") {
            shot("weight card selected")
            keys("weight", "142.5")
            shot("weight card typed")
            keys("weight", "<<")
            step("close weight card done", ["Done"])
            shot("weight typed on the page")
        }
        if number("reps card opens", "Reps") {
            keys("reps", "12")
            shot("reps card typed")
            step("close reps card done", ["Done"])
        }
        // Closed without typing: nothing may change.
        if number("weight card opens again", "Weight") { step("close weight card untouched", ["Cancel"]) }
        step("morph kg", ["Switch between pounds and kilograms"])
        shot("kg")
        step("morph lb", ["Switch between pounds and kilograms"])
        if let plus = exact("Increase weight") {
            mark("morph hold plus"); plus.press(forDuration: 1.6); pause(settle); alive("hold plus")
        }
        // Warm-up.
        if step("morph warm-up on", ["Warm-up"]) {
            step("morph warm-up logged", ["Log warm-up", "Log set"])
            step("morph warm-up logged 2", ["Log warm-up", "Log set"])
            shot("warm-ups logged")
            // Clear of the top bar first: a tap on it there opened the chart instead.
            reveal("Done warming up", app.buttons["Done warming up"].firstMatch)
            step("morph warm-up off", ["Done warming up"])
            let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Warm-up, '")).firstMatch
            if row.exists, row.isHittable {
                sideways("warm-up row", row, by: -150)
                shot("warm-up row swiped")
                if step("morph warm-up deleted", ["Delete warm-up"]) { step("morph warm-up delete undo", ["Undo"]) }
                let held = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Warm-up, '")).firstMatch
                if held.exists, held.isHittable {
                    mark("drag warm-up hold"); held.press(forDuration: 0.9); pause(settle)
                    shot("warm-up options")
                    step("morph warm-up made regular", ["Make regular set"])
                    recover("warm-up options")
                }
            } else { log("NOT FOUND warm-up row"); dump("warm-up row") }
        }
        workoutTop()
        if step("morph log set a", ["Log set"]), !tabBarReady { closeCard("weight before log") }
        // Rest: the ring and the numbers follow each button; Skip morphs the timer back into the date.
        if step("rest card", ["Rest timer"]) {
            shot("rest card")
            step("morph rest plus 15", ["15 seconds more"])
            step("morph rest minus 15", ["15 seconds less"])
            step("morph rest skip", ["Skip rest"])
            if !tabBarReady { closeCard("rest card") }
        }
        workoutTop()
        step("morph log set b", ["Log set"])
        // A logged set fixed on the number pad, then deleted.
        let set1 = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Set 1, '")).firstMatch
        if set1.exists {
            tapMarked("set card opens", set1)
            shot("set card")
            keys("set weight", "95")
            if let r = field("Reps") { tapMarked("morph set next box", r); keys("set reps", "7") }
            shot("set card typed")
            step("close set card saved", ["Save"])
            shot("set saved")
            if set1.exists, set1.isHittable {
                tapMarked("set card opens again", set1)
                if step("set delete question", ["Delete set"]) {
                    shot("set delete question")
                    let yes = app.buttons.matching(NSPredicate(format: "label ==[c] 'Delete set 1' OR label ==[c] 'Delete set'"))
                    if let b = (0..<min(yes.count, 4)).map({ yes.element(boundBy: $0) }).last(where: { $0.isHittable }) {
                        tapMarked("morph set deleted", b)
                    }
                }
            }
        } else { log("NOT FOUND a logged set"); dump("set card") }
        recover("set card")
        workoutTop()
        // The rep range steppers open in place.
        if step("morph range open", ["Rep range, "]) {
            shot("range open")
            step("morph range more", ["More"])
            step("morph range close", ["Rep range, "])
        }
        workoutTop()
    }

    /// The second half of the workout page: note, picker, options, the list's rows, supersets.
    func finalRows() {
        tab("today")
        guard step("start workout", ["Start ", "Continue workout"], scroll: true) else { return }
        workoutTop()
        for i in 1...2 { if step("morph log set \(i)", ["Log set"]), !tabBarReady { closeCard("weight before log") } }
        allowNotifications()
        // The row of the exercise with sets: only a row with sets swipes aside, over the others a swipe turns the page.
        let logged = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'workoutRow.' AND selected == true"))
            .firstMatch.identifier
        if step("exercise note card", ["Add a note to", "Edit the note on"], scroll: true) {
            app.typeText("Pause at the bottom")
            step("close note saved", ["Done"])
            shot("exercise note")
        }
        // The picker: search, pick a new one.
        if step("exercise picker", ["Add exercise"], scroll: true) {
            if let f = field("Search") {
                f.tap(); pause(1.2)
                keys("picker search", "cur")
                shot("picker search")
                step("morph picker clear", ["Clear"])
                step("morph picker catalog", ["Catalog"])
                step("morph picker yours", ["Yours"])
                // On a busy Mac iOS asks this late, over the keyboard.
                allowNotifications()
                keys("picker new name", "zz")
                step("exercise added", ["Add zz", "Add exercise", "Add"])
                shot("exercise added")
            }
            recover("picker")
        }
        // The bar while scrolled down: its name must take a tap anywhere in its pill.
        marginDrag("scroll down for options", up: 260)
        if let o = button("Workout options") as XCUIElement?, !(o.exists && o.isHittable) {
            marginDrag("scroll further down for options", up: 200)
        }
        if let o = button("Workout options") as XCUIElement?, o.exists {
            log("RECT bar_title \(Int(o.frame.minX)) \(Int(o.frame.minY)) \(Int(o.frame.width)) \(Int(o.frame.height))")
            if o.isHittable {
                tapMarked("options card", o)
                shot("options card")
                // Renamed on a card: the new name comes in at the top once the card is gone.
                if step("morph rename card", ["Rename"]) {
                    let name = app.textFields.firstMatch
                    if name.waitForExistence(timeout: 2) {
                        tapMarked("rename keypad", name)
                        app.typeText("b")
                        step("close day renamed", ["Save"])
                        shot("day renamed")
                    }
                }
                if !tabBarReady { closeCard("options card") }
            } else { log("NOT HITTABLE workout options") }
        }
        // A row of the workout's list, swiped to its buttons and back.
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'workoutRow.'"))
        let row = app.buttons[logged]
        if !logged.isEmpty, row.exists {
            reveal("the logged row", row)
            // Let go before the first stop it slides back; past it a note opens; most of the way asks to delete.
            sideways("workout row let back", row, by: -50, velocity: 200)
            shot("workout row let back")
            sideways("workout row note", row, by: -170)
            shot("workout row note")
            recover("workout row note")
            reveal("the logged row again", row)
            sideways("workout row far", row, by: -max(240, row.frame.width * 0.7), from: 0.95)
            shot("workout row far")
            if let no = exact("Cancel", wait: 1) { mark("close row delete question"); no.tap(); pause(closing) }
        } else { log("NOT FOUND a logged row"); dump("workout rows") }
        recover("workout rows")
        let shown = (0..<rows.count).map { rows.element(boundBy: $0) }
        // On a small screen two tall rows fit only with the first one near the top.
        if let first = zip(shown, shown.dropFirst()).first(where: { $0.value as? String != "In a superset" && $1.value as? String != "In a superset" })?.0 {
            raise("rows to reorder", first)
        }
        if let (a, b) = zip(shown, shown.dropFirst()).first(where: { a, b in
            a.value as? String != "In a superset" && b.value as? String != "In a superset"
                && a.isHittable && clear(b) && b.frame.maxY < app.frame.height - 120 && a.frame.minY > 90
        }) {
            reorder("workout row past the next", a.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)),
                    past: b.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
            let bar = app.buttons["tab.today"].frame
            if let c = shown.first(where: { $0.exists && $0.isHittable && $0.frame.minY > 90 && clear($0) }), bar.minY > 0 {
                carry("workout row to the edge", c, downTo: bar.minY - 12)
            }
        } else { log("NOT FOUND two plain rows to reorder"); dump("reorder") }
        supersetDrags()
        workoutTop()
    }

    // MARK: Finish

    func finalFinish() {
        guard step("finish question", ["Finish workout"]) else { return }
        if let yes = find(["Finish"], wait: 2) { tapMarked("summary opens", yes) }
        pause(1.5)
        shot("summary")
        let lines = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS ', Set 1, '"))
        if lines.count > 0, lines.element(boundBy: 0).isHittable {
            sideways("summary row", lines.element(boundBy: 0), by: -130)
            shot("summary row")
            if let no = exact("Cancel", wait: 1) { mark("close summary question"); no.tap(); pause(closing) }
        }
        closeCard("summary")
        recover("summary")
        tab("today")
        shot("finished home")
        // Cardio logged from Today: the minutes typed, the row coming in, swiped away.
        if step("cardio list", ["Log cardio"], scroll: true) {
            if step("morph cardio form", ["Indoor Walk", "Indoor Cycling"]) {
                shot("cardio form")
                let minutes = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Minutes'")).firstMatch
                if minutes.exists {
                    let f = minutes.frame
                    mark("minutes card opens"); point(f.midX, f.minY + f.height * 0.36).tap(); pause(settle)
                    shot("minutes card")
                    keys("minutes", "32")
                    shot("minutes typed")
                    step("close minutes card", ["Save"])
                    shot("minutes on the form")
                }
                if let logIt = exact("Log") { tapMarked("morph cardio saved", logIt) }
                else { log("NOT FOUND Log for today's cardio"); dump("cardio on today") }
                shot("cardio on today")
            }
            recover("cardio")
        }
    }

    // MARK: History

    func finalHistory() {
        tab("history")
        top()
        shot("history month")
        step("morph previous month", ["Previous month"])
        shot("previous month")
        step("morph previous month 2", ["Previous month"])
        step("morph next month", ["Next month"])
        // The year and month panel.
        let title = app.buttons.matching(NSPredicate(format: "label MATCHES '.*[A-Za-z]+ 20[0-9][0-9].*'")).firstMatch
        if title.exists, title.isHittable {
            tapMarked("morph months open", title)
            shot("months open")
            step("morph previous year", ["Previous year"])
            step("morph month picked", ["Mar", "March"])
            shot("month picked")
        }
        backToToday()
        // Month to week and back, by a drag on the days.
        let logged = app.buttons.matching(NSPredicate(format: "(label CONTAINS ', Push' OR label CONTAINS ', Pull' OR label CONTAINS ', Legs') AND NOT (label CONTAINS 'Planned') AND NOT (label CONTAINS 'Suggested')"))
        if logged.count > 0 {
            let day = logged.element(boundBy: logged.count - 1)
            if day.isHittable { tapMarked("morph day picked", day) }
            let f = day.frame
            // Slowly: the ring follows the finger from day to day.
            drag("drag across the days", from: point(f.midX, f.midY), to: point(f.midX, f.midY - 150), velocity: 300)
            // A flick: the month folds into the week, and out again.
            func flick(_ name: String, up: Bool) {
                let from = point(app.frame.midX, up ? 330 : 190), to = point(app.frame.midX, up ? 190 : 330)
                mark("drag \(name)")
                from.press(forDuration: 0.01, thenDragTo: to, withVelocity: XCUIGestureVelocity(rawValue: 1800), thenHoldForDuration: 0)
                pause(settle)
                alive(name)
                shot(name)
            }
            flick("month to week", up: true)
            if exact("Next week") != nil {
                step("morph next week", ["Next week"])
                step("morph previous week", ["Previous week"])
                shot("previous week")
            } else { log("NOT FOUND the week after a flick up") }
            flick("week to month", up: false)
            backToToday()
            // A day with a workout, so there is one to edit.
            let past = logged.firstMatch
            if past.exists, past.isHittable { tapMarked("morph logged day", past) }
        }
        // The logged workout, edited: a set typed, one added, one exercise removed, then thrown away.
        if step("edit workout opens", ["Edit workout"], scroll: true) {
            shot("edit workout")
            let set = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Set 1, '")).firstMatch
            if set.exists, set.isHittable {
                tapMarked("edit set card opens", set)
                keys("edit set weight", "150")
                shot("edit set typed")
                step("close edit set saved", ["Save"])
            }
            step("morph edit set added", ["Add set"])
            shot("edit set added")
            let minus = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Remove '")).firstMatch
            if minus.exists, minus.isHittable {
                tapMarked("morph edit remove armed", minus)
                step("morph edit exercise removed", ["Confirm delete"])
            }
            if step("edit discard question", ["Close"]) {
                shot("edit discard question")
                step("close edit discarded", ["Discard changes"])
            }
        }
        recover("edit workout")
    }

    /// The calendar's own Today button (the tab has the same name).
    func backToToday() {
        let b = app.buttons.matching(NSPredicate(format: "label == 'Today' AND NOT (identifier BEGINSWITH 'tab.')")).firstMatch
        if b.exists, b.isHittable { tapMarked("morph back to today", b); shot("back to today") } else { log("NOT FOUND the calendar's Today") }
    }

    func finalPlan() {
        tab("history")
        top()
        let upcoming = app.buttons.matching(NSPredicate(format: "(label CONTAINS[c] 'suggested' OR label CONTAINS[c] 'planned') AND NOT (label CONTAINS ', Today')"))
        guard upcoming.count > 0, upcoming.element(boundBy: 0).isHittable else { log("NOT FOUND an upcoming day"); return }
        tapMarked("morph upcoming day", upcoming.element(boundBy: 0))
        shot("upcoming day")
        // The calendar's Today button is there once another day is picked: back, and to that day again.
        backToToday()
        if upcoming.count > 0, upcoming.element(boundBy: 0).isHittable {
            tapMarked("morph upcoming day again", upcoming.element(boundBy: 0))
        }
        // Another workout for the day: its rows change.
        let names = app.buttons.matching(NSPredicate(format: "label == 'Push' OR label == 'Pull' OR label == 'Legs'"))
        if names.count > 0, names.element(boundBy: 0).isHittable {
            let now = names.element(boundBy: 0).label
            tapMarked("morph plan names", names.element(boundBy: 0))
            if let other = ["Push", "Pull", "Legs"].first(where: { $0 != now && exact($0, wait: 0.3) != nil }), let b = exact(other) {
                tapMarked("morph plan changed", b)
                shot("plan changed")
            }
        }
        guard step("plan card opens", ["Plan day", "Edit plan"]) else { return }
        shot("plan card")
        // The first exercise opens with the card and fills a small screen: closed, the next ones are in reach.
        let first = app.buttons.matching(NSPredicate(format: "value == 'Expanded'")).firstMatch
        // Its first number, with the list at its top.
        let top = app.textFields["Set 1 weight"].firstMatch
        if first.exists, top.exists, top.isHittable {
            log("the first cell at y \(Int(top.frame.minY)) to \(Int(top.frame.maxY))")
            tapMarked("morph plan top cell", top)
            // Another one while the keypad is up: Done over the keypad must not take the list's touches.
            let below = app.textFields["Set 1 reps"].firstMatch
            if below.exists, below.isHittable {
                tapMarked("morph plan next cell", below)
                let typed = app.textFields.matching(NSPredicate(format: "hasKeyboardFocus == true")).firstMatch
                if !typed.exists || typed.label != below.label { log("NOT FOCUSED the second cell") }
            }
            step("morph plan top cell done", ["Done"])
        }
        if first.exists, first.isHittable { tapMarked("morph plan row closes", first); shot("plan rows") }
        let handles = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Move '"))
        if handles.count > 2, handles.element(boundBy: 2).isHittable {
            // Down to the edge and held there: the page scrolls under the row, which stays with the finger.
            let foot = app.buttons["Save changes"].exists ? app.buttons["Save changes"].frame.minY : app.frame.height - 60
            carry("plan row to the edge", handles.element(boundBy: 0), downTo: foot - 12)
            reveal("the first plan row", handles.element(boundBy: 0))
            reorder("plan row past the next", handles.element(boundBy: 1).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)),
                    past: handles.element(boundBy: 2).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        } else { log("NOT FOUND plan rows to reorder") }
        let row = app.buttons.matching(NSPredicate(format: "value == 'Collapsed'")).firstMatch
        if row.exists, row.isHittable {
            tapMarked("morph plan row opens", row)
            shot("plan row open")
            let w = app.textFields["Set 1 weight"].firstMatch
            if w.waitForExistence(timeout: 2), w.isHittable {
                tapMarked("morph plan cell", w)
                keys("plan weight", "165")
                shot("plan weight typed")
                // By its whole name: "Next month" stands on the calendar behind the card.
                if let next = exact("Next") {
                    tapMarked("morph plan next", next)
                    keys("plan reps", "9")
                    shot("plan reps typed")
                } else { log("NOT FOUND Next over the keypad"); dump("plan next") }
                step("morph plan done typing", ["Done"])
                // One the keypad covers: the list must glide it up.
                let low = (1...5).map { app.textFields["Set \($0) weight"].firstMatch }
                    .last { $0.exists && $0.isHittable && $0.frame.maxY < app.frame.height - 75 }
                if let low {
                    log("the low cell at y \(Int(low.frame.minY)) to \(Int(low.frame.maxY))")
                    tapMarked("morph plan low cell", low)
                    log("the low cell is now at y \(Int(low.frame.minY)) to \(Int(low.frame.maxY))")
                    shot("plan low cell")
                    step("morph plan low cell done", ["Done"])
                }
                // The list pulled down while typing: it springs back, and the keypad and Done stay where they are.
                if w.exists, w.isHittable {
                    tapMarked("morph plan cell again", w)
                    drag("drag plan list while typing", from: point(40, w.frame.midY), to: point(40, app.frame.height - 40), velocity: 500)
                    shot("plan list pulled while typing")
                    if app.keyboards.firstMatch.exists { step("morph plan cell again done", ["Done"]) }
                }
            } else { log("NOT FOUND plan cell"); dump("plan cell") }
            step("morph plan set added", ["Add set"], scroll: true)
            shot("plan set added")
            step("morph plan set removed", ["Remove set 2", "Remove set 1"])
            shot("plan set removed")
            if step("plan range card", ["Rep range"]) { shot("plan range card"); closeCard("plan range card") }
        } else { log("NOT FOUND a plan row"); dump("plan row") }
        // Asked while typing: the keypad goes before the question comes, and nothing of it comes back over the page.
        func type(_ name: String) {
            if let cell = app.textFields.allElementsBoundByIndex.first(where: { $0.isHittable }) {
                tapMarked(name, cell)
            } else { log("NOT FOUND a plan cell for \(name)") }
        }
        type("morph plan cell before remove")
        if step("plan remove question", ["Remove plan"]) { closeCard("plan remove question") }
        type("morph plan cell before leaving")
        if step("plan discard question", ["Cancel"]) { step("close plan discarded", ["Discard changes"]) }
        recover("plan card")
    }

    // MARK: Progress

    func finalProgress() {
        tab("progress")
        top()
        if let f = field("Search exercises") {
            tapMarked("morph search focused", f)
            keys("progress search", "sq")
            shot("progress searched")
            step("morph search cleared", ["Clear search"])
            app.swipeDown(velocity: .fast); pause(1)
        }
        if step("morph filters open", ["Filters"]) {
            step("morph filter on", ["Upper"])
            shot("filtered")
            step("morph filter cleared", ["Clear filters", "Upper"])
            top(1)
            step("morph filters closed", ["Done"])
        }
        if step("pins card", ["Pin exercises"]) {
            step("morph pinned", ["Pin "])
            step("morph pinned another", ["Pin "])
            shot("two pinned")
            step("morph unpinned", ["Unpin "])
            closeCard("pins card")
            shot("pinned")
        }
        // An exercise held and carried up: its name rides over the finger into the box that opens.
        let dots = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Actions for '"))
        if let row = reachable(dots).last {
            let y = row.frame.midY
            mark("drag exercise to the pins")
            point(app.frame.width * 0.35, y).press(forDuration: 0.8, thenDragTo: point(app.frame.width * 0.45, 190),
                                                   withVelocity: .slow, thenHoldForDuration: 0.6)
            mark("drop exercise to the pins")
            pause(settle)
            alive("exercise to the pins")
            shot("pinned by hand")
        } else { log("NOT FOUND a row to carry to the pins") }
        guard step("exercise chart", ["Chest Supported Underhand", "Bench", "Squats", "RDLs"], scroll: true) else { return }
        shot("chart")
        // The period thumb glides to a finger that lands away from it.
        let period = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Period'")).firstMatch
        if period.exists {
            let f = period.frame, y = f.minY + min(34, f.height / 2)
            drag("drag period from afar", from: point(f.minX + 24, y), to: point(f.minX + 90, y), velocity: 200)
            shot("period dragged")
        }
        // A goal typed, saved, opened again, deleted.
        if step("goal card opens", ["Set a goal", "Edit the goal", "Goal:"], scroll: true) {
            shot("goal card")
            if let w = field("Weight in") {
                tapMarked("morph goal weight", w)
                keys("goal weight", "315")
                shot("goal typed")
            }
            step("morph goal more reps", ["More reps"])
            step("morph goal actual", ["Actual lift"])
            step("close goal saved", ["Save"])
            shot("goal on chart")
            // More reps than any set has: the chart says so instead of standing empty.
            if step("goal card for reps", ["Goal:", "Edit the goal"]) {
                if let more = exact("More reps") { for _ in 0..<14 { more.tap() }; pause(0.6) }
                step("close goal of many reps", ["Save"])
                recover("goal of many reps")
                shot("goal no set reaches")
                if find(["No sets of"], wait: 1) == nil { log("NOT FOUND No sets of N reps yet"); dump("goal no set reaches") }
            }
            if step("goal card again", ["Goal:", "Edit the goal"]) {
                step("morph goal remove armed", ["Remove goal"], scroll: true)
                step("close goal removed", ["Tap again to remove"])
                recover("goal")
            }
        }
        recover("goal card")
        tab("progress")
    }

    // MARK: Settings

    func finalSettings() {
        tab("settings")
        top(2)
        step("morph shorter rest", ["Shorter rest"])
        step("morph longer rest", ["Longer rest"])
        step("morph look auto", ["Auto"])
        if let look = exact(ProcessInfo.processInfo.environment["TOUR_LOOK", default: "dark"].contains("light") ? "Light" : "Dark") {
            tapMarked("morph look back", look)
        }
        top(1)
        if let f = field("Search settings") {
            tapMarked("morph settings search", f)
            keys("settings search", "rest")
            shot("settings searched")
            step("morph settings search cleared", ["Clear"])
            app.swipeDown(velocity: .slow); pause(1)
        }
        if step("Settings Rest timer", ["Rest timer"], scroll: true) {
            let toggles = app.switches
            log("switches \(toggles.count)")
            if let t = (0..<min(toggles.count, 6)).map({ toggles.element(boundBy: $0) }).first(where: { $0.label == "Rest timer" }) {
                let c = t.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5))
                mark("morph rest timer off"); c.tap(); pause(settle)
                shot("rest timer off")
                mark("morph rest timer on"); c.tap(); pause(settle)
            }
            back("Rest timer")
        }
        recover("rest timer page")
        finalSchedule()
        if step("Settings Rep ranges", ["Rep ranges"], scroll: true) {
            let ranges = app.buttons.matching(NSPredicate(format: "label CONTAINS ' reps'"))
            if let first = reachable(ranges).first {
                tapMarked("morph rep range opens", first)
                shot("rep range open")
                if reachable(ranges).count > 1 { tapMarked("morph rep range swapped", reachable(ranges)[1]) }
            } else { log("NOT FOUND rep ranges"); dump("rep ranges") }
            back("Rep ranges")
        }
        recover("rep ranges page")
        if step("Settings Workout colors", ["Workout colors"], scroll: true) {
            step("morph colors", ["Color"])
            step("morph palette", ["Jewel"])
            step("morph color row", ["Push", "Legs"])
            shot("color row")
            step("morph color row swapped", ["Pull", "Legs", "Cardio"])
            step("morph colors plain", ["Plain"])
            back("Workout colors")
        }
        recover("colors page")
        if step("Settings Help", ["Help and tips"], scroll: true) {
            if step("tutorial opens", ["How Dossier works"]) {
                shot("tutorial")
                for i in 1...4 where exact("Next", wait: 1) != nil { step("swipe tutorial \(i)", ["Next"]); shot("tutorial \(i)") }
                step("close tutorial", ["Start logging", "Skip"])
            }
            if step("beginner tips open", ["Lifting basics"]) { shot("beginner tips"); step("close beginner tips", ["Done"]) }
            if step("morph setup again", ["Set up again"]) {
                shot("setup welcome")
                for i in 1...7 { step("setup page \(i)", ["Continue"]); shot("setup \(i)") }
                step("setup back", ["Back"])
                step("setup page again", ["Continue"])
                step("morph setup skip tour", ["Skip the tour"])
                step("morph setup finished", ["Start"])
                pause(1)
                shot("after setup")
            }
        }
        recover("help page")
        tab("settings")
        if step("Settings Your log", ["Your log"], scroll: true) {
            if step("import opens", ["Import"]) {
                shot("import")
                if step("morph import ask", ["Continue"]) {
                    step("morph prompt copied", ["Copy prompt"])
                    shot("import ask")
                    step("morph import back", ["Back"])
                }
                step("close import", ["Back"])
            }
            back("Your log")
        }
        recover("log page")
    }

    // MARK: Progress lists, cardio in a workout, Finish without its summary

    func finalLists() {
        tab("progress")
        top()
        let dots = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Actions for '"))
        guard let first = (0..<min(dots.count, 12)).map({ dots.element(boundBy: $0) }).first(where: { $0.isHittable && clear($0) }) else {
            log("NOT FOUND a row's actions"); dump("progress actions"); return
        }
        let name = first.label
        func again(_ step: String) {
            if let e = button(name) as XCUIElement?, e.exists, e.isHittable { tapMarked(step, e) } else { log("NOT FOUND \(name) for \(step)") }
        }
        tapMarked("morph row actions open", first)
        shot("row actions")
        // One row's actions open as another's close above it.
        if let next = reachable(dots).first(where: { $0.label != name }) {
            tapMarked("morph row actions swapped", next)
            shot("row actions swapped")
            again("morph row actions swapped back")
        }
        again("morph row actions closed")
        again("morph row actions open again")
        if step("combine card", ["Combine"]) {
            shot("combine card")
            step("morph ungrouped", ["Ungroup"])
            let rows = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'curl' OR label CONTAINS[c] 'press' OR label CONTAINS[c] 'row'"))
            if let r = (0..<min(rows.count, 20)).map({ rows.element(boundBy: $0) }).last(where: { $0.isHittable }) {
                tapMarked("morph combine picked", r)
                shot("combine picked")
            }
            step("close combine card", ["Close"])
            recover("combine card")
        }
        again("morph row actions open 3")
        if step("groups card", ["Groups"]) {
            shot("groups card")
            step("morph group toggled", ["Arms", "Chest", "Back"])
            shot("group toggled")
            closeCard("groups card")
            recover("groups card")
        }
    }

    /// One muscle group opens as another closes: one below the open one, then one above it.
    func finalGroups() {
        tab("progress")
        top()
        let closed = app.buttons.matching(NSPredicate(format: "value ENDSWITH 'collapsed' AND NOT (label BEGINSWITH 'Actions for ')"))
        guard reachable(closed).count > 1 else { log("NOT FOUND muscle groups"); dump("muscle groups"); return }
        tapMarked("morph muscle group below", reachable(closed)[1])
        shot("muscle group below")
        if let above = reachable(closed).first {
            tapMarked("morph muscle group above", above)
            shot("muscle group above")
        }
    }

    func finalCardio() {
        tab("today")
        guard step("start workout", ["Start ", "Continue workout"], scroll: true) else { return }
        workoutTop()
        if step("exercise picker", ["Add exercise"], scroll: true) {
            // Cardio is in the catalog. The keys are waited for: the first keyboard comes seconds late.
            step("morph cardio catalog", ["Catalog"])
            if let f = field("Search") { f.tap(); pause(1.2); keys("cardio search", "walk") }
            let walk = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Indoor Walk'")).firstMatch
            if walk.waitForExistence(timeout: 2) { tapMarked("cardio added", walk) }
            else { log("NOT FOUND Indoor Walk"); dump("cardio search") }
            recover("picker")
        }
        workoutTop()
        shot("cardio in the workout")
        let minutes = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Minutes'")).firstMatch
        if minutes.exists {
            let f = minutes.frame
            mark("minutes card opens"); point(f.midX, f.minY + f.height * 0.36).tap(); pause(settle)
            keys("minutes", "25")
            step("close minutes card", ["Save", "Done"])
        }
        // Its whole name: "Log set" is there when the cardio was not added.
        let logButton = app.buttons.matching(NSPredicate(format: "label ==[c] 'Log'")).firstMatch
        if logButton.exists { reveal("the cardio's Log button", logButton) }
        if let logIt = exact("Log") {
            tapMarked("morph workout cardio logged", logIt)
            shot("workout cardio logged")
            step("morph workout cardio undone", ["Undo last cardio", "Undo"], scroll: true)
        } else { log("NOT FOUND Log for the cardio"); dump("cardio log") }
        shot("workout cardio undone")
        // Picked without a search: the Now card stands over the list and must keep still as the picker closes.
        workoutTop()
        if step("exercise picker again", ["Add exercise"], scroll: true) {
            let rows = app.buttons.matching(NSPredicate(format: "NOT (identifier BEGINSWITH 'workoutRow.') AND (label BEGINSWITH 'Chest Supported' OR label BEGINSWITH 'Hammer Curls' OR label BEGINSWITH 'Single Arm' OR label BEGINSWITH 'Face Pulls' OR label BEGINSWITH 'Weighted Chin Ups')"))
            if let row = reachable(rows).first { tapMarked("close picker by a pick", row) }
            else { log("NOT FOUND a name in the picker"); dump("picker again") }
            recover("picker again")
            shot("picked without a search")
        }
    }

    /// Settings > Today's workout > Summary after Finish off: Finish goes straight to Today.
    func finalNoSummary() {
        tab("settings")
        top(2)
        if step("Settings Today's workout", ["Today's workout"], scroll: true) {
            let t = app.switches["Summary after Finish"].firstMatch
            if t.exists {
                mark("morph summary off")
                t.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
                pause(settle)
                shot("summary off")
            } else { log("NOT FOUND Summary after Finish"); dump("summary switch") }
            back("Today's workout")
        }
        recover("finished workout page")
        // A workout with nothing logged ended when its tab was left, so there may be none to go back to.
        tab("today")
        guard step("start workout again", ["Start ", "Continue workout", "Back to workout"], scroll: true) else { return }
        workoutTop()
        // Back to an exercise with sets, then one set, so there is something to finish.
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'workoutRow.'"))
        if let row = (0..<rows.count).map({ rows.element(boundBy: $0) }).first(where: { $0.exists && $0.isHittable && clear($0) }) {
            tapMarked("morph exercise picked from the list", row)
        }
        workoutTop()
        if step("morph log set", ["Log set"]), !tabBarReady { closeCard("weight before log") }
        allowNotifications()
        workoutTop()
        if step("finish without summary", ["Finish workout"]), let yes = exact("Finish", wait: 1) {
            tapMarked("finish without summary answered", yes)
        }
        pause(1)
        shot("finished without summary")
        if selectedTab != "tab.today" { broken("Finish without the summary ended on \(selectedTab)", "finish without summary") }
    }

    // MARK: Interrupted movements

    /// Taps and drags that land while something else still moves.
    func finalInterruptions() {
        tab("today")
        top(1)
        guard let log = findScrolling(["Log cardio"]) else { self.log("NOT FOUND Log cardio"); return }
        let at = log.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        _ = at.screenPoint
        let above = point(app.frame.midX, 12)
        _ = above.screenPoint
        // Closed again while it rises.
        mark("drag card opened and closed at once"); at.tap(); above.tap(); pause(settle)
        alive("card closed while opening")
        recover("card closed while opening")
        // The grabber pulled at a slant, and let go half way: it springs back.
        if step("card for slanted drags", ["Log cardio"], scroll: true) {
            let g = app.buttons["Dismiss"]
            if g.exists {
                let s = grabStart(g)
                drag("drag card slanted back", from: s, to: s.withOffset(CGVector(dx: 90, dy: 70)), velocity: 250)
                let f = g.frame
                self.log("RECT close_drag_card_slanted_shut \(Int(f.minX)) \(Int(f.minY)) \(Int(f.width)) \(Int(f.height))")
                drag("close drag card slanted shut", from: s, to: s.withOffset(CGVector(dx: 120, dy: reach(g, 360))), velocity: 700)
            }
        }
        recover("slanted drags")
        // Flicked shut: a short, quick pull lets the card go on by itself.
        if step("card to flick shut", ["Log cardio"], scroll: true) {
            let g = app.buttons["Dismiss"]
            if g.exists {
                let s = grabStart(g), f = g.frame
                self.log("RECT close_drag_card_flicked_shut \(Int(f.minX)) \(Int(f.minY)) \(Int(f.width)) \(Int(f.height))")
                drag("close drag card flicked shut", from: s, to: s.withOffset(CGVector(dx: 0, dy: 120)), velocity: 1800)
            }
        }
        recover("flicked card")
        // Tabs tapped faster than the pages slide.
        let ids = ["history", "progress", "settings", "today", "settings", "history", "today"]
        let tabs = ids.map { app.buttons["tab.\($0)"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)) }
        tabs.forEach { _ = $0.screenPoint }
        mark("drag quick tabs")
        tabs.forEach { $0.tap() }
        pause(settle)
        shot("after quick tabs")
        if selectedTab != "tab.today" { broken("quick tab taps ended on \(selectedTab)", "quick tabs") }
        // A page swipe let go early goes back.
        let y = app.frame.height * 0.45, w = app.frame.width
        drag("drag page a little", from: point(w * 0.8, y), to: point(w * 0.62, y), velocity: 200)
        if selectedTab != "tab.today" { self.log("a short swipe changed the tab to \(selectedTab)") }
        // Away and back.
        XCUIDevice.shared.press(.home); pause(1.5)
        mark("morph back into the app"); app.activate(); pause(settle)
        shot("back in the app")
    }
}
