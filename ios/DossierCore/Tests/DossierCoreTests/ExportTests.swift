import XCTest
@testable import DossierCore

// The Markdown export in Export.swift.

private let s = defaultSettings

/// Across New Year: a light apartment day, then a day with a pair, bodyweight, max, a shorthand line, a duration
/// and a note.
private let exportLog = """
12/20
Push
Bench-225-5/215-8/
Pull ups-8/7/

12/28
Push (light, apartment)
Bench-190-5/
Incline db-60s-8/60s-8/

1/2
Push
Bench-225-6/215-8/
Incline db (flat)-65s-8/
Pull ups-10/9/
Leg press-max-10/
Cable row-3x8-10/
Plank-60s/
felt heavy
"""

final class ExportDatesTests: XCTestCase {
    private func ymd(_ d: Date) -> [Int] {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return [c.year!, c.month!, c.day!]
    }

    func testAcrossAYearBoundary() {
        let doc = parseDoc(exportLog)
        XCTAssertEqual(entryDates(doc, local(2026, 1, 5)).map(ymd), [[2025, 12, 20], [2025, 12, 28], [2026, 1, 2]])
    }

    func testNewestInTheFutureStartsOneYearBack() {
        let doc = parseDoc(exportLog)
        XCTAssertEqual(entryDates(doc, local(2026, 1, 1)).map(ymd), [[2024, 12, 20], [2024, 12, 28], [2025, 1, 2]])
        XCTAssertEqual(entryDates(doc, local(2026, 1, 2)).last.map(ymd), [2026, 1, 2], "today counts as today")
    }

    func testSeveralYearsAndEmpty() {
        let doc = parseDoc("3/1\nPush\nBench-200-5/\n\n12/1\nPush\nBench-200-5/\n\n2/1\nPush\nBench-200-5/\n\n11/1\nPush\nBench-200-5/\n")
        XCTAssertEqual(entryDates(doc, local(2026, 12, 2)).map(ymd),
                       [[2025, 3, 1], [2025, 12, 1], [2026, 2, 1], [2026, 11, 1]])
        XCTAssertEqual(entryDates(parseDoc(""), local(2026, 12, 2)), [])
    }

    func testAMistypedDateDoesNotShiftOlderYears() {
        // 3/9 then 3/5: one backwards step inside a month is not a new year.
        let doc = parseDoc("3/1\nPush\nBench-200-5/\n\n3/9\nPush\nBench-200-5/\n\n3/5\nPush\nBench-200-5/\n")
        XCTAssertEqual(entryDates(doc, local(2026, 12, 2)).map { ymd($0)[0] }, [2026, 2026, 2026])
    }
}

final class ExportTextTests: XCTestCase {
    private let now = local(2026, 1, 5, 9)
    private var text: String { readableExport(parseDoc(exportLog), s, now) }

    func testHeaderAndGuide() {
        let lines = text.components(separatedBy: "\n")
        XCTAssertEqual(lines[0], "# Training log")
        XCTAssertEqual(lines[2], "Exported Mon, Jan 5, 2026 · 3 workouts from Sat, Dec 20, 2025 to Fri, Jan 2, 2026 · weights in lb")
        XCTAssertTrue(lines[4].hasPrefix("How to read this: each workout lists its exercises in order, one set per entry as weight × reps."))
        XCTAssertTrue(lines[4].contains("Apartment (a small apartment gym with limited equipment), Home (training at home"))
        XCTAssertTrue(readableExport(parseDoc(exportLog), s, now, units: "kg").contains("weights in kg"))
        XCTAssertFalse(text.contains("\u{2014}"), "no em dashes")
    }

    func testNewestWorkoutBlockExactly() {
        let expected = """
        ### Fri, Jan 2, 2026 · Push · Gym
        - Bench: 225×6, 215×8
        - Incline db (pair): 65×8
        - Pull ups: BW×10, BW×9
        - Leg press: max×10
        - Cable row: 3x8-10
        - Plank: 60 s
        - Note: felt heavy

        ### Sun, Dec 28, 2025 · Push · Light · Apartment
        - Bench: 190×5
        - Incline db (pair): 60×8, 60×8

        ### Sat, Dec 20, 2025 · Push · Gym
        - Bench: 225×5, 215×8
        - Pull ups: BW×8, BW×7

        """
        XCTAssertTrue(text.hasSuffix(expected), text)
        XCTAssertTrue(text.contains("## Workouts (newest first)\n\n### Fri, Jan 2"))
    }

    func testProgressTableUsesFullGymSessions() {
        let t = text
        XCTAssertTrue(t.contains("| Exercise | Sessions | First | Latest | Best set | Est. 1RM first → latest |\n| --- | --- | --- | --- | --- | --- |\n"))
        // Bench: the light apartment 190×5 session is left out of the reference.
        let row = t.components(separatedBy: "\n").first { $0.hasPrefix("| Bench |") }
        XCTAssertEqual(row, "| Bench | 2 | Dec 20: 215×8 | Jan 2: 215×8 | 215×8 | 274 → 274 |")
        XCTAssertTrue(t.contains("| Pull ups | 2 | Dec 20: BW×8 | Jan 2: BW×10 | BW×10 | – |"), t)
        XCTAssertTrue(t.contains("| Incline db | "), "name without the parenthetical")
        XCTAssertFalse(t.contains("(flat)"))
    }

    func testEmptyLog() {
        XCTAssertEqual(readableExport(parseDoc(""), s, now),
                       "# Training log\n\nExported Mon, Jan 5, 2026 · weights in lb\n\nNo workouts yet.\n")
    }

    func testAppWrittenNoteIsNotDoubled() {
        let text = "12/1\nPush\nBench-200-5/\nNote: Slower negatives\n"
        let out = readableExport(parseDoc(text), defaultSettings, local(2026, 12, 2))
        XCTAssertTrue(out.contains("- Note: Slower negatives\n"), out)
        XCTAssertFalse(out.contains("Note: Note:"), out)
    }
}
