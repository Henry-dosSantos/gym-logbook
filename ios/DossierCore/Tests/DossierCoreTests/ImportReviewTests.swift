import XCTest
@testable import DossierCore

private let now = local(2026, 12, 2, 18)
private let cal = Calendar.current

final class FailureRepsTests: XCTestCase {
    func testFailureIsARepValue() {
        let doc = parseDoc("12/1/26\nLegs\nSeated calf raises-95-failure/95-Fail/\nPush ups-failure/to failure/\n")
        let calf = doc.lines[2]
        XCTAssertEqual(calf.kind, .exercise)
        XCTAssertEqual(calf.flags, [])
        XCTAssertEqual(calf.sets?.count, 2)
        XCTAssertEqual(calf.sets?[0], SetEntry(weight: .number(95), failure: true))
        XCTAssertTrue(calf.sets?[1].failure == true)
        let pushups = doc.lines[3]
        XCTAssertEqual(pushups.kind, .exercise)
        XCTAssertEqual(pushups.name, "Push ups")
        XCTAssertEqual(pushups.sets?.map(\.failure), [true, true])
        XCTAssertTrue(countsForHistory(calf))
    }

    func testFailureSetInputWritesBack() {
        let set = SetInput(SetEntry(weight: .number(95), failure: true))
        XCTAssertEqual(set?.failure, true)
        XCTAssertEqual(set?.reps, 0)
        XCTAssertEqual(set?.logText, "95-failure")
        XCTAssertEqual(SetInput(weight: nil, reps: 12, failure: true).logText, "failure")
        XCTAssertEqual(SetInput(weight: .max, reps: 3, failure: true).logText, "max-failure")
        XCTAssertEqual(SetInput(weight: .number(95), reps: 0, failure: true).repsPhrase, "to failure")
        XCTAssertEqual(SetInput(weight: .number(95), reps: 1).repsPhrase, "1 rep")
    }

    func testFailureSetsShowInTheWorkoutButNeverSetRepTargets() {
        let text = "11/28/26\nLegs\nCalf raises-95-failure/95-12/\n\n12/1/26\nLegs\nCalf raises-95-failure/\n"
        let doc = parseDoc(text)
        let shown = exercisesOf(doc.entries[1], defaultSettings)
        XCTAssertEqual(shown.first?.sets.map(\.failure), [true])
        let reference = recentReferenceSets(doc, defaultSettings, "Calf raises", local(2026, 12, 2, 9))
        XCTAssertFalse(reference.flatMap { $0 }.contains(where: \.failure))
        // Weight still guides the next set; reps come from a counted set.
        let next = prefill(doc, defaultSettings, "Calf raises", today: [], local(2026, 12, 2, 9))
        XCTAssertNotEqual(next.reps, 0)
        XCTAssertFalse(next.failure)
    }

