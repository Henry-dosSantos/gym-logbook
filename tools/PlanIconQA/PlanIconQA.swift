import XCTest

/// Opens History on the next suggested day with `-qaPlanIcon` (DEBUG only) and saves a screenshot. With QA_TAP set,
/// taps the button with that label first (the plan shortcut), screenshots the plan editor, then drags its grabber
/// down and screenshots again to show it closed.
final class PlanIconQA: XCTestCase {
    func testShot() {
        let env = ProcessInfo.processInfo.environment
        let app = XCUIApplication()
        app.launchArguments = (env["QA_ARGS"] ?? "-qaPlanIcon").split(separator: " ").map(String.init)
        app.launch()
        sleep(8)
        let name = env["QA_NAME"] ?? "shot"
        save(name)
        guard let tap = env["QA_TAP"], !tap.isEmpty else { return }
        let button = app.buttons.matching(NSPredicate(format: "label ==[c] %@", tap)).firstMatch
        guard button.waitForExistence(timeout: 4) else { print("QA MISSING button \(tap)"); return }
        button.tap()
        sleep(2)
        save(name + "-open")
        let grabber = app.buttons["Dismiss"]
        guard grabber.exists, grabber.isHittable else { print("QA MISSING grabber"); return }
        let start = grabber.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 500)))
        sleep(2)
        print("QA after drag: tab bar hittable=\(app.buttons["tab.today"].isHittable)")
        save(name + "-closed")
    }

    private func save(_ name: String) {
        let png = XCUIScreen.main.screenshot().pngRepresentation
        let path = "/tmp/planiconqa-\(name).png"
        do { try png.write(to: URL(fileURLWithPath: path)) } catch { print("QA write failed \(error)") }
        print("QA wrote \(path) \(png.count) bytes")
    }
}
