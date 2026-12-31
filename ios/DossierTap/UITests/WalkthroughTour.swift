import XCTest

/// The guided walkthrough (Sources/Walkthrough.swift), run by `tools/LaunchTour/run-ci.sh walk` on a large seeded log
/// that has never seen it. In order: closed partway, skipped partway, every topic done by hand, every topic with Next, and
/// from setup on a phone with nothing on it.
///
/// Around each it reads every file the app keeps (the log, its backups, settings, plans, goals, the widgets' copy) and
/// fails if the made-up history changed one byte of them. Each step is a `QA MARK walk_...`, so the recording can be
/// looked at step by step.
final class WalkthroughTour: XCTestCase {
    private let app = XCUIApplication()
    private static var shots = 0

    override func setUp() {
        continueAfterFailure = true
    }

    // MARK: The runs

    /// The app gone in the middle of the sample workout: nothing of it is left, and the tour is offered again.
    func test1ClosedPartway() {
        launch()
        guard card("coach.start") else { return fail("the walkthrough did not start by itself") }
        shot("welcome")
        let before = files()
        XCTAssertFalse(before.isEmpty, "found none of the app's files")
        log("files watched: \(before.keys.sorted().joined(separator: ", "))")
        pickClass("Pilates")
        begin()
        doStep("start") { self.tap(self.button("Start Push")) }
        doStep("plus") { self.tap(self.button("Increase weight")) }
        doStep("log") { self.tap(self.button("Log set")) }
        pause(1)
        app.terminate()
        same(before, "closing the app partway")

        launch()
        XCTAssertTrue(card("coach.start"), "a practice workout cut short is offered again")
        same(before, "opening it again")
        app.terminate()
    }

    /// Skip in the middle of the sample workout: straight back in the user's own app, and never offered again.
    func test2Skipped() {
        launch()
        guard card("coach.start") else { return fail("the walkthrough did not start by itself") }
        let before = files()
        begin()
        doStep("start") { self.tap(self.button("Start Push")) }
        doStep("plus") { self.tap(self.button("Increase weight")) }
        guard at("log") else { return }
        mark("skip")
        tap(app.buttons["coach.skip"])
        pause(2)
        shot("after skip")
        gone()
        XCTAssertFalse(app.buttons["tab.workout"].exists, "the sample's workout is still going after Skip")
        same(before, "Skip")
        app.terminate()
        launch()
        pause(3)
        XCTAssertFalse(app.buttons["coach.start"].exists, "the walkthrough came back after Skip")
        same(before, "opening it after Skip")
    }

    /// From Settings: the list of topics, each of them doing what its steps say.
    func test3EveryTopic() {
        launch()
        let before = files()
        openFromSettings()
        guard card("coach.ready") else { return fail("Settings did not open the list of topics") }
        shot("topics")

        topic("basics") {
            workout()
        }
        topic("workout") {
            doStep("warmup") { self.tap(self.any("Fill warm-up ramp")) }
            // A step that only shows something goes on from a tap anywhere, too.
            look("number", anywhere: true)
            look("place")
            look("rest", optional: true)
            doStep("drop") { self.tap(self.button("Drop set")) }
            look("card")
        }
        topic("history") {
            doStep("history") { self.tap(self.app.buttons["tab.history"]) }
            doStep("days") { self.tap(self.loggedDay()) }
            look("edit")
            look("plan")
        }
        topic("progress") {
            doStep("progress") { self.tap(self.app.buttons["tab.progress"]) }
            doStep("lift") { self.tapTile("lift") }
            doStep("slide") { self.drag(self.chart, from: 0.8, by: -160, velocity: 260) }
            doStep("period") { self.drag(self.any("Period"), from: 0.4, by: 165, velocity: 300) }
            look("goal")
        }
        // The seeded log has core classes in it, so the list offers them.
        topic("classes") {
            doStep("class.solidCore") {
                XCTAssertTrue(self.button("S 50").exists, "class.solidCore shows another class's card")
                self.tap(self.button("Log class"))
            }
        }
        // Skip in a topic goes back to the list.
        mark("walk skip a topic")
        tap(app.buttons["coach.topic.history"])
        if at("history") { tap(app.buttons["coach.skip"]) }
        guard card("coach.ready") else { return fail("Skip in a topic did not go back to the list") }
        mark("walk topic beyond")
        tap(app.buttons["coach.topic.beyond"])
        guard card("coach.beyond.next") else { return fail("no card about the Apple Watch and widgets") }
        shot("beyond")
        tap(app.buttons["coach.beyond.next"])
        guard card("coach.ready") else { return fail("no list after the Apple Watch card") }
        shot("all topics done")

        leaveFromTopics()
        same(before, "the whole walkthrough")
        // The user's own pinned tile answers the same tap.
        tap(app.buttons["tab.progress"])
        pause(1.5)
        tapTile(nil)
        XCTAssertTrue(chart.waitForExistence(timeout: 5), "a pinned tile did not open its chart")
        app.terminate()
    }

