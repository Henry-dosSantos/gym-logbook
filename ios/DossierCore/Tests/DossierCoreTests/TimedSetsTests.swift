import Foundation
import XCTest
@testable import DossierCore

/// Exercises counted by time in place of reps, and switching between the two.
final class TimedSetsTests: XCTestCase {
    private let now = Calendar.log.date(from: DateComponents(year: 2026, month: 11, day: 24, hour: 12))!
    private func sec(_ n: Double, _ weight: Double? = nil) -> SetInput {
        SetInput(weight: weight.map(Weight.number), measure: .seconds(n))
    }

    func testNamesHeldForATime() {
        for name in ["Plank", "Side Plank", "Weighted plank", "Plank hold", "Wall sit", "Wall sits", "Dead hang", "L-sit",
                     "Hollow body hold", "Handstand"] {
            XCTAssertTrue(namesTime(name), name)
        }
        for name in ["Plank jacks", "Plank to push up", "Plank shoulder taps", "Hang clean", "Hanging leg raises", "Sit ups",
                     "L-sit pull ups", "Bench", "Holdall row", "Handstand push ups"] {
            XCTAssertFalse(namesTime(name), name)
        }
    }

    func testANewPlankStartsAsATimeAndARowAsReps() {
        let doc = parseDoc("")
        XCTAssertEqual(prefill(doc, defaultSettings, "Plank", today: [], now), sec(30))
        XCTAssertEqual(prefill(doc, defaultSettings, "Row", today: [], now).count, 8)
        XCTAssertEqual(prefill(doc, defaultSettings, "Plank", today: [sec(40)], now), sec(40))
    }

    func testAnyExerciseSwitchesBothWays() {
        let doc = parseDoc("11/20/26\nCore\nBattle ropes-20/20/\n")
        XCTAssertFalse(usesTime(doc, defaultSettings, "Battle ropes"))
        let timed = settingTime(defaultSettings, "Battle Ropes", true)
        XCTAssertTrue(usesTime(doc, timed, "Battle ropes"))
        XCTAssertEqual(timeFitted(SetInput(weight: nil, reps: 20), doc, timed, "Battle ropes"), sec(20))
        XCTAssertEqual(prefill(doc, timed, "Battle ropes", today: [], now), sec(20))
        XCTAssertEqual(predictedSets(doc, timed, "Battle ropes", now), [sec(20), sec(20)])
        XCTAssertEqual(plannedSuggestion(doc, timed, "Battle ropes", now), [sec(20), sec(20)], "as many sets as last time")
        // And back: the last reps.
        let reps = settingTime(timed, "Battle ropes", false)
        XCTAssertEqual(timeFitted(sec(45), doc, reps, "Battle ropes"), SetInput(weight: nil, reps: 20))
        XCTAssertEqual(prefill(doc, reps, "Battle ropes", today: [], now).count, 20)
        // A plank for reps, when that was picked.
        let plank = settingTime(defaultSettings, "Plank", false), held = parseDoc("11/20/26\nCore\nPlank-60s/\n")
        XCTAssertEqual(prefill(held, plank, "Plank", today: [], now), SetInput(weight: nil, reps: 8))
        XCTAssertEqual(timeFitted(sec(60), held, plank, "Plank"), SetInput(weight: nil, reps: 8))
    }

