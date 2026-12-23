import XCTest
@testable import DossierCore

final class SetupBackupTests: XCTestCase {
    /// Stands in for the app's `Prefs`: tolerant of missing keys, strict about a value of the wrong kind.
    private struct Prefs: Codable, Equatable {
        var units = "lb"
        var baseUnits: String?
        var restSeconds = 90
        var dayColors: [String: Int] = [:]
        var schedule: Schedule?
        /// The workout under way, which stays on each phone.
        var workoutOrder: [String] = []
        /// Never listed: stands for anything read from Apple Health.
        var heartRate: Double?

        init() {}
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            units = try c.decodeIfPresent(String.self, forKey: .units) ?? "lb"
            baseUnits = try c.decodeIfPresent(String.self, forKey: .baseUnits)
            restSeconds = try c.decodeIfPresent(Int.self, forKey: .restSeconds) ?? 90
            dayColors = try c.decodeIfPresent([String: Int].self, forKey: .dayColors) ?? [:]
            schedule = try c.decodeIfPresent(Schedule.self, forKey: .schedule)
            workoutOrder = try c.decodeIfPresent([String].self, forKey: .workoutOrder) ?? []
            heartRate = try c.decodeIfPresent(Double.self, forKey: .heartRate)
        }
    }

    private let keys: Set<String> = ["units", "baseUnits", "restSeconds", "dayColors", "schedule"]

    private func backup(_ prefs: Prefs) -> SetupBackup {
        SetupBackup(settings: Settings(aliases: [["bench", "bench press"]],
                                       exercises: ["bench": ExerciseSetting(target: 4, increment: 2.5, repLow: 3, each: true)]),
                    goals: ["bench": Goal(weight: 315, reps: 1, date: Date(timeIntervalSinceReferenceDate: 820_000_000.25),
                                          mode: .actual, reachedOn: Date(timeIntervalSinceReferenceDate: 810_000_000))],
                    celebrated: ["bench": true],
                    plans: [
                        PlannedWorkout(date: DayDate(year: 2026, month: 12, day: 24), dayName: "Push", exercises: [
                            PlannedExercise(name: "Bench", sets: [SetInput(weight: .number(290.5), reps: 4),
                                                                  SetInput(weight: .max, pair: true, count: 7.5, failure: true)]),
                        ], chosen: true),
                        PlannedWorkout(date: DayDate(year: 2026, month: 12, day: 25), dayName: "Rest", exercises: []),
                    ],
                    prefs: SetupBackup.picking(keys, from: prefs),
                    choices: ["speakWhenRestEnds": .bool(false), "restSpeechPhrase": .string("Go"), "oneRMFormula": .null])
    }

    func testEverythingComesBackAsItWas() throws {
        var old = Prefs()
        old.units = "kg"
        old.baseUnits = "lb"
        old.restSeconds = 150
        old.dayColors = ["push": 3]
        old.schedule = Schedule()
        let saved = backup(old)
        let read = try XCTUnwrap(SetupBackup(data: XCTUnwrap(saved.data())))
        XCTAssertEqual(read, saved)
        XCTAssertEqual(SetupBackup.putting(read.prefs, into: Prefs(), keys: keys), old)
    }

    func testTheSameContentsGiveTheSameBytes() {
        var prefs = Prefs()
        prefs.dayColors = Dictionary(uniqueKeysWithValues: (0..<40).map { ("day \($0)", $0) })
        XCTAssertEqual(backup(prefs).data(), backup(prefs).data())
    }

    func testOnlyListedKeysGoInSoNothingFromHealthCan() throws {
        var prefs = Prefs()
        prefs.heartRate = 141
        prefs.workoutOrder = ["bench"]
        let saved = backup(prefs)
        XCTAssertEqual(Set(saved.prefs.keys), keys)
        let text = String(decoding: try XCTUnwrap(saved.data()), as: UTF8.self)
        XCTAssertFalse(text.contains("heartRate"))
        XCTAssertFalse(text.contains("141"))
        XCTAssertFalse(text.contains("workoutOrder"))
    }

    func testAKeyThatIsNotListedIsNotPutBackEither() {
        var here = Prefs()
        here.workoutOrder = ["squats"]
        let out = SetupBackup.putting(["workoutOrder": .array([.string("bench")]), "units": .string("kg")],
                                      into: here, keys: keys)
        XCTAssertEqual(out.workoutOrder, ["squats"])
        XCTAssertEqual(out.units, "kg")
    }

    /// "Nothing picked" comes back as nothing picked; a setting newer than the backup keeps what the phone has.
    func testUnsetIsNotTheSameAsUnknown() {
        var here = Prefs()
        here.baseUnits = "kg"
        here.restSeconds = 200
        var saved = backup(Prefs()).prefs
        XCTAssertEqual(saved["baseUnits"], .null)
        saved["restSeconds"] = nil
        let out = SetupBackup.putting(saved, into: here, keys: keys)
        XCTAssertNil(out.baseUnits)
        XCTAssertEqual(out.restSeconds, 200)
    }

    func testOneUnreadableSettingDoesNotCostTheOthers() {
        let out = SetupBackup.putting(["units": .string("kg"), "restSeconds": .string("soon"), "dayColors": .object(["legs": .number(2)])],
                                      into: Prefs(), keys: keys)
        XCTAssertEqual(out.units, "kg")
        XCTAssertEqual(out.restSeconds, 90)
        XCTAssertEqual(out.dayColors, ["legs": 2])
    }

    func testOneUnreadablePlanOrGoalDoesNotCostTheOthers() throws {
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(backup(Prefs()).data())) as? [String: Any])
        var plans = try XCTUnwrap(json["plans"] as? [Any])
        plans.insert(["date": "someday"], at: 0)
        json["plans"] = plans
        var goals = try XCTUnwrap(json["goals"] as? [String: Any])
        goals["squats"] = "heavy"
        json["goals"] = goals
        json["version"] = 9
        json["added later"] = [1, 2]
        let read = try XCTUnwrap(SetupBackup(data: JSONSerialization.data(withJSONObject: json)))
        XCTAssertEqual(read.plans?.map(\.dayName), ["Push", "Rest"])
        XCTAssertEqual(read.goals?.keys.sorted(), ["bench"])
        XCTAssertNotNil(read.settings)
    }

    func testAMissingPartIsNilSoThePhoneKeepsItsOwn() throws {
        let read = try XCTUnwrap(SetupBackup(data: Data(#"{"version":1,"prefs":{"units":"kg"}}"#.utf8)))
        XCTAssertNil(read.plans)
        XCTAssertNil(read.goals)
        XCTAssertNil(read.settings)
        XCTAssertEqual(read.prefs, ["units": .string("kg")])
        XCTAssertNil(SetupBackup(data: Data("half a fi".utf8)))
    }

    func testNoGoalsIsNotTheSameAsMissingGoals() throws {
        var saved = backup(Prefs())
        saved.goals = [:]
        saved.plans = []
        let read = try XCTUnwrap(SetupBackup(data: XCTUnwrap(saved.data())))
        XCTAssertEqual(read.goals, [:])
        XCTAssertEqual(read.plans, [])
    }
}
