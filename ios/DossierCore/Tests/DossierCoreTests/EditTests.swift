import XCTest
@testable import DossierCore

// Editing logged sets, renaming exercises, the catalogue and "did you mean".

private let now = local(2026, 12, 2, 18)
private let s = defaultSettings
private let log = "11/30\nPush\nBench-285-4/270-5/\nFlat bench-245-8/\n"

final class EditTests: XCTestCase {
    private func today(_ sets: [SetInput], name: String = "Bench") -> String {
        var text = startDay(log, "Push", now)
        for set in sets { text = logSet(text, name, set, s, now) }
        return text
    }

    private let a = SetInput(weight: .number(135), reps: 8)
    private let b = SetInput(weight: .number(145), reps: 6)
    private let c = SetInput(weight: .number(155), reps: 4)

    func testWarmupsAreLoggedButNeverCounted() {
        var text = startDay(log, "Push", now)
        text = logWarmup(text, "Bench", SetInput(weight: .number(95), reps: 10), s, now)
        text = logWarmup(text, "Bench", SetInput(weight: .number(135), reps: 5), s, now)
        text = logSet(text, "Bench", a, s, now)
        XCTAssertTrue(text.contains("\nBench (warm-up)-95-10/135-5/\n"), text)
        let doc = parseDoc(text)
        XCTAssertEqual(todayState(doc, s, now).exercises.map(\.sets), [[a]])
        XCTAssertEqual(todayWarmups(doc, s, "bench", now),
                       [SetInput(weight: .number(95), reps: 10), SetInput(weight: .number(135), reps: 5)])
        let entry = doc.entries.count - 1
        let one = deleteWarmup(text, entry: entry, "Bench", 0, s)
        XCTAssertEqual(todayWarmups(parseDoc(one), s, "Bench", now), [SetInput(weight: .number(135), reps: 5)])
        let none = deleteWarmup(one, entry: entry, "Bench", 0, s)
        XCTAssertFalse(none.contains("warm-up"), none)
        XCTAssertEqual(todayState(parseDoc(none), s, now).exercises.map(\.sets), [[a]])
    }

    private func warmedUp(_ sets: [SetInput]) -> (text: String, entry: Int) {
        var text = startDay(log, "Push", now)
        for set in sets { text = logWarmup(text, "Bench", set, s, now) }
        text = logSet(text, "Bench", a, s, now)
        return (text, parseDoc(text).entries.count - 1)
    }

    func testEditsOneWarmupInPlace() {
        let w1 = SetInput(weight: .number(95), reps: 10), w2 = SetInput(weight: .number(135), reps: 5)
        let (text, entry) = warmedUp([w1, w2])
        let edited = editWarmup(text, entry: entry, "Bench", 0, SetInput(weight: .number(100), reps: 8), s)
        XCTAssertEqual(todayWarmups(parseDoc(edited), s, "Bench", now), [SetInput(weight: .number(100), reps: 8), w2])
        XCTAssertEqual(todayState(parseDoc(edited), s, now).exercises.map(\.sets), [[a]], "working sets changed")
        XCTAssertEqual(editWarmup(text, entry: entry, "Bench", 5, w1, s), text, "out of range must not change the log")
    }

    func testEditsTheRightOneOfIdenticalWarmups() {
        let w = SetInput(weight: .number(95), reps: 10)
        let (text, entry) = warmedUp([w, w, w])
        let edited = editWarmup(text, entry: entry, "Bench", 1, SetInput(weight: .number(115), reps: 6), s)
        XCTAssertEqual(todayWarmups(parseDoc(edited), s, "Bench", now), [w, SetInput(weight: .number(115), reps: 6), w])
        XCTAssertEqual(parseDoc(edited).entries[entry].lines.filter(isWarmupLine).count, 1, "edit added a line")
    }

    func testEditingAWarmupTwiceStaysOneWarmup() {
        let w = SetInput(weight: .number(95), reps: 10)
        let (text, entry) = warmedUp([w])
        let new = SetInput(weight: .number(105), reps: 9)
        let once = editWarmup(text, entry: entry, "Bench", 0, new, s)
        XCTAssertEqual(editWarmup(once, entry: entry, "Bench", 0, new, s), once)
        XCTAssertEqual(todayWarmups(parseDoc(once), s, "Bench", now), [new])
    }

