import XCTest
@testable import DossierCore

final class PagingTests: XCTestCase {
    func testAnEdgePullFollowsTheFingerWithResistance() {
        XCTAssertEqual(edgePull(0, width: 400), 0)
        var last = 0.0
        for pull in stride(from: 10.0, through: 2000, by: 10) {
            let moved = edgePull(pull, width: 400)
            XCTAssertGreaterThan(moved, last)
            XCTAssertLessThan(moved, pull)
            XCTAssertLessThan(moved, 220)
            last = moved
        }
        XCTAssertEqual(edgePull(-120, width: 400), -edgePull(120, width: 400))
    }

    func testAPageCaughtPastTheEndStaysUnderTheFinger() {
        for pull in [-900.0, -120, -10, 10, 120, 900] {
            XCTAssertEqual(edgeReach(edgePull(pull, width: 400), width: 400), pull, accuracy: 1e-6)
        }
        XCTAssertEqual(edgeReach(0, width: 400), 0)
        XCTAssertTrue(edgeReach(400, width: 400).isFinite)
    }

    /// From a page at rest, where the page is where the finger is. `way`: the finger's, left below zero.
    private func turn(_ way: Double, _ speed: Double, released: Bool = true) -> Int {
        pageTurn(offset: way, travel: way, speed: speed, width: 400, released: released)
    }

    func testASlowShortDragStays() {
        XCTAssertEqual(turn(-40, -50), 0)
        XCTAssertEqual(turn(40, 50), 0)
    }

    func testAHalfDragTurns() {
        XCTAssertEqual(turn(-200, 0), 1)
        XCTAssertEqual(turn(200, 0), -1)
        // A finger that lifts off often drifts back a little.
        XCTAssertEqual(turn(-200, 30), 1)
    }

    func testAShortFlickTurns() {
        XCTAssertEqual(turn(-30, -900), 1)
        XCTAssertEqual(turn(30, 900), -1)
    }

    func testAFlickBackStays() {
        XCTAssertEqual(turn(-220, 1200), 0)
        XCTAssertEqual(turn(-220, 4000), 0)
        XCTAssertEqual(turn(220, -4000), 0)
    }

    func testACancelledDragStays() {
        XCTAssertEqual(turn(-300, 0, released: false), 0)
    }

    func testEveryFlickInARowCounts() {
        // The next page is still 120 points from its place when the finger catches it and flicks on.
        XCTAssertEqual(pageTurn(offset: 70, travel: -50, speed: -1500, width: 400), 1)
        XCTAssertEqual(pageTurn(offset: -70, travel: 50, speed: 1500, width: 400), -1)
        // Caught and flicked back: the page it came from.
        XCTAssertEqual(pageTurn(offset: 170, travel: 50, speed: 1500, width: 400), -1)
        // Caught and let go without a flick: it goes on landing.
        XCTAssertEqual(pageTurn(offset: 110, travel: -10, speed: 0, width: 400), 0)
        XCTAssertEqual(pageTurn(offset: 110, travel: -10, speed: -60, width: 400), 0)
    }

    func testAPageLandsFromTheFingersSpeedAndNeverRunsPast() {
        for left in [-400.0, -250, -40, -5, 5, 40, 250, 400, 560] {
            for speed in stride(from: -9000.0, through: 9000, by: 500) {
                let way = pageLanding(left: left, speed: speed, width: 400)
                XCTAssertTrue((24...36).contains(way.pace))
                let toward = -speed * (left < 0 ? -1 : 1)
                // As long as it has room enough, at exactly the speed it was let go with.
                if abs(speed) <= 4000, toward < 36 * abs(left) { XCTAssertEqual(way.speed, speed, accuracy: 1e-9) }
                guard toward >= 0 else { continue }
                var last = abs(left)
                for step in 0...120 {
                    let t = Double(step) / 240
                    let x = (left + (way.speed + way.pace * left) * t) * exp(-way.pace * t)
                    XCTAssertGreaterThanOrEqual(x * left, -1e-6)
                    XCTAssertLessThanOrEqual(abs(x), last + 1e-9)
                    last = abs(x)
                }
                XCTAssertLessThan(last, 0.5, "on its place within half a second")
            }
        }
    }

    private let mids: [Double] = [25, 85, 145, 205]

    func testAHeldRowStaysPutUntilItPassesTheNeighbour() {
        XCTAssertEqual(reorderDestination(mids: mids, from: 1, current: 1, center: 85 + 60), 1)
        XCTAssertEqual(reorderDestination(mids: mids, from: 1, current: 1, center: 152), 2)
    }

