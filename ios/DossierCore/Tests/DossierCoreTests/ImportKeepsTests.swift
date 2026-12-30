@testable import DossierCore
import XCTest

/// What an export from another app says about a set comes along with it.
final class ImportKeepsTests: XCTestCase {
    private func log(_ csv: String, units: String = "lb") -> String { convertCSV(csv, units: units)?.log ?? "not read" }

    func testHevy() {
        XCTAssertEqual(log("""
        title,start_time,exercise_title,superset_id,exercise_notes,set_index,set_type,weight_lbs,reps,rpe
        Push,"3 Mar 2026, 18:00",Bench Press (Barbell),,"Seat 4 (new)",0,normal,185,8,8.5
        Push,"3 Mar 2026, 18:00",Bench Press (Barbell),,"Seat 4 (new)",1,dropset,135,6.5,
        Push,"3 Mar 2026, 18:00",Curl,0,,0,normal,60,10,
        Push,"3 Mar 2026, 18:00",Dip,0,,0,normal,,12,
        Push,"3 Mar 2026, 18:00",Lateral Raise,1,,0,normal,20,12,
        Push,"3 Mar 2026, 18:00",Assisted Pull Up,,,0,normal,-40,7.5,
        """), """
        3/3/26
        Push
        Barbell Bench Press (Seat 4 [new])-185-8 (@8.5; drop 135-6.5)/
        Superset:
        Curl-60-10/
        Dip-12/

        Lateral Raise-20-12/
        Assisted Pull Up-40-7.5/

        """)
    }

    func testStrongNotesAndWeightsWithTheirUnit() {
        XCTAssertEqual(log("""
        Date,Workout Name,Exercise Name,Set Order,Weight,Reps,Notes,Workout Notes,RPE
        2026-03-03 18:00:00,Push,Bench,1,"1,102.5",5,slow - 3s,Good day,9
        2026-03-03 18:00:00,Push,Bench,2,100,5,,Good day,
        2026-03-03 18:00:00,Push,Dip,1,0,5,belt,Good day,
        2026-03-03 18:00:00,Push,Dip,2,0,5,belt,Good day,
        """), "3/3/26\nPush\nBench-1102.5-5 (@9; slow - 3s)/100-5/\nDip (belt)-5/5/\nNote: Good day\n")
        let kilos = convertCSV("Date,Exercise,Weight,Reps\n2026-03-03,Bench,60 kg,5\n", units: "lb")
        XCTAssertEqual(kilos?.log, "3/3/26\nBench-60-5/\n")
        XCTAssertEqual(kilos?.units, "kg")
    }

    /// The app's own spreadsheet, taken in again: every set as it was.
    func testOwnSpreadsheet() throws {
        let own = """
        12/1/26
        Push
        Bench (warm-up)-95-10/135-5/
        Bench (belt)-235-8 (@8; drop 185-7, 145-6.5; paused)/235-failure/max-8/
        Incline DB-55s-10.5/55s-9/
        Banded Pull-red thick band-10/
        Plank-60s (drop 45s)/25-45s/
        Farmers Walk-70-40m/
        Dips-12 (drop bw-6)/10/

        12/3/26
        Pull (light, place: Hotel)
        Assisted Pull Ups-60-8/

        """
        let now = local(2026, 12, 18)
        guard case let .csv(csv)? = readXlsx(spreadsheetExport(parseDoc(own), defaultSettings, now)) else { return XCTFail("not a table") }
        let back = parseDoc(try XCTUnwrap(convertCSV(csv, units: "kg")).log), was = parseDoc(own)
        for (a, b) in zip(was.entries, back.entries) {
            XCTAssertEqual(exercisesOf(a, defaultSettings).map(\.key), exercisesOf(b, defaultSettings).map(\.key))
            XCTAssertEqual(exercisesOf(a, defaultSettings).map(\.sets), exercisesOf(b, defaultSettings).map(\.sets))
            XCTAssertEqual(exercisesOf(a, defaultSettings).map(\.rpes), exercisesOf(b, defaultSettings).map(\.rpes))
            XCTAssertEqual(tagsOf(a), tagsOf(b))
            XCTAssertEqual(a.dayKey, b.dayKey)
            XCTAssertEqual(warmups(a, "Bench", defaultSettings), warmups(b, "Bench", defaultSettings))
        }
        XCTAssertEqual(was.entries.count, back.entries.count)
        XCTAssertTrue(back.text.contains("belt; paused"), back.text)
    }

    /// A line of cardio with a number without end in it stopped the app as the file was compared with the log.
    func testCardioWithoutEnd() {
        let odd = "12/1/26\nPush\nBench-100-5/\n" + CardioEntry(activity: .walk, place: .indoor, minutes: 1e30).logText + "\n"
        XCTAssertTrue(mergeLogs("12/1/26\nPull\nRow-100-5/\n", odd, local(2026, 12, 18)).contains("Bench-100-5/"))
    }
}