    func testUndoPutsADeletedWarmupBackWhereItWas() {
        let w1 = SetInput(weight: .number(95), reps: 10), w2 = SetInput(weight: .number(115), reps: 8)
        let w3 = SetInput(weight: .number(135), reps: 5)
        let (text, entry) = warmedUp([w1, w2, w3])
        for index in 0..<3 {
            let removed = todayWarmups(parseDoc(text), s, "Bench", now)[index]
            let deleted = deleteWarmup(text, entry: entry, "Bench", index, s)
            XCTAssertEqual(todayWarmups(parseDoc(deleted), s, "Bench", now).count, 2)
            let restored = insertWarmup(deleted, entry: entry, "Bench", at: index, removed, s)
            XCTAssertEqual(restored, text, "index \(index)")
        }
    }

    func testUndoOfTheOnlyWarmupWritesItsLineAgain() {
        let w = SetInput(weight: .number(95), reps: 10)
        let (text, entry) = warmedUp([w])
        let deleted = deleteWarmup(text, entry: entry, "Bench", 0, s)
        XCTAssertFalse(deleted.contains("warm-up"))
        let restored = insertWarmup(deleted, entry: entry, "Bench", at: 0, w, s)
        XCTAssertEqual(todayWarmups(parseDoc(restored), s, "Bench", now), [w])
        XCTAssertEqual(todayState(parseDoc(restored), s, now).exercises.map(\.sets), [[a]])
    }

    func testWarmupEditsLeaveOtherExercisesAlone() {
        var (text, entry) = warmedUp([SetInput(weight: .number(95), reps: 10)])
        text = logWarmup(text, "Squat", SetInput(weight: .number(135), reps: 5), s, now)
        let edited = editWarmup(text, entry: entry, "Bench", 0, SetInput(weight: .number(100), reps: 9), s)
        XCTAssertEqual(todayWarmups(parseDoc(edited), s, "Squat", now), [SetInput(weight: .number(135), reps: 5)])
        let deleted = deleteWarmup(edited, entry: entry, "Squat", 0, s)
        XCTAssertEqual(todayWarmups(parseDoc(deleted), s, "Bench", now), [SetInput(weight: .number(100), reps: 9)])
    }

    func testDeletesAWholeWorkout() {
        let text = "11/28\nPull\nRows-135-8/\n\n11/30\nPush\nBench-285-4/\n"
        XCTAssertEqual(deleteWorkout(text, entry: 0), "11/30\nPush\nBench-285-4/\n")
        XCTAssertEqual(deleteWorkout(text, entry: 1), "11/28\nPull\nRows-135-8/\n\n")
        XCTAssertEqual(deleteWorkout(text, entry: 5), text)
    }

    func testEditsTheFirstSetInPlace() {
        let text = today([a, b, c])
        let fixed = SetInput(weight: .number(140), reps: 8)
        let out = editSet(text, "Bench", 0, fixed, s, now)
        XCTAssertTrue(out.hasSuffix("\nBench-140-8/145-6/155-4/\n"), out)
        XCTAssertEqual(todayState(parseDoc(out), s, now).exercises[0].sets, [fixed, b, c])
    }

    func testDeletesAMiddleSetAndTheLastOneRemovesTheLine() {
        let text = today([a, b])
        let one = editSet(text, "Bench", 1, nil, s, now)
        XCTAssertTrue(one.hasSuffix("\nBench-135-8/\n"), one)
        let none = editSet(one, "Bench", 0, nil, s, now)
        XCTAssertEqual(none, startDay(log, "Push", now))
    }

    func testEditAcrossTwoLines() {
        var text = startDay(log, "Push", now) + "Bench-135-8\n"
        text = logSet(text, "Bench", b, s, now)
        XCTAssertEqual(todayState(parseDoc(text), s, now).exercises[0].sets, [a, b])
        let out = editSet(text, "Bench", 1, c, s, now)
        XCTAssertEqual(todayState(parseDoc(out), s, now).exercises[0].sets, [a, c])
        XCTAssertTrue(out.contains("Bench-135-8\n"), "the first line is untouched")
    }

    func testEditLeavesShorthandAndOutOfRangeAlone() {
        let text = startDay(log, "Push", now) + "Bench-3x8\n"
        XCTAssertEqual(editSet(text, "Bench", 0, a, s, now), text)
        let logged = today([a])
        XCTAssertEqual(editSet(logged, "Bench", 5, b, s, now), logged)
        XCTAssertEqual(editSet(logged, "Squat", 0, b, s, now), logged)
    }

