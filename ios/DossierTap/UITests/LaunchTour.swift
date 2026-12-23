import XCTest

/// The CI launch tour (tools/LaunchTour/run-ci.sh): a large seeded log, then every tab, every Settings page and the
/// main cards, on the smallest iPhone, in a Release build linked with the iPhone's 1 MB main-thread stack.
///
/// Fails on a crash, a hang, or a step whose button is gone. Before each open it prints
/// `QA MARK <name> <unix time>`; the screen recording around each mark is checked afterwards by
/// tools/LaunchTour/motion.py for anything that moves after the open has landed.
final class LaunchTour: XCTestCase {
    let app = XCUIApplication()
    /// Seconds left still after each open, for the motion check to see the screen settle.
    let settle = 2.6
    /// Seconds left after each close: long enough to see the card slide away and the page under it stay put.
    let closing = 1.4
    var opened = 0
    var shots = 0

    override func setUp() {
        continueAfterFailure = true
    }

    // MARK: Helpers

    func pause(_ s: Double) { Thread.sleep(forTimeInterval: s) }

    func log(_ text: String) { print("QA \(text)") }

    /// Stops the tour if the app is gone: everything after a crash would only add noise.
    func alive(_ step: String) {
        if app.state != .runningForeground {
            XCTFail("CRASH: the app stopped (state \(app.state.rawValue)) during \(step)")
            log("CRASH during \(step)")
            continueAfterFailure = false
            XCTFail("tour stopped")
        }
    }

    func button(_ label: String) -> XCUIElement {
        let all = app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@ OR identifier == %@", label, label))
        // The dimmed page behind a card is a button called "Close" too, over the whole screen: its middle is the card.
        guard label == "Close" else { return all.firstMatch }
        let up = all.allElementsBoundByIndex.filter { $0.frame.height < app.frame.height * 0.8 }
        return up.last ?? all.firstMatch
    }

    func find(_ labels: [String], wait: Double) -> XCUIElement? {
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
    func clear(_ e: XCUIElement) -> Bool {
        let f = e.frame, h = app.frame.height
        let bar = app.buttons["tab.today"], up = bar.exists
        // No tabs (setup): a button at the foot of the screen is free.
        let bottom = up ? bar.frame.minY - 8 : h - 8
        let mid = f.midY
        guard mid > 40, f.minY < h else { return false }
        // Under a card the tabs can't be touched: a button at the card's foot is free.
        return mid < bottom || (up && mid < h - 8 && !bar.isHittable)
    }

    /// Its middle is above or below the screen, inside a scrolling page: XCTest's own tap scrolls it into view first
    /// (an accessibility scroll, no drag, so a chart under the finger is never scrubbed). The middle, not the whole
    /// of it: a tall card whose top edge shows under the tab bar (the first session card under a chart that fits
    /// the screen) is as far out of reach as one wholly below, and a swipe over the chart never brings it up.
    func offscreen(_ e: XCUIElement) -> Bool {
        let f = e.frame
        return f.height > 0 && (f.midY <= 0 || f.midY >= app.frame.height)
    }

    /// Saves a screenshot; the CI script prints it into the job log.
    func shot(_ name: String) {
        let path = "/tmp/launchtour/shots/\(String(format: "%02d", shots))-\(name.replacingOccurrences(of: " ", with: "-")).png"
        shots += 1
        try? FileManager.default.createDirectory(atPath: "/tmp/launchtour/shots", withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: path))
    }

    /// Scrolls the page up (at most `swipes` times) until one of `labels` can be tapped.
    func findScrolling(_ labels: [String], swipes: Int = 6) -> XCUIElement? {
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
    func open(_ name: String, _ labels: [String], scroll: Bool = false, required: Bool = true) -> Bool {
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

    /// `QA MARK <name> <unix time>`: the motion check reads the recording around it. Names starting `close` and
    /// `swipe_tab` must animate out (no one-frame vanish), `morph` must change over several frames; `drag` follows the finger, so it may move both ways.
    func mark(_ name: String) {
        if name.hasPrefix("close"), !name.hasPrefix("close drag") { logCard(name) }
        log(String(format: "MARK %@ %.3f", name.replacingOccurrences(of: " ", with: "_"), Date().timeIntervalSince1970))
    }

    /// Where the grabber of the card on top is: the motion check follows a closing card by it.
    private func logCard(_ name: String) {
        let grabbers = app.buttons.matching(NSPredicate(format: "label == 'Dismiss'"))
        let up = grabbers.count
        guard up > 0 else { return }
        let f = grabbers.element(boundBy: up - 1).frame
        log("RECT \(name.replacingOccurrences(of: " ", with: "_")) \(Int(f.minX)) \(Int(f.minY)) \(Int(f.width)) \(Int(f.height))")
    }

    /// A finger gesture as a marked step: hold, drag to `to` at `velocity` points a second, let go.
    func drag(_ name: String, from: XCUICoordinate, to: XCUICoordinate, hold: Double = 0.05,
                      velocity: CGFloat = 900) {
        mark(name)
        from.press(forDuration: hold, thenDragTo: to, withVelocity: XCUIGestureVelocity(rawValue: velocity), thenHoldForDuration: 0)
        // press() returns once the finger is up: from here nothing may move once it has landed.
        if name.hasPrefix("drag ") { mark("drop " + name.dropFirst(5)) }
        opened += 1
        pause(settle)
        alive(name)
    }

    func point(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y))
    }

