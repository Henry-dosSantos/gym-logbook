import Foundation
import XCTest
@testable import DossierCore

final class ProgressOrganizeTests: XCTestCase {
    func testCustomProgressMembershipAndResetsPreservePins() throws {
        let press = ExerciseProgress(key: "bench", name: "Bench Press", latest: nil, spark: [])
        let curl = ExerciseProgress(key: "curl", name: "Hammer Curl", latest: nil, spark: [])
        var layout = ProgressOrganization()
        layout.togglePin(press.key)
        layout.assign(["Chest", "Shoulders", "Arms"], to: press)
        layout.assign(["Shoulders"], to: curl)
        let decoded = try JSONDecoder().decode(ProgressOrganization.self, from: JSONEncoder().encode(layout))
        XCTAssertEqual(decoded, layout)
        layout.reset("Shoulders", in: [press, curl])
        XCTAssertEqual(layout.groups(for: press), ["Chest", "Arms"])
        XCTAssertEqual(layout.groups(for: curl), ["Arms"])
        layout.assign([], to: press)
        XCTAssertEqual(layout.groups(for: press), ["Chest"])
        layout.assign(["Back"], to: curl)
        layout.reset(nil, in: [press, curl])
        XCTAssertEqual(layout.groups(for: curl), ["Arms"])
        XCTAssertEqual(layout.pins, ["bench"])
        layout.togglePin("bench")
        XCTAssertTrue(layout.pins.isEmpty)
    }

    func testMovePinReordersLikeADrag() {
        var layout = ProgressOrganization()
        for key in ["c", "b", "a"] { layout.togglePin(key) }
        XCTAssertEqual(layout.pins, ["a", "b", "c"])
        layout.movePin("a", to: "c")
        XCTAssertEqual(layout.pins, ["b", "c", "a"])
        layout.movePin("a", to: "b")
        XCTAssertEqual(layout.pins, ["a", "b", "c"])
        layout.movePin("x", to: "a")
        layout.movePin("a", to: "a")
        XCTAssertEqual(layout.pins, ["a", "b", "c"])
    }

    // MARK: Moving between groups

    private let press = ExerciseProgress(key: "bench", name: "Bench Press", latest: nil, spark: [])
    private let curl = ExerciseProgress(key: "curl", name: "Hammer Curl", latest: nil, spark: [])

    func testAMoveLeavesTheGroupItCameFromAndKeepsTheOthers() {
        var layout = ProgressOrganization()
        XCTAssertFalse(layout.canMove(press, from: "Chest", to: "Chest"))
        XCTAssertFalse(layout.canMove(press, from: nil, to: "Chest"))
        XCTAssertEqual(layout.move(press, from: "Chest", to: "Back"), "Back")
        XCTAssertEqual(layout.groups(for: press), ["Back"])
        // Back to where it belongs: nothing is kept about it.
        layout.move(press, from: "Back", to: "Chest")
        XCTAssertEqual(layout, ProgressOrganization())

        layout.assign(["Chest", "Shoulders"], to: press)
        layout.move(press, from: "Chest", to: "Arms")
        XCTAssertEqual(layout.groups(for: press), ["Shoulders", "Arms"])
        // Into one it is in already: it only leaves the other.
        XCTAssertTrue(layout.canMove(press, from: "Arms", to: "Shoulders"))
        layout.move(press, from: "Arms", to: "Shoulders")
        XCTAssertEqual(layout.groups(for: press), ["Shoulders"])
        // From a search there is no group it came from.
        layout.move(press, from: nil, to: "Core")
        XCTAssertEqual(layout.groups(for: press), ["Core"])
        layout.assign(["Chest", "Shoulders"], to: press)
        layout.move(press, from: nil, to: "Core")
        XCTAssertEqual(layout.groups(for: press), ["Chest", "Shoulders", "Core"])
    }

