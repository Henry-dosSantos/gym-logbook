import XCTest
@testable import DossierCore

final class SessionChangesTests: XCTestCase {
    private func start(_ key: String, in saved: [String], begun: Set<String> = [], fixed: Set<String> = [],
                       dragged: Set<String> = [], groups: [[String]] = []) -> [String] {
        SessionOrder(saved: saved, available: saved.sorted(), previous: [], done: [], starting: [key],
                     begun: begun.union([key]), fixed: fixed, dragged: dragged, groups: groups).keys
    }

    /// Three skipped, then a set of the fifth: it comes right after the first, and the skipped ones wait below.
    func testStartingAfterSkippingMovesUp() {
        let one = start("e", in: ["a", "b", "c", "d", "e", "f"], begun: ["a"])
        XCTAssertEqual(one, ["a", "e", "b", "c", "d", "f"])
        let two = start("d", in: one, begun: ["a", "e"])
        XCTAssertEqual(two, ["a", "e", "d", "b", "c", "f"])
        // The one that is next anyway stays, and so does the very first.
        XCTAssertEqual(start("b", in: two, begun: ["a", "e", "d"]), two)
        XCTAssertEqual(start("a", in: ["a", "b"]), ["a", "b"])
        XCTAssertEqual(start("c", in: ["a", "b", "c"]), ["c", "a", "b"])
    }

    func testStartingAroundDraggedExercises() {
        // D was dragged to the top and has a set logged: B goes around it, never above it.
        XCTAssertEqual(start("b", in: ["d", "a", "b", "c"], begun: ["d"], fixed: ["d"], dragged: ["d"]), ["d", "b", "a", "c"])
        // D was dragged with nothing logged: B goes above it.
        XCTAssertEqual(start("b", in: ["d", "a", "b", "c"], dragged: ["d"]), ["b", "d", "a", "c"])
        // Dragged, then started past a skipped one: up. Dragged above one that is done: it stays there.
        XCTAssertEqual(start("d", in: ["a", "b", "d", "c"], begun: ["a"], dragged: ["d"]), ["a", "d", "b", "c"])
        XCTAssertEqual(start("d", in: ["d", "a", "b", "c"], begun: ["a"], dragged: ["d"]), ["d", "a", "b", "c"])
    }

    func testSupersetStartsAsOne() {
        let pair = [["d", "e"]]
        let up = start("e", in: ["a", "b", "c", "d", "e"], begun: ["a"], groups: pair)
        XCTAssertEqual(up, ["a", "d", "e", "b", "c"])
        XCTAssertEqual(start("d", in: up, begun: ["a", "e"], groups: pair), up)
        XCTAssertEqual(start("c", in: up, begun: ["a", "d"], groups: pair), ["a", "d", "e", "c", "b"])
    }

    func testCompletionMovesNothing() {
        let plan = ["rdl", "press", "curl"]
        func order(_ saved: [String], _ previous: [String], _ done: Set<String>) -> SessionOrder {
            SessionOrder(saved: saved, available: plan, previous: previous, done: done)
        }
        let result = order(plan, ["rdl"], ["rdl", "curl"])
        XCTAssertEqual(result.keys, plan)
        XCTAssertEqual(result.completed, ["rdl", "curl"])
        XCTAssertEqual(order(plan, result.completed, ["curl"]).completed, ["curl"])
        XCTAssertEqual(order(["gone", "press", "press"], [], []).keys, ["press", "rdl", "curl"])
    }

    func testUnits() {
        func unit(_ name: String, _ overrides: [String: String] = [:], power: Bool = true) -> String {
            exerciseUnit(name, aliases: [["BP", "Bench Press"]], overrides: overrides, powerlifter: power, general: "lb")
        }
        for name in ["Squat", "BP", "Bench Press", "Deadlift", "Front Squat", "Sumo Deadlift",
                     "Romanian Deadlift", "Overhead Press", "Barbell Row"] {
            XCTAssertEqual(unit(name), "kg")
        }
        for name in ["Press", "Dumbbell Bench Press", "Machine Squat", "Curl", "Henry's row"] {
            XCTAssertEqual(unit(name), "lb")
        }
        XCTAssertEqual(unit("Bench press", ["bp": "lb"]), "lb")
        XCTAssertEqual(unit("BP", ["bench press": "lb"]), "lb")
        XCTAssertEqual(unit("Curl", ["curl": "kg"], power: false), "kg")
        let scale = WeightScale(from: "lb", to: "kg")
        XCTAssertEqual(scale.shown(180), 81.65)
        for load in [Weight.number(180), .max, nil] {
            let set = SetInput(weight: load, pair: true, reps: 6)
            XCTAssertEqual(scale.edit(scale.set(set), original: set), set)
        }
    }