    func testFailureRoundTripsThroughPlansJSON() throws {
        let set = SetInput(weight: .number(95), reps: 0, failure: true)
        let data = try JSONEncoder().encode(set)
        XCTAssertEqual(try JSONDecoder().decode(SetInput.self, from: data), set)
        let old = try JSONDecoder().decode(SetInput.self, from: Data(#"{"weight":95,"reps":8}"#.utf8))
        XCTAssertFalse(old.failure)
    }
}

final class ImportReviewTests: XCTestCase {
    private let text = """
    2026
    1/5/24
    Push
    Bench-290-3/270-5/
    -85-8/75-8/65-6/
    Seated calf raises-95-failure/-95-failure/
    Barbell calf raises-345-20/345-19/345~19/
    Chest flies:40-8/30-15/

    1/7/24
    Push
    Bench-290-3/270-5/

    8/1/35
    Push
    Bench-290-3/

    12/30/24
    Push
    Bench-290-4/

    1/2/25
    Push
    Bench-295-3/
    """

    func testReviewProposesFixesAndKeepsOriginals() {
        let review = importReview(text, now: now, calendar: cal)
        func fix(_ n: Int) -> ImportFix? { review.first { $0.line == n } }
        // A written year wins over the header: flagged, nothing to change.
        XCTAssertEqual(fix(2)?.problems, ["Year differs from header"])
        XCTAssertNil(fix(2)?.suggestion)
        XCTAssertEqual(fix(6)?.original, "Seated calf raises-95-failure/-95-failure/")
        XCTAssertEqual(fix(6)?.suggestion, "Seated calf raises-95-failure/95-failure/")
        XCTAssertEqual(fix(7)?.suggestion, "Barbell calf raises-345-20/345-19/345-19/")
        XCTAssertEqual(fix(8)?.suggestion, "Chest flies-40-8/30-15/")
        // 2035 is in the future: moved to the year that follows the workout before it.
        XCTAssertTrue(fix(14)?.problems.contains(futureDateMessage) == true)
        XCTAssertEqual(fix(14)?.suggestion, "8/1/24")
        // 12/30/24 then 1/2/25 is in order by year, so it is not flagged as going backwards.
        XCTAssertFalse(fix(22)?.problems.contains("Date goes backwards") == true)
        // A nameless line after the day: flagged, guessed from the closest weight when there is one.
        let nameless = importReview("1/5/24\nPush\n-85-8/75-8/\n", now: now, calendar: cal)
        XCTAssertEqual(nameless.first?.problems, ["No exercise name"])
    }

    func testEditsReplaceOnlyApprovedLines() {
        let edited = applyLineEdits(text, [6: "Seated calf raises-95-failure/95-failure/", 14: "8/1/24\nx"])
        let a = text.components(separatedBy: "\n")
        let b = edited.components(separatedBy: "\n")
        XCTAssertEqual(a.count, b.count)
        for i in a.indices where i != 5 && i != 13 { XCTAssertEqual(a[i], b[i]) }
        XCTAssertEqual(b[13], "8/1/24 x")
        XCTAssertEqual(applyLineEdits(text, [:]), text)
        XCTAssertEqual(applyLineEdits("a\r\nb", [:]), "a\r\nb")
    }

    func testLiveRecheck() {
        XCTAssertEqual(reviewProblems(text, line: 6, replacement: "Seated calf raises-95-failure/95-failure/",
                                      now: now, calendar: cal), [])
        XCTAssertEqual(reviewProblems(text, line: 7, replacement: "Barbell calf raises-345-20/345~19/", now: now, calendar: cal),
                       ["Bad number"])
        // "Year differs from header" is only a note: the year written on the line is the one used.
        XCTAssertEqual(reviewProblems(text, line: 14, replacement: "8/1/24", now: now, calendar: cal), [])
        XCTAssertEqual(reviewProblems(text, line: 14, replacement: "8/1/30", now: now, calendar: cal), [futureDateMessage])
    }

    func testCleanLogHasNothingToReview() {
        XCTAssertEqual(importReview("11/24/26\nPush\nBench-285-4/\n", now: now, calendar: cal), [])
    }
}

final class XlsxTests: XCTestCase {
    private static let logBook = "UEsDBBQAAAAIALgek13uR1hmHwAAAB0AAAATAAAAW0NvbnRlbnRfVHlwZXNdLnhtbLOxr8jNUShLLSrOzM+zVTLUM1Cyt7MJqSxILda3AwBQSwMEFAAAAAgAuB6TXZHYaKOyAAAAEwEAAA8AAAB4bC93b3JrYm9vay54bWyNjz0OwjAMha8SeacpDAhVbVkQUjck4AChdWnUJo7s8HN8ogJiZbIt+31+r9w+3aTuyGLJV7DMclDoW+qsv1ZwPu0XG9jW5YN4vBCNKl17qWCIMRRaSzugM5JRQJ82PbEzMY181RIYTScDYnSTXuX5WjtjPbwJBf/DoL63Le6ovTn08Q1hnExMXmWwQeDn7MC6Lud38qnKG4cVHFOieW66lA8UFzY13HRLSAr9legvqH4BUEsDBBQAAAAIALgek1222d1wYAAAAH8AAAAaAAAAeGwvX3JlbHMvd29ya2Jvb2sueG1sLnJlbHNVjEsKgDAMRK9ScoDW7pu6diteQGiwxS9J8XN7gztXM7wZXmjvdTEnsZR9Q/C2gTaGnpaxKpBcDjH62ASB4T+YLinskgczPAch3FpGnqgiXDvPkomquC+8VQm4GNxPHV9QSwMEFAAAAAgAuB6TXYEt+zNnAAAApAAAABQAAAB4bC9zaGFyZWRTdHJpbmdzLnhtbLOxr8jNUShLLSrOzM+zVTLUM1Cyt7MpLi4BEpl2NiV2AaXFGTb6QK4+iA/CRUBhBaAuq+KCxORUW6WCotTi1KKyVCU7p9Q8iNIifKqSM+CK4GaW2BlZGuga6xuZG+ia6iPs0we5BABQSwMEFAAAAAgAuB6TXcSdTttsAAAAvAAAAA0AAAB4bC9zdHlsZXMueG1ssykuqcxJDc5ITS2xs8krzXXLLSlWSM4vzSuxVTJUggkpQCjPFKCgmYmSQlp+UW5iiXN+SqqtUq5+in4lEFg7KOnb2ehDzbCzSU7NyYlIgxtmDDSsIg3JIAOQchQRQxNMITOwmD7UMCALyb0AUEsDBBQAAAAIALgek11Bfj2ilQAAACkBAAAYAAAAeGwvd29ya3NoZWV0cy9zaGVldDEueG1sbZBNCsMgEIWvIu7DVFMLgclA2t6gJ5BgqFQSUJtcv8aCcZHFMH/fezCD2+I/4W1MJMzpqaMm9MvGfM8FJxz3YhCchX+/0lXJ7oawEsKYIrFFIItAchZ7HrLgcg63BW4rWBQ47+71Tp4bqWKkMmxnZ2fzij7NbSCM9NBuYl7bYELTqWbS1n29AYR0NuzI4QnVG+D4zg9QSwECFAMUAAAACAC4HpNd7kdYZh8AAAAdAAAAEwAAAAAAAAAAAAAAgAEAAAAAW0NvbnRlbnRfVHlwZXNdLnhtbFBLAQIUAxQAAAAIALgek12R2GijsgAAABMBAAAPAAAAAAAAAAAAAACAAVAAAAB4bC93b3JrYm9vay54bWxQSwECFAMUAAAACAC4HpNdttndcGAAAAB/AAAAGgAAAAAAAAAAAAAAgAEvAQAAeGwvX3JlbHMvd29ya2Jvb2sueG1sLnJlbHNQSwECFAMUAAAACAC4HpNdgS37M2cAAACkAAAAFAAAAAAAAAAAAAAAgAHHAQAAeGwvc2hhcmVkU3RyaW5ncy54bWxQSwECFAMUAAAACAC4HpNdxJ1O22wAAAC8AAAADQAAAAAAAAAAAAAAgAFgAgAAeGwvc3R5bGVzLnhtbFBLAQIUAxQAAAAIALgek11Bfj2ilQAAACkBAAAYAAAAAAAAAAAAAACAAfcCAAB4bC93b3Jrc2hlZXRzL3NoZWV0MS54bWxQSwUGAAAAAAYABgCJAQAAwgMAAAAA"
    private static let tableBook = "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"
    private static let bigDeflate = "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"

    func testInflate() throws {
        let data = try XCTUnwrap(Data(base64Encoded: Self.bigDeflate))
        let out = try XCTUnwrap(inflate([UInt8](data)))
        var expected = ""
        for i in 0..<400 { expected += "\(i % 12 + 1)/\(i % 28 + 1)/25\nPush\nBench-\(200 + i % 50)-\(i % 9 + 1)/135-8/\n\n" }
        XCTAssertEqual(String(decoding: out, as: UTF8.self), expected)
        XCTAssertNil(inflate([0xFF, 0xFF, 0xFF]))
    }

    /// A file that decompresses past the limit is unreadable, and a huge claimed size never sizes the buffer.
    func testInflateStopsAtLimit() throws {
        let data = [UInt8](try XCTUnwrap(Data(base64Encoded: Self.bigDeflate)))
        let full = try XCTUnwrap(inflate(data))
        XCTAssertNil(inflate(data, limit: full.count - 1))
        XCTAssertEqual(inflate(data, limit: full.count), full)
        XCTAssertEqual(inflate(data, expected: Int(UInt32.max)), full)
    }

    func testLogTypedIntoCells() throws {
        let data = try XCTUnwrap(Data(base64Encoded: Self.logBook))
        XCTAssertTrue(looksLikeZip(data))
        XCTAssertEqual(readXlsx(data), .log("1/5/24\nPush\nBench 290-3/270-5/\nCalf raises-95-failure/\n"))
    }

    func testTableBecomesCSVAcrossSheets() throws {
        let data = try XCTUnwrap(Data(base64Encoded: Self.tableBook))
        guard case let .csv(csv)? = readXlsx(data) else { return XCTFail("not a table") }
        XCTAssertEqual(csv, """
        Date,Workout Name,Exercise Name,Weight,Reps
        2024-01-05 12:00,Push & Arms,Bench Press (Barbell),135,8
        2024-01-07 00:00,Push & Arms,Squat,185.5,5

        """)
        let converted = try XCTUnwrap(convertCSV(csv, units: "lb"))
        XCTAssertEqual(converted.workouts, 2)
        XCTAssertTrue(converted.log.contains("Barbell Bench Press-135-8/"))
    }

    func testNotAWorkbook() {
        XCTAssertNil(readXlsx(Data("hello".utf8)))
        XCTAssertFalse(looksLikeZip(Data("11/2\nPush".utf8)))
    }
}
