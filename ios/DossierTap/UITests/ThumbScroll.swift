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
        if runs("warm-ups") { thumbsOnWarmups() }
        // Only when asked for: the rows of the two above, swiped in every way without the scrolls.
        if part.contains("swipes") { thumbsOnPlan(swipesOnly: true); thumbsOnWarmups(swipesOnly: true) }
    }

    /// The same row swiped open and closed again: untouched, right after a flick up and one back down, in an arc, and
    /// by XCTest's own finger.
    private func swipes(_ page: String, row: () -> CGPoint?, opened: () -> Int) {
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
        if swipesOnly {
            let rows = app.buttons.matching(NSPredicate(format: "value == 'Collapsed'"))
            swipes("plan", row: {
                (0..<rows.count).map { rows.element(boundBy: $0) }.first { $0.isHittable && $0.frame.maxY < height - 130 }
                    .map { CGPoint(x: $0.frame.midX, y: $0.frame.midY) }
            }, opened: { removes.count })
            closeCard("plan card")
            return recover("plan")
        }
        scrolls("plan", tab: nil, spot: { CGPoint(x: x, y: height * ($0 ? 0.4 : 0.66)) },
                place: { handles.element(boundBy: 0).frame.minY }, opened: { removes.count })
        // Straight across still opens a row, and back closes it.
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
        }
        closeCard("plan card")
        recover("plan")
        guard open("plan card opens again", ["Plan day", "Edit plan"]) else { return }
        closeCard("plan card again")
        recover("plan")
    }

    private func thumbsOnWarmups(swipesOnly: Bool = false) {
        tab("today")
        for _ in 0..<2 { app.swipeDown(velocity: .fast) }
        guard open("start workout", ["Start ", "Continue workout"], scroll: true) else { return }
        guard open("fill ramp", ["Fill warm-up ramp"], scroll: true) else { return }
        shot("ramp")
        let rows = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Warm-up, '"))
        let height = app.frame.height
        func seen() -> CGPoint? {
            let mids = (0..<rows.count).map { rows.element(boundBy: $0).frame }.filter { $0.height > 0 }
                .map { CGPoint(x: $0.midX, y: $0.midY) }
            log("warm-ups at \(mids.map { Int($0.y) })")
            return mids.filter { $0.y > 130 && $0.y < height - 130 }.min { abs($0.y - height * 0.55) < abs($1.y - height * 0.55) }
        }
        for _ in 0..<3 where seen() == nil { app.swipeUp(velocity: .slow); pause(0.8) }
        let deletes = app.buttons.matching(NSPredicate(format: "label == 'Delete warm-up'"))
        if swipesOnly { return swipes("warm-ups", row: seen, opened: { deletes.count }) }
        scrolls("warm-ups", tab: "workout", spot: { down in
            // A row to land on may have scrolled out: any place in the middle does for the way back.
            seen() ?? (down ? CGPoint(x: self.app.frame.midX, y: height * 0.4) : nil)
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