    func testAGroupOfYourOwnIsSavedAndGoesWithItsLastExercise() throws {
        var layout = ProgressOrganization()
        XCTAssertNil(layout.move(press, from: "Chest", to: "  "))
        XCTAssertEqual(layout, ProgressOrganization())
        XCTAssertEqual(layout.move(press, from: "Chest", to: "  Big   lifts "), "Big lifts")
        XCTAssertEqual(layout.move(curl, from: "Arms", to: "big lifts"), "Big lifts")
        XCTAssertEqual(layout.custom, ["Big lifts"])
        XCTAssertEqual(layout.allGroups, ProgressOrganization.groups + ["Big lifts"])
        XCTAssertEqual(layout.groups(for: press), ["Big lifts"])
        XCTAssertEqual(layout.muscles(for: press), ["Chest"])
        let decoded = try JSONDecoder().decode(ProgressOrganization.self, from: JSONEncoder().encode(layout))
        XCTAssertEqual(decoded, layout)
        layout.move(press, from: "Big lifts", to: "Chest")
        XCTAssertEqual(layout.custom, ["Big lifts"])
        layout.move(curl, from: "Big lifts", to: "arms")
        XCTAssertEqual(layout, ProgressOrganization())
        let long = layout.move(press, from: "Chest", to: String(repeating: "a", count: 80))
        XCTAssertEqual(long?.count, ProgressOrganization.nameLimit)
    }

    func testRenamingAndDeletingAGroupOfYourOwn() {
        var layout = ProgressOrganization()
        layout.togglePin(press.key)
        layout.move(press, from: "Chest", to: "Mine")
        layout.move(curl, from: nil, to: "Other days")
        XCTAssertEqual(layout.renameGroup("Mine", to: "MINE"), "MINE")
        XCTAssertNil(layout.renameGroup("MINE", to: "MINE"))
        XCTAssertNil(layout.renameGroup("MINE", to: " "))
        XCTAssertNil(layout.renameGroup("Chest", to: "Top"))
        XCTAssertEqual(layout.groups(for: press), ["MINE"])
        // The name of one there already makes them one.
        XCTAssertEqual(layout.renameGroup("MINE", to: "other days"), "Other days")
        XCTAssertEqual(layout.custom, ["Other days"])
        XCTAssertEqual(layout.groups(for: press), ["Other days"])
        let before = layout
        layout.deleteGroup("Chest")
        XCTAssertEqual(layout, before)
        layout.deleteGroup("Other days")
        XCTAssertEqual(layout.groups(for: press), ["Chest"])
        XCTAssertEqual(layout.groups(for: curl), ["Arms"])
        XCTAssertTrue(layout.custom.isEmpty)
        // Undo brings the groups back, and keeps a pin taken since.
        layout.togglePin(curl.key)
        layout.restoreGroups(of: before)
        XCTAssertEqual(layout.groups(for: press), ["Other days"])
        XCTAssertEqual(layout.pins, ["curl", "bench"])
        layout.reset(nil, in: [])
        XCTAssertTrue(layout.custom.isEmpty)
    }

    func testFilesFromBeforeOwnGroupsAndUnknownGroups() throws {
        let old = #"{"pins":["bench"],"overrides":{"bench":["Back"],"curl":["Gone"]}}"#
        let layout = try JSONDecoder().decode(ProgressOrganization.self, from: Data(old.utf8))
        XCTAssertEqual(layout.pins, ["bench"])
        XCTAssertEqual(layout.groups(for: press), ["Back"])
        XCTAssertEqual(layout.groups(for: curl), ["Arms"])
        XCTAssertTrue(layout.custom.isEmpty)
    }

    // MARK: Periods

    func testContinuousPeriodScalePreservesStopsAndIntermediateDates() {
        let now = local(2026, 12, 16, 12)
        let first = local(2022, 2, 3, 12)
        let scale = PeriodScale(now: now, first: first)
        for stop in scale.stops {
            XCTAssertEqual(scale.start(at: stop.position), periodStart(stop.period, now: now, first: first))
        }
        for (left, right) in zip(scale.stops, scale.stops.dropFirst()) {
            let middle = scale.start(at: (left.position + right.position) / 2)
            XCTAssertGreaterThan(middle, scale.start(at: right.position))
            XCTAssertLessThan(middle, scale.start(at: left.position))
        }
        XCTAssertEqual(scale.start(at: -1), scale.start(at: 0))
        XCTAssertEqual(scale.start(at: 2), first)
        XCTAssertEqual(PeriodScale(now: now, first: nil).start(at: 1), now)
    }

