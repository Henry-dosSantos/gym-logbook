import XCTest
@testable import DossierCore

private let now = local(2026, 12, 2, 18)
private let s = defaultSettings

private let past = """
11/30
Push
Bench-285-4/270-5/
Superset:
Tricep pushdowns-175-6/175-6/
Db lat raises-35-10/35-9/
Note: Felt good.
"""

private let pair = ["Tricep pushdowns", "Db lat raises"]

final class SupersetTests: XCTestCase {
    func testReadsBlocksAsWrittenInTheLog() {
        let doc = parseDoc(past)
        XCTAssertEqual(supersets(doc.entries[0], s.aliases), [pair])
        // Indented lines too, and a lone exercise under the header is not a superset.
        let other = parseDoc("1/1\nPush\nSuperset:\n    A-1-1/\n    B-2-2/\n\n1/2\nPull\nSuperset:\nC-1-1/\nNote: x\nD-1-1/")
        XCTAssertEqual(supersets(other.entries[0], s.aliases), [["A", "B"]])
        XCTAssertEqual(supersets(other.entries[1], s.aliases), [])
    }

    func testLastSessionSupersetsComeBack() {
        let text = past + "\n\n12/2\nPush\n"
        XCTAssertEqual(lastSessionSupersets(parseDoc(text), s, dayKey: "push", now), [pair])
    }

    func testLoggingAPairOpensABlockAndKeepsOthersAboveIt() {
        var text = past + "\n\n12/2/26\nPush\nBench-285-4/\n"
        text = logSet(text, "Tricep pushdowns", SetInput(weight: .number(175), reps: 6), s, now, superset: pair)
        text = logSet(text, "Db lat raises", SetInput(weight: .number(35), reps: 10), s, now, superset: pair)
        text = logSet(text, "Tricep pushdowns", SetInput(weight: .number(175), reps: 5), s, now, superset: pair)
        // An exercise outside the pair goes above the block, so it does not join it.
        text = logSet(text, "Skull crushers", SetInput(weight: .number(60), reps: 8), s, now)
        XCTAssertTrue(text.hasSuffix("""
        12/2/26
        Push
        Bench-285-4/
        Skull crushers-60-8/
        Superset:
        Tricep pushdowns-175-6/175-5/
        Db lat raises-35-10/

        """), text)
        let today = parseDoc(text).entries.last!
        XCTAssertEqual(supersets(today, s.aliases), [pair])
        XCTAssertEqual(todayState(parseDoc(text), s, now).exercises.map(\.sets.count), [1, 1, 2, 1])
    }

    func testWarmupsStayOutOfTheBlock() {
        var text = past + "\n\n12/2/26\nPush\n"
        text = logSet(text, "Tricep pushdowns", SetInput(weight: .number(175), reps: 6), s, now, superset: pair)
        text = logWarmup(text, "Db lat raises", SetInput(weight: .number(15), reps: 12), s, now)
        text = logSet(text, "Db lat raises", SetInput(weight: .number(35), reps: 10), s, now, superset: pair)
        XCTAssertTrue(text.hasSuffix("""
        Push
        Db lat raises (warm-up)-15-12/
        Superset:
        Tricep pushdowns-175-6/
        Db lat raises-35-10/

        """), text)
    }

    func testJoinMovesLoggedLinesIntoOneBlock() {
        let text = past + "\n\n12/2/26\nPush\nTricep pushdowns-175-6/\nBench-285-4/\nDb lat raises-35-10/\nNote: Gym was busy.\n"
        let out = joinSuperset(text, entry: 1, pair, s)
        XCTAssertTrue(out.hasSuffix("""
        Push
        Bench-285-4/
        Note: Gym was busy.
        Superset:
        Tricep pushdowns-175-6/
        Db lat raises-35-10/

        """), out)
        XCTAssertEqual(supersets(parseDoc(out).entries[1], s.aliases), [pair])
        // Splitting puts both back above where the block was, and the header goes.
        let split = leaveSuperset(out, entry: 1, "Db lat raises", s)
        XCTAssertEqual(supersets(parseDoc(split).entries[1], s.aliases), [])
        XCTAssertFalse(split.hasSuffix("Superset:\n"), split)
        XCTAssertEqual(split.components(separatedBy: "Superset:").count, 2, split) // only the past one
        XCTAssertEqual(todayState(parseDoc(split), s, now).exercises.map(\.sets.count).reduce(0, +), 3)
    }

    func testLeavingATripleKeepsTheOtherTwo() {
        let text = "12/2/26\nPush\nSuperset:\nA-1-1/\nB-2-2/\nC-3-3/\n"
        let out = leaveSuperset(text, entry: 0, "B", s)
        XCTAssertEqual(out, "12/2/26\nPush\nB-2-2/\nSuperset:\nA-1-1/\nC-3-3/\n")
    }

