import XCTest
@testable import DossierCore

/// An exercise that couldn't be done (`NotDone`): one line in the log that is no set and no exercise done.
final class NotDoneTests: XCTestCase {
    private let log = "12/25/26\nPull\nRows-150-8/150-8/\nCurls-30-10/\n"

    private func missed(_ text: String, _ entry: Int = 0) -> [NotDone] {
        notDone(parseDoc(text).entries[entry], defaultSettings)
    }

    private func mark(_ text: String, _ name: String, _ reason: String?) -> String {
        setNotDone(text, entry: 0, name, reason: reason, defaultSettings)
    }

    func testReadsBackAndCountsNothing() {
        let before = parseDoc(log).entries[0]
        let text = mark(log, "Calf Raises", "Worker said we had to go")
        XCTAssertTrue(text.contains("(couldn't do it: "), text)
        let entry = parseDoc(text).entries[0]
        XCTAssertEqual(missed(text), [NotDone(name: "Calf Raises", reason: missed(text)[0].reason)])
        XCTAssertEqual(missed(text)[0].reason.lowercased(), "worker said we had to go")
        XCTAssertEqual(countingLines(entry).map(\.name), countingLines(before).map(\.name))
        XCTAssertEqual(entry.dayRaw, before.dayRaw)
        // Taken back, the log is what it was.
        XCTAssertEqual(mark(text, "calf raises", nil), log)
    }

    func testReasonsThatLookLikeSetsStillReadBack() {
        for reason in ["", "Machine taken", "no time - 5 min left", "8/10 people waiting (again)", "12/25/26", "150-8/", "a: b", "it\u{2019}s broken"] {
            let text = mark(log, "Calf Raises", reason)
            XCTAssertEqual(missed(text).map(\.name), ["Calf Raises"], reason)
            XCTAssertEqual(parseDoc(text).entries.count, 1, reason)
            XCTAssertEqual(countingLines(parseDoc(text).entries[0]).count, 2, reason)
        }
        XCTAssertEqual(missed(mark(log, "Calf Raises", ""))[0].reason, "")
        XCTAssertEqual(missed(mark(log, "Calf Raises", "Machine taken"))[0].reason, "Machine taken")
    }

    func testMarkingAgainReplacesTheReason() {
        let text = mark(mark(log, "Calf Raises", "Broken"), "Calf Raises", "No time")
        XCTAssertEqual(missed(text), [NotDone(name: "Calf Raises", reason: "No time")])
    }

    func testNotForOneWithASet() {
        XCTAssertEqual(mark(log, "Rows", "Broken"), log)
        // Written by hand beside its sets, it was done after all.
        XCTAssertEqual(missed(log + "Rows (couldn't do it: broken)\n"), [])
    }

    func testCurlyApostropheAndOtherNotes() {
        XCTAssertEqual(missed(log + "Farmer\u{2019}s Walk (Couldn\u{2019}t do it)\n"), [NotDone(name: "Farmer\u{2019}s Walk", reason: "")])
        XCTAssertEqual(missed(log + "Note: calves (couldn't do it: no time)\n"), [])
    }

    func testLoggingASetOrAWarmupClearsIt() {
        let text = mark(log, "Calf Raises", "Machine taken")
        let set = SetInput(weight: .number(100), reps: 10)
        XCTAssertEqual(missed(logSet(text, entry: 0, "Calf Raises", set, defaultSettings)), [])
        XCTAssertEqual(missed(logWarmup(text, entry: 0, "Calf Raises", set, defaultSettings)), [])
        XCTAssertEqual(missed(logSet(text, entry: 0, "Rows", set, defaultSettings)).count, 1)
    }

    func testDeletingTheExerciseTakesItAlong() {
        let text = mark(log, "Calf Raises", "Machine taken")
        XCTAssertEqual(deleteExercise(text, entry: 0, "Calf Raises", defaultSettings), log)
    }

    /// Before anything else was logged it is not the workout's name.
    func testIsNotTheDayName() {
        let text = mark("12/25/26\nPull\n", "Rows", "Machine taken")
        XCTAssertEqual(parseDoc(text).entries[0].dayRaw, "Pull")
        XCTAssertEqual(missed(text).map(\.name), ["Rows"])
        XCTAssertFalse(parseDoc(text).entries[0].isBare)
    }

    /// Taken two weeks in a row, the machine's exercise stays on the day's list.
    func testStaysOnTheDaysList() {
        func text(_ line: String) -> String {
            let full = "Bench-100-8/\nDips-50-8/\nFlys-30-8/\n"
            let short = "Bench-100-8/\nDips-50-8/\n" + line
            return "1/1/26\nPush\n\(full)\n1/4/26\nPush\n\(full)\n1/7/26\nPush\n\(short)\n1/10/26\nPush\n\(short)\n"
        }
        func list(_ text: String) -> [String] {
            let doc = parseDoc(text)
            return routine(doc, defaultSettings, dayKey: "push", before: doc.entries.count)?.list ?? []
        }
        XCTAssertFalse(list(text("")).contains("Flys"))
        XCTAssertTrue(list(text("Flys (couldn't do it: machine taken)\n")).contains("Flys"))
    }

    func testSwipingPassesOver() {
        let order = ["Bench", "Dips", "Flys", "Rows"].map { WorkoutStep(name: $0, sets: 0) }
        let missed: (WorkoutStep) -> Bool = { ["Dips", "Flys"].contains($0.name) }
        XCTAssertEqual(swipeWorkout(order, from: 0, forward: true, passing: missed).index, 3)
        XCTAssertEqual(swipeWorkout(order, from: 3, forward: false, passing: missed).index, 0)
        // Only those left that way: it stays.
        XCTAssertEqual(swipeWorkout(Array(order.prefix(3)), from: 0, forward: true, passing: missed).index, 0)
    }
}
