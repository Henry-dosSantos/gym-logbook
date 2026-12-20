import XCTest

/// Opens the finish summary with `-qaSummary` (DEBUG only) and prints a screenshot as base64 to the test log.
final class SummaryQA: XCTestCase {
    func testShot() {
        let env = ProcessInfo.processInfo.environment
        let app = XCUIApplication()
        app.launchArguments = (env["QA_ARGS"] ?? "-qaSummary").split(separator: " ").map(String.init)
        app.launch()
        sleep(9)
        let png = XCUIScreen.main.screenshot().pngRepresentation
        let name = env["QA_NAME"] ?? "shot"
        let path = "/tmp/summaryqa-\(name).png"
        do { try png.write(to: URL(fileURLWithPath: path)) } catch {
            print("QA write failed \(error); QAB64 \(png.base64EncodedString())")
        }
        print("QA wrote \(path) \(png.count) bytes; Close exists=\(app.buttons["Close"].exists)")
    }
}
