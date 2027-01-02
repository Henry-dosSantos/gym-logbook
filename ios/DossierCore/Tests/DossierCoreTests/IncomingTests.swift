import XCTest
@testable import DossierCore

final class IncomingTests: XCTestCase {
    /// Sunday.
    private let now = local(2027, 1, 3, 10)
    private func day(_ m: Int, _ d: Int, _ y: Int = 2027) -> DayDate { DayDate(year: y, month: m, day: d) }
    private func add(_ text: String, log: String = "", plans: [DayDate: PlannedWorkout] = [:], choices: [Int: IncomingChoice] = [:],
                     started: Bool = false, underWay: Bool = false) -> IncomingResult {
        addingIncoming(readIncoming(text, now), choices, log: log, plans: plans, defaultSettings, now, started: started, underWay: underWay)
    }

    func testTheExampleReads() {
        let found = readIncoming(coachImportExampleOutput, now)
        XCTAssertEqual(found.map(\.day), [day(1, 2), day(1, 4), day(1, 6), nil])
        XCTAssertEqual(found.map(\.planned), [false, true, true, true])
        XCTAssertEqual(found.map(\.name), ["Pull", "Upper", "Lower", "Upper"])
        let bench = found[1].exercises[0]
        XCTAssertEqual(bench.name, "Bench")
        XCTAssertEqual(bench.sets, Array(repeating: SetInput(weight: nil, reps: 6), count: 4))
        XCTAssertEqual(bench.targets, [8, 8, 8, 8])
        XCTAssertEqual(bench.note, "pause the last rep")
        XCTAssertEqual(found[1].open, ["Bench", "Cable row"])
        XCTAssertEqual(found[1].exercises[1].note, "10 to 12 reps")
        XCTAssertEqual(found[1].note, "Coach Sam. Rest 2 min.")
        XCTAssertEqual(found[2].open, ["Leg curl"])
        XCTAssertEqual(found[2].exercises[0].sets, Array(repeating: SetInput(weight: .number(225), reps: 5), count: 3))
        XCTAssertEqual(found[2].exercises.count, 3)
        XCTAssertNotNil(cardioSpec(found[2].exercises[2].name))
        XCTAssertEqual(found[3].exercises[0].sets.map(\.failure), [true, true, true])
        XCTAssertEqual(found[3].open, [])
    }

    func testThePromptSaysTheDayTheUnitAndTheNames() {
        let prompt = coachImportPrompt(now, units: "kg", workouts: ["Push", "Pull"], exercises: ["Bench", "RDLs"])
        XCTAssertTrue(prompt.contains("Today is Sunday, 1/3/27"))
        XCTAssertTrue(prompt.contains("Weights are in kilograms"))
        XCTAssertTrue(prompt.contains("Push, Pull. When one fits"))
        XCTAssertTrue(prompt.contains("Bench, RDLs. When the source"))
        XCTAssertTrue(prompt.contains(coachImportExampleOutput))
        XCTAssertFalse(coachImportPrompt(now, units: "lb", workouts: [], exercises: []).contains("My own"))
    }

    func testTalkFencesAndYears() {
        let found = readIncoming("Here you go!\n```\n1/5\n{plan}\nLegs\nSquat-225-5/\n\n12/30\nPush\nBench-135-8/\n\n2/30/27\n{plan}\nPull\nRow-100-8/\n```", now)
        XCTAssertEqual(found.map(\.day), [day(1, 5), day(12, 30, 2026), nil])
        XCTAssertEqual(found.map { $0.exercises.count }, [1, 1, 1])
        XCTAssertEqual(readIncoming("Reply \"Approve all\" to accept.", now), [])
    }

    func testNothingAPlanHasNoPlaceForIsLost() {
        let found = readIncoming("""
        1/5/27
        {plan}
        Push
        Bench (warm-up)-95-5/
        Bench-185-5/185-5 (paused)/
        Dips-3x8
        Stretch your hips
        Superset:
        Curls-30-10/
        Pushdowns-40-10/
        """, now)[0]
        XCTAssertEqual(found.exercises.map(\.name), ["Bench", "Dips", "Curls", "Pushdowns"])
        XCTAssertEqual(found.exercises[0].note, "set 2: paused")
        XCTAssertEqual(found.exercises[1].note, "3x8")
        XCTAssertEqual(found.supersets, [["Curls", "Pushdowns"]])
        XCTAssertTrue(found.note?.contains("Stretch your hips") == true, found.note ?? "")
        XCTAssertTrue(found.note?.contains("Bench warm-up 95-5") == true, found.note ?? "")
    }

