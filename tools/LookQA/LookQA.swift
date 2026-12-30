import XCTest

/// Pictures of every screen for a person to look at (tools/LookQA/run-ci.sh), in whatever look, text size and iPhone
/// the simulator is set to. Not a pass/fail check. After each picture it prints the texts that lie over each other or
/// stick out of the screen, as hints of where to look.
final class LookQA: XCTestCase {
    private let app = XCUIApplication()
    private var n = 0
    private var env: [String: String] { ProcessInfo.processInfo.environment }
    private var prefix: String { env["LOOK_PREFIX"] ?? "look" }
    private var folder: String { env["LOOK_SHOTS"] ?? "/tmp/lookqa/shots" }

    override func setUp() { continueAfterFailure = true }

    private func shot(_ name: String) {
        let file = "\(prefix)-\(String(format: "%02d", n))-\(name)"
        n += 1
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(folder)/\(file).png"))
        if !quick { hints(file) }
    }
    /// No hints: reading the whole screen again takes a slow Mac longer than a rest lasts.
    private var quick = false

    private func hints(_ file: String) {
        guard let tree = try? app.snapshot() else { print("QA \(file) no snapshot"); return }
        let screen = tree.frame
        var texts: [(String, CGRect)] = []
        func walk(_ e: XCUIElementSnapshot) {
            if e.elementType == .staticText, !e.label.isEmpty, !e.frame.isEmpty, e.frame.intersects(screen) {
                texts.append((e.label, e.frame))
            }
            e.children.forEach(walk)
        }
        walk(tree)
        for (label, f) in texts where f.minX < -1 || f.maxX > screen.maxX + 1 {
            print("QA HINT \(file) outside \"\(label.prefix(50))\" \(f)")
        }
        for i in texts.indices {
            for j in texts.indices where j > i && texts[i].0 != texts[j].0 {
                let both = texts[i].1.intersection(texts[j].1)
                guard !both.isNull else { continue }
                let small = min(texts[i].1.width * texts[i].1.height, texts[j].1.width * texts[j].1.height)
                if both.width * both.height > small * 0.25 {
                    print("QA HINT \(file) overlap \"\(texts[i].0.prefix(40))\" \(texts[i].1) with \"\(texts[j].0.prefix(40))\" \(texts[j].1)")
                }
            }
        }
    }

    @discardableResult
    private func tap(_ labels: [String], wait: Double = 2) -> Bool {
        for label in labels {
            let all = app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@ OR identifier == %@", label, label))
            guard all.firstMatch.waitForExistence(timeout: wait) else { continue }
            // One button first: reading every one on the page takes a slow Mac minutes.
            let one = all.firstMatch
            if one.isHittable, one.frame.height < app.frame.height * 0.8 { one.tap(); usleep(1_300_000); return true }
            // Not the dimming layer behind a card, which is a whole-screen "Close".
            if let b = all.allElementsBoundByIndex.first(where: { $0.isHittable && $0.frame.height < app.frame.height * 0.8 }) {
                b.tap(); usleep(1_300_000); return true
            }
        }
        print("QA \(prefix) none of \(labels)")
        return false
    }

    /// Scrolls until one of `labels` can be tapped clear of the tab bar.
    @discardableResult
    private func reach(_ labels: [String], swipes: Int = 8) -> Bool {
        for _ in 0..<swipes {
            for label in labels {
                let all = app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@", label))
                let one = all.firstMatch
                guard one.exists else { continue }
                if one.isHittable, one.frame.midY > 70, one.frame.midY < app.frame.height - 100 {
                    one.tap(); usleep(1_300_000); return true
                }
                if let b = all.allElementsBoundByIndex.first(where: {
                    $0.isHittable && $0.frame.midY > 70 && $0.frame.midY < app.frame.height - 100 }) {
                    b.tap(); usleep(1_300_000); return true
                }
            }
            scroll(up: true)
        }
        print("QA \(prefix) did not reach \(labels)")
        return false
    }

