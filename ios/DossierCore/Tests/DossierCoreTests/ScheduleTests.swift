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

    /// A core class after Push: Push was still done that day, so Pull is next, not Push again.
    func testASecondWorkoutOnADayDoesNotHideTheFirst() {
        let log: [(DayDate, String)] = [(day(2026, 11, 29), "Pull"), (day(2026, 12, 2), "Legs"), (day(2026, 12, 5), "Push"),
                                        (day(2026, 12, 8), "Pull"), (day(2026, 12, 11), "Legs"),
                                        (day(2026, 12, 14), "Push"), (day(2026, 12, 14), "Core and carries")]
        for split in [nil, ["Push", "Pull", "Legs"]] {
            let r = scheduleSuggestions(Schedule(mode: .rotation, restEvery: 3), parseDoc(logText(log)), s, now,
                                        split: split, through: today.adding(days: 1))
            XCTAssertEqual(r[today], "Pull")
            XCTAssertEqual(r[today.adding(days: 1)], "Legs")
        }
        // Two workouts of the split on one day were both done.
        let both = suggest(Schedule(mode: .rotation, restEvery: 3), log.dropLast() + [(day(2026, 12, 14), "Pull")])
        XCTAssertEqual(both[today], "Legs")
    }

    /// Someone who takes classes and no lifting: classes in the split come round, count as done and earn a rest day.
    func testClassesInTheSplitComeRound() {
        func attended(_ days: [(DayDate, String)]) -> Doc {
            parseDoc(days.map { day, name in
                let bout = CardioEntry(activity: classActivity(name)!, place: .indoor, minutes: 50)
                return "\(day.logText)\n\(name)\n\(bout.logText)"
            }.joined(separator: "\n"))
        }
        let split = ["Core class", "Pilates"], every = Schedule(mode: .rotation, restEvery: 3)
        func next(_ doc: Doc, _ split: [String]?) -> [DayDate: String] {
            scheduleSuggestions(every, doc, s, now, split: split, through: today.adding(days: 2))
        }
        XCTAssertEqual(next(parseDoc(""), split)[today], "Core class")
        XCTAssertEqual(next(parseDoc(""), ["Pilates"])[today], "Pilates")

        let one = attended([(today.adding(days: -1), "Core class")])
        XCTAssertEqual(next(one, split)[today], "Pilates")
        XCTAssertEqual(next(one, split)[today.adding(days: 1)], "Core class")
        XCTAssertEqual(rotationCycle(one, split: split).first, "Pilates")
        let week = weekStrip(one, s, every, now, split: split).first { $0.date == today.adding(days: -1) }
        XCTAssertEqual(week?.state, .done("Core class"))
        // Done today: the next one is tomorrow's.
        let both = attended([(today.adding(days: -1), "Core class"), (today, "Pilates")])
        XCTAssertNil(next(both, split)[today])
        XCTAssertEqual(next(both, split)[today.adding(days: 1)], "Core class")
        let three = attended((1...3).reversed().map { (today.adding(days: -$0), "Pilates") })
        XCTAssertEqual(next(three, ["Pilates"])[today], "Rest")
        XCTAssertEqual(next(three, ["Pilates"])[today.adding(days: 1)], "Pilates")

        // A class outside the split still doesn't move the lifting on.
        XCTAssertEqual(next(one, ["Push", "Pull", "Legs"])[today], "Push")
    }

    /// Lifting with a class after it, every week: the weekday is still that lifting day.
    func testASecondWorkoutDoesNotChangeTheWeek() {
        var log: [(DayDate, String)] = []
        for week in stride(from: 5, through: 1, by: -1) {
            let monday = day(2026, 12, 14).adding(days: -7 * (week - 1))
            log += [(monday, "Push"), (monday.adding(days: -3), "Legs")]
            if week < 4 { log.append((monday, "Core")) }
        }
        log.sort { $0.0 < $1.0 }
        let inferred = inferSchedule(parseDoc(logText(log)), s, now)
        XCTAssertEqual(inferred.mode, .weekly)
        XCTAssertEqual(inferred.day(onWeekday: 2), "Push")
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

    func testDoneWinsAndDaysBeforeTheFirstWorkoutAreNone() {
        let w = strip([(day(2026, 12, 14), "Push")])
        XCTAssertEqual(state(w, day(2026, 12, 14)), .done("Push"))
        XCTAssertEqual(state(w, day(2026, 12, 13)), WeekDay.State.none)  // before the log began
        XCTAssertEqual(state(strip(planned: [day(2026, 12, 14): "Push"]), day(2026, 12, 14)), WeekDay.State.none)
    }

    /// Henry, Dec 30 2026: pulled on Sunday, didn't open the app on Tuesday, and Tuesday was blank on Wednesday.
    func testAPastDayWithNothingLoggedWasARestDay() {
        let w = strip([(day(2026, 12, 13), "Pull")])
        XCTAssertEqual(state(w, day(2026, 12, 14)), .rest)
        // Also with a workout still planned there; it moves on, the day stays a rest day.
        XCTAssertEqual(state(strip([(day(2026, 12, 13), "Pull")], planned: [day(2026, 12, 14): "Push"]), day(2026, 12, 14)), .rest)
        // A whole week gone by.
        let before = weekStrip(parseDoc(logText([(day(2026, 12, 1), "Push")])), s, weekly, now, weeks: -1,
                               calendar: calendar(firstWeekday: 1))
        XCTAssertEqual(before.map(\.state), Array(repeating: .rest, count: 7))
        XCTAssertFalse(wasRestDay(parseDoc(logText([(day(2026, 12, 13), "Pull")])), day(2026, 12, 15), now))  // today
    }

    /// A class or a walk doesn't move the schedule on, but its day was no rest day.
    func testAPastClassOrWalkShowsInsteadOfRest() {
        let pilates = CardioEntry(activity: classActivity("Pilates")!, place: .indoor, minutes: 50).logText
        let doc = parseDoc(logText([(day(2026, 12, 7), "Push")]) + "\n\n12/14/26\nPilates\n\(pilates)\n")
        let w = weekStrip(doc, s, weekly, now, split: ["Push", "Pull", "Legs"], calendar: calendar(firstWeekday: 1))
        XCTAssertEqual(state(w, day(2026, 12, 14)), .done("Pilates"))
        XCTAssertEqual(state(w, day(2026, 12, 13)), .rest)
        XCTAssertEqual(state(w, day(2026, 12, 15)), .planned("Pull"))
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

    /// Push with a core class after it, still Push in the strip.
    func testADayWithTwoWorkoutsShowsTheUsualOne() {
        let log: [(DayDate, String)] = [(day(2026, 12, 7), "Push"), (day(2026, 12, 14), "Push"), (day(2026, 12, 14), "Core")]
        let w = weekStrip(parseDoc(logText(log)), s, Schedule(mode: .rotation), local(2026, 12, 15, 9),
                          calendar: calendar(firstWeekday: 1))
        XCTAssertEqual(w[1].state, .done("Push"))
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

/// Saved plans follow the order when a workout is skipped (`plansFollowingSchedule`).
final class PlansFollowingScheduleTests: XCTestCase {
    private let ppl = ["Push", "Pull", "Legs"]
    private let rotation = Schedule(mode: .rotation, restEvery: 3)
    /// Henry's days: Dec 17 Legs, 18 Pull, 19 Push, 20 rest, 21 Legs, 22 rest.
    private let log: [(DayDate, String)] = [
        (day(2026, 12, 13), "Legs"), (day(2026, 12, 14), "Pull"), (day(2026, 12, 15), "Push"),
        (day(2026, 12, 17), "Legs"), (day(2026, 12, 18), "Pull"), (day(2026, 12, 19), "Push (home)"),
        (day(2026, 12, 21), "Legs (home)")]

    private func plans(_ days: [(Int, String)], chosen: Set<Int> = []) -> [DayDate: PlannedWorkout] {
        Dictionary(uniqueKeysWithValues: days.map { d, name in
            let date = day(2026, 12, d)
            // The bench reps carry the date, to see where each plan's sets end up.
            let sets = [SetInput(weight: .number(100), reps: d)]
            return (date, PlannedWorkout(date: date, dayName: name,
                                         exercises: isRestDay(name) ? [] : [PlannedExercise(name: "Bench", sets: sets)],
                                         chosen: chosen.contains(d) ? true : nil))
        })
    }

    private func follow(_ plans: [DayDate: PlannedWorkout], on d: Int = 23, _ log: [(DayDate, String)]? = nil,
                        _ schedule: Schedule? = nil) -> [DayDate: PlannedWorkout] {
        plansFollowingSchedule(plans, schedule ?? rotation, parseDoc(logText(log ?? self.log)), local(2026, 12, d, 2),
                               split: ppl)
    }

    /// What each day shows: its plan, else the suggestion.
    private func shown(_ plans: [DayDate: PlannedWorkout], _ days: ClosedRange<Int>, on d: Int = 23,
                       _ log: [(DayDate, String)]? = nil) -> [String?] {
        let suggested = scheduleSuggestions(rotation, parseDoc(logText(log ?? self.log)), s, local(2026, 12, d, 2),
                                            split: ppl, planned: plans.mapValues(\.dayName), through: day(2026, 12, 31))
        return days.map { plans[day(2026, 12, $0)]?.dayName ?? suggested[day(2026, 12, $0)] }
    }

    private func moved(_ plans: [DayDate: PlannedWorkout]) -> [Int: Int] {
        Dictionary(uniqueKeysWithValues: plans.values.filter { !$0.isRest }.map { ($0.date.day, $0.exercises[0].sets[0].reps) })
    }

    func testPullComesAfterLegsAndARestDay() {
        // As saved on Henry's phone: Pull on the 22nd was switched to Rest, and Push stayed on the 23rd.
        let saved = plans([(16, "Rest"), (20, "Rest"), (22, "Rest"), (23, "Push"), (24, "Rest"), (25, "Legs"),
                           (26, "Pull"), (27, "Push"), (28, "Rest")])
        let r = follow(saved)
        // The rest days saved with the old order follow it too.
        XCTAssertEqual(shown(r, 23...29), ["Pull", "Push", "Legs", "Rest", "Pull", "Push", "Legs"])
        // Every saved plan is kept, with its own sets, on the day its workout moved to.
        XCTAssertEqual(moved(r), [24: 23, 25: 25, 27: 26, 28: 27])
        XCTAssertTrue(r.allSatisfy { $0.key == $0.value.date })
        XCTAssertEqual(follow(r), r)
        // Nothing saved gives the same day.
        XCTAssertEqual(shown([:], 23...23), ["Pull"])
    }

    func testAMissedPlanWithoutARestDayIsNotSkipped() {
        XCTAssertEqual(shown(follow(plans([(22, "Pull"), (23, "Push")])), 23...24), ["Pull", "Push"])
    }

    func testPlansInOrderStayAndLoseTheirMark() {
        let saved = plans([(23, "Pull"), (24, "Push"), (25, "Legs")], chosen: [24])
        XCTAssertEqual(follow(saved), plans([(23, "Pull"), (24, "Push"), (25, "Legs")]))
    }

    func testAWorkoutPickedOverTheScheduleStays() {
        let r = follow(plans([(23, "Push"), (24, "Push")], chosen: [23]))
        XCTAssertEqual(shown(r, 23...26), ["Push", "Pull", "Legs", "Rest"])
        XCTAssertEqual(r[day(2026, 12, 23)]?.chosen, true)
        XCTAssertEqual(moved(r), [23: 23, 27: 24])
    }

    func testAPlanMovesEarlierWhenAWorkoutWasDoneEarly() {
        let early = log + [(day(2026, 12, 22), "Pull")]
        let r = follow(plans([(24, "Push"), (25, "Legs")]), early)
        // Three days in a row by the 23rd, so the 24th is a rest day now.
        XCTAssertEqual(shown(r, 23...25, early), ["Push", "Rest", "Legs"])
        XCTAssertEqual(moved(r), [23: 24, 25: 25])
    }

    func testAWorkoutPlannedOnADueRestDayStaysUntilTheOrderChanges() {
        let row = log + [(day(2026, 12, 22), "Pull"), (day(2026, 12, 23), "Push")]
        let saved = plans([(24, "Legs")], chosen: [24])
        let r = follow(saved, on: 24, row)
        XCTAssertEqual(moved(r), [24: 24])
        XCTAssertEqual(follow(r, on: 24, row), r)
        XCTAssertEqual(shown(r, 24...26, on: 24, row), ["Legs", "Rest", "Pull"])
        // Push skipped on the 23rd: Legs waits.
        XCTAssertEqual(shown(follow(r, on: 24, Array(row.dropLast())), 24...25, on: 24, Array(row.dropLast())), ["Push", "Legs"])
    }

    func testTodayStaysOnceTrainedAndPastPlansAreLeftAlone() {
        let done = log + [(day(2026, 12, 23), "Legs")]
        let r = follow(plans([(20, "Rest"), (22, "Pull"), (23, "Pull"), (24, "Push")]), done)
        XCTAssertEqual(r[day(2026, 12, 22)]?.dayName, "Pull")
        XCTAssertEqual(r[day(2026, 12, 23)]?.dayName, "Pull")
        XCTAssertEqual(shown(r, 24...25, done), ["Pull", "Push"])
        XCTAssertEqual(moved(r), [22: 22, 23: 23, 25: 24])
    }

    private func pick(_ name: String, on d: Int = 23, _ plans: [DayDate: PlannedWorkout]) -> [DayDate: PlannedWorkout] {
        pickingWorkout(name, on: day(2026, 12, d), plans, rotation, parseDoc(logText(log)), s, local(2026, 12, 23, 2),
                       split: ppl)
    }

    func testAClassOrCardioTodayKeepsTheLiftingDayForTomorrow() {
        for name in ["Solid Core", "Cardio", "Rest"] {
            let r = pick(name, plans([(23, "Pull"), (24, "Push")]))
            XCTAssertEqual(shown(r, 23...25), [name, "Pull", "Push"].map { $0 })
            // The exercises edited into today's Pull go with it.
            XCTAssertEqual(r[day(2026, 12, 24)]?.exercises[0].sets[0].reps, 23)
            XCTAssertEqual(r[day(2026, 12, 25)]?.exercises[0].sets[0].reps, 24)
            // And come back when Pull is picked again, also after the app was closed in between.
            XCTAssertEqual(pick("Pull", r), plans([(23, "Pull"), (24, "Push")]))
        }
    }

    func testPickingWithNothingSavedLeavesOnlyThePick() {
        let r = pick("Legs", [:])
        XCTAssertEqual(r, [day(2026, 12, 23): PlannedWorkout(date: day(2026, 12, 23), dayName: "Legs", exercises: [], chosen: true,
                                                                turn: .init(since: day(2026, 12, 23), before: 0))])
        XCTAssertEqual(shown(r, 23...26), ["Legs", "Pull", "Push", "Rest"])
        XCTAssertEqual(follow(r), r)
        XCTAssertEqual(pick("Pull", r), [:])
    }

    func testClassesAndWeeklySchedulesStayOnTheirDates() {
        let saved = plans([(23, "Solid Core"), (24, "Cardio")])
        XCTAssertEqual(follow(saved), saved)
        let push = plans([(23, "Push")])
        let weekly = Schedule(mode: .weekly, weekly: ["Rest", "Push", "Pull", "Legs", "Rest", "Push", "Rest"])
        XCTAssertEqual(follow(push, nil, weekly), push)
    }

    /// Opens the app once a day with nothing logged, from the 23rd through `last`.
    private func resting(_ plans: [DayDate: PlannedWorkout], through last: Int) -> [DayDate: PlannedWorkout] {
        (23...last).reduce(plans) { follow($0, on: $1) }
    }

    func testAnyNumberOfRestDaysPushesTheWorkoutsBackInOrder() {
        let saved = plans([(23, "Pull"), (24, "Push"), (25, "Legs"), (26, "Rest"), (27, "Pull")])
        for off in 1...3 {
            let now = 23 + off
            // The app opened every day, or not once.
            for r in [resting(saved, through: now), follow(saved, on: now)] {
                XCTAssertEqual(shown(r, now...(now + 4), on: now), ["Pull", "Push", "Legs", "Rest", "Pull"], "\(off) off")
                XCTAssertEqual(moved(r), [now: 23, now + 1: 24, now + 2: 25, now + 4: 27], "\(off) off")
            }
        }
    }

    func testTheNextWorkoutFollowsOnceOneIsLogged() {
        let saved = plans([(23, "Pull"), (24, "Push"), (25, "Legs")])
        let done = log + [(day(2026, 12, 25), "Pull")]
        let r = follow(resting(saved, through: 25), on: 26, done)
        XCTAssertEqual(shown(r, 26...27, on: 26, done), ["Push", "Legs"])
        XCTAssertEqual(r[day(2026, 12, 26)]?.exercises[0].sets[0].reps, 24)
        XCTAssertEqual(r[day(2026, 12, 27)]?.exercises[0].sets[0].reps, 25)
    }

    func testRestDaysPushSwappedWorkoutsBackToo() {
        // Legs and Push swapped by hand after Pull.
        let saved = follow(plans([(23, "Pull"), (24, "Legs"), (25, "Push")], chosen: [24, 25]))
        XCTAssertEqual(shown(saved, 23...25), ["Pull", "Legs", "Push"])
        for now in 24...26 {
            for r in [resting(saved, through: now), follow(saved, on: now)] {
                XCTAssertEqual(shown(r, now...(now + 2), on: now), ["Pull", "Legs", "Push"])
                XCTAssertEqual([0, 1, 2].map { r[day(2026, 12, now + $0)]?.exercises[0].sets[0].reps }, [23, 24, 25])
            }
        }
        // Pull done on the 24th: the swap goes on from there.
        let done = log + [(day(2026, 12, 24), "Pull")]
        XCTAssertEqual(shown(follow(resting(saved, through: 24), on: 25, done), 25...26, on: 25, done), ["Legs", "Push"])
    }

    func testARestDayTheUserPickedStaysOnItsDate() {
        let saved = plans([(23, "Pull"), (25, "Rest")], chosen: [25])
        let r = resting(saved, through: 24)
        XCTAssertEqual(shown(r, 24...27, on: 24), ["Pull", "Rest", "Push", "Legs"])
        XCTAssertEqual(r[day(2026, 12, 25)]?.chosen, true)
    }

    func testAWorkoutPickedForADayNotTrainedIsStillNext() {
        let r = follow(pick("Legs", [:]), on: 25)
        XCTAssertEqual(shown(r, 25...27, on: 25), ["Legs", "Pull", "Push"])
    }

    func testAPlanThatIsOnlyTheSuggestionFollowsIt() {
        let saved = plans([(23, "Pull"), (24, "Push"), (25, "Legs")], chosen: [25])
        let r = plansWithoutCopies(saved, from: day(2026, 12, 23)) { plan in
            // Push was changed by hand, the others hold what is suggested.
            plan.dayName == "Push" ? [] : plan.exercises
        }
        XCTAssertNil(r[day(2026, 12, 23)])
        XCTAssertEqual(r[day(2026, 12, 24)], saved[day(2026, 12, 24)])
        XCTAssertEqual(r[day(2026, 12, 25)]?.exercises, [])
        XCTAssertEqual(r[day(2026, 12, 25)]?.chosen, true)
    }

    func testPlansSavedByEarlierVersionsStillRead() throws {
        let old = #"[{"date":{"year":2026,"month":12,"day":23},"dayName":"Push","exercises":[]}]"#
        let read = try JSONDecoder().decode([PlannedWorkout].self, from: Data(old.utf8))
        XCTAssertEqual(read, [PlannedWorkout(date: day(2026, 12, 23), dayName: "Push", exercises: [])])
    }
}
