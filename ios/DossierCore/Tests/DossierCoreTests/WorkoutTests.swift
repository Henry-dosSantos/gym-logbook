import XCTest
@testable import DossierCore

// The button-first app's logic in Workout.swift.

private let now = local(2026, 12, 2, 18)
private let s = defaultSettings

private let log = """
11/24
Push
Bench-285-4/270-5/245-9/
Incline db-100s-6/95s-8/
Tricep pushdowns-175-6/175-6/

11/26
Pull
Pull ups-10/9/
Rows-180-8/

11/28
Legs
Squat-315-5/

11/30
Push
Bench-285-4/270-5/245-8/
Incline db-100s-6/100s-6/
Tricep pushdowns-175-6/175-6/
Db lat raises-35-10/
"""

final class LastSessionSummaryTests: XCTestCase {
    func testLastPush() {
        let r = lastSessionSummary(parseDoc(log), s, dayKey: "push", now)
        XCTAssertEqual(r?.date, "11/30")
        XCTAssertEqual(r?.items.map(\.name), ["Bench", "Incline db", "Tricep pushdowns", "Db lat raises"])
        XCTAssertEqual(r?.items.first?.first, SetInput(weight: .number(285), reps: 4))
        XCTAssertEqual(r?.items[1].first, SetInput(weight: .number(100), pair: true, reps: 6))
    }

    func testNeverDoneAndTodayIsSkipped() {
        XCTAssertNil(lastSessionSummary(parseDoc(log), s, dayKey: "arms", now))
        let text = startDay(log, "Push", now)
        XCTAssertEqual(lastSessionSummary(parseDoc(text), s, dayKey: "push", now)?.date, "11/30")
    }
}

/// The list after today's workout is renamed partway through.
final class RenamedWorkoutTests: XCTestCase {
    private let pull = ["Pull ups", "Rows"]

    private func list(_ day: String?, log text: String = log, starter: [String]? = nil, kept: [String]) -> [String] {
        dayTemplate(parseDoc(text), s, day: day, now, starter: starter, kept: kept)
    }

    func testNewNameKeepsTheList() {
        let started = logSet(startDay(log, "Pull", now), "Pull ups", SetInput(weight: nil, reps: 10), s, now)
        XCTAssertEqual(list("Pull", log: started, kept: []), pull)
        let renamed = setDay(started, "Pullb", now)
        XCTAssertEqual(todayState(parseDoc(renamed), s, now).day, "Pullb")
        XCTAssertEqual(list("Pullb", log: renamed, kept: pull), pull)
        // Renamed again, still never used.
        XCTAssertEqual(list("Pullc", log: setDay(renamed, "Pullc", now), kept: pull), pull)
    }

    func testKnownNameSwitchesToItsOwnList() {
        XCTAssertEqual(list("Push", kept: pull), ["Bench", "Incline db", "Tricep pushdowns", "Db lat raises"])
        XCTAssertEqual(list("Legs", starter: ["Leg press"], kept: pull), ["Squat"])
    }

    func testPresetListAndClassesComeBeforeTheKeptOne() {
        XCTAssertEqual(list("Arms", starter: ["Curl"], kept: pull), ["Curl"])
        XCTAssertEqual(list("Cardio", kept: pull), [])
        XCTAssertEqual(list("Arms", kept: []), [])
    }
}

/// Today and the workout screen list the same exercises, at every place.
final class WorkoutListTests: XCTestCase {
    /// Pull at the gym with the machines, and at the apartment without them.
    private let log = """
    12/1/26
    Pull
    Lat pulldown-150-10/
    Cable rows-120-10/
    Rear Delt Rows-50-12/

    12/4/26
    Pull (apartment)
    Pull ups-10/
    Dumbbell rows-60-10/
    Hammer curls-30-12/

    12/8/26
    Pull
    Lat pulldown-150-10/
    Cable rows-120-10/
    Rear Delt Rows-50-12/

    """
    private let now = local(2026, 12, 11, 12)

    private func list(_ text: String, day: String = "Pull", _ place: Place, unavailable: Set<String> = [],
                      kept: [String] = []) -> [String] {
        workoutList(parseDoc(text), s, day: day, now, place: place, unavailable: unavailable, starter: nil, kept: kept)
    }

    func testTheListStaysTheSameFromTodayThroughTheWorkout() {
        XCTAssertEqual(list(log, .gym), ["Lat pulldown", "Cable rows", "Rear Delt Rows"])
        for place in [Place.gym, .apartment, .home] {
            let before = list(log, place, unavailable: ["lat pulldown"])
            XCTAssertEqual(before.count, 3, "\(place)")
            var text = startDay(log, "Pull", now, place: place)
            XCTAssertEqual(list(text, place, unavailable: ["lat pulldown"]), before, "\(place), started")
            for name in before {
                text = logSet(text, name, SetInput(weight: .number(50), reps: 10), s, now)
                XCTAssertEqual(list(text, place, unavailable: ["lat pulldown"]), before, "\(place), after \(name)")
            }
        }
    }

    func testAwayFromTheGymItIsWhatFitsThere() {
        let there = list(log, .apartment, unavailable: ["lat pulldown", "cable rows"])
        XCTAssertFalse(there.contains("Lat pulldown") || there.contains("Cable rows"))
        XCTAssertTrue(there.contains("Pull ups"))
        XCTAssertNotEqual(there, list(log, .gym))
    }

    func testAWorkoutNeverDoneKeepsTheListItWasGiven() {
        for place in [Place.gym, .apartment] {
            XCTAssertEqual(list(log, day: "Arms", place, kept: ["Curls", "Dips"]), ["Curls", "Dips"])
            XCTAssertEqual(list(log, day: "Arms", place), [])
            XCTAssertEqual(list(log, day: "Cardio", place, kept: ["Curls"]), [])
        }
    }
}

final class WorkoutTodayTests: XCTestCase {
    func testNoEntryToday() {
        let t = todayState(parseDoc(log), s, now)
        XCTAssertFalse(t.started)
        XCTAssertEqual(t.date, "12/2")
        XCTAssertNil(todayEntry(parseDoc(log), now))
    }

    func testYesterdayCountsBeforeFourAM() {
        let text = log + "\n\n12/1\nPull\nRows-180-8/\n"
        XCTAssertNotNil(todayEntry(parseDoc(text), local(2026, 12, 2, 2)))
        XCTAssertNil(todayEntry(parseDoc(text), local(2026, 12, 2, 5)))
    }

    func testStartDayThenLogSets() {
        var text = startDay(log, "Pull", now)
        XCTAssertTrue(text.hasSuffix("Db lat raises-35-10/\n\n12/2/26\nPull\n"))
        XCTAssertEqual(startDay(text, "Legs", now), text, "a second start does nothing")

        text = logSet(text, "Rows", SetInput(weight: .number(185), reps: 8), s, now)
        text = logSet(text, "Rows", SetInput(weight: .number(185), reps: 7), s, now)
        text = logSet(text, "Pull ups", SetInput(weight: nil, reps: 11), s, now)
        text = logSet(text, "Curls", SetInput(weight: .number(30), pair: true, reps: 12), s, now)
        XCTAssertTrue(text.hasSuffix("12/2/26\nPull\nRows-185-8/185-7/\nPull ups-11/\nCurls-30s-12/\n"), text)

        let t = todayState(parseDoc(text), s, now)
        XCTAssertTrue(t.started)
        XCTAssertEqual(t.day, "Pull")
        XCTAssertEqual(t.exercises.map(\.name), ["Rows", "Pull ups", "Curls"])
        XCTAssertEqual(t.exercises[0].sets, [SetInput(weight: .number(185), reps: 8),
                                             SetInput(weight: .number(185), reps: 7)])
        XCTAssertEqual(t.exercises[1].sets, [SetInput(weight: nil, reps: 11)])
        XCTAssertEqual(t.exercises[2].sets, [SetInput(weight: .number(30), pair: true, reps: 12)])
        XCTAssertEqual(t.setCount, 4)
    }