    private func scroll(up: Bool, fast: Bool = false) {
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: up ? 0.78 : 0.3))
        let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: up ? 0.35 : 0.85))
        from.press(forDuration: 0.02, thenDragTo: to, withVelocity: fast ? .fast : .default, thenHoldForDuration: fast ? 0 : 0.1)
        usleep(600_000)
    }

    /// The page part way down (content under the top bar) and further on, then back at its top.
    private func scrolled(_ name: String, pages: Int = 2) {
        for i in 1...pages { scroll(up: true); shot("\(name)-down\(i)") }
        for _ in 0..<(pages + 1) { scroll(up: false, fast: true) }
    }

    private func tab(_ id: String) {
        var t = app.buttons["tab.\(id)"]
        // The Workout tab is added when a workout starts and may come without its identifier.
        if id == "workout", !t.exists {
            let named = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Workout'")).allElementsBoundByIndex
            guard let bar = named.first(where: { $0.frame.minY > app.frame.height * 0.8 && $0.frame.height < 100 }) else {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.335, dy: 0))
                    .withOffset(CGVector(dx: 0, dy: app.buttons["tab.today"].frame.midY)).tap()
                usleep(1_500_000); return
            }
            t = bar
        }
        if t.waitForExistence(timeout: 5) { t.tap(); usleep(1_500_000) } else { print("QA \(prefix) no tab \(id)") }
    }

    private func close() {
        for label in ["Close", "Cancel", "Done", "Discard"] {
            let all = app.buttons.matching(NSPredicate(format: "label ==[c] %@", label))
            if let b = all.allElementsBoundByIndex.first(where: { $0.isHittable && $0.frame.height < app.frame.height * 0.8 }) {
                b.tap(); usleep(1_300_000)
                if app.buttons["tab.today"].isHittable { return }
            }
        }
        if !app.buttons["tab.today"].isHittable {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)).tap(); usleep(1_300_000)
        }
        // The timer has no button and reaches the status bar: drag it shut by its grabber.
        if !app.buttons["tab.today"].isHittable {
            app.buttons["Dismiss"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)))
            usleep(1_300_000)
        }
    }

    private func back() {
        let b = app.navigationBars.buttons.firstMatch
        if b.exists, b.isHittable { b.tap() } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)))
        }
        usleep(1_300_000)
    }

    private func start() {
        app.launch()
        _ = app.buttons["tab.today"].waitForExistence(timeout: 120)
        sleep(3)
        let alert = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons["Allow"]
        if alert.exists { alert.tap(); sleep(1) }
    }

    /// Today, History, Progress and Settings with the cards they open.
    /// Log set stands clear of the tab bar on a page that is not scrolled, at every standard text size.
    private func logSetClear(_ file: String) {
        let log = app.buttons["Log set"].firstMatch, bar = app.tabBars.firstMatch
        guard log.exists, bar.exists else { return }
        XCTAssertLessThanOrEqual(log.frame.maxY, bar.frame.minY, "\(prefix) \(file): Log set reaches in under the tab bar")
    }

    func testRound6() {
        quick = true
        start()
        // History: the last workout's notes, then the months.
        tab("history")
        // The log ends yesterday. By its date: reading all 42 days took minutes.
        let last = Calendar.current.date(byAdding: .day, value: -1, to: Date())!.formatted(.dateTime.month(.wide).day())
        let day = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", last + ",")).firstMatch
        if day.exists { day.tap(); sleep(1) } else { print("QA \(prefix) no day \(last)") }
        shot("history"); scroll(up: true); shot("history-notes"); scroll(up: true); shot("history-notes2")
        for _ in 0..<3 { scroll(up: false, fast: true) }
        let title = app.buttons["history.month"].firstMatch
        if title.exists { title.tap(); sleep(1); shot("months"); _ = tap(["Previous year"]); shot("months-before"); _ = tap(["Previous year"])
            _ = tap(["Mar "]); sleep(1); shot("months-picked"); title.tap(); sleep(1); title.tap(); sleep(1) }
        // The chart without weight.
        tab("progress")
        _ = tap(["Search"]); let find = app.textFields.firstMatch
        if find.waitForExistence(timeout: 3) { if !app.keyboards.firstMatch.exists { find.tap() }; enter("Pull Ups\n"); sleep(1) }
        if tap(["Pull Ups"]) || reach(["Pull Ups"], swipes: 12) {
            sleep(1); shot("reps")
            let a = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.42)), b = app.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.42))
            a.press(forDuration: 0.05, thenDragTo: b, withVelocity: .slow, thenHoldForDuration: 0.1); sleep(1); shot("reps-point")
            let year = app.staticTexts["1Y"].firstMatch; if year.exists { year.tap() }; sleep(1); shot("reps-period"); scroll(up: true); shot("reps-down")
            back()
        }
    }

    /// Settings: colors and the log.
    func testRound6Settings() {
        quick = true
        start()
        tab("settings")
        if reach(["Workout colors"], swipes: 10) {
            _ = tap(["Color"]); sleep(1); shot("colors")
            _ = tap(["Jewel"]); shot("colors-jewel"); _ = tap(["Legs"]); shot("colors-legs"); _ = tap(["Color 5"]); shot("colors-picked")
            scroll(up: true); _ = tap(["Upper Body Pull"]); shot("colors-down"); _ = tap(["Color 6"]); shot("colors-down2"); scroll(up: false); _ = tap(["Classic"]); back()
        }
        tab("settings"); for _ in 0..<5 { scroll(up: false, fast: true) }
        if reach(["Your log"], swipes: 12), reach(["View log"], swipes: 4) {
            sleep(1); shot("log"); scroll(up: true); shot("log-down"); for _ in 0..<4 { scroll(up: true, fast: true) }; shot("log-far")
            for _ in 0..<6 { scroll(up: false, fast: true) }
            _ = tap(["The file as it is"]); sleep(2); shot("log-file"); back(); shot("log-back"); back()
        }
    }

    /// The workout: last time's note, then cardio.
    func testRound6Workout() {
        quick = true
        start()
        let mid = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        tab("today")
        guard tap(["Start ", "Continue workout", "Back to workout", "Train anyway"]) else { shot("no-start"); return }
        shot("note-1"); logSetClear("note-1")
        for i in 2...3 { if !tap(["Skip exercise"]) { _ = tap(["Next"]) }; sleep(1); shot("note-\(i)"); logSetClear("note-\(i)")
            if tap(["Last time’s note"], wait: 1) { shot("note-\(i)-open"); _ = tap(["Last time’s note"]); shot("note-\(i)-shut") } }
        for _ in 0..<2 { let name = app.descendants(matching: .any)["workout.exercise"].firstMatch; if name.exists { name.swipeRight(); sleep(1) } }
        shot("note-again"); _ = tap(["Log set"])
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons["Allow"]
        if allow.waitForExistence(timeout: 3) { allow.tap(); sleep(1) }
        shot("note-logged"); scroll(up: true); shot("note-logged-down")
        for name in ["Indoor Walk", "Outdoor Jog"] {
            for _ in 0..<3 { scroll(up: false, fast: true) }
            guard reach(["Add exercise"], swipes: 6) else { continue }
            let field = app.textFields.firstMatch
            if field.waitForExistence(timeout: 3) { field.tap(); enter(name); sleep(1) }
            guard tap([name]) else { shot("no-\(name)"); close(); continue }
            sleep(1); shot(name); for _ in 0..<4 { _ = tap(["More"], wait: 1) }; shot("\(name)-moved"); scroll(up: true); shot("\(name)-down")
            for _ in 0..<2 { scroll(up: false, fast: true) }
            _ = tap(["Log"]); shot("\(name)-logged")
        }
        tab("today")
        if reach(["Log cardio"], swipes: 4) { _ = tap(["Outdoor Jog", "Indoor Walk"]); sleep(1); shot("cardio-card"); mid.press(forDuration: 0.05, thenDragTo: mid.withOffset(CGVector(dx: 60, dy: 0))); sleep(1); shot("cardio-card-slid"); close() }
    }

    /// Types once something has the keyboard: a slow Mac hands it over seconds after the tap.
    private func enter(_ text: String) {
        let field = app.descendants(matching: .any).matching(NSPredicate(format: "hasKeyboardFocus == true")).firstMatch
        let from = Date()
        guard field.waitForExistence(timeout: 40) else { print("QA NO FOCUS \(prefix) for \(text.prefix(12))"); shot("no-focus"); return }
        if Date().timeIntervalSince(from) > 3 { print("QA LATE FOCUS \(prefix) \(Date().timeIntervalSince(from))") }
        field.typeText(text)
    }

    /// Whether History opens at once and its search glass answers, second by second.
    func testHistoryProbe() {
        start()
        let from = Date()
        func at(_ what: String) {
            let close = app.buttons["Close search"].firstMatch
            print("QA PROBE \(what) \(String(format: "%.1f", Date().timeIntervalSince(from))) open \(close.exists && close.isHittable) keyboard \(app.keyboards.firstMatch.exists)")
        }
        at("start"); app.buttons["tab.history"].tap(); at("history tapped")
        let glass = app.buttons["history.search"].firstMatch
        /// Where a finger would touch it: `tap()` scrolls the page first when it takes the glass for covered.
        func touchGlass() {
            let f = glass.frame; print("QA GLASS \(f) hittable \(glass.isHittable)")
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: f.midX, dy: f.midY)).tap()
        }
        _ = glass.waitForExistence(timeout: 120); at("glass there"); shot("history")
        print("QA PROBE glass \(glass.frame) hittable \(glass.isHittable) of \(app.buttons.matching(identifier: "history.search").count)")
        touchGlass(); at("glass tapped"); shot("tapped")
        for i in 1...5 { sleep(4); at("after \(i)") }
        shot("after")
        if !app.buttons["Close search"].firstMatch.isHittable {
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: app.frame.width - 32, dy: glass.frame.midY)).tap()
            for i in 1...5 { sleep(4); at("again \(i)") }
            shot("again")
        }
        enter("curl"); at("typed"); shot("typed")
        func again(_ what: String) { touchGlass(); sleep(2); at(what); shot(what); _ = tap(["Close search"]); at(what + " X"); shot(what + "-x") }
        let found = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'curl' AND label CONTAINS 'workouts'"))
        if found.count > 0 { found.element(boundBy: 0).tap(); sleep(2); at("picked"); shot("picked") }
        again("second-scrolled")
        for _ in 0..<3 { scroll(up: false, fast: true) }
        again("third-top"); again("fourth-top")
    }

    func testRound7() {
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        start()
        tab("progress"); shot("progress")
        for group in ["Legs", "Arms", "Biceps", "Back"] { if tap([group], wait: 1) { shot("group-\(group)") } }
        _ = tap(["Arms"], wait: 1)
        let older = ["3 older", "2 older", "4 older", "5 older"]
        if reach(older, swipes: 4) { shot("older-open"); scroll(up: true); shot("older-open-down"); scroll(up: false); _ = tap(older); shot("older-closed") }
        else { shot("older-missing") }
        for _ in 0..<5 { scroll(up: false, fast: true) }
        let find = app.textFields.firstMatch
        if find.exists { find.tap(); sleep(1); enter("leg curl"); sleep(1); app.keyboards.buttons["search"].firstMatch.tap(); sleep(1) }
        if tap(["Leg curls"]) {
            sleep(1); shot("max-chart")
            let strip = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Time shown'")).firstMatch
            for period in ["1Y", "All", "3M"] {
                let pill = app.buttons[period].firstMatch
                if pill.exists { pill.tap(); sleep(1) }
                print("QA period \(period) \(strip.exists ? "\(strip.value ?? "none")" : "no strip")")
                shot("max-chart-\(period)")
            }
            let mid = app.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.42))
            mid.press(forDuration: 0.5, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.42))); shot("max-chart-touched")
            scroll(up: true); shot("max-chart-down"); back()
        }

        tab("history"); shot("history")
        let glass = app.buttons["history.search"].firstMatch
        func words(_ text: String) { let f = app.textFields.firstMatch; if f.waitForExistence(timeout: 3) { enter(text); sleep(1) } }
        func field(_ name: String) { print("QA MOVE \(name)"); shot(name) }
        /// Where a finger would touch it: `tap()` scrolls the page first when it takes the glass for covered.
        func touchGlass() {
            let f = glass.frame; print("QA GLASS \(f) hittable \(glass.isHittable)")
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: f.midX, dy: f.midY)).tap()
        }
        touchGlass(); sleep(2); field("search-open")
        words("s"); field("search-s"); words("houlder"); field("search-shoulder")
        scroll(up: true); shot("search-shoulder-down"); scroll(up: false)
        let results = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'shoulder'"))
        if results.count > 1 { results.element(boundBy: 1).tap(); sleep(2); field("search-picked") }
        touchGlass(); sleep(2); field("search-again")
        _ = tap(["Close search"]); field("search-closed")
        for _ in 0..<3 { scroll(up: false, fast: true) }
        scroll(up: true); shot("history-down")
        touchGlass(); sleep(2); field("search-scrolled"); words("curl"); field("search-scrolled-curl")
        _ = tap(["Close search"]); field("search-scrolled-closed")
        for _ in 0..<3 { scroll(up: false, fast: true) }
        touchGlass(); sleep(2); words("zzz"); field("search-nothing"); _ = tap(["Close search"])
        touchGlass(); sleep(2)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap(); sleep(1); field("search-tapped-away")

        let days = app.buttons.matching(NSPredicate(format:
            "(label CONTAINS ', Push' OR label CONTAINS ', Upper' OR label CONTAINS ', Legs') AND NOT (label CONTAINS 'Planned') AND NOT (label CONTAINS 'Suggested')"))
        days.allElementsBoundByIndex.last(where: { $0.isHittable })?.tap(); sleep(1)
        if reach(["Edit workout"], swipes: 6) {
            sleep(1); shot("edit")
            if tap(["Set 1, "]) { shot("edit-card"); _ = tap(["Increase reps", "More reps", "One more rep", "Increase"]); _ = tap(["Save", "Done", "Save set"]); shot("edit-saved") }
            _ = tap(["Add set"]); shot("edit-added"); _ = tap(["Add set"]); shot("edit-added2")
            if tap(["Set 4, ", "Set 5, "]) { _ = tap(["Delete", "Delete set"]); _ = tap(["Delete"], wait: 1); shot("edit-deleted") }
            if tap(["Warm-up 1", "Set 2, "]) { shot("edit-warmup"); _ = tap(["Warm-up"]); shot("edit-switched"); _ = tap(["Done"]); shot("edit-switched-done") }
            scroll(up: true); shot("edit-down")
            _ = tap(["Close"]); _ = tap(["Discard changes"]); sleep(1); shot("edit-left")
        }
        for _ in 0..<4 { scroll(up: false, fast: true) }
        let free = app.buttons.matching(NSPredicate(format: "label MATCHES 'December (2|3)(,.*)?'"))
        free.allElementsBoundByIndex.first(where: { $0.isHittable })?.tap(); sleep(1)
        if tap(["Log workout"]) || reach(["Log workout"], swipes: 3) {
            sleep(1); _ = tap(["Push", "Legs", "Upper", "Pull"]); shot("missed-day"); scroll(up: true); shot("missed-day-down")
            _ = tap(["Add set"]); shot("missed-day-added"); close(); _ = tap(["Discard"], wait: 1)
        }

        tab("today")
        guard tap(["Start ", "Continue workout", "Back to workout", "Train anyway"]) else { shot("no-start"); return }
        shot("workout")
        func log(_ name: String) {
            if !app.buttons["Log set"].firstMatch.isHittable { scroll(up: false) }
            _ = tap(["Log set"], wait: 1)
            let allow = home.alerts.buttons["Allow"]
            if n < 60, allow.waitForExistence(timeout: 2) { allow.tap(); sleep(1) }
            shot(name)
        }
        _ = tap(["Increase reps"]); log("gain-1")
        _ = tap(["Increase reps"]); _ = tap(["Increase reps"]); log("gain-2")
        scroll(up: true); shot("gain-2-down"); scroll(up: false)
        _ = tap(["Undo last set"]); shot("gain-undone"); log("gain-2-again")
        _ = tap(["Decrease weight"]); log("no-gain")
        for _ in 0..<3 { if !tap(["Next: ", "Next"], wait: 1) { break }; _ = tap(["Increase weight"], wait: 1); log("next") ; log("next-2") }
        if tap(["Finish workout", "Finish"]) { sleep(4); shot("summary"); scroll(up: true); shot("summary-down"); close() }

        // The control, from the gallery in Control Center.
        XCUIDevice.shared.press(.home); sleep(1)
        let top = home.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.0))
        top.press(forDuration: 0.05, thenDragTo: home.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.6))); sleep(2); shot("cc")
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.93)).press(forDuration: 1.5); sleep(1); shot("cc-edit")
        let add = home.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'add a control'")).firstMatch
        if add.waitForExistence(timeout: 3) {
            add.tap(); sleep(3); shot("cc-gallery")
            let box = home.searchFields.firstMatch
            if box.exists { box.tap(); box.typeText("Log set"); sleep(3); shot("cc-found") }
        } else { print("QA no add control: \(home.buttons.allElementsBoundByIndex.prefix(40).map(\.label))") }
    }

    func testRound8() {
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        func note(_ name: String) { print("QA MOVE \(name)"); shot(name) }
        func icon(_ name: String) {
            XCUIDevice.shared.press(.home); sleep(2)
            let icon = home.icons["Dossier"].firstMatch
            if !icon.isHittable { home.swipeLeft(); sleep(1) }
            guard icon.waitForExistence(timeout: 5) else { print("QA no icon"); return }
            icon.press(forDuration: 1.3); sleep(1); shot(name)
            print("QA MENU \(name) \(home.buttons.allElementsBoundByIndex.prefix(30).map(\.label).filter { !$0.isEmpty })")
        }
        start()
        tab("progress"); shot("goals"); scroll(up: true); shot("goals-down"); for _ in 0..<2 { scroll(up: false, fast: true) }
        let goals = app.buttons.matching(identifier: "progress.goal")
        print("QA goals \(goals.allElementsBoundByIndex.map(\.label))")
        if goals.firstMatch.exists { goals.firstMatch.tap(); sleep(2); note("goal-opened") }
        scroll(up: true); shot("orange-note")
        for _ in 0..<2 { scroll(up: false, fast: true) }
        if tap(["kg"]) { note("kg"); scroll(up: true); shot("cards-kg"); for _ in 0..<2 { scroll(up: false, fast: true) }; _ = tap(["lb"]) }
        if tap(["Places", "Place", "Gym"]) { shot("places"); _ = tap(["Home"]); note("place-home"); scroll(up: true); shot("cards-places") }
        tab("progress"); back(); tab("today")
        app.terminate(); icon("icon-before")
        let begin = home.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Start '")).firstMatch
        if begin.exists { begin.tap(); sleep(6); note("icon-start") }
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97)).tap(); sleep(1)
        app.activate(); sleep(2)

        guard app.buttons["Log set"].firstMatch.exists || tap(["Start ", "Continue workout", "Back to workout", "Train anyway"]) else { shot("no-start"); return }
        shot("workout")
        print("QA buttons \(app.buttons.allElementsBoundByIndex.prefix(60).map(\.label))")
        func weights(_ name: String) {
            sleep(1); note("\(name)-card")
            let pills = app.buttons.matching(NSPredicate(format: "label MATCHES '^[0-9.]+$' AND NOT (identifier BEGINSWITH 'pad.')")).allElementsBoundByIndex.filter(\.isHittable)
            print("QA pills \(name) \(pills.map { "\($0.label) \($0.frame)" })")
            let own = app.buttons.matching(NSPredicate(format: "label MATCHES '^[0-9.]+$' AND NOT (identifier BEGINSWITH 'pad.')"))
            let labels = pills.map(\.label)
            if labels.count > 1 { own[labels[1]].firstMatch.tap(); sleep(1); note("\(name)-second") }
            if app.buttons["pad.1"].exists { for n in [1, 3, 5] { app.buttons["pad.\(n)"].tap() }; sleep(1); note("\(name)-typed-135") }
            if let last = labels.last { own[last].firstMatch.tap(); sleep(1); own[last].firstMatch.tap(); sleep(1); note("\(name)-last") }
            _ = tap(["Done"]); sleep(1); note("\(name)-done")
        }
        if tap(["Plates"]) { weights("bar") }
        _ = tap(["Log set"], wait: 1); sleep(1)
        for next in 1...3 {
            guard tap(["Next: ", "Next", "Skip"], wait: 1) else { break }
            let value = app.buttons.matching(NSPredicate(format: "label CONTAINS ' pounds' OR label CONTAINS ' lb'")).allElementsBoundByIndex
                .first(where: { $0.isHittable && $0.frame.minY > 150 })
            print("QA value \(value?.label ?? "none")")
            value?.tap(); sleep(1)
            if app.buttons["pad.1"].waitForExistence(timeout: 3) { weights("next\(next)") } else { close() }
        }
        icon("icon-during")
        let cardio = home.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Log cardio'")).firstMatch
        if cardio.exists { cardio.tap(); sleep(4); note("icon-cardio"); close(); sleep(1); note("icon-cardio-closed") }
        app.terminate()
        icon("icon-closed")
        if cardio.exists { cardio.tap(); sleep(8); note("icon-cardio-cold"); close(); sleep(1); note("icon-cardio-cold-closed") }
        tab("today"); icon("icon-back")
        let again = home.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Back to'")).firstMatch
        if again.exists { again.tap(); sleep(3); note("icon-back-tapped") }
    }

    func testRound9() {
        quick = true
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let late = "/tmp/dossier-late"
        try? FileManager.default.removeItem(atPath: late)
        func move(_ name: String) { print("QA MOVE \(name) \(Date().timeIntervalSince1970)") }
        func log(_ name: String) {
            let button = app.buttons.matching(NSPredicate(format: "label == 'Log set' OR label == 'Log warm-up'")).firstMatch
            for _ in 0..<3 where !(button.exists && button.isHittable) { scroll(up: false) }
            guard button.exists, button.isHittable else { shot("no-log-\(name)"); return }
            button.tap(); sleep(1)
            let allow = home.alerts.buttons["Allow"]
            if n < 12, allow.waitForExistence(timeout: 2) { allow.tap(); sleep(1) }
            shot(name)
        }
        /// The seconds left on the open rest card. Nil when it is not open.
        func left() -> Int? {
            let ring = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Rest' AND value CONTAINS 'left'")).firstMatch
            guard ring.waitForExistence(timeout: 2), let words = ring.value as? String else { return nil }
            let n = words.split(separator: " ").compactMap { Int($0) }
            return words.contains("minute") ? (n.first ?? 0) * 60 + (words.contains("second") ? n.last ?? 0 : 0) : n.first
        }
        func rest(_ name: String) {
            let pill = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Rest'")).firstMatch
            guard pill.waitForExistence(timeout: 3) else { shot("no-\(name)"); return }
            // Nothing is read until the card stands: reading the page kept the app from drawing it for over a minute.
            pill.tap(); sleep(5)
            guard left() != nil else { shot("closed-\(name)"); return }
            move(name); shot(name)
        }
        func shorten() {
            let less = app.buttons["15 seconds less"].firstMatch
            for _ in 0..<24 {
                guard let left = left(), left > 75, less.exists else { break }
                less.tap()
            }
        }
        start()
        if tap(["Change workout"]) { shot("names"); _ = tap(["Legs"]) }
        guard tap(["Start ", "Continue workout", "Back to workout", "Train anyway"]) else { shot("no-start"); return }
        shot("workout")
        if tap(["Warm-up", "Do my own"], wait: 1) {
            shot("warmup"); log("warm-1"); rest("rest-warm"); close(); log("warm-2"); rest("rest-warm-2"); close()
            _ = reach(["Done warming up"], swipes: 2); tab("workout"); rest("rest-after-warm"); close()
        }
        log("set-1"); logSetClear("set-1"); rest("rest-same"); close()
        for _ in 0..<2 { _ = tap(["Increase weight"], wait: 1) }
        rest("rest-add"); close(); log("set-2")
        for _ in 0..<9 { _ = tap(["Decrease weight"], wait: 1) }
        rest("rest-both"); scroll(up: true); shot("rest-both-down"); close()
        for _ in 0..<8 { _ = tap(["Decrease weight"], wait: 1) }
        rest("rest-off"); shorten(); shot("rest-short"); close()

        // The rest on the other tabs, until it is over.
        move("tab-history"); tab("history"); shot("tab-rest")
        move("tab-progress"); app.buttons["tab.progress"].tap(); usleep(400_000); app.buttons["tab.settings"].tap(); sleep(2); shot("tab-settings")
        move("swipe")
        let mid = CGVector(dx: 0.2, dy: 0.5), far = CGVector(dx: 0.9, dy: 0.5)
        app.coordinate(withNormalizedOffset: mid).press(forDuration: 0.02, thenDragTo: app.coordinate(withNormalizedOffset: far)); sleep(2); shot("tab-swiped")
        sleep(60); shot("tab-over"); sleep(2); shot("tab-over-2")
        move("tab-back"); tab("workout"); sleep(1); shot("tab-workout")
        move("tab-today-over"); tab("today"); sleep(1); shot("today-over"); tab("workout")
        log("set-3"); move("fast"); for id in ["history", "workout", "progress", "workout", "today"] { app.buttons["tab.\(id)"].tap(); usleep(180_000) }
        sleep(2); shot("tab-fast"); tab("workout"); sleep(1)
        for _ in 0..<2 { if !tap(["Next: ", "Next"], wait: 1) { break }; log("next"); log("next-2"); rest("rest-next"); close() }

        move("finish"); if tap(["Finish workout", "Finish"]) { sleep(4); shot("summary"); scroll(up: true); shot("summary-down"); close() }
        shot("finished")
        if tap(["Continue workout", "Back to workout"]) {
            FileManager.default.createFile(atPath: late, contents: nil)
            sleep(1); log("late")
            if tap(["Finish workout", "Finish"]) { sleep(4); shot("summary-hours"); close() }
            try? FileManager.default.removeItem(atPath: late)
        }

    }

    /// Exercises in the iPhone's own search: the app open, with a card up, and not running.
    func testRound9Search() {
        quick = true
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        func move(_ name: String) { print("QA MOVE \(name) \(Date().timeIntervalSince1970)") }
        start()
        // What waits for the opening to be over.
        sleep(15)
        // The iPhone's own search: the app open, with a card up, and not running.
        func find(_ words: String, _ name: String) {
            XCUIDevice.shared.press(.home); sleep(2)
            home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).press(forDuration: 0.05, thenDragTo: home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75)))
            sleep(3)
            let search = XCUIApplication(bundleIdentifier: "com.apple.Spotlight")
            let field = search.textFields.firstMatch
            let typed = field.waitForExistence(timeout: 5) ? field : home.searchFields.firstMatch
            guard typed.exists else { print("QA no search field"); shot("\(name)-no-field"); return }
            // The keyboard's own tip, on a new simulator. `enter` looks for the cursor in the app, never in this search.
            for app in [search, home] where app.buttons["Continue"].firstMatch.exists { app.buttons["Continue"].firstMatch.tap(); sleep(1); break }
            typed.tap()
            if let old = typed.value as? String, !old.isEmpty, old != typed.placeholderValue {
                typed.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 24))
            }
            typed.typeText(words); sleep(5); shot("\(name)-found")
            let hit = search.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Best '")).allElementsBoundByIndex
            print("QA SEARCH \(name) \(hit.prefix(6).map { "\($0.elementType.rawValue) \($0.label)" })")
            guard let row = hit.last(where: { $0.isHittable }) else { return }
            move(name); row.tap(); sleep(4); shot("\(name)-opened")
        }
        find("squats", "search-open")
        close(); tab("settings"); if reach(["Rest timer"]) { sleep(1) }
        tab("today"); if tap(["Change workout", "Log cardio"], wait: 1) { shot("search-card-before") }
        find("rdls", "search-card"); close(); close()
        app.terminate(); sleep(1)
        find("leg press", "search-cold"); sleep(4); shot("search-cold-later")
    }

    func testFlight10() {
        func row(_ name: String) -> XCUIElement? {
            for _ in 0..<6 {
                if let b = app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@", name)).allElementsBoundByIndex.first(where: {
                    $0.isHittable && $0.frame.midY > 110 && $0.frame.midY < app.frame.height - 120 && $0.frame.width > 120 }) { return b }
                scroll(up: true)
            }
            print("QA no row \(name)"); return nil
        }
        func up() { for _ in 0..<4 { scroll(up: false, fast: true) } }
        func there(_ name: String, _ words: String) {
            sleep(2); shot(name)
            print("QA FLIGHT \(name) bar=\(app.navigationBars.firstMatch.exists) title=\(app.staticTexts[words].exists)")
        }
        let long = "Single Arm Incline"
        start(); tab("progress"); sleep(1)
        // One group is open at a time.
        func open(_ name: String) {
            guard let group = ["Bench": "Chest", long: "Shoulders", "RDLs": "Legs"][name] else { return }
            if app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@", name)).firstMatch.exists { return }
            up(); if let b = row(group) { b.tap(); sleep(1) }
        }
        up(); shot("list")
        for name in ["Bench", long, "RDLs"] {
            open(name)
            guard let b = row(name) else { continue }
            shot("\(name.prefix(6))-before"); sleep(1)
            let words = b.label; b.tap(); there("\(name.prefix(6))-open", words)
            app.navigationBars.buttons.firstMatch.tap(); sleep(2); shot("\(name.prefix(6))-back")
        }
        up()
        // Pinned: hold the row, then Pin.
        for name in ["Bench", long] {
            open(name)
            if let b = row(name) { b.press(forDuration: 0.8); sleep(1); _ = tap(["Pin \(name)"]); sleep(1) }
        }
        up(); shot("pins")
        for name in ["Bench", long] {
            guard let b = row(name) else { continue }
            b.tap(); there("pin-\(name.prefix(5))", name)
            app.navigationBars.buttons.firstMatch.tap(); sleep(2)
        }
        shot("pins-back")
        // Back from further down the page, then by a swipe, then taps while it moves.
        if let b = row("Bench") {
            b.tap(); sleep(2); scroll(up: true); sleep(1); shot("scrolled"); app.navigationBars.buttons.firstMatch.tap(); sleep(2); shot("scrolled-back")
            b.tap(); sleep(2)
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)))
            sleep(2); shot("swiped-back")
            let spot = b.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            spot.tap(); spot.tap(); sleep(3); shot("double-tap")
            if app.navigationBars.buttons.firstMatch.exists { app.navigationBars.buttons.firstMatch.tap(); sleep(2) }
            shot("after-double")
            spot.tap(); sleep(2); tab("today"); tab("progress"); shot("tab-and-back")
            if app.navigationBars.buttons.firstMatch.exists { app.navigationBars.buttons.firstMatch.tap(); sleep(2) }
            shot("end")
        }
    }

    func testRound10() {
        start(); tab("progress"); sleep(1)
        if reach(["Bench"]) {
            shot("chart")
            for i in 1...4 { scroll(up: true); shot("notes-\(i)") }
            back()
        }
        tab("today")
        if tap(["Change workout"]) { _ = tap(["Push"]) }
        guard tap(["Start ", "Continue workout", "Back to workout", "Train anyway"]) else { shot("no-start"); return }
        _ = tap(["Skip warm", "Done warming up", "Working sets"], wait: 1)
        func line() { print("QA LINE \(app.staticTexts.allElementsBoundByIndex.map(\.label).filter { $0.contains("To beat") || $0.contains("Best at") || $0.contains("\u{00D7}") })") }
        shot("set-1"); line()
        for i in 1...6 { _ = tap(["Decrease weight"], wait: 1); if i < 4 || i == 6 { shot("less-\(i)") }; line() }
        for i in 1...10 { _ = tap(["Increase weight"], wait: 1); line(); if i > 6 { shot("more-\(i)") } }
        _ = tap(["Log set"], wait: 1); sleep(1)
        let allowed = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons["Allow"]; if allowed.waitForExistence(timeout: 3) { allowed.tap(); sleep(1) }
        shot("set-2"); line()
        _ = tap(["Rest timer"], wait: 1); shot("rest"); close()
        _ = tap(["Log set"], wait: 1); sleep(1); shot("set-3"); line()
        _ = tap(["Undo"], wait: 1); sleep(1); shot("undone"); line()
        tab("settings"); if reach(["Rest timer"]) { shot("voice"); scroll(up: true); shot("voice-down") }
    }

    func testRound11() {
        func move(_ name: String) { print("QA MOVE \(name) \(Date().timeIntervalSince1970)") }
        func tile(_ label: String) -> XCUIElement? {
            app.buttons.matching(NSPredicate(format: "label == %@", label)).allElementsBoundByIndex.first { $0.isHittable }
        }
        func weightCard(_ name: String) {
            guard let weight = tile("Weight") else { print("QA no weight \(name)"); shot("\(name)-no-weight"); return }
            move("\(name)-opens"); weight.tap(); sleep(2); shot("\(name)-card")
            if tap(["Switch between"], wait: 1) { move("\(name)-kg"); shot("\(name)-card-kg") }
            if tap(["Each", "Total"], wait: 1) { move("\(name)-each"); shot("\(name)-card-each"); _ = tap(["Each", "Total"], wait: 1) }
            _ = tap(["Switch between"], wait: 1); shot("\(name)-card-back")
            for key in ["1", "4", "5"] {
                if app.buttons["pad.\(key)"].waitForExistence(timeout: 5) { app.buttons["pad.\(key)"].tap() }
                else { print("QA no key \(key) \(name)"); shot("\(name)-no-key") }
            }
            _ = tap(["Switch between"], wait: 1); shot("\(name)-typed-switched"); _ = tap(["Switch between"], wait: 1)
            _ = tap(["Done"], wait: 1); sleep(1); shot("\(name)-done")
            print("QA WEIGHT \(name) \(tile("Weight")?.value ?? "none")")
        }
        func rows() -> [String] {
            app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'workoutRow.'")).allElementsBoundByIndex.map { String($0.identifier.dropFirst(11)) }
        }
        start()
        shot("today-home")
        if tap(["Place", "Home"]) { shot("places"); move("place-gym"); _ = tap(["Gym"]); shot("today-gym") }
        scroll(up: true); shot("today-gym-down"); scroll(up: false, fast: true)
        if tap(["Edit plan"]) {
            sleep(1); shot("plan")
            let sets = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Set 1'")).allElementsBoundByIndex.first { $0.isHittable }
            sets?.tap(); sleep(1); weightCard("plan"); close(); _ = tap(["Discard"], wait: 1)
        }
        guard tap(["Start ", "Continue workout", "Back to workout", "Train anyway"]) else { shot("no-start"); return }
        shot("workout"); logSetClear("workout")
        print("QA ROWS start \(rows())")
        weightCard("bar")
        // Far short of the target: nothing may come up above Log set.
        for _ in 0..<6 { _ = tap(["Decrease reps"], wait: 1) }
        let before = app.buttons["Log set"].firstMatch.frame
        _ = tap(["Log set"]); sleep(1)
        let allowed = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons["Allow"]; if allowed.waitForExistence(timeout: 3) { allowed.tap(); sleep(1) }
        shot("short-set")
        print("QA LOGSET \(before) then \(app.buttons["Log set"].firstMatch.frame) banner \(app.staticTexts["Tough day?"].exists)")
        let extras = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Add ' AND label != 'Add exercise' AND NOT (label BEGINSWITH 'Add a note') AND label != 'Add note' AND NOT (label CONTAINS 'warm-up')"))
        print("QA EXTRAS \(extras.allElementsBoundByIndex.map(\.label))")
        scroll(up: true); scroll(up: true); shot("extras")
        if let one = extras.allElementsBoundByIndex.first(where: { $0.isHittable }) {
            move("extra-added"); one.tap(); sleep(2); shot("extra-added")
            print("QA ROWS added \(rows())")
            weightCard("extra")
            _ = tap(["Log set"]); sleep(1); scroll(up: true); scroll(up: true); shot("extras-after")
            print("QA EXTRAS after \(extras.allElementsBoundByIndex.map(\.label))")
            for _ in 0..<3 { scroll(up: false, fast: true) }
        }
        for name in ["DB Lunges", "Hammer Curls", "DB Lat Raises", "Leg press"] {
            if let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'workoutRow.' AND label BEGINSWITH[c] %@", name)).allElementsBoundByIndex.first(where: { $0.exists }) {
                for _ in 0..<3 where !row.isHittable { scroll(up: true) }
                if row.isHittable { row.tap(); sleep(2); weightCard("dumbbell"); break }
            }
        }
        move("finish"); guard tap(["Finish workout", "Finish"]) else { shot("no-finish"); return }
        sleep(4); shot("summary")
        func write(_ words: String, _ name: String, clear: Bool = false) {
            sleep(1)
            let field = app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields.firstMatch
            guard field.waitForExistence(timeout: 4) else { shot("\(name)-no-field"); return }
            if clear, let old = field.value as? String { enter(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count)) }
            enter(words); sleep(1); shot("\(name)-typed")
            move("\(name)-saved"); _ = tap(["Done"]); sleep(2); shot(name)
        }
        move("note-opens"); if tap(["Add note"]) { shot("note-card"); _ = tap(["Cancel"], wait: 1); shot("note-cancelled") }
        if tap(["Add note"]) { write("Shoulder felt fine on the incline. Go up five pounds next time, and start with the press while the rack is free.", "noted") }
        move("note-tapped"); if tap(["Note: "]) { write("Good one.", "note-changed", clear: true) }
        if tap(["Note: "]) { write("", "note-cleared", clear: true) }
        if tap(["Add note"]) { write("Kept.", "note-again") }
        if tap(["Cooldown"], wait: 1) { shot("cooldown"); close() }
        if !app.buttons["tab.today"].isHittable { close() }
        shot("finished")
        tab("history"); shot("history"); tab("today")
        app.terminate(); start(); shot("later")
    }

    func testRound12() {
        func move(_ name: String) { print("QA MOVE \(name) \(Date().timeIntervalSince1970)") }
        func hold(_ label: String) -> Bool {
            guard let b = app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@", label)).allElementsBoundByIndex.first(where: { $0.isHittable }) else {
                print("QA no \(label) to hold"); return false
            }
            b.press(forDuration: 1.0); sleep(1); return true
        }
        start()
        tab("progress"); shot("progress")
        func goal(_ name: String, _ tag: String, _ act: () -> Void) {
            tab("progress"); for _ in 0..<2 { scroll(up: false, fast: true) }
            let row = app.buttons.matching(NSPredicate(format: "identifier == 'progress.goal' AND label CONTAINS[c] %@", name)).firstMatch
            for _ in 0..<3 where row.exists && !row.isHittable { scroll(up: true) }
            guard row.exists else { print("QA no goal \(name)"); shot("\(tag)-missing"); return }
            row.tap(); sleep(2)
            let card = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Goal:'")).firstMatch
            // In short steps: a whole swipe carried the goal and its buttons under the title.
            for _ in 0..<8 where card.exists && card.frame.maxY > app.frame.height - 240 {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.6)).press(forDuration: 0.02,
                    thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.04, dy: 0.48)), withVelocity: .slow, thenHoldForDuration: 0.2)
                usleep(400_000)
            }
            shot("\(tag)-goal"); print("QA GOAL \(tag) \(card.label)")
            act(); back()
        }
        goal("Bench", "reached") {
            move("next"); if tap(["Next:"]) { sleep(1); shot("reached-next") }
            if tap(["Goal:"]) { shot("goal-card"); move("goal-cancel"); _ = tap(["Cancel"]) }
        }
        goal("Squats", "past") { move("four-weeks"); if tap(["Four more weeks"]) { sleep(1); shot("past-longer") } }
        goal("Rear Delt Rows", "past-long") {
            move("change"); if tap(["Change goal"]) { shot("past-long-card"); _ = tap(["More weight"]); _ = tap(["Done"]); shot("past-long-changed") }
            for _ in 0..<5 { scroll(up: true) }
            if tap(["Combine other"]) { shot("combine"); _ = tap(["Close"]) }
        }
        tab("progress"); for _ in 0..<2 { scroll(up: false, fast: true) }
        for _ in 0..<5 where !app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] 'Chest'")).allElementsBoundByIndex.contains(where: { $0.isHittable }) { scroll(up: true) }
        if hold("Chest") || hold("Shoulders") { shot("group-menu"); if tap(["Edit pins"]) { shot("pins"); _ = tap(["Close"]) } }

        tab("settings")
        if reach(["Feedback"], swipes: 6) {
            shot("feedback"); move("send"); if tap(["Send feedback"]) {
                sleep(1); shot("report")
                let note = app.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue BEGINSWITH 'What went wrong' OR placeholderValue BEGINSWITH 'What happened'")).firstMatch
                (note.exists ? note : app.textViews.firstMatch).tap(); sleep(1); shot("report-typing")
                enter("Could the rest timer count up after it reaches zero?"); sleep(1); shot("report-typed")
                move("submit"); if tap(["Submit"]) { shot("report-send"); _ = tap(["Cancel"]) }
                move("report-close"); _ = tap(["Close"]); shot("report-closed")
            }
            if tap(["Feedback reports"]) { shot("reports"); back() }
            back()
        }
        for _ in 0..<5 { scroll(up: false, fast: true) }
        if reach(["Places"], swipes: 4) { shot("places"); back() }
        for _ in 0..<5 { scroll(up: false, fast: true) }
        if reach(["Schedule"], swipes: 4) { if reach(["Edit your workouts"], swipes: 4) { shot("day-list"); _ = tap(["Close"]) }; back() }
        for _ in 0..<5 { scroll(up: false, fast: true) }
        if reach(["Help and tips"], swipes: 6) { if tap(["Lifting basics"]) { shot("basics"); _ = tap(["Close"]) }; back() }

        tab("today")
        if tap(["Edit plan"]) {
            // The button ends lower than `reach` looks. The plan has no Discard: Undo takes a change back.
            sleep(1); for _ in 0..<4 { scroll(up: true) }
            move("plan-add"); if tap(["Add exercise"]) {
                shot("plan-add")
                app.textFields.firstMatch.tap(); sleep(1); move("plan-add-typing"); app.typeText("curl"); sleep(1); shot("plan-add-search")
                move("plan-add-close"); _ = tap(["Close"]); shot("plan-add-closed")
                if tap(["Add exercise"]) {
                    app.textFields.firstMatch.tap(); sleep(1); app.typeText("preacher"); sleep(1)
                    move("plan-added"); if tap(["Preacher Curl"]) { shot("plan-added"); move("plan-undo"); _ = tap(["Undo"]); shot("plan-undone") }
                    else { _ = tap(["Close"]) }
                }
            }
            move("plan-done"); close()
        }
        if reach(["Log cardio"], swipes: 3) { shot("cardio"); if tap(["Indoor Walk"]) { sleep(1); shot("cardio-form") }; _ = tap(["Close"]) }
        for _ in 0..<2 { scroll(up: false, fast: true) }
        guard tap(["Start ", "Continue workout", "Back to workout", "Train anyway"]) else { shot("no-start"); return }
        shot("workout"); scroll(up: true)
        move("options"); if tap(["Workout options"]) { shot("options"); move("options-close"); _ = tap(["Close"]) }
        else { for _ in 0..<2 { scroll(up: true) }; if tap(["Workout options"]) { shot("options"); _ = tap(["Close"]) } }
        for _ in 0..<3 { scroll(up: false, fast: true) }
        if tap(["1RM calculator"]) { sleep(1); shot("one-rm"); _ = tap(["Close"]) }
        if tap(["Progress for"]) { shot("progress-card"); _ = tap(["Close progress"]) }
        if reach(["Add exercise"], swipes: 6) {
            shot("picker"); move("catalog"); if tap(["Catalog"]) { shot("catalog") }
            move("chest"); if tap(["Chest"]) { shot("catalog-chest") }
            move("legs"); if tap(["Legs"]) { shot("catalog-legs") }
            for _ in 0..<2 { scroll(up: true) }; shot("catalog-legs-down"); for _ in 0..<3 { scroll(up: false, fast: true) }
            _ = tap(["Legs"]); move("arms"); if tap(["Arms"]) { shot("catalog-arms") }
            app.textFields.firstMatch.tap(); sleep(1); move("typing"); enter("curl"); sleep(1); shot("catalog-search")
            move("cleared"); _ = tap(["Clear"]); shot("catalog-cleared")
            enter("zzz"); sleep(1); shot("catalog-none"); _ = tap(["Clear"])
            _ = tap(["Close"])
        }
        shot("end")
    }

    func testPages() {
        start()
        shot("today"); scrolled("today", pages: 1)
        if tap(["Change workout"]) { shot("today-names"); app.buttons["tab.today"].tap(); sleep(1) }
        if reach(["Log cardio"], swipes: 3) { shot("cardio"); close() }

        tab("history"); shot("history"); scrolled("history")
        if tap(["Plan day", "Edit plan"]) { shot("plan-editor"); scroll(up: true); shot("plan-editor-down1"); close() }
        let days = app.buttons.matching(NSPredicate(format:
            "(label CONTAINS ', Push' OR label CONTAINS ', Pull' OR label CONTAINS ', Legs') AND NOT (label CONTAINS 'Planned') AND NOT (label CONTAINS 'Suggested')"))
        if let day = days.allElementsBoundByIndex.last(where: { $0.isHittable }) {
            day.tap(); sleep(1); shot("history-day"); scrolled("history-day", pages: 1)
            if reach(["Edit workout"], swipes: 5) {
                shot("edit-workout"); scroll(up: true); shot("edit-workout-down1"); close()
            }
        }

        tab("progress"); shot("progress"); scrolled("progress", pages: 1)
        if tap(["Filters"]) { shot("filters"); close() }
        if reach(["Bench", "Incline DB"], swipes: 3) {
            shot("chart"); scrolled("chart")
            if reach(["Set a goal", "Edit the goal"], swipes: 3) { shot("goal"); scroll(up: true); shot("goal-down1"); close() }
            back()
        }

        tab("settings"); shot("settings"); scrolled("settings", pages: 3)
        for page in env["LOOK_SHORT"] == "1" ? ["Rest timer"] : ["Schedule", "Progression", "Rep ranges", "Rest timer", "Units", "Workout colors", "Today’s workout",
                     "Live Activity", "Apple Watch", "Apple Health", "Your log", "Backups", "Help and tips", "Feedback"] {
            tab("settings")
            for _ in 0..<5 { scroll(up: false, fast: true) }
            guard reach([page]) else { continue }
            let name = page.replacingOccurrences(of: " ", with: "-").lowercased()
            shot("set-\(name)"); scroll(up: true); shot("set-\(name)-down1")
            back()
        }
    }

    /// Tapped tabs: each page slides in from its side, never a fade (iOS 26 fades on its own if it is let).
    func testTabs() {
        start()
        for id in ["history", "progress", "settings", "today", "settings", "today"] { tab(id) }
    }

    /// Continue workout, then Finish, as Henry filmed it on Dec 24: Today's page from during the workout rode up over the
    /// new one and stood under the clock. At once, after a while, after a set, and left by the Today tab.
    func testContinue() {
        func middle(_ e: XCUIElement) -> XCUICoordinate { e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)) }
        start()
        guard tap(["Start ", "Train anyway"]) else { shot("no-start"); return }
        _ = tap(["Log set"]); _ = tap(["Log set"])
        let finish = app.buttons["Finish workout"].firstMatch
        print("QA MOVE finish-after-sets"); finish.tap(); sleep(3)
        if !app.buttons["tab.today"].isHittable { close() }
        shot("finished")
        let again = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Continue workout'")).firstMatch
        for i in 1...8 {
            guard again.waitForExistence(timeout: 3) else { shot("no-continue"); return }
            print("QA MOVE continue-\(i)"); middle(again).tap()
            guard finish.waitForExistence(timeout: 5) else { shot("no-finish"); return }
            if i > 2 { sleep(3) }
            print("QA MOVE finish-\(i) \(Date().timeIntervalSince1970)"); middle(finish).tap(); sleep(3)
            shot("continue-finish-\(i)")
        }
        // Left by the tab bar with nothing logged, then back and finished.
        middle(again).tap(); sleep(3); tab("today"); sleep(2); shot("left-by-tab")
        if tap(["Continue workout", "Back to workout"]) { sleep(2); if finish.exists { middle(finish).tap(); sleep(3) }; shot("left-then-finished") }
        // With one more set.
        if again.exists { middle(again).tap(); sleep(3); _ = tap(["Log set"]); middle(finish).tap(); sleep(3); shot("continue-set-finish") }
    }

    /// A workout from Start to Today afterwards, with its cards.
    func testWorkout() {
        start()
        guard tap(["Start ", "Continue workout", "Back to workout", "Train anyway"]) else { shot("no-start"); return }
        shot("workout"); logSetClear("workout")
        // A little way down: the solid Log set button right under the top bar.
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.7))
        from.press(forDuration: 0.02, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -90)), withVelocity: .slow, thenHoldForDuration: 0.2)
        shot("workout-nudged")
        scrolled("workout")
        tab("workout")
        if tap(["Do my own", "Warm-up"]) { shot("warmup-mode"); reach(["Done warming up"], swipes: 2); tab("workout") }
        if tap(["Plates"]) { shot("weight-card"); close() }
        if tap(["Fill all", "Fill the rest"]) { shot("ramp") }
        if tap(["Log set"]) { shot("logged"); logSetClear("logged") }
        let set = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Set 1,'")).firstMatch
        if set.exists, set.isHittable { set.tap(); sleep(2); shot("set-card"); close() } else if reach(["Set 1,"], swipes: 2) { shot("set-card"); close() }
        tab("workout")
        if tap(["Workout options"]) { shot("options"); close() }
        if tap(["1RM calculator"]) { shot("one-rm"); close() }
        if tap(["Rest timer"]) { shot("rest-card"); close() }
        if tap(["Add note", "Edit note"]) { shot("note"); close() }
        if reach(["Add exercise"], swipes: 6) { shot("picker"); close() }
        tab("workout")
        for _ in 0..<2 { _ = tap(["Log set"]) }
        tab("today"); shot("today-during"); scrolled("today-during", pages: 1)
        tab("workout")
        if tap(["Finish workout"]) {
            sleep(3); shot("summary"); scroll(up: true); shot("summary-down1")
            if tap(["Cooldown"]) { shot("cooldown"); close() }
            if !app.buttons["tab.today"].isHittable { close() }
        }
        tab("today"); shot("today-after"); scrolled("today-after", pages: 1)
        tab("history"); shot("history-after")
    }

    /// The screens of the cleaner look, with their movements (temporary).
    func testPremium() {
        start()
        shot("today")
        let low = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
        for _ in 0..<2 { low.press(forDuration: 0.02, thenDragTo: low.withOffset(CGVector(dx: 0, dy: -250))); usleep(700_000) }
        shot("today-end"); scroll(up: false, fast: true)
        tab("history"); shot("history")
        tab("progress")
        if reach(["Bench", "Incline DB", "Overhead", "Single Arm"], swipes: 3) {
            shot("chart")
            let units = app.descendants(matching: .any)["progress-unit-switch"].firstMatch
            if units.exists { units.tap(); sleep(1); shot("chart-kg"); units.tap(); sleep(1) } else { print("QA \(prefix) no unit switch") }
            if tap(["Places shown"]) { shot("chart-places"); _ = tap(["Places shown"]) }
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.45)).tap(); sleep(1); shot("chart-point")
            back()
        }
        tab("today")
        guard tap(["Start ", "Continue workout", "Back to workout", "Train anyway"]) else { shot("no-start"); return }
        shot("workout")
        if tap(["Plates"]) { sleep(1); shot("weight-card"); close() }
        tab("workout")
        for lift in 1...4 {
            for _ in 0..<6 { let plus = app.buttons["Increase weight"].firstMatch; if plus.isHittable { plus.tap(); usleep(150_000) } }
            if lift == 2, tap(["Plates"]) { sleep(1); shot("weight-card"); close(); tab("workout") }
            for i in 1...(lift == 1 ? 3 : 1) {
                _ = tap(["Log set"]); shot("logged-\(lift)-\(i)")
            }
            if lift == 1 {
                scroll(up: true); shot("logged-rows")
                if tap(["Undo last set"]) { shot("undone") }
                if tap(["Add a note to"]) { shot("note-open"); close() }
                for _ in 0..<2 { scroll(up: false, fast: true) }
                _ = tap(["Log set"])
            }
            if !tap(["Skip exercise"]) { _ = tap(["Next"]) }
            sleep(1)
        }
        scroll(up: true); shot("superset-end"); for _ in 0..<2 { scroll(up: false, fast: true) }
        tab("today"); shot("today-during"); tab("workout")
        if tap(["Finish workout"]) {
            sleep(3); shot("summary"); scroll(up: true); shot("summary-down1")
            if !app.buttons["tab.today"].isHittable { close() }
        }
        tab("today"); shot("today-after")
        tab("history"); shot("history-after")
    }

    /// Build 45 beside the layout ideas (`LayoutTrial`): the same screens from the same app, the ideas switched on by a
    /// launch argument (temporary, pictures only).
    private func open(_ trial: String) {
        app.terminate(); sleep(1)
        app.launchArguments = ["-layoutTrial", trial.isEmpty ? "none" : trial]
        start()
    }

    /// Starts the workout with the long names. A rest day by the made-up log: "Train anyway" only brings the next one up.
    @discardableResult
    private func begin() -> Bool {
        _ = tap(["Train anyway"])
        if tap(["Change workout"]) { shot("names"); _ = tap(["Upper Body", "Upper"]) }
        shot("today")
        if tap(["Start "]) { return true }
        shot("no-start"); print("QA BUTTONS \(app.buttons.allElementsBoundByIndex.map(\.label))"); return false
    }

    func testLayout() {
        quick = true
        let stopsHere = true
        let rest = "continue,switches,bar,sessions"
        for (trial, side) in [("", "before")] {
            open(trial)
            tab("progress"); shot("bar-\(side)")
            if reach(["Bench", "Incline DB"], swipes: 4) {
                sleep(1); scroll(up: true); shot("sessions-\(side)-1"); scroll(up: true); shot("sessions-\(side)-2"); back()
            }
            tab("settings"); shot("settings-\(side)-0")
            for i in 1...2 { scroll(up: true); shot("settings-\(side)-\(i)") }
        }
        open("")
        guard begin() else { return }
        sleep(1)
        // Nothing is logged yet, so no rest is running and every picture is of the same moment.
        for (trial, side) in [("", "before"), ("finish", "finish"), ("beat", "beat"), ("calculator", "calculator"), ("finish,beat,calculator", "all")] {
            open(trial)
            if app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Workout'")).firstMatch.exists { tab("workout"); sleep(1) }
            if !app.buttons["Finish workout"].firstMatch.exists {
                tab("today")
                if !tap(["Back to workout", "Continue workout"]) { begin() }
                sleep(1)
            }
            shot("logging-\(side)")
            if side == "before" || side == "calculator" { scroll(up: true); shot("scrolled-\(side)"); scroll(up: false); sleep(1); shot("top-again-\(side)") }
        }
        if stopsHere { return }
        // To the end of the workout, with the first idea on: Finish turns solid once nothing is left.
        let stop = Date().addingTimeInterval(420)  // a slow Mac: no longer than this
        var last = 0
        while Date() < stop, last < 4 {
            if app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Next: '")).firstMatch.exists { _ = tap(["Next: "]); continue }
            if !app.buttons["Skip exercise"].firstMatch.exists { if last == 0 { shot("last-exercise") }; last += 1 }
            guard tap(["Log set"], wait: 4) else { break }
        }
        shot("logging-end")
        if tap(["Finish workout"]) { sleep(3); if !app.buttons["tab.today"].isHittable { close() } }
        for (trial, side) in [("", "before"), (rest, "after")] {
            open(trial); tab("today"); sleep(1); shot("continue-\(side)")
        }
    }

    private func flag(_ name: String, _ on: Bool) {
        let path = "/tmp/dossier-\(name)"
        if on { _ = FileManager.default.createFile(atPath: path, contents: Data()) } else { try? FileManager.default.removeItem(atPath: path) }
    }

    /// Second round: History pills, goal bar, rest, failed save, forgotten Finish (temporary).
    func testRound2() {
        flag("full", false); flag("late", false)
        start()
        tab("history")
        for (name, words) in [("logged", "NOT (label CONTAINS 'Planned') AND NOT (label CONTAINS 'Suggested')"), ("planned", "(label CONTAINS 'Planned' OR label CONTAINS 'Suggested')")] {
            let days = app.buttons.matching(NSPredicate(format: "(label CONTAINS ', Push' OR label CONTAINS 'Pull' OR label CONTAINS ', Legs') AND \(words)")).allElementsBoundByIndex.filter { $0.isHittable }
            guard let day = name == "logged" ? days.last : days.last else { print("QA \(prefix) no \(name) day"); continue }
            day.tap(); sleep(1); shot("history-\(name)"); scroll(up: true); shot("history-\(name)-down"); scroll(up: true); shot("history-\(name)-end")
            for _ in 0..<4 { scroll(up: false, fast: true) }
        }
        tab("progress")
        if reach(["Bench", "Incline DB", "Overhead", "Single Arm"], swipes: 3) {
            if reach(["Set a goal"], swipes: 4) {
                shot("goal-sheet"); _ = tap(["Done"]); shot("goal-estimated")
                if reach(["Goal:"], swipes: 2) { _ = tap(["Actual lift"]); _ = tap(["Done"]); shot("goal-actual") }
                if reach(["Goal:"], swipes: 2) {
                    let more = app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] 'More weight'")).firstMatch
                    for _ in 0..<10 where more.isHittable { more.tap() }
                    _ = tap(["Done"]); shot("goal-far")
                }
            }
            back()
        }
        tab("today")
        guard tap(["Start ", "Continue workout", "Back to workout", "Train anyway"]) else { shot("no-start"); return }
        _ = tap(["Log set"])
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons["Allow"]
        if allow.waitForExistence(timeout: 4) { allow.tap(); sleep(1) }
        shot("resting")
        if tap(["Rest timer"]) { shot("rest-card"); close() }
        tab("workout")
        if tap(["Skip exercise"]) {
            _ = tap(["Log set"])
            if tap(["Rest timer"]) { shot("rest-card-2") }
            let less = app.buttons["15 seconds less"].firstMatch
            for _ in 0..<30 where less.exists && less.isHittable { less.tap(); usleep(120_000) }
            sleep(3); shot("rest-over")
            scroll(up: true); shot("rest-over-compact"); for _ in 0..<2 { scroll(up: false, fast: true) }
            _ = tap(["Log set"]); shot("rest-again")
            for _ in 0..<4 { if !tap(["Log set"], wait: 1) { break } }
            if tap(["Rest timer"]) { shot("rest-card-next"); close() }
            tab("workout")
        }
        flag("full", true)
        if !tap(["Log set"], wait: 1) { _ = tap(["Next"]); _ = tap(["Log set"]) }
        sleep(2); shot("full"); scroll(up: true); shot("full-down")
        if reach(["Try again"], swipes: 2) { shot("full-tried") }
        if tap(["Share a copy"]) { sleep(2); shot("full-share"); if !tap(["Close"]) { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)).tap(); sleep(1) } }
        for _ in 0..<2 { scroll(up: false, fast: true) }
        tab("today"); shot("full-today")
        tab("settings"); shot("full-settings"); tab("history"); shot("full-history")
        if tap(["Not saved"]) { shot("full-card"); flag("full", false); sleep(17); shot("full-saved") }
        flag("full", false)
        tab("workout"); sleep(1); shot("saved-workout")
        flag("late", true)
        XCUIDevice.shared.press(.home); sleep(2); app.activate(); sleep(3); shot("forgot")
        if tap(["Keep going"]) { shot("forgot-kept"); tab("today"); shot("forgot-kept-today") }
        app.terminate(); app.launch(); _ = app.buttons["tab.today"].waitForExistence(timeout: 60); sleep(3); shot("forgot-launch")
        tab("today")
        if tap(["Finish at"]) { sleep(3); shot("forgot-summary"); if !app.buttons["tab.today"].isHittable { close() } }
        tab("today"); shot("forgot-after")
        flag("late", false)
    }

    func testRound3() {
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        func lock() {
            home.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.001))
                .press(forDuration: 0.05, thenDragTo: home.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.95)))
            sleep(2)
        }
        start()
        tab("progress"); shot("progress")
        for group in ["Back", "Shoulders", "Legs"] { if tap([group], wait: 1) { shot("progress-\(group)") } }
        scroll(up: true); shot("progress-down")
        for _ in 0..<3 { scroll(up: false, fast: true) }
        tab("today")
        guard tap(["Start ", "Continue workout", "Back to workout", "Train anyway"]) else { shot("no-start"); return }
        scroll(up: true); shot("list-planned"); scroll(up: true); shot("list-planned-2")
        for _ in 0..<3 { scroll(up: false, fast: true) }
        _ = tap(["Log set"])
        let allow = home.alerts.buttons["Allow"]
        if allow.waitForExistence(timeout: 4) { allow.tap(); sleep(1) }
        _ = tap(["Log set"]); shot("two-sets")
        // Logged and undone with the list on screen, for the film.
        scroll(up: true); shot("list-logged")
        _ = tap(["Undo last set"], wait: 1); sleep(1); shot("list-undone")
        for _ in 0..<2 { scroll(up: false, fast: true) }
        _ = tap(["Log set"])
        XCUIDevice.shared.press(.home); sleep(3); shot("home")
        lock(); shot("lock-resting")
        XCUIDevice.shared.press(.home); sleep(1); app.activate(); sleep(2)
        if tap(["Rest timer"]) {
            let less = app.buttons["15 seconds less"].firstMatch
            // Down to under 30 seconds, then out of the app: the count goes on from the Lock Screen alone.
            for _ in 0..<30 where less.exists && less.isHittable && !less.label.isEmpty {
                if let left = app.staticTexts.matching(NSPredicate(format: "label MATCHES '0:[0-2][0-9]'")).allElementsBoundByIndex.first, left.exists { break }
                less.tap(); usleep(200_000)
            }
            shot("rest-short")
        }
        XCUIDevice.shared.press(.home); sleep(45); shot("home-over")
        lock(); shot("lock-over"); sleep(20); shot("lock-over-later")
        XCUIDevice.shared.press(.home); sleep(1); app.activate(); sleep(2); shot("app-over")
        close(); tab("workout")
        scroll(up: true)
        // Hold and drag a card over the next one.
        let cards = app.buttons.matching(NSPredicate(format: "label CONTAINS 'To do'")).allElementsBoundByIndex.filter { $0.isHittable }
        if let card = cards.first {
            let at = card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            at.press(forDuration: 0.8, thenDragTo: at.withOffset(CGVector(dx: 0, dy: 130)), withVelocity: .slow, thenHoldForDuration: 0.3)
            sleep(1); shot("list-dragged")
        }
        scroll(up: true); shot("list-end")
    }

    /// Fourth round: goal sheet, session pills, cardio, cooldown, summary and its picture, widgets (temporary).
    func testRound4() {
        for page in 0..<5 {
            app.launchEnvironment["QA_WIDGETS"] = "\(page)"
            app.launch(); sleep(page == 0 ? 8 : 3); shot("widgets-\(page)")
        }
        app.launchEnvironment["QA_WIDGETS"] = nil
        start()
        if reach(["Log cardio"], swipes: 3) {
            shot("cardio"); scroll(up: true); shot("cardio-down")
            if tap(["Outdoor Cycling", "Indoor Cycling"]) { shot("cardio-form") }
            close()
        }
        tab("progress")
        if reach(["Single Arm", "Bench", "Incline DB", "Overhead"], swipes: 3) {
            for i in 0..<3 { scroll(up: true); shot("sessions-\(i)") }
            for _ in 0..<4 { scroll(up: false, fast: true) }
            if reach(["Set a goal"], swipes: 4) {
                shot("goal"); sleep(1)
                _ = tap(["Actual lift"]); shot("goal-actual")
                _ = tap(["Estimated"]); shot("goal-estimated")
                for label in ["More weight", "More reps"] {
                    let more = app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@", label)).firstMatch
                    for _ in 0..<5 where more.isHittable { more.tap(); usleep(700_000) }
                    shot("goal-\(label.suffix(6))")
                }
                let less = app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] 'Less weight'")).firstMatch
                for _ in 0..<12 where less.isHittable { less.tap(); usleep(300_000) }
                shot("goal-reached")
                let more = app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] 'More weight'")).firstMatch
                for _ in 0..<12 where more.isHittable { more.tap(); usleep(300_000) }
                scroll(up: true); shot("goal-down")
                _ = tap(["4 weeks"]); shot("goal-soon")
                close()
            }
            back()
        }
        tab("today")
        guard tap(["Start ", "Continue workout", "Back to workout", "Train anyway"]) else { shot("no-start"); return }
        for lift in 1...4 {
            for _ in 0..<6 { let plus = app.buttons["Increase weight"].firstMatch; if plus.isHittable { plus.tap(); usleep(150_000) } }
            for _ in 1...(lift == 1 ? 4 : 2) { _ = tap(["Log set"]) }
            let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons["Allow"]
            if lift == 1, allow.waitForExistence(timeout: 3) { allow.tap(); sleep(1) }
            if !tap(["Skip exercise"]) { _ = tap(["Next"]) }
            sleep(1)
        }
        if tap(["Finish workout"]) {
            sleep(3); shot("summary")
            if tap(["Share workout"]) {
                sleep(5); shot("share-sheet")
                let springs = XCUIApplication(bundleIdentifier: "com.apple.springboard")
                for root in [app, springs] { let copy = root.cells["Copy"].firstMatch; if copy.exists { copy.tap(); break } }
                sleep(3); shot("share-after")
                if app.buttons["Close"].firstMatch.exists, !app.buttons["summary.share"].isHittable {
                    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)).tap(); sleep(1)
                }
            }
            if tap(["Cooldown"]) { shot("cooldown"); close() }
            if !app.buttons["tab.today"].isHittable { close() }
        }
        shot("end")
        XCUIDevice.shared.press(.home); sleep(2)
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72)).press(forDuration: 2.2); sleep(1)
        let edit = home.buttons["Edit"]
        if edit.waitForExistence(timeout: 3) { edit.tap() }
        for name in ["Add Widget", "Add widget"] where home.buttons[name].waitForExistence(timeout: 3) { home.buttons[name].tap(); break }
        sleep(2)
        let search = home.searchFields.firstMatch
        guard search.waitForExistence(timeout: 5) else { shot("widget-none"); return }
        search.tap(); search.typeText("Dossier"); sleep(2)
        home.cells.matching(NSPredicate(format: "label CONTAINS 'Dossier'")).firstMatch.tap(); sleep(3)
        shot("gallery-small"); home.swipeLeft(); sleep(1); shot("gallery-medium")
        let add = home.buttons.matching(NSPredicate(format: "label CONTAINS 'Add Widget'")).firstMatch
        guard add.waitForExistence(timeout: 3) else { return }
        add.tap(); sleep(2)
        if home.buttons["Done"].exists { home.buttons["Done"].tap() } else { XCUIDevice.shared.press(.home) }
        sleep(4); shot("widget-on-home")
    }

    func testRound5() {
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        app.launchEnvironment["QA_IMPORT"] = "/tmp/dossier-import.txt"
        start()
        tab("settings")
        if reach(["Backups"], swipes: 12) {
            if reach(["Earlier versions"], swipes: 3) {
                sleep(2); shot("versions"); scroll(up: true); shot("versions-down")
                for _ in 0..<2 { scroll(up: false, fast: true) }
                _ = tap(["Thu", "Wed", "Fri", "Sat", "Sun", "Mon", "Tue"]); shot("version-card"); close(); back()
            }
            back()
        }
        for _ in 0..<3 { scroll(up: false, fast: true) }
        if reach(["Your log", "Workout data"], swipes: 12), reach(["Import"], swipes: 2) {
            shot("import-choice"); _ = tap(["Import a file"]); _ = tap(["Continue", "Choose a file", "Choose file", "Next"])
            sleep(3); shot("import"); scroll(up: true); shot("import-down")
            _ = tap(["Back"]); _ = tap(["Back", "Cancel", "Close"]); shot("import-left")
        }
        app.terminate(); app.launch(); _ = app.buttons["tab.today"].waitForExistence(timeout: 60); sleep(3)
        guard tap(["Start ", "Continue workout", "Back to workout", "Train anyway"]) else { shot("no-start"); return }
        shot("ramp"); logSetClear("ramp")
        for _ in 0..<4 { let plus = app.buttons["Increase weight"].firstMatch; if plus.isHittable { plus.tap(); usleep(400_000) } }
        shot("ramp-heavier")
        if !app.buttons["Fill warm-up ramp"].firstMatch.isHittable { scroll(up: true) }
        if tap(["Do my own"]) { shot("own"); _ = tap(["Done warming up"]); shot("own-left") }
        if tap(["Fill all"]) {
            shot("filled"); _ = tap(["Undo the warm-up ramp"]); shot("filled-undone")
            _ = tap(["Fill all"]); sleep(7); shot("filled-later")
        }
        _ = tap(["Switch between"]); shot("kg"); _ = tap(["Switch between"])
        let pills = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Warm-up, '"))
        if pills.count > 1 {
            pills.element(boundBy: 0).tap(); sleep(2); shot("pill-editing")
            _ = tap(["Cancel edit"]); shot("pill-cancel")
            pills.element(boundBy: 0).tap(); sleep(2)
            _ = tap(["Increase weight"]); _ = tap(["Save warm-up"]); shot("pill-saved")
            pills.element(boundBy: 0).tap(); sleep(2)
            _ = tap(["Delete warm-up"]); shot("pill-deleted"); _ = tap(["Undo"]); shot("pill-back")
            // Held and deleted: the first of two, its Undo, then both, so the last one left goes too, and its Undo.
            func hold(_ i: Int) { pills.element(boundBy: i).press(forDuration: 0.9); sleep(1) }
            hold(0); _ = tap(["Delete warm-up"]); shot("held-deleted"); _ = tap(["Undo"]); shot("held-back")
            hold(1); _ = tap(["Delete warm-up"]); shot("second-deleted")
            let undo = app.buttons["Undo"].firstMatch, bar = app.tabBars.firstMatch
            if undo.exists, bar.exists { XCTAssertLessThan(undo.frame.midY, bar.frame.minY, "\(prefix) Undo is behind the tab bar") }
            sleep(7); shot("second-gone")
            hold(0); _ = tap(["Delete warm-up"]); shot("last-deleted"); _ = tap(["Undo"]); shot("last-back")
            hold(0); _ = tap(["Delete warm-up"]); sleep(7); shot("last-gone")
            _ = tap(["Fill all"]); sleep(7)
            pills.element(boundBy: 1).press(forDuration: 0.9); sleep(1); shot("pill-menu")
            _ = tap(["Make regular set"]); sleep(1); shot("pill-regular")
            _ = tap(["Undo last set"]); shot("pill-regular-undone")
        } else { print("QA \(prefix) pills \(pills.count)") }
        scroll(up: false, fast: true)
        if tap(["1RM calculator"]) {
            sleep(1); shot("one-rm")
            // On the weights themselves: the keypad is over the lower half.
            let top = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Formula'")).firstMatch
            let low = top.coordinate(withNormalizedOffset: CGVector(dx: -0.4, dy: 2.2)), high = low.withOffset(CGVector(dx: 0, dy: -170))
            low.press(forDuration: 0.02, thenDragTo: high); sleep(1); shot("one-rm-down")
            high.press(forDuration: 0.02, thenDragTo: low.withOffset(CGVector(dx: 0, dy: 60))); sleep(1)
            let key = app.keys["8"].firstMatch
            if key.exists { app.keys["Delete"].firstMatch.tap(); key.tap(); sleep(1); shot("one-rm-8") }
            for _ in 0..<2 { _ = tap(["Formula"]) }; shot("one-rm-formula")
            for _ in 0..<3 where app.keys["Delete"].firstMatch.exists { app.keys["Delete"].firstMatch.tap() }
            sleep(1); shot("one-rm-empty"); close()
        }
        tab("workout")
        _ = tap(["Log set"])
        let allow = home.alerts.buttons["Allow"]
        if allow.waitForExistence(timeout: 4) { allow.tap(); sleep(1) }
        shot("first-set"); _ = tap(["Undo last set"]); shot("first-set-undone"); _ = tap(["Log set"])
        func over(_ name: String) {
            guard tap(["Rest timer"]) else { return }
            let less = app.buttons["15 seconds less"].firstMatch
            for _ in 0..<3 where less.exists && less.isHittable { less.tap(); usleep(200_000) }
            XCUIDevice.shared.press(.home)
            _ = home.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '\u{00B7}' OR label CONTAINS 'Next exercise'")).firstMatch.waitForExistence(timeout: 60)
            usleep(700_000); shot(name)
            app.activate(); sleep(2); if !app.buttons["tab.today"].isHittable { close() }
        }
        over("alert")
        for _ in 0..<6 { if !tap(["Log set"], wait: 1) { break } }
        over("alert-next")
        shot("end")
    }

    /// A brand new phone: setup page by page, then the tutorial.
    func testSetup() {
        app.launch()
        _ = app.buttons["Continue"].waitForExistence(timeout: 120)
        sleep(3)
        for i in 1...4 {
            shot("setup-\(i)")
            scroll(up: true); shot("setup-\(i)-down1")
            if app.buttons["Start"].exists, app.buttons["Start"].isHittable, !app.buttons["Continue"].exists { break }
            // Past the import: the choice that goes on through setup.
            if i == 1, app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Start fresh'")).firstMatch.exists {
                for _ in 0..<4 {
                    let fresh = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Start fresh'")).firstMatch
                    if fresh.isHittable { fresh.tap(); usleep(500_000); break }
                    scroll(up: true)
                }
                shot("setup-1-fresh")
            }
            app.buttons["Continue"].tap(); sleep(1)
        }
        app.buttons["Start"].tap(); sleep(3)
        for i in 1...16 {
            shot("tutorial-\(i)")
            if app.buttons["Start logging"].exists { app.buttons["Start logging"].tap(); break }
            // The list of topics, after the practice workout.
            if app.buttons["I’m ready to train"].exists { app.buttons["I’m ready to train"].tap(); sleep(2); continue }
            guard app.buttons["Next"].exists else { break }
            app.buttons["Next"].tap(); usleep(900_000)
        }
        sleep(2); shot("new-today")
    }
}
