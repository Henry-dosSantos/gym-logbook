import XCTest

/// Opens History on the next suggested day with `-qaPlanIcon <place> <symbol>` (DEBUG only) and saves a screenshot.
final class PlanIconQA: XCTestCase {
    func testShot() {
        let env = ProcessInfo.processInfo.environment
        let app = XCUIApplication()
        app.launchArguments = (env["QA_ARGS"] ?? "-qaPlanIcon title square.and.pencil").split(separator: " ").map(String.init)
        app.launch()
        sleep(8)
        let png = XCUIScreen.main.screenshot().pngRepresentation
        let name = env["QA_NAME"] ?? "shot"
        let path = "/tmp/planiconqa-\(name).png"
        do { try png.write(to: URL(fileURLWithPath: path)) } catch { print("QA write failed \(error)") }
        print("QA wrote \(path) \(png.count) bytes")
    }
}
