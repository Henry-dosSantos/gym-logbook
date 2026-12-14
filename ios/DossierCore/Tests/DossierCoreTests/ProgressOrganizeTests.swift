import Foundation
import XCTest
@testable import DossierCore

final class ProgressOrganizeTests: XCTestCase {
    // MARK: Periods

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

    // MARK: Kinds

    func testBodyParts() {
        let cases: [(String, BodyPart)] = [
            ("WP weighted pull ups", .back), ("Wide weighted pull ups", .back), ("Bench", .chest),
            ("Incline DB", .chest), ("Leg curls", .legs), ("Seated calf raises", .legs), ("Hammer curl", .biceps),
            ("Tricep pushdowns", .triceps), ("Close grip bench press", .triceps), ("Db lat raises", .shoulders),
            ("Rear delt fly", .shoulders), ("Romanian deadlift", .legs), ("Deadlift", .back),
            ("Hanging leg raises", .core), ("Lat pulldown", .back), ("Squat", .legs), ("Face pulls", .shoulders),
            ("Horizontal rows", .back), ("Upright row", .shoulders), ("Mystery", .other),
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
