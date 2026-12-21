import XCTest

/// Fast page flicks in every direction, alone and back to back. The app (built with `inject.py`) writes one line per
/// slide to Documents/pageqa.log: how many frames the page moved over and the largest single-frame step.
final class PageQA: XCTestCase {
    private func flick(_ app: XCUIApplication, left: Bool, speed: Double = 3200, from: Double = 0.85, to: Double = 0.15,
                       y: Double = 0.13) {
        let a = app.coordinate(withNormalizedOffset: .init(dx: left ? from : 1 - from, dy: y))
        let b = app.coordinate(withNormalizedOffset: .init(dx: left ? to : 1 - to, dy: y))
        a.press(forDuration: 0.01, thenDragTo: b, withVelocity: .init(rawValue: speed), thenHoldForDuration: 0)
    }

    private func run(_ mode: String, pages: Int) {
        let app = XCUIApplication()
        app.launchArguments = ["-pageQA", mode]
        app.launch()
        sleep(4)
        print("QA \(mode) single flicks forward then back at \(Date().timeIntervalSince1970)")
        for _ in 1..<pages { flick(app, left: true); usleep(900_000) }
        for _ in 1..<pages { flick(app, left: false); usleep(900_000) }
        print("QA \(mode) short fast flicks")
        for _ in 1..<pages { flick(app, left: true, speed: 2600, from: 0.6, to: 0.42); usleep(900_000) }
        for _ in 1..<pages { flick(app, left: false, speed: 2600, from: 0.6, to: 0.42); usleep(900_000) }
        print("QA \(mode) back to back")
        for _ in 1..<pages { flick(app, left: true) }
        sleep(1)
        for _ in 1..<pages { flick(app, left: false) }
        sleep(1)
        print("QA \(mode) very fast")
        for _ in 1..<pages { flick(app, left: true, speed: 9000); usleep(900_000) }
        for _ in 1..<pages { flick(app, left: false, speed: 9000); usleep(900_000) }
        sleep(2)
    }

    /// Only the flicks that slid with no frames: short quick ones and very fast ones.
    func testFast() {
        let app = XCUIApplication()
        app.launchArguments = ["-pageQA", "rest"]
        app.launch()
        sleep(4)
        for _ in 1..<3 { flick(app, left: true, speed: 2600, from: 0.6, to: 0.42); usleep(900_000) }
        for _ in 1..<3 { flick(app, left: false, speed: 9000); usleep(900_000) }
        sleep(1)
    }

    func testRest() { run("rest", pages: 4) }
    func testWorkout() { run("training", pages: 5) }
}
