import XCTest
@testable import DossierCore

/// Time away until a day the user picks (`goingAway`, `backEarly`).
final class AwayTests: XCTestCase {
    private let ppl = ["Push", "Pull", "Legs"]
    private let settings = defaultSettings
    private let rotation = Schedule(mode: .rotation, restEvery: 3)
    private let doc = parseDoc("12/25/26\nPush\nBench-185-5/\n\n12/26/26\nPull\nRows-185-5/\n\n12/28/26\nLegs\nSquat-225-5/\n")
    /// Wednesday, December 30: Push is next, and the day before was a rest day.
    private let now = local(2026, 12, 30, 9)

    private func d(_ month: Int, _ day: Int) -> DayDate { DayDate(year: month == 12 ? 2026 : 2027, month: month, day: day) }

    private func plan(_ date: DayDate, _ name: String, reps: Int = 5, chosen: Bool? = nil) -> PlannedWorkout {
        PlannedWorkout(date: date, dayName: name,
                       exercises: isRestDay(name) ? [] : [PlannedExercise(name: "Bench", sets: [SetInput(weight: .number(100), reps: reps)])],
                       chosen: chosen)
    }

    private func plans(_ list: PlannedWorkout...) -> [DayDate: PlannedWorkout] {
        Dictionary(uniqueKeysWithValues: list.map { ($0.date, $0) })
    }

    private func away(_ plans: [DayDate: PlannedWorkout], _ from: DayDate, _ until: DayDate,
                      _ schedule: Schedule? = nil) -> [DayDate: PlannedWorkout] {
        goingAway(plans, from: from, until: until, schedule ?? rotation, doc, now, split: ppl)
    }

    private func back(_ plans: [DayDate: PlannedWorkout], _ on: DayDate, _ schedule: Schedule? = nil) -> [DayDate: PlannedWorkout] {
        backEarly(plans, on: on, schedule ?? rotation, doc, now, split: ppl)
    }

    func testTheNextWorkoutWaitsForTheDayAfter() {
        let trip = away([:], d(12, 30), d(1, 3))
        XCTAssertEqual(DossierCore.trip(trip, on: d(1, 1)), d(12, 30)...d(1, 3))
        XCTAssertNil(DossierCore.trip(trip, on: d(1, 4)))
        let next = firstWorkout(after: d(1, 3), trip, rotation, doc, settings, now, split: ppl)
        XCTAssertEqual(next?.day, d(1, 4))
        XCTAssertEqual(next?.name, "Push")
        var sundayFirst = Calendar.log
        sundayFirst.firstWeekday = 1
        let week = weekStrip(doc, settings, rotation, now, split: ppl, planned: trip.mapValues(\.dayName),
                             away: Set(trip.keys), calendar: sundayFirst)
        XCTAssertEqual(week.filter(\.away).map(\.date), [d(12, 30), d(12, 31), d(1, 1), d(1, 2)])
        XCTAssertTrue(week.filter(\.away).allSatisfy { $0.state == .rest })
    }

    func testAPlanWithItsSetsWaitsAndComesBack() {
        let saved = plans(plan(d(12, 30), "Push", reps: 7), plan(d(12, 31), "Pull", reps: 8))
        let trip = away(saved, d(12, 30), d(1, 3))
        XCTAssertEqual(trip[d(1, 4)]?.exercises, saved[d(12, 30)]?.exercises)
        XCTAssertEqual(trip[d(1, 5)]?.exercises, saved[d(12, 31)]?.exercises)
        // Home on Friday: both come forward again.
        let home = back(trip, d(1, 1))
        XCTAssertEqual(DossierCore.trip(home, on: d(12, 31)), d(12, 30)...d(12, 31), "the days away stay away in History")
        XCTAssertNil(home[d(1, 1)]?.away)
        XCTAssertEqual(home[d(1, 1)]?.exercises, saved[d(12, 30)]?.exercises)
        XCTAssertEqual(home[d(1, 2)]?.exercises, saved[d(12, 31)]?.exercises)
        // Never left after all.
        let never = back(trip, d(12, 30))
        XCTAssertEqual(never.mapValues(\.exercises), saved.mapValues(\.exercises))
    }

