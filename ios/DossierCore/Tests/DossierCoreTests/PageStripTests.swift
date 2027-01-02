import XCTest
@testable import DossierCore

final class PageStripTests: XCTestCase {
    private func strip(_ day: Int) -> PageStrip<Int> {
        var strip = PageStrip<Int>()
        strip.replace(with: day)
        return strip
    }

    func testALaterPageLiesToTheRightAndAnEarlierOneToTheLeft() {
        var later = strip(25)
        XCTAssertTrue(later.turn(to: 27, forward: true, drawn: 0))
        XCTAssertEqual(later.pages.map(\.place), [0, 1])
        XCTAssertEqual(later.current?.key, 27)
        var earlier = strip(25)
        XCTAssertTrue(earlier.turn(to: 11, forward: false, drawn: 0))
        XCTAssertEqual(earlier.place, -1)
        XCTAssertFalse(earlier.turn(to: 11, forward: false, drawn: -0.5))
    }

    func testAPageStillInSightIsGoneBackToAsTheSamePage() {
        var s = strip(25)
        let first = s.current?.id
        _ = s.turn(to: 26, forward: true, drawn: 0)
        XCTAssertTrue(s.turn(to: 25, forward: false, drawn: 0.4))
        XCTAssertEqual(s.current?.id, first)
        XCTAssertEqual(s.pages.count, 2)
    }

    func testAPickDuringASlideGoesRightBehindWhatIsInSight() {
        var s = strip(25)
        _ = s.turn(to: 26, forward: true, drawn: 0)
        _ = s.turn(to: 24, forward: false, drawn: 0.4)
        XCTAssertEqual(s.pages.map(\.place), [0, 1, -1])
        XCTAssertEqual(s.current?.key, 24)
    }

    func testAPageOpenedFromElsewhereStandsAlone() {
        var s = strip(25)
        _ = s.turn(to: 26, forward: true, drawn: 0)
        s.replace(with: 3, elsewhere: true)
        XCTAssertEqual(s.pages.map(\.key), [3])
        XCTAssertEqual(s.place, 2)
        XCTAssertEqual(s.current?.key, 3)
    }

    func testAPageThatNeverCameIntoSightIsLeftOut() {
        var s = strip(25)
        _ = s.turn(to: 26, forward: true, drawn: 0)
        _ = s.turn(to: 27, forward: true, drawn: 0.01)
        XCTAssertEqual(s.pages.map(\.key), [25, 27])
        XCTAssertEqual(s.place, 1)
    }

    /// Any picks at any moment: the pages lie side by side with none missing, no two in one place, never far to go.
    func testPagesNeverLeaveAGap() {
        var random = SystemRandomNumberGenerator()
        for _ in 0..<300 {
            var s = strip(15)
            var drawn = 0.0
            for _ in 0..<40 {
                let day = Int.random(in: 1...31, using: &random)
                let from = s.current!.key
                _ = s.turn(to: day, forward: day > from, drawn: drawn)
                XCTAssertEqual(s.current?.key, day)
                let places = s.pages.map(\.place).sorted()
                XCTAssertEqual(places, Array(places[0]...places[places.count - 1]))
                XCTAssertLessThanOrEqual(Double(places[0]), drawn + 0.03)
                XCTAssertGreaterThanOrEqual(Double(places[places.count - 1]), drawn - 0.03)
                XCTAssertLessThan(abs(Double(s.place) - drawn), 2)
                let part = Double.random(in: 0...1, using: &random)
                drawn += (Double(s.place) - drawn) * part
                if part > 0.9 {
                    drawn = Double(s.place)
                    s.settle()
                    XCTAssertEqual(s.pages.count, 1)
                }
            }
        }
    }
}