    /// Someone who only ever presses Next still gets through every topic.
    func test4NextOnly() {
        launch()
        let before = files()
        openFromSettings()
        for (name, least) in [("basics", 5), ("workout", 5), ("history", 4), ("progress", 4), ("classes", 1)] {
            guard card("coach.ready") else { return fail("no list of topics before \(name)") }
            mark("next topic \(name)")
            tap(app.buttons["coach.topic.\(name)"])
            var seen: [String] = []
            let end = Date().addingTimeInterval(150)
            while Date() < end, !app.buttons["coach.ready"].exists {
                let next = app.buttons["coach.next"]
                guard next.waitForExistence(timeout: 14) else {
                    if app.buttons["coach.ready"].exists { break }
                    fail("no Next after \(seen.last ?? "the start of \(name)")"); break
                }
                let id = stepShown() ?? "?"
                seen.append(id)
                shot("next \(id)")
                bubble(id)
                mark("next \(id)")
                tap(next)
                // The next step's title takes its place.
                let deadline = Date().addingTimeInterval(8)
                while Date() < deadline, stepShown() == id { pause(0.2) }
                if stepShown() == id { fail("Next did nothing on \(id)"); break }
            }
            log("steps of \(name) passed with Next: \(seen.joined(separator: ", "))")
            XCTAssertGreaterThanOrEqual(seen.count, least, "Next went through too few steps of \(name)")
        }
        guard card("coach.ready") else { return fail("Next never got back to the list") }
        leaveFromTopics()
        same(before, "the walkthrough with Next alone")
        app.terminate()
    }

    /// A new phone: setup tapped through with Continue, its last page starts the practice workout, and after that it is
    /// two taps to the user's own empty app.
    func test5FromSetup() {
        app.terminate()
        guard let home = self.home() else { return fail("found none of the app's files") }
        empty(home)
        app.launch()
        let go = app.buttons["Continue"]
        guard go.waitForExistence(timeout: 30) else { return fail("no setup on a new phone") }
        pause(2)
        for _ in 0..<10 where go.exists { tap(go); pause(0.9) }
        shot("setup last page")
        mark("walk from setup")
        tap(app.buttons["Start"])
        guard title("start").waitForExistence(timeout: 12) else { return fail("setup did not start the practice workout") }
        let before = files(home)
        workout()
        guard card("coach.ready") else { return fail("no list of topics after the practice workout") }
        shot("topics on a new phone")
        XCTAssertFalse(app.buttons["coach.topic.basics"].exists, "the list offers the workout that was just done")
        leaveFromTopics()
        XCTAssertFalse(app.buttons["tab.workout"].exists, "the sample's workout is still going after the tutorial")
        same(before, "the tutorial on a new phone", home)
        app.terminate()
    }

