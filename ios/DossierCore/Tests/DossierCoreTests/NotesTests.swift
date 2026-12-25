import XCTest
@testable import DossierCore

private let s = defaultSettings
private let now = local(2026, 12, 14, 10)

final class NotesTests: XCTestCase {
    private let a = SetInput(weight: .number(135), reps: 8)
    private let b = SetInput(weight: .number(145), reps: 6)

    private func today(_ sets: [SetInput], name: String = "Bench") -> String {
        var text = startDay("", "Push", now)
        for set in sets { text = logSet(text, name, set, s, now) }
        return text
    }

    private func bench(_ text: String) -> TodayExercise {
        todayState(parseDoc(text), s, now).exercises.first!
    }

    func testReadsNotesWithoutChangingNameOrSets() {
        let n = lineNotes("Bench (felt heavy)-290-3 (paused)/270-5/")!
        XCTAssertEqual(n.exercise, ["felt heavy"])
        XCTAssertEqual(n.sets, ["paused", nil])
        let trailing = lineNotes("Bench-290-3/270-5/ (good day)")!
        XCTAssertEqual(trailing.exercise, ["good day"])
        XCTAssertEqual(trailing.sets, [nil, nil])
        XCTAssertNil(lineNotes("Push"))
        let doc = parseDoc("12/14/26\nPush\nBench (felt heavy)-290-3 (paused)/270-5/\n")
        let line = doc.lines.first { $0.kind == .exercise }!
        XCTAssertEqual(line.name, "Bench")
        XCTAssertEqual(line.sets?.count, 2)
    }

    func testSetAndExerciseNotesRoundTrip() {
        let entry = 0
        var text = today([a, b])
        text = setSetNote(text, entry: entry, "Bench", 0, "paused (2 sec)/slow", s)
        XCTAssertTrue(text.hasSuffix("\nBench-135-8 (paused [2 sec] slow)/145-6/\n"), text)
        text = setExerciseNote(text, entry: entry, "Bench", "felt heavy", s)
        XCTAssertTrue(text.hasSuffix("\nBench (felt heavy)-135-8 (paused [2 sec] slow)/145-6/\n"), text)
        let ex = bench(text)
        XCTAssertEqual(ex.sets, [a, b])
        XCTAssertEqual(ex.note, "felt heavy")
        XCTAssertEqual(ex.setNote(0), "paused [2 sec] slow")
        XCTAssertNil(ex.setNote(1))

        // Logging another set appends after the notes and keeps them.
        text = logSet(text, "Bench", a, s, now)
        XCTAssertEqual(bench(text).sets, [a, b, a])
        XCTAssertEqual(bench(text).note, "felt heavy")
        // Editing a set keeps every note; undo takes back only the last set.
        text = editSet(text, "Bench", 1, a, s, now)
        XCTAssertEqual(bench(text).setNote(0), "paused [2 sec] slow")
        XCTAssertEqual(bench(text).note, "felt heavy")
        text = undoSet(text, "Bench", s, now)
        XCTAssertEqual(bench(text).sets, [a, a])
        XCTAssertEqual(bench(text).setNote(0), "paused [2 sec] slow")

        // Empty notes remove them.
        text = setExerciseNote(text, entry: entry, "Bench", "  ", s)
        text = setSetNote(text, entry: entry, "Bench", 0, "", s)
        XCTAssertTrue(text.hasSuffix("\nBench-135-8/135-8/\n"), text)
    }

    func testDeleteExerciseRemovesEveryLineOfIt() {
        var text = today([a, b])
        text = logSet(text, "Rows", a, s, now)
        text = logSet(text, "Bench", a, s, now)  // the line ends in a slash, so it joins the first Bench line
        text += "Bench-100-5/\n"
        let out = deleteExercise(text, entry: 0, "Bench", s)
        XCTAssertEqual(todayState(parseDoc(out), s, now).exercises.map(\.name), ["Rows"])
        XCTAssertTrue(out.hasPrefix(startDay("", "Push", now).jsTrimEnd()), out)
    }

    func testDeleteExerciseTakesItsWarmupsToo() {
        var text = today([a, b])
        text = logSet(text, "Rows", a, s, now)
        text = logWarmup(text, "Bench", a, s, now)
        text = logSet(text, "Bench", a, s, now)
        XCTAssertEqual(todayWarmups(parseDoc(text), s, "Bench", now).count, 1)
        let out = deleteExercise(text, entry: 0, "Bench", s)
        XCTAssertEqual(todayState(parseDoc(out), s, now).exercises.map(\.name), ["Rows"])
        XCTAssertFalse(out.lowercased().contains("warm-up"), out)
    }

    func testRelatedVariants() {
        XCTAssertTrue(related("Calf raises", "Calf raise machine"))
        XCTAssertTrue(related("Seated calf raises", "Calf raise machine"))
        XCTAssertTrue(related("Lat pulldown", "Wide lat pulldown machine"))
        XCTAssertTrue(related("Flies", "Cable fly"))
        XCTAssertFalse(related("Seated row", "Cable row"))
        XCTAssertFalse(related("Leg press", "Leg curls"))
        XCTAssertFalse(related("Bench press", "Overhead press"))
    }

    func testUpNextSkipsVariantsOfWhatIsDone() {
        let log = "12/7/26\nLegs\nSquat-225-5/\nCalf raise machine-180-12/\nLeg curls-90-10/\n\n"
        var text = startDay(log, "Legs", now)
        text = logSet(text, "Calf raises", SetInput(weight: .number(100), reps: 12), s, now)
        let next = upNext(parseDoc(text), s, now)
        XCTAssertFalse(next.contains("Calf raise machine"), "\(next)")
        XCTAssertTrue(next.contains("Squat"), "\(next)")
    }

    func testLastTimesNoteAndWorkoutsPerMonth() {
        let doc = parseDoc("11/30/26\nPull\nCurls (old one)-60-8/\n\n12/2/26\nPull\nCurls (elbows in)-60-8/\nRows-100-8/\n\n"
            + "12/2/26\nPush\nBench-135-5/\n\n12/5/26\nPull\nCurls-60-9/\n")
        let days = workoutDays(doc, s, now)
        XCTAssertEqual(lastExerciseNote(days, "curls", before: 3), "elbows in")
        XCTAssertNil(lastExerciseNote(days, "curls"), "the last time had none")
        XCTAssertNil(lastExerciseNote(days, "rows"))
        XCTAssertNil(lastExerciseNote(days, "squats"))
        XCTAssertEqual(workoutsPerMonth(days), [2026 * 12 + 10: 1, 2026 * 12 + 11: 3])
    }
}