    func testStartOnEmptyLog() {
        XCTAssertEqual(startDay("", "Push", now), "12/2/26\nPush\n")
        let text = logSet(startDay("", "Push", now), "Bench", SetInput(weight: .number(135), reps: 5), s, now)
        XCTAssertEqual(text, "12/2/26\nPush\nBench-135-5/\n")
    }

    func testUndo() {
        var text = startDay(log, "Pull", now)
        let started = text
        text = logSet(text, "Rows", SetInput(weight: .number(185), reps: 8), s, now)
        let one = text
        text = logSet(text, "Rows", SetInput(weight: .number(185), reps: 7), s, now)
        XCTAssertEqual(undoSet(text, "Rows", s, now), one)
        XCTAssertEqual(undoSet(one, "Rows", s, now), started)
        XCTAssertEqual(undoSet(started, "Rows", s, now), started, "nothing to undo")
    }

    func testUndoLeavesEarlierEntriesAlone() {
        let text = startDay(log, "Push", now)
        XCTAssertEqual(undoSet(text, "Bench", s, now), text)
    }

    func testLogsOntoATypedLineWithoutTrailingSlashOnANewLine() {
        let text = log + "\n\n12/2\nPush\nBench-285-4 (felt heavy)\n"
        let out = logSet(text, "Bench", SetInput(weight: .number(270), reps: 5), s, now)
        XCTAssertTrue(out.hasSuffix("Bench-285-4 (felt heavy)\nBench-270-5/\n"), out)
        XCTAssertEqual(todayState(parseDoc(out), s, now).exercises[0].sets.count, 2)
    }

    func testAliasesMergeIntoOneExercise() {
        let text = log + "\n\n12/2\nPush\nFlat bench-285-4/\n"
        let out = logSet(text, "Bench", SetInput(weight: .number(270), reps: 5), s, now)
        XCTAssertTrue(out.hasSuffix("Flat bench-285-4/270-5/\n"), out)
    }

    func testSetDay() {
        let text = startDay(log, "Push", now)
        XCTAssertTrue(setDay(text, "Heavy push", now).hasSuffix("12/2/26\nHeavy push\n"))
        let bare = log + "\n\n12/2\n"
        XCTAssertTrue(setDay(bare, "Legs", now).hasSuffix("12/2\nLegs\n"))
    }

    func testCleanName() {
        XCTAssertEqual(cleanExerciseName("  leg press 45 "), "Leg press")
        XCTAssertEqual(cleanExerciseName("lat pull-down/close"), "Lat pull down close")
        XCTAssertEqual(cleanExerciseName("123"), "")
    }
}

final class WorkoutPredictionTests: XCTestCase {
    func testDayChoicesRotate() {
        let choices = dayChoices(parseDoc(log))
        XCTAssertEqual(choices.first?.name, "Pull", "pull was done longest ago")
        XCTAssertEqual(Set(choices.map(\.name)), ["Push", "Pull", "Legs"])
        XCTAssertEqual(choices.first?.last, "11/26")
    }

    func testDayChoicesOnEmptyLog() {
        XCTAssertEqual(dayChoices(parseDoc("")).map(\.name), ["Push", "Pull", "Legs"])
    }

    func testUpNextFollowsLastSessionOrder() {
        var text = startDay(log, "Push", now)
        XCTAssertEqual(Array(upNext(parseDoc(text), s, now).prefix(4)),
                       ["Bench", "Incline db", "Tricep pushdowns", "Db lat raises"])
        text = logSet(text, "Bench", SetInput(weight: .number(285), reps: 5), s, now)
        XCTAssertEqual(upNext(parseDoc(text), s, now).first, "Incline db")
        XCTAssertEqual(upNext(parseDoc(text), s, now, current: "Incline db").first, "Tricep pushdowns")
        XCTAssertFalse(upNext(parseDoc(text), s, now).contains("Bench"))
    }

    func testUpNextBeforeStartingUsesTheGivenDay() {
        XCTAssertEqual(upNext(parseDoc(log), s, now, dayKey: "pull").prefix(2), ["Pull ups", "Rows"])
    }

    func testUpNextOnPushDoesNotOfferLegExtensions() {
        let text = """
        1/1/26
        Legs
        Leg extensions-100-10/100-10/
        Squat-225-5/

        1/3/26
        Push
        Bench-135-5/135-5/

        1/8/26
        Push
        Bench-140-5/
        """
        let names = upNext(parseDoc(text), s, local(2026, 1, 10, 12), dayKey: "push")
        XCTAssertTrue(names.contains("Bench"))
        XCTAssertFalse(names.contains { $0.lowercased().contains("leg ext") })
        XCTAssertFalse(names.contains { $0.lowercased().contains("squat") })
    }

    /// Rear delt rows are filed under shoulders, which Pull leaves out. Done on Pull every week, they belong to it.
    func testAnExerciseDoneOnADayEveryWeekStaysOnItWhateverItsMuscle() {
        func week(_ day: Int, _ extra: String = "") -> String {
            "12/\(day)/26\nPull\nPull ups-10/\nRear Delt Rows-50-12/50-12/\nRows-180-10/\n\(extra)\n"
            + "12/\(day + 1)/26\nPush\nBench-185-5/\nIncline DB-60-8/\nTricep pushdowns-60-10/\n\n"
        }
        // One leg extension, once, on Pull: not part of the day.
        let weeks = week(1) + week(8, "Leg extensions-100-10/\n") + week(15)
        let doc = parseDoc(weeks)
        let now = local(2026, 12, 22, 12)
        XCTAssertEqual(upNext(doc, s, now, dayKey: "pull").prefix(3), ["Pull ups", "Rear Delt Rows", "Rows"])
        XCTAssertEqual(usualExercises(doc, s, now, dayKey: "pull"), ["Pull ups", "Rear Delt Rows", "Rows"])
        XCTAssertFalse(upNext(doc, s, now, dayKey: "pull", limit: 50).contains("Leg extensions"))
        // Push does not borrow it.
        XCTAssertFalse(upNext(doc, s, now, dayKey: "push", limit: 50).contains { $0.contains("Pull ups") })
        // During the workout: next after the pull ups, and at another place too.
        var text = startDay(weeks, "Pull", now)
        text = logSet(text, "Pull ups", SetInput(weight: nil, reps: 10), s, now)
        XCTAssertEqual(upNext(parseDoc(text), s, now).first, "Rear Delt Rows")
        XCTAssertEqual(usualExercises(doc, s, now, dayKey: "pull", place: .apartment), ["Pull ups", "Rear Delt Rows", "Rows"])
    }

