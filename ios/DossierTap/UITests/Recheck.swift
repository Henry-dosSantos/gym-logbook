import XCTest

/// The movements Henry reported as broken at some point (December 2026) that the launch tour does not make: run alone
/// with TOUR_ONLY=recheck. Same marks, same motion check (tools/LaunchTour/motion.py).
extension LaunchTour {
    func recheck() {
        let part = ProcessInfo.processInfo.environment["TOUR_PART"] ?? ""
        if part == "glass" { glassOnly(); return }
        if part == "later" {
            // From the finished workout on: one set logged is all that needs.
            open("start workout", ["Start ", "Continue workout"], scroll: true)
            workoutTop()
            open("log set", ["Log set"])
            // The first set asks for notifications, over the page.
            let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
            if allow.waitForExistence(timeout: 5) { allow.tap(); pause(1) }
            workoutTop()
            besideTheName()
        } else {
            homeControls()
            emptyWorkout()
            logging()
        }
        finishedHome()
        historyMoves()
        chartMoves()
        settingsMoves()
    }

    /// Only the two scrolls that start on a glass button (for a quick look at one of them).
    func glassOnly() {
        guard open("start workout", ["Start ", "Continue workout"], scroll: true) else { return }
        workoutTop()
        if let e = exact("Log set") { glassDrag("drag log set", e, by: -200) }
        workoutTop()
        tab("history")
        for _ in 0..<3 { app.swipeDown(velocity: .fast) }
        pause(0.8)
        let upcoming = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Suggested' OR label CONTAINS 'Planned'")).firstMatch
        guard upcoming.exists, upcoming.isHittable else { return }
        tapMarked("morph upcoming day", upcoming)
        if let plan = find(["Plan day", "Edit plan"], wait: 2) { glassDrag("drag plan day", plan, by: -60) }
    }

    // MARK: Helpers

    func texts(_ start: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH[c] %@", start)).firstMatch
    }

    /// The button of exactly this label that a finger can reach.
    func exact(_ label: String, wait: Double = 2) -> XCUIElement? {
        let all = app.buttons.matching(NSPredicate(format: "label ==[c] %@", label))
        let deadline = Date().addingTimeInterval(wait)
        repeat {
            for i in 0..<min(all.count, 6) {
                let e = all.element(boundBy: i)
                if e.exists, e.isHittable, e.frame.height < app.frame.height * 0.8 { return e }
            }
            pause(0.25)
        } while Date() < deadline
        return nil
    }

    /// The way into warm-ups before the first set: the suggestion's own button, or the plain one.
    func warmupWay(wait: Double = 2) -> XCUIElement? { exact("Do my own", wait: wait) ?? exact("Warm-up", wait: 0.2) }

    func label(_ e: XCUIElement) -> String { e.exists ? e.label : "" }

    /// A drag up in the page's left margin, off the cards: the way this tour is known to scroll the workout page.
    func marginDrag(_ name: String, up: CGFloat) {
        mark(name)
        let y = app.frame.height * (up > 0 ? 0.7 : 0.3)
        point(6, y).press(forDuration: 0.03, thenDragTo: point(6, y - up), withVelocity: XCUIGestureVelocity(rawValue: 500), thenHoldForDuration: 0.1)
        pause(settle)
        alive(name)
    }