    func testDoneIsLoggedAndToComeIsPlanned() {
        let out = add(coachImportExampleOutput)
        XCTAssertEqual(out.effects, [0: .logged, 1: .planned, 2: .planned, 3: .needsDate])
        XCTAssertEqual(out.log, "1/2/27\nPull\nDeadlift-315-5/315-5/\n")
        XCTAssertEqual(Set(out.plans.keys), [day(1, 4), day(1, 6)])
        XCTAssertEqual(out.plans[day(1, 4)]?.assigned?.names, ["Bench", "Cable row"])
        XCTAssertEqual(out.plans[day(1, 4)]?.note, "Coach Sam. Rest 2 min.")
        // Again: nothing more.
        let twice = add(coachImportExampleOutput, log: out.log, plans: out.plans)
        XCTAssertEqual(twice.effects, [0: .alreadyLogged, 1: .planHasIt("Upper"), 2: .planHasIt("Lower"), 3: .needsDate])
        XCTAssertEqual(twice.log, out.log)
        XCTAssertEqual(twice.plans, out.plans)
    }

    func testAPlanGoneByIsNotLoggedByItself() {
        let text = "1/1/27\n{plan}\nPush\nBench-185-5/"
        let out = add(text)
        XCTAssertEqual(out.effects, [0: .gone])
        XCTAssertEqual(out.log, "")
        XCTAssertEqual(out.plans, [:])
        let did = add(text, choices: [0: IncomingChoice(day: day(1, 1), use: .log)])
        XCTAssertEqual(did.log, "1/1/27\nPush\nBench-185-5/\n")
        let later = add(text, choices: [0: IncomingChoice(day: day(1, 7), use: .plan)])
        XCTAssertEqual(later.plans[day(1, 7)]?.exercises.map(\.name), ["Bench"])
    }

    func testJoinsALoggedWorkoutAndChangesNothingInIt() {
        let log = "1/2/27\nPush\nBench-185-5/185-4 (slow)/\nSuperset:\nCurls-30-10/\nPushdowns-40-10/\n"
        let out = add("1/2/27\nPush\nBench-185-5/\nDips-8/8/\nFlyes (light)-20s-12/", log: log)
        XCTAssertEqual(out.effects, [0: .joinsLogged("Push", added: 2)])
        for line in log.split(separator: "\n") { XCTAssertTrue(out.log.contains(line), "\(line)") }
        let doc = parseDoc(out.log)
        XCTAssertEqual(doc.entries.count, 1)
        XCTAssertEqual(supersets(doc.entries[0], []), [["Curls", "Pushdowns"]])
        XCTAssertEqual(Set(exercisesOf(doc.entries[0], defaultSettings).map(\.name)), ["Bench", "Dips", "Flyes", "Curls", "Pushdowns"])
        XCTAssertEqual(exercisesOf(doc.entries[0], defaultSettings).first { $0.name == "Bench" }?.sets.count, 2)
    }

    func testAnotherWorkoutOnALoggedDay() {
        let log = "1/2/27\nLegs\nSquat-225-5/\n"
        let out = add("1/2/27\nUpper\nBench-185-5/", log: log)
        XCTAssertEqual(out.effects, [0: .loggedToo])
        XCTAssertEqual(parseDoc(out.log).entries.map(\.session), [1, 2])
        XCTAssertTrue(out.log.hasPrefix(log.trimmingCharacters(in: .newlines)))
    }

    func testJoinsThePlanOfItsDay() {
        var mine = PlannedWorkout(date: day(1, 5), dayName: "Push", exercises: [
            PlannedExercise(name: "Bench", sets: [SetInput(weight: .number(200), reps: 3)]),
        ], chosen: true)
        mine.note = "Easy"
        let text = "1/5/27\n{plan}\nUpper\nBench-185-5/\nRow-100-8/\nNote: From Sam"
        let out = add(text, plans: [day(1, 5): mine])
        XCTAssertEqual(out.effects, [0: .joinsPlan("Push", added: 1)])
        let plan = out.plans[day(1, 5)]!
        XCTAssertEqual(plan.dayName, "Push")
        XCTAssertEqual(plan.exercises[0], mine.exercises[0])
        XCTAssertEqual(plan.exercises.map(\.name), ["Bench", "Row"])
        XCTAssertEqual(plan.note, "Easy. From Sam")
        XCTAssertEqual(plan.assigned?.names, ["Row"])
        var choice = IncomingChoice(day: day(1, 5), use: .plan)
        choice.replaces = true
        let instead = add(text, plans: [day(1, 5): mine], choices: [0: choice])
        XCTAssertEqual(instead.plans[day(1, 5)]?.dayName, "Upper")
        XCTAssertEqual(instead.displaced, [mine])
    }

    func testACoachsNewNumbersReplaceTheOldOnesButNotAnEdit() {
        let first = add("1/5/27\n{plan}\nUpper\nBench-185-5/\nRow-100-8/")
        var plan = first.plans[day(1, 5)]!
        let before = plan
        plan.exercises[1].sets = [SetInput(weight: .number(120), reps: 8)]
        plan.assigned = plan.stillAssigned(from: before, defaultSettings.aliases)
        XCTAssertEqual(plan.assigned?.names, ["Bench"])
        let out = add("1/5/27\n{plan}\nUpper\nBench-195-5/\nRow-110-8/", plans: [day(1, 5): plan])
        XCTAssertEqual(out.plans[day(1, 5)]?.exercises.map { $0.sets[0].weight }, [.number(195), .number(120)])
        XCTAssertEqual(out.effects, [0: .joinsPlan("Upper", added: 0)])
    }