    /// A gesture that did not do its job.
    func broken(_ what: String, _ name: String) {
        XCTFail("BROKEN: \(what)")
        log("BROKEN \(what)")
        dump(name)
    }

    func tapMarked(_ name: String, _ e: XCUIElement) {
        // Resolved first, so the mark goes out as close to the touch as XCTest allows (it still waits for the app to
        // be idle before touching); the motion check reads the recording from a little before the mark.
        if offscreen(e) {
            mark(name)
            e.tap()
        } else {
            // Gone since it was found (the rest timer runs out while the CI Mac crawls): skip, don't fail the tour.
            guard e.exists else { log("skipped \(name): it went away before the tap"); return }
            let point = e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            _ = point.screenPoint
            mark(name)
            point.tap()
        }
        opened += 1
        pause(settle)
        alive("open \(name)")
    }

    func dump(_ title: String) {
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

    var tabBarReady: Bool {
        let t = app.buttons["tab.today"]
        return t.exists && t.isHittable
    }

    /// Closes whatever card is up: its own Close or Cancel, else a drag down on the grabber, else a tap above it.
    func closeCard(_ name: String) {
        for label in ["Close", "Cancel", "Done", "Not now", "Keep rest day"] {
            let b = app.buttons.matching(NSPredicate(format: "label ==[c] %@", label))
            for i in 0..<min(b.count, 4) {
                let e = b.element(boundBy: i)
                // The dimmed backdrop is also "Close", and covers the whole screen: its middle is the card.
                if e.exists, e.isHittable, e.frame.height < app.frame.height * 0.8 {
                    mark("close \(name)"); e.tap(); pause(closing); alive("close \(name)"); return
                }
            }
        }
        let grabber = app.buttons["Dismiss"]
        if grabber.exists && grabber.isHittable {
            let start = grabStart(grabber)
            markDragShut(name, grabber)
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: reach(grabber, 600))))
            pause(closing); alive("close \(name)"); return
        }
        mark("close tap above \(name)")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.07)).tap()
        pause(closing)
        alive("close \(name)")
    }

    /// The mark for dragging a card shut, with where its grabber is: the motion check follows the card by it.
    func markDragShut(_ name: String, _ grabber: XCUIElement) {
        let f = grabber.frame, step = "close drag \(name)"
        log("RECT \(step.replacingOccurrences(of: " ", with: "_")) \(Int(f.minX)) \(Int(f.minY)) \(Int(f.width)) \(Int(f.height))")
        mark(step)
    }

    /// A point on the grabber's band a little below the grabber itself: a tall card's grabber sits right under the
    /// status bar, and a drag from there pulls down Notification Center in the simulator.
    func grabStart(_ grabber: XCUIElement) -> XCUICoordinate {
        point(grabber.frame.midX, max(grabber.frame.midY, 34) + 15)
    }

    /// True when Notification Center covers the app: it alone shows the date (the status bar shows only the time).
    var notificationCenterDown: Bool {
        XCUIApplication(bundleIdentifier: "com.apple.springboard").descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS 'Jan 1' OR label CONTAINS 'January 1'")).firstMatch.exists
    }

    /// How far down a drag from the grabber can go without leaving the screen (a touch that leaves is cancelled).
    func reach(_ grabber: XCUIElement, _ want: CGFloat) -> CGFloat {
        min(want, app.frame.height - 30 - (max(grabber.frame.midY, 34) + 15))
    }

    /// Back from a pushed page: the bar's back button, else an edge swipe.
    func back(_ name: String) {
        let bar = app.navigationBars.buttons.firstMatch
        if bar.exists && bar.isHittable && bar.frame.minX < 80 {
            mark("close back \(name)")
            bar.tap()
        } else {
            mark("close edge swipe \(name)")
            let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5))
            edge.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)))
        }
        pause(closing)
        alive("back from \(name)")
    }

    /// Back to a page with the tab bar, whatever was left open.
    func recover(_ where_: String) {
        for _ in 0..<4 where !tabBarReady {
            log("recovering after \(where_)")
            closeCard(where_)
            if !tabBarReady { back(where_) }
        }
    }

    func tab(_ id: String) {
        var t = app.buttons["tab.\(id)"]
        // The Workout tab, added when a workout starts, sometimes has its name only.
        if !t.waitForExistence(timeout: 4) {
            t = app.buttons.matching(NSPredicate(format: "label ==[c] %@", id)).firstMatch
        }
        guard t.exists else { XCTFail("MISSING: tab \(id)"); dump("tab \(id)"); return }
        tapMarked("tab \(id)", t)
    }

    // MARK: The tour

    func testTour() {
        let launched = Date()
        app.launch()
        log(String(format: "launch() returned after %.1f s", Date().timeIntervalSince(launched)))
        // On the slow CI Mac the simulator has dropped the app during a minutes-long launch with no crash report
        // (a black screen, main thread idle, then the Home Screen). Querying a gone app only times out, so launch
        // once more and say so. A real crash leaves a report, and run-ci.sh fails the job on any report.
        if app.state == .notRunning {
            log("LAUNCH RETRY: the app was not running after launch() returned; launching again")
            app.launch()
            log(String(format: "second launch() returned after %.1f s", Date().timeIntervalSince(launched)))
        }
        // The launch intro plays first; the tab bar means the app is up.
        guard app.buttons["tab.today"].waitForExistence(timeout: 30) else {
            alive("launch")
            XCTFail("LAUNCH: no tab bar 30 s after launch")
            dump("launch")
            return
        }
        log(String(format: "launched in %.1f s", Date().timeIntervalSince(launched)))
        log("SCREEN \(Int(app.frame.width))x\(Int(app.frame.height))")
        shot("launched")
        pause(2.5)
        alive("launch")
        if let skip = find(["Skip"], wait: 1) { skip.tap(); pause(1) }

        if ProcessInfo.processInfo.environment["TOUR_ONLY"] == "recheck" {
            recheck()
            log("opened \(opened) screens and cards")
            return
        }
        if ProcessInfo.processInfo.environment["TOUR_ONLY"] == "thumbs" {
            thumbs()
            log("opened \(opened) screens and cards")
            return
        }
        if ProcessInfo.processInfo.environment["TOUR_ONLY"] == "final" {
            finalReview()
            log("opened \(opened) screens and cards")
            return
        }
        topBounces()
        if ProcessInfo.processInfo.environment["TOUR_ONLY"] == "bounce" {
            log("opened \(opened) screens and cards")
            return
        }
        tabs()
        settings()
        homeCards()
        workout()
        history()
        classes()
        progress()
        tab("today")
        log("opened \(opened) screens and cards")
    }

    /// Opened cold with a workout under way (run-ci.sh seeds one with a set logged): straight back in it, ready to log.
    func testMidWorkoutLaunch() {
        let launched = Date()
        app.launch()
        if app.state == .notRunning { log("LAUNCH RETRY: mid-workout"); app.launch() }
        // iOS may ask about notifications: rests are timed, and nobody was asked yet.
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        let ready = app.buttons["Log set"]
        let end = Date().addingTimeInterval(60)
        while !ready.exists, Date() < end {
            if ask.exists { ask.tap() }
            pause(1)
        }
        shot("mid-workout launch")
        alive("mid-workout launch")
        XCTAssert(ready.exists, "LAUNCH: no Log set 60 s after opening mid-workout")
        log(String(format: "mid-workout launch: Log set after %.1f s", Date().timeIntervalSince(launched)))
    }

    func tabs() {
        for id in ["history", "progress", "settings", "today"] { tab(id) }
    }

    func settings() {
        tab("settings")
        tabSwipes()
        // The top blur over content scrolled under the status bar and buttons (compare with the Claude app).
        app.swipeUp(velocity: .slow)
        pause(1.2)
        shot("top blur settings")
        app.swipeDown(velocity: .fast)
        pause(0.8)
        let pages = ["Schedule", "Progression", "Rep ranges", "Rest timer", "Units", "Workout colors", "Finished workout",
                     "Live Activity", "Apple Watch", "Apple Health", "Your log", "Backups", "Help and tips", "Feedback"]
        for page in pages {
            if open("Settings \(page)", [page], scroll: true) {
                if page == "Schedule" {
                    // A card that comes and goes on a tap: the page must make room for it, never cut.
                    if open("morph add training", ["Add training session"], scroll: true) {
                        open("morph remove training", ["Remove activity"], scroll: true, required: false)
                    }
                }
                if page == "Workout colors" {
                    if open("morph palette in", ["Color"]) { open("morph palette out", ["Plain"]) }
                }
                mark("scroll Settings \(page)")  // ends the open's window: the fling is the test's, not the app's
                app.swipeUp(velocity: .fast)  // the whole page draws, bottom included
                pause(1.5)  // the scroll coasts to a stop before going back (it would read as part of the close)
                alive("scroll Settings \(page)")
                back(page)
            }
            recover("Settings \(page)")
        }
        tab("today")
    }

    /// Back to the top of each tab page past its edge, the way a thumb does it: a fling up from further down that
    /// overshoots and springs back, and a pull down while already at the top. Nothing may move once the page has
    /// sprung back (build 24: Settings' Rest between sets and Units tiles jumped after the bounce). The motion check
    /// reads marks named "bounce ..." with its own rules (motion.py).
    func topBounces() {
        for id in ["settings", "history", "progress"] {
            let t = app.buttons["tab.\(id)"]
            guard t.waitForExistence(timeout: 4) else { XCTFail("MISSING: tab \(id)"); return }
            t.tap(); pause(1.2)
            if id == "history" { for _ in 0..<3 { app.swipeDown(velocity: .fast) }; pause(1) }
            let middle = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            // A fling up to the top from a little way down.
            middle.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)),
                         withVelocity: .slow, thenHoldForDuration: 0.1)
            pause(1.2)
            mark("bounce fling \(id)")
            let low = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
            low.press(forDuration: 0.02, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)),
                      withVelocity: .fast, thenHoldForDuration: 0)
            pause(4)
            alive("bounce fling \(id)")
            // From a screen or more down, flung hard: the page arrives at the top fast and overshoots further.
            app.swipeUp(velocity: .slow); app.swipeUp(velocity: .slow)
            pause(1.2)
            mark("bounce far \(id)")
            app.swipeDown(velocity: XCUIGestureVelocity(4000))
            pause(4)
            alive("bounce far \(id)")
            // The tab tapped again from further down: the page glides back to the top by itself.
            app.swipeUp(velocity: .slow)
            pause(1.2)
            mark("bounce tabtap \(id)")
            t.tap()
            pause(4)
            alive("bounce tabtap \(id)")
            if id == "settings" {
                // A scroll that starts with the finger on a glass control (Units' kg): the control must not stretch
                // with the finger and snap back when the page takes the touch.
                let kg = app.buttons["kg"].firstMatch
                if kg.exists {
                    let f = kg.frame
                    log(String(format: "RECT glass_drag_settings %.0f %.0f %.0f %.0f", f.minX, f.minY, f.width, f.height))
                    // Resolved before the mark: XCTest's element queries can take many seconds on the CI Mac, and the
                    // motion check reads the recording from the mark on.
                    let start = kg.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                    _ = start.screenPoint
                    mark("glass drag settings")
                    start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 220)),
                                withVelocity: .slow, thenHoldForDuration: 0.4)
                    pause(3)
                    alive("glass drag settings")
                }
            }
            // At the top already: pull down past the edge, hold, let go.
            mark("bounce pull \(id)")
            let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
            top.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)),
                      withVelocity: .default, thenHoldForDuration: 0.3)
            pause(4)
            alive("bounce pull \(id)")
        }
        tab("today")
    }

    func homeCards() {
        if open("cardio card", ["Log cardio"], scroll: true) { cardGrabberDrags("cardio card") }
        recover("cardio card")
    }

    // MARK: Gestures

    /// The tab pages follow a sideways swipe: right from Settings is Progress, left again is Settings.
    func tabSwipes() {
        let w = app.frame.width, y = app.frame.height * 0.55
        drag("swipe tab to progress", from: point(w * 0.25, y), to: point(w * 0.9, y))
        if !app.buttons["tab.progress"].isSelected {
            broken("a swipe right on Settings did not slide to Progress", "swipe tab to progress")
        }
        drag("swipe tab to settings", from: point(w * 0.75, y), to: point(w * 0.1, y))
        if !app.buttons["tab.settings"].isSelected {
            broken("a swipe left on Progress did not slide back to Settings", "swipe tab to settings")
            tab("settings")
        }
    }

    /// A short drag on the grabber springs the card back; a long one closes it.
    func cardGrabberDrags(_ name: String) {
        let grabber = app.buttons["Dismiss"]
        guard grabber.exists, grabber.isHittable else { closeCard(name); return }
        let start = grabStart(grabber)
        drag("drag \(name) a little", from: start, to: start.withOffset(CGVector(dx: 0, dy: 50)), velocity: 300)
        if tabBarReady || !grabber.exists {
            broken("a 50 pt drag on the \(name)'s grabber closed it (it should spring back)", "drag \(name) a little")
            return
        }
        func pullDown() {
            markDragShut(name, grabber)
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: reach(grabber, 420))),
                        withVelocity: XCUIGestureVelocity(rawValue: 1200), thenHoldForDuration: 0)
            pause(closing)
            alive("close drag \(name)")
        }
        pullDown()
        // Now and then the slow simulator hands the drag to Notification Center, so the card never got it. Only then
        // is it done again: a card that got the drag and stayed open still fails.
        if !tabBarReady, notificationCenterDown {
            log("Notification Center took the drag on the \(name)'s grabber: closing it and dragging again")
            app.activate()
            pause(settle)
            pullDown()
        }
        if !tabBarReady { broken("dragging the \(name)'s grabber down did not close it", "close drag \(name)") }
    }

    /// The number tile of the given name (it carries the number as its value), in reach of a finger.
    func numberTile(_ label: String) -> XCUIElement? {
        let tiles = app.buttons.matching(NSPredicate(format: "label ==[c] %@", label))
        for i in 0..<min(tiles.count, 6) {
            let e = tiles.element(boundBy: i)
            if let v = e.value as? String, !v.isEmpty, e.isHittable, clear(e) { return e }
        }
        return nil
    }

    /// The workout page back at its top, where its name, numbers and buttons are (earlier steps leave it scrolled).
    /// Not marked: a drag that scrolls is not an open.
    func workoutTop() {
        let name = app.descendants(matching: .any).matching(identifier: "workout.exercise").firstMatch
        // The way a thumb does it: tap the selected tab again and the page goes back to its top.
        let tab = app.buttons["tab.workout"]
        if name.exists, name.frame.minY < 70, tab.exists, tab.isSelected {
            mark("scroll to the workout's top")
            tab.tap()
            pause(1)
        }
        for _ in 0..<6 where name.exists && name.frame.minY < 70 {
            // In the left margin, off the cards: a drag that starts on a workout card has never scrolled this page
            // under XCTest.
            point(6, app.frame.height * 0.3)
                .press(forDuration: 0.02, thenDragTo: point(6, app.frame.height * 0.8),
                       withVelocity: XCUIGestureVelocity(rawValue: 2500), thenHoldForDuration: 0)
            pause(0.8)
        }
    }

    /// The selected tab's identifier, "tab.workout" during a workout.
    var selectedTab: String {
        let tabs = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tab.' AND selected == true"))
        return tabs.count > 0 ? tabs.element(boundBy: 0).identifier : ""
    }

    /// In a workout: hold and drag the weight number, and swipe the exercise name to the next exercise and back.
    func workoutGestures() {
        workoutTop()
        var tile = numberTile("Weight")
        if tile == nil {
            // Lift the page a little so the tile is clear of the tab bar.
            drag("drag page up", from: point(app.frame.width * 0.5, app.frame.height * 0.45),
                 to: point(app.frame.width * 0.5, app.frame.height * 0.3), velocity: 400)
            tile = numberTile("Weight")
        }
        if let tile {
            let before = tile.value as? String ?? ""
            let c = tile.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            drag("drag weight up", from: c, to: c.withOffset(CGVector(dx: 0, dy: -60)), hold: 0.45, velocity: 120)
            let up = tile.value as? String ?? ""
            log("weight drag: \(before) -> \(up)")
            if !tabBarReady {
                broken("letting go of a hold-and-drag on Weight opened a card", "drag weight up")
                closeCard("weight after drag")
            } else if up == before {
                broken("holding and dragging the weight up did not change it (\(before))", "drag weight up")
            }
            drag("drag weight down", from: c, to: c.withOffset(CGVector(dx: 0, dy: 60)), hold: 0.45, velocity: 120)
            let down = tile.value as? String ?? ""
            log("weight drag back: \(up) -> \(down)")
            if !tabBarReady { closeCard("weight after drag") }
            else if down == up { broken("dragging the weight down did not change it (\(up))", "drag weight down") }
        } else {
            broken("no weight number in reach to hold and drag", "drag weight")
        }

        let name = app.descendants(matching: .any).matching(identifier: "workout.exercise").firstMatch
        workoutTop()
        let tabBefore = selectedTab
        guard name.waitForExistence(timeout: 2), name.isHittable, name.frame.minY >= 70 else {
            broken("no exercise name to swipe", "swipe exercise"); return
        }
        let first = name.label
        let position = name.value as? String ?? ""
        log("exercise name: \(first), \(position.isEmpty ? "the only exercise" : position)")
        guard !position.isEmpty else { return }  // one exercise: nothing to swipe to
        let f = name.frame
        let y = f.midY
        drag("swipe exercise next", from: point(f.minX + min(f.width * 0.8, 160), y), to: point(f.minX - 10, y),
             velocity: 1200)
        let next = name.exists ? name.label : ""
        log("exercise swipe: \(first) -> \(next)")
        guard next != first, !next.isEmpty else {
            broken("swiping the exercise name left did not go to the next exercise (\(first))", "swipe exercise next")
            return
        }
        let g = name.frame
        drag("swipe exercise back", from: point(g.minX + 10, g.midY), to: point(g.minX + 200, g.midY), velocity: 1200)
        let back = name.exists ? name.label : ""
        if back != first {
            broken("swiping the exercise name right did not come back to \(first) (shows \(back))", "swipe exercise back")
        }
        if selectedTab != tabBefore {
            broken("an exercise swipe changed the tab (\(tabBefore) -> \(selectedTab))", "swipe exercise back")
            if let id = tabBefore.split(separator: ".").last { tab(String(id)) }
        }
    }

    /// In Edit workout: swipe a row left to show its delete, swipe it back, hold it for the trash, then cancel.
    func editorGestures() {
        let removes = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Remove '"))
        guard removes.count > 0 else { broken("Edit workout shows no exercise to swipe", "editor gestures"); return }
        let minus = removes.element(boundBy: 0)
        let label = minus.label
        let exercise = String(label.dropFirst("Remove ".count))
        let f = minus.frame
        guard minus.isHittable, f.midY > 80, f.midY < app.frame.height - 80 else {
            broken("the first Edit workout row is out of reach", "editor gestures"); return
        }
        let start = point(max(40, f.minX - 70), f.midY)
        let same = app.buttons.matching(NSPredicate(format: "label == %@", label))
        drag("drag row to show delete", from: start, to: start.withOffset(CGVector(dx: -150, dy: 0)), velocity: 600)
        if same.count < 2 {
            broken("swiping the \(exercise) row left did not show its delete button", "drag row to show delete")
        } else {
            drag("drag row closed", from: point(app.frame.width * 0.35, f.midY), to: point(app.frame.width * 0.8, f.midY),
                 velocity: 600)
            if same.count > 1 { broken("swiping the \(exercise) row right did not hide its delete button", "drag row closed") }
        }
        alive("editor swipe")
        let trash = app.buttons.matching(NSPredicate(format: "label == %@", "Delete \(exercise)")).firstMatch
        mark("drag hold for trash")
        start.press(forDuration: 0.8)
        pause(settle)
        alive("hold for trash")
        guard trash.waitForExistence(timeout: 1) else {
            broken("holding the \(exercise) row did not show the trash button", "drag hold for trash"); return
        }
        tapMarked("trash confirm", trash)
        let cancel = app.buttons.matching(NSPredicate(format: "label ==[c] %@", "Cancel")).firstMatch
        if cancel.waitForExistence(timeout: 2) {
            mark("close trash confirm"); cancel.tap(); pause(closing); alive("close trash confirm")
        } else {
            broken("the trash button did not ask before deleting \(exercise)", "trash confirm")
        }
        if same.count == 0 { broken("\(exercise) is gone after Cancel", "close trash confirm") }
    }

    /// Hold the exercise name: the trash pops in; it asks first, deletes, and Undo brings the exercise back.
    func holdToDelete() {
        let trash = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Delete ' AND label ENDSWITH ' from today'")).firstMatch
        // The big name at the top (a header the app also marks as a button).
        workoutTop()
        let name = app.descendants(matching: .any).matching(identifier: "workout.exercise").firstMatch
        guard name.exists, name.isHittable, name.frame.minY >= 70 else {
            XCTFail("MISSING: no exercise name to hold")
            dump("hold to delete")
            return
        }
        // The trash leaves by itself after 5 s untouched, and a crawling CI Mac can take longer than that to answer, so
        // its place is read in one go and touched at once. If it left all the same, the name is held again.
        var asked: XCUIElement?
        for attempt in 1...3 where asked == nil {
            name.press(forDuration: 0.8)
            guard trash.waitForExistence(timeout: 2) else {
                XCTFail("HOLD: no trash after holding the exercise name")
                dump("hold to delete")
                return
            }
            guard let place = (try? trash.snapshot())?.frame else {
                log("the trash left before the tap (hold \(attempt))")
                continue
            }
            mark("delete exercise card")
            point(place.midX, place.midY).tap()
            opened += 1
            pause(settle)
            alive("open delete exercise card")
            asked = find(["Yes, delete"], wait: 2)
            if asked == nil {
                log("no delete question (hold \(attempt))")
                closeCard("delete exercise card")
                workoutTop()
            }
        }
        guard let yes = asked else {
            XCTFail("HOLD: the trash never asked before deleting")
            dump("hold to delete")
            return
        }
        yes.tap()
        pause(1)
        shot("deleted with undo")
        if let undo = find(["Undo delete"], wait: 2) {
            if undo.exists { undo.tap() } else { log("Undo delete bar went away before the tap") }
            pause(1)
        } else { XCTFail("UNDO: no Undo after deleting") }
        shot("undo brought it back")
        alive("hold to delete")
    }

    func workout() {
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
        // Finding Add exercise left the page scrolled to its end on a day with many planned exercises.
        workoutTop()
        // By the tile, not the word: on a day that starts with Weighted Chin Ups, "Weight" opened the exercise list.
        for tile in ["Weight", "Reps"] {
            guard let e = numberTile(tile) else { XCTFail("MISSING: the \(tile) number"); dump("\(tile) number"); continue }
            tapMarked("\(tile.lowercased()) card", e)
            closeCard("\(tile.lowercased()) card")
        }
        if open("plates card", ["Plates"], required: false) { shot("plates card"); closeCard("plates card") }
        // One-tap warm-up ramp (only before the first set, with a weight to warm up for).
        if open("fill ramp", ["Fill warm-up ramp"], required: false) {
            // No Undo tap: its row leaves on its own after 6 s, and XCTest's idle waits outlast that (a query on the
            // row as it faded failed the tour). The filled warm-ups stay; Log set below still logs set 1.
            pause(1.2); alive("fill ramp"); shot("after fill ramp")
        }
        if open("log set", ["Log set"]) {
            // Log set with no weight yet opens the weight card first.
            if !tabBarReady { closeCard("weight before log") }
        }
        if open("log set 2", ["Log set"], required: false), !tabBarReady { closeCard("weight before log") }
        if open("rest timer card", ["Rest timer"], required: false) { closeCard("rest timer card") }
        superset()
        workoutTop()
        supersetDrags()
        if open("workout options card", ["Workout options"]) { closeCard("workout options card") }
        if open("1RM calculator card", ["1RM calculator"], required: false) {
            shot("1RM calculator")
            // The rep table scrolls up from under the guide, inside the card.
            let title = app.staticTexts["Weight for each rep count"]
            if title.exists {
                let from = title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -260)))
                pause(0.8)
                alive("1RM rep table")
                shot("1RM rep table")
            } else {
                log("no 1RM rep table title")
            }
            closeCard("1RM calculator card")
        }
        if open("note card", ["Add note", "Edit note"], required: false) { closeCard("note card") }
        recover("workout")
        workoutGestures()
        recover("workout gestures")
        holdToDelete()
        recover("hold to delete")
        // Scrolled down, the calculator and chart pop up into the top bar; back at the top they return.
        app.swipeUp(velocity: .slow)
        pause(1.2)
        shot("tools in top bar")
        log("tools in bar: calculator \(app.buttons["1RM calculator"].exists) chart \(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Progress for'")).firstMatch.exists)")
        alive("scroll workout")
        topRowAtEnd()
        // Back to the top with the drag that is known to scroll this page: the app's own swipe never moved it (the
        // two pictures here were always the same), and Finish was then looked for over the sets scrolled under the
        // bar, where it is found or not by how far the page went.
        workoutTop()
        pause(1)
        shot("tools back by name")
        if open("finish", ["Finish workout"]) {
            // A confirm card first, then the summary.
            if let confirm = find(["Finish"], wait: 2) { tapMarked("summary", confirm) }
            closeCard("summary")
        }
        recover("finish")
    }

    /// Today's workout starts with last time's superset: open its first exercise from the Workout list, log a set (the
    /// page turns to the other one with no rest), then log that one (the rest starts and the page turns back).
    func superset() {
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

    /// The top row with the list scrolled to its end and a card under it: its buttons must answer a real touch, not
    /// the card. Touched by place: XCTest itself finds only the card there, so `find` and `isHittable` say nothing.
    private func topRowAtEnd() {
        for _ in 0..<4 { app.swipeUp(velocity: .fast) }
        pause(1.2)
        shot("top row at the end")
        for (name, labels) in [("workout options", ["Workout options"]), ("1RM calculator", ["1RM calculator"]),
                               ("note", ["Add note", "Edit note"])] {
            guard let f = labels.map({ button($0) }).first(where: { $0.exists })?.frame, f.minY < 90 else {
                broken("no \(name) in the scrolled top row", "top row"); continue
            }
            log(String(format: "top row %@ %.0f %.0f %.0f %.0f", name, f.minX, f.minY, f.width, f.height))
            // 16 points above the middle: a short name's letters are not that tall, its touch area must be.
            let touch = point(f.midX, f.midY - 16)
            mark("row \(name)")
            touch.tap()
            opened += 1
            pause(settle)
            alive("row \(name)")
            if tabBarReady {
                broken("a touch on \(name) in the scrolled top row did not open it", "top row")
            } else {
                shot("row \(name)")
                closeCard("row \(name)")
            }
        }
        recover("top row")
    }

    /// Drag one Workout list card onto another (they join), Undo; then drag a superset card away from its partner
    /// (it comes out), Undo. Each drop is marked for the motion check.
    func supersetDrags() {
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'workoutRow.'"))
        let members = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'workoutRow.' AND value == 'In a superset'"))
        let bottom = app.frame.height - 130  // above the floating tab bar
        func visible(_ e: XCUIElement) -> Bool { e.exists && e.frame.minY > 90 && e.frame.maxY < bottom }
        // However this ends, the steps after it start from the top: with the list scrolled under the top row, XCTest
        // finds the card there and none of the row's buttons.
        defer {
            workoutTop()
            recover("superset drags")
        }
        /// Pulls the page by about `distance` points (up when above 0), slowly and in the left margin: the app's own
        /// swipe covers most of a small screen and stepped right over the one place where two tall cards fit.
        func pull(_ distance: CGFloat) {
            // At least 40 points, or the page takes it for a tap; at most a third of a small screen at a time.
            let half = (distance < 0 ? -1 : 1) * min(120, max(20, abs(distance) / 2)), y = app.frame.height * 0.5
            point(6, y + half).press(forDuration: 0.02, thenDragTo: point(6, y - half),
                                     withVelocity: XCUIGestureVelocity(rawValue: 250), thenHoldForDuration: 0.6)
            pause(0.8)
        }
        /// Pulls until both cards of the pair stand between the top row and the tab bar. The page glides on after the
        /// finger lifts, by more on a fast Mac than on a slow one, so each pull learns from how far the last one went.
        func bring(_ a: XCUIElement, _ b: XCUIElement) {
            var glide: CGFloat = 0
            for _ in 0..<16 where !(visible(a) && visible(b)) {
                let was = a.frame.minY
                let target = 90 + max(4, (bottom - 90 - (b.frame.maxY - was)) / 2)
                var want = was - target
                // Closer than the shortest pull goes: step away first, to come back from a distance that can be hit.
                if abs(want) < 40 + glide { want = (want < 0 ? 1 : -1) * (120 + glide) }
                let finger = min(240, max(40, abs(want) - glide))
                pull(want < 0 ? -finger : finger)
                let went = abs(was - a.frame.minY)
                log(String(format: "superset scroll: card at %.0f, wanted %.0f, finger %.0f, page went %.0f", was, target, finger, went))
                // The page's end stops a pull short: that says nothing about the glide.
                if went > finger * 0.5 { glide = min(250, max(0, went - finger)) }
            }
        }
        // The first two plain cards in a row that fit the screen together, wherever the page is now.
        func plainPair() -> (XCUIElement, XCUIElement)? {
            let all = (0..<rows.count).map { rows.element(boundBy: $0) }
            for (a, b) in zip(all, all.dropFirst())
            where a.value as? String != "In a superset" && b.value as? String != "In a superset"
                && b.frame.maxY - a.frame.minY < bottom - 100 { return (a, b) }
            return nil
        }
        guard let pair = plainPair() else {
            log("skipped superset drags: no two plain cards that fit the screen"); dump("superset drags"); return
        }
        bring(pair.0, pair.1)
        guard visible(pair.0), visible(pair.1) else {
            broken("the page did not scroll to two plain cards", "superset drags"); return
        }
        let (a, b) = pair
        let before = members.count
        shot("superset drag before")
        // A finger drag ("drag_" marks: the motion check lets a dragged card move both ways).
        func drag(_ name: String, from: XCUICoordinate, to: XCUICoordinate) {
            mark("drag \(name)")
            from.press(forDuration: 0.8, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.4)
            mark("drop \(name)")  // the finger is up: the after-landing check runs from here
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
            mark("superset undo join")
            undoJoin.tap()
            opened += 1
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
        for _ in 0..<12 {
            guard let found = out else { break }
            let (member, above) = found
            if member.frame.maxY > bottom { pull(member.frame.maxY - bottom + 20) }
            else if above.frame.minY < 160 { pull(above.frame.minY - 180) }
            else { break }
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
        // The Undo toast shows only after a split, and it times out: tap it first (a screenshot and a count query
        // took long enough on the CI Mac for it to be gone).
        if undoSplit == nil, members.count > beforeOut - 1 {
            // Dropped onto the card above instead (it joined that one): say so, and undo it so the rest of the tour
            // runs on the workout it expects.
            let joinedInstead = find(["Undo superset made"], wait: 0.5)
            XCTFail("SUPERSET: dragging a card out did not split it (\(beforeOut) -> \(members.count))" +
                    (joinedInstead != nil ? "; it joined the card above instead" : ""))
            joinedInstead?.tap()
            dump("superset out")
        }
        if let undo = undoSplit {
            mark("superset undo split")
            undo.tap()
            opened += 1
            pause(settle)
            shot("superset split undone")
            if !waitForCount(members, beforeOut) {
                XCTFail("SUPERSET: Undo did not put the split back (\(members.count) vs \(beforeOut))")
                dump("superset undo split")
            }
        } else {
            XCTFail("SUPERSET: no Undo after splitting")
        }
    }

    /// Waits up to `seconds` for `query` to hold `count` elements: rows re-render as the list animates back.
    func waitForCount(_ query: XCUIElementQuery, _ count: Int, seconds: Double = 5) -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        repeat {
            if query.count == count { return true }
            pause(0.5)
        } while Date() < deadline
        return query.count == count
    }

    func history() {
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
            editorGestures()
            closeCard("edit workout")
            if let discard = find(["Discard"], wait: 1) { discard.tap(); pause(1) }
        }
        recover("history")
        planCard()
    }

    /// An upcoming day: the small Plan day / Edit plan button on its title opens the plan card, and a drag down on
    /// the card's grabber closes it (nothing edited, so no Discard changes? question).
    func planCard() {
        for _ in 0..<3 { app.swipeDown(velocity: .fast) }
        pause(0.8)
        let upcoming = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Suggested' OR label CONTAINS[c] 'Planned'"))
        guard upcoming.count > 0 else { log("skipped plan card: no upcoming day"); return }
        let target = upcoming.element(boundBy: 0)
        guard target.isHittable else { log("skipped plan card: upcoming day not tappable"); return }
        tapMarked("history upcoming day", target)
        guard open("plan card", ["Plan day", "Edit plan"]) else { recover("plan card"); return }
        let grabber = app.buttons["Dismiss"]
        guard grabber.exists, grabber.isHittable else {
            XCTFail("BROKEN: the plan card has no grabber to drag down")
            dump("plan card")
            recover("plan card")
            return
        }
        let start = grabber.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        // Not marked for the motion check: it checks that an open lands still, and a drag close is the finger
        // holding the card part way down and then the slide away carrying on from there.
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 500)))
        pause(1)
        alive("drag the plan card closed")
        if !tabBarReady {
            XCTFail("BROKEN: a drag down on the plan card did not close it")
            dump("plan card after drag")
            recover("plan card")
        }
    }

    /// Taps one side of Progress's lb/kg switch (one accessibility element: the left half is lb, the right kg) and
    /// checks the switch now says that unit.
    func unitSwitch(_ name: String, kg: Bool) {
        let e = app.buttons["progress-unit-switch"]
        guard e.waitForExistence(timeout: 3), e.isHittable, clear(e) else {
            XCTFail("MISSING: no lb/kg switch for \(name)")
            dump(name)
            return
        }
        let point = e.coordinate(withNormalizedOffset: CGVector(dx: kg ? 0.75 : 0.25, dy: 0.5))
        _ = point.screenPoint
        mark(name)
        point.tap()
        opened += 1
        pause(settle)
        alive(name)
        let want = kg ? "Kilograms" : "Pounds"
        if (e.value as? String) != want {
            XCTFail("BROKEN: \(name): the switch says \(String(describing: e.value)), wanted \(want)")
            dump(name)
        }
        shot(name)
    }

    func progress() {
        tab("progress")
        unitSwitch("progress kg", kg: true)
        if open("exercise chart", ["Bench", "Squats", "RDLs"], scroll: true) {
            shot("chart in kg")
            unitSwitch("chart lb", kg: false)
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

    /// Progress > Filters > the class chip: the list of every class of that kind (the log has Solid Core days).
    /// Before progress(), which leaves an exercise's chart open over the list.
    func classes() {
        tab("progress")
        for _ in 0..<3 { app.swipeDown(velocity: .fast) }
        pause(0.6)
        guard open("filters", ["Filters"], scroll: true) else { recover("classes"); return }
        if open("class list", ["Solid Core"]) {
            shot("class list")
            closeCard("class list")
        }
        if let done = find(["Done"], wait: 1) { done.tap(); pause(0.6) }
        recover("classes")
    }
}