    func testAwayDaysKeepTheirDatesWhenTheScheduleMoves() {
        let trip = away([:], d(12, 30), d(1, 9))
        XCTAssertEqual(plansFollowingSchedule(trip, rotation, doc, now, split: ppl), trip)
        XCTAssertEqual(plansFollowingSchedule(trip, rotation, doc, local(2027, 1, 5, 9), split: ppl), trip)
    }

    func testMovingTheLastDay() {
        let saved = plans(plan(d(12, 30), "Push", reps: 7))
        let trip = away(saved, d(12, 30), d(1, 9))
        let shorter = away(trip, d(12, 30), d(1, 1))
        XCTAssertEqual(DossierCore.trip(shorter, on: d(12, 30)), d(12, 30)...d(1, 1))
        XCTAssertEqual(shorter[d(1, 2)]?.exercises, saved[d(12, 30)]?.exercises)
        let longer = away(shorter, d(12, 30), d(1, 5))
        XCTAssertEqual(DossierCore.trip(longer, on: d(12, 30)), d(12, 30)...d(1, 5))
        XCTAssertEqual(longer[d(1, 6)]?.exercises, saved[d(12, 30)]?.exercises)
    }

    private func move(_ plans: [DayDate: PlannedWorkout], _ trip: ClosedRange<DayDate>, _ from: DayDate, _ until: DayDate,
                      _ schedule: Schedule? = nil, now: Date? = nil) -> [DayDate: PlannedWorkout] {
        movingTrip(plans, trip, from: from, until: until, schedule ?? rotation, doc, now ?? self.now, split: ppl)
    }

    func testMovingTheFirstDay() {
        let saved = plans(plan(d(12, 30), "Push", reps: 7), plan(d(12, 31), "Pull", reps: 8))
        let trip = away(saved, d(12, 30), d(1, 5))
        // Leaving two days later: both workouts are done before the trip.
        let later = move(trip, d(12, 30)...d(1, 5), d(1, 1), d(1, 5))
        XCTAssertEqual(DossierCore.trip(later, on: d(1, 3)), d(1, 1)...d(1, 5))
        XCTAssertEqual(later[d(12, 30)]?.exercises, saved[d(12, 30)]?.exercises)
        XCTAssertEqual(later[d(12, 31)]?.exercises, saved[d(12, 31)]?.exercises)
        // Leaving earlier again gives the same as choosing those days at once.
        XCTAssertEqual(move(later, d(1, 1)...d(1, 5), d(12, 30), d(1, 5)), trip)
        // To days that share none with the old ones.
        let moved = move(trip, d(12, 30)...d(1, 5), d(1, 10), d(1, 12))
        XCTAssertNil(DossierCore.trip(moved, on: d(1, 5)))
        XCTAssertEqual(DossierCore.trip(moved, on: d(1, 10)), d(1, 10)...d(1, 12))
        XCTAssertEqual(moved[d(12, 30)]?.exercises, saved[d(12, 30)]?.exercises)
    }

    func testMovingTheFirstDayInAWeeklySchedule() {
        let weekly = Schedule(mode: .weekly, weekly: ["Rest", "Push", "Pull", "Legs", "Push", "Pull", "Rest"], guessed: false)
        let saved = plans(plan(d(12, 31), "Push", reps: 9, chosen: true), plan(d(1, 1), "Solid Core", chosen: true))
        let trip = away(saved, d(12, 30), d(1, 3), weekly)
        let later = move(trip, d(12, 30)...d(1, 3), d(1, 1), d(1, 3), weekly)
        XCTAssertEqual(later[d(12, 31)], saved[d(12, 31)])
        XCTAssertEqual(later[d(1, 1)]?.isAway, true)
        XCTAssertEqual(back(later, d(1, 1), weekly), saved)
    }

