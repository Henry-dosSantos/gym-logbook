import XCTest

/// Scrolls the way a thumb does: slanted, in an arc, starting a little sideways, and fast enough to cover 20 pt
/// between two touches. XCTest's own swipes are dead straight and start slowly, so they passed while Henry's thumb
/// slid rows open and could not scroll the calendar at all. Run with TOUR_ONLY=thumbs.
extension LaunchTour {
    /// One finger's way, from where it lands: x, y and the time, in points and seconds. Up the screen, by the right
    /// thumb; `mirrored` and `down` turn it round.
    struct ThumbPath {
        let name: String
        let height: CGFloat
        let seconds: Double
        /// How far across at each part of the way (0 to 1).
        let across: (CGFloat) -> CGFloat

        static let all = [
            ThumbPath(name: "arc", height: 190, seconds: 0.35) { 46 * sin($0 * .pi * 0.6) },
            ThumbPath(name: "hook", height: 190, seconds: 0.3) { $0 < 0.05 ? 180 * $0 : 9 + 40 * $0 },
            ThumbPath(name: "slant", height: 180, seconds: 0.22) { 100 * $0 },
            ThumbPath(name: "slow", height: 170, seconds: 0.8) { 24 * $0 },
            ThumbPath(name: "flick", height: 190, seconds: 0.075) { 85 * $0 }
        ]
    }

    /// Lets the finger land at `from` and go `path`. Not XCTest's own drag, which only goes straight.
    func thumb(_ path: ThumbPath, from: CGPoint, down: Bool, mirrored: Bool) {
        let steps = max(2, Int((path.seconds * 120).rounded()))
        let points = (0...steps).map { i -> CGPoint in
            let part = CGFloat(i) / CGFloat(steps)
            return CGPoint(x: from.x + path.across(part) * (mirrored ? -1 : 1),
                           y: from.y + path.height * part * (down ? 1 : -1))
        }
        trace(points, seconds: path.seconds)
    }

    /// A finger through `points`, evenly over `seconds`. XCTest fills in the way between the points it is given, and
    /// plays them far too fast when they come close together (120 a second: a 0.35 s arc was over in 0.03 s). So it gets
    /// only a few, each just before a frame of the screen: the first frame of the movement, then every fourth or more.
    func trace(_ points: [CGPoint], seconds: Double) {
        typealias Alloc = @convention(c) (AnyClass, Selector) -> Unmanaged<NSObject>
        typealias InitPath = @convention(c) (NSObject, Selector, CGPoint, Double) -> Unmanaged<NSObject>
        typealias Move = @convention(c) (NSObject, Selector, CGPoint, Double) -> Void
        typealias Lift = @convention(c) (NSObject, Selector, Double) -> Void
        typealias InitRecord = @convention(c) (NSObject, Selector, NSString, Int) -> Unmanaged<NSObject>
        typealias Add = @convention(c) (NSObject, Selector, NSObject) -> Void
        typealias Send = @convention(c) (NSObject, Selector, UnsafeMutablePointer<NSError?>?) -> Bool
        guard let pathClass = NSClassFromString("XCPointerEventPath"), let recordClass = NSClassFromString("XCSynthesizedEventRecord"),
              let first = points.first else { return XCTFail("THUMB: this Xcode has no pointer paths") }
        func alloc(_ type: AnyClass) -> NSObject {
            let selector = NSSelectorFromString("alloc")
            return unsafeBitCast(method_getImplementation(class_getClassMethod(type, selector)!), to: Alloc.self)(type, selector)
                .takeUnretainedValue()
        }
        func call<T>(_ object: NSObject, _ name: String, _ type: T.Type) -> (T, Selector) {
            let selector = NSSelectorFromString(name)
            guard object.responds(to: selector) else { fatalError("THUMB: no \(name)") }
            return (unsafeBitCast(object.method(for: selector), to: type), selector)
        }
        let frame = 1.0 / 60, frames = max(2, Int(seconds / frame + 0.01))
        // Points that stay where the finger landed are a hold: it lasts until the last of them.
        let still = points.prefix { $0 == first }.count - 1
        let held = min(frames - 1, Int((Double(still) / Double(points.count - 1) * Double(frames)).rounded()))
        let step = max(4, Int((Double(frames - held) / 6).rounded(.up)))
        var keys = held > 0 ? [held, held + 1] : [1]
        while let last = keys.last, last + step < frames { keys.append(last + step) }
        if keys.last != frames { keys.append(frames) }
        func place(_ key: Int) -> CGPoint {
            let at = Double(key) / Double(frames) * Double(points.count - 1), i = min(Int(at), points.count - 2), part = at - Double(i)
            return CGPoint(x: points[i].x + (points[i + 1].x - points[i].x) * part, y: points[i].y + (points[i + 1].y - points[i].y) * part)
        }
        let (start, startName) = call(alloc(pathClass), "initForTouchAtPoint:offset:", InitPath.self)
        let path = start(alloc(pathClass), startName, first, 0).takeUnretainedValue()
        let (move, moveName) = call(path, "moveToPoint:atOffset:", Move.self)
        for key in keys { move(path, moveName, key == held ? first : place(key), Double(key) * frame - 0.002) }
        let (lift, liftName) = call(path, "liftUpAtOffset:", Lift.self)
        lift(path, liftName, Double(frames) * frame - 0.001)
        let (make, makeName) = call(alloc(recordClass), "initWithName:interfaceOrientation:", InitRecord.self)
        let record = make(alloc(recordClass), makeName, "thumb", 1).takeUnretainedValue()
        let (add, addName) = call(record, "addPointerEventPath:", Add.self)
        add(record, addName, path)
        var problem: NSError?
        let (send, sendName) = call(record, "synthesizeWithError:", Send.self)
        if !send(record, sendName, &problem) { XCTFail("THUMB: not sent: \(String(describing: problem))") }
    }