    func testTodayOnceItHasAWorkout() {
        let text = "1/3/27\n{plan}\nUpper\nBench-185-5/\n\n1/3/27 #2\nPush\nDips-8/"
        XCTAssertEqual(add(text, started: true, underWay: true).effects, [0: .todayTaken, 1: .todayTaken])
        XCTAssertEqual(add(text, started: true).effects, [0: .todayTaken, 1: .logged])
        // One that was done today comes with it.
        XCTAssertEqual(add(text).effects, [0: .todayTaken, 1: .logged])
        XCTAssertEqual(add("1/3/27\n{plan}\nUpper\nBench-185-5/").effects, [0: .planned])
    }

    func testTwoOnOneDayMakeOnePlan() {
        let out = add("1/5/27\n{plan}\nUpper\nBench-185-5/\n\n1/5/27 #2\n{plan}\nCardio\n{cardio}{\"activity\":\"walk\",\"place\":\"indoor\",\"minutes\":30}")
        XCTAssertEqual(out.effects, [0: .planned, 1: .joinsPlan("Upper", added: 1)])
        XCTAssertEqual(out.plans[day(1, 5)]?.exercises.count, 2)
    }

    func testAnOpenWeightComesFromTheLogForTheRepsAsked() {
        let log = "12/28/26\nUpper\nBench-200-5/200-5/\n"
        let out = add("1/5/27\n{plan}\nUpper\nBench-?-10/?-10/?-10/\nNew lift-?-8/", log: log)
        let sets = out.plans[day(1, 5)]!.exercises[0].sets
        XCTAssertEqual(sets.map(\.reps), [10, 10, 10])
        guard case let .number(w)? = sets[0].weight else { return XCTFail("no weight") }
        XCTAssertTrue((160..<200).contains(w), "\(w)")
        XCTAssertNil(out.plans[day(1, 5)]!.exercises[1].sets[0].weight)
        // After a stronger workout it moves.
        let next = settlingOpen(out.plans[day(1, 5)]!, parseDoc(log + "\n1/2/27\nUpper\nBench-240-5/240-5/\n"), defaultSettings, now)
        guard case let .number(more)? = next.exercises[0].sets[0].weight else { return XCTFail("no weight") }
        XCTAssertGreaterThan(more, w)
        XCTAssertEqual(next.exercises[0].sets[0].reps, 10)
    }

    func testItStaysOnItsDateWhenTheScheduleMoves() {
        let log = "12/29/26\nPush\nBench-200-5/\n\n12/30/26\nPull\nRow-100-8/\n\n12/31/26\nLegs\nSquat-225-5/\n"
        let schedule = Schedule(mode: .rotation)
        let plans = add("1/4/27\n{plan}\nLegs\nSquat-185-5/\n\n1/8/27\n{plan}\nPush\nBench-185-5/", log: log).plans
        for ahead in 0..<7 {
            let then = now.addingTimeInterval(Double(ahead) * 86_400)
            let moved = plansFollowingSchedule(plans, schedule, parseDoc(log), then, split: ["Push", "Pull", "Legs"])
            XCTAssertEqual(moved[day(1, 4)], plans[day(1, 4)], "\(ahead) days on")
            XCTAssertEqual(moved[day(1, 8)], plans[day(1, 8)], "\(ahead) days on")
        }
        // And through a trip over it.
        let trip = goingAway(plans, from: day(1, 4), until: day(1, 5), schedule, parseDoc(log), now, split: ["Push", "Pull", "Legs"])
        XCTAssertTrue(trip[day(1, 4)]?.isAway == true)
        XCTAssertEqual(trip[day(1, 8)], plans[day(1, 8)])
        let back = backEarly(trip, on: day(1, 4), schedule, parseDoc(log), now, split: ["Push", "Pull", "Legs"])
        XCTAssertEqual(back[day(1, 4)], plans[day(1, 4)])
    }

    func testSavedAndReadBack() throws {
        let plan = add(coachImportExampleOutput).plans[day(1, 4)]!
        XCTAssertEqual(try JSONDecoder().decode(PlannedWorkout.self, from: JSONEncoder().encode(plan)), plan)
        let old = #"{"date":{"year":2027,"month":1,"day":4},"dayName":"Push","exercises":[{"name":"Bench","sets":[]}]}"#
        let read = try JSONDecoder().decode(PlannedWorkout.self, from: Data(old.utf8))
        XCTAssertNil(read.assigned)
        XCTAssertNil(read.note)
    }
}
