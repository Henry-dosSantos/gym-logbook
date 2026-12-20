import XCTest
@testable import DossierCore

// Switching a logged set between warm-up and working set, both ways, in any workout.

private let now = local(2026, 12, 2, 18)
private let s = defaultSettings
private let log = "11/30\nPush\nBench-285-4/270-5/\nFlat bench-245-8/\n"

final class WarmupSwitchTests: XCTestCase {
    private let w = SetInput(weight: .number(95), reps: 10)
    private let a = SetInput(weight: .number(135), reps: 8)
    private let b = SetInput(weight: .number(145), reps: 6)

    private func working(_ text: String, _ name: String = "Bench") -> [SetInput] {
        todayState(parseDoc(text), s, now).exercises.first(where: { $0.name == name })?.sets ?? []
    }

    private func day(_ warm: [SetInput], _ sets: [SetInput]) -> (String, Int) {
        var text = startDay(log, "Push", now)
        for set in warm { text = logWarmup(text, "Bench", set, s, now) }
        for set in sets { text = logSet(text, "Bench", set, s, now) }
        return (text, parseDoc(text).entries.count - 1)
    }

    func testFirstSetBecomesLastWarmup() {
        let (text, entry) = day([w], [a, b])
        let out = makeWarmup(text, entry: entry, "Bench", 0, s)
        XCTAssertEqual(todayWarmups(parseDoc(out), s, "Bench", now), [w, a])
        XCTAssertEqual(working(out), [b])
    }

    func testWarmupLineGoesAboveTheExerciseWhenNoneYet() {
        let (text, entry) = day([], [a, b])
        let out = makeWarmup(text, entry: entry, "Bench", 0, s)
        XCTAssertTrue(out.contains("\nBench (warm-up)-135-8/\nBench-145-6/"), out)
        XCTAssertEqual(working(out), [b])
    }

    func testOnlySetBecomesWarmupAndBack() {
        let (text, entry) = day([], [a])
        let warm = makeWarmup(text, entry: entry, "Bench", 0, s)
        XCTAssertEqual(working(warm), [])
        XCTAssertEqual(todayWarmups(parseDoc(warm), s, "Bench", now), [a])
        let back = makeWorkingSet(warm, entry: entry, "Bench", warmup: 0, s)
        XCTAssertEqual(working(back), [a])
        XCTAssertFalse(back.contains("warm-up"), back)
    }

    func testWarmupBecomesSetOne() {
        let (text, entry) = day([w, b], [a])
        let out = makeWorkingSet(text, entry: entry, "Bench", warmup: 1, s)
        XCTAssertEqual(working(out), [b, a])
        XCTAssertEqual(todayWarmups(parseDoc(out), s, "Bench", now), [w])
    }

    func testRoundTripKeepsTheLog() {
        let (text, entry) = day([w], [a, b])
        let there = makeWorkingSet(text, entry: entry, "Bench", warmup: 0, s)
        XCTAssertEqual(working(there), [w, a, b])
        let back = makeWarmup(there, entry: entry, "Bench", 0, s)
        XCTAssertEqual(working(back), [a, b])
        XCTAssertEqual(todayWarmups(parseDoc(back), s, "Bench", now), [w])
    }

    func testPastWorkoutAndOutOfRange() {
        let entry = workoutDays(parseDoc(log), s, now)[0].entry
        let out = makeWarmup(log, entry: entry, "Bench", 1, s)
        XCTAssertEqual(out, "11/30\nPush\nBench (warm-up)-270-5/\nBench-285-4/\nFlat bench-245-8/\n")
        XCTAssertEqual(makeWarmup(log, entry: entry, "Bench", 5, s), log)
        XCTAssertEqual(makeWorkingSet(log, entry: entry, "Bench", warmup: 0, s), log)
        XCTAssertEqual(makeWorkingSet(out, entry: entry, "Bench", warmup: 0, s),
                       "11/30\nPush\nBench-270-5/285-4/\nFlat bench-245-8/\n")
    }

    func testShorthandIsLeftAlone() {
        let text = "11/30\nPush\nBench-135-3x8/\n"
        let entry = parseDoc(text).entries.count - 1
        XCTAssertEqual(makeWarmup(text, entry: entry, "Bench", 0, s), text)
    }
}