    func testPrefillSetOneProgresses() {
        // Bench set 1 was 285x4 twice: target 4 met, so +5.
        let doc = parseDoc(startDay(log, "Push", now))
        XCTAssertEqual(prefill(doc, s, "Bench", today: [], now), SetInput(weight: .number(290), reps: 4))
        // Incline db: 100s x6 twice, pair kept.
        XCTAssertEqual(prefill(doc, s, "Incline db", today: [], now),
                       SetInput(weight: .number(105), pair: true, reps: 6))
    }

    func testPrefillKeepsThePyramidShapeFromToday() {
        let doc = parseDoc(startDay(log, "Push", now))
        // Last time 285 / 270 / 245: down 15, then down 25.
        let set2 = prefill(doc, s, "Bench", today: [SetInput(weight: .number(290), reps: 4)], now)
        XCTAssertEqual(set2, SetInput(weight: .number(275), reps: 5))
        let set3 = prefill(doc, s, "Bench", today: [SetInput(weight: .number(290), reps: 4), set2], now)
        XCTAssertEqual(set3, SetInput(weight: .number(250), reps: 8))
        // Past last session's count: repeat the last set.
        let set4 = prefill(doc, s, "Bench", today: [set2, set3, set3], now)
        XCTAssertEqual(set4, SetInput(weight: .number(250), reps: 8))
    }

    func testPrefillBodyweightAndNew() {
        let doc = parseDoc(startDay(log, "Pull", now))
        XCTAssertEqual(prefill(doc, s, "Pull ups", today: [], now), SetInput(weight: nil, reps: 10))
        XCTAssertEqual(prefill(doc, s, "Face pulls", today: [], now), SetInput(weight: nil, reps: 8))
    }

    func testLastTimeAndTargetSets() {
        let doc = parseDoc(startDay(log, "Push", now))
        XCTAssertEqual(lastTime(doc, s, "Bench", now)?.date, "11/30")
        XCTAssertEqual(targetSets(doc, s, "Bench", now), 3)
        XCTAssertEqual(targetSets(doc, s, "Db lat raises", now), 1)
        XCTAssertEqual(targetSets(doc, s, "Unknown", now), 3)
    }

    func testWeightStep() {
        let doc = parseDoc("1/1\nPush\nCable fly-30-8/37.5-8/45-8/\n\n1/3\nPush\nCable fly-52.5-8/\nBench-135-5/\n")
        XCTAssertEqual(weightStep(doc, s, "Cable fly"), 7.5)
        XCTAssertEqual(weightStep(doc, s, "Bench"), 5)
        let custom = Settings(aliases: s.aliases, exercises: ["bench": ExerciseSetting(increment: 10)])
        XCTAssertEqual(weightStep(doc, custom, "Bench"), 10)
    }

    func testNewBests() {
        var text = startDay(log, "Push", now)
        text = logSet(text, "Bench", SetInput(weight: .number(290), reps: 5), s, now)
        text = logSet(text, "Tricep pushdowns", SetInput(weight: .number(170), reps: 6), s, now)
        let bests = newBests(parseDoc(text), s, now)
        XCTAssertEqual(bests.map(\.name), ["Bench"])
    }

    func testSetLogText() {
        XCTAssertEqual(SetInput(weight: .number(132.5), reps: 5).logText, "132.5-5")
        XCTAssertEqual(SetInput(weight: .max, reps: 6).logText, "max-6")
        XCTAssertEqual(SetInput(weight: nil, reps: 12).logText, "12")
    }
}

// MARK: - Effort

/// Two full push days, then a light one, so the reference must skip the light day.
private let effortLog = """
11/20
Push
Bench-200-5/200-5/195-8/

11/23
Push
Bench-200-5/200-5/195-8/
Squat-95-3/

11/26
Push (light)
Bench-170-5/170-5/
Squat-135-3/
"""

final class WorkoutEffortTests: XCTestCase {
    private func today(_ effort: Effort = .full) -> Doc {
        parseDoc(startDay(effortLog, "Push", now, effort: effort))
    }

    func testTagRoundTripAndDayKeyUnaffected() {
        let text = startDay(log, "Push", now, effort: .light)
        XCTAssertTrue(text.hasSuffix("12/2/26\nPush (light)\n"), text)
        let doc = parseDoc(text)
        XCTAssertEqual(effortOf(todayEntry(doc, now)!), .light)
        XCTAssertEqual(todayEntry(doc, now)?.dayKey, "push")
        XCTAssertEqual(todayState(doc, s, now).day, "Push")
        XCTAssertEqual(startDay(log, "Push", now, effort: .full), startDay(log, "Push", now))
        XCTAssertTrue(startDay(log, "Push", now, effort: .maintain).hasSuffix("Push (maintain)\n"))
        // Rotation ignores the tag: a light Push still counts as Push.
        let rotated = parseDoc(log + "\n\n12/1\nPush (Light)\nBench-200-5/\n")
        XCTAssertEqual(effortOf(rotated.entries.last!), .light, "case-insensitive")
        XCTAssertEqual(rotated.entries.last?.dayKey, "push")
        XCTAssertEqual(dayChoices(rotated).first?.name, "Pull")
        XCTAssertEqual(effortOf(parseDoc(log).entries[0]), .full)
    }

    func testTagOnTheDateLine() {
        let doc = parseDoc("12/1 Push (maintain)\nBench-200-5/\n")
        XCTAssertEqual(effortOf(doc.entries[0]), .maintain)
        XCTAssertEqual(doc.entries[0].dayKey, "push")
    }

    func testSetEffortAddReplaceRemove() {
        let base = startDay(log, "Push", now)
        let light = setEffort(base, .light, now)
        XCTAssertTrue(light.hasSuffix("12/2/26\nPush (light)\n"), light)
        let maintain = setEffort(light, .maintain, now)
        XCTAssertTrue(maintain.hasSuffix("12/2/26\nPush (maintain)\n"), maintain)
        XCTAssertEqual(setEffort(maintain, .full, now), base)
        XCTAssertEqual(setEffort(base, .full, now), base)
        XCTAssertEqual(setEffort(log, .light, now), log, "no entry today")
        XCTAssertEqual(setEffort(log + "\n\n12/2\n", .light, now), log + "\n\n12/2\n", "no day to tag")
        // Day on the date line.
        let inline = log + "\n\n12/2 Pull\nRows-180-8/\n"
        XCTAssertTrue(setEffort(inline, .light, now).contains("12/2 Pull (light)\nRows"))
        // Earlier entries and sets are untouched.
        let withSets = logSet(light, "Bench", SetInput(weight: .number(200), reps: 5), s, now)
        XCTAssertTrue(setEffort(withSets, .full, now).hasSuffix("12/2/26\nPush\nBench-200-5/\n"))
    }

    func testSetDayKeepsTheTag() {
        let light = startDay(log, "Push", now, effort: .light)
        XCTAssertTrue(setDay(light, "Heavy push", now).hasSuffix("12/2/26\nHeavy push (light)\n"))
        let inline = log + "\n\n12/2 Pull (maintain)\n"
        XCTAssertTrue(setDay(inline, "Legs", now).hasSuffix("12/2 Legs (maintain)\n"))
    }

