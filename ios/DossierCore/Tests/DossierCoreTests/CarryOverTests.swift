import XCTest
@testable import DossierCore

/// An exercise left out of one workout and done in the next (`Guest`): rows stay a Pull exercise.
final class CarryOverTests: XCTestCase {
    private let now = Calendar.log.date(from: DateComponents(year: 2026, month: 3, day: 20, hour: 12))!

    /// One workout a day from 3/1/26: "Pull: Rows Curls".
    private func log(_ workouts: [String]) -> Doc {
        parseDoc(workouts.enumerated().map { i, workout in
            let parts = workout.components(separatedBy: ": ")
            return "3/\(i + 1)/26\n\(parts[0])\n" + parts[1].split(separator: " ").map { "\($0)-100-8/100-8/\n" }.joined()
        }.joined(separator: "\n"))
    }

    private func day(_ n: Int) -> DayDate { DayDate(year: 2026, month: 3, day: n) }

    /// Rows left on the Pull of `from`, done on `on`.
    private func settings(_ moved: [(from: Int, on: Int)]) -> Settings {
        var out = defaultSettings
        out.guests = moved.map {
            Guest(carried: Carried(name: "Rows", dayName: "Pull", from: day($0.from), session: 1), day: day($0.on), session: 1)
        }
        return out
    }

    private func routine(_ doc: Doc, _ settings: Settings, _ key: String) -> Routine? {
        DossierCore.routine(doc, settings, dayKey: key, before: doc.entries.count)
    }

    private let twice = ["Pull: Chins Rows Curls", "Push: Bench Dips", "Pull: Chins Rows Curls", "Push: Bench Dips",
                         "Pull: Chins Curls", "Push: Bench Dips Rows", "Pull: Chins Curls", "Push: Bench Rows Dips"]

    func testAddingToAPlanStartsWithTheDaysOwnExercises() {
        let doc = log(twice), moved = settings([(5, 6), (7, 8)])
        XCTAssertEqual(Set(usualOn(doc, moved, day: "Push", now).map(\.name)), ["Bench", "Dips"], "not the rows moved there")
        let pull = usualOn(doc, moved, day: "Pull", now)
        XCTAssertEqual(pull.last?.name, "Rows", "done least often")
        XCTAssertEqual(pull.last?.day, day(8), "its last set, on whatever day")
        XCTAssertTrue(usualOn(doc, moved, day: "Legs", now).isEmpty)
    }

    func testMovedTwiceInARowPushNeverLearnsItAndPullKeepsIt() {
        let doc = log(twice), moved = settings([(5, 6), (7, 8)])
        XCTAssertEqual(routine(doc, moved, "push"), Routine(list: ["Bench", "Dips"], extras: []))
        XCTAssertEqual(routine(doc, moved, "pull"), Routine(list: ["Chins", "Rows", "Curls"], extras: []), "and where it stood")
        XCTAssertEqual(usualExercises(doc, moved, now, dayKey: "push"), ["Bench", "Dips"])
        XCTAssertFalse(upNext(doc, moved, now, dayKey: "push").contains("Rows"))
        XCTAssertEqual(typicalSessionSize(doc, moved, now, dayKey: "push"), 3)
    }

    /// The same workouts with rows put on Push by hand: the usual rule, two in a row join and leave.
    func testAddedByHandIsLearnedAsBefore() {
        let doc = log(twice)
        XCTAssertEqual(routine(doc, defaultSettings, "push")?.list.contains("Rows"), true)
        XCTAssertEqual(routine(doc, defaultSettings, "pull"), Routine(list: ["Chins", "Curls"], extras: ["Rows"]))
    }

    /// The answer kept for one set of guests is not given for another.
    func testTheCacheKnowsTheGuests() {
        let doc = log(twice)
        _ = routine(doc, defaultSettings, "push")
        XCTAssertEqual(routine(doc, settings([(5, 6), (7, 8)]), "push")?.list, ["Bench", "Dips"])
    }

