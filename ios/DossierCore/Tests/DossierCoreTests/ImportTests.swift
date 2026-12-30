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

    func testWorkoutsByMonth() {
        let text = "3/4/2024\nPush\nBench-200-5/\n\n3/20/2024\nPull\nRows-100-8/\n\n1/2/2026\nPull\nRows-100-8/\n"
        let years = summarize(text, now, calendar: cal).years
        // The empty year between keeps its row.
        XCTAssertEqual(years.map(\.year), [2024, 2025, 2026])
        XCTAssertEqual(years.map(\.total), [2, 0, 1])
        XCTAssertEqual(years[0].months, [0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0])
        XCTAssertEqual(years[2].months.first, 1)
        XCTAssertEqual(summarize("", now, calendar: cal).years, [])
    }

    func testAMistypedYearAddsOneRowNotHundreds() {
        let years = workoutYears([local(1026, 3, 1), local(2025, 3, 1), local(2026, 3, 1)], calendar: cal)
        XCTAssertEqual(years.map(\.year), [1026, 2025, 2026])
    }

    func testWhatACopyHolds() {
        // Saved on the morning of January 2: the last workout is last year's.
        let copy = summarizeCopy("12/28\nPush\nBench-200-5/\n\n12/30\nPull - tired\nRows-100-8/\n",
                                 made: local(2026, 1, 2), calendar: cal)
        XCTAssertEqual(copy, CopySummary(workouts: 2, lastName: "Pull", lastDate: local(2025, 12, 30)))
        XCTAssertEqual(summarizeCopy("", made: now, calendar: cal), CopySummary(workouts: 0, lastName: nil, lastDate: nil))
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

// MARK: - CSV from other apps

private let strongCSV = """
Date,Workout Name,Duration,Exercise Name,Set Order,Weight,Reps,Distance,Seconds,Notes,Workout Notes,RPE
2026-01-15 18:00:00,Push Day,1h 5m,Bench Press (Barbell),1,135,10,0,0,,"Felt strong
new belt",
2026-01-15 18:00:00,Push Day,1h 5m,Bench Press (Barbell),2,185,5,0,0,,,
2026-01-15 18:00:00,Push Day,1h 5m,Bench Press (Barbell),3,185,5,0,0,,,
2026-01-15 18:00:00,Push Day,1h 5m,Overhead Press (Barbell),1,95,8,0,0,,,
2026-01-15 18:00:00,Push Day,1h 5m,Pull Up,1,0,12,0,0,,,
2026-01-17 09:30:00,Leg Day,50m,Squat (Barbell),W,95,5,0,0,,,
2026-01-17 09:30:00,Leg Day,50m,Squat (Barbell),1,225,5,0,0,,,
2026-01-17 09:30:00,Leg Day,50m,Squat (Barbell),2,102.5,5,0,0,,,
2026-01-17 09:30:00,Leg Day,50m,Plank,1,0,0,0,60,,,
"""

private let hevyCSV = """
title,start_time,end_time,description,exercise_title,superset_id,exercise_notes,set_index,set_type,weight_lbs,reps,distance_miles,duration_seconds,rpe
"Pull Day","15 Jan 2026, 18:00","15 Jan 2026, 19:10","Good session, short rest",Lat Pulldown (Cable),,,0,warmup,50,12,,,
"Pull Day","15 Jan 2026, 18:00","15 Jan 2026, 19:10","Good session, short rest",Lat Pulldown (Cable),,,1,normal,100,10,,,
"Pull Day","15 Jan 2026, 18:00","15 Jan 2026, 19:10","Good session, short rest",Lat Pulldown (Cable),,,2,normal,110,8,,,
"Pull Day","15 Jan 2026, 18:00","15 Jan 2026, 19:10","Good session, short rest",Barbell Row,,,0,normal,135,8,,,
"Arms","3 Feb 2026, 07:15","3 Feb 2026, 08:00","",Barbell Curl,,,0,normal,65,10,,,
"""

/// The exercise lines of an entry as (name, sets).
private func exercises(_ entry: Entry) -> [(String, [SetInput])] {
    countingLines(entry).map { ($0.name!, setInputs($0.sets ?? [])) }
}

final class CSVImportTests: XCTestCase {
    func testStrongExport() throws {
        let csv = try XCTUnwrap(convertCSV(strongCSV, units: "lb"))
        XCTAssertEqual(csv.source, "Strong")
        XCTAssertEqual(csv.units, "lb")
        XCTAssertEqual(csv.workouts, 2)
        XCTAssertEqual(csv.skippedRows, 0)
        XCTAssertEqual(csv.log, """
        1/15/26
        Push Day
        Barbell Bench Press-135-10/185-5/185-5/
        Barbell Overhead Press-95-8/
        Pull Up-12/
        Note: Felt strong new belt

        1/17/26
        Leg Day
        Barbell Squat (warm-up)-95-5/
        Barbell Squat-225-5/102.5-5/
        Plank-60s/

        """)

        let doc = parseDoc(csv.log)
        XCTAssertTrue(doc.flags.isEmpty, "\(doc.flags)")
        XCTAssertEqual(doc.entries.count, 2)
        XCTAssertEqual(doc.entries.map(\.dayRaw), ["Push Day", "Leg Day"])
        // The equipment moves into the name, so variants stay separate exercises.
        let push = exercises(doc.entries[0])
        XCTAssertEqual(push.map(\.0), ["Barbell Bench Press", "Barbell Overhead Press", "Pull Up"])
        XCTAssertEqual(push[0].1, [SetInput(weight: .number(135), reps: 10), SetInput(weight: .number(185), reps: 5),
                                   SetInput(weight: .number(185), reps: 5)])
        XCTAssertEqual(push[2].1, [SetInput(weight: nil, reps: 12)], "weight 0 is bodyweight")
        XCTAssertTrue(doc.entries[0].lines.contains { $0.kind == .note && $0.text == "Note: Felt strong new belt" })
        XCTAssertEqual(exercises(doc.entries[1]).map(\.0), ["Barbell Squat", "Plank"])
        XCTAssertEqual(exercises(doc.entries[1])[0].1, [SetInput(weight: .number(225), reps: 5),
                                                         SetInput(weight: .number(102.5), reps: 5)])

        let summary = summarize(csv.log, now, calendar: cal)
        XCTAssertEqual(summary.workouts, 2)
        XCTAssertEqual(summary.first, local(2026, 1, 15))
        XCTAssertEqual(summary.last, local(2026, 1, 17))
        XCTAssertEqual(summary.exercises, 5)
    }

    func testHevyExport() throws {
        let csv = try XCTUnwrap(convertCSV(hevyCSV, units: "kg"))
        XCTAssertEqual(csv.source, "Hevy")
        XCTAssertEqual(csv.units, "lb", "weight_lbs says pounds whatever the preference was")
        XCTAssertEqual(csv.workouts, 2)
        XCTAssertEqual(csv.skippedRows, 0)
        XCTAssertEqual(csv.log, """
        1/15/26
        Pull Day
        Cable Lat Pulldown (warm-up)-50-12/
        Cable Lat Pulldown-100-10/110-8/
        Barbell Row-135-8/
        Note: Good session, short rest

        2/3/26
        Arms
        Barbell Curl-65-10/

        """)
        let doc = parseDoc(csv.log)
        XCTAssertTrue(doc.flags.isEmpty, "\(doc.flags)")
        XCTAssertEqual(exercises(doc.entries[0]).map(\.0), ["Cable Lat Pulldown", "Barbell Row"])
        XCTAssertEqual(exercises(doc.entries[0])[0].1, [SetInput(weight: .number(100), reps: 10),
                                                        SetInput(weight: .number(110), reps: 8)],
                       "the warm-up set is left out of working sets")
        XCTAssertEqual(warmups(doc.entries[0], "Cable Lat Pulldown", defaultSettings),
                       [SetInput(weight: .number(50), reps: 12)])
        XCTAssertEqual(summarize(csv.log, now, calendar: cal).workouts, 2)
    }

    func testSemicolonDelimiterAndDecimalComma() throws {
        let text = "Date;Workout;Exercise;Weight;Reps\n2026-02-01;Upper;Bench Press;102,5;5\n2026-02-01;Upper;Bench Press;100;6\n"
        let csv = try XCTUnwrap(convertCSV(text, units: "kg"))
        XCTAssertEqual(csv.source, "CSV")
        XCTAssertEqual(csv.units, "kg", "no unit in the header: the preference")
        XCTAssertEqual(csv.log, "2/1/26\nUpper\nBench Press-102.5-5/100-6/\n")
        XCTAssertEqual(csv.workouts, 1)
    }

    func testQuotedFieldsBOMAndCRLF() throws {
        let text = "\u{FEFF}Date,Workout Name,Exercise Name,Weight,Reps,Workout Notes\r\n"
            + "2026-03-02,\"Push, heavy\",\"Curl, Dumbbell\",30,10,\"Said \"\"nice\"\", twice\r\nnext line\"\r\n"
            + "2026-03-02,\"Push, heavy\",\"Curl, Dumbbell\",30,9,\r\n"
        let csv = try XCTUnwrap(convertCSV(text, units: "lb"))
        XCTAssertEqual(csv.workouts, 1)
        XCTAssertEqual(csv.skippedRows, 0)
        XCTAssertEqual(csv.log, "3/2/26\nPush, heavy\nCurl, Dumbbell-30-10/30-9/\nNote: Said \"nice\", twice next line\n")
        let doc = parseDoc(csv.log)
        XCTAssertEqual(doc.entries[0].dayRaw, "Push")
        XCTAssertEqual(exercises(doc.entries[0]).map(\.0), ["Curl, Dumbbell"])
        XCTAssertEqual(exercises(doc.entries[0])[0].1.count, 2)
    }

    func testKgColumnSetsUnits() throws {
        let text = "Date,Workout Name,Exercise Name,Weight (kg),Reps\n2026-02-10,Pull,Row,80,8\n"
        let csv = try XCTUnwrap(convertCSV(text, units: "lb"))
        XCTAssertEqual(csv.units, "kg")
        XCTAssertEqual(csv.log, "2/10/26\nPull\nRow-80-8/\n")
    }

    func testBadDatesAreSkippedAndCounted() throws {
        let text = """
        Date,Exercise,Weight,Reps
        not a date,Bench,100,5
        13/45/2026,Bench,100,5
        2026-02-30,Bench,100,5
        01/15/2026,Bench,100,5
        15/01/2026,Bench,105,5
        """
        let csv = try XCTUnwrap(convertCSV(text, units: "lb"))
        XCTAssertEqual(csv.skippedRows, 3)
        XCTAssertEqual(csv.workouts, 1)
        XCTAssertEqual(csv.log, "1/15/26\nBench-100-5/105-5/\n", "month first, then day first when the month is above 12")
        let doc = parseDoc(csv.log)
        XCTAssertEqual(doc.entries.count, 1)
        XCTAssertEqual(exercises(doc.entries[0])[0].1.count, 2)
    }

    func testOtherDateFormats() throws {
        let text = """
        Date,Exercise,Weight,Reps
        2026-04-01,A lift,100,5
        2026-04-02 07:30,B lift,100,5
        "Apr 3, 2026, 6:05 PM",C lift,100,5
        4 Apr 2026,D lift,100,5
        2026-04-05T08:00:00Z,E lift,100,5
        """
        let csv = try XCTUnwrap(convertCSV(text, units: "lb"))
        XCTAssertEqual(csv.skippedRows, 0)
        XCTAssertEqual(csv.workouts, 5)
        XCTAssertEqual(parseDoc(csv.log).entries.map { "\($0.month)/\($0.day)" }, ["4/1", "4/2", "4/3", "4/4", "4/5"])
    }

    func testWorkoutsAreChronologicalAndGroupedByDayAndName() throws {
        let text = """
        Date,Workout Name,Exercise Name,Weight,Reps
        2026-01-17 09:00:00,Weekend,Squat,200,5
        2026-01-15 19:00:00,Evening,Bench,100,5
        2026-01-15 07:00:00,Morning,Row,90,8
        2026-01-15 19:00:00,Evening,Bench,100,4
        """
        let csv = try XCTUnwrap(convertCSV(text, units: "lb"))
        XCTAssertEqual(csv.workouts, 3)
        XCTAssertEqual(csv.log, "1/15/26\nMorning\nRow-90-8/\n\n1/15/26\nEvening\nBench-100-5/100-4/\n\n1/17/26\nWeekend\nSquat-200-5/\n")
    }

    func testRepeatedWorkoutNamesUseTheSessionStart() throws {
        for header in ["Date,Workout Name,Exercise Name,Set Order,Weight,Reps",
                       "start_time,title,exercise_title,set_index,weight_lbs,reps"] {
            let csv = try XCTUnwrap(convertCSV("""
            \(header)
            2026-01-15 19:00,Push,Bench,1,90,5
            2026-01-15 07:00,Push,Bench,1,100,5
            2026-01-15 07:00,Push,Bench,2,100,4
            """, units: "lb"))
            XCTAssertEqual(csv.workouts, 2)
            XCTAssertEqual(csv.log, "1/15/26\nPush\nBench-100-5/100-4/\n\n1/15/26 #2\nPush\nBench-90-5/\n")
            XCTAssertEqual(parseDoc(csv.log).entries.map(\.session), [1, 2])
        }
    }

    func testPerSetTimestampsAndDecimalComma() throws {
        let csv = try XCTUnwrap(convertCSV("""
        Date;Exercise;Weight;Reps
        2026-01-15 07:00;Leg Press;1.102,5;5
        2026-01-15 07:05;Leg Press;1.102,5;4
        """, units: "lb"))
        XCTAssertEqual(csv.workouts, 1)
        XCTAssertTrue(csv.log.contains("1102.5-5/1102.5-4/"), csv.log)
    }

    func testWorkoutNamedLikeItsExerciseStillCountsForHistory() throws {
        let text = "Date,Workout Name,Exercise Name,Weight,Reps\n2026-01-01,Squat,Squat,200,5\n2026-01-08,Squat,Squat,205,5\n"
        let csv = try XCTUnwrap(convertCSV(text, units: "lb"))
        XCTAssertEqual(csv.log, "1/1/26\nSquat day\nSquat-200-5/\n\n1/8/26\nSquat day\nSquat-205-5/\n")
        let doc = parseDoc(csv.log)
        XCTAssertEqual(sessionsOf(doc, "squat", doc.entries.count, defaultSettings.aliases, true).count, 2)
    }

    func testNotACSV() {
        XCTAssertNil(convertCSV(log, units: "lb"))
        XCTAssertNil(convertCSV("", units: "lb"))
        XCTAssertNil(convertCSV("a,b,c\n1,2,3\n", units: "lb"))
    }

    func testHeaderOnlyHasNoWorkouts() throws {
        let csv = try XCTUnwrap(convertCSV("Date,Exercise,Weight,Reps\n", units: "lb"))
        XCTAssertEqual(csv.workouts, 0)
        XCTAssertEqual(csv.log, "")
    }

    func testEquipmentVariantsStaySeparateExercises() {
        XCTAssertEqual(csvExerciseName("Bench Press (Barbell)"), "Barbell Bench Press")
        XCTAssertEqual(csvExerciseName("Bench Press (Dumbbell)"), "Dumbbell Bench Press")
        XCTAssertEqual(csvExerciseName("Pull Up (Weighted)"), "Weighted Pull Up")
        XCTAssertEqual(csvExerciseName("Pull Up (Bodyweight)"), "Pull Up")
        XCTAssertEqual(csvExerciseName("Lat Pulldown (Wide Grip)"), "Lat Pulldown Wide Grip")
        XCTAssertEqual(csvExerciseName("Row (Smith Machine)"), "Smith Machine Row")
        let text = "Date,Workout Name,Exercise Name,Weight,Reps\n"
            + "2026-01-01,Push,Bench Press (Barbell),225,5\n2026-01-01,Push,Bench Press (Dumbbell),80,8\n"
        let doc = parseDoc(convertCSV(text, units: "lb")!.log)
        XCTAssertEqual(exerciseList(doc, defaultSettings.aliases).map(\.name).sorted(),
                       ["Barbell Bench Press", "Dumbbell Bench Press"])
    }

    func testImportIssuesListsEachFlaggedLineOnceWithItsText() {
        let issues = importIssues("1/1\nPull\nPulldown 160-10/\nRow-250q-8/\nCurl-30-10/\n")
        XCTAssertEqual(issues.map(\.line), [3, 4])
        XCTAssertEqual(issues[0].text, "Pulldown 160-10/")
        XCTAssertEqual(issues[0].problems, ["Missing dash"])
        XCTAssertEqual(issues[1].problems, ["Bad number"])
    }

    func testImportIssuesIsEmptyForACleanLog() {
        XCTAssertEqual(importIssues("1/1\nPush\nBench-225-5/\n"), [])
    }
}