    func testReferenceSkipsLightSessions() {
        let doc = today()
        XCTAssertEqual(lastTime(doc, s, "Bench", now)?.date, "11/23")
        // Squat: the only full session had 95; the light one's 135 is ignored.
        XCTAssertEqual(prefill(doc, s, "Squat", today: [], now), SetInput(weight: .number(95), reps: 3))
        // Bench was 200x5 on both full days (target 5 met twice): progresses from the full session, not 170.
        XCTAssertEqual(prefill(doc, s, "Bench", today: [], now), SetInput(weight: .number(205), reps: 5))
    }

    func testOnlyLightSessionsFallBackToAll() {
        let doc = parseDoc("11/26\nPush (light)\nBench-170-5/\n\n12/2\nPush\n")
        XCTAssertEqual(prefill(doc, s, "Bench", today: [], now), SetInput(weight: .number(170), reps: 5))
    }

    func testMaintainPrefill() {
        let doc = today(.maintain)
        let first = prefill(doc, s, "Bench", today: [], now, effort: .maintain)
        XCTAssertEqual(first, SetInput(weight: .number(200), reps: 5), "no progression")
        let second = prefill(doc, s, "Bench", today: [first], now, effort: .maintain)
        XCTAssertEqual(second, SetInput(weight: .number(200), reps: 5))
        let third = prefill(doc, s, "Bench", today: [first, second], now, effort: .maintain)
        XCTAssertEqual(third, SetInput(weight: .number(195), reps: 8), "later sets move like the reference")
    }

    func testLightPrefillRoundsToTheStep() {
        let doc = today(.light)
        // 200 x 0.85 = 170, step 5. 195 x 0.85 = 165.75 -> 165.
        let first = prefill(doc, s, "Bench", today: [], now, effort: .light)
        XCTAssertEqual(first, SetInput(weight: .number(170), reps: 5))
        let second = prefill(doc, s, "Bench", today: [first], now, effort: .light)
        XCTAssertEqual(second, SetInput(weight: .number(170), reps: 5))
        let third = prefill(doc, s, "Bench", today: [first, second], now, effort: .light)
        XCTAssertEqual(third, SetInput(weight: .number(165), reps: 8))
        // Past the reference's count: repeat today's previous weight.
        let fourth = prefill(doc, s, "Bench", today: [first, second, third], now, effort: .light)
        XCTAssertEqual(fourth, SetInput(weight: .number(165), reps: 8))
    }

    func testLightKeepsPairBodyweightMaxAndFloorsAtOneStep() {
        let doc = parseDoc("""
        11/30
        Push
        Incline db-100s-6/
        Pull ups-10/
        Shrugs-max-6/
        Curls-5-10/

        12/2
        Push

        """)
        XCTAssertEqual(prefill(doc, s, "Incline db", today: [], now, effort: .light),
                       SetInput(weight: .number(85), pair: true, reps: 6))
        XCTAssertEqual(prefill(doc, s, "Pull ups", today: [], now, effort: .light), SetInput(weight: nil, reps: 10))
        XCTAssertEqual(prefill(doc, s, "Shrugs", today: [], now, effort: .light), SetInput(weight: .max, reps: 6))
        XCTAssertEqual(prefill(doc, s, "Curls", today: [], now, effort: .light),
                       SetInput(weight: .number(5), reps: 10), "never below one step")
        // Odd step: 7.5. 100 x 0.85 = 85 -> 12 steps = 90? 85 / 7.5 = 11.33 -> 11 steps = 82.5.
        let cable = parseDoc("1/1\nPush\nCable-30-8/37.5-8/45-8/\n\n1/3\nPush\nCable-100-8/\n\n1/5\nPush\n")
        XCTAssertEqual(prefill(cable, s, "Cable", today: [], local(2026, 1, 5, 18), effort: .light),
                       SetInput(weight: .number(82.5), reps: 8))
    }

    func testMissedRepsStepsTheWeightDown() {
        let doc = parseDoc(startDay(log, "Push", now))
        // Reference set 1 was 4 reps; 2 short is 2 reps. Set 2 would be 275 (290 - 15); one step down is 270.
        let short = SetInput(weight: .number(290), reps: 2)
        XCTAssertEqual(prefill(doc, s, "Bench", today: [short], now), SetInput(weight: .number(270), reps: 5))
        // One short is fine.
        let close = SetInput(weight: .number(290), reps: 3)
        XCTAssertEqual(prefill(doc, s, "Bench", today: [close], now), SetInput(weight: .number(275), reps: 5))
        // Applies on light days too: 270 x 0.85 = 229.5 -> 230, then one step down.
        XCTAssertEqual(prefill(doc, s, "Bench", today: [short], now, effort: .light),
                       SetInput(weight: .number(225), reps: 5))
    }

    func testTargetSetsPerEffort() {
        let doc = parseDoc(startDay(log, "Push", now))
        XCTAssertEqual(targetSets(doc, s, "Bench", now), 3)
        XCTAssertEqual(targetSets(doc, s, "Bench", now, effort: .maintain), 2)
        XCTAssertEqual(targetSets(doc, s, "Bench", now, effort: .light), 2)
        XCTAssertEqual(targetSets(doc, s, "Db lat raises", now, effort: .light), 1, "never below one")
        XCTAssertEqual(targetSets(doc, s, "Unknown", now, effort: .light), 2)
    }

    func testMissedBadly() {
        let sug = SetInput(weight: .number(200), reps: 8)
        XCTAssertTrue(missedBadly(suggested: sug, logged: SetInput(weight: .number(200), reps: 5)))
        XCTAssertTrue(missedBadly(suggested: sug, logged: SetInput(weight: .number(205), reps: 4)))
        XCTAssertFalse(missedBadly(suggested: sug, logged: SetInput(weight: .number(200), reps: 6)))
        XCTAssertFalse(missedBadly(suggested: sug, logged: SetInput(weight: .number(180), reps: 3)),
                       "lowering the weight is already a response")
        XCTAssertTrue(missedBadly(suggested: SetInput(weight: .number(100), reps: 4),
                                  logged: SetInput(weight: .number(100), reps: 2)), "half the reps")
        XCTAssertFalse(missedBadly(suggested: SetInput(weight: .number(100), reps: 4),
                                   logged: SetInput(weight: .number(100), reps: 3)))
        XCTAssertTrue(missedBadly(suggested: SetInput(weight: nil, reps: 12), logged: SetInput(weight: nil, reps: 8)))
        XCTAssertFalse(missedBadly(suggested: SetInput(weight: nil, reps: 12), logged: SetInput(weight: nil, reps: 10)))
        XCTAssertFalse(missedBadly(suggested: sug, logged: SetInput(weight: nil, reps: 1)))
    }

    func testDaysOffAndStartingEffort() {
        let doc = parseDoc(log) // last entry 11/30
        XCTAssertEqual(daysOff(doc, now), 2)
        XCTAssertEqual(startingEffort(doc, remembered: .maintain, now).effort, .maintain)
        XCTAssertNil(startingEffort(doc, remembered: .maintain, now).reason)

        let away = local(2026, 12, 14, 9)
        XCTAssertEqual(daysOff(doc, away), 14)
        let back = startingEffort(doc, remembered: .full, away)
        XCTAssertEqual(back.effort, .light)
        XCTAssertEqual(back.reason, "14 days off. Easing back in.")
        XCTAssertEqual(startingEffort(doc, remembered: .full, local(2026, 12, 13, 9)).effort, .full)

        // The log has no years: 12/20 seen from January is last year's.
        let yearEnd = parseDoc("12/20\nPush\nBench-200-5/\n")
        XCTAssertEqual(daysOff(yearEnd, local(2027, 1, 3, 18)), 14)
        XCTAssertEqual(startingEffort(yearEnd, remembered: .full, local(2027, 1, 3, 18)).effort, .light)

        // Today's own entry is not the break.
        let started = parseDoc(startDay(log, "Push", now))
        XCTAssertEqual(daysOff(started, now), 2)
        XCTAssertNil(daysOff(parseDoc(""), now))
        XCTAssertNil(daysOff(parseDoc("12/2\nPush\n"), now))
    }
}

