import XCTest
@testable import DossierCore

/// A workout logged on the wrong day or at the wrong place.
final class MoveWorkoutTests: XCTestCase {
    private let now = local(2026, 12, 25, 20)
    private func day(_ d: Int, _ m: Int = 12) -> DayDate { DayDate(year: 2026, month: m, day: d) }

    private let log = """
    12/21/26
    Push
    Bench-290-3/

    12/24/26
    Pull (light)
    Rows (warm-up)-95-10/
    Rows (felt good)-185-8 (@8)/185-7/
    Superset:
    Curls-85-8/
    Face Pulls-60-12/
    Indoor Walk-3 mph-10 min
    Note: slept badly

    12/25/26
    Legs
    Squat-315-5/

    """

    private func lines(_ text: String, _ entry: Int) -> [String] {
        parseDoc(text).entries[entry].lines.map(\.text).filter { !$0.isEmpty }
    }

    func testEverythingInItGoesAlong() throws {
        let moved = try XCTUnwrap(moveWorkout(log, entry: 1, to: day(23), now))
        XCTAssertEqual(moved.entry, 1)
        XCTAssertEqual(lines(moved.text, 1), ["12/23/26"] + lines(log, 1).dropFirst())
        XCTAssertEqual(lines(moved.text, 0), lines(log, 0))
        XCTAssertEqual(lines(moved.text, 2), lines(log, 2))
        // And back again, exactly as it was.
        XCTAssertEqual(moveWorkout(moved.text, entry: 1, to: day(24), now)?.text, log)
    }

    func testItStandsWhereItBelongsByDate() throws {
        let earlier = try XCTUnwrap(moveWorkout(log, entry: 1, to: day(2), now))
        XCTAssertEqual(earlier.entry, 0)
        XCTAssertEqual(entryDays(parseDoc(earlier.text), now), [day(2), day(21), day(25)])
        let later = try XCTUnwrap(moveWorkout(log, entry: 0, to: day(22), now))
        XCTAssertEqual(later.entry, 0)
        let last = try XCTUnwrap(moveWorkout("12/21/26\nPush\nBench-290-3/\n\n12/22/26\nPull\nRows-185-8/\n", entry: 0, to: day(25), now))
        XCTAssertEqual(last.entry, 1)
        XCTAssertEqual(last.text, "12/22/26\nPull\nRows-185-8/\n\n12/25/26\nPush\nBench-290-3/\n")
    }

    func testOnADayWithAWorkoutItIsTheSecond() throws {
        let moved = try XCTUnwrap(moveWorkout(log, entry: 1, to: day(21), now))
        XCTAssertEqual(moved.entry, 1)
        let entries = parseDoc(moved.text).entries
        XCTAssertEqual(entries.map(\.session), [1, 2, 1])
        XCTAssertEqual(entries[1].dateLine.text, "12/21/26 #2")
        XCTAssertEqual(entries[1].dayRaw, "Pull")
        XCTAssertEqual(lines(moved.text, 0), lines(log, 0))
    }

    func testWordsOnTheDateLineStay() throws {
        let text = "12/20/26 push at 11 pm\nBench-290-3/\n"
        XCTAssertEqual(moveWorkout(text, entry: 0, to: day(19), now)?.text, "12/19/26 push at 11 pm\nBench-290-3/\n")
    }

    func testNothingToMove() {
        XCTAssertNil(moveWorkout(log, entry: 1, to: day(24), now))
        XCTAssertNil(moveWorkout(log, entry: 9, to: day(20), now))
    }

    func testAPickGoesWithItsWorkout() {
        let settings = settingNextPick(defaultSettings, "Curls", 90, in: parseDoc(log).entries[1], now)
        let moved = moveWorkout(log, entry: 1, to: day(21), now)!
        let after = movingPicks(settings, from: (day(24), 1), to: (day(21), 2))
        XCTAssertEqual(pickedWeight(parseDoc(moved.text), after, "Curls", local(2026, 12, 28, 9)), 90)
    }

    func testThePlaceOfAPastWorkout() {
        let home = setPlace(log, entry: 1, .home)
        XCTAssertEqual(tagsOf(parseDoc(home).entries[1]), DayTags(effort: .light, place: .home))
        XCTAssertEqual(tagsOf(parseDoc(home).entries[2]), DayTags())
        XCTAssertEqual(setPlace(home, entry: 1, .gym), log)
    }
}