    /// Every path, both thumbs, up and back down. `spot` is where the finger lands (nil: nothing to land on), `place`
    /// something on the page whose way tells how far it scrolled, `opened` how many rows show their Delete.
    private func scrolls(_ page: String, tab: String?, settle: Double = 1.1, spot: (_ down: Bool) -> CGPoint?,
                         place: () -> CGFloat, opened: () -> Int) {
        var stuck = false
        for path in ThumbPath.all {
            for mirrored in [false, true] {
                for down in [false, true] {
                    let name = "\(page) \(path.name) \(mirrored ? "left" : "right") \(down ? "down" : "up")"
                    guard let from = spot(down) else { broken("nothing to land on: \(name)", "thumb \(page)"); return }
                    let before = place(), rows = opened()
                    mark("scroll \(name)")
                    thumb(path, from: from, down: down, mirrored: mirrored)
                    pause(settle)
                    alive(name)
                    let moved = place() - before
                    log(String(format: "THUMB %@ from %.0f,%.0f moved %.0f", name, from.x, from.y, moved))
                    // Nowhere to go back from.
                    if down, stuck { stuck = false; continue }
                    stuck = !down && moved > -40
                    if down ? moved < 40 : moved > -40 { XCTFail("BROKEN: \(name) moved \(Int(moved)) pt"); log("BROKEN \(name)") }
                    if opened() > rows { XCTFail("BROKEN: \(name) opened a row"); log("BROKEN \(name) opened a row") }
                    // The Workout tab sometimes has its name only.
                    if let tab, !app.buttons.matching(NSPredicate(format: "identifier == %@ OR label ==[c] %@", "tab.\(tab)", tab)).firstMatch.isSelected { broken("\(name) changed the tab", "thumb \(page)"); return }
                }
            }
        }
    }

    /// Straight across, a few points off level; with `arc`, over a hill that high, as a thumb goes.
    private func across(from: CGPoint, by dx: CGFloat, drop: CGFloat = 6, arc: CGFloat = 0, seconds: Double = 0.25) {
        let steps = max(2, Int(seconds * 120))
        trace((0...steps).map { let p = CGFloat($0) / CGFloat(steps); return CGPoint(x: from.x + dx * p, y: from.y + drop * p - arc * sin(p * .pi)) },
              seconds: seconds)
        pause(1.1)
    }

    func thumbs() {
        // TOUR_PART runs only some of them: "warm-ups cardio".
        let part = ProcessInfo.processInfo.environment["TOUR_PART"] ?? ""
        func runs(_ name: String) -> Bool { part.isEmpty || part.contains(name) }
        if runs("history") { thumbsOnHistory() }
        if runs("plan") { thumbsOnPlan() }
        if runs("cardio") { thumbsOnCardio() }
        if runs("chart") { thumbsOnChart() }
        // The other rows that swipe. The names go before the warm-ups: those start the workout, which takes the list away.
        if runs("rows") { thumbsOnEditor(); thumbsOnNames() }
        // Only when asked for: the rows of the plan and the warm-ups, swiped in every way without the scrolls.
        if part.contains("swipes") { thumbsOnPlan(swipesOnly: true) }
        if runs("warm-ups") { thumbsOnWarmups() }
        if part.contains("swipes") { thumbsOnWarmups(swipesOnly: true) }
        if runs("rows") { thumbsOnNotes() }
    }