    func testAllEndsAtTheLastSessionCharted() {
        let now = local(2026, 12, 16, 12)
        let first = local(2022, 2, 3, 12)
        for last in [first, local(2023, 5, 1, 12), local(2026, 12, 10, 12), local(2026, 12, 16, 18)] {
            let scale = PeriodScale(now: now, first: first, last: last)
            for stop in scale.stops {
                XCTAssertEqual(scale.end(at: stop.position), stop.period == .all ? min(last, now) : now)
            }
            for step in 0...200 {
                let at = Double(step) / 200
                XCTAssertLessThanOrEqual(scale.start(at: at), scale.end(at: at))
            }
        }
        XCTAssertEqual(PeriodScale(now: now, first: now, last: now).end(at: 1), now)
        XCTAssertEqual(PeriodScale(now: now, first: first).end(at: 1), now)
    }

    func testZoomStopsAtItsClosestAndKeepsTheSpot() {
        let bounds = local(2024, 1, 1)...local(2026, 12, 16)
        func length(_ w: ClosedRange<Date>) -> TimeInterval { w.upperBound.timeIntervalSince(w.lowerBound) }
        for fraction in [0.0, 0.1, 0.37, 0.5, 0.9, 1] {
            var window = bounds
            let spot = window.lowerBound.addingTimeInterval(fraction * length(window))
            for _ in 0..<12 {
                let next = zoomedWindow(window, to: length(window) / 2.5, at: fraction, within: bounds)
                XCTAssertGreaterThanOrEqual(length(next), closestZoom - 1)
                XCTAssertEqual(spot.timeIntervalSince(next.lowerBound) / length(next), fraction, accuracy: 1e-6)
                window = next
            }
            XCTAssertEqual(length(window), closestZoom, accuracy: 1)
            // At its closest, wherever the fingers are, nothing moves.
            for other in [0.0, 0.3, 1] {
                XCTAssertEqual(zoomedWindow(window, to: length(window) / 3, at: other, within: bounds), window)
            }
            XCTAssertEqual(length(zoomedWindow(window, to: .infinity, at: 0.4, within: bounds)), length(bounds), accuracy: 1)
        }
        let few = local(2026, 12, 10)...local(2026, 12, 16)
        XCTAssertEqual(zoomedWindow(few, to: 86400, at: 0.2, within: few), few)
        let ten = zoomedWindow(bounds, to: 0, at: 0.5, within: bounds)
        XCTAssertEqual(length(slidWindow(ten, by: 0.5, within: bounds)), closestZoom, accuracy: 1)
        XCTAssertEqual(slidWindow(ten, by: 500, within: bounds).lowerBound, bounds.lowerBound)
        XCTAssertEqual(slidWindow(ten, by: -500, within: bounds).upperBound, bounds.upperBound)
        XCTAssertEqual(slidWindow(bounds, by: 0.3, within: bounds), bounds)
    }

    func testStopsInOrderWithYTDBetween9MAnd1YInMidDecember() {
        let stops = periodStops(now: local(2026, 12, 14))
        XCTAssertEqual(stops.map(\.period.title), ["1M", "3M", "6M", "9M", "YTD", "1Y", "2Y", "3Y", "All"])
        XCTAssertEqual(stops.first?.position, 0)
        XCTAssertEqual(stops.last?.position, 1)
        let ytd = stops[4].position
        XCTAssertGreaterThan(ytd, stops[3].position + (stops[5].position - stops[3].position) * 0.7)
    }

    func testYTDMovesWithTheDate() {
        XCTAssertEqual(periodStops(now: local(2026, 4, 20)).map(\.period.title),
                       ["1M", "3M", "YTD", "6M", "9M", "1Y", "2Y", "3Y", "All"])
        let jan = periodStops(now: local(2026, 1, 10))
        XCTAssertEqual(jan.map(\.period.title).prefix(2), ["YTD", "1M"])
        XCTAssertEqual(jan.first?.position, 0)
        XCTAssertGreaterThan(jan[1].position, 0)
    }

    func testPeriodStarts() {
        let now = local(2026, 12, 14)
        XCTAssertEqual(periodStart(.threeMonths, now: now, first: nil), local(2026, 9, 14))
        XCTAssertEqual(periodStart(.ytd, now: now, first: nil), local(2026, 1, 1))
        XCTAssertEqual(periodStart(.twoYears, now: now, first: nil), local(2024, 12, 14))
        XCTAssertEqual(periodStart(.all, now: now, first: local(2023, 3, 2)), local(2023, 3, 2))
        XCTAssertEqual(nearestStop(periodStops(now: now), to: 0.98)?.period, .all)
    }