    func testATripThatHasBegunKeepsItsFirstDays() {
        let trip = away([:], d(12, 30), d(1, 5))
        let longer = move(trip, d(12, 30)...d(1, 5), d(1, 1), d(1, 8), now: local(2027, 1, 1, 9))
        XCTAssertEqual(DossierCore.trip(longer, on: d(1, 1)), d(12, 30)...d(1, 8))
    }

    func testAWeeklyScheduleKeepsWhatEachDateHeld() {
        let weekly = Schedule(mode: .weekly, weekly: ["Rest", "Push", "Pull", "Legs", "Push", "Pull", "Rest"], guessed: false)
        let saved = plans(plan(d(12, 31), "Push", reps: 9, chosen: true), plan(d(1, 1), "Rest", chosen: true),
                          plan(d(1, 6), "Legs", reps: 4, chosen: true))
        let trip = away(saved, d(12, 30), d(1, 3), weekly)
        XCTAssertEqual(trip[d(12, 31)]?.isAway, true)
        XCTAssertEqual(trip[d(1, 6)], saved[d(1, 6)])
        XCTAssertEqual(back(trip, d(12, 30), weekly), saved)
        XCTAssertEqual(firstWorkout(after: d(1, 3), trip, weekly, doc, settings, now)?.name, "Push")
    }

    func testAClassComesBackOnItsDay() {
        let saved = plans(plan(d(1, 1), "Solid Core", chosen: true))
        let trip = away(saved, d(12, 30), d(1, 3))
        XCTAssertEqual(trip[d(1, 1)]?.dayName, restDayName)
        XCTAssertEqual(back(trip, d(12, 30))[d(1, 1)]?.dayName, "Solid Core")
    }

    func testTodayTrainedIsNoDayOfATrip() {
        let trained = parseDoc("12/30/26\nPush\nBench-185-5/\n")
        XCTAssertEqual(firstFreeDay(trained, now), d(12, 31))
        let trip = goingAway([:], from: d(12, 30), until: d(1, 1), rotation, trained, now, split: ppl)
        XCTAssertNil(trip[d(12, 30)])
        XCTAssertEqual(DossierCore.trip(trip, on: d(1, 1)), d(12, 31)...d(1, 1))
        XCTAssertEqual(goingAway([:], from: d(12, 30), until: d(12, 30), rotation, trained, now, split: ppl), [:])
    }

    func testAnotherTripFurtherOnStays() {
        let later = away([:], d(1, 10), d(1, 20))
        let both = away(later, d(1, 5), d(1, 12))
        XCTAssertEqual(DossierCore.trip(both, on: d(1, 5)), d(1, 5)...d(1, 20))
    }

    func testAwayDaysAreSavedAndOldPlansStillLoad() throws {
        let trip = away(plans(plan(d(1, 1), "Solid Core", chosen: true)), d(12, 30), d(1, 3))
        let data = try JSONEncoder().encode(Array(trip.values))
        XCTAssertEqual(Set(try JSONDecoder().decode([PlannedWorkout].self, from: data)), Set(trip.values))
        let old = #"[{"date":{"year":2026,"month":12,"day":30},"dayName":"Push","exercises":[]}]"#
        XCTAssertFalse(try JSONDecoder().decode([PlannedWorkout].self, from: Data(old.utf8))[0].isAway)
    }

    func testWeeksBeforeAndAfter() {
        let next = weekStrip(doc, settings, rotation, now, split: ppl, weeks: 1)
        XCTAssertEqual(next.map(\.date).first, firstDayOfWeek(d(12, 30)).adding(days: 7))
        XCTAssertFalse(next.contains(where: \.isToday))
        XCTAssertFalse(next.contains { $0.state == .none })
        let before = weekStrip(doc, settings, rotation, now, split: ppl, weeks: -1)
        XCTAssertEqual(before.first { $0.date == d(12, 25) }?.state, .done("Push"))
        XCTAssertFalse(before.contains { if case .planned = $0.state { return true } else { return false } })
    }
}