    func testUndoAndDeleteDropAnEmptyHeader() {
        let text = "12/2/26\nPush\nBench-1-1/\nSuperset:\nA-1-1/\n"
        XCTAssertEqual(undoSet(text, "A", s, now), "12/2/26\nPush\nBench-1-1/\n")
        XCTAssertEqual(deleteExercise(text, entry: 0, "A", s), "12/2/26\nPush\nBench-1-1/\n")
        // Deleting its only set from the set's own card.
        XCTAssertEqual(editSet(text, entry: 0, "A", 0, nil, s), "12/2/26\nPush\nBench-1-1/\n")
        // One of a pair: the header stays for the other.
        let pair = "12/2/26\nPush\nSuperset:\nA-1-1/\nB-2-2/\n"
        XCTAssertEqual(editSet(pair, entry: 0, "A", 0, nil, s), "12/2/26\nPush\nSuperset:\nB-2-2/\n")
    }

    func testTurningTheOnlySetIntoAWarmupLeavesNoEmptyHeader() {
        let text = "12/2/26\nPush\nBench-1-1/\nSuperset:\nA-1-1/\n"
        let warm = makeWarmup(text, entry: 0, "A", 0, s)
        XCTAssertFalse(warm.contains("Superset:"))
        XCTAssertEqual(warmups(parseDoc(warm).entries[0], "A", s), [SetInput(weight: .number(1), reps: 1)])
        // A block left with only a warm-up, then that deleted.
        let only = "12/2/26\nPush\nBench-1-1/\nSuperset:\nA (warm-up)-1-1/\n"
        XCTAssertEqual(deleteWarmup(only, entry: 0, "A", 0, s), "12/2/26\nPush\nBench-1-1/\n")
    }
}

final class SupersetStepTests: XCTestCase {
    func testAlternatesAndRestsAfterThePair() {
        let a = (name: "A", done: false), b = (name: "B", done: false)
        XCTAssertEqual(supersetStep([a, b], after: "A", s.aliases), .partner("B"))
        XCTAssertEqual(supersetStep([a, b], after: "B", s.aliases), .round("A"))
    }

    func testOneFinishedLeavesTheOtherAlone() {
        XCTAssertEqual(supersetStep([("A", true), ("B", false)], after: "B", s.aliases), .alone)
        XCTAssertEqual(supersetStep([("A", false), ("B", true)], after: "A", s.aliases), .alone)
        // A finishes on its last set: B still has one, so B comes straight away.
        XCTAssertEqual(supersetStep([("A", true), ("B", false)], after: "A", s.aliases), .partner("B"))
        // B finishes first: the round goes back to A after the rest.
        XCTAssertEqual(supersetStep([("A", false), ("B", true)], after: "B", s.aliases), .round("A"))
    }

    func testThreeExercises() {
        let m = [("A", false), ("B", true), ("C", false)].map { (name: $0.0, done: $0.1) }
        XCTAssertEqual(supersetStep(m, after: "A", s.aliases), .partner("C"))
        XCTAssertEqual(supersetStep(m, after: "C", s.aliases), .round("A"))
    }

    func testTheRoundARestComesAfter() {
        typealias Member = (name: String, done: Bool, sets: Int)
        func round(_ members: [Member], _ current: String) -> [String] { supersetRound(members, after: current, s.aliases) }
        XCTAssertEqual(round([("A", false, 1), ("B", false, 1)], "B"), ["B", "A"])
        // The last round: A had its last set in it.
        XCTAssertEqual(round([("A", true, 3), ("B", true, 3)], "B"), ["B", "A"])
        // B goes on by itself, with A done a round ago or more.
        XCTAssertEqual(round([("A", true, 3), ("B", false, 4)], "B"), ["B"])
        // Done before the two were joined, or marked as one that couldn't be done.
        XCTAssertEqual(round([("A", true, 3), ("B", false, 1)], "B"), ["B"])
        XCTAssertEqual(round([("A", true, 0), ("B", false, 1)], "B"), ["B"])
        XCTAssertEqual(round([("A", false, 2), ("B", true, 1), ("C", false, 2)], "C"), ["C", "A"])
        XCTAssertEqual(round([], "B"), ["B"])
    }

    func testSwitchingAnExerciseChangesOnlyThatWorkout() {
        let text = past + "\n\n12/2\nPush\nBench (warm-up)-135-5/\nBench-285-4/\nSuperset:\nTricep pushdowns-175-6/\nDb lat raises-35-10/\n"
        let entry = parseDoc(text).entries.count - 1
        var out = switchExercise(text, entry: entry, from: "Bench", to: "Incline press", s)
        XCTAssertEqual(out, past + "\n\n12/2\nPush\nIncline press (warm-up)-135-5/\nIncline press-285-4/\nSuperset:\nTricep pushdowns-175-6/\nDb lat raises-35-10/\n")
        out = switchExercise(text, entry: entry, from: "Db lat raises", to: "Cable lat raises", s)
        XCTAssertTrue(out.hasPrefix(past))
        XCTAssertEqual(supersets(parseDoc(out).entries[entry], s.aliases), [["Tricep pushdowns", "Cable lat raises"]])
        XCTAssertEqual(switchExercise(text, entry: 9, from: "Bench", to: "Dips", s), text)
    }
}
