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

    /// Until build 45 a bout came back without its incline, speed, pace and resistance, and "Indoor Row" as a timed set.
    func testCardioComesBackWhole() throws {
        var walk = CardioEntry(activity: .walk, place: .indoor, minutes: 32.4, incline: 6.5, speed: 3.5, speedUnit: "mph",
                               distance: 1.89, distanceUnit: "mi")
        var bouts = [
            walk,
            CardioEntry(activity: .jog, place: .outdoor, minutes: 25, milePaceSeconds: 510, distance: 3.1, distanceUnit: "mi"),
            CardioEntry(activity: .jog, place: .indoor, minutes: 25, speed: 10.5, speedUnit: "km/h", distance: 4.375,
                        distanceUnit: "km", kmPaceSeconds: 343),
            CardioEntry(activity: .row, place: .indoor, minutes: 8, paceSeconds: 125, resistance: 5),
            CardioEntry(activity: .cycling, place: .indoor, minutes: 30, resistance: 12, cadence: 85),
            CardioEntry(activity: .stairClimber, place: .indoor, minutes: 9.5, resistance: 7),
            CardioEntry(activity: .elliptical, place: .indoor, minutes: 5),
            CardioEntry(activity: .other, place: .outdoor, minutes: 20, classType: "Boxing"),
            CardioEntry(activity: .other, place: .indoor, minutes: 60, sport: "Capoeira"),
            CardioEntry(activity: .solidCore, place: .indoor, minutes: 50, classType: "F 50 \u{00B7} Core + lower + upper",
                        avgHeartRate: 132, maxHeartRate: 168),
            CardioEntry(activity: .pilates, place: .indoor, minutes: 50, classType: "Reformer", level: "1.5", maxHeartRate: 150),
            CardioEntry(activity: .pilates, place: .indoor, minutes: 45, level: "All levels", avgHeartRate: 120),
        ]
        let classes = bouts.indices.filter { bouts[$0].activity.isClass }
        bouts[classes[0]].startTime = "18:00"
        bouts[classes[0]].heartRateZones = [HeartZone(from: nil, seconds: 250), HeartZone(from: 118, seconds: 725),
                                            HeartZone(from: 151, seconds: 0), HeartZone(from: 168, seconds: 4205)]
        bouts[classes[1]].startTime = "06:05"
        func back(_ change: (String) -> String = { $0 }) throws -> [CardioEntry] {
            let text = "12/17/26\nLegs\nRDLs-405-4/\n" + bouts.map(\.logText).joined(separator: "\n") + "\n"
            guard case let .csv(csv)? = readXlsx(spreadsheetExport(parseDoc(text), defaultSettings, local(2026, 12, 18)))
            else { XCTFail("not a table"); return [] }
            let read = try XCTUnwrap(convertCSV(change(csv), units: "lb"))
            XCTAssertFalse(read.log.contains("Note"), read.log)
            return parseDoc(read.log).entries.flatMap(cardioEntries)
        }
        let same = try back()
        XCTAssertEqual(same.count, bouts.count)
        for (a, b) in zip(same, bouts) { XCTAssertEqual(a, b) }
        // Minutes and miles changed in the file count, and the rest stays.
        bouts = [walk]
        (walk.minutes, walk.distance) = (40, 2.5)
        XCTAssertEqual(try back { $0.replacingOccurrences(of: ",1944,1.89,", with: ",2400,2.5,") }, [walk])
    }

    /// Somebody's own words behind a time are no bout.
    func testAPlanksNoteStaysANote() throws {
        let csv = "Date,Exercise,Reps,Seconds,Notes\n2026-12-17,Plank,,60,easy \u{00B7} 1 min\n2026-12-17,Side plank,,45,felt good\n"
        let back = try XCTUnwrap(convertCSV(csv, units: "lb"))
        XCTAssertFalse(back.log.contains("{cardio}"), back.log)
        XCTAssertTrue(back.log.contains("easy"), back.log)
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