    func testStopsFollowHowLongTheLogRuns() {
        let now = local(2026, 12, 14)
        // Three months of log: no 3M, 6M or longer stop, and the week stops fill in.
        XCTAssertEqual(periodStops(now: now, first: local(2026, 9, 14)).map(\.period.title),
                       ["1W", "2W", "1M", "All"])
        // Five years: yearly stops up to 4Y, no weeks, no 9M, All is the whole five years.
        let five = periodStops(now: now, first: local(2021, 12, 14)).map(\.period.title)
        XCTAssertEqual(five, ["1M", "3M", "6M", "YTD", "1Y", "2Y", "3Y", "4Y", "All"])
        // Twenty months: up to 1Y, then All.
        XCTAssertEqual(periodStops(now: now, first: local(2025, 4, 14)).map(\.period.title),
                       ["1M", "3M", "6M", "9M", "YTD", "1Y", "All"])
        // Started this week: All alone, at the right end.
        let fresh = periodStops(now: now, first: local(2026, 12, 11))
        XCTAssertEqual(fresh.map(\.period), [.all])
        XCTAssertEqual(fresh.first?.position, 1)
        // Started this year: YTD would be the same as All, so it is left out.
        XCTAssertFalse(periodStops(now: now, first: local(2026, 2, 1)).map(\.period).contains(.ytd))
        for stops in [periodStops(now: now, first: local(2026, 9, 14)), periodStops(now: now, first: local(2021, 12, 14))] {
            XCTAssertEqual(stops.first?.position, 0)
            XCTAssertEqual(stops.last?.period, .all)
            XCTAssertEqual(stops.last?.position, 1)
        }
    }

    func testSpanText() {
        XCTAssertEqual(spanText(from: local(2024, 9, 9), to: local(2026, 12, 14, 18)), "2 years, 3 months, 5 days")
        XCTAssertEqual(spanText(from: local(2024, 9, 9), to: local(2026, 12, 14, 18), most: 2), "2 years, 3 months")
        XCTAssertEqual(spanText(from: local(2026, 9, 14, 20), to: local(2026, 12, 14, 7)), "3 months")
        XCTAssertEqual(spanText(from: local(2026, 12, 2), to: local(2026, 12, 14)), "12 days")
        XCTAssertEqual(spanText(from: local(2026, 12, 13, 23), to: local(2026, 12, 14, 1)), "1 day")
        XCTAssertEqual(spanText(from: local(2026, 12, 14, 6), to: local(2026, 12, 14, 9)), "Today")
    }

    // MARK: Kinds

    func testBodyParts() {
        let cases: [(String, BodyPart)] = [
            ("WP weighted pull ups", .back), ("Wide weighted pull ups", .back), ("Bench", .chest),
            ("Incline DB", .chest), ("Incline Dumbbell Press", .chest), ("Incline DB press", .chest),
            ("Incline DB row", .back), ("Incline Dumbbell Curl", .biceps),
            ("Leg curls", .legs), ("Seated calf raises", .legs), ("Hammer curl", .biceps),
            ("Tricep pushdowns", .triceps), ("Close grip bench press", .triceps), ("Db lat raises", .shoulders),
            ("Rear delt fly", .shoulders), ("Romanian deadlift", .legs), ("Deadlift", .back),
            ("Hanging leg raises", .core), ("Lat pulldown", .back), ("Squat", .legs), ("Face pulls", .shoulders),
            ("Horizontal rows", .back), ("Upright row", .shoulders), ("Mystery", .other),
            ("Close grip pull ups", .back), ("Wide grip pull ups", .back), ("Neutral grip chin ups", .back),
            ("Wide grip pulldowns", .back), ("Close-grip bench", .triceps), ("Reverse grip curls", .biceps),
            ("Close grip incline DB", .chest), ("Chest supported DB rows", .back), ("Curl ups", .core),
            ("Grip", .forearms), ("Grippers", .forearms), ("Hammer curl", .biceps),
        ]
        for (name, part) in cases { XCTAssertEqual(bodyPart(name), part, name) }
        XCTAssertTrue(BodyPart.back.isUpper)
        XCTAssertTrue(BodyPart.legs.isLower)
    }