    /// Setup's own movements, for a film: a pick on every page, Back and on again, the import and out of it.
    func test6SetupPages() {
        app.terminate()
        guard let home = self.home() else { return fail("found none of the app's files") }
        empty(home)
        app.launch()
        guard app.buttons["Continue"].waitForExistence(timeout: 30) else { return fail("no setup on a new phone") }
        pause(2)
        func press(_ label: String, _ step: String) {
            // Lower choices of a long page lie behind Continue on a small phone.
            for _ in 0..<4 where !["Continue", "Start"].contains(label) && button(label).frame.midY > app.frame.height - 110 {
                app.swipeUp(velocity: .slow)
                pause(0.4)
            }
            for _ in 0..<4 where !["Continue", "Start", "Back"].contains(label) && button(label).frame.minY < 70 {
                app.swipeDown(velocity: .slow)
                pause(0.4)
            }
            mark("setup \(step)")
            tap(button(label))
            pause(1.2)
            shot("setup \(step)")
        }
        press("Import with AI", "picks AI")
        press("Continue", "opens the import")
        press("Back", "leaves the import")
        press("Start fresh", "picks fresh")
        press("Continue", "to split")
        press("Brand new lifter", "picks beginner")
        press("Back", "back to welcome")
        press("Continue", "on to split")
        press("Continue", "to units and look")
        press("Kilograms", "picks kg")
        press("Light", "picks light")
        press("Pounds", "picks lb in light")
        press("Dark", "picks dark")
        press("Back", "back to split")
        press("Continue", "on to units and look")
        press("Continue", "to the last page")
        press("Skip the tutorial", "skips the tutorial")
        press("Start", "ends")
        XCTAssertTrue(app.buttons["tab.today"].waitForExistence(timeout: 10), "setup did not end on Today")
        pause(2)
        app.terminate()

        // The other way out: the suggested answers, then the walkthrough.
        guard let used = self.home() else { return fail("found none of the app's files after setup") }
        log("SETUP HOME \(used.lastPathComponent)\(used == home ? "" : ", first \(home.lastPathComponent)")")
        empty(used)
        app.launch()
        guard app.buttons["Continue"].waitForExistence(timeout: 30) else { return fail("no setup the second time") }
        pause(2)
        for _ in 0..<8 where app.buttons["Continue"].exists {
            tap(button("Continue"))
            pause(1)
        }
        press("Start", "ends in the walkthrough")
        XCTAssertTrue(title("start").waitForExistence(timeout: 12), "the practice workout did not start after setup")
        pause(2)
        app.terminate()
    }

    /// The app as on a phone it was never on.
    private func empty(_ home: URL) {
        let fm = FileManager.default
        for folder in ["Documents", "Library/Application Support/Dossier"] {
            let at = home.appendingPathComponent(folder)
            guard fm.fileExists(atPath: at.path) else { continue }
            do {
                for item in try fm.contentsOfDirectory(at: at, includingPropertiesForKeys: nil) { try fm.removeItem(at: item) }
            } catch {
                fail("could not empty \(folder): \(error)")
            }
        }
    }

    // MARK: Steps

    private func launch() {
        app.launch()
        if app.state == .notRunning { app.launch() }
        guard app.buttons["tab.today"].waitForExistence(timeout: 40) else { return fail("no tab bar after launch") }
        log("SCREEN \(Int(app.frame.width))x\(Int(app.frame.height))")
        pause(2.5)
    }

    private func openFromSettings() {
        // Run on its own, this is the phone's first launch: the walkthrough is already up.
        if app.buttons["coach.start"].exists { tap(app.buttons["coach.skip"]); pause(1.5) }
        tap(app.buttons["tab.settings"])
        pause(1.2)
        let page = button("Help and tips")
        // At the largest text sizes this page is many screens long.
        for _ in 0..<30 where !page.exists || page.frame.midY > app.frame.height * 0.82 {
            app.swipeUp(velocity: .slow)
            pause(0.4)
        }
        log("Help and tips at \(page.exists ? "\(page.frame)" : "nowhere")")
        tap(page)
        pause(1.2)
        shot("help and tips")
        mark("walk open from settings")
        tap(button("Tutorial"))
    }

    /// A class on the first card.
    private func pickClass(_ kind: String) {
        let chip = button(kind)
        guard chip.exists else { return fail("no \(kind) on the first card") }
        // At the largest text sizes the card's words scroll above its buttons, and the choices are at their end.
        for _ in 0..<6 where chip.frame.midY > app.buttons["coach.start"].frame.minY - 20 {
            app.swipeUp(velocity: .slow)
            pause(0.4)
        }
        if !chip.isSelected { mark("class \(kind)"); tap(chip); pause(0.8) }
        XCTAssertTrue(chip.isSelected, "\(kind) is not picked")
        shot("class picked")
    }

