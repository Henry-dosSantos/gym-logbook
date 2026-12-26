import XCTest
@testable import DossierCore

final class NumberEntryTests: XCTestCase {
    private func typed(_ start: String, _ keys: String) -> NumberEntry {
        var entry = NumberEntry(start)
        for key in keys {
            switch key {
            case ".": entry.press(.point)
            case ":": entry.press(.colon)
            case "<": entry.press(.delete)
            default: entry.press(.digit(Int(String(key))!))
            }
        }
        return entry
    }

    func testOpensOnItsNumberAndTheFirstKeyReplacesIt() {
        XCTAssertEqual(NumberEntry("385").text, "385")
        XCTAssertTrue(NumberEntry("385").fresh)
        XCTAssertEqual(typed("385", "4").text, "4")
        XCTAssertEqual(typed("385", "405").text, "405")
        XCTAssertFalse(typed("385", "4").fresh)
        XCTAssertEqual(typed("Max", "95").text, "95")
    }

    func testDelete() {
        XCTAssertEqual(typed("385", "<").text, "")
        XCTAssertEqual(typed("385", "405<").text, "40")
        XCTAssertEqual(typed("385", "4<<<").text, "")
        XCTAssertEqual(typed("Max", "<").text, "")
        XCTAssertEqual(typed("385", "<").start, "385")
    }

    func testDecimals() {
        XCTAssertEqual(typed("60", "62.5").text, "62.5")
        XCTAssertEqual(typed("60", ".5").text, "0.5")
        XCTAssertEqual(typed("60", "62.5.1").text, "62.51")
        XCTAssertEqual(typed("60", "62.555").text, "62.55")
    }

    func testNoZeroInFrontAndNoEndlessNumber() {
        XCTAssertEqual(typed("", "05").text, "5")
        XCTAssertEqual(typed("", "00").text, "0")
        XCTAssertEqual(typed("", "1234567").text, "12345")
    }

    func testAPace() {
        XCTAssertEqual(typed("9:00", "8:30").text, "8:30")
        XCTAssertEqual(typed("9:00", ":").text, "")
        XCTAssertEqual(typed("9:00", "8::305").text, "8:30")
        XCTAssertEqual(typed("9:00", "8:3.").text, "8:3")
        XCTAssertEqual(typed("9:00", "0:45").text, "0:45")
    }

    func testANumberPutInIsReplacedByTheNextKey() {
        var entry = typed("385", "40")
        entry.put("405")
        XCTAssertEqual(entry.text, "405")
        entry.press(.digit(3))
        XCTAssertEqual(entry.text, "3")
        entry.select()
        entry.press(.digit(9))
        XCTAssertEqual(entry.text, "9")
    }
}
