import XCTest
@testable import DossierCore

final class NoteReaderTests: XCTestCase {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }
    /// Saturday, December 26, 2026.
    private var now: Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 12))! }

    private func read(_ note: String, units: String = "lb", dayFirst: Bool = false, comma: Bool = false,
                      day: DayDate? = nil, storeIn: String? = nil) -> NoteReading {
        readNote(note, now, style: NoteStyle(units: units, dayFirst: dayFirst, decimalComma: comma), day: day,
                 storeIn: storeIn, calendar: calendar)
    }

    /// One line under a heading, as the log gets it.
    private func line(_ text: String, units: String = "lb", comma: Bool = false, storeIn: String? = nil) -> String {
        let lines = read("Push 3/14\n" + text, units: units, comma: comma, storeIn: storeIn).log.split(separator: "\n")
        return lines.dropFirst(2).joined(separator: "\n")
    }

    func testANoteFromTheGym() {
        let got = read("""
        Push 3/14
        Bench 185x5, 185x4, 165x8
        Incline DB 60s x 10, 9
        Lateral raises 20x15 x3
        """)
        XCTAssertEqual(got.log, """
        3/14/26
        Push
        Bench-185-5/185-4/165-8/
        Incline DB-60s-10/60s-9/
        Lateral Raises-20-15/20-15/20-15/

        """)
        XCTAssertNil(got.undated)
        XCTAssertTrue(got.hasWorkout)
    }

    func testWaysToWriteSets() {
        XCTAssertEqual(line("Squat 3x10 @ 135"), "Squat-135-10/135-10/135-10/")
        XCTAssertEqual(line("Squat 3x10x135"), "Squat-135-10/135-10/135-10/")
        XCTAssertEqual(line("Row 135 3x10"), "Row-135-10/135-10/135-10/")
        XCTAssertEqual(line("Row 135lbs: 10, 10, 8"), "Row-135-10/135-10/135-8/")
        XCTAssertEqual(line("Bench 185 5 5 4"), "Bench-185-5/185-5/185-4/")
        XCTAssertEqual(line("Pull ups 12, 10, 8"), "Pull Ups-12/10/8/")
        XCTAssertEqual(line("Pull ups BW x 10, 8"), "Pull Ups-10/8/")
        XCTAssertEqual(line("Pull ups BW+25 x 8"), "Pull Ups-25-8/")
        XCTAssertEqual(line("Bench - 185x5/185x4"), "Bench-185-5/185-4/")
        XCTAssertEqual(line("- [ ] Bench: 185 x 5 x 3"), "Bench-185-5/185-5/185-5/")
        XCTAssertEqual(line("45 degree leg press 90x10"), "45 Degree Leg Press-90-10/")
        XCTAssertEqual(line("Plank 3x60s"), "Plank-60s/60s/60s/")
        XCTAssertEqual(line("3 sets of 10 squats"), "Squats-10/10/10/")
        XCTAssertEqual(line("Deadlift 315x5 @8"), "Deadlift-315-5 (@8)/")
        XCTAssertEqual(line("Bench 185x5 (paused)"), "Bench-185-5/ (paused)")
        XCTAssertEqual(line("Bench (warm up) 95x10"), "Bench (warm-up)-95-10/")
        XCTAssertEqual(line("Bench-185-5/185-4/"), "Bench-185-5/185-4/", "already a line of a log")
    }

    func testWhatIsNotSureStaysANote() {
        for text in ["Bench 8-12 reps", "Felt tired, slept 5", "RPE 8/10", "Bodyweight 172", "Gained 2 lbs",
                     "Bench 185x 5 bad, 185x4", "Leg press 4 plates x 10", "Rest 90 sec"] {
            let doc = parseDoc(read("Push 3/14\nBench 185x5\n" + text).log)
            XCTAssertEqual(doc.entries.count, 1, text)
            XCTAssertEqual(doc.lines.filter { $0.kind == .exercise }.count, 1, text)
            XCTAssertTrue(doc.lines.contains { $0.kind == .note && $0.text.contains(text.prefix(4)) }, text)
        }
    }

    func testTheUnitOfAWeight() {
        XCTAssertEqual(line("Bench 100kg x 5", units: "kg"), "Bench-100-5/")
        XCTAssertEqual(line("Bench 82,5x5", units: "kg", comma: true), "Bench-82.5-5/")
        XCTAssertTrue(line("Bench 100kg x 5").hasPrefix("Bench-220.46"), "kept in pounds")
        XCTAssertTrue(line("Bench-100-5/", units: "kg", storeIn: "lb").hasPrefix("Bench-220.46"))
    }

    func testDates() {
        func first(_ note: String, dayFirst: Bool = false) -> String? {
            read(note + "\nBench 185x5", dayFirst: dayFirst).log.split(separator: "\n").first.map(String.init)
        }
        XCTAssertEqual(first("Push 3/14"), "3/14/26")
        XCTAssertEqual(first("Push 12/30"), "12/30/25", "not a day that is still to come")
        XCTAssertEqual(first("March 14th, 2025 - Push"), "3/14/25")
        XCTAssertEqual(first("14. March Push"), "3/14/26")
        XCTAssertEqual(first("2026-03-14"), "3/14/26")
        XCTAssertEqual(first("Push 4/3", dayFirst: true), "3/4/26")
        XCTAssertEqual(first("Push 3/14", dayFirst: true), "3/14/26", "there is no month 14")
        XCTAssertEqual(first("Yesterday push"), "12/25/26")
        XCTAssertEqual(first("Thursday legs"), "12/24/26")
        XCTAssertEqual(first("Push\n3/14"), "3/14/26")
    }

    func testANoteWithoutADate() {
        let got = read("Push\nBench 185x5")
        XCTAssertEqual(got.undated, 0)
        XCTAssertEqual(got.log, "12/26/26\nPush\nBench-185-5/\n")
        XCTAssertEqual(read("Push\nBench 185x5", day: DayDate(year: 2026, month: 12, day: 24)).log,
                       "12/24/26\nPush\nBench-185-5/\n")
    }

    func testSetsUnderTheirExercise() {
        XCTAssertEqual(line("Bench\n185x5\n185x4\nRow\n135x10"), "Bench-185-5/185-4/\nRow-135-10/")
    }

    func testSeveralWorkouts() {
        let got = read("Gym log\n\n3/16 Pull\nRow 135x10\n\n3/14 Push\nBench 185x5\nfelt good")
        let doc = parseDoc(got.log)
        XCTAssertEqual(doc.entries.map(\.dayRaw), ["Push", "Pull"])
        XCTAssertTrue(got.log.contains("(Gym log)"))
        XCTAssertTrue(got.log.contains("felt good"))
        XCTAssertNil(got.undated)
    }

    func testTheNotesOwnTitle() {
        let doc = parseDoc(read("Gym log\n\n3/14\nPush\nBench 185x5\n\n3/16\nPull\nRow 135x10").log)
        XCTAssertEqual(doc.entries.map(\.dayRaw), ["Push", "Pull"])
    }

    func testALogStaysAsItIs() {
        let log = "3/14/26\nPush\nBench-185-5/185-4/\n\n3/16/26\nPull\nRow-135-10/\n"
        XCTAssertEqual(read(log).log, log)
    }

    func testCardio() {
        let doc = parseDoc(read("Cardio 3/14\nTreadmill 20 min").log)
        XCTAssertEqual(doc.lines.first { $0.kind == .cardio }?.cardio?.minutes, 20)
        XCTAssertEqual(parseDoc(read("Run 3/14\nRun 2 mi 18:30").log).lines.first { $0.kind == .cardio }?.cardio?.distance, 2)
    }

    func testNothingToAdd() {
        XCTAssertFalse(read("Groceries\nEggs\nMilk").hasWorkout)
        XCTAssertFalse(read("").hasWorkout)
    }

    func testItMergesIntoALog() {
        let log = "3/12/26\nLegs\nSquat-225-5/\n"
        let merged = mergeLogs(log, read("Push 3/14\nBench 185x5").log, now, calendar: calendar)
        XCTAssertEqual(parseDoc(merged).entries.map(\.dayRaw), ["Legs", "Push"])
        XCTAssertEqual(mergeLogs(merged, read("Push 3/14\nBench 185x5").log, now, calendar: calendar), merged, "sharing it twice")
    }

    func testWhatTheCardShows() {
        let days = read("Push 3/14\nBench 185x5, 165x8 (paused)\nDips 12\nfelt good").days(now, calendar: calendar)
        XCTAssertEqual(days, [NoteDay(day: DayDate(year: 2026, month: 3, day: 14), name: "Push", rows: [
            .exercise(name: "Bench", sets: ["185 \u{00D7} 5", "165 \u{00D7} 8"], notes: ["paused"]),
            .exercise(name: "Dips", sets: ["12 reps"], notes: []),
            .note("felt good"),
        ])])
    }

    /// Someone who kept years in Apple Notes shares all of it at once.
    func testYearsInOneNote() {
        var note = "", day = DayDate(year: 2022, month: 1, day: 3), said: [DayDate] = []
        for i in 0..<700 {
            note += "\(["Push", "Pull", "Legs"][i % 3]) \(day.month)/\(day.day)/\(day.year)\n"
            for (j, name) in ["Bench press", "Incline DB press", "Lat pulldown", "Leg press", "Cable fly", "Curl"].enumerated() {
                note += "\(name) \(95 + 5 * ((i + j) % 9))x10, \(100 + 5 * (i % 7))x8, \(105 + 5 * j)x6\n"
            }
            note += "\n"
            said.append(day)
            day = day.adding(days: 2)
        }
        let now = day.date()
        let reading = readNote(note, now, style: NoteStyle(units: "lb", locale: Locale(identifier: "en_US")))
        let days = reading.days(now)
        XCTAssertEqual(days.map(\.day), said)
        XCTAssertTrue(days.allSatisfy { $0.rows.count == 6 })
    }
}