    func testEquipment() {
        XCTAssertEqual(equipment("Incline DB press"), .dumbbell)
        XCTAssertEqual(equipment("Cable lat raises"), .cable)
        XCTAssertEqual(equipment("Tricep pushdowns"), .cable)
        XCTAssertEqual(equipment("Leg press"), .machine)
        XCTAssertEqual(equipment("Pull ups"), .bodyweight)
        XCTAssertEqual(equipment("Bench"), .barbell)
        XCTAssertNil(equipment("Mystery"))
    }

    // MARK: Grouping

    func testGroupingMakesOneExerciseAndKeepsHistory() {
        let doc = parseDoc("12/1\nPull\nWP weighted pull ups-45-6/\n\n12/8\nPull\nWide weighted pull ups-50-5/\n")
        var s = Settings(aliases: [])
        XCTAssertEqual(exerciseList(doc, s.aliases).count, 2)
        s = groupExercises(s, primary: "Wide weighted pull ups", others: ["WP weighted pull ups"])
        let list = exerciseList(doc, s.aliases)
        XCTAssertEqual(list.count, 1)
        XCTAssertEqual(list.first?.sessions, 2)
        XCTAssertEqual(groupMembers(s, "Wide weighted pull ups"), ["WP weighted pull ups"])
        XCTAssertEqual(groupMembers(s, "Something else"), [])

        s = ungroupExercise(s, "WP weighted pull ups")
        XCTAssertEqual(s.aliases, [])
        XCTAssertEqual(exerciseList(doc, s.aliases).count, 2)
    }

    func testGroupingFoldsExistingGroups() {
        var s = Settings(aliases: [["Bench", "Flat bench"]])
        s = groupExercises(s, primary: "Barbell bench", others: ["bench"])
        XCTAssertEqual(s.aliases, [["Barbell bench", "Bench", "Flat bench"]])
        XCTAssertEqual(exerciseKey("flat bench", s.aliases), "barbell bench")
    }

    func testPinsFollowARenamedExercise() {
        var layout = ProgressOrganization()
        layout.togglePin("row")
        layout.togglePin("bench")
        layout.move(from: "bench", to: "bench press")
        XCTAssertEqual(layout.pins, ["bench press", "row"])
        layout.move(from: "row", to: "bench press")
        XCTAssertEqual(layout.pins, ["bench press"])
    }

    // MARK: Goals

    func testRealSetGoal() {
        let doc = parseDoc("12/1\nPush\nBench-300-3/\n\n12/8\nPush\nBench-305-2/310-1/\n")
        let pts = progressPoints(doc, defaultSettings, "bench", local(2026, 12, 10))
        let estimated = Goal(weight: 315, reps: 1, date: local(2026, 12, 31))
        XCTAssertEqual(goalStatus(estimated, goalPoints(pts, estimated), local(2026, 12, 10)), .reached,
                       "300 x 3 is worth more than 315 on paper")
        let actual = Goal(weight: 315, reps: 1, date: local(2026, 12, 31), mode: .actual)
        XCTAssertEqual(goalPoints(pts, actual).map(\.oneRm), [300, 310])
        XCTAssertNotEqual(goalStatus(actual, goalPoints(pts, actual), local(2026, 12, 10)), .reached)
        let done = Goal(weight: 310, reps: 1, date: local(2026, 12, 31), mode: .actual)
        XCTAssertEqual(goalStatus(done, goalPoints(pts, done), local(2026, 12, 10)), .reached)
        XCTAssertEqual(actual.target, 315)
    }

    func testOldGoalsDecodeAsEstimated() throws {
        let json = #"{"weight":315,"reps":3,"date":0}"#.data(using: .utf8)!
        let goal = try JSONDecoder().decode(Goal.self, from: json)
        XCTAssertEqual(goal.mode, .estimated)
        let round = try JSONDecoder().decode(Goal.self, from: JSONEncoder().encode(Goal(weight: 1, reps: 1, date: Date(timeIntervalSince1970: 0), mode: .actual)))
        XCTAssertEqual(round.mode, .actual)
    }
}
