import XCTest
@testable import DossierCore

final class PlanNotesTests: XCTestCase {
    private let settings = Settings(aliases: [])
    private let now = DayDate(year: 2027, month: 1, day: 2).date()
    private var today: DayDate { DayDate(now) }

    private func plan(_ note: String? = "Coach: easy today (3/4 depth)") -> PlannedWorkout {
        PlannedWorkout(date: today, dayName: "Push", exercises: [
            PlannedExercise(name: "Bench Press", sets: [SetInput(weight: .number(185), reps: 5)], note: "slow on the\nway down"),
            PlannedExercise(name: "Dips", sets: [SetInput(weight: nil, reps: 8)])
        ], note: note)
    }

    private func log(_ text: String, _ name: String, _ plan: PlannedWorkout?) -> String {
        addPlanNotes(logSet(text, name, SetInput(weight: .number(185), reps: 5), settings, now), before: parseDoc(text), plan,
                     settings, now)
    }

    func testOldPlansLoadAndNotesAreKept() throws {
        let old = #"[{"date":{"year":2027,"month":1,"day":2},"dayName":"Push","exercises":[{"name":"Bench","sets":[]}]}]"#
        let read = try JSONDecoder().decode([PlannedWorkout].self, from: Data(old.utf8))
        XCTAssertNil(read[0].note)
        XCTAssertNil(read[0].exercises[0].note)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(read), as: UTF8.self).contains("note"))
        let back = try JSONDecoder().decode(PlannedWorkout.self, from: JSONEncoder().encode(plan()))
        XCTAssertEqual(back, plan())
        XCTAssertEqual(back.exercises[0].note, "slow on the way down", "one line")
        var blank = plan()
        blank.note = "  \n "
        XCTAssertNil(blank.note)
    }

    func testGoIntoTheLogWithTheFirstSetOnly() {
        let staged = startDay("", "Push", now)
        var text = log(staged, "Bench Press", plan())
        XCTAssertEqual(workoutNote(parseDoc(text), now), "Coach: easy today (3/4 depth)")
        func note(_ name: String) -> String? { exercisesOf(todayEntry(parseDoc(text), now)!, settings).first { $0.name == name }?.note }
        XCTAssertEqual(note("Bench Press"), "slow on the way down")
        // Deleted by the user: the next set doesn't bring them back.
        text = setExerciseNote(setWorkoutNote(text, "", now), entry: 0, "Bench Press", "", settings)
        text = log(text, "Bench Press", plan())
        XCTAssertNil(note("Bench Press"))
        XCTAssertNil(workoutNote(parseDoc(text), now))
        text = log(text, "Dips", plan())
        XCTAssertNil(note("Dips"))
        XCTAssertNil(workoutNote(parseDoc(text), now))
    }

    func testOwnNotesAndOtherWorkoutsStay() {
        let staged = setWorkoutNote(startDay("", "Push", now), "Mine", now)
        XCTAssertEqual(workoutNote(parseDoc(log(staged, "Bench Press", plan())), now), "Mine")
        let pull = startDay("", "Pull", now)
        XCTAssertEqual(log(pull, "Bench Press", plan()), log(pull, "Bench Press", nil))
    }

    func testTakingTheOnlySetBackLeavesNothing() {
        for earlier in ["", "1/1/27\nPull\nRows-100-8/\n"] {
            for note in ["Coach: easy today (3/4 depth)", "Push - light", "12/2", "🔥"] {
                let staged = startDay(earlier, "Push", now), plan = plan(note)
                let logged = log(staged, "Bench Press", plan)
                XCTAssertNotNil(workoutNote(parseDoc(logged), now), note)
                XCTAssertEqual(droppingPlanNote(logged, plan, now), logged, "still a set in it")
                let undone = undoSet(logged, "Bench Press", settings, now)
                XCTAssertEqual(droppingPlanNote(undone, plan, now), staged, note)
            }
        }
    }

    func testWarmupBringsTheWorkoutsNoteAndTheSetTheExercises() {
        let staged = startDay("", "Push", now)
        let warm = addPlanNotes(logWarmup(staged, "Bench Press", SetInput(weight: .number(95), reps: 5), settings, now),
                                before: parseDoc(staged), plan(), settings, now)
        XCTAssertNotNil(workoutNote(parseDoc(warm), now))
        let text = log(warm, "Bench Press", plan())
        XCTAssertEqual(exercisesOf(todayEntry(parseDoc(text), now)!, settings)[0].note, "slow on the way down")
        XCTAssertEqual(text.components(separatedBy: "Note:").count, 2)
    }

    func testPlanOfOnlyANoteIsNotDropped() {
        var noted = PlannedWorkout(date: today, dayName: "Push", exercises: plan(nil).exercises.map {
            PlannedExercise(name: $0.name, sets: $0.sets)
        }, note: "Easy")
        let out = plansWithoutCopies([today: noted], from: today) { _ in noted.exercises }
        XCTAssertEqual(out[today]?.exercises, [])
        XCTAssertEqual(out[today]?.note, "Easy")
        noted.note = nil
        XCTAssertNil(plansWithoutCopies([today: noted], from: today) { _ in noted.exercises }[today])
        let kept = plansWithoutCopies([today: plan()], from: today) { _ in noted.exercises }
        XCTAssertEqual(kept[today]?.exercises.first?.note, "slow on the way down")
    }
}