    /// Put on Push and not done there either: skipped like any other.
    func testNotDoneThereEitherIsASkip() {
        let doc = log(["Pull: Chins Rows", "Pull: Chins Rows", "Pull: Chins", "Push: Bench", "Pull: Chins", "Push: Bench"])
        XCTAssertEqual(routine(doc, settings([(3, 4), (5, 6)]), "pull"), Routine(list: ["Chins"], extras: ["Rows"]))
    }

    func testItsSetsCountLikeAnyOther() {
        let doc = log(twice), moved = settings([(5, 6), (7, 8)])
        XCTAssertEqual(lastTime(doc, moved, "Rows", now)?.sets.count, 2)
        XCTAssertEqual(predictedSets(doc, moved, "Rows", now), predictedSets(doc, defaultSettings, "Rows", now))
    }

    func testMarkedOnceAndOnlyAwayFromHome() {
        let doc = log(twice), rows = Carried(name: "Rows", dayName: "Pull", from: day(5), session: 1)
        let marked = markingGuests(defaultSettings, [rows], in: doc.entries[5], now)
        XCTAssertEqual(marked, settings([(5, 6)]))
        XCTAssertEqual(markingGuests(marked, [rows], in: doc.entries[5], now), marked)
        XCTAssertEqual(markingGuests(defaultSettings, [rows], in: doc.entries[3], now), defaultSettings, "not logged there")
        XCTAssertEqual(markingGuests(defaultSettings, [rows], in: doc.entries[2], now), defaultSettings, "a Pull is its home")
    }

    func testAMovedWorkoutTakesItAlong() {
        let old = settings([(5, 6)])
        let push = movingGuests(old, from: (day(6), 1), to: (day(9), 1))
        XCTAssertEqual(push, settings([(5, 9)]))
        XCTAssertEqual(movingGuests(old, from: (day(5), 1), to: (day(4), 1)), settings([(4, 6)]))
    }

    func testOnThePlanAndOffAgain() {
        let push = PlannedWorkout(date: day(22), dayName: "Push", exercises: [PlannedExercise(name: "Bench", sets: [])])
        let rows = PlannedExercise(name: "Rows", sets: [])
        let with = push.carrying([rows, PlannedExercise(name: "Bench", sets: [])], from: "Pull", on: day(20), session: 1, [])
        XCTAssertEqual(with.exercises.map(\.name), ["Bench", "Rows"])
        XCTAssertEqual(with.carried?.map(\.name), ["Rows"], "Bench is Push's own")
        XCTAssertNotNil(with.carried("rows", []))
        XCTAssertEqual(with.dropping([]) { $0.from == self.day(20) }, push)
    }

    /// Done after all before its day came: it is not asked for again.
    func testDoneInTheMeantimeLeavesThePlan() {
        let rows = PlannedExercise(name: "Rows", sets: [])
        let push = PlannedWorkout(date: day(22), dayName: "Push", exercises: [])
        let plan = push.carrying([rows], from: "Pull", on: day(2), session: 1, [])
        let settings = defaultSettings
        let before = log(["Pull: Rows Chins", "Pull: Chins"]), after = log(["Pull: Rows Chins", "Pull: Chins", "Pull: Rows Chins"])
        XCTAssertEqual(plansWithoutDoneCarries([plan.date: plan], before, settings, now)[plan.date], plan)
        XCTAssertEqual(plansWithoutDoneCarries([plan.date: plan], after, settings, now)[plan.date], push)
    }

    func testOldPlansAndSettingsLoad() throws {
        let plan = PlannedWorkout(date: day(22), dayName: "Push", exercises: [])
        XCTAssertNil(try JSONDecoder().decode(PlannedWorkout.self, from: JSONEncoder().encode(plan)).carried)
        XCTAssertNil(try JSONDecoder().decode(Settings.self, from: Data(#"{"aliases":[],"exercises":{}}"#.utf8)).guests)
        let moved = settings([(5, 6)])
        XCTAssertEqual(try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(moved)), moved)
    }
}