    /// The practice workout, from Start to its summary.
    private func workout() {
        doStep("start") { self.tap(self.button("Start Push")) }
        doStep("plus") { self.tap(self.button("Increase weight")) }
        doStep("log") { self.tap(self.button("Log set")) }
        doStep("swipe") { self.drag(self.any("workout.exercise"), from: 0.75, by: -170) }
        doStep("finish") { self.tap(self.button("Finish workout")) }
        doStep("summary") { self.tap(self.small("Close")) }
    }

    /// One topic off the list, its steps, and the list again with that topic ticked.
    private func topic(_ name: String, _ steps: () -> Void) {
        let row = app.buttons["coach.topic.\(name)"]
        guard card("coach.ready"), row.exists else { return fail("\(name) is not on the list of topics") }
        mark("walk topic \(name)")
        tap(row)
        steps()
        guard card("coach.ready") else { return fail("no list of topics after \(name)") }
        XCTAssertEqual(row.value as? String, "Done", "\(name) has no tick after it was done")
        shot("list after \(name)")
    }

    /// Off the list, past the last card, and back in the user's own app.
    private func leaveFromTopics() {
        mark("walk ready")
        tap(app.buttons["coach.ready"])
        guard card("coach.done") else { return fail("no last card") }
        shot("done")
        mark("walk done")
        tap(app.buttons["coach.done"])
        pause(2.2)
        shot("back in the app")
        gone()
        XCTAssertTrue(app.buttons["tab.today"].isSelected, "the walkthrough did not end on Today")
    }

    private func begin() {
        mark("walk begin")
        tap(app.buttons["coach.start"])
    }

    private func card(_ id: String) -> Bool {
        let button = app.buttons[id]
        guard button.waitForExistence(timeout: 12) else { return false }
        pause(1)
        XCTAssertTrue(app.frame.insetBy(dx: -1, dy: -1).contains(button.frame), "\(id) is off screen at \(button.frame)")
        return true
    }

    /// The step on screen, by its title's identifier.
    private func stepShown() -> String? {
        let titles = app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH 'coach.'"))
        guard titles.count > 0 else { return nil }
        // Read in one go: between a look and a second one the title can give way to the next step's, which is no failure.
        guard let first = try? titles.element(boundBy: 0).snapshot() else { return nil }
        return String(first.identifier.dropFirst(6))
    }

    private func title(_ id: String) -> XCUIElement { app.staticTexts["coach.\(id)"] }

    /// Waits for a step and takes its picture once the highlight has landed.
    private func at(_ id: String, wait: Double = 12) -> Bool {
        guard title(id).waitForExistence(timeout: wait) else {
            fail("step \(id) never came up (showing: \(stepShown() ?? "none"))")
            return false
        }
        pause(1)
        shot(id)
        bubble(id)
        return true
    }

    private func doStep(_ id: String, _ act: () -> Void) {
        guard at(id) else { return }
        mark("walk \(id)")
        act()
        let deadline = Date().addingTimeInterval(4)
        while Date() < deadline, title(id).exists { pause(0.15) }
        if title(id).exists {
            fail("doing step \(id) did not count")
            if app.buttons["coach.next"].waitForExistence(timeout: 10) { tap(app.buttons["coach.next"]) }
        }
    }

    /// A step that only shows something: Next, or a tap `anywhere` (here on its own words).
    private func look(_ id: String, optional: Bool = false, anywhere: Bool = false) {
        if optional, !title(id).waitForExistence(timeout: 6) { return log("step \(id) left out") }
        guard at(id) else { return }
        mark("walk \(id)")
        guard anywhere else { return tap(app.buttons["coach.next"]) }
        tap(title(id))
        pause(1.5)
        XCTAssertFalse(title(id).exists, "a tap on the words of \(id) did not go on")
    }

    /// The whole bubble is on screen, buttons included.
    private func bubble(_ id: String) {
        let screen = app.frame.insetBy(dx: -1, dy: -1)
        for e in [title(id), app.buttons["coach.skip"]] where e.exists {
            XCTAssertTrue(screen.contains(e.frame), "step \(id): \(e.identifier) is off screen at \(e.frame)")
            XCTAssertGreaterThan(e.frame.height, 12, "step \(id): \(e.identifier) is squeezed")
        }
    }

