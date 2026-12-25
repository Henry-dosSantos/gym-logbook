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
        hints(file)
    }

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
        for page in env["LOOK_SHORT"] == "1" ? ["Rest timer"] : ["Schedule", "Progression", "Rep ranges", "Rest timer", "Units", "Workout colors", "Today's workout",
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

    /// Round eleven: the learned list and what is offered under it, the place kept, the Weight card's switches, the note on
    /// the finish card.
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
            for key in ["1", "4", "5"] where app.keyboards.keys[key].exists { app.keyboards.keys[key].tap() }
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
        _ = tap(["Log set"]); sleep(1); shot("short-set")
        print("QA LOGSET \(before) then \(app.buttons["Log set"].firstMatch.frame) banner \(app.staticTexts["Tough day?"].exists)")
        let extras = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Add ' AND label != 'Add exercise' AND label != 'Add note' AND NOT (label CONTAINS 'warm-up')"))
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
        for name in ["Hammer Curls", "DB Lat Raises", "Leg press"] {
            if let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'workoutRow.' AND label BEGINSWITH[c] %@", name)).allElementsBoundByIndex.first(where: { $0.exists }) {
                if !row.isHittable { scroll(up: true) }
                if row.isHittable { row.tap(); sleep(2); weightCard("dumbbell"); break }
            }
        }
        move("finish"); guard tap(["Finish workout", "Finish"]) else { shot("no-finish"); return }
        sleep(4); shot("summary")
        func write(_ words: String, _ name: String, clear: Bool = false) {
            sleep(1)
            let field = app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields.firstMatch
            guard field.waitForExistence(timeout: 4) else { shot("\(name)-no-field"); return }
            if clear, let old = field.value as? String { field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count)) }
            field.typeText(words); sleep(1); shot("\(name)-typed")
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

    /// Round twelve: goals reached and overdue, a report without a picture, the X of every card, the catalog by body part.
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
        if hold("Chest") || hold("Shoulders") { shot("group-menu"); if tap(["Edit pins"]) { shot("pins"); _ = tap(["Close"]) } }

        tab("settings")
        if reach(["Feedback"], swipes: 6) {
            shot("feedback"); move("send"); if tap(["Send feedback"]) {
                sleep(1); shot("report")
                app.typeText("Could the rest timer count up after it reaches zero?"); sleep(1); shot("report-typed")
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
            sleep(1); if reach(["Add exercise"], swipes: 5) { shot("plan-add"); _ = tap(["Close"]) }
            close(); _ = tap(["Discard"], wait: 1)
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
            app.textFields.firstMatch.tap(); sleep(1); move("typing"); app.typeText("curl"); sleep(1); shot("catalog-search")
            move("cleared"); _ = tap(["Clear"]); shot("catalog-cleared")
            app.typeText("zzz"); sleep(1); shot("catalog-none"); _ = tap(["Clear"])
            _ = tap(["Close"])
        }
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
            guard app.buttons["Next"].exists else { break }
            app.buttons["Next"].tap(); usleep(900_000)
        }
        sleep(2); shot("new-today")
    }
}
