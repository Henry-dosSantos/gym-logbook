import XCTest
@testable import DossierCore

/// The rest ring turned by a finger.
final class RestTurnTests: XCTestCase {
    func testOnlyTouchedChangesNothing() {
        var turn = RestTurn(left: 94, lap: 180)
        turn.turn(by: 0.01)
        XCTAssertNil(turn.seconds)
        XCTAssertEqual(turn.rounds, 94.0 / 180 + 0.01, accuracy: 1e-9)
    }

    func testStepsOfFifteen() {
        var turn = RestTurn(left: 90, lap: 180)
        turn.turn(by: 0.05)
        XCTAssertEqual(turn.seconds, 105)
        turn.turn(by: 0.45)
        XCTAssertEqual(turn.seconds, 180)
        XCTAssertEqual(turn.rounds, 1, accuracy: 1e-9)
        // Back to where it began is a time too, once it has moved.
        turn.turn(by: -0.4)
        turn.turn(by: -0.1)
        XCTAssertEqual(turn.seconds, 90)
    }

    /// The finger's place jumps from +0.5 to −0.5 at the bottom.
    func testTheShortWayRound() {
        var turn = RestTurn(left: 90, lap: 180)
        turn.turn(by: -0.9)
        XCTAssertEqual(turn.rounds, 0.6, accuracy: 1e-9)
    }

    func testEnds() {
        var turn = RestTurn(left: 60, lap: 120)
        for _ in 0..<8 { turn.turn(by: -0.25) }
        XCTAssertEqual(turn.seconds, 15)
        for _ in 0..<100 { turn.turn(by: 0.4) }
        XCTAssertEqual(turn.seconds, 1800)
        // With less than 15 seconds left it doesn't jump up by itself.
        var last = RestTurn(left: 6, lap: 120)
        last.turn(by: -0.1)
        XCTAssertNil(last.seconds)
        XCTAssertEqual(last.rounds, 0.05, accuracy: 1e-9)
    }

    func testTheWholeRest() {
        XCTAssertEqual(RestTurn.length(of: 90, left: 88.6, turnedTo: 180), 180)
        XCTAssertEqual(RestTurn.length(of: 180, left: 60, turnedTo: 90), 210)
        XCTAssertEqual(RestTurn.length(of: 20, left: 19, turnedTo: 15), 15)
    }
}