    /// The same row swiped open and closed again: untouched, right after a flick up and one back down, in an arc, and
    /// by XCTest's own finger.
    private func swipes(_ page: String, row: () -> CGPoint?, other: () -> CGPoint?, opened: () -> Int,
                        held: () -> Bool, unheld: () -> Void, tapped: () -> Bool) {
        let height = app.frame.height
        func swipe(_ name: String, _ go: (CGPoint) -> Void) {
            guard let at = row() else { return broken("no row to swipe: \(name)", "thumb swipes") }
            let had = opened()
            mark("drag \(page) \(name)")
            go(at)
            pause(1.2)
            let shows = opened() > had
            log("THUMB \(page) swipe \(name) at \(Int(at.x)),\(Int(at.y)) \(shows ? "opened" : "did NOT open")")
            shot("\(page) \(name)")
            guard shows else {
                broken("\(page) swipe \(name) shows no Delete", "thumb swipes")
                // The swipe was a tap: whatever that opened goes away again.
                if let away = find(["Cancel", "Close"], wait: 0.5), page != "plan" { away.tap(); pause(1) }
                return
            }
            across(from: CGPoint(x: at.x - 90, y: at.y), by: 130)
            if tapped() { broken("\(page) swipe \(name) was a tap too", "thumb swipes tap") }
            if opened() > had { broken("\(page) swipe back after \(name) leaves Delete showing", "thumb swipes back") }
        }
        let flick = ThumbPath.all.last!
        func flicked() {
            thumb(flick, from: CGPoint(x: app.frame.midX, y: height * 0.66), down: false, mirrored: false); pause(1.1)
            for _ in 0..<2 { thumb(flick, from: CGPoint(x: app.frame.midX, y: height * 0.4), down: true, mirrored: false); pause(1.1) }
        }
        swipe("untouched") { across(from: $0, by: -130) }
        swipe("again") { across(from: $0, by: -130) }
        flicked()
        swipe("after a scroll") { across(from: $0, by: -130) }
        swipe("arc") { across(from: $0, by: -130, arc: 12) }
        flicked()
        swipe("arc after a scroll") { across(from: $0, by: -130, arc: 12) }
        flicked()
        swipe("slow after a scroll") { across(from: $0, by: -130, seconds: 0.6) }
        flicked()
        swipe("system finger after a scroll") {
            point($0.x, $0.y).press(forDuration: 0.02, thenDragTo: point($0.x - 130, $0.y), withVelocity: 500, thenHoldForDuration: 0)
        }
        // One row open at a time.
        flicked()
        if let at = row(), let next = other() { oneOpen(page, at, next, opened: opened) } else { log("THUMB \(page) skipped one open at a time: one row in reach") }
        // The swipe takes nothing from a finger held still, nor from a tap.
        if let at = row() {
            mark("drag hold \(page) row")
            point(at.x, at.y).press(forDuration: 0.8); pause(1)
            log("THUMB \(page) row held: \(held())")
            shot("\(page) row held")
            if held() { unheld() } else { broken("holding a \(page) row does nothing", "thumb swipes hold") }
        }
        if let at = row() {
            mark("tap \(page) row")
            point(at.x, at.y).tap(); pause(1)
            log("THUMB \(page) row tapped: \(tapped())")
            shot("\(page) row tapped")
            if !tapped() { broken("a tap on a \(page) row does nothing", "thumb swipes tap") }
        }
    }

    /// A row swiped open closes as the next one opens, and that one swipes shut.
    private func oneOpen(_ page: String, _ first: CGPoint, _ second: CGPoint, opened: () -> Int) {
        let had = opened()
        mark("drag \(page) first of two")
        across(from: first, by: -130)
        let one = opened() - had
        mark("drag \(page) second of two")
        across(from: second, by: -130)
        let two = opened() - had
        shot("\(page) second of two")
        across(from: CGPoint(x: second.x - 90, y: second.y), by: 130)
        let none = opened() - had
        log("THUMB \(page) open: first swipe \(one), second \(two), back \(none)")
        if one != 1 || two != 1 || none != 0 { broken("\(page): two rows swiped one after the other show \(one), \(two), then \(none) open", "thumb one open") }
    }

    /// Every card has one.
    private var cards: Int { app.buttons.matching(NSPredicate(format: "label == 'Dismiss'")).count }

    /// History, Edit workout: a card with its own buttons, swiped by its title and by a set.
    private func thumbsOnEditor() {
        tab("history")
        for _ in 0..<3 { app.swipeDown(velocity: .fast) }
        pause(1)
        let days = app.buttons.matching(NSPredicate(format: "(label CONTAINS[c] ', Push' OR label CONTAINS[c] ', Pull' OR label CONTAINS[c] ', Legs') AND NOT (label CONTAINS[c] 'Planned') AND NOT (label CONTAINS[c] 'Suggested')"))
        guard days.count > 0 else { return broken("no logged day", "thumb editor") }
        tapMarked("history day", days.element(boundBy: days.count - 1))
        guard open("edit workout", ["Edit workout"], scroll: true) else { return }
        let removes = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Remove '"))
        guard removes.count > 1 else { return broken("nothing to swipe in Edit workout", "thumb editor") }
        let height = app.frame.height, name = String(removes.element(boundBy: 0).label.dropFirst(7))
        func title(_ i: Int) -> CGPoint? {
            let f = removes.element(boundBy: i).frame
            return f.midY > 80 && f.midY < height - 85 ? CGPoint(x: f.minX - 40, y: f.midY) : nil
        }
        guard let first = title(0) else { return broken("the first exercise is out of reach", "thumb editor") }
        let set = CGPoint(x: first.x, y: first.y + 62), up = cards
        for (way, from, arc) in [("title", first, 0.0), ("title arc", first, 12.0), ("set", set, 0.0), ("set arc", set, 12.0)] {
            let had = removes.count
            mark("drag editor \(way)")
            across(from: from, by: -130, arc: arc)
            let shows = removes.count > had
            log("THUMB editor swipe \(way) at \(Int(from.x)),\(Int(from.y)) \(shows ? "opened" : "did NOT open")")
            shot("editor \(way)")
            if cards > up { broken("editor swipe \(way) was a tap too", "thumb editor tap"); closeCard("set") }
            if !shows { broken("editor swipe \(way) shows no Remove", "thumb editor"); continue }
            across(from: CGPoint(x: from.x - 90, y: from.y), by: 130)
            if removes.count > had { broken("editor swipe back after \(way) leaves Remove showing", "thumb editor back") }
        }
        if let second = title(1) { oneOpen("editor", first, second, opened: { removes.count }) } else { log("THUMB editor skipped one open at a time: one row in reach") }
        let trash = app.buttons.matching(NSPredicate(format: "label == %@", "Delete \(name)")).firstMatch
        mark("drag hold editor row")
        point(first.x, first.y).press(forDuration: 0.8); pause(1)
        log("THUMB editor row held: \(trash.exists)")
        shot("editor row held")
        if !trash.exists { broken("holding an exercise in Edit workout shows no trash", "thumb editor hold") }
        // The first tap elsewhere puts the trash away.
        point(app.frame.midX, 90).tap(); pause(1)
        mark("tap editor set")
        point(set.x, set.y).tap(); pause(1)
        log("THUMB editor set tapped: \(cards > up)")
        shot("editor set tapped")
        if cards > up { closeCard("set") } else { broken("a tap on a set in Edit workout does nothing", "thumb editor tap") }
        closeCard("edit workout")
        if let discard = find(["Discard"], wait: 1) { discard.tap(); pause(1); broken("the swipes changed the workout", "thumb editor changes") }
        recover("editor")
    }

