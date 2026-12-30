import XCTest
@testable import DossierCore

// The log as an Excel workbook (Spreadsheet.swift), read back by the app's own reader and importer.

final class SpreadsheetTests: XCTestCase {
    private let log = """
    12/17/26
    Legs
    RDLs (warm-up)-225-5/
    RDLs-405-4/405-3 (@9)/385-3/
    Curls-60s-10/
    Plank-60s/
    Cable row-3x8-10
    {cardio}{"activity":"walk","distance":1.6,"distanceUnit":"mi","minutes":32,"place":"outdoor"}
    """

    private func rows(_ text: String, units: String = "lb") -> [SheetRow] {
        spreadsheetRows(parseDoc(text), defaultSettings, local(2026, 12, 18), scale: WeightScale(from: "lb", to: units))
    }

    func testOneRowForEachSet() {
        let sets = rows(log)
        let rdls = sets.filter { $0.exercise == "RDLs" }
        XCTAssertEqual(rdls.map(\.type), ["Warm-up", nil, nil, nil])
        XCTAssertEqual(rdls.map(\.set), [1, 1, 2, 3])
        XCTAssertEqual(rdls.map(\.weight), [.number(225), .number(405), .number(405), .number(385)])
        XCTAssertEqual(rdls.map(\.reps), [.number(5), .number(4), .number(3), .number(3)])
        XCTAssertEqual(rdls.map(\.rpe), [nil, nil, 9, nil])
        XCTAssertEqual(sets.first { $0.exercise == "Curls" }?.perHand, true)
        XCTAssertEqual(sets.first { $0.exercise == "Plank" }?.seconds, 60)
        let short = sets.first { $0.exercise == "Cable Row" }
        XCTAssertNotNil(short?.notes)
        XCTAssertNil(short?.set)
        let walk = sets.last
        XCTAssertEqual(walk?.exercise, "Outdoor Walk")
        XCTAssertEqual(walk?.seconds, 1920)
        XCTAssertEqual(walk?.distance, 1.6)
    }

    func testSameNamedWorkoutsOnOneDayStaySeparate() throws {
        let two = "12/17/26\nPush\nBench-100-5/100-4/\n\n12/17/26 #2\nPush\nBench-95-8/\n"
        let data = spreadsheetExport(parseDoc(two), defaultSettings, local(2026, 12, 18))
        guard case let .csv(csv)? = readXlsx(data) else { return XCTFail("not a table") }
        let back = try XCTUnwrap(convertCSV(csv, units: "lb"))
        XCTAssertEqual(back.workouts, 2)
        XCTAssertEqual(back.log, two)
    }

    func testReadsBackAsATable() throws {
        let data = spreadsheetExport(parseDoc(log), defaultSettings, local(2026, 12, 18))
        XCTAssertTrue(looksLikeZip(data))
        guard case let .csv(csv)? = readXlsx(data) else { return XCTFail("not a table") }
        XCTAssertTrue(csv.hasPrefix("Date,Workout,Exercise,Set,Weight (lb),Reps,Set type,Per hand,Seconds"), csv)
        XCTAssertTrue(csv.contains("2026-12-17 00:00,Legs,RDLs,1,405,4"), csv)
        let back = try XCTUnwrap(convertCSV(csv, units: "kg"))
        XCTAssertEqual(back.units, "lb")
        XCTAssertTrue(back.unitKnown)
        XCTAssertTrue(back.log.contains("RDLs-405-4/405-3 (@9)/385-3/"), back.log)
        XCTAssertTrue(back.log.contains("{cardio}"), back.log)
    }

    func testOddCharactersAndAnEmptyLog() {
        let odd = spreadsheetExport(parseDoc("12/17/26\nLegs & <Core>\nCurls-20-5 (a \"b\" \u{1} & c)/"), defaultSettings,
                                    local(2026, 12, 18))
        guard case let .csv(csv)? = readXlsx(odd) else { return XCTFail("not a table") }
        XCTAssertFalse(csv.contains("\u{1}"))
        let empty = spreadsheetExport(parseDoc(""), defaultSettings, local(2026, 12, 18))
        XCTAssertEqual(readXlsx(empty), .csv("Date,Workout,Exercise,Set,Weight (lb),Reps\n"))
    }
}