    /// Nothing of the walkthrough is left on screen.
    private func gone() {
        for id in ["coach.start", "coach.ready", "coach.skip", "coach.next", "coach.done"] {
            XCTAssertFalse(app.buttons[id].exists, "\(id) is still there after the walkthrough")
        }
        XCTAssertTrue(app.buttons["tab.today"].exists, "no tab bar after the walkthrough")
        // Touches reach the app again.
        let settings = app.buttons["tab.settings"]
        if settings.exists, !settings.isSelected {
            let was = app.buttons["tab.today"].isSelected
            tap(settings)
            pause(1)
            XCTAssertTrue(settings.isSelected, "taps don't reach the app after the walkthrough")
            if was { tap(app.buttons["tab.today"]); pause(1) }
        }
    }

    // MARK: Fingers

    private func button(_ label: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] %@", label)).firstMatch
    }

    /// The button itself, never the card's backdrop, which has the same label and covers the screen.
    private func small(_ label: String) -> XCUIElement {
        let all = app.buttons.matching(NSPredicate(format: "label ==[c] %@", label))
        for i in 0..<min(all.count, 6) {
            let e = all.element(boundBy: i)
            if e.exists, e.frame.height < app.frame.height * 0.5, e.frame.width > 80 { return e }
        }
        return all.firstMatch
    }

    private func any(_ name: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ OR label == %@", name, name)).firstMatch
    }

    private var chart: XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS ' workouts, '")).firstMatch
    }

    /// A day with a workout that isn't the one already open.
    private func loggedDay() -> XCUIElement {
        let days = app.buttons.matching(NSPredicate(
            format: "(label ENDSWITH ', Push' OR label ENDSWITH ', Pull' OR label ENDSWITH ', Legs') AND selected == false"))
        return days.firstMatch
    }

    /// The pinned tile, with a quick tap; a longer one only to tell a dead tile from one that wants a slower finger.
    private func tapTile(_ step: String?) {
        // The list has a row for the same exercise, as wide as the screen.
        let named = app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] 'Bench'"))
        let tile = (0..<min(named.count, 6)).map { named.element(boundBy: $0) }
            .first { $0.exists && $0.frame.width < app.frame.width * 0.6 } ?? named.firstMatch
        log("pinned tile at \(tile.exists ? "\(tile.frame)" : "nowhere")")
        tap(tile)
        pause(1.5)
        guard step.map({ title($0).exists }) ?? !chart.exists, tile.exists else { return }
        log("a quick tap did not open the pinned tile")
        tile.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.12)
        pause(1.5)
        log("a 0.12 s press \(step.map({ title($0).exists }) ?? !chart.exists ? "did not either" : "did")")
    }

    /// Touches go in by place: the highlighted control sits under the walkthrough's window, which XCTest takes for
    /// something in the way.
    private func tap(_ e: XCUIElement) {
        guard e.exists else { return fail("nothing to tap: \(e)") }
        e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    private func drag(_ e: XCUIElement, from: CGFloat, by: CGFloat, velocity: CGFloat = 700) {
        guard e.exists else { return fail("nothing to drag: \(e)") }
        let start = e.coordinate(withNormalizedOffset: CGVector(dx: from, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: by, dy: 0)),
                    withVelocity: XCUIGestureVelocity(rawValue: velocity), thenHoldForDuration: 0.05)
    }

    // MARK: Files

    /// The app's own folder: the one the log was put in, or, emptied by an earlier test, the one with the app's settings.
    private func home() -> URL? {
        let fm = FileManager.default
        let apps = URL(fileURLWithPath: NSHomeDirectory()).resolvingSymlinksInPath().deletingLastPathComponent()
        let all = (try? fm.contentsOfDirectory(at: apps, includingPropertiesForKeys: nil)) ?? []
        // The one written last: a simulator can still hold the folder of an app installed before.
        let own = all.compactMap { home -> (URL, Date)? in
            let written = ["Documents/Dossier log.txt", "Library/Application Support/Dossier"].compactMap {
                (try? fm.attributesOfItem(atPath: home.appendingPathComponent($0).path))?[.modificationDate] as? Date
            }
            return written.max().map { (home, $0) }
        }
        return own.max { $0.1 < $1.1 }?.0
    }

    /// Every file the app keeps, and the copy it hands its widgets. The simulator's apps share one folder on the Mac, so
    /// the test can read them straight from the disk.
    private func files(_ known: URL? = nil) -> [String: Data] {
        guard let home = known ?? self.home() else { return [:] }
        let fm = FileManager.default
        let apps = home.deletingLastPathComponent()
        var out: [String: Data] = [:]
        func add(_ folder: URL, _ name: String) {
            guard let walk = fm.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey]) else { return }
            for case let file as URL in walk where (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
                out[name + String(file.path.dropFirst(folder.path.count))] = try? Data(contentsOf: file)
            }
        }
        add(home.appendingPathComponent("Documents"), "Documents")
        add(home.appendingPathComponent("Library/Application Support/Dossier"), "Dossier")
        let shared = apps.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Shared/AppGroup")
        for group in (try? fm.contentsOfDirectory(at: shared, includingPropertiesForKeys: nil)) ?? [] {
            for file in (try? fm.contentsOfDirectory(at: group, includingPropertiesForKeys: nil)) ?? []
            where file.pathExtension == "json" {
                out["widgets/" + file.lastPathComponent] = try? Data(contentsOf: file)
            }
        }
        return out
    }

    /// Byte for byte what it was. Two files may be written again with the same in them: the settings, which gain the note
    /// that the walkthrough has been seen, and the widgets' copy, which says when it was made.
    private func same(_ before: [String: Data], _ after: String, _ home: URL? = nil) {
        // The widgets' copy is written a second behind the app.
        pause(1.5)
        let now = files(home)
        if home == nil { XCTAssertNotNil(now["Documents/Dossier log.txt"], "the log is gone after \(after)") }
        for name in Set(before.keys).union(now.keys).sorted() where before[name] != now[name] {
            if name.hasSuffix("prefs.json"), let was = entries(before[name]), let new = entries(now[name]) {
                // The app writes every setting; the seeded file names a few. None that was there may differ.
                let changed = was.keys.filter { $0 != "tutorialSeen" && (was[$0] as? NSObject) != (new[$0] as? NSObject) }
                if !changed.isEmpty { XCTFail("\(after) changed the settings \(changed.sorted())") }
                continue
            }
            if name.hasPrefix("widgets/"), var was = entries(before[name]), var new = entries(now[name]) {
                was["updated"] = nil
                new["updated"] = nil
                if was as NSDictionary == new as NSDictionary { continue }
            }
            XCTFail("\(after) changed \(name): \(before[name]?.count ?? -1) bytes, now \(now[name]?.count ?? -1)")
        }
        log("files after \(after): \(now.count) checked, log \(now["Documents/Dossier log.txt"]?.count ?? 0) bytes")
    }

    private func entries(_ data: Data?) -> [String: Any]? {
        data.flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }
    }

    // MARK: Reporting

    private func pause(_ s: Double) { Thread.sleep(forTimeInterval: s) }

    private func log(_ text: String) { print("QA \(text)") }

    private func mark(_ name: String) {
        log(String(format: "MARK %@ %.3f", name.replacingOccurrences(of: " ", with: "_"), Date().timeIntervalSince1970))
    }

    private func fail(_ what: String) {
        XCTFail("WALKTHROUGH: \(what)")
        log("BROKEN \(what)")
        shot("broken")
        for line in app.debugDescription.split(separator: "\n")
            .filter({ $0.contains("Button") || $0.contains("StaticText") }).prefix(80) {
            log("  " + String(line.trimmingCharacters(in: .whitespaces).prefix(170)))
        }
    }

    private func shot(_ name: String) {
        let path = "/tmp/launchtour/shots/walk-\(String(format: "%02d", Self.shots))-\(name.replacingOccurrences(of: " ", with: "-")).png"
        Self.shots += 1
        try? FileManager.default.createDirectory(atPath: "/tmp/launchtour/shots", withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: path))
    }
}
