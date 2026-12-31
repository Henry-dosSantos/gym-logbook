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

    func testASlowShortDragCancels() {
        XCTAssertFalse(pageCommits(travel: 40, velocity: 50, width: 400))
    }

    func testAHalfDragCommits() {
        XCTAssertTrue(pageCommits(travel: 200, velocity: 0, width: 400))
    }

    func testAShortFlickCommits() {
        XCTAssertTrue(pageCommits(travel: 30, velocity: 900, width: 400))
    }

    func testAReversedFlickCancels() {
        XCTAssertFalse(pageCommits(travel: 220, velocity: -1200, width: 400))
    }

    func testDraggingBackPastTheStartNeverCommits() {
        XCTAssertFalse(pageCommits(travel: -20, velocity: 3000, width: 400))
    }

    func testACancelledGestureNeverCommits() {
        XCTAssertFalse(pageCommits(travel: 300, velocity: 0, width: 400, released: false))
    }

    func testAFlickSettlesFasterThanASlowRelease() {
        let flick = pageSettleSpeed(progress: 0.4, commit: true, velocity: 1500, width: 400, duration: 0.28)
        let slow = pageSettleSpeed(progress: 0.4, commit: true, velocity: 50, width: 400, duration: 0.28)
        XCTAssertGreaterThan(flick, slow)
    }

    func testSettleTimeStaysWithinBounds() {
        for progress in stride(from: 0.05, through: 0.95, by: 0.1) {
            for velocity in [-3000.0, -200, 0, 200, 3000] {
                for commit in [true, false] {
                    let speed = pageSettleSpeed(progress: progress, commit: commit, velocity: velocity,
                                                width: 400, duration: 0.28)
                    let fraction = commit ? 1 - progress : progress
                    let seconds = 0.28 * fraction / speed
                    XCTAssertGreaterThanOrEqual(speed, 0.4)
                    XCTAssertLessThanOrEqual(speed, 2.5)
                    XCTAssertLessThanOrEqual(seconds, 0.42 + 1e-9, "p \(progress) v \(velocity)")
                }
            }
        }
    }

    func testNothingLeftToSettleIsNeutral() {
        XCTAssertEqual(pageSettleSpeed(progress: 1, commit: true, velocity: 500, width: 400, duration: 0.28), 1)
        XCTAssertEqual(pageSettleSpeed(progress: 0, commit: false, velocity: 500, width: 400, duration: 0.28), 1)
    }

    func testTheSettleFactorCountsOnlyWhatIsLeft() {
        // A flick that dragged 75% of a 0.3 s animator must still take 0.24 s to land, not a quarter of that.
        let factor = pageSettleFactor(seconds: 0.24, duration: 0.3, fractionComplete: 0.75, commit: true)
        XCTAssertEqual(factor * 0.3 * 0.25, 0.24, accuracy: 1e-9)
        let back = pageSettleFactor(seconds: 0.3, duration: 0.3, fractionComplete: 0.2, commit: false)
        XCTAssertEqual(back * 0.3 * 0.2, 0.3, accuracy: 1e-9)
        XCTAssertTrue(pageSettleFactor(seconds: 0.24, duration: 0.3, fractionComplete: 1, commit: true).isFinite)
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

    func testSpringSettleIsQuickAndFollowsTheFinger() {
        let flick = pageSettleDuration(progress: 0.3, commit: true, velocity: 2500, width: 400)
        let still = pageSettleDuration(progress: 0.6, commit: true, velocity: 0, width: 400)
        XCTAssertLessThan(flick, still)
        XCTAssertEqual(still, 0.34, accuracy: 1e-9)
        for p in stride(from: 0.0, through: 1.0, by: 0.1) {
            for v in [-3000.0, 0, 3000] {
                for c in [true, false] {
                    let d = pageSettleDuration(progress: p, commit: c, velocity: v, width: 400)
                    XCTAssertGreaterThanOrEqual(d, 0.2)
                    XCTAssertLessThanOrEqual(d, 0.34)
                    XCTAssertGreaterThanOrEqual(pageSettleVelocity(progress: p, commit: c, velocity: v, width: 400), 0)
                }
            }
        }
        XCTAssertEqual(pageSettleVelocity(progress: 0.5, commit: true, velocity: 400, width: 400), 2, accuracy: 1e-9)
        XCTAssertEqual(pageSettleVelocity(progress: 0.5, commit: true, velocity: -400, width: 400), 0)
    }

    func testFastFlickStillSlides() {
        // A quick swipe from History to Home: far from the end, very fast. The page must still be seen moving.
        XCTAssertGreaterThanOrEqual(pageSettleDuration(progress: 0.05, commit: true, velocity: 6000, width: 400), 0.24)
        XCTAssertLessThanOrEqual(pageSettleVelocity(progress: 0.05, commit: true, velocity: 6000, width: 400), 6)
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
