import XCTest
@testable import DossierCore

final class GoalPathTests: XCTestCase {
    private let now = Calendar.log.startOfDay(for: Date(timeIntervalSince1970: 1_800_000_000))
    private func day(_ n: Double) -> Date { now.addingTimeInterval(n * 86400) }

    private func point(_ days: Double, _ weight: Double, _ reps: Int) -> ProgressPoint {
        let set = SetInput(weight: .number(weight), reps: reps)
        return ProgressPoint(date: day(days), oneRm: estimate1RM(weight, Double(reps)) ?? weight, best: set, setsText: "",
                             dayLabel: "", sets: [set])
    }

    func testActualGoal() throws {
        let path = GoalPath(Goal(weight: 215, reps: 5, date: day(84), mode: .actual),
                            [point(-200, 150, 5), point(-30, 195, 5), point(-7, 230, 3), point(-1, 205, 5)], now: now)
        // The session 200 days back is out of sight; the one at 3 reps counts for what it is worth at 5.
        XCTAssertEqual(path.steps.map { $0.value.rounded() }, [195, 215, 205])
        XCTAssertEqual(try XCTUnwrap(path.toGo), 10, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(path.perWeek), 10.0 / 12, accuracy: 0.001)
        XCTAssertFalse(path.reached)
    }

    func testEstimatedGoalIsMeasuredAtItsOwnReps() throws {
        let same = GoalPath(Goal(weight: 215, reps: 5, date: day(84)), [point(-1, 205, 5)], now: now)
        XCTAssertEqual(try XCTUnwrap(same.toGo), 10, accuracy: 0.5)
        let more = GoalPath(Goal(weight: 215, reps: 5, date: day(84)), [point(-1, 205, 6)], now: now)
        XCTAssertLessThan(try XCTUnwrap(more.toGo), try XCTUnwrap(same.toGo))
    }

    func testReachedAndNothingToMeasure() {
        let there = GoalPath(Goal(weight: 200, reps: 5, date: day(84), reachedOn: nil), [point(-1, 205, 5)], now: now)
        XCTAssertTrue(there.reached)
        XCTAssertNil(there.toGo)
        let none = GoalPath(Goal(weight: 200, reps: 10, date: day(84), mode: .actual), [], now: now)
        XCTAssertTrue(none.steps.isEmpty)
        XCTAssertNil(none.toGo)
        XCTAssertFalse(none.reached)
        XCTAssertEqual(none.sampled(4), [])
    }

    func testLessThanAWeekHasNoWeeklyShare() {
        let path = GoalPath(Goal(weight: 215, reps: 5, date: day(3), mode: .actual), [point(-1, 205, 5)], now: now)
        XCTAssertNotNil(path.toGo)
        XCTAssertNil(path.perWeek)
    }

    func testSamples() {
        let path = GoalPath(Goal(weight: 300, reps: 5, date: day(84), mode: .actual),
                            [point(-20, 100, 5), point(-10, 200, 5), point(0, 100, 5)], now: now)
        let line = path.sampled(5)
        XCTAssertEqual(line.count, 5)
        for (got, want) in zip(line, [100.0, 150, 200, 150, 100]) { XCTAssertEqual(got, want, accuracy: 0.001) }
        let one = GoalPath(Goal(weight: 300, reps: 5, date: day(84), mode: .actual), [point(-1, 205, 5)], now: now)
        XCTAssertEqual(one.sampled(3), [205, 205, 205])
    }

    /// The goal's day and the day it was reached are days, not moments: they stay through a flight west.
    func testAGoalKeepsItsDaysInAnotherTimeZone() throws {
        let home = NSTimeZone.default
        defer { NSTimeZone.default = home }
        NSTimeZone.default = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        let due = DayDate(year: 2027, month: 3, day: 1), hit = DayDate(year: 2027, month: 2, day: 3)
        var goal = Goal(weight: 225, reps: 3, date: Calendar.log.startOfDay(for: due.date()))
        goal.reachedOn = Calendar.log.startOfDay(for: hit.date())
        let saved = try JSONEncoder().encode(goal)
        for zone in ["America/Los_Angeles", "Pacific/Honolulu", "Asia/Tokyo", "Pacific/Kiritimati"] {
            NSTimeZone.default = try XCTUnwrap(TimeZone(identifier: zone))
            let read = try JSONDecoder().decode(Goal.self, from: saved)
            XCTAssertEqual(DayDate(read.date), due, zone)
            XCTAssertEqual(read.reachedOn.map { DayDate($0) }, hit, zone)
            // One that was open all along moves too.
            XCTAssertEqual(DayDate(goal.date), due, zone)
        }
    }

    /// A goal saved before its days were written has only the moments.
    func testAGoalFromBeforeItsDaysWereKeptStillReads() throws {
        let moment = Calendar.log.startOfDay(for: DayDate(year: 2027, month: 3, day: 1).date())
        let json = #"{"weight":225,"reps":3,"mode":"actual","date":\#(moment.timeIntervalSinceReferenceDate)}"#
        let goal = try JSONDecoder().decode(Goal.self, from: Data(json.utf8))
        XCTAssertEqual(DayDate(goal.date), DayDate(year: 2027, month: 3, day: 1))
        XCTAssertNil(goal.reachedOn)
    }
}
