import XCTest
@testable import DossierCore

private let s = defaultSettings
private let now = local(2026, 12, 14, 10)

/// Advanced lifter mode: RPE written in a set's brackets, the 1RM shown beside a set, and Home as a place.
final class RPETests: XCTestCase {
    private let a = SetInput(weight: .number(135), reps: 8)
    private let b = SetInput(weight: .number(145), reps: 6)

    private func bench(_ text: String) -> TodayExercise {
        todayState(parseDoc(text), s, now).exercises.first!
    }

    func testReadsTheUsualWaysOfWritingIt() {
        XCTAssertEqual(RPE.read("@8"), 8)
        XCTAssertEqual(RPE.read("@ 8.5"), 8.5)
        XCTAssertEqual(RPE.read("rpe 9"), 9)
        XCTAssertEqual(RPE.read("RPE9.5"), 9.5)
        XCTAssertNil(RPE.read("@gym"))
        XCTAssertNil(RPE.read("@11"))
        XCTAssertNil(RPE.read("paused"))
        XCTAssertNil(RPE.read("@"))
    }

    func testSplitAndJoin() {
        XCTAssertEqual(RPE.split("@8; paused").rpe, 8)
        XCTAssertEqual(RPE.split("@8; paused").note, "paused")
        XCTAssertEqual(RPE.split("paused; @9").rpe, 9)
        XCTAssertEqual(RPE.split("paused; @9").note, "paused")
        XCTAssertNil(RPE.split("@8").note)
        XCTAssertNil(RPE.split(nil).rpe)
        XCTAssertEqual(RPE.join(8, nil), "@8")
        XCTAssertEqual(RPE.join(8.5, "paused"), "@8.5; paused")
        XCTAssertEqual(RPE.join(nil, "paused"), "paused")
        XCTAssertNil(RPE.join(nil, " "))
        XCTAssertEqual(RPE.scale.first, 6)
        XCTAssertEqual(RPE.scale.last, 10)
        XCTAssertEqual(RPE.scale.count, 9)
    }

    func testLogsRPEInBracketsAndReadsItBack() {
        var text = startDay("", "Push", now)
        text = logSet(text, "Bench", a, s, now, rpe: 8)
        text = logSet(text, "Bench", b, s, now)
        text = logSet(text, "Bench", b, s, now, rpe: 9.5)
        XCTAssertTrue(text.hasSuffix("\nBench-135-8 (@8)/145-6/145-6 (@9.5)/\n"), text)
        let ex = bench(text)
        XCTAssertEqual(ex.sets, [a, b, b], "the RPE never changes the sets")
        XCTAssertEqual(ex.rpes, [8, nil, 9.5])
        XCTAssertEqual(ex.setNotes, [], "an RPE alone is not a note")
        XCTAssertEqual(parseDoc(text).flags, [])
    }

    func testOlderLogsReadAsBefore() {
        let text = "12/14/26\nPush\nBench-135-8 (paused)/145-6/\n"
        let ex = bench(text)
        XCTAssertEqual(ex.rpes, [])
        XCTAssertEqual(ex.setNotes, ["paused", nil])
    }

    func testRPEAndNoteKeepEachOther() {
        var text = startDay("", "Push", now)
        text = logSet(text, "Bench", a, s, now, rpe: 8)
        text = logSet(text, "Bench", b, s, now)
        text = setSetNote(text, entry: 0, "Bench", 0, "paused", s)
        XCTAssertTrue(text.hasSuffix("\nBench-135-8 (@8; paused)/145-6/\n"), text)
        text = setSetRPE(text, entry: 0, "Bench", 0, 9, s)
        XCTAssertTrue(text.hasSuffix("\nBench-135-8 (@9; paused)/145-6/\n"), text)
        text = setSetRPE(text, entry: 0, "Bench", 1, 7.5, s)
        XCTAssertTrue(text.hasSuffix("\nBench-135-8 (@9; paused)/145-6 (@7.5)/\n"), text)
        text = setSetNote(text, entry: 0, "Bench", 0, "", s)
        XCTAssertTrue(text.hasSuffix("\nBench-135-8 (@9)/145-6 (@7.5)/\n"), text)
        text = setSetRPE(text, entry: 0, "Bench", 0, nil, s)
        XCTAssertTrue(text.hasSuffix("\nBench-135-8/145-6 (@7.5)/\n"), text)
        let ex = bench(text)
        XCTAssertEqual(ex.rpes, [nil, 7.5])
    }