    func testTheChoiceIsSavedAndOlderSettingsLoad() throws {
        let timed = settingTime(defaultSettings, "Battle ropes", true)
        let read = try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(timed))
        XCTAssertEqual(read, timed)
        XCTAssertFalse(timed.exercises[exerciseKey("Battle ropes", [])]!.isEmpty)
        XCTAssertNil(try JSONDecoder().decode(ExerciseSetting.self, from: Data("{}".utf8)).timed)
    }

    func testTheNextTimeIsLastTimes() {
        let doc = parseDoc("11/20/26\nCore\nPlank-60s/10-45s/30s/\n")
        XCTAssertTrue(usesTime(doc, defaultSettings, "Plank"))
        XCTAssertEqual(predictedSets(doc, defaultSettings, "Plank", now), [sec(60), sec(45, 10), sec(30)])
        XCTAssertEqual(predictedSets(doc, defaultSettings, "Plank", now, effort: .maintain)?.count, 2)
        XCTAssertEqual(predictedNextSet(doc, defaultSettings, "Plank", today: [sec(70)], now), sec(45, 10))
        XCTAssertEqual(predictedNextSet(doc, defaultSettings, "Plank", today: [sec(70, 5)], now), sec(45, 5), "today's weight goes on")
        XCTAssertEqual(prefill(doc, defaultSettings, "Plank", today: [sec(70), sec(50), sec(20)], now), sec(20))
        XCTAssertEqual(targetSets(doc, defaultSettings, "Plank", now), 3)
        XCTAssertEqual(lastTime(doc, defaultSettings, "Plank", now)?.sets, [sec(60), sec(45, 10), sec(30)])
        XCTAssertNil(progressionHint(doc, defaultSettings, "Plank", now))
        XCTAssertNil(firstSetRaise(doc, defaultSettings, "Plank", now))
    }

    /// Logged for a time once, an exercise whose name says nothing stays timed.
    func testLastTimeDecidesForOtherNames() {
        let doc = parseDoc("11/20/26\nCore\nBird dog-40s/\nCarry-70-40m/\n")
        XCTAssertTrue(usesTime(doc, defaultSettings, "Bird dog"))
        XCTAssertFalse(usesTime(doc, defaultSettings, "Carry"))
        let carried = SetInput(weight: .number(70), measure: .distance(40, "m"))
        XCTAssertEqual(timeFitted(carried, doc, defaultSettings, "Carry"), carried)
        XCTAssertEqual(timeFitted(carried, doc, settingTime(defaultSettings, "Carry", true), "Carry"), sec(30, 70))
    }

    func testATimedSetNeedsNoWeight() {
        let doc = parseDoc("")
        XCTAssertFalse(bodyweightPossible(doc, defaultSettings, "Battle ropes"))
        XCTAssertTrue(bodyweightPossible(doc, settingTime(defaultSettings, "Battle ropes", true), "Battle ropes"))
    }

    func testLoggedAndReadBack() {
        let text = logSet("11/24/26\nCore\n", "Plank", sec(75), defaultSettings, now)
        XCTAssertTrue(text.contains("Plank-75s/"), text)
        XCTAssertEqual(todayState(parseDoc(text), defaultSettings, now).exercises.first?.sets, [sec(75)])
        // "150s" has to come back as a time in a reps slot, also with a weight.
        let long = logSet("11/24/26\nCore\n", "Plank", sec(150, 25), defaultSettings, now)
        XCTAssertEqual(todayState(parseDoc(long), defaultSettings, now).exercises.first?.sets, [sec(150, 25)])
        XCTAssertEqual(todayState(parseDoc(logSet("11/24/26\nCore\n", "Plank", sec(3600), defaultSettings, now)), defaultSettings, now)
            .exercises.first?.sets, [sec(3600)])
    }

    func testTyping() {
        for (text, seconds) in [("45", 45.0), ("90", 90), ("1:30", 90), ("10:00", 600), ("2:", 120), ("0:20", 20), ("99999", 14_400)] {
            XCTAssertEqual(SetMeasure.typedSeconds(text), seconds, text)
        }
        for text in ["", "0", "0:00", "1:75", ":", ":30", "abc"] { XCTAssertNil(SetMeasure.typedSeconds(text), text) }
    }

    func testFaces() {
        for (n, value, unit) in [(45.0, "45", "sec"), (90, "90", "sec"), (120, "2:00", "min"), (155, "2:35", "min"), (45.5, "45.5", "sec")] {
            let face = SetMeasure.seconds(n).face
            XCTAssertEqual(face.value, value)
            XCTAssertEqual(face.unit, unit)
            XCTAssertEqual(SetMeasure.typedSeconds(value), n, "the number on the tile opens the card")
        }
    }

    func testSteps() {
        func up(_ n: Double, _ steps: Int = 1) -> Double { SetMeasure.seconds(n).stepped(by: steps).value }
        XCTAssertEqual([up(30), up(47), up(120), up(600), up(14_400)], [35, 50, 135, 660, 14_400])
        XCTAssertEqual([up(30, -1), up(47, -1), up(120, -1), up(600, -1), up(5, -1)], [25, 45, 115, 585, 5])
        XCTAssertEqual(up(110, 4), 150)
        XCTAssertEqual(up(150, -4), 110)
        // Up and down again is where it was, all the way.
        var n = SetMeasure.seconds(5), seen: [Double] = []
        for _ in 0..<150 { seen.append(n.value); n = n.stepped(up: true) }
        for before in seen.reversed() { n = n.stepped(up: false); XCTAssertEqual(n.value, before) }
        XCTAssertEqual(SetMeasure.distance(40, "m").stepped(up: true), .distance(45, "m"))
        XCTAssertEqual(SetMeasure.distance(0.3, "mi").stepped(up: false), .distance(0.2, "mi"))
    }

    func testGains() {
        XCTAssertEqual(setGain(sec(75), over: sec(60))?.text, "+15 sec")
        XCTAssertNil(setGain(sec(50), over: sec(60)))
        XCTAssertNil(setGain(sec(60), over: SetInput(weight: nil, reps: 10)))
        XCTAssertEqual(setGain(sec(60, 25), over: sec(60, 20), units: "lb")?.text, "+5 lb")
    }

    func testListsOfferTimedExercisesWithTheirTime() {
        let doc = parseDoc("11/17/26\nCore\nPlank-60s/60s/\nCrunches-20/\nFarmers Walk-70-40m/\n\n11/20/26\nCore\nPlank-60s/60s/\nCrunches-20/\nFarmers Walk-70-40m/\n")
        let plan = suggestedWorkout(doc, defaultSettings, dayName: "Core", on: DayDate(year: 2026, month: 11, day: 24), now)
        XCTAssertEqual(plan.exercises.first, PlannedExercise(name: "Plank", sets: [sec(60), sec(60)]))
        XCTAssertFalse(plan.exercises.contains { $0.name == "Farmers Walk" })
    }

    func testTheChartOfATimedExerciseIsItsLongestSet() {
        let doc = parseDoc("11/14/26\nPull\nPlank-45s/60s/\n\n11/16/26\nPull\nPlank-12/\n\n11/18/26\nPull\nPlank-25-90s/\n")
        let now = DayDate(year: 2026, month: 11, day: 20).date()
        let points = timePoints(doc, defaultSettings, "plank", now)
        XCTAssertEqual(points.map(\.load), [60, 90])
        XCTAssertEqual(points.last?.best.repsPhrase, "90 sec")
        XCTAssertEqual(points.first.flatMap { gainSince($0, in: points) }, .time(30))
        XCTAssertEqual(recordMarks(points), [false, true])
        // Counted by reps again: the reps have the chart.
        XCTAssertEqual(timePoints(doc, settingTime(defaultSettings, "Plank", false), "plank", now), [])
    }

    func testTheUnitFollowsWhatIsTyped() {
        XCTAssertEqual(SetMeasure.seconds(30).unit(typed: "90"), "sec")
        XCTAssertEqual(SetMeasure.seconds(30).unit(typed: "1:"), "min")
        XCTAssertEqual(SetMeasure.distance(40, "m").unit(typed: "50"), "m")
    }

    func testAGoalInTime() throws {
        let doc = parseDoc("11/14/26\nPull\nPlank-45s/60s/\n\n11/16/26\nPull\nPlank-12/\n\n11/18/26\nPull\nPlank-25-90s/\n")
        let now = DayDate(year: 2026, month: 11, day: 20).date(), by = DayDate(year: 2027, month: 2, day: 20).date()
        let goal = Goal(reps: 120, of: .time, date: by)
        XCTAssertEqual(try JSONDecoder().decode(Goal.self, from: JSONEncoder().encode(goal)), goal)
        let sessions = goalSessions(doc, defaultSettings, "plank", goal, now), points = goalPoints(sessions, goal)
        XCTAssertEqual(points.map(\.oneRm), [60, 90])
        XCTAssertEqual(points.last?.best.repsPhrase, "90 sec")
        XCTAssertEqual(GoalPath(goal, sessions, now: now).toGo, 30)
        // Reached on the first day a set lasted that long, and still once the exercise counts reps.
        let near = Goal(reps: 60, of: .time, date: by), reps = settingTime(defaultSettings, "Plank", false)
        XCTAssertEqual(goalStatus(near, points, now), .reached)
        let day = try XCTUnwrap(reachedChanges(doc, defaultSettings, ["plank": near], now)["plank"] ?? nil)
        XCTAssertEqual(day, points[0].date)
        var done = near
        done.reachedOn = day
        XCTAssertTrue(reachedChanges(doc, reps, ["plank": done], now).isEmpty)
        // Past the longest set so far, on a round time.
        let scale = WeightScale(from: "lb", to: "lb")
        XCTAssertEqual(nextGoal(after: near, sessions, scale: scale, units: "lb", now)?.reps, 105)
        XCTAssertEqual(nextGoal(after: goal, sessions, scale: scale, units: "lb", now)?.reps, 150)
        XCTAssertNil(nextGoal(after: Goal(reps: 14_400, of: .time, date: by), sessions, scale: scale, units: "lb", now))
        XCTAssertEqual([nil, 20, 60, 120, 600].map(Goal.firstTime), [60, 30, 90, 180, 720])
    }

    func testTheBarOfAGoalInTime() {
        let now = DayDate(year: 2026, month: 11, day: 20).date(), by = DayDate(year: 2027, month: 2, day: 20).date()
        func steps(_ from: Double, _ goal: Double) -> GoalSteps {
            GoalSteps(sessions: [.init(date: now, value: from)], goal: goal, by: by, today: now, units: GoalSteps.time)
        }
        let short = steps(45, 90), long = steps(60, 180)
        XCTAssertEqual(short.stops.map { short.label($0.weight) }, ["45", "60", "75", "90"])
        XCTAssertEqual(long.stops.map { long.label($0.weight) }, ["1:00", "1:30", "2:00", "2:30", "3:00"])
    }
}
