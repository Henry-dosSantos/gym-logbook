import XCTest

/// Everything of Dossier's outside its own screens, on an iPhone simulator (tools/WatchQA/pair.sh): links, Home Screen
/// quick actions, the Dynamic Island and Lock Screen timer, the rest notification, Apple Health and the widgets.
final class SystemQA: XCTestCase {
    private let app = XCUIApplication()
    private let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    private var n = 0

    override func setUp() { continueAfterFailure = true }

    private func check(_ ok: Bool, _ what: String) {
        print("QA \(ok ? "PASS" : "FAIL") phone: \(what)")
        if !ok { XCTFail(what); shot("fail") }
    }

    private func shot(_ name: String) {
        n += 1
        let dir = ProcessInfo.processInfo.environment["QA_SHOTS"] ?? "/tmp/pairqa/shots"
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: "\(dir)/phone-\(self.name.contains("test1") ? "timer" : self.name.contains("test3") ? "health" : self.name.contains("test4") ? "widgets" : "actions")-\(String(format: "%02d", n))-\(name).png"))
    }

    private func open(_ link: String) {
        XCUIDevice.shared.system.open(URL(string: "dossier://\(link)")!)
        let ask = home.buttons["Open"]
        if ask.waitForExistence(timeout: 2) { ask.tap() }
        sleep(2)
    }

    private func tab(_ id: String) -> XCUIElement {
        let byID = app.buttons["tab.\(id)"]
        return byID.exists ? byID : app.buttons.matching(NSPredicate(format: "label == %@", id.capitalized)).firstMatch
    }
    private func on(_ id: String) -> Bool { let t = tab(id); return t.waitForExistence(timeout: 5) && t.isSelected }

    private func beginning(_ label: String, in root: XCUIApplication? = nil) -> XCUIElement {
        (root ?? app).descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH[c] %@", label)).firstMatch
    }

    private func pullDownLockScreen() {
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.005))
            .press(forDuration: 0.1, thenDragTo: home.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.85)))
        sleep(2)
    }

    func test1LinksAndTimer() {
        app.launch()
        check(app.buttons["tab.today"].waitForExistence(timeout: 60), "opens")
        for id in ["history", "progress", "settings", "today"] { open(id); check(on(id), "link to \(id)") }
        open("start"); check(on("workout"), "Start link starts the workout"); shot("started")
        open("start"); sleep(2); check(on("workout"), "a second Start link stays in the workout with nothing logged")
        let log = app.buttons["Log set"]
        check(log.waitForExistence(timeout: 5), "Log set is there")
        log.tap()
        let allow = home.buttons["Allow"]
        if allow.waitForExistence(timeout: 6) { allow.tap(); print("QA notifications allowed") } else { print("QA no notification question") }
        XCUIDevice.shared.press(.home); sleep(3); shot("island-countdown")
        pullDownLockScreen(); shot("lockscreen-countdown")
        XCUIDevice.shared.press(.home)
        // Rest is 25 s in this run.
        for i in 0..<9 { sleep(3); if i >= 3 { shot("island-end-\(i)") } }
        pullDownLockScreen(); shot("lockscreen-after-rest")
        XCUIDevice.shared.press(.home); sleep(1)
        app.activate(); check(on("workout"), "back in the workout"); sleep(2)
        shot("back")
    }

    func test2QuickActions() {
        app.launch(); _ = app.buttons["tab.today"].waitForExistence(timeout: 60)
        for (title, id) in [("History", "history"), ("Progress", "progress"), ("Log cardio", "cardio"), ("Start ", "workout")] {
            for cold in [false, true] {
                if cold { app.terminate() } else { XCUIDevice.shared.press(.home) }
                sleep(2)
                let icon = home.icons["Dossier"].firstMatch
                if !icon.isHittable { XCUIDevice.shared.press(.home); sleep(1); home.swipeLeft(); sleep(1) }
                guard icon.waitForExistence(timeout: 5) else { check(false, "the icon is on the Home Screen"); return }
                icon.press(forDuration: 1.3)
                // Its second line is part of the label.
                let item = home.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
                guard item.waitForExistence(timeout: 5) else { check(false, "quick action \(title) is listed"); continue }
                if title == "History", !cold { shot("quick-actions") }
                item.tap()
                _ = app.wait(for: .runningForeground, timeout: 20)
                _ = app.buttons["tab.today"].waitForExistence(timeout: 30); sleep(2)
                check(id == "cardio" ? app.staticTexts["Cardio"].waitForExistence(timeout: 5) : on(id), "quick action \(title)\(cold ? ", app closed" : "")")
            }
        }
    }

    func test3Health() {
        app.launch(); _ = app.buttons["tab.today"].waitForExistence(timeout: 60)
        open("settings")
        let row = beginning("Apple Health")
        for _ in 0..<6 where !(row.exists && row.isHittable) { app.swipeUp(velocity: .slow) }
        guard row.exists else { check(false, "Apple Health is in Settings"); return }
        row.tap(); sleep(2)
        let toggle = app.switches["Save workouts to Health"].firstMatch
        (toggle.exists ? toggle : beginning("Save workouts to Health")).tap()
        sleep(4); shot("health-ask")
        for root in [app, XCUIApplication(bundleIdentifier: "com.apple.HealthPrivacyService"), home] {
            let all = root.descendants(matching: .any)
                .matching(NSPredicate(format: "label BEGINSWITH 'Select All' OR label BEGINSWITH 'Turn On All'")).firstMatch
            guard all.waitForExistence(timeout: 4) else { continue }
            all.tap(); sleep(1); shot("health-picked")
            let allow = root.buttons["Allow"]
            if allow.waitForExistence(timeout: 3) { allow.tap() }
            break
        }
        sleep(3); shot("health-on")
        open("start")
        check(on("workout"), "back to the workout from Settings")
        // Nothing logged is no workout: Finish would only leave it.
        let log = app.buttons["Log set"]
        guard log.waitForExistence(timeout: 10) else { check(false, "Log set is there"); return }
        log.tap()
        let allow = home.buttons["Allow"]
        if allow.waitForExistence(timeout: 8) { allow.tap() }
        sleep(3)
        let finish = app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] 'Finish'")).firstMatch
        guard finish.waitForExistence(timeout: 5) else { check(false, "Finish is there"); return }
        finish.tap(); sleep(3); shot("finish-asked")
        // Sets left to do: a card asks first.
        let sure = app.buttons.matching(NSPredicate(format: "label BEGINSWITH[c] 'Finish'")).allElementsBoundByIndex.last { $0.isHittable }
        sure?.tap(); sleep(5); shot("finished")
        let close = app.buttons.matching(NSPredicate(format: "label == 'Close'")).allElementsBoundByIndex
            .filter { $0.isHittable && $0.frame.width < 300 }.first
        close?.tap(); sleep(2)
        open("settings")
        check(beginning("Last saved").waitForExistence(timeout: 5), "the finished workout was saved to Apple Health")
        shot("health-saved")
    }

    func test4Widgets() {
        XCUIDevice.shared.press(.home); sleep(1); XCUIDevice.shared.press(.home); sleep(1)
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72)).press(forDuration: 2.2); sleep(1)
        let edit = home.buttons["Edit"]
        if edit.waitForExistence(timeout: 3) { edit.tap() }
        for name in ["Add Widget", "Add widget"] where home.buttons[name].waitForExistence(timeout: 3) { home.buttons[name].tap(); break }
        sleep(2)
        let search = home.searchFields.firstMatch
        guard search.waitForExistence(timeout: 5) else { print("QA SKIP widgets: no widget gallery"); shot("widget-none"); return }
        search.tap(); search.typeText("Dossier"); sleep(2); shot("widget-search")
        let mine = home.cells.matching(NSPredicate(format: "label CONTAINS 'Dossier'")).firstMatch
        (mine.exists ? mine : beginning("Dossier", in: home)).tap(); sleep(3)
        for i in 1...9 { shot("widget-\(i)"); home.swipeLeft(); sleep(1) }
        for _ in 1...8 { home.swipeRight() }
        let add = home.buttons.matching(NSPredicate(format: "label CONTAINS 'Add Widget'")).firstMatch
        guard add.waitForExistence(timeout: 3) else { print("QA SKIP widgets: no Add Widget"); return }
        add.tap(); sleep(2)
        if home.buttons["Done"].exists { home.buttons["Done"].tap() } else { XCUIDevice.shared.press(.home) }
        sleep(4); shot("widget-on-home")
    }
}
