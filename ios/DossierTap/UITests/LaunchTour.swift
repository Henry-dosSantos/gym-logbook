import XCTest

/// The CI launch tour (tools/LaunchTour/run-ci.sh): a large seeded log, then every tab, every Settings page and the
/// main cards, on the smallest iPhone, in a Release build linked with the iPhone's 1 MB main-thread stack.
///
/// Fails on a crash, a hang, or a step whose button is gone. Before each open it prints
/// `QA MARK <name> <unix time>`; the screen recording around each mark is checked afterwards by
/// tools/LaunchTour/motion.py for anything that moves after the open has landed.
final class LaunchTour: XCTestCase {
    private let app = XCUIApplication()
    /// Seconds left still after each open, for the motion check to see the screen settle.
    private let settle = 2.6
    private var opened = 0
    private var shots = 0

    override func setUp() {
        continueAfterFailure = true
    }

    // MARK: Helpers

    private func pause(_ s: Double) { Thread.sleep(forTimeInterval: s) }

    private func log(_ text: String) { print("QA \(text)") }

    /// Stops the tour if the app is gone: everything after a crash would only add noise.
    private func alive(_ step: String) {
        if app.state != .runningForeground {
            XCTFail("CRASH: the app stopped (state \(app.state.rawValue)) during \(step)")
            log("CRASH during \(step)")
            continueAfterFailure = false
            XCTFail("tour stopped")
        }
    }

    private func button(_ label: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@ OR identifier == %@", label, label)).firstMatch
    }

    private func find(_ labels: [String], wait: Double) -> XCUIElement? {
        let deadline = Date().addingTimeInterval(wait)
        repeat {
            for label in labels {
                let b = button(label)
                if b.exists && offscreen(b) { return b }  // tapMarked lets XCTest scroll it into view
                if b.exists && b.isHittable && clear(b) { return b }
                let t = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH[c] %@", label)).firstMatch
                if t.exists && t.isHittable && clear(t) { return t }
            }
            if Date() > deadline { return nil }
            pause(0.25)
        } while true
    }

    /// On screen and not under the floating tab bar (a touch there lands on a tab) or the status bar.
    private func clear(_ e: XCUIElement) -> Bool {
        let f = e.frame, h = app.frame.height
        let bar = app.buttons["tab.today"]
        let bottom = bar.exists ? bar.frame.minY - 8 : h * 0.86
        let mid = f.midY
        return mid > 40 && mid < bottom && f.minY < h
    }

    /// Wholly above or below the screen, inside a scrolling page: XCTest's own tap scrolls it into view first (an
    /// accessibility scroll, no drag, so a chart under the finger is never scrubbed).
    private func offscreen(_ e: XCUIElement) -> Bool {
        let f = e.frame
        return f.height > 0 && (f.maxY <= 0 || f.minY >= app.frame.height)
    }