// MARK: - Day tags and the apartment gym

/// Gym Bench at 285, apartment Bench at 185 (and a light apartment day), then a gym day last.
private let aptLog = """
11/20
Push
Bench-285-5/285-5/

11/23
Push (apartment)
Bench-185-8/185-8/
Incline db-60s-8/60s-8/

11/26
Push (light, apartment)
Bench-160-8/
Cable fly-30-12/

11/28
Push
Bench-285-5/
Overhead press-115-5/
"""

final class WorkoutTagTests: XCTestCase {
    func testTagsOfReadsEveryGroupAndWord() {
        func tags(_ day: String) -> DayTags { tagsOf(parseDoc("12/1\n\(day)\nBench-200-5/\n").entries[0]) }
        XCTAssertEqual(tags("Push"), DayTags())
        XCTAssertEqual(tags("Push (light)"), DayTags(effort: .light))
        XCTAssertEqual(tags("Push (Maintain)"), DayTags(effort: .maintain))
        XCTAssertEqual(tags("Push (apartment)"), DayTags(apartment: true))
        XCTAssertEqual(tags("Push (apt)"), DayTags(apartment: true))
        XCTAssertEqual(tags("Push (light, apartment)"), DayTags(effort: .light, apartment: true))
        XCTAssertEqual(tags("Push (light apt)"), DayTags(effort: .light, apartment: true))
        XCTAssertEqual(tags("Push (maintain) (apt)"), DayTags(effort: .maintain, apartment: true))
        XCTAssertEqual(tags("Push (at 11 pm)"), DayTags(), "other parentheticals are not tags")
        XCTAssertEqual(tags("Push (light, felt great)"), DayTags(), "a mixed group is the user's own note")
        XCTAssertEqual(tagsOf(parseDoc("12/1 Pull (apt)\nRows-180-8/\n").entries[0]), DayTags(apartment: true))
        XCTAssertEqual(tagsOf(parseDoc("12/1\nBench-200-5/\n").entries[0]), DayTags())
        XCTAssertEqual(parseDoc("12/1\nPush (light, apartment)\n").entries[0].dayKey, "push")
    }

    func testStartDayWritesOneGroup() {
        XCTAssertTrue(startDay(log, "Push", now, place: .apartment).hasSuffix("12/2/26\nPush (apartment)\n"))
        XCTAssertTrue(startDay(log, "Push", now, effort: .light, place: .apartment).hasSuffix("12/2/26\nPush (light, apartment)\n"))
        XCTAssertTrue(startDay(log, "Push", now, effort: .maintain).hasSuffix("12/2/26\nPush (maintain)\n"))
        XCTAssertEqual(startDay(log, "Push", now), startDay(log, "Push", now, effort: .full, place: .gym))
    }

    func testSetTagsAddReplaceRemoveAndKeepOtherNotes() {
        let base = startDay(log, "Push", now)
        let both = setTags(base, DayTags(effort: .light, apartment: true), now)
        XCTAssertTrue(both.hasSuffix("12/2/26\nPush (light, apartment)\n"), both)
        let apt = setTags(both, DayTags(apartment: true), now)
        XCTAssertTrue(apt.hasSuffix("12/2/26\nPush (apartment)\n"), apt)
        XCTAssertEqual(setTags(apt, DayTags(), now), base)
        XCTAssertEqual(setTags(base, DayTags(), now), base)
        XCTAssertEqual(setTags(log, DayTags(apartment: true), now), log, "no entry today")

        let noted = log + "\n\n12/2\nPush (at 11 pm) (light)\n"
        XCTAssertTrue(setTags(noted, DayTags(apartment: true), now).hasSuffix("12/2\nPush (at 11 pm) (apartment)\n"))
        let inline = log + "\n\n12/2 Pull (light, apt)\nRows-180-8/\n"
        XCTAssertTrue(setTags(inline, DayTags(effort: .maintain), now).contains("12/2 Pull (maintain)\nRows"))
    }

    func testSetEffortKeepsApartmentAndSetDayKeepsBothTags() {
        let both = startDay(log, "Push", now, effort: .light, place: .apartment)
        XCTAssertTrue(setEffort(both, .maintain, now).hasSuffix("Push (maintain, apartment)\n"))
        XCTAssertTrue(setEffort(both, .full, now).hasSuffix("Push (apartment)\n"))
        let apt = startDay(log, "Push", now, place: .apartment)
        XCTAssertTrue(setEffort(apt, .light, now).hasSuffix("Push (light, apartment)\n"))
        XCTAssertTrue(setDay(both, "Legs", now).hasSuffix("12/2/26\nLegs (light, apartment)\n"))
    }

    func testApartmentReferencesStayApart() {
        let doc = parseDoc(aptLog)
        XCTAssertEqual(lastTime(doc, s, "Bench", now)?.date, "11/28", "gym: the latest full gym session")
        XCTAssertEqual(lastTime(doc, s, "Bench", now, place: .apartment)?.date, "11/23", "apartment: full apartment")
        XCTAssertEqual(lastTime(doc, s, "Bench", now, place: .apartment)?.sets.first?.weight, .number(185))
        XCTAssertEqual(lastTime(doc, s, "Cable fly", now, place: .apartment)?.date, "11/26", "any-effort apartment")
        XCTAssertEqual(lastTime(doc, s, "Incline db", now)?.date, "11/23", "gym falls back to full sessions anywhere")
        XCTAssertEqual(lastTime(doc, s, "Overhead press", now, place: .apartment)?.date, "11/28", "gym fallback")
        XCTAssertEqual(targetSets(doc, s, "Bench", now), 1)
        XCTAssertEqual(targetSets(doc, s, "Bench", now, place: .apartment), 2)

        let apt = prefill(doc, s, "Bench", today: [], now, place: .apartment)
        let gym = prefill(doc, s, "Bench", today: [], now)
        guard case let .number(a)? = apt.weight, case let .number(g)? = gym.weight else { return XCTFail() }
        XCTAssertLessThan(a, 200)
        XCTAssertGreaterThanOrEqual(g, 285)
    }

    func testUpNextApartmentOrderAndUnavailable() {
        let aptDay = startDay(aptLog + "\n\n", "Push", now, place: .apartment)
        let doc = parseDoc(aptDay)
        XCTAssertEqual(upNext(doc, s, now, place: .apartment), ["Bench", "Cable fly", "Incline db", "Overhead press"])
        XCTAssertEqual(upNext(doc, s, now), ["Bench", "Overhead press", "Cable fly", "Incline db"])
        XCTAssertEqual(upNext(doc, s, now, place: .apartment, unavailable: ["cable fly", "overhead press"]),
                       ["Bench", "Incline db"])
        XCTAssertEqual(upNext(doc, s, now, unavailable: ["cable fly"]), upNext(doc, s, now),
                       "ignored at the gym")
    }