    /// Today's workout name list: swiped for Rename, Merge and Hide, held and slid over, tapped.
    private func thumbsOnNames() {
        tab("today")
        for _ in 0..<2 { app.swipeDown(velocity: .fast) }
        let name = workoutName
        guard name.waitForExistence(timeout: 4) else { return broken("no workout name on Today", "thumb names") }
        let at = point(name.frame.minX + 40, name.frame.midY)
        func list() -> Bool {
            if exact("New workout", wait: 0.4) != nil { return true }
            mark("morph names open"); at.tap(); pause(settle)
            return exact("New workout") != nil
        }
        guard list() else { return broken("the name list does not open", "thumb names") }
        let hides = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Hide ' AND label != 'Hide merged and hidden'"))
        func row(_ title: String) -> CGPoint? { exact(title).map { CGPoint(x: $0.frame.midX + 50, y: $0.frame.midY) } }
        let was = name.label
        let others = ["Push", "Pull", "Legs"].filter { !was.hasSuffix($0) }
        guard let first = row(others[0]), let second = row(others[1]) else { return broken("no names to swipe", "thumb names") }
        for (way, arc, seconds) in [("straight", 0.0, 0.25), ("arc", 12.0, 0.25), ("slow", 0.0, 0.6)] {
            mark("drag names \(way)")
            across(from: first, by: -130, arc: arc, seconds: seconds)
            let shows = hides.count == 1
            log("THUMB names swipe \(way) at \(Int(first.x)),\(Int(first.y)) \(shows ? "opened" : "did NOT open")")
            shot("names \(way)")
            if !shows { broken("names swipe \(way) shows no buttons", "thumb names"); if !list() { return }; continue }
            across(from: CGPoint(x: first.x - 90, y: first.y), by: 130)
            if hides.count > 0 { broken("names swipe back after \(way) leaves the buttons showing", "thumb names back") }
            if name.label != was { broken("names swipe \(way) picked a name", "thumb names tap") }
        }
        guard list() else { return broken("the name list closed", "thumb names") }
        oneOpen("names", first, second, opened: { hides.count })
        // One of the buttons, tapped once a swipe has uncovered it.
        guard list() else { return broken("the name list closed", "thumb names") }
        mark("drag names for a button")
        across(from: first, by: -130)
        let rename = app.buttons.matching(NSPredicate(format: "label == %@", "Rename \(others[0])")).firstMatch
        if rename.exists, rename.isHittable {
            let up = cards, middle = CGPoint(x: rename.frame.midX, y: rename.frame.midY)
            mark("tap names button"); point(middle.x, middle.y).tap(); pause(1.2)
            let asks = app.textFields.count > 0
            log("THUMB names Rename tapped: \(asks)")
            shot("names rename")
            if !asks { broken("Rename behind a name does nothing", "thumb names button") }
            if cards > up { closeCard("rename card") } else if let away = exact("Cancel", wait: 1) { away.tap(); pause(1) }
        } else { broken("Rename behind a name is out of reach", "thumb names button") }
        // The list closes with a name still open, and comes back with none.
        guard list() else { return broken("the name list closed", "thumb names") }
        mark("drag names before closing")
        across(from: first, by: -130)
        mark("morph names close with one open"); at.tap(); pause(settle)
        let gone = exact("New workout", wait: 0.4) == nil
        guard list() else { return broken("the name list does not open again", "thumb names") }
        log("THUMB names list closed with one open: \(gone), open after: \(hides.count)")
        if !gone || hides.count > 0 { broken("the name list closed with a name open leaves it open", "thumb names close") }
        // Held, the finger slides over the names and picks the one it leaves.
        guard list() else { return broken("the name list closed", "thumb names") }
        mark("drag hold names and slide")
        point(first.x, first.y).press(forDuration: 0.7, thenDragTo: point(second.x, second.y), withVelocity: 200, thenHoldForDuration: 0.2)
        pause(1)
        log("THUMB names held and slid to \(others[1]): \(name.label)")
        shot("names held and slid")
        if !name.label.hasSuffix(others[1]) { broken("holding and sliding over the names does not pick", "thumb names hold") }
        if list(), let to = row(others[0]) {
            mark("tap names row"); point(to.x, to.y).tap(); pause(1)
            log("THUMB names tapped \(others[0]): \(name.label)")
            if !name.label.hasSuffix(others[0]) { broken("a tap on a name does not pick it", "thumb names tap") }
        }
        // The day's own workout again, for what comes after.
        if let day = ["Push", "Pull", "Legs"].first(where: { was.hasSuffix($0) }), list(), let to = row(day) { point(to.x, to.y).tap(); pause(1) }
        recover("names")
    }