    /// Saves a screenshot; the CI script prints it into the job log.
    private func shot(_ name: String) {
        let path = "/tmp/launchtour/shots/\(String(format: "%02d", shots))-\(name.replacingOccurrences(of: " ", with: "-")).png"
        shots += 1
        try? FileManager.default.createDirectory(atPath: "/tmp/launchtour/shots", withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: path))
    }

    /// Scrolls the page up (at most `swipes` times) until one of `labels` can be tapped.
    private func findScrolling(_ labels: [String], swipes: Int = 6) -> XCUIElement? {
        if let e = find(labels, wait: 1.5) { return e }
        for _ in 0..<swipes {
            app.swipeUp(velocity: .slow)
            if let e = find(labels, wait: 0.5) { return e }
        }
        for _ in 0..<swipes { app.swipeDown(velocity: .fast) }
        return find(labels, wait: 0.5)
    }

    /// Taps the first of `labels` found as a step that opens something, marked for the motion check. A missing
    /// button fails the tour (the screen changed and this check needs updating) and prints what is on screen.
    @discardableResult
    private func open(_ name: String, _ labels: [String], scroll: Bool = false, required: Bool = true) -> Bool {
        guard let e = scroll ? findScrolling(labels) : find(labels, wait: 4) else {
            if required {
                XCTFail("MISSING: no \(labels) to open \(name)")
                dump(name)
            } else {
                log("skipped \(name): no \(labels)")
            }
            return false
        }
        tapMarked(name, e)
        return true
    }

    private func tapMarked(_ name: String, _ e: XCUIElement) {
        // Resolved first, so the mark goes out as close to the touch as XCTest allows (it still waits for the app to
        // be idle before touching); the motion check reads the recording from a little before the mark.
        if offscreen(e) {
            log(String(format: "MARK %@ %.3f", name.replacingOccurrences(of: " ", with: "_"), Date().timeIntervalSince1970))
            e.tap()
        } else {
            let point = e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            _ = point.screenPoint
            log(String(format: "MARK %@ %.3f", name.replacingOccurrences(of: " ", with: "_"), Date().timeIntervalSince1970))
            point.tap()
        }
        opened += 1
        pause(settle)
        alive("open \(name)")
    }

    private func dump(_ title: String) {
        shot(title)
        log("DUMP \(title)")
        var count = 0
        for line in app.debugDescription.split(separator: "\n")
        where line.contains("Button") || line.contains("StaticText") || line.contains("TextField") {
            log("  " + String(line.trimmingCharacters(in: .whitespaces).prefix(170)))
            count += 1
            if count > 140 { break }
        }
    }

    private var tabBarReady: Bool {
        let t = app.buttons["tab.today"]
        return t.exists && t.isHittable
    }

    /// Closes whatever card is up: its own Close or Cancel, else a drag down on the grabber, else a tap above it.
    private func closeCard(_ name: String) {
        for label in ["Close", "Cancel", "Done", "Not now", "Keep rest day"] {
            let b = app.buttons.matching(NSPredicate(format: "label ==[c] %@", label))
            for i in 0..<min(b.count, 4) {
                let e = b.element(boundBy: i)
                // The dimmed backdrop is also "Close", and covers the whole screen: its middle is the card.
                if e.exists, e.isHittable, e.frame.height < app.frame.height * 0.8 {
                    e.tap(); pause(0.9); alive("close \(name)"); return
                }
            }
        }
        let grabber = app.buttons["Dismiss"]
        if grabber.exists && grabber.isHittable {
            let start = grabber.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 600)))
            pause(0.9); alive("close \(name)"); return
        }
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.07)).tap()
        pause(0.9)
        alive("close \(name)")
    }

    /// Back from a pushed page: the bar's back button, else an edge swipe.
    private func back(_ name: String) {
        let bar = app.navigationBars.buttons.firstMatch
        if bar.exists && bar.isHittable && bar.frame.minX < 80 {
            bar.tap()
        } else {
            let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5))
            edge.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)))
        }
        pause(0.9)
        alive("back from \(name)")
    }

    /// Back to a page with the tab bar, whatever was left open.
    private func recover(_ where_: String) {
        for _ in 0..<4 where !tabBarReady {
            log("recovering after \(where_)")
            closeCard(where_)
            if !tabBarReady { back(where_) }
        }
    }

    private func tab(_ id: String) {
        let t = app.buttons["tab.\(id)"]
        guard t.waitForExistence(timeout: 4) else { XCTFail("MISSING: tab \(id)"); dump("tab \(id)"); return }
        tapMarked("tab \(id)", t)
    }

    // MARK: The tour

    func testTour() {
        let launched = Date()
        app.launch()
        log(String(format: "launch() returned after %.1f s", Date().timeIntervalSince(launched)))
        // The launch intro plays first; the tab bar means the app is up.
        guard app.buttons["tab.today"].waitForExistence(timeout: 30) else {
            alive("launch")
            XCTFail("LAUNCH: no tab bar 30 s after launch")
            dump("launch")
            return
        }
        log(String(format: "launched in %.1f s", Date().timeIntervalSince(launched)))
        log("SCREEN \(Int(app.frame.width))x\(Int(app.frame.height))")
        pause(2.5)
        alive("launch")
        if let skip = find(["Skip"], wait: 1) { skip.tap(); pause(1) }

        tabs()
        settings()
        homeCards()
        workout()
        history()
        progress()
        tab("today")
        log("opened \(opened) screens and cards")
    }

    private func tabs() {
        for id in ["history", "progress", "settings", "today"] { tab(id) }
    }

    private func settings() {
        tab("settings")
        let pages = ["Schedule", "Progression", "Rep ranges", "Rest timer", "Units", "Workout colors", "Finished workout",
                     "Live Activity", "Apple Watch", "Apple Health", "Your log", "Backups", "Help and tips", "Feedback"]
        for page in pages {
            if open("Settings \(page)", [page], scroll: true) {
                app.swipeUp(velocity: .fast)  // the whole page draws, bottom included
                alive("scroll Settings \(page)")
                back(page)
            }
            recover("Settings \(page)")
        }
        tab("today")
    }

    private func homeCards() {
        if open("cardio card", ["Log cardio"], scroll: true) { closeCard("cardio card") }
        recover("cardio card")
    }

    private func workout() {
        if open("train anyway card", ["Train anyway"], required: false) {
            // Its Start button starts today's planned workout.
        }
        let started = open("start workout", ["Start ", "Continue workout", "New workout"], scroll: true)
        guard started else { return }
        shot("after start")
        // A name card asks first when nothing is planned.
        if let field = app.textFields.firstMatch as XCUIElement?, field.waitForExistence(timeout: 1.5) {
            field.tap(); field.typeText("Push")
            if let go = find(["Start"], wait: 2) { tapMarked("start named workout", go) }
        }
        if let choose = find(["Choose exercise"], wait: 2) {
            tapMarked("picker", choose)
            if let bench = find(["Bench"], wait: 3) { bench.tap(); pause(1.2); shot("after pick") } else { closeCard("picker") }
        } else if open("picker", ["Add exercise"], scroll: true, required: false) {
            closeCard("picker")
        }
        alive("workout")
        shot("workout")
        if open("weight card", ["Weight"]) { closeCard("weight card") }
        if open("reps card", ["Reps"]) { closeCard("reps card") }
        if open("plates card", ["Plates"], required: false) { closeCard("plates card") }
        if open("log set", ["Log set"]) {
            // Log set with no weight yet opens the weight card first.
            if !tabBarReady { closeCard("weight before log") }
        }
        if open("log set 2", ["Log set"], required: false), !tabBarReady { closeCard("weight before log") }
        if open("rest timer card", ["Rest timer"], required: false) { closeCard("rest timer card") }
        superset()
        supersetDrags()
        if open("workout options card", ["Workout options"]) { closeCard("workout options card") }
        if open("1RM calculator card", ["1RM calculator"], required: false) { closeCard("1RM calculator card") }
        if open("note card", ["Add note", "Edit note"], required: false) { closeCard("note card") }
        recover("workout")
        if open("finish", ["Finish workout"]) {
            // A confirm card first, then the summary.
            if let confirm = find(["Finish"], wait: 2) { tapMarked("summary", confirm) }
            closeCard("summary")
        }
        recover("finish")
    }

    /// Today's workout starts with last time's superset: open its first exercise from the Workout list, log a set (the
    /// page turns to the other one with no rest), then log that one (the rest starts and the page turns back).
    private func superset() {
        let member = app.buttons.matching(NSPredicate(format: "value == 'In a superset'"))
        guard member.count > 0 else { log("skipped superset: none in today's list"); return }
        let card = member.element(boundBy: 0)
        // Out from under the floating tab bar first.
        for _ in 0..<4 where !offscreen(card) && !(card.isHittable && clear(card)) { app.swipeUp(velocity: .slow) }
        shot("superset list")
        // Picking it scrolls the page back up on its own: no swipe here, it would read as motion after landing.
        tapMarked("superset exercise", card)
        shot("superset first")
        if find(["Superset with"], wait: 3) == nil {
            XCTFail("MISSING: no Superset with line on a superset exercise")
            dump("superset first")
        }
        for round in 1...2 {
            guard open("superset log \(round)", ["Log set"], required: false) else { break }
            if !tabBarReady { closeCard("weight before superset log") }
            shot("superset after log \(round)")
        }
        recover("superset")
    }

    /// Drag one Workout list card onto another (they join), Undo; then drag a superset card away from its partner
    /// (it comes out), Undo. Each drop is marked for the motion check.
    private func supersetDrags() {
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'workoutRow.'"))
        let members = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'workoutRow.' AND value == 'In a superset'"))
        let bottom = app.frame.height - 130  // above the floating tab bar
        func visible(_ e: XCUIElement) -> Bool { e.exists && e.frame.minY > 90 && e.frame.maxY < bottom }
        func plainPair() -> (XCUIElement, XCUIElement)? {
            let all = (0..<rows.count).map { rows.element(boundBy: $0) }.filter { $0.value as? String != "In a superset" }
            for (a, b) in zip(all, all.dropFirst()) where visible(a) && visible(b) { return (a, b) }
            return nil
        }
        var pair = plainPair()
        for _ in 0..<6 where pair == nil {
            app.swipeUp(velocity: .slow)
            pause(0.6)
            pair = plainPair()
        }
        guard let pair else { log("skipped superset drags: no two plain cards on screen"); dump("superset drags"); return }
        let (a, b) = pair
        let before = members.count
        shot("superset drag before")
        func drag(_ name: String, from: XCUICoordinate, to: XCUICoordinate) {
            log(String(format: "MARK %@ %.3f", name, Date().timeIntervalSince1970))
            from.press(forDuration: 0.8, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.4)
            opened += 1
            pause(settle)
            alive("drag \(name)")
        }
        // Onto the middle of the next card: they join.
        drag("drag_superset_join", from: a.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)),
             to: b.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
        shot("superset joined")
        let joined = members.count
        // Undo straight away: it shows for ten seconds, and the element queries on this long page are slow.
        let undoJoin = find(["Undo superset made"], wait: 2)
        if joined < before + 2 {
            XCTFail("SUPERSET: drop onto a card did not join (\(before) -> \(joined) in a superset)")
            dump("superset join")
            return
        }
        if let undoJoin {
            undoJoin.tap()
            pause(settle)
            if !waitForCount(members, before) {
                XCTFail("SUPERSET: Undo did not split the join (\(members.count) vs \(before))")
                dump("superset undo join")
            }
        } else {
            XCTFail("SUPERSET: no Undo after joining")
        }
        // The first card of a superset dragged up a short way, into the gap above the plain card just above it: it
        // lands away from its partner and comes out. Short, so the list does not scroll under the finger.
        func rowsNow() -> [XCUIElement] { (0..<rows.count).map { rows.element(boundBy: $0) } }
        // Any superset card with a plain card right above it, on screen or not.
        func memberAndAbove() -> (XCUIElement, XCUIElement)? {
            let all = rowsNow()
            for member in all where member.value as? String == "In a superset" {
                let above = all.filter { $0.frame.maxY < member.frame.minY }.max { $0.frame.maxY < $1.frame.maxY }
                if let above, above.value as? String != "In a superset" { return (member, above) }
            }
            return nil
        }
        // Scroll until both are on screen with room above: up when the card is low, down when the plain one is high.
        var out = memberAndAbove()
        for _ in 0..<6 {
            guard let found = out else { break }
            let (member, above) = found
            if member.frame.maxY > bottom { app.swipeUp(velocity: .slow) }
            else if above.frame.minY < 160 { app.swipeDown(velocity: .slow) }
            else { break }
            pause(0.6)
            out = memberAndAbove()
        }
        guard let out, out.1.frame.minY >= 120, out.0.frame.maxY <= bottom else {
            log("skipped superset drag out: no plain card on screen above a superset card")
            dump("superset drag out")
            return
        }
        let (member, above) = out
        let beforeOut = members.count
        drag("drag_superset_out", from: member.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)),
             to: above.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0)).withOffset(CGVector(dx: 0, dy: -5)))
        let undoSplit = find(["Undo superset split"], wait: 2)
        shot("superset split")
        if members.count > beforeOut - 1 {
            XCTFail("SUPERSET: dragging a card out did not split it (\(beforeOut) -> \(members.count))")
            dump("superset out")
        }
        if let undo = undoSplit {
            undo.tap()
            pause(settle)
            shot("superset split undone")
            if !waitForCount(members, beforeOut) {
                XCTFail("SUPERSET: Undo did not put the split back (\(members.count) vs \(beforeOut))")
                dump("superset undo split")
            }
        } else {
            XCTFail("SUPERSET: no Undo after splitting")
        }
        for _ in 0..<4 { app.swipeDown(velocity: .fast) }
        recover("superset drags")
    }

    /// Waits up to `seconds` for `query` to hold `count` elements: rows re-render as the list animates back.
    private func waitForCount(_ query: XCUIElementQuery, _ count: Int, seconds: Double = 5) -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        repeat {
            if query.count == count { return true }
            pause(0.5)
        } while Date() < deadline
        return query.count == count
    }

    private func history() {
        tab("history")
        shot("history")
        // History opens on today's details: the calendar is above.
        for _ in 0..<3 { app.swipeDown(velocity: .fast) }
        pause(0.8)
        // A logged day: "December 19, Push". Not a planned or suggested one ("December 22, Planned, Push").
        let day = app.buttons.matching(NSPredicate(format: "(label CONTAINS[c] %@ OR label CONTAINS[c] %@ OR label CONTAINS[c] %@) AND NOT (label CONTAINS[c] 'Planned') AND NOT (label CONTAINS[c] 'Suggested')",
                                                   ", Push", ", Pull", ", Legs"))
        guard day.count > 0 else { XCTFail("MISSING: no logged day in History"); dump("history"); return }
        let target = day.element(boundBy: day.count - 1)
        guard target.isHittable else { XCTFail("MISSING: logged day not tappable"); dump("history"); return }
        tapMarked("history day", target)
        if open("edit workout", ["Edit workout"], scroll: true) {
            closeCard("edit workout")
            if let discard = find(["Discard"], wait: 1) { discard.tap(); pause(1) }
        }
        recover("history")
    }

    private func progress() {
        tab("progress")
        if open("exercise chart", ["Bench", "Squats", "RDLs"], scroll: true) {
            if open("goal card", ["Set a goal", "Edit the goal"], scroll: true, required: false) { closeCard("goal card") }
            // A session card under the chart slides to History on that day with the workout showing.
            if open("session to history", ["progress.session"], scroll: true) {
                let history = app.buttons["tab.history"]
                if !(history.exists && history.isSelected) || findScrolling(["Edit workout"]) == nil {
                    XCTFail("BROKEN: a Progress session card did not open its workout in History")
                    dump("session to history")
                }
                recover("session to history")
                return
            }
            closeCard("exercise chart")
        }
        recover("progress")
    }
}
