import XCTest
@testable import DossierCore

final class DayNamesTests: XCTestCase {
    private let log = """
    12/1/26
    Push
    Bench-200-5/

    12/3/26
    Upper (light)
    Bench-180-5/

    12/5/26 Upper - short one
    Rows-150-8/

    12/7/26
    Push
    Bench-205-5/
    """

    func testRenameKeepsTagsAndNotes() {
        let r = renameDay(log, from: "upper", to: "Upper body")
        XCTAssertEqual(r.changed.count, 2)
        XCTAssertTrue(r.text.contains("12/3/26\nUpper body (light)\nBench"), r.text)
        XCTAssertTrue(r.text.contains("12/5/26 Upper body - short one\n"), r.text)
        let doc = parseDoc(r.text)
        XCTAssertEqual(doc.entries.map(\.dayKey), ["push", "upper body", "upper body", "push"])
        XCTAssertEqual(tagsOf(doc.entries[1]).effort, .light)
    }

    func testRenameOneWorkoutOnly() {
        let text = renameWorkout(log, entry: 1, to: "Legs")
        let doc = parseDoc(text)
        XCTAssertEqual(doc.entries.map(\.dayKey), ["push", "legs", "upper", "push"])
        XCTAssertEqual(tagsOf(doc.entries[1]).effort, .light)
        XCTAssertTrue(text.contains("12/5/26 Upper - short one\n"), text)
        XCTAssertEqual(renameWorkout(log, entry: 9, to: "Legs"), log)
    }

    func testMergeAndUnmerge() {
        let now = local(2026, 12, 8, 10)
        let merged = mergeDays(log, from: "Upper", into: "Push", now)
        XCTAssertEqual(parseDoc(merged.text).entries.map(\.dayKey), ["push", "push", "push", "push"])
        let merge = merged.merge!
        XCTAssertEqual(merge.workouts.map(\.entry), [1, 2])
        // A Push workout logged after the merge stays Push when it is undone.
        let later = merged.text + "\n\n12/9/26\nPush\nBench-210-5/\n"
        let back = unmergeDays(later, merge)
        XCTAssertEqual(parseDoc(back).entries.map(\.dayKey), ["push", "upper", "upper", "push", "push"])
        XCTAssertTrue(back.contains("12/3/26\nUpper (light)\n"), back)
        XCTAssertTrue(back.contains("12/5/26 Upper - short one\n"), back)
        // The merge record survives a round trip through JSON.
        let data = try! JSONEncoder().encode(merge)
        XCTAssertEqual(try! JSONDecoder().decode(DayMerge.self, from: data), merge)
    }

    func testSplitFollowsARename() {
        let split = ["Push", "Pull", "Legs"]
        XCTAssertEqual(renamedDays(split, from: "push", to: "Chest", once: true), ["Chest", "Pull", "Legs"])
        XCTAssertEqual(renamedDays(split, from: "Push", to: "Pull", once: true), ["Pull", "Legs"])
        XCTAssertEqual(renamedDays(split, from: "Upper", to: "Push", once: true), split)
        // A weekly schedule keeps its seven days.
        let week = ["Rest", "Push", "Pull", "Rest", "Push", "Pull", "Rest"]
        XCTAssertEqual(renamedDays(week, from: "Pull", to: "Push", once: false),
                       ["Rest", "Push", "Push", "Rest", "Push", "Push", "Rest"])
    }

    func testNothingToMerge() {
        XCTAssertNil(mergeDays(log, from: "Push", into: "push", Date()).merge)
        XCTAssertNil(mergeDays(log, from: "Legs", into: "Push", Date()).merge)
        XCTAssertEqual(renameDay(log, from: "Push", to: "  ").text, log)
    }
}
