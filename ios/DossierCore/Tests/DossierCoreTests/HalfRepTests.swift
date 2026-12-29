import XCTest
@testable import DossierCore

// Half reps (8.5): set by hold-and-drag on the reps tile, written to the log as "185-8.5", read back unchanged.

final class HalfRepTests: XCTestCase {
    private let s = defaultSettings

    func testLogTextAndWords() {
        let set = SetInput(weight: .number(185), count: 8.5)
        XCTAssertEqual(set.logText, "185-8.5")
        XCTAssertEqual(set.repsText, "8.5")
        XCTAssertEqual(set.repsPhrase, "8.5 reps")
        XCTAssertEqual(set.reps, 8)
        XCTAssertEqual(SetInput(weight: nil, count: 12.5).logText, "12.5")
        XCTAssertEqual(SetInput(weight: .number(185), reps: 8).logText, "185-8")
    }

    func testWholeRepEditsClearTheHalf() {
        var set = SetInput(weight: .number(185), count: 8.5)
        set.reps = 9
        XCTAssertEqual(set.count, 9)
        XCTAssertEqual(set.logText, "185-9")
    }

    func testLoggedHalfRepReadsBack() throws {
        let now = local(2026, 12, 20, 18)
        let text = logSet("12/20/26\nPush\n", "Bench", SetInput(weight: .number(185), count: 8.5), s, now)
        XCTAssertTrue(text.contains("Bench-185-8.5/"), text)
        let set = try XCTUnwrap(parseDoc(text).entries.last?.lines.compactMap(\.sets).first?.first)
        XCTAssertEqual(set.reps, 8.5)
        XCTAssertEqual(SetInput(set), SetInput(weight: .number(185), count: 8.5))
    }

    /// Every count that can be typed: 1 to `mostReps`.
    func testAnyCountReadsBack() throws {
        let now = local(2026, 12, 20, 18), band = try XCTUnwrap(Band(color: nil, thickness: .medium).map(Weight.band))
        for count in Array(stride(from: 1.0, through: 130, by: 0.5)) + [150, 185, 200, 225.5, 500, mostReps] {
            for weight in [nil, .number(45), .number(500), .max, band] as [Weight?] {
                let set = SetInput(weight: weight, count: count)
                let text = logSet("12/20/26\nPush\n", "Jump Rope", set, s, now)
                let read = try XCTUnwrap(parseDoc(text).entries.last?.lines.compactMap(\.sets).first?.first, text)
                XCTAssertEqual(SetInput(read), set, text)
            }
        }
    }

    func testProgressKeepsTheHalf() {
        let doc = parseDoc("12/1/26\nPush\nBench-185-8.5/\n\n12/8/26\nPull\nPull ups-10.5/9/\n")
        let pts = progressPoints(doc, s, "bench", local(2026, 12, 20))
        XCTAssertEqual(pts.first?.best, SetInput(weight: .number(185), count: 8.5))
        XCTAssertEqual(pts.first?.oneRm ?? 0, estimate1RM(185, 8.5) ?? -1, accuracy: 0.001)
        XCTAssertEqual(repsPoints(doc, s, "pull ups", local(2026, 12, 20)).map(\.reps), [10.5])
    }

    func testPrefillCarriesTheHalfFromLastTime() {
        let doc = parseDoc("12/1/26\nPush\nBench-185-8.5/185-8/\n")
        let next = prefill(doc, s, "Bench", today: [], local(2026, 12, 20, 18))
        XCTAssertEqual(next.count, 8.5)
    }

    func testDragStepsAreHalves() {
        XCTAssertEqual(dragAdjustedValue(start: 8, steps: 1, increment: 0.5, lower: 1, upper: 100), 8.5)
        XCTAssertEqual(dragAdjustedValue(start: 8, steps: 2, increment: 0.5, lower: 1, upper: 100), 9)
        XCTAssertEqual(dragAdjustedValue(start: 8.5, steps: -1, increment: 0.5, lower: 1, upper: 100), 8)
        XCTAssertEqual(dragAdjustedValue(start: 1, steps: -3, increment: 0.5, lower: 1, upper: 100), 1)
    }

    func testPlanCodableKeepsTheHalfAndOldPlansStillDecode() throws {
        let set = SetInput(weight: .number(185), count: 8.5)
        let data = try JSONEncoder().encode(set)
        XCTAssertEqual(try JSONDecoder().decode(SetInput.self, from: data), set)
        let whole = try JSONEncoder().encode(SetInput(weight: .number(185), reps: 8))
        XCTAssertTrue(String(decoding: whole, as: UTF8.self).contains("\"reps\":8"))
        let old = Data(#"{"weight":185,"reps":8}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(SetInput.self, from: old), SetInput(weight: .number(185), reps: 8))
    }
}
