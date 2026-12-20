import XCTest
@testable import DossierCore

// Rest days, the schedule, and the double-progression nudge (Schedule.swift).

private let s = defaultSettings
private let cal = Calendar.current

/// A log with one workout per (date, day type) pair, oldest first.
private func logText(_ days: [(DayDate, String)]) -> String {
    days.map { "\($0.0.logText)\n\($0.1)\nBench-100-8/\n" }.joined(separator: "\n")
}

private func day(_ y: Int, _ m: Int, _ d: Int) -> DayDate { DayDate(year: y, month: m, day: d) }

final class RestDayTests: XCTestCase {
    func testRestNames() {
        XCTAssertTrue(isRestDay("Rest"))
        XCTAssertTrue(isRestDay(" rest day "))
        XCTAssertTrue(isRestDay("REST"))
        XCTAssertFalse(isRestDay("Push"))
        XCTAssertFalse(isRestDay(nil))
        XCTAssertTrue(PlannedWorkout(date: day(2026, 12, 20), dayName: "Rest", exercises: []).isRest)
    }

    func testScheduleAndSettingsDecodeFromOlderFiles() throws {
        let schedule = try JSONDecoder().decode(Schedule.self, from: Data("{}".utf8))
        XCTAssertEqual(schedule.mode, .rotation)
        XCTAssertEqual(schedule.restEvery, 3)
        XCTAssertEqual(schedule.weekly, Array(repeating: "Rest", count: 7))
        XCTAssertFalse(schedule.guessed)
        let rule = try JSONDecoder().decode(ExerciseSetting.self, from: Data(#"{"target": 5}"#.utf8))
        XCTAssertNil(rule.repLow)
        XCTAssertEqual(rule.target, 5)
        let round = try JSONDecoder().decode(Schedule.self, from: JSONEncoder().encode(
            Schedule(mode: .weekly, restEvery: 9, weekly: ["Rest", "Push"], guessed: true)))
        XCTAssertEqual(round.restEvery, 7)
        XCTAssertEqual(round.weekly.count, 7)
        XCTAssertEqual(round.weekly[1], "Push")
    }
}

final class InferScheduleTests: XCTestCase {
    // Tuesday 12/15/2026.
    private let now = local(2026, 12, 15, 9)

    private func history(weeks: Int, _ rule: (Int, Int) -> String?) -> Doc {
        var days: [(DayDate, String)] = []
        let today = DayDate(now)
        for back in stride(from: weeks * 7, through: 1, by: -1) {
            let d = today.adding(days: -back)
            if let type = rule(d.weekday(), back) { days.append((d, type)) }
        }
        return parseDoc(logText(days))
    }

    func testSameWeekdayEveryWeekIsWeekly() {
        let types: [Int: String] = [2: "Push", 3: "Pull", 4: "Legs", 6: "Push"]
        let inferred = inferSchedule(history(weeks: 6) { w, _ in types[w] }, s, now)
        XCTAssertEqual(inferred.mode, .weekly)
        XCTAssertTrue(inferred.guessed)
        XCTAssertEqual(inferred.weekly, ["Rest", "Push", "Pull", "Legs", "Rest", "Push", "Rest"])
    }

    func testOneOffMissIsStillWeekly() {
        let types: [Int: String] = [2: "Push", 3: "Pull", 4: "Legs", 6: "Push"]
        // One Monday skipped (3 of 4 still agree).
        let doc = history(weeks: 6) { w, back in back == 15 && w == 2 ? nil : types[w] }
        XCTAssertEqual(inferSchedule(doc, s, now).mode, .weekly)
    }

    func testRollingThreeOnOneOffIsRotationOfThree() {
        let order = ["Push", "Pull", "Legs"]
        var n = 0
        var days: [(DayDate, String)] = []
        let today = DayDate(now)
        for back in stride(from: 56, through: 1, by: -1) where back % 4 != 0 {
            days.append((today.adding(days: -back), order[n % 3]))
            n += 1
        }
        let inferred = inferSchedule(parseDoc(logText(days)), s, now)
        XCTAssertEqual(inferred.mode, .rotation)
        XCTAssertEqual(inferred.restEvery, 3)
        XCTAssertTrue(inferred.guessed)
    }

    func testTwoOnOneOffIsRotationOfTwo() {
        var days: [(DayDate, String)] = []
        let today = DayDate(now)
        let order = ["Push", "Pull", "Legs"]
        var n = 0
        for back in stride(from: 56, through: 1, by: -1) where back % 3 != 0 {
            days.append((today.adding(days: -back), order[n % 3]))
            n += 1
        }
        let inferred = inferSchedule(parseDoc(logText(days)), s, now)
        XCTAssertEqual(inferred.mode, .rotation)
        XCTAssertEqual(inferred.restEvery, 2)
    }

    func testTooLittleHistoryFallsBackToThree() {
        let doc = parseDoc(logText([(day(2026, 12, 10), "Push"), (day(2026, 12, 11), "Pull")]))
        let inferred = inferSchedule(doc, s, now)
        XCTAssertEqual(inferred.mode, .rotation)
        XCTAssertEqual(inferred.restEvery, 3)
        XCTAssertEqual(inferSchedule(parseDoc(""), s, now).restEvery, 3)
    }
}

final class ScheduleSuggestionTests: XCTestCase {
    private let now = local(2026, 12, 15, 9)  // Tuesday
    private let today = day(2026, 12, 15)

    private func suggest(_ schedule: Schedule, _ log: [(DayDate, String)], planned: [DayDate: String] = [:],
                         days: Int = 6) -> [DayDate: String] {
        scheduleSuggestions(schedule, parseDoc(logText(log)), s, now, planned: planned,
                            through: today.adding(days: days))
    }

    private let threeDays: [(DayDate, String)] = [(day(2026, 12, 10), "Push"), (day(2026, 12, 11), "Pull"),
                                                  (day(2026, 12, 12), "Legs"), (day(2026, 12, 8), "Push"),
                                                  (day(2026, 12, 9), "Pull"), (day(2026, 12, 7), "Legs")]

    func testRestAfterEveryNWorkoutDays() {
        let log: [(DayDate, String)] = [(day(2026, 12, 4), "Push"), (day(2026, 12, 5), "Pull"), (day(2026, 12, 6), "Legs"),
                                        (day(2026, 12, 12), "Push"), (day(2026, 12, 13), "Pull"), (day(2026, 12, 14), "Legs")]
        // Three days in a row up to yesterday: rest today, then the rotation carries on and rests again after three.
        let r = suggest(Schedule(mode: .rotation, restEvery: 3), log)
        XCTAssertEqual(r[today], "Rest")
        XCTAssertEqual(r[today.adding(days: 1)], "Push")
        XCTAssertEqual(r[today.adding(days: 2)], "Pull")
        XCTAssertEqual(r[today.adding(days: 3)], "Legs")
        XCTAssertEqual(r[today.adding(days: 4)], "Rest")
    }

    func testStreakSoFarCounts() {
        let log: [(DayDate, String)] = [(day(2026, 12, 8), "Legs"), (day(2026, 12, 13), "Push"), (day(2026, 12, 14), "Pull")]
        let r = suggest(Schedule(mode: .rotation, restEvery: 3), log)
        XCTAssertEqual(r[today], "Legs")
        XCTAssertEqual(r[today.adding(days: 1)], "Rest")
        XCTAssertEqual(suggest(Schedule(mode: .rotation, restEvery: 2), log)[today], "Rest")
    }

    func testWorkoutLoggedTodayStartsTomorrow() {
        let log: [(DayDate, String)] = [(day(2026, 12, 8), "Legs"), (day(2026, 12, 14), "Push"), (today, "Pull")]
        let r = suggest(Schedule(mode: .rotation, restEvery: 3), log)
        XCTAssertNil(r[today])
        XCTAssertEqual(r[today.adding(days: 1)], "Legs")
    }

    func testPlannedDaysOverrideAndMoveTheRotationOn() {
        let log: [(DayDate, String)] = [(day(2026, 12, 8), "Legs"), (day(2026, 12, 13), "Push"), (day(2026, 12, 14), "Pull")]
        // A planned rest today starts the count again, so Legs comes tomorrow and the rest after three days.
        let rest = suggest(Schedule(mode: .rotation, restEvery: 3), log, planned: [today: "Rest"])
        XCTAssertNil(rest[today])
        XCTAssertEqual(rest[today.adding(days: 1)], "Legs")
        // A planned Push tomorrow: what follows it is Pull, and it counts as a workout day.
        let moved = suggest(Schedule(mode: .rotation, restEvery: 5), log, planned: [today.adding(days: 1): "Push"])
        XCTAssertEqual(moved[today], "Legs")
        XCTAssertNil(moved[today.adding(days: 1)])
        XCTAssertEqual(moved[today.adding(days: 2)], "Pull")
    }

    func testTheMostRecentOrderWinsOverTheSplitOrder() {
        // Split Push, Pull, Legs, but the last week went Legs, Pull, Push: suggestions keep Legs, Pull, Push.
        let log: [(DayDate, String)] = [(day(2026, 12, 3), "Push"), (day(2026, 12, 4), "Pull"), (day(2026, 12, 5), "Legs"),
                                        (day(2026, 12, 10), "Legs"), (day(2026, 12, 11), "Pull"), (day(2026, 12, 12), "Push")]
        let r = scheduleSuggestions(Schedule(mode: .rotation, restEvery: 3), parseDoc(logText(log)), s, now,
                                    split: ["Push", "Pull", "Legs"], through: today.adding(days: 8))
        XCTAssertEqual((0...7).map { r[today.adding(days: $0)] },
                       ["Legs", "Pull", "Push", "Rest", "Legs", "Pull", "Push", "Rest"])
    }

    func testPlannedDaysSetTheOrderForTheDaysAfterThem() {
        // Henry's week: Legs, Pull, Push logged; rest; Legs, Pull, Push planned. Next comes Rest, then Legs, Pull, Push.
        let now = local(2026, 12, 20, 0)
        let today = day(2026, 12, 20)
        let log: [(DayDate, String)] = [(day(2026, 12, 13), "Legs"), (day(2026, 12, 14), "Pull"), (day(2026, 12, 15), "Push"),
                                        (day(2026, 12, 17), "Legs"), (day(2026, 12, 18), "Pull"), (day(2026, 12, 19), "Push")]
        let planned: [DayDate: String] = [today: "Rest", day(2026, 12, 21): "Legs", day(2026, 12, 22): "Pull",
                                          day(2026, 12, 23): "Push"]
        let r = scheduleSuggestions(Schedule(mode: .rotation, restEvery: 3), parseDoc(logText(log)), s, now,
                                    split: ["Push", "Pull", "Legs"], planned: planned, through: day(2026, 12, 28))
        XCTAssertEqual((24...28).map { r[day(2026, 12, $0)] }, ["Rest", "Legs", "Pull", "Push", "Rest"])
        // Plan Pull, Legs, Push instead and the days after follow that order.
        var other = planned
        other[day(2026, 12, 21)] = "Pull"
        other[day(2026, 12, 22)] = "Legs"
        let r2 = scheduleSuggestions(Schedule(mode: .rotation, restEvery: 3), parseDoc(logText(log)), s, now,
                                     split: ["Push", "Pull", "Legs"], planned: other, through: day(2026, 12, 28))
        XCTAssertEqual((24...28).map { r2[day(2026, 12, $0)] }, ["Rest", "Pull", "Legs", "Push", "Rest"])
    }

    func testWeeklyFollowsTheWeekdays() {
        let weekly = ["Rest", "Push", "Pull", "Legs", "Rest", "Push", "Rest"]
        let r = suggest(Schedule(mode: .weekly, weekly: weekly), [])
        XCTAssertEqual(r[today], "Pull")  // Tuesday
        XCTAssertEqual(r[today.adding(days: 1)], "Legs")
        XCTAssertEqual(r[today.adding(days: 2)], "Rest")
        XCTAssertEqual(r[today.adding(days: 3)], "Push")
        XCTAssertEqual(r[today.adding(days: 5)], "Rest")  // Sunday
        XCTAssertEqual(r[today.adding(days: 6)], "Push")  // Monday
        XCTAssertNil(suggest(Schedule(mode: .weekly, weekly: weekly), [], planned: [today: "Legs"])[today])
    }

    func testNoDayTypesYetMeansNoRotationSuggestions() {
        XCTAssertTrue(suggest(Schedule(mode: .rotation), []).isEmpty)
    }

    func testBasisIsTheDateOfTheLastSessionOfThatType() {
        let doc = parseDoc(logText([(day(2026, 12, 10), "Push"), (day(2026, 12, 11), "Pull"), (day(2026, 12, 12), "Push")]))
        XCTAssertEqual(suggestionBasis(doc, dayName: "Push", now), day(2026, 12, 12))
        XCTAssertEqual(suggestionBasis(doc, dayName: "pull", now), day(2026, 12, 11))
        XCTAssertNil(suggestionBasis(doc, dayName: "Legs", now))
        XCTAssertNil(suggestionBasis(doc, dayName: "Rest", now))
    }
}

final class ProgressionHintTests: XCTestCase {
    private let now = local(2026, 12, 15, 9)

    private func hint(_ line: String, _ settings: Settings = s, units: String = "lb") -> ProgressionHint? {
        let doc = parseDoc("12/10/26\nPush\n\(line)\n")
        return progressionHint(doc, settings, line.components(separatedBy: "-")[0], now, units: units)
    }

    func testBelowTheTopOfTheRangeAddsOneRep() {
        let h = hint("Rows-135-8/135-7/")
        XCTAssertEqual(h?.lastText, "Last: 135 × 8")
        XCTAssertEqual(h?.tryText, "Try 135 × 9")
    }

    func testOneSessionAtTheTopDoesNotAddWeight() {
        let h = hint("Rows-135-10/135-9/")
        XCTAssertEqual(h?.tryText, "Try 135 × 10")
        XCTAssertEqual(hint("Rows-60-10/", units: "kg")?.tryText, "Try 60 × 10")
    }

    func testTheTopSetIsTheHeaviestOne() {
        let h = hint("Bench-185-5/205-3/195-4/")
        XCTAssertEqual(h?.lastText, "Last: 205 × 3")
        XCTAssertEqual(h?.tryText, "Try 205 × 4")
    }

    func testCustomRangeForAnExercise() {
        let custom = settingRepRange(s, "Bench", 4...6)
        XCTAssertEqual(repRange(custom, "bench"), 4...6)
        XCTAssertEqual(hint("Bench-135-6/", custom)?.tryText, "Try 135 × 6")
        XCTAssertEqual(hint("Bench-135-5/", custom)?.tryText, "Try 135 × 6")
        // Back to the default range: nothing is stored for it.
        XCTAssertNil(settingRepRange(custom, "Bench", 6...10).exercises["bench"])
    }

    func testBodyweightIsRepsOnly() {
        let h = hint("Pull ups-12/10/")
        XCTAssertEqual(h?.lastText, "Last: 12 reps")
        XCTAssertEqual(h?.tryText, "Try 13 reps")
    }

    func testNoHistoryNoHint() {
        XCTAssertNil(progressionHint(parseDoc(""), s, "Bench", now))
        XCTAssertNil(progressionHint(parseDoc("12/10/26\nPush\nRows-100-8/\n"), s, "Bench", now))
    }
}

final class WeekStripTests: XCTestCase {
    private let now = local(2026, 12, 15, 9)  // Tuesday
    private let weekly = Schedule(mode: .weekly, weekly: ["Rest", "Push", "Pull", "Legs", "Rest", "Push", "Rest"])

    private func calendar(firstWeekday: Int) -> Calendar {
        var c = Calendar.current
        c.firstWeekday = firstWeekday
        return c
    }

    private func strip(_ log: [(DayDate, String)] = [], planned: [DayDate: String] = [:], firstWeekday: Int = 1) -> [WeekDay] {
        weekStrip(parseDoc(logText(log)), s, weekly, now, planned: planned, calendar: calendar(firstWeekday: firstWeekday))
    }

    private func state(_ week: [WeekDay], _ d: DayDate) -> WeekDay.State? { week.first { $0.date == d }?.state }

    func testSevenDaysFromTheFirstWeekdayWithTodayMarked() {
        let sunday = strip(firstWeekday: 1)
        XCTAssertEqual(sunday.count, 7)
        XCTAssertEqual(sunday.first?.date, day(2026, 12, 13))
        XCTAssertEqual(sunday.last?.date, day(2026, 12, 19))
        XCTAssertEqual(sunday.filter(\.isToday).map(\.date), [day(2026, 12, 15)])
        let monday = strip(firstWeekday: 2)
        XCTAssertEqual(monday.first?.date, day(2026, 12, 14))
        XCTAssertEqual(monday.last?.date, day(2026, 12, 20))
    }

    func testDoneWinsAndPastDaysWithoutAWorkoutAreNone() {
        let w = strip([(day(2026, 12, 14), "Push")])
        XCTAssertEqual(state(w, day(2026, 12, 14)), .done("Push"))
        XCTAssertEqual(state(w, day(2026, 12, 13)), WeekDay.State.none)  // a Sunday the schedule rests, but past: none
    }

    func testComingDaysFollowTheScheduleWithRestQuiet() {
        let w = strip()
        XCTAssertEqual(state(w, day(2026, 12, 15)), .planned("Pull"))
        XCTAssertEqual(state(w, day(2026, 12, 16)), .planned("Legs"))
        XCTAssertEqual(state(w, day(2026, 12, 17)), .rest)
        XCTAssertEqual(state(w, day(2026, 12, 18)), .planned("Push"))
        XCTAssertEqual(state(w, day(2026, 12, 19)), .rest)
    }

    func testAPlanOverridesTheScheduleAndAPlannedRestShows() {
        let w = strip(planned: [day(2026, 12, 17): "Legs", day(2026, 12, 18): "Rest"])
        XCTAssertEqual(state(w, day(2026, 12, 17)), .planned("Legs"))
        XCTAssertEqual(state(w, day(2026, 12, 18)), .rest)
    }

    func testTodayDoneShowsDoneAndTheRestOfTheWeekCarriesOn() {
        let w = strip([(day(2026, 12, 15), "Pull")])
        XCTAssertEqual(state(w, day(2026, 12, 15)), .done("Pull"))
        XCTAssertEqual(w.first { $0.isToday }?.state, .done("Pull"))
        XCTAssertEqual(state(w, day(2026, 12, 16)), .planned("Legs"))
    }

    func testRotationHasNothingToSuggestWithoutHistory() {
        let w = weekStrip(parseDoc(""), s, Schedule(mode: .rotation), now, calendar: calendar(firstWeekday: 1))
        XCTAssertEqual(state(w, day(2026, 12, 16)), WeekDay.State.none)
    }
}

final class ExerciseSummaryLineTests: XCTestCase {
    func testAllNamesWhenTheyFit() {
        XCTAssertEqual(exerciseSummaryLine(["Chin Ups", "Hammer Curls", "Rows"]), "Chin Ups, Hammer Curls, Rows")
        XCTAssertEqual(exerciseSummaryLine(["Squat"]), "Squat")
        XCTAssertEqual(exerciseSummaryLine([]), "")
    }

    func testTheRestIsCounted() {
        let line = exerciseSummaryLine(["Weighted Chin Ups", "Hammer Curls", "Underhand Rows", "Face Pulls"])
        XCTAssertEqual(line, "Weighted Chin Ups, Hammer Curls +2")
    }

    func testTheFirstNameIsAlwaysShown() {
        XCTAssertEqual(exerciseSummaryLine(["Romanian Deadlift With A Very Long Name Indeed", "Curls"], maxChars: 10),
                       "Romanian Deadlift With A Very Long Name Indeed +1")
    }
}
