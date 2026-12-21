import XCTest
@testable import DossierCore

final class HomeStatsTests: XCTestCase {
    // December 2026: the 20th is a Sunday, so with a Sunday-first calendar the week of the 21st starts on the 20th.
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.firstWeekday = 1
        c.timeZone = Calendar.current.timeZone
        return c
    }

    private let text = """
    11/30/26
    Legs
    Squat-200-5/200-5/

    12/8/26
    Push
    Bench-100-10/100-10/

    12/15/26
    Legs
    Squat-200-5/200-5/200-5/
    Squat (warm-up)-45-10/

    12/17/26
    Push
    Bench-150-4/

    12/21/26
    Pull
    Row-100-8/
    """

    func testWeekMonthAndStreak() {
        let stats = homeStats(parseDoc(text), local(2026, 12, 21, 18), calendar: calendar)
        XCTAssertEqual(stats.weekWorkouts, 1)
        XCTAssertEqual(stats.lastWeekVolume, 3000 + 600)
        XCTAssertEqual(stats.priorWeekVolume, 2000)
        // This week, last week, the week of the 8th and the week of Nov 30.
        XCTAssertEqual(stats.weekStreak, 4)
        XCTAssertEqual(stats.monthWorkouts, 4)
        XCTAssertEqual(stats.monthSets, 2 + 3 + 1 + 1)
        XCTAssertEqual(stats.monthDays, [8, 15, 17, 21])
    }

    func testStreakHoldsBeforeThisWeeksFirstWorkout() {
        let stats = homeStats(parseDoc(text), local(2026, 12, 27, 9), calendar: calendar)
        XCTAssertEqual(stats.weekWorkouts, 0)
        XCTAssertEqual(stats.weekStreak, 4)
    }

    func testAGapEndsTheStreak() {
        let stats = homeStats(parseDoc(text), local(2027, 1, 10, 9), calendar: calendar)
        XCTAssertEqual(stats.weekStreak, 0)
    }

    func testLastSessionLeavesOutTodayAndWarmups() {
        let doc = parseDoc(text)
        let legs = lastSessionTotals(doc, dayKey: "legs", local(2026, 12, 21, 18), calendar: calendar)
        XCTAssertEqual(legs?.sets, 3)
        XCTAssertEqual(legs?.volume, 3000)
        XCTAssertEqual(legs.map { calendar.component(.day, from: $0.date) }, 15)
        XCTAssertNil(lastSessionTotals(doc, dayKey: "pull", local(2026, 12, 21, 18), calendar: calendar))
    }
}