    func testApartmentExercises() {
        XCTAssertEqual(apartmentExercises(parseDoc(aptLog), s), ["Bench", "Cable fly", "Incline db"])
        XCTAssertEqual(apartmentExercises(parseDoc(log), s), [])
    }
}

// MARK: - Splits

final class WorkoutSplitTests: XCTestCase {
    private let ulab = SplitPreset.upperLowerAB.days

    private func names(_ text: String, _ split: [String]? = nil, limit: Int = 6) -> [String] {
        dayChoices(parseDoc(text), split: split, limit: limit).map(\.name)
    }

    func testPresets() {
        XCTAssertEqual(SplitPreset.pushPullLegs.days, ["Push", "Pull", "Legs"])
        XCTAssertEqual(ulab, ["Lower A", "Upper A", "Lower B", "Upper B"])
        XCTAssertEqual(SplitPreset.upperLower.days, ["Upper", "Lower"])
        XCTAssertEqual(SplitPreset.fullBody.days, ["Full body"])
        XCTAssertEqual(SplitPreset.auto.days, [])
        XCTAssertEqual(SplitPreset.custom.days, [])
        XCTAssertEqual(SplitPreset.upperLowerAB.title, "Upper / Lower A/B")
        XCTAssertEqual(SplitPreset.auto.title, "Learn from my log")
        XCTAssertEqual(SplitPreset.allCases.count, 7)
    }

    func testNilOrEmptySplitIsTheLearnedBehaviour() {
        let doc = parseDoc(log)
        XCTAssertEqual(dayChoices(doc, split: nil), dayChoices(doc))
        XCTAssertEqual(dayChoices(doc, split: []), dayChoices(doc))
    }

    func testStrictCyclingAndWrapAround() {
        var text = "11/16\nLower A\nSquat-225-5/\n"
        XCTAssertEqual(names(text, ulab), ["Upper A", "Lower B", "Upper B", "Lower A"])
        text += "\n11/18\nUpper A\nBench-135-5/\n"
        XCTAssertEqual(names(text, ulab).first, "Lower B")
        text += "\n11/20\nLower B\nSquat-215-5/\n"
        XCTAssertEqual(names(text, ulab).first, "Upper B")
        text += "\n11/22\nUpper B\nBench-130-5/\n"
        XCTAssertEqual(names(text, ulab), ["Lower A", "Upper A", "Lower B", "Upper B"], "wraps to the start")
    }

    func testSkippingADayMovesOn() {
        let text = "11/16\nLower A\nSquat-225-5/\n\n11/18\nUpper A\nBench-135-5/\n\n11/20\nLower B\nSquat-215-5/\n"
        XCTAssertEqual(names(text, ulab).first, "Upper B")
        let skipped = "11/16\nLower A\nSquat-225-5/\n\n11/20\nLower B\nSquat-215-5/\n"
        XCTAssertEqual(names(skipped, ulab).first, "Upper B", "Upper A was skipped, the cycle follows what was done")
    }

    func testTaggedEntriesCountAndLastCountsComeFromTheLatestEntry() {
        let text = "11/16\nLower A\nSquat-225-5/\n\n11/18\nUpper A (light)\nBench-135-5/\nRows-120-8/\n"
        let choices = dayChoices(parseDoc(text), split: ulab)
        XCTAssertEqual(choices.map(\.name), ["Lower B", "Upper B", "Lower A", "Upper A"])
        XCTAssertEqual(choices[0].last, nil)
        XCTAssertEqual(choices[0].exerciseCount, 0)
        XCTAssertEqual(choices[2].last, "11/16")
        XCTAssertEqual(choices[3].last, "11/18")
        XCTAssertEqual(choices[3].exerciseCount, 2)
        XCTAssertEqual(choices[3].key, "upper a")
    }

    func testCaseInsensitiveAndOtherDaysFollowByRecency() {
        let text = "11/10\nYoga\nPlank-60s/\n\n11/12\nCardio\nRow-20/\n\n11/16\nlower a\nSquat-225-5/\n"
        XCTAssertEqual(names(text, ulab), ["Upper A", "Lower B", "Upper B", "Lower A", "Cardio", "Yoga"])
        XCTAssertEqual(names(text, ulab, limit: 5), ["Upper A", "Lower B", "Upper B", "Lower A", "Cardio"])
        XCTAssertEqual(dayChoices(parseDoc(text), split: ulab)[3].name, "Lower A", "the split's spelling")
    }

    func testEmptyLogReturnsTheSplitInOrder() {
        XCTAssertEqual(names("", ulab), ulab)
        XCTAssertEqual(names("", ["Push", "Pull", "Legs"]), ["Push", "Pull", "Legs"])
    }
}

// MARK: - BJJ days

final class WorkoutBJJTests: XCTestCase {
    // 12/2/2026 is a Wednesday: weekday 4.
    private let doc = parseDoc(log)

    func testNoBJJLeavesItAlone() {
        let r = startingEffort(doc, remembered: .full, now)
        XCTAssertEqual(r.effort, .full)
        XCTAssertNil(r.reason)
        XCTAssertEqual(startingEffort(doc, remembered: .full, now, bjjDays: [2, 6]).effort, .full, "not today")
    }

    func testBJJDayLightensToTheLighterOfTheTwo() {
        var r = startingEffort(doc, remembered: .full, now, bjjDays: [4], sportName: "BJJ")
        XCTAssertEqual(r.effort, .maintain)
        XCTAssertEqual(r.reason, "BJJ today. Maintaining.")
        r = startingEffort(doc, remembered: .light, now, bjjDays: [4], sportName: "BJJ")
        XCTAssertEqual(r.effort, .light, "already lighter than maintain")
        XCTAssertEqual(r.reason, "BJJ today. Keeping it light.")
        r = startingEffort(doc, remembered: .maintain, now, bjjDays: [4, 5], bjjEffort: .light, sportName: "BJJ")
        XCTAssertEqual(r.effort, .light)
        XCTAssertEqual(r.reason, "BJJ today. Keeping it light.")
        r = startingEffort(doc, remembered: .full, now, bjjDays: [4], bjjEffort: .light, sportName: "BJJ")
        XCTAssertEqual(r.effort, .light)
        r = startingEffort(doc, remembered: .full, now, bjjDays: [4], bjjEffort: .full)
        XCTAssertEqual(r.effort, .full)
        XCTAssertNil(r.reason)
    }

    func testSportNameIsTheUsersOwn() {
        XCTAssertEqual(startingEffort(doc, remembered: .full, now, bjjDays: [4], sportName: "Soccer").reason,
                       "Soccer today. Maintaining.")
        XCTAssertEqual(startingEffort(doc, remembered: .full, now, bjjDays: [4], bjjEffort: .light, sportName: "  ").reason,
                       "Training today. Keeping it light.")
        XCTAssertEqual(startingEffort(doc, remembered: .full, now, bjjDays: [4]).reason, "Training today. Maintaining.")
    }

    func testLongBreakWinsOverBJJ() {
        let old = parseDoc("11/10\nPush\nBench-200-5/\n")
        let r = startingEffort(old, remembered: .full, now, bjjDays: [4], sportName: "BJJ")
        XCTAssertEqual(r.effort, .light)
        XCTAssertEqual(r.reason, "22 days off. Easing back in.")
    }
}