    /// A scroll that starts with the finger on `e`: the control must only move with the page (motion.py, "glass").
    func glassDrag(_ name: String, _ e: XCUIElement, by dy: CGFloat) {
        let f = e.frame
        log(String(format: "RECT glass_%@ %.0f %.0f %.0f %.0f", name.replacingOccurrences(of: " ", with: "_"),
                   f.minX, f.minY, f.width, f.height))
        let start = e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        _ = start.screenPoint
        mark("glass \(name)")
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: dy)), withVelocity: .slow,
                    thenHoldForDuration: 0.4)
        pause(3)
        alive("glass \(name)")
    }

    /// Card closed by its grabber.
    func pullDown(_ name: String) {
        // The top card's: one opened from another card leaves two.
        let grabbers = app.buttons.matching(NSPredicate(format: "label == 'Dismiss'"))
        let up = grabbers.count
        let grabber = (0..<up).map { grabbers.element(boundBy: $0) }.last { $0.isHittable } ?? app.buttons["Dismiss"].firstMatch
        guard up > 0 else { broken("no grabber on the \(name)", name); closeCard(name); return }
        // Taller than the screen, a card pushes its grabber up under the clock, where no finger gets it (the cooldown
        // on an iPhone SE, December 22).
        if grabber.frame.midY < 20 { broken("the \(name)'s grabber is under the status bar (\(grabber.frame))", name) }
        let start = grabStart(grabber)
        // Over another card the motion check would follow the one behind, which looks the same under its grabber,
        // and a card behind the keypad is lost to it.
        if up > 1 || app.keyboards.count > 0 { mark("close drag \(name)") } else { markDragShut(name, grabber) }
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: reach(grabber, 420))),
                    withVelocity: XCUIGestureVelocity(rawValue: 1200), thenHoldForDuration: 0)
        pause(closing)
        alive("close drag \(name)")
        if grabbers.count >= up { broken("dragging the \(name)'s grabber down did not close it", "close drag \(name)") }
    }

    // MARK: Today

    var workoutName: XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Change workout'")).firstMatch
    }

    /// The workout name's list (tap, scroll away, hold and slide), rest day and back, place and effort, the pull past
    /// the first tab.
    func homeControls() {
        tab("today")
        let name = workoutName
        guard name.waitForExistence(timeout: 4) else { broken("no workout name on Today", "home name"); return }
        let f = name.frame
        let tapName = point(f.minX + 40, f.midY)
        let was = label(name)
        func openList(_ step: String) -> Bool {
            mark(step); tapName.tap(); opened += 1; pause(settle)
            if exact("New workout") == nil { broken("tapping the workout name did not open its list", step); return false }
            return true
        }
        guard openList("morph name list opens") else { return }
        shot("name list")
        let other = ["Push", "Pull", "Legs"].first { !was.hasSuffix($0) && exact($0, wait: 0.3) != nil } ?? "Pull"
        let row = exact(other)?.frame ?? .zero
        // Any scroll of the page puts the list away.
        mark("morph name list closes by scroll")
        point(app.frame.width - 24, app.frame.height * 0.62)
            .press(forDuration: 0.03, thenDragTo: point(app.frame.width - 24, app.frame.height * 0.42),
                   withVelocity: XCUIGestureVelocity(rawValue: 400), thenHoldForDuration: 0)
        pause(settle)
        if exact("New workout", wait: 0.5) != nil {
            broken("scrolling Today did not close the name list", "morph name list closes by scroll")
            tapName.tap(); pause(1)
        }
        app.swipeDown(velocity: .slow); pause(1)
        // One touch: down on the name, slide to a row, let go.
        if row != .zero {
            drag("drag name slide to pick", from: tapName, to: point(row.minX + 60, row.midY), hold: 0.1, velocity: 250)
            if !label(name).hasSuffix(other) {
                broken("sliding from the name to \(other) picked \(label(name))", "drag name slide to pick")
            }
        }
        // Rest day and back.
        if openList("morph name list again"), let rest = exact("Rest") {
            mark("morph to rest day"); rest.tap(); pause(settle)
            shot("rest day")
            if !label(name).contains("Rest day") { broken("Rest did not make today a rest day (\(label(name)))", "rest day") }
            if openList("morph name list on rest day"), let back = exact(other) {
                mark("morph back from rest day"); back.tap(); pause(settle)
                shot("back from rest day")
                if !label(name).hasSuffix(other) || button("Train anyway").exists {
                    broken("picking \(other) on a rest day did not bring the workout back", "back from rest day")
                }
            }
        }
        for control in ["Place", "Effort"] {
            let icon = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "\(control), ")).firstMatch
            guard icon.exists, icon.isHittable else { broken("no \(control) button on Today", control); continue }
            tapMarked("morph \(control) opens", icon)
            shot("\(control) choices")
            tapMarked("morph \(control) closes", icon)
        }
        // Today is the first page: a pull to the right follows with resistance and springs back.
        let y = app.frame.height * 0.45, w = app.frame.width
        drag("drag past the first tab", from: point(w * 0.3, y), to: point(w * 0.9, y), velocity: 700)
        if selectedTab != "tab.today" { broken("a pull past the first tab left Today (\(selectedTab))", "past the first tab") }
        // The last page the other way.
        tab("settings")
        drag("drag past the last tab", from: point(w * 0.7, y), to: point(w * 0.1, y), velocity: 700)
        if selectedTab != "tab.settings" { broken("a pull past the last tab left Settings (\(selectedTab))", "past the last tab") }
        tab("today")
    }

    // MARK: Workout

    /// Start, log nothing, leave: Today must not flip while it is in view and the Workout tab goes smoothly.
    func emptyWorkout() {
        guard open("start empty workout", ["Start ", "Continue workout"], scroll: true) else { return }
        shot("workout just started")
        tab("today")
        shot("left an empty workout")
        log("after leaving an empty workout: Workout tab \(app.buttons["tab.workout"].exists), Start \(button("Start ").exists)")
    }

    func logging() {
        if app.buttons["tab.workout"].exists { tab("workout") }
        else if !open("start workout", ["Start ", "Continue workout"], scroll: true) { return }
        workoutTop()
        if let e = exact("Log set") { glassDrag("drag log set", e, by: -200) } else { broken("no Log set", "log set") }
        workoutTop()
        // Warm-up mode there and back.
        if open("morph warm-up mode on", ["Do my own", "Add a warm-up", "Warm-up"]) {
            shot("warm-up mode")
            open("morph warm-up mode off", ["Done warming up"])
        }
        // The first set takes the Warm-up button away; Undo brings it back, with nothing left on Log set.
        if open("morph first set", ["Log set"]) {
            if !tabBarReady { closeCard("weight before log") }
            shot("first set logged")
            if warmupWay(wait: 0.5) != nil { broken("Warm-up is still there after the first set", "first set") }
            if let undo = app.buttons["Undo last set"] as XCUIElement?, undo.exists {
                tapMarked("morph undo first set", undo)
                shot("first set undone")
                workoutTop()
                if warmupWay() == nil { broken("Undo did not bring Warm-up back", "undo first set") }
            } else { broken("no Undo after the first set", "undo first set") }
        }
        for i in 1...2 where open("log set \(i)", ["Log set"]) { if !tabBarReady { closeCard("weight before log") } }
        // A logged set's card.
        let line = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Set 1, '")).firstMatch
        if line.exists {
            // On a small screen it sits under the floating tab bar.
            for _ in 0..<4 where !(line.isHittable && clear(line)) { marginDrag("scroll to the logged sets", up: 120) }
            tapMarked("edit set card", line)
            shot("edit set card")
            closeCard("edit set card")
        } else { broken("no logged set to tap", "edit set card") }
        recover("edit set card")
        workoutTop()
        // The exercise's progress card: opens, is pulled shut, and opens again.
        for round in ["", " again"] {
            guard open("progress card\(round)", ["Progress for"]) else { break }
            if exact("Close progress") == nil { broken("the progress card did not open\(round)", "progress card\(round)") }
            if round.isEmpty { shot("progress card") }
            pullDown("progress card\(round)")
            recover("progress card")
        }
        if open("1RM card", ["1RM calculator"]) {
            shot("1RM card")
            pullDown("1RM card")
            recover("1RM card")
        }
        besideTheName()
        // Calculator and chart ride up into the bar as the name leaves, and come back.
        workoutTop()
        marginDrag("scroll tools into the bar", up: 170)
        shot("tools in the bar")
        marginDrag("scroll tools out of the bar", up: -200)
        workoutTop()
        slantedScroll()
        workoutTop()
    }

    /// A swipe that starts just right of the exercise name still changes the exercise, never the tab.
    func besideTheName() {
        workoutTop()
        let name = app.descendants(matching: .any).matching(identifier: "workout.exercise").firstMatch
        guard name.exists, name.frame.minY >= 70, !(name.value as? String ?? "").isEmpty else { return }
        let first = label(name), f = name.frame
        // The name's own frame ends with that band (WorkoutView's nameSwipeReach); past it a swipe turns the tab.
        // A long name reaches the calculator button: start before it.
        let tool = app.buttons["1RM calculator"].firstMatch
        let x = min(f.maxX - 8, tool.exists && tool.frame.minY < f.maxY && tool.frame.minX > f.minX ? tool.frame.minX - 6 : f.maxX)
        drag("swipe beside the name", from: point(x, f.midY), to: point(x - 170, f.midY), velocity: 1200)
        if selectedTab != "tab.workout" { broken("a swipe beside the exercise name changed the tab", "swipe beside the name"); tab("workout") }
        if label(name) == first { broken("a swipe beside the exercise name did not change the exercise", "swipe beside the name") }
        else {
            drag("swipe beside the name back", from: point(60, f.midY), to: point(260, f.midY), velocity: 1200)
            if label(name) != first { broken("the swipe back shows \(label(name)), not \(first)", "swipe beside the name back") }
        }
    }

    /// A slightly slanted scroll over the exercise rows opens neither their note nor their delete.
    func slantedScroll() {
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'workoutRow.'"))
        app.swipeUp(velocity: .slow); pause(1)
        guard let row = (0..<rows.count).map({ rows.element(boundBy: $0) })
            .first(where: { $0.exists && $0.isHittable && clear($0) && $0.frame.minY > 200 }) else {
            log("skipped slanted scroll: no exercise row in reach"); return
        }
        let shown = app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] 'Delete' OR label BEGINSWITH[c] 'Remove'"))
        let before = shown.count
        let start = row.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5))
        mark("scroll slanted over rows")
        start.press(forDuration: 0.02, thenDragTo: start.withOffset(CGVector(dx: -45, dy: -120)), withVelocity: XCUIGestureVelocity(rawValue: 500),
                    thenHoldForDuration: 0)
        pause(1.5)
        if shown.count > before { broken("a slanted scroll opened a row's delete", "slanted scroll") }
        if selectedTab != "tab.workout" { broken("a slanted scroll changed the tab", "slanted scroll") }
        recover("slanted scroll")
        // One exercise card held and carried over the next ones: it stays on top of them.
        guard let card = (0..<rows.count).map({ rows.element(boundBy: $0) })
            .first(where: { $0.exists && $0.isHittable && clear($0) && $0.frame.minY > 100 }) else { return }
        let from = card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        mark("drag card over others")
        from.press(forDuration: 0.8, thenDragTo: from.withOffset(CGVector(dx: 0, dy: min(150, app.frame.height - 140 - card.frame.midY))),
                   withVelocity: XCUIGestureVelocity(rawValue: 120), thenHoldForDuration: 0.4)
        mark("drop card over others")
        pause(settle)
        alive("drag card over others")
    }

    func finishedHome() {
        guard open("finish", ["Finish workout"]) else { return }
        if let confirm = find(["Finish"], wait: 2) { tapMarked("summary", confirm) }
        pause(1)
        shot("summary")
        if let cool = exact("Cooldown") {
            tapMarked("cooldown card", cool)
            shot("cooldown")
            let guided = app.buttons.matching(NSPredicate(format: "label CONTAINS 'moves'")).firstMatch
            if guided.exists {
                tapMarked("morph cooldown routine", guided)
                // By exact name: these sit at the bottom of the card, where `open` expects the tab bar.
                if let start = exact("Start") { tapMarked("morph cooldown start", start) }
                if let next = exact("Next move") {
                    tapMarked("morph cooldown next", next)
                    shot("cooldown move 2")
                    if let back = exact("Restart move", wait: 0.3) ?? exact("Previous move", wait: 0.3) { tapMarked("morph cooldown back", back) }
                } else { broken("the guided cooldown did not start", "cooldown") }
            } else { broken("no guided cooldown", "cooldown") }
            pullDown("cooldown card")
        } else { broken("no Cooldown on the summary", "cooldown") }
        if !tabBarReady { closeCard("summary") }
        recover("summary")
        tab("today")
        shot("finished workout home")
        // Everything on one screen: the last buttons sit above the tab bar without scrolling.
        for name in ["Continue workout", "Log cardio"] {
            let b = button(name)
            if !b.exists || !b.isHittable || !clear(b) { broken("\(name) is not on the first screen after a workout", "finished home") }
        }
    }

    // MARK: History

    func historyMoves() {
        tab("history")
        for _ in 0..<3 { app.swipeDown(velocity: .fast) }
        pause(0.8)
        let logged = app.buttons.matching(NSPredicate(format: "(label CONTAINS ', Push' OR label CONTAINS ', Pull' OR label CONTAINS ', Legs') AND NOT (label CONTAINS 'Planned') AND NOT (label CONTAINS 'Suggested')"))
        // A finger down on a day and moved over the days: the ring and the details follow.
        if logged.count > 1 {
            let a = logged.element(boundBy: 0).frame, b = logged.element(boundBy: logged.count - 1).frame
            drag("drag over the days", from: point(a.midX, a.midY), to: point(b.midX, b.midY), hold: 0.4, velocity: 150)
            shot("days under a finger")
        }
        let upcoming = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Suggested' OR label CONTAINS 'Planned'"))
        guard upcoming.count > 0, upcoming.element(boundBy: 0).isHittable else { broken("no upcoming day in History", "plan"); return }
        tapMarked("morph upcoming day", upcoming.element(boundBy: 0))
        if let plan = find(["Plan day", "Edit plan"], wait: 2) { glassDrag("drag plan day", plan, by: -60) }
        for _ in 0..<2 { app.swipeDown(velocity: .fast) }
        pause(1)
        // The planned workout's name opens the other names in place.
        let names = app.buttons.matching(NSPredicate(format: "label == 'Push' OR label == 'Pull' OR label == 'Legs'"))
        if names.count > 0, names.element(boundBy: 0).isHittable {
            tapMarked("morph plan names open", names.element(boundBy: 0))
            shot("plan names")
            if exact("Cardio") == nil { broken("the planned workout's name did not open the other names", "plan names") }
            tapMarked("morph plan names close", names.element(boundBy: 0))
        } else { broken("no workout name on the upcoming day", "plan names") }
        guard open("plan card", ["Plan day", "Edit plan"]) else { return }
        shot("plan card")
        if let done = exact("Done") {
            mark("close plan card unchanged"); done.tap(); pause(closing)
            if !tabBarReady { broken("Done on an unchanged plan stayed", "close plan card unchanged"); recover("plan") }
        }
        guard open("plan card again", ["Plan day", "Edit plan"]) else { return }
        // Held by its name, an exercise moves past the next one.
        let rows = planRows
        let order = rows.allElementsBoundByIndex.map(\.identifier)
        if rows.count > 1, rows.element(boundBy: 0).isHittable {
            let name = rows.element(boundBy: 0).coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5))
            let gap = rows.element(boundBy: 1).frame.midY - rows.element(boundBy: 0).frame.midY
            drag("drag plan card by its name", from: name, to: name.withOffset(CGVector(dx: 0, dy: gap * 0.98)), hold: 0.6, velocity: 250)
            let now = rows.allElementsBoundByIndex.map(\.identifier)
            log("plan order \(order) -> \(now)")
            if now == order { broken("dragging a plan card by its name did not move it", "drag plan card by its name") }
            if let undo = exact("Undo") { tapMarked("morph plan move undone", undo) }
            if rows.allElementsBoundByIndex.map(\.identifier) != order { broken("Undo did not put the plan back", "plan move undone") }
        } else { broken("no exercises to move in the plan", "drag plan card by its name") }
        if let done = exact("Done") { mark("close plan card done"); done.tap(); pause(closing) }
        recover("plan card")
    }

    // MARK: Progress

    func chartMoves() {
        tab("progress")
        for _ in 0..<2 { app.swipeDown(velocity: .fast) }
        pause(0.8)
        let group = app.buttons.matching(NSPredicate(format: "value ENDSWITH 'collapsed' AND NOT (label BEGINSWITH 'Actions')"))
        for _ in 0..<5 where !(group.count > 0 && group.firstMatch.isHittable && clear(group.firstMatch)) { app.swipeUp(velocity: .slow); pause(0.6) }
        if group.count > 0, group.firstMatch.isHittable {
            let name = group.firstMatch.label
            let same = app.buttons.matching(NSPredicate(format: "label == %@ AND value CONTAINS 'ed'", name)).firstMatch
            tapMarked("morph group opens", same)
            shot("group open")
            tapMarked("morph group closes", same)
            mark("scroll back up Progress")
        } else { broken("no closed exercise group on Progress", "group") }
        for _ in 0..<5 { app.swipeDown(velocity: .fast) }
        let chest = app.buttons.matching(NSPredicate(format: "label == 'Chest' AND value ENDSWITH 'collapsed'")).firstMatch
        if chest.exists {
            for _ in 0..<4 where !(chest.isHittable && clear(chest)) { app.swipeUp(velocity: .slow); pause(0.6) }
            tapMarked("morph Chest opens", chest)
        }
        guard open("exercise chart", ["Bench"], scroll: true) else { return }
        let chart = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS ' sessions, '")).firstMatch
        let strip = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Time shown'")).firstMatch
        guard chart.waitForExistence(timeout: 3) else { broken("no chart", "exercise chart"); return }
        // Every period, by its button, then the strip's window moved by its middle.
        for period in ["1M", "3M", "6M", "1Y", "All", "3M"] {
            guard let pill = exact(period, wait: 0.5) else { continue }
            mark("morph period \(period)"); pill.tap(); pause(1.6)
            shot("chart \(period)")
        }
        if strip.exists {
            let f = strip.frame, was = strip.value as? String
            drag("drag strip window", from: point(f.maxX - 34, f.midY), to: point(f.midX, f.midY), velocity: 300)
            shot("strip moved")
            if strip.value as? String == was { broken("the strip's window did not move", "strip") }
            exact("All", wait: 0.5)?.tap(); pause(1.2)
        } else { broken("no strip under the chart", "strip") }
        func empty(_ step: String) {
            if texts("No sets in this period").exists { broken("the chart says No sets in this period", step) }
        }
        // Read near both ends, let go: the point stays, in the readout.
        let c = chart.frame
        let mid = point(c.midX, c.midY)
        drag("drag chart to its right end", from: mid, to: point(c.maxX - 3, c.midY), velocity: 300); empty("right end")
        drag("drag chart to its left end", from: mid, to: point(c.minX + 3, c.midY), velocity: 300); empty("left end")
        shot("chart point left")
        drag("drag chart to a point", from: point(c.midX + 40, c.midY), to: mid, velocity: 200)
        shot("chart point kept")
        if let readout = app.buttons.matching(NSPredicate(format: "label CONTAINS ' × ' OR label CONTAINS ' for ' OR label CONTAINS ' x '")).firstMatch as XCUIElement?, readout.exists, readout.isHittable {
            mark("scroll readout to its session"); readout.tap(); pause(settle)
            shot("session of the point")
        }
        // Up again by the button.
        for _ in 0..<2 { app.swipeUp(velocity: .fast) }
        pause(1.2)
        if let top = exact("Back to top") {
            shot("back to top")
            mark("scroll back to top"); top.tap(); pause(settle)
            if exact("Back to top", wait: 0.3) != nil { broken("Back to top is still there at the top", "back to top") }
        } else { broken("no Back to top far down the chart page", "back to top") }
        // Hold, then swipe up to zoom at both ends, then out again in three taps or fewer.
        let g = chart.frame
        for (side, x) in [("middle", g.midX), ("left end", g.minX + 4), ("right end", g.maxX - 4)] {
            mark("morph chart zoom \(side)")
            point(x, g.midY).press(forDuration: 0.8, thenDragTo: point(x, g.midY - 110))
            pause(1.2)
            shot("zoom \(side)")
            empty("zoom \(side)")
            guard exact("Zoom out", wait: 1) != nil else { broken("holding the chart (\(side)) and swiping up did not zoom in", "zoom \(side)"); continue }
            var taps = 0
            while let out = exact("Zoom out", wait: 0.5), taps < 4 { mark("morph chart zoom out \(side)"); out.tap(); taps += 1; pause(1.4) }
            if exact("Zoom out", wait: 0.3) != nil { broken("still zoomed in after \(taps) taps", "zoom out \(side)") }
        }
        mark("scroll chart pinch")
        chart.pinch(withScale: 2.5, velocity: 2)
        pause(1.2)
        shot("pinched chart")
        if exact("Zoom out", wait: 0.5) == nil { broken("pinching out did not zoom in", "pinch") }
        while let out = exact("Zoom out", wait: 0.5) { out.tap(); pause(1); if !out.exists { break } }
        // Places: all are on. One turned off leaves the others' time, then it is on again.
        if let places = find(["Places shown"], wait: 1) {
            tapMarked("morph places open", places)
            shot("places")
            if let home = exact("Home", wait: 1) { tapMarked("morph place off", home); shot("chart without home"); tapMarked("morph place on", home) }
            tapMarked("morph places close", places)
            shot("chart with home")
        } else { log("skipped places: one place only") }
        tab("progress")
        recover("exercise chart")
    }

    // MARK: Settings

    func settingsMoves() {
        tab("settings")
        for _ in 0..<2 { app.swipeDown(velocity: .fast) }
        // A swipe right anywhere on a pushed page goes back, and stays in Settings. iOS turns the page round when the finger
        // slows down hard before it lifts, as this test's slower ones do (Apple's own Settings app, too): only the fast one
        // must close it.
        for (i, speed) in [300, 900, 900, 1500].enumerated() {
            guard open("Settings Schedule", ["Schedule"], scroll: true) else { break }
            let y = app.frame.height * 0.5, w = app.frame.width, step = "close swipe Schedule \(i) at \(speed)"
            mark(step)
            point(w * 0.15, y).press(forDuration: 0.03, thenDragTo: point(w * 0.97, y), withVelocity: XCUIGestureVelocity(rawValue: CGFloat(speed)), thenHoldForDuration: 0)
            pause(closing)
            let stayed = texts("How your days repeat").exists
            log("\(step): \(stayed ? "slid back open" : "closed")")
            if stayed, speed == 1500 { broken("a swipe right on Schedule did not close it", step) }
            if stayed { back("Schedule") }
            if selectedTab != "tab.settings" { broken("a swipe right on Schedule changed the tab", step); tab("settings") }
        }
        recover("Schedule")
        tab("settings")
        for _ in 0..<2 { app.swipeDown(velocity: .fast) }
        let light = findScrolling(["Light"])
        if let light, light.frame.width < 200 {
            let dark = !ProcessInfo.processInfo.environment["TOUR_LOOK", default: "dark"].contains("light")
            tapMarked("morph look change", dark ? light : (exact("Dark") ?? light))
            shot("look changed")
            if let back = exact(dark ? "Dark" : "Light") { tapMarked("morph look back", back) }
        } else { broken("no Light choice in Settings", "look") }
        // Scrolled down, search is a magnifier in the bar.
        app.swipeUp(velocity: .slow); pause(1)
        if let search = app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] 'Search'")).allElementsBoundByIndex
            .first(where: { $0.isHittable && $0.frame.minY < 120 }) {
            tapMarked("morph search opens", search)
            // The simulator's first keyboard can take seconds, and holds the screen still while it loads.
            let field = app.textFields.matching(NSPredicate(format: "hasKeyboardFocus == true")).firstMatch
            let began = Date()
            while !field.exists && Date().timeIntervalSince(began) < 12 { pause(0.3) }
            log(String(format: "search field ready %.1f s after the tap: %@", Date().timeIntervalSince(began), field.exists ? "yes" : "no"))
            pause(1)
            shot("search open")
            if !field.exists { broken("the magnifier did not put the cursor in the search", "search") }
            if exact("Search", wait: 0.3) != nil { broken("the magnifier is still there beside the open search", "search") }
        } else { broken("no search magnifier in the scrolled bar", "search") }
        app.swipeDown(velocity: .fast)
        pause(1)
        recover("settings")
    }
}