    func testARowCanTravelSeveralPlacesAtOnce() {
        XCTAssertEqual(reorderDestination(mids: mids, from: 0, current: 0, center: 230), 3)
        XCTAssertEqual(reorderDestination(mids: mids, from: 3, current: 3, center: 0), 0)
    }

    func testReversingNeedsTwelvePoints() {
        // Moved to 2 by passing 145 + 6. Coming back to 145 is not enough: it must pass 145 - 6.
        XCTAssertEqual(reorderDestination(mids: mids, from: 1, current: 2, center: 145), 2)
        XCTAssertEqual(reorderDestination(mids: mids, from: 1, current: 2, center: 138), 1)
    }

    func testReturningToTheStartRestoresTheOrder() {
        XCTAssertEqual(reorderDestination(mids: mids, from: 2, current: 0, center: 145), 2)
    }

    func testAnUnknownRowKeepsItsDestination() {
        XCTAssertEqual(reorderDestination(mids: mids, from: 9, current: 1, center: 0), 1)
    }

    /// A and D alone, B and C a superset.
    func testMoveUpAndDownGoPastAWholeSupersetAndStayInsideTheirOwn() {
        let ids = ["A", "B", "C", "D"], groups = [["B", "C"]]
        func moved(_ id: String, up: Bool) -> [String]? {
            shiftedPlace(of: id, in: ids, groups: groups, up: up).map { place in
                var out = ids.filter { $0 != id }
                out.insert(id, at: place)
                return out
            }
        }
        XCTAssertEqual(moved("A", up: false), ["B", "C", "A", "D"])
        XCTAssertEqual(moved("D", up: true), ["A", "D", "B", "C"])
        XCTAssertEqual(moved("B", up: false), ["A", "C", "B", "D"])
        XCTAssertEqual(moved("C", up: true), ["A", "C", "B", "D"])
        XCTAssertNil(moved("B", up: true))
        XCTAssertNil(moved("C", up: false))
        XCTAssertNil(moved("A", up: true))
        XCTAssertNil(moved("D", up: false))
        XCTAssertNil(moved("E", up: true))
        XCTAssertEqual(shiftedPlace(of: "A", in: ["A", "B"], groups: [], up: false), 1)
    }

    func testWorkoutTabSitsAfterTodayOnlyDuringASession() {
        XCTAssertEqual(tabOrder(sessionActive: false), ["today", "history", "progress", "settings"])
        XCTAssertEqual(tabOrder(sessionActive: true), ["today", "workout", "history", "progress", "settings"])
    }

    func testACardClosesWhereItWasHeading() {
        // Pulled a little and held still, it goes back; half way down, or flicked, it closes.
        XCTAssertFalse(cardCloses(pulled: 90, speed: 0, way: 700))
        XCTAssertTrue(cardCloses(pulled: 190, speed: 0, way: 700))
        XCTAssertTrue(cardCloses(pulled: 40, speed: 600, way: 700))
        // A short card has less far to go.
        XCTAssertTrue(cardCloses(pulled: 130, speed: 0, way: 250))
        // Pushed back up as it is let go, it stays, however far down it was.
        XCTAssertFalse(cardCloses(pulled: 260, speed: -500, way: 700))
        // A twitch is no pull.
        XCTAssertFalse(cardCloses(pulled: 12, speed: 2000, way: 250))
    }

    func testWhatIsLetGoStartsAtTheFingersSpeed() {
        for rate in stride(from: 0.5, through: 20.0, by: 0.5) {
            let curve = letGoCurve(rate: rate)
            XCTAssertEqual(curve.slope / curve.seconds, rate, accuracy: 0.001)
            XCTAssertLessThanOrEqual(curve.slope, 4)
        }
        // Held to what still looks like a slide.
        XCTAssertEqual(letGoCurve(rate: 90).seconds, 0.2)
        XCTAssertEqual(letGoCurve(rate: 90).slope, 4)
        // Standing still, or on its way back: from rest.
        for rate in [0, -5, .infinity, .nan] { XCTAssertEqual(letGoCurve(rate: rate).slope, 0) }
    }

    func testASwitchTurnsWithTheFinger() {
        var state = (isOn: false, from: 0.0)
        func move(_ points: [Double]) -> Bool {
            for x in points { state = switchSlide(isOn: state.isOn, from: state.from, across: x) }
            return state.isOn
        }
        XCTAssertFalse(move([8, 11]))
        XCTAssertTrue(move([14, 30, 42]))
        // Back again from the furthest point, without lifting.
        XCTAssertTrue(move([34]))
        XCTAssertFalse(move([29]))
        // Off already: further off changes nothing.
        XCTAssertFalse(move([-20, -40, -30]))
        XCTAssertTrue(move([-27]))
    }
}