final class WorkoutNoteTests: XCTestCase {
    private func started() -> String {
        logSet(startDay(log, "Push", now), "Bench", SetInput(weight: .number(290), reps: 4), s, now)
    }

    func testRoundTripReplaceRemove() {
        let t = started()
        XCTAssertNil(workoutNote(parseDoc(t), now))
        let a = setWorkoutNote(t, "Felt strong\nsecond line", now)
        XCTAssertEqual(workoutNote(parseDoc(a), now), "Felt strong second line")
        let b = setWorkoutNote(a, "Tired", now)
        XCTAssertEqual(workoutNote(parseDoc(b), now), "Tired")
        XCTAssertEqual(b.components(separatedBy: "Note:").count, 2)
        let c = setWorkoutNote(b, "", now)
        XCTAssertNil(workoutNote(parseDoc(c), now))
        XCTAssertEqual(c, t)
    }

    func testTrickyNoteStaysANoteAndEntryIsUnaffected() {
        let t = started()
        let a = setWorkoutNote(t, "rows - 3x8 felt good 8/12", now)
        let doc = parseDoc(a)
        let entry = todayEntry(doc, now)!
        XCTAssertEqual(entry.dayRaw, "Push")
        XCTAssertEqual(todayState(doc, s, now).exercises.map(\.name), ["Bench"])
        XCTAssertEqual(entry.lines.filter { $0.kind == .note }.count, 1)
        XCTAssertNotNil(workoutNote(doc, now))
        XCTAssertEqual(doc.entries.count, parseDoc(t).entries.count)
    }

    func testLoggingAfterANoteStillWorks() {
        let a = setWorkoutNote(started(), "Good day", now)
        let b = logSet(a, "Bench", SetInput(weight: .number(270), reps: 5), s, now)
        XCTAssertEqual(todayState(parseDoc(b), s, now).exercises[0].sets.count, 2)
        XCTAssertEqual(workoutNote(parseDoc(b), now), "Good day")
    }

    func testNoEntryTodayChangesNothing() {
        XCTAssertEqual(setWorkoutNote(log, "hi", now), log)
    }
}

// MARK: - kg

final class KgStepTests: XCTestCase {
    func testDefaultStepByUnits() {
        let doc = parseDoc(log)
        XCTAssertEqual(weightStep(doc, s, "Bench"), 5)
        XCTAssertEqual(weightStep(doc, s, "Bench", units: "lb"), 5)
        XCTAssertEqual(weightStep(doc, s, "Bench", units: "kg"), 2.5)
        XCTAssertEqual(defaultIncrement(units: "kg"), 2.5)
        XCTAssertEqual(defaultIncrement(units: "lb"), 5)
    }

    func testTheUsualJumpInTheHistoryStillWins() {
        let doc = parseDoc("1/1\nPush\nCable fly-30-8/37.5-8/45-8/\n\n1/3\nPush\nCable fly-52.5-8/\nBench-135-5/\n")
        XCTAssertEqual(weightStep(doc, s, "Cable fly", units: "kg"), 7.5)
    }

    func testExplicitSettingsWin() {
        let doc = parseDoc(log)
        let global = setGlobal(s, .increment, 10, units: "kg")
        XCTAssertEqual(weightStep(doc, global, "Bench", units: "kg"), 10)
        XCTAssertEqual(weightStep(doc, global, "Bench", units: "lb"), 10)
        let own = setExerciseRule(s, "bench", .increment, 4, units: "kg")
        XCTAssertEqual(weightStep(doc, own, "Bench", units: "kg"), 4)
        // 5 is not the kg default, so it is kept as a setting; 2.5 is, so it is not stored.
        XCTAssertEqual(setGlobal(s, .increment, 5, units: "kg").defaults?.increment, 5)
        XCTAssertEqual(weightStep(doc, setGlobal(s, .increment, 5, units: "kg"), "Bench", units: "kg"), 5)
        XCTAssertNil(setGlobal(s, .increment, 2.5, units: "kg").defaults)
        XCTAssertNil(setGlobal(s, .increment, 5).defaults)
    }

    func testRules() {
        XCTAssertEqual(globalRule(s, units: "kg"), Rule(target: 4, increment: 2.5))
        XCTAssertEqual(globalRule(s), Rule(target: 4, increment: 5))
        XCTAssertEqual(exerciseRule(s, "bench", units: "kg"), ExerciseRule(target: 4, increment: 2.5, custom: false))
    }

    func testProgressionAddsTheUnitsStep() {
        let doc = parseDoc("11/20\nPush\nBench-100-5/\n\n11/24\nPush\nBench-100-5/\n")
        XCTAssertEqual(prefill(doc, s, "Bench", today: [], now), SetInput(weight: .number(105), reps: 5))
        XCTAssertEqual(prefill(doc, s, "Bench", today: [], now, units: "lb"), SetInput(weight: .number(105), reps: 5))
        XCTAssertEqual(prefill(doc, s, "Bench", today: [], now, units: "kg"), SetInput(weight: .number(102.5), reps: 5))
        let explicit = setGlobal(s, .increment, 5, units: "kg")
        XCTAssertEqual(prefill(doc, explicit, "Bench", today: [], now, units: "kg"), SetInput(weight: .number(105), reps: 5))
    }
}

// MARK: - Years in new entries

final class EntryYearTests: XCTestCase {
    func testStartDayWritesTheYear() {
        XCTAssertEqual(startDay("", "Push", now), "12/2/26\nPush\n")
        XCTAssertEqual(startDay("", "Push", local(2009, 3, 4, 18)), "3/4/09\nPush\n")
        XCTAssertTrue(startDay(log, "Pull", now).hasSuffix("Db lat raises-35-10/\n\n12/2/26\nPull\n"))
    }

    func testTheParserReadsTheYear() {
        let doc = parseDoc("12/2\nPush\n\n12/3/26\nPush\n\n12/4/2027\nPush\n")
        XCTAssertEqual(doc.entries.map(\.year), [nil, 2026, 2027])
    }

    func testTodayNeedsTheSameYearWhenWritten() {
        let lastYear = "12/2/25\nPush\nBench-200-5/\n"
        XCTAssertNil(todayEntry(parseDoc(lastYear), now))
        XCTAssertNotNil(todayEntry(parseDoc("12/2/26\nPush\n"), now))
        XCTAssertNotNil(todayEntry(parseDoc("12/2/2026\nPush\n"), now))
        XCTAssertNotNil(todayEntry(parseDoc("12/2\nPush\n"), now), "an entry without a year still matches")
        // A new day is started after last year's entry of the same date.
        let started = startDay(lastYear, "Pull", now)
        XCTAssertEqual(started, lastYear + "\n12/2/26\nPull\n")
        XCTAssertEqual(todayEntry(parseDoc(started), now)?.dayRaw, "Pull")
        // Before 4 am yesterday's entry is still today's.
        let early = local(2026, 12, 3, 2)
        XCTAssertNotNil(todayEntry(parseDoc("12/2/26\nPush\n"), early))
        XCTAssertNil(todayEntry(parseDoc("12/2/25\nPush\n"), early))
    }

