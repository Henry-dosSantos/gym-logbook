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
}