    func testRest() {
        XCTAssertEqual(WarmupRest.initial, 60)
        XCTAssertEqual(WarmupRest.parse("1:15"), 75)
        XCTAssertEqual(WarmupRest.parse("Off"), 0)
        XCTAssertEqual(WarmupRest.parse("90"), 90)
        XCTAssertNil(WarmupRest.parse("1:60"))
        XCTAssertNil(WarmupRest.parse(""))
        let warm = RestSource.warmup("bench", 0)
        XCTAssertNil(warm.duration(enabled: false, working: 90, warmup: 75))
        XCTAssertNil(warm.duration(enabled: true, working: 90, warmup: 0))
        XCTAssertEqual(warm.duration(enabled: true, working: 90, warmup: 75), 75)
        XCTAssertEqual(RestSource.working.duration(enabled: true, working: 90, warmup: 75), 90)
    }

    func testWorkoutWithEverythingTakenBackIsBare() {
        let settings = defaultSettings
        let now = local(2026, 8, 5, 18)
        let before = "8/3/26\nPull\nRows-135-8/\n"
        let set = SetInput(weight: .number(100), reps: 8)
        func bare(_ text: String) -> Bool? { todayEntry(parseDoc(text), now)?.isBare }
        let started = startDay(before, "Push", now, effort: .light)
        XCTAssertEqual(bare(started), true)

        // Sets, a superset and a warm-up, all taken back.
        var text = logSet(started, "Bench Press", set, settings, now, superset: ["Bench Press", "Dips"])
        text = logSet(text, "Dips", set, settings, now, superset: ["Bench Press", "Dips"])
        XCTAssertEqual(bare(text), false)
        text = undoSet(undoSet(text, "Dips", settings, now), "Bench Press", settings, now)
        XCTAssertEqual(bare(text), true)
        text = logWarmup(text, "Bench Press", set, settings, now)
        XCTAssertEqual(bare(text), false, "warm-ups only")
        text = deleteWarmup(text, entry: 1, "Bench Press", 0, settings)
        XCTAssertEqual(bare(text), true)
        text = deleteExercise(logSet(text, "Bench Press", set, settings, now), entry: 1, "Bench Press", settings)
        XCTAssertEqual(bare(text), true)

        XCTAssertEqual(bare(logCardio(started, CardioEntry(activity: .walk, place: .outdoor, minutes: 30), now)), false)
        XCTAssertEqual(bare(setWorkoutNote(started, "Shoulder hurt", now)), false)
        XCTAssertEqual(bare("8/5 Push\n"), true, "name on the date line")

        // Out of the log, today is not started, and an earlier workout of the day is the last one again.
        let gone = deleteWorkout(text, entry: 1)
        XCTAssertFalse(todayState(parseDoc(gone), settings, now).started)
        XCTAssertEqual(parseDoc(gone).entries.count, 1)
        let second = startSession(logSet(started, "Dips", set, settings, now), "Arms", now)
        XCTAssertEqual(bare(second), true)
        XCTAssertEqual(todayState(parseDoc(deleteWorkout(second, entry: 2)), settings, now).day, "Push")
    }

    func testEverySession() {
        var settings = defaultSettings
        settings.aliases = [["Bench Press", "BP"]]
        var log = ""
        for i in 0..<180 {
            log += "\(i / 25 + 1)/\(i % 25 + 1)/26\nPush\nBP-180-5/\n\n"
        }
        log += "8/5/26 #2\nPush\nBench Press (warm-up)-500-5/\n"
        let doc = parseDoc(log)
        let now = local(2026, 8, 5, 18)
        let rows = exerciseHistory(doc, settings, "bench press", now)
        XCTAssertEqual(rows.count, 181)
        XCTAssertEqual(rows.map(\.entryIndex), Array((0...180).reversed()))
        XCTAssertTrue(rows.last?.dayLabel.contains("2026") == true)
        XCTAssertEqual(rows.first?.warmups.count, 1)
        XCTAssertEqual(rows.first?.sets.count, 0)
        XCTAssertEqual(progressPoints(doc, settings, "bench press", now).count, 180)
        XCTAssertEqual(todayState(doc, settings, now).setCount, 0)
    }
}