    /// Finished last night: the new day starts at midnight. Still underway: it goes on until 4 am.
    func testAFinishedWorkoutEndsAtMidnight() {
        let text = "12/2/26\nLegs\nSquats-275-5/\n"
        let early = local(2026, 12, 3, 0)
        var doc = parseDoc(text)
        XCTAssertTrue(todayState(doc, s, early).started)
        doc.finished = "12/2"
        XCTAssertFalse(todayState(doc, s, early).started)
        XCTAssertTrue(todayState(doc, s, local(2026, 12, 2, 23)).started, "the rest of its own day it is today's")
        doc.finished = "12/1"
        XCTAssertTrue(todayState(doc, s, early).started, "an older finish says nothing about this one")

        XCTAssertEqual(startDay(text, "Push", early), text)
        XCTAssertEqual(startDay(text, "Push", early, finished: "12/2"), text + "\n12/3/26\nPush\n")
        let bout = CardioEntry(activity: .walk, place: .indoor, minutes: 20)
        XCTAssertTrue(logCardio(text, bout, early, finished: "12/2").contains("\n\n12/3/26\nCardio\n{cardio}"))
        XCTAssertFalse(logCardio(text, bout, early).contains("12/3/26"))
        let core = CardioEntry(activity: .solidCore, place: .indoor, minutes: 50)
        XCTAssertTrue(logClass(text, core, day: "Solid Core", early, finished: "12/2").contains("\n\n12/3/26\nSolid Core\n"))
    }

    func testEditsKeepWorkingOnADatedEntry() {
        var text = startDay(log, "Push", now)
        text = logSet(text, "Bench", SetInput(weight: .number(290), reps: 4), s, now)
        text = setEffort(text, .light, now)
        XCTAssertTrue(text.hasSuffix("12/2/26\nPush (light)\nBench-290-4/\n"), text)
        XCTAssertEqual(undoSet(text, "Bench", s, now), startDay(log, "Push", now, effort: .light))
        let noted = setWorkoutNote(text, "Felt good", now)
        XCTAssertEqual(workoutNote(parseDoc(noted), now), "Felt good")
        let inline = log + "\n\n12/2/26 Pull\nRows-180-8/\n"
        XCTAssertTrue(setDay(inline, "Legs", now).contains("12/2/26 Legs\nRows"))
        XCTAssertEqual(todayState(parseDoc(text), s, now).setCount, 1)
    }

    func testDaysOffUsesTheWrittenYear() {
        XCTAssertEqual(daysOff(parseDoc("11/20/26\nPush\n"), now), 12)
        XCTAssertEqual(daysOff(parseDoc("12/2/25\nPush\n"), now), 365)
    }

    func testMixedLogDatesEveryEntry() {
        // Old entries have no year; new ones do. The last gap is longer than six months, and the log crosses
        // two year boundaries.
        let text = """
        11/20
        Push
        Bench-200-5/

        12/28
        Pull
        Rows-100-8/

        1/5
        Legs
        Squat-200-5/

        9/14/26
        Push
        Bench-205-5/

        12/2/26
        Pull
        Rows-105-8/

        3/1/27
        Legs
        Squat-205-5/
        """
        let doc = parseDoc(text)
        let dates = entryDates(doc, local(2027, 3, 2), calendar: Calendar.current)
        XCTAssertEqual(dates, [local(2025, 11, 20), local(2025, 12, 28), local(2026, 1, 5), local(2026, 9, 14),
                               local(2026, 12, 2), local(2027, 3, 1)])
        XCTAssertEqual(summarize(text, local(2027, 3, 2), calendar: Calendar.current).first, local(2025, 11, 20))
    }

    func testAYearlessEntryBeforeADatedOneIsOnOrBeforeIt() {
        // 12/20 is last year's, though it would be this year's from December.
        XCTAssertEqual(entryDates(parseDoc("12/20\nPush\n\n3/1/27\nPull\n"), local(2027, 3, 2)),
                       [local(2026, 12, 20), local(2027, 3, 1)])
        // 5/1 is later in the year than 3/1/26, so it is the year before.
        XCTAssertEqual(entryDates(parseDoc("5/1\nPush\n\n3/1/26\nPull\n"), local(2026, 3, 2)),
                       [local(2025, 5, 1), local(2026, 3, 1)])
        // Same day or earlier in the year: the same year.
        XCTAssertEqual(entryDates(parseDoc("3/1\nPush\n\n3/1/26\nPull\n"), local(2026, 3, 2)),
                       [local(2026, 3, 1), local(2026, 3, 1)])
    }

    func testAllYearlessLogsDateAsBefore() {
        let doc = parseDoc("12/28\nPush\n\n1/2\nPull\n")
        XCTAssertEqual(entryDates(doc, local(2026, 1, 15)), [local(2025, 12, 28), local(2026, 1, 2)])
        // The newest entry is in the future this year: last year's.
        XCTAssertEqual(entryDates(parseDoc("12/20\nPush\n"), local(2026, 1, 3)), [local(2025, 12, 20)])
    }

    func testAWrittenYearIsUsedWhateverNowIs() {
        XCTAssertEqual(entryDates(parseDoc("6/1/24\nPush\n"), now), [local(2024, 6, 1)])
        XCTAssertEqual(entryDates(parseDoc("6/1/2024\nPush\n"), now), [local(2024, 6, 1)])
    }
}

final class TypicalSessionSizeTests: XCTestCase {
    // The test log's Push days have 3 and 4 exercises; Pull has 2.
    func testSizeIsMiddleOfRecentSessionsWithAFloorOfThree() {
        let doc = parseDoc(log)
        XCTAssertEqual(typicalSessionSize(doc, now, dayKey: "push"), 4)
        XCTAssertEqual(typicalSessionSize(doc, now, dayKey: "pull"), 3)
        XCTAssertEqual(typicalSessionSize(doc, now, dayKey: "never done"), 4)
    }

    func testLimitStopsHomeFromListingEveryExerciseEverDone() {
        // Push once had many one-off exercises; the plan stays the size of a normal session.
        var text = "11/1\nPush\n"
        for name in ["Cable fly", "Overhead press", "Dips", "Pec deck", "Machine press", "Skull crushers",
                     "Lateral raise", "Front raise", "Pushups", "Close grip bench", "Landmine press", "Svend press"] {
            text += "\(name)-50-8/\n"
        }
        text += "\n" + log
        let doc = parseDoc(text)
        let size = typicalSessionSize(doc, now, dayKey: "push")
        XCTAssertEqual(size, 4)
        let plan = usualExercises(doc, s, now, dayKey: "push")
        XCTAssertEqual(plan, ["Bench", "Incline db", "Tricep pushdowns", "Db lat raises"])
        XCTAssertGreaterThan(upNext(doc, s, now, dayKey: "push", limit: 50).count, size)
    }
}

extension TypicalSessionSizeTests {
    /// The last session was unusually long: the plan keeps what is done most often, not just the first few.
    func testUsualKeepsTheMostOftenDoneWhenLastSessionWasLong() {
        let text = log + """


        12/1
        Push
        Bench-285-4/
        Incline db-100s-6/
        Tricep pushdowns-175-6/
        Db lat raises-35-10/
        Sit ups-0-20/
        Cable fly-40-12/
        """
        let doc = parseDoc(text)
        XCTAssertEqual(usualExercises(doc, s, now, dayKey: "push").count, 4)
        XCTAssertFalse(usualExercises(doc, s, now, dayKey: "push").contains("Cable fly"))
    }
}