    func testEditAndUndoKeepTheLineReadable() {
        var text = startDay("", "Push", now)
        text = logSet(text, "Bench", a, s, now, rpe: 8)
        text = logSet(text, "Bench", b, s, now, rpe: 9)
        text = editSet(text, "Bench", 0, SetInput(weight: .number(140), reps: 8), s, now)
        XCTAssertTrue(text.hasSuffix("\nBench-140-8 (@8)/145-6 (@9)/\n"), text)
        text = undoSet(text, "Bench", s, now)
        XCTAssertTrue(text.hasSuffix("\nBench-140-8 (@8)/\n"), text)
        XCTAssertEqual(bench(text).rpes, [8])
    }
}

final class ShownOneRMTests: XCTestCase {
    func testShownOnlyWhereTheEstimateMeansSomething() {
        XCTAssertEqual(shownOneRM(SetInput(weight: .number(300), reps: 1)), 300)
        XCTAssertEqual(shownOneRM(SetInput(weight: .number(225), reps: 5))!, estimate1RM(225, 5)!, accuracy: 0.0001)
        XCTAssertNotNil(shownOneRM(SetInput(weight: .number(100), reps: 12)))
        XCTAssertNil(shownOneRM(SetInput(weight: .number(100), reps: 13)))
        XCTAssertNil(shownOneRM(SetInput(weight: nil, reps: 10)))
        XCTAssertNil(shownOneRM(SetInput(weight: .max, reps: 5)))
    }
}

final class HomePlaceTests: XCTestCase {
    /// Gym Bench at 285, home Bench at 135 on a lighter bar, then a gym day.
    private let log = """
    11/20
    Push
    Bench-285-5/285-5/

    11/23
    Push (home)
    Bench-135-10/135-10/
    Pushups-20/

    11/28
    Push
    Bench-285-6/
    """

    func testReadsAndWritesTheHomeTag() {
        XCTAssertEqual(tagsOf(parseDoc("12/1\nPush (home)\n").entries[0]), DayTags(place: .home))
        XCTAssertEqual(tagsOf(parseDoc("12/1\nPush (light, home)\n").entries[0]), DayTags(effort: .light, place: .home))
        XCTAssertEqual(parseDoc("12/1\nPush (home)\n").entries[0].dayKey, "push")
        let started = startDay("", "Push", local(2026, 12, 2, 10), place: .home)
        XCTAssertTrue(started.hasSuffix("12/2/26\nPush (home)\n"), started)
        let light = setEffort(started, .light, local(2026, 12, 2, 10))
        XCTAssertTrue(light.hasSuffix("Push (light, home)\n"), light)
        let gym = setTags(light, DayTags(effort: .light, place: .gym), local(2026, 12, 2, 10))
        XCTAssertTrue(gym.hasSuffix("Push (light)\n"), gym)
        XCTAssertFalse(DayTags(place: .home).apartment)
    }

    func testProgressFiltersByPlace() {
        let doc = parseDoc(log)
        let now = local(2026, 12, 1, 10)
        XCTAssertEqual(progressPlaces(doc, defaultSettings, "bench"), [.gym, .home])
        // Default: the gym line only, each point saying where it was.
        let gym = progressPoints(doc, defaultSettings, "bench", now)
        XCTAssertEqual(gym.map(\.place), [.gym, .gym])
        let home = progressPoints(doc, defaultSettings, "bench", now, place: .home)
        XCTAssertEqual(home.count, 1)
        XCTAssertEqual(home.first?.place, .home)
        XCTAssertEqual(home.first?.best.weight?.value, 135)
        XCTAssertTrue(progressPoints(doc, defaultSettings, "bench", now, place: .apartment).isEmpty)
    }

    func testHomeUsesItsOwnHistory() {
        let doc = parseDoc(log)
        let at = local(2026, 12, 1, 10)
        XCTAssertEqual(lastTime(doc, defaultSettings, "Bench", at)?.date, "11/28", "gym: gym sessions")
        XCTAssertEqual(lastTime(doc, defaultSettings, "Bench", at, place: .home)?.date, "11/23", "home: home sessions")
        XCTAssertEqual(lastTime(doc, defaultSettings, "Bench", at, place: .apartment)?.date, "11/28", "no apartment days: gym")
        XCTAssertEqual(prefill(doc, defaultSettings, "Bench", today: [], at, place: .home).weight, .number(135))
        XCTAssertEqual(upNext(doc, defaultSettings, at, dayKey: "push", place: .home).first, "Bench")
        XCTAssertTrue(upNext(doc, defaultSettings, at, dayKey: "push", place: .home).contains("Pushups"))
        XCTAssertEqual(placeExercises(doc, defaultSettings, .home), ["Bench", "Pushups"])
        XCTAssertEqual(apartmentExercises(doc, defaultSettings), [])
    }

