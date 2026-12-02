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
        XCTAssertTrue(text.hasSuffix("Db lat raises-35-10/\n\n12/2\nPull\n"))
        XCTAssertEqual(startDay(text, "Legs", now), text, "a second start does nothing")

        text = logSet(text, "Rows", SetInput(weight: .number(185), reps: 8), s, now)
        text = logSet(text, "Rows", SetInput(weight: .number(185), reps: 7), s, now)
        text = logSet(text, "Pull ups", SetInput(weight: nil, reps: 11), s, now)
        text = logSet(text, "Curls", SetInput(weight: .number(30), pair: true, reps: 12), s, now)
        XCTAssertTrue(text.hasSuffix("12/2\nPull\nRows-185-8/185-7/\nPull ups-11/\nCurls-30s-12/\n"), text)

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
        XCTAssertEqual(startDay("", "Push", now), "12/2\nPush\n")
        let text = logSet(startDay("", "Push", now), "Bench", SetInput(weight: .number(135), reps: 5), s, now)
        XCTAssertEqual(text, "12/2\nPush\nBench-135-5/\n")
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
        XCTAssertTrue(setDay(text, "Heavy push", now).hasSuffix("12/2\nHeavy push\n"))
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