    /// The Workout tab, on its own or started now.
    private func toWorkout() -> Bool {
        let started = app.buttons.matching(NSPredicate(format: "identifier == 'tab.workout' OR label ==[c] 'workout'")).firstMatch
        if started.exists { tab("workout"); return true }
        tab("today")
        for _ in 0..<2 { app.swipeDown(velocity: .fast) }
        return open("start workout", ["Start ", "Continue workout"], scroll: true)
    }

    /// The list under the workout: a short swipe writes a note, a long one asks to delete. A row needs a set for that.
    private func thumbsOnNotes() {
        guard toWorkout() else { return }
        workoutTop()
        // The tap on a warm-up left it open for editing; on a small screen its Cancel edit is under the tab bar.
        if app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] 'Cancel edit'")).firstMatch.exists {
            guard open("cancel edit", ["Cancel edit"], scroll: true) else { return }
            pause(1); workoutTop()
        }
        guard open("log set", ["Log set"]) else { return }
        if !tabBarReady { closeCard("weight before log") }
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'workoutRow.'"))
        let logged = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'workoutRow.' AND selected == true")).firstMatch
        guard logged.waitForExistence(timeout: 3) else { return broken("no exercise in the workout's list", "thumb notes") }
        let row = app.buttons[logged.identifier], height = app.frame.height
        /// Its middle, with the page pulled in the left margin until it is in reach.
        func spot(_ e: XCUIElement) -> CGPoint? {
            for _ in 0..<8 {
                let f = e.frame, want = f.midY - height * 0.5
                if f.midY > 130, f.midY < height - 150 { return CGPoint(x: f.midX, y: f.midY) }
                mark("scroll to the exercise")
                let half = max(-110, min(110, want / 2))
                point(6, height * 0.5 + half).press(forDuration: 0.02, thenDragTo: point(6, height * 0.5 - half), withVelocity: 300, thenHoldForDuration: 0.2)
                pause(1)
            }
            return nil
        }
        let up = cards
        func swipe(_ way: String, _ name: String, _ go: (CGPoint) -> Void) {
            guard let at = spot(row) else { return broken("the logged exercise is out of reach", "thumb notes") }
            mark("drag notes \(way)")
            go(at); pause(1)
            let card = cards > up, writes = app.textViews.count + app.textFields.count > 0
            log("THUMB notes swipe \(way) at \(Int(at.x)),\(Int(at.y)) \(card ? (writes ? "opened a note" : "asked to delete") : "did NOT open")")
            shot("notes \(way)")
            if !card || writes != (name == "note") { broken("notes swipe \(way) does not open the \(name) card", "thumb notes") }
            if card { closeCard("\(name) card") }
            if !row.exists { broken("the row is gone after closing the \(name) card", "thumb notes") }
        }
        swipe("short", "note") { across(from: CGPoint(x: $0.x + 60, y: $0.y), by: -130) }
        swipe("short arc", "note") { across(from: CGPoint(x: $0.x + 60, y: $0.y), by: -130, arc: 12) }
        let far = app.frame.width * 0.76
        swipe("long", "delete") { across(from: CGPoint(x: self.app.frame.width * 0.9, y: $0.y), by: -far, seconds: 0.45) }
        // A tap goes to that exercise.
        if let other = (0..<rows.count).map({ rows.element(boundBy: $0) }).first(where: { $0.identifier != row.identifier }).map({ app.buttons[$0.identifier] }), let to = spot(other) {
            mark("tap notes row"); point(to.x, to.y).tap(); pause(1.5)
            log("THUMB notes row tapped: \(other.isSelected)")
            if !other.isSelected { broken("a tap on an exercise in the workout's list does not go to it", "thumb notes tap") }
        }
        // Held, a row lifts and moves.
        func order() -> [String] { (0..<rows.count).map { rows.element(boundBy: $0) }.sorted { $0.frame.minY < $1.frame.minY }.map { $0.identifier + ($0.value as? String ?? "") } }
        if let at = spot(row) {
            let before = order(), room = row.frame.height + 14
            mark("drag hold notes row")
            point(at.x, at.y).press(forDuration: 0.7, thenDragTo: point(at.x, min(height - 90, at.y + room)), withVelocity: 200, thenHoldForDuration: 0.3)
            pause(1.5)
            let after = order()
            log("THUMB notes row held and moved: \(before != after)")
            shot("notes row moved")
            if before == after { broken("holding a row of the workout's list does not move it", "thumb notes hold") }
        }
    }

    /// An exercise's chart and the period slider under it: both follow a finger, and a scroll can start on either.
    private func thumbsOnChart() {
        tab("progress")
        guard open("exercise chart", ["Bench", "Squats", "RDLs"], scroll: true) else { return }
        let chart = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS ' sessions, '")).firstMatch
        let period = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Period'")).firstMatch
        guard chart.waitForExistence(timeout: 5), period.waitForExistence(timeout: 3) else {
            dump("exercise chart")
            return broken("no chart", "thumb chart")
        }
        shot("chart")
        for (name, thing) in [("chart", chart), ("period slider", period)] {
            let chosen = period.value as? String ?? ""
            scrolls(name, tab: nil, spot: { down in
                let height = self.app.frame.height
                func on() -> Bool { thing.exists && thing.frame.midY > 120 && thing.frame.midY < height - 60 }
                // A scroll up starts on it. On the way back it may be off the screen: the middle does.
                if !down, !on() { self.app.swipeDown(velocity: .fast); pause(1) }
                if on() { return CGPoint(x: thing.frame.midX, y: thing.frame.midY) }
                return down ? CGPoint(x: self.app.frame.midX, y: height * 0.4) : nil
            }, place: { thing.frame.minY }, opened: { 0 })
            let now = period.value as? String ?? ""
            if now != chosen { broken("scrolling from the \(name) changed the period \(chosen) to \(now)", "thumb \(name)") }
        }
        // Across, both still follow the finger. A tap and a rested finger work too, and two fingers zoom.
        app.swipeDown(velocity: .fast); pause(1)
        let c = chart.frame
        mark("drag chart dot")
        across(from: CGPoint(x: c.midX + 60, y: c.midY), by: -120, arc: 12)
        shot("chart point left")
        mark("tap chart point")
        point(c.minX + c.width * 0.7, c.midY).tap(); pause(1)
        shot("chart point tapped")
        let zoomOut = app.buttons["Zoom out"]
        mark("morph chart hold zoom")
        point(c.midX, c.midY).press(forDuration: 2.4); pause(1)
        if zoomOut.exists { zoomOut.tap(); pause(1) } else { broken("holding the chart does not zoom in", "thumb chart hold") }
        mark("scroll chart pinch")
        chart.pinch(withScale: 2.5, velocity: 2); pause(1)
        if zoomOut.exists { zoomOut.tap(); pause(1) } else { broken("a pinch does not zoom in", "thumb chart pinch") }
        let chosen = period.value as? String ?? "", p = period.frame
        mark("drag period slider")
        across(from: CGPoint(x: p.minX + p.width * 0.75, y: p.minY + 34), by: -p.width * 0.45, seconds: 0.5)
        let slid = period.value as? String ?? ""
        point(p.maxX - 18, p.minY + 34).tap(); pause(1)
        let tapped = period.value as? String ?? ""
        log("THUMB period \(chosen), slid \(slid), tapped \(tapped)")
        if slid == chosen || tapped == slid { broken("the period slider", "thumb period slider") }
        shot("chart period")
        closeCard("exercise chart")
        recover("chart")
    }

    /// The sliders of the cardio card: they follow a finger across, jump to a tap, and leave one going up or down alone.
    private func thumbsOnCardio() {
        tab("today")
        guard open("cardio list", ["Log cardio"], scroll: true), open("morph cardio form", ["Indoor Walk", "Indoor Cycling"]) else { return }
        let tile = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Incline'")).firstMatch
        dump("cardio form")
        guard tile.waitForExistence(timeout: 3), tile.exists else { return broken("no slider", "thumb cardio") }
        func value() -> String { tile.value as? String ?? "" }
        let track = CGPoint(x: tile.frame.midX, y: tile.frame.maxY - 24)
        let first = value()
        mark("drag cardio slider")
        across(from: track, by: 90)
        let slid = value()
        across(from: CGPoint(x: track.x, y: track.y), by: 8, drop: -120)
        let up = value()
        // The drag up may have scrolled the card: where the slider is now.
        point(tile.frame.minX + 60, tile.frame.maxY - 24).tap(); pause(1)
        let tapped = value()
        log("THUMB cardio slider \(first), slid \(slid), up \(up), tapped \(tapped)")
        if slid == first || up != slid || tapped == up { broken("the cardio slider", "thumb cardio slider") }
        shot("cardio slider")
        closeCard("cardio form")
        recover("cardio")
    }

    private var picked: String {
        let days = app.buttons.matching(NSPredicate(format: "selected == true AND NOT (identifier BEGINSWITH 'tab.')"))
        return days.count > 0 ? days.element(boundBy: 0).label : ""
    }

    private func thumbsOnHistory() {
        tab("history")
        // Until build 26 a scroll could fold the month to a week, where the arrow has another name.
        let arrow = app.buttons.matching(NSPredicate(format: "label IN {'Previous month', 'Previous week'}")).firstMatch
        let folded = app.buttons["Previous week"]
        guard arrow.waitForExistence(timeout: 5) else { return broken("no calendar", "thumb history") }
        let top = arrow.frame.maxY, mid = app.frame.midX
        let heading = app.staticTexts["History"].firstMatch
        let title = heading.exists && heading.frame.midY < top ? heading.frame.midY : 58
        shot("history")
        // Pulled down until it bounces, let go, left alone until it stands: then the days must still scroll. Every way
        // down below ends in the same bounce, so each path starts from one.
        let land = CGPoint(x: mid + 10, y: top + 205)
        func scrollsNow(_ name: String, _ path: ThumbPath) {
            let from = arrow.frame.minY, day = picked
            mark("scroll \(name)")
            thumb(path, from: land, down: false, mirrored: false)
            pause(1.6)
            let moved = arrow.frame.minY - from
            if folded.exists {
                broken("\(name): a scroll from the calendar folds the month away", "thumb \(name)")
                trace((0...12).map { CGPoint(x: mid, y: top + 40 + CGFloat($0) * 12) }, seconds: 0.1)
                pause(1.2)
                log("THUMB month back: \(!folded.exists)")
            }
            log("THUMB \(name) \(path.name) moved \(Int(moved)) day \(day == picked ? "same" : "changed to " + picked)")
            if moved > -40 { broken("\(name): a scroll from the calendar does nothing", "thumb \(name)") }
            app.buttons["tab.history"].tap(); pause(1.2)
        }
        // Henry's own steps on a fresh start, several times in a row, then the same scrolls with no bounce before them.
        for round in 1...2 {
            for path in ThumbPath.all {
                mark("scroll history bounce")
                // From the title, not the calendar: until build 26 the calendar took the finger and the page never bounced.
                trace((0...36).map { CGPoint(x: mid + CGFloat($0) * 0.6, y: title + CGFloat($0) * 7) }, seconds: 0.3)
                pause(2.5)
                scrollsNow("after bounce \(round)", path)
            }
        }
        tab("progress"); tab("history")
        for path in ThumbPath.all { scrollsNow("no bounce", path) }
        scrolls("days", tab: "history", settle: 2.2, spot: { down in CGPoint(x: mid + 10, y: down ? top - 20 : top + 205) },
                place: { arrow.frame.minY }, opened: { 0 })
        // Straight away across them: nothing is picked. Held first, the finger slides over the days.
        let before = picked
        let spot = CGPoint(x: app.frame.width * 0.2, y: arrow.frame.maxY + 130)
        across(from: spot, by: app.frame.width * 0.5, drop: 14, seconds: 0.2)
        if !app.buttons["tab.history"].isSelected {
            // It turned the page, as a quick sideways swipe may. Back, or everything below would touch another tab.
            log("THUMB quick sideways drag turned the page"); tab("history")
        } else if picked != before { broken("a quick sideways drag picked a day", "thumb days quick") }
        mark("drag across days")
        let held = Array(repeating: spot, count: 50)
        trace(held + (1...60).map { CGPoint(x: spot.x + self.app.frame.width * 0.5 * CGFloat($0) / 60, y: spot.y + 4) }, seconds: 0.9)
        pause(1.2)
        shot("days held and slid")
        log("THUMB across days: \(before) -> \(picked)")
        if picked == before || picked.isEmpty { broken("holding and sliding across the days picks none", "thumb days") }
        // A tap picks a day, and the arrows turn the month.
        let slid = picked
        point(spot.x, spot.y).tap(); pause(1)
        if picked == slid { broken("a tap on a day does not pick it", "thumb tap day") }
        tapMarked("morph previous month", arrow)
        tapMarked("morph next month", app.buttons["Next month"])
        shot("back on this month")
        // A quick swipe that slants still turns the page.
        mark("swipe_tab history to progress")
        across(from: CGPoint(x: app.frame.width * 0.8, y: app.frame.height * 0.8), by: -app.frame.width * 0.55, drop: 60, seconds: 0.12)
        if !app.buttons["tab.progress"].isSelected { broken("a slanted flick did not change the tab", "thumb tab") }
    }

    private func thumbsOnPlan(swipesOnly: Bool = false) {
        tab("history")
        for _ in 0..<3 { app.swipeDown(velocity: .fast) }
        pause(1)
        let upcoming = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Suggested' OR label CONTAINS[c] 'Planned'"))
        guard upcoming.count > 0 else { return broken("no upcoming day", "thumb plan") }
        tapMarked("morph upcoming day", upcoming.element(boundBy: 0))
        guard open("plan card opens", ["Plan day", "Edit plan"]) else { return }
        shot("plan card")
        let handles = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Move '"))
        let height = app.frame.height, x = app.frame.width * 0.55
        let removes = app.buttons.matching(NSPredicate(format: "label == 'Remove exercise'"))
        // On a small screen the open exercise leaves no closed one in reach: it closes first.
        func closeOpenRow() {
            let open = app.buttons.matching(NSPredicate(format: "value == 'Expanded'")).firstMatch
            if open.exists, open.isHittable { mark("morph plan row closes"); open.tap(); pause(1) }
        }
        if swipesOnly {
            if height < 700 { closeOpenRow() }
            let rows = app.buttons.matching(NSPredicate(format: "value == 'Collapsed'"))
            let count = rows.count
            var first: String?
            func reachable() -> [XCUIElement] { (0..<rows.count).map { rows.element(boundBy: $0) }.filter { $0.isHittable && $0.frame.maxY < height - 80 } }
            func middle(_ e: XCUIElement) -> CGPoint { CGPoint(x: e.frame.midX, y: e.frame.midY) }
            let trash = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Delete '"))
            swipes("plan", row: { reachable().first.map { first = $0.label; return middle($0) } }, other: { reachable().dropFirst().first.map(middle) },
                   opened: { removes.count }, held: { trash.count > 0 }, unheld: { self.point(self.app.frame.midX, 100).tap(); self.pause(1) }, tapped: {
                rows.count != count || first.map { name in !rows.matching(NSPredicate(format: "label == %@", name)).firstMatch.exists } ?? false
            })
            closeCard("plan card")
            return recover("plan")
        }
        scrolls("plan", tab: nil, spot: { CGPoint(x: x, y: height * ($0 ? 0.4 : 0.66)) },
                place: { handles.element(boundBy: 0).frame.minY }, opened: { removes.count })
        // Straight across still opens a row, and back closes it.
        if height < 700 { closeOpenRow() }
        let closed = app.buttons.matching(NSPredicate(format: "value == 'Collapsed'"))
        if let row = (0..<closed.count).map({ closed.element(boundBy: $0) }).first(where: { $0.isHittable && $0.frame.maxY < height - 130 }) {
            let had = removes.count, from = CGPoint(x: row.frame.midX, y: row.frame.midY)
            mark("drag plan row open")
            across(from: from, by: -130)
            shot("plan row swiped")
            if removes.count <= had { broken("a swipe across a plan row shows no Delete", "thumb plan swipe") }
            across(from: CGPoint(x: from.x - 90, y: from.y), by: 130)
            if removes.count > had { broken("a swipe back leaves Delete showing", "thumb plan swipe back") }
            mark("drag plan row open in an arc")
            across(from: from, by: -130, arc: 12)
            log("THUMB plan row in an arc: \(removes.count > had)")
            if removes.count <= had { broken("a thumb's swipe across a plan row shows no Delete", "thumb plan arc") }
            across(from: CGPoint(x: from.x - 90, y: from.y), by: 130)
        } else { broken("no closed exercise in reach on the plan", "thumb plan swipe") }
        closeCard("plan card")
        recover("plan")
        guard open("plan card opens again", ["Plan day", "Edit plan"]) else { return }
        closeCard("plan card again")
        recover("plan")
    }

    private func thumbsOnWarmups(swipesOnly: Bool = false) {
        guard toWorkout() else { return }
        let rows = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Warm-up, '"))
        if rows.count == 0 { guard open("fill ramp", ["Fill warm-up ramp"], scroll: true) else { return } }
        shot("ramp")
        let height = app.frame.height
        func inReach(from top: CGFloat = 130) -> [CGPoint] {
            let mids = (0..<rows.count).map { rows.element(boundBy: $0).frame }.filter { $0.height > 0 }
                .map { CGPoint(x: $0.midX, y: $0.midY) }
            log("warm-ups at \(mids.map { Int($0.y) })")
            // Each row is listed twice, at the same place.
            let each = mids.enumerated().filter { i, mid in !mids[..<i].contains { abs($0.y - mid.y) < 10 } }.map(\.element)
            return each.filter { $0.y > top && $0.y < height - 130 }.sorted { abs($0.y - height * 0.55) < abs($1.y - height * 0.55) }
        }
        /// The nearest to the middle; `bring`: the page scrolls until there is one.
        func seen(bring: Bool = true) -> CGPoint? {
            for _ in 0..<4 {
                if let at = inReach().first { return at }
                guard bring, rows.count > 0 else { return nil }
                mark("scroll to the warm-ups")
                if rows.element(boundBy: 0).frame.midY < height / 2 { app.swipeDown(velocity: .slow) } else { app.swipeUp(velocity: .slow) }
                pause(1)
            }
            return inReach().first
        }
        let deletes = app.buttons.matching(NSPredicate(format: "label == 'Delete warm-up'"))
        if swipesOnly { return swipes("warm-ups", row: { seen() }, other: { inReach().first.flatMap { first in inReach(from: 90).first { abs($0.y - first.y) > 10 } } }, opened: { deletes.count }, held: { self.cards > 0 },
                                         unheld: { self.closeCard("warm-up options") }, tapped: {
            self.app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] 'Cancel edit'")).firstMatch.exists
        }) }
        scrolls("warm-ups", tab: "workout", spot: { down in
            // A row to land on may have scrolled out: any place in the middle does for the way back.
            seen(bring: !down) ?? (down ? CGPoint(x: self.app.frame.midX, y: height * 0.4) : nil)
        }, place: { rows.element(boundBy: 0).frame.minY }, opened: { deletes.count })
        shot("ramp after")
        if let at = seen() {
            mark("drag warm-up open")
            let had = deletes.count
            across(from: at, by: -130)
            shot("warm-up swiped")
            log("THUMB warm-up swiped: \(deletes.count > had)")
            if deletes.count <= had { return broken("a swipe across a warm-up shows no Delete", "thumb warm-up swipe") }
            across(from: CGPoint(x: at.x - 90, y: at.y), by: 130)
            mark("drag warm-up open in an arc")
            across(from: at, by: -130, arc: 12)
            log("THUMB warm-up in an arc: \(deletes.count > had)")
            if deletes.count <= had { broken("a thumb's swipe across a warm-up shows no Delete", "thumb warm-up arc") }
            across(from: CGPoint(x: at.x - 90, y: at.y), by: 130)
        }
    }
}