    func testHomeDaysStayOffTheProgressLine() {
        let points = progressPoints(parseDoc(log), defaultSettings, "bench", local(2026, 12, 1, 10))
        XCTAssertEqual(points.count, 2, "the lighter home bar never reads as a step back")
    }

    /// Henry, 2026-12-24: 295 for 3 at home on the 19th, and the gym still said 290 for 4 to beat.
    private let shared = """
    12/11
    Push
    Bench-290-3.5/275-3/
    Tricep Pushdowns-80-8/

    12/15
    Push
    Bench-290-4/275-5/
    Tricep Pushdowns-80-9/
    RDLs-405-4/

    12/19
    Push (home)
    Bench-295-3/275-5/
    Tricep Pushdowns-75-12/
    RDLs-315-10/
    """

    func testBarbellSetsAtHomeCountAtTheGym() {
        let doc = parseDoc(shared)
        let at = local(2026, 12, 24, 14)
        let range = settingRepRange(defaultSettings, "Bench", 3...4)
        XCTAssertEqual(lastTime(doc, range, "Bench", at)?.sets.first, SetInput(weight: .number(295), reps: 3))
        XCTAssertEqual(predictedSets(doc, range, "Bench", at)?.first, SetInput(weight: .number(295), reps: 4))
        // The gym's sets count at home as well, and light days still don't.
        let gym = parseDoc(shared + "\n\n12/22\nPush\nBench-300-3/\n\n12/23\nPush (light)\nBench-300-1/\n")
        XCTAssertEqual(lastTime(gym, range, "Bench", at, place: .home)?.date, "12/22")
        XCTAssertEqual(lastTime(gym, range, "Bench", at)?.date, "12/22")
    }

    func testMachinesAndFarOffWeightsStayApart() {
        let doc = parseDoc(shared)
        let at = local(2026, 12, 24, 14)
        XCTAssertEqual(lastTime(doc, defaultSettings, "Tricep Pushdowns", at)?.date, "12/15", "a stack differs by gym")
        XCTAssertEqual(lastTime(doc, defaultSettings, "RDLs", at)?.sets.first?.weight, .number(405))
        XCTAssertEqual(lastTime(doc, defaultSettings, "RDLs", at, place: .home)?.sets.first?.weight, .number(315))
    }

    func testFreeWeightsByName() {
        for name in ["Bench", "RDLs", "Incline DB", "DB Lat Raises", "Hammer Curls", "Barbell row"] {
            XCTAssertTrue(isFreeWeight(name), name)
        }
        for name in ["Tricep Pushdowns", "Smith machine bench", "Leg press", "Single Arm Cable Rows", "Underhand Rows",
                     "Pull ups", "Hammer strength row"] {
            XCTAssertFalse(isFreeWeight(name), name)
        }
    }
}

final class AnyWorkoutEffortTests: XCTestCase {
    func testEffortOfAnyWorkoutKeepsThePlaceAndTheRest() {
        let log = "12/1/26\nPush (home)\nBench-135-8/135-8/\n\n12/3/26\nPull\nRows-100-8/\n"
        let light = setEffort(log, entry: 0, .light)
        XCTAssertEqual(tagsOf(parseDoc(light).entries[0]), DayTags(effort: .light, place: .home))
        XCTAssertEqual(tagsOf(parseDoc(light).entries[1]), DayTags())
        XCTAssertEqual(parseDoc(light).entries[0].dayKey, parseDoc(log).entries[0].dayKey)
        XCTAssertEqual(setEffort(light, entry: 0, .full), log)
        XCTAssertEqual(setEffort(log, entry: 7, .light), log)
        // No name, no line to write it on.
        XCTAssertEqual(setEffort("12/1/26\nBench-135-8/\n", entry: 0, .light), "12/1/26\nBench-135-8/\n")
    }

    func testAnEffortStaysWithItsPlan() throws {
        let day = DayDate(year: 2026, month: 12, day: 5)
        var plan = PlannedWorkout(date: day, dayName: "Push", exercises: [PlannedExercise(name: "Bench", sets: [SetInput(weight: .number(115), reps: 8)])])
        plan.effort = .light
        XCTAssertEqual(try JSONDecoder().decode(PlannedWorkout.self, from: JSONEncoder().encode(plan)), plan)
        // The very sets a Light day has anyway: they follow the log again, and the effort stays.
        let open = plansWithoutCopies([day: plan], from: day) { $0.exercises }
        XCTAssertEqual(open[day]?.exercises, [])
        XCTAssertEqual(open[day]?.effort, .light)
        plan.effort = nil
        XCTAssertNil(plansWithoutCopies([day: plan], from: day) { $0.exercises }[day])
    }
}
