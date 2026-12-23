import XCTest

final class TmpQA: XCTestCase {
    let app = XCUIApplication()
    var env: [String: String] { ProcessInfo.processInfo.environment }
    override func setUp() { continueAfterFailure = true }

    func mark(_ name: String) { print(String(format: "QA MARK %.3f %@", Date().timeIntervalSince1970, name.replacingOccurrences(of: " ", with: "_"))) }
    func shot(_ name: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(env["QA_SHOTS"] ?? "/tmp")/\(env["QA_PREFIX"] ?? "x")-\(name).png"))
    }
    func wait(_ s: Double) { usleep(UInt32(s * 1_000_000)) }
    func pt(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y))
    }
    func drag(_ name: String, _ from: CGFloat, _ to: CGFloat, _ v: CGFloat) {
        let w = app.frame.width
        mark(name)
        pt(w * 0.52, from).press(forDuration: 0.02, thenDragTo: pt(w * 0.62, to), withVelocity: XCUIGestureVelocity(v), thenHoldForDuration: 0.05)
        wait(1.3)
    }
    func tap(_ name: String, _ e: XCUIElement) {
        guard e.waitForExistence(timeout: 5) else { print("QA MISSING \(name)"); return }
        let f = e.frame; mark(name); pt(f.midX, f.midY).tap(); wait(1.6)
    }
    func btn(_ label: String) -> XCUIElement {
        let q = app.buttons.matching(NSPredicate(format: "label ==[c] %@", label))
        return q.allElementsBoundByIndex.first { $0.isHittable } ?? q.firstMatch
    }
    func type(_ name: String, _ text: String) {
        guard app.keyboards.firstMatch.waitForExistence(timeout: 8) else { print("QA MISSING keyboard \(name)"); shot("nokeys-\(name)"); return }
        for c in text { mark("\(name) \(c)"); app.typeText(String(c)); wait(0.9) }
    }
    func page(_ n: String, _ prompt: String, _ word: String, _ clear: String) {
        let h = app.frame.height
        shot("\(n)-top")
        drag("\(n) slow fold", h * 0.75, h * 0.75 - 130, 220)
        shot("\(n)-folded")
        drag("\(n) slow unfold", h * 0.5, h * 0.5 + 170, 220)
        drag("\(n) flick fold", h * 0.8, h * 0.4, 1800)
        app.swipeUp(velocity: .fast); wait(1)
        shot("\(n)-deep")
        tap("\(n) magnifier", btn("Search"))
        if !app.keyboards.firstMatch.exists { wait(5) }
        shot("\(n)-open")
        type(n, word)
        shot("\(n)-typed")
        tap("\(n) clear", btn(clear))
        type("\(n) again", String(word.prefix(2)))
        drag("\(n) fold with words", h * 0.45, h * 0.45 - 130, 300)
        shot("\(n)-dot")
        tap("\(n) magnifier second", btn("Search"))
        shot("\(n)-second")
        tap("\(n) clear second", btn(clear))
        drag("\(n) keyboard away", h * 0.4, h * 0.4 + 60, 300)
    }
    func testSearch() {
        app.launch()
        XCTAssert(app.buttons["tab.settings"].waitForExistence(timeout: 120))
        wait(4)
        app.buttons["tab.settings"].tap(); wait(2)
        page("settings", "Search settings", "rest", "Clear")
        app.buttons["tab.progress"].tap(); wait(2)
        page("progress", "Search exercises", "row", "Clear search")
        tap("filters open", btn("Filters")); tap("filter upper", btn("Upper")); tap("filters done", btn("Done"))
        let h = app.frame.height
        shot("filtered")
        drag("filtered fold", h * 0.75, h * 0.75 - 130, 300)
        shot("filtered-folded")
        drag("filtered unfold", h * 0.5, h * 0.5 + 170, 300)
        tap("filters cleared", btn("Clear filters"))
        tap("pins card", btn("Pin exercises"))
        let f = app.textFields.matching(NSPredicate(format: "placeholderValue CONTAINS 'Search'")).allElementsBoundByIndex.last { $0.isHittable }
        if let f { tap("pins field", f); type("pins", "row"); shot("pins-typed"); tap("pins clear", btn("Clear search")) } else { print("QA MISSING pins field") }
    }
}