    /// "Flat bench" is a default alias of Bench, so it is the same exercise and is renamed too.
    func testRenameRewritesHistoryCaseInsensitively() {
        let text = log + "\n12/1\nPush\nbench-200-5/\n"
        let out = renameExercise(text, from: "Bench", to: "bench press", s)
        XCTAssertEqual(out, "11/30\nPush\nBench press-285-4/270-5/\nBench press-245-8/\n\n12/1\nPush\nBench press-200-5/\n")
    }

    func testRenameIntoAnExistingNameMergesThem() {
        let text = log + "\n12/1\nPush\nIncline-100-8/\n"
        let out = renameExercise(text, from: "Incline", to: "  bench ", s)
        let names = Set(allExercises(parseDoc(out), s).map(normName))
        XCTAssertFalse(names.contains("incline"))
        XCTAssertEqual(renameExercise(text, from: "Incline", to: "  ", s), text)
    }

    func testCloseMatch() {
        let names = ["Bench", "Pull ups", "Lateral raises", "Squat"]
        XCTAssertEqual(closeMatch("Bnech", among: names), "Bench")
        XCTAssertEqual(closeMatch("pullups", among: names), "Pull ups")
        XCTAssertEqual(closeMatch("Lateral raise", among: names), "Lateral raises")
        XCTAssertNil(closeMatch("bench", among: names), "same key is not a typo")
        XCTAssertNil(closeMatch("Deadlift", among: names))
        XCTAssertNil(closeMatch("Sq", among: names), "too short to judge")
        XCTAssertNil(closeMatch("Squats and more", among: names))
    }

    func testCatalogueHasNoDuplicateKeys() {
        let keys = exerciseCatalogue.map(normName)
        XCTAssertEqual(Set(keys).count, keys.count)
        XCTAssertTrue(exerciseCatalogue.allSatisfy { cleanExerciseName($0) == $0 }, "names the log can hold as is")
    }

    func testProperName() {
        XCTAssertEqual(properName("bench press"), "Bench Press")
        XCTAssertEqual(properName("db  row with pause"), "DB Row with Pause")
        XCTAssertEqual(properName("rdl"), "RDL")
        XCTAssertEqual(properName("McGill curl up"), "McGill Curl Up")
        XCTAssertEqual(properName("farmer's carry"), "Farmer's Carry")
        XCTAssertEqual(normName(properName("tricep PUSHDOWNS")), normName("tricep pushdowns"), "same key")
        XCTAssertTrue(exerciseCatalogue.contains("Bench Press"))
    }

    func testBodyweightPossible() {
        let doc = parseDoc("11/30\nPush\nSissy squat-12/10/\nTricep extension-50-12/\n")
        XCTAssertTrue(bodyweightPossible(doc, s, "Pull ups"))
        XCTAssertTrue(bodyweightPossible(doc, s, "Pullups"))
        XCTAssertTrue(bodyweightPossible(doc, s, "Weighted dips"))
        XCTAssertTrue(bodyweightPossible(doc, s, "Sissy squat"), "logged without weight before")
        XCTAssertFalse(bodyweightPossible(doc, s, "Tricep extension"))
        XCTAssertFalse(bodyweightPossible(doc, s, "Lat pulldown"))
        XCTAssertFalse(bodyweightPossible(doc, s, "Bench"))
    }

    func testWorkoutDaysInferYears() {
        let text = "11/30\nPush\nBench-285-4/\n\n1/3\nPull\nRows-180-8/\n\n2/1/27\nLegs\n\n2/2/27\nLegs\nSquat-315-5/\n"
        let days = workoutDays(parseDoc(text), s, local(2027, 2, 2, 12))
        XCTAssertEqual(days.map { "\($0.year)-\($0.month)-\($0.day)" }, ["2026-11-30", "2027-1-3", "2027-2-2"],
                       "the empty 2/1 entry is left out")
        XCTAssertEqual(days[1].dayName, "Pull")
        XCTAssertEqual(days[1].exercises.first?.sets, [SetInput(weight: .number(180), reps: 8)])
    }

    func testEditSetInAPastWorkout() {
        let days = workoutDays(parseDoc(log), s, now)
        let out = editSet(log, entry: days[0].entry, "Bench", 1, a, s)
        XCTAssertEqual(out, "11/30\nPush\nBench-285-4/135-8/\nFlat bench-245-8/\n")
    }
}
