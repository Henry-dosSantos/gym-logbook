import XCTest
@testable import DossierCore

final class TypingTests: XCTestCase {
    func testASearchFindsWordsInAnyOrder() {
        XCTAssertTrue(nameHolds("Lat Pulldown", "pulldown lat"))
        XCTAssertTrue(nameHolds("Lat Pulldown", "pulldown "))
        XCTAssertTrue(nameHolds("Pull Up", "pull-up"))
        XCTAssertTrue(nameHolds("Pull-Up", "pull up"))
        XCTAssertTrue(nameHolds("Élévation latérale", "elev"))
        XCTAssertTrue(nameHolds("Bench Press", "  "))
        XCTAssertFalse(nameHolds("Bench Press", "bench row"))
    }

    func testReturnEndsANote() {
        let end = noteTyped(from: "grip slipped", to: "grip slipped\n")
        XCTAssertEqual(end?.text, "grip slipped")
        XCTAssertEqual(end?.done, true)
        // With the cursor in the middle, or nothing typed.
        XCTAssertEqual(noteTyped(from: "grip slipped", to: "grip\n slipped")?.done, true)
        XCTAssertEqual(noteTyped(from: "", to: "\n")?.done, true)
        XCTAssertNil(noteTyped(from: "gri", to: "grip"))
    }

    func testPastedLinesBecomeOne() {
        let pasted = noteTyped(from: "", to: "slept badly\nleft early")
        XCTAssertEqual(pasted?.text, "slept badly left early")
        XCTAssertEqual(pasted?.done, false)
        XCTAssertEqual(noteTyped(from: "a", to: "a\r\n")?.done, true)
    }
}
