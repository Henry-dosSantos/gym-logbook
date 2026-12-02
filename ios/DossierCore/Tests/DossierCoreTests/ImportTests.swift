import XCTest
@testable import DossierCore

private let now = local(2026, 12, 2, 18)
private let cal = Calendar.current

private let log = """
11/24
Push
Bench-285-4/270-5/245-9/
Incline db-100s-6/95s-8/

11/26
Pull
Pull ups-10/9/
Rows-180-8/

11/30
Push
Bench-285-4/270-5/245-8/
Incline db-100s-6/100s-6/
Squat-315-5/
"""

final class ImportTests: XCTestCase {
    func testSummarizeSmallLog() {
        let s = summarize(log, now, calendar: cal)
        XCTAssertEqual(s.workouts, 3)
        XCTAssertEqual(s.first, local(2026, 11, 24))
        XCTAssertEqual(s.last, local(2026, 11, 30))
        XCTAssertEqual(s.exercises, 5)
        XCTAssertEqual(s.top.count, 3)
        XCTAssertEqual(Set(s.top.prefix(2)), ["Bench", "Incline db"])
    }

    func testSummarizeEmptyAndNoWorkouts() {
        let empty = LogSummary(workouts: 0, first: nil, last: nil, exercises: 0, top: [])
        XCTAssertEqual(summarize("", now, calendar: cal), empty)
        XCTAssertEqual(summarize("just some words\nand more", now, calendar: cal), empty)
    }

    func testSummarizeYearBoundary() {
        let text = "12/28\nPush\nBench-200-5/\n\n1/2\nPull\nRows-100-8/\n"
        let s = summarize(text, local(2026, 1, 15), calendar: cal)
        XCTAssertEqual(s.workouts, 2)
        XCTAssertEqual(s.first, local(2025, 12, 28))
        XCTAssertEqual(s.last, local(2026, 1, 2))
    }

    func testCRLFAndCR() {
        XCTAssertEqual(cleanImportedText(Data("11/24\r\nPush\r\nBench-285-4/\r".utf8)), "11/24\nPush\nBench-285-4/\n")
    }

    func testUTF8BOM() {
        let data = Data([0xEF, 0xBB, 0xBF]) + Data("11/24\nPush\n".utf8)
        XCTAssertEqual(cleanImportedText(data), "11/24\nPush\n")
    }

    func testUTF16WithBOM() {
        let le = Data([0xFF, 0xFE]) + "11/24\r\nPush\r\n".data(using: .utf16LittleEndian)!
        let be = Data([0xFE, 0xFF]) + "11/24\r\nPush\r\n".data(using: .utf16BigEndian)!
        XCTAssertEqual(cleanImportedText(le), "11/24\nPush\n")
        XCTAssertEqual(cleanImportedText(be), "11/24\nPush\n")
    }

    func testUTF16WithoutBOM() {
        XCTAssertEqual(cleanImportedText("11/24\nPush\n".data(using: .utf16LittleEndian)!), "11/24\nPush\n")
    }

    func testLatin1Fallback() {
        // 0xE9 alone is not valid UTF-8.
        XCTAssertEqual(cleanImportedText(Data([0x43, 0x61, 0x66, 0xE9])), "Café")
    }

    func testEmpty() {
        XCTAssertEqual(cleanImportedText(Data()), "")
    }

    func testPastedTextIsNormalisedToo() {
        XCTAssertEqual(normalizeImportedText("\u{FEFF}1/2\r\nPush\r"), "1/2\nPush\n")
    }

    func testCleanedLogSummarizes() {
        let data = Data([0xEF, 0xBB, 0xBF]) + Data(log.replacingOccurrences(of: "\n", with: "\r\n").utf8)
        XCTAssertEqual(summarize(cleanImportedText(data)!, now, calendar: cal).workouts, 3)
    }
}
