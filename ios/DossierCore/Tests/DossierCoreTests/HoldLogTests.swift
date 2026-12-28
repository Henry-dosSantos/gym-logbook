import Foundation
import XCTest
@testable import DossierCore

/// Planks and holds logged from Log cardio, outside a workout.
final class HoldLogTests: XCTestCase {
    private let now = Calendar.log.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 12))!
    private func sec(_ n: Double) -> SetInput { SetInput(weight: nil, measure: .seconds(n)) }
    private func ago(_ days: Int) -> Date { Calendar.log.date(byAdding: .day, value: -days, to: now)! }

    func testAloneItIsACardioDayWithRealSets() {
        let text = logHold("", "Plank", [sec(60), sec(60)], defaultSettings, now)
        let doc = parseDoc(text)
        XCTAssertEqual(doc.entries.count, 1)
        XCTAssertEqual(doc.entries[0].dayRaw, "Cardio")
        XCTAssertEqual(exercisesOf(doc.entries[0], defaultSettings).first?.sets, [sec(60), sec(60)])
        XCTAssertEqual(timePoints(doc, defaultSettings, exerciseKey("Plank", []), now).count, 1)
        // Every name offered is read back as itself.
        for name in holdCatalog {
            XCTAssertEqual(parseDoc(logHold("", name, [sec(45)], defaultSettings, now)).entries[0].counting.map(\.name), [name])
        }
        XCTAssertEqual(logHold("", "Plank", [], defaultSettings, now), "")
    }

    func testItJoinsTodaysWorkoutAndThePlankInIt() {
        let push = "12/15/26\nPush\nBench-135-5/\nPlank-45s/\n"
        let doc = parseDoc(logHold(push, "Plank", [sec(60)], defaultSettings, now))
        XCTAssertEqual(doc.entries.count, 1)
        XCTAssertEqual(exercisesOf(doc.entries[0], defaultSettings).map(\.sets.count), [1, 2])
        let walked = logCardio("", CardioEntry(activity: .walk, place: .outdoor, minutes: 30), now)
        let both = parseDoc(logHold(walked, "Wall Sit", [sec(60)], defaultSettings, now)).entries
        XCTAssertEqual(both.count, 1)
        XCTAssertEqual(cardioEntries(both[0]).count, 1)
        XCTAssertEqual(both[0].counting.count, 1)
    }

    /// After midnight, with last night's workout finished, it is on the new day.
    func testAfterMidnightItStartsTheNewDay() {
        let night = Calendar.log.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 1))!
        let push = "12/14/26\nPush\nBench-135-5/\n"
        XCTAssertEqual(parseDoc(logHold(push, "Plank", [sec(60)], defaultSettings, night, finished: "12/14")).entries.count, 2)
        XCTAssertEqual(parseDoc(logHold(push, "Plank", [sec(60)], defaultSettings, night)).entries.count, 1)
    }

    /// It moves the schedule no more than a walk does, and a Cardio day never lists the plank as something to do.
    func testTheScheduleGoesOnAsAfterAWalk() {
        let lifting = "12/7/26\nPush\nBench-135-5/\n\n12/8/26\nPull\nRow-135-5/\n\n12/9/26\nLegs\nSquat-135-5/\n"
        var held = lifting, walked = lifting
        for back in [4, 3, 2, 1] {
            held = logHold(held, "Plank", [sec(60)], defaultSettings, ago(back))
            walked = logCardio(walked, CardioEntry(activity: .walk, place: .outdoor, minutes: 30), ago(back))
        }
        func coming(_ text: String, _ split: [String]?) -> [DayDate: String] {
            scheduleSuggestions(Schedule(), parseDoc(text), defaultSettings, now, split: split,
                                through: DayDate(now).adding(days: 8))
        }
        for split in [nil, ["Push", "Pull", "Legs"]] { XCTAssertEqual(coming(held, split), coming(walked, split)) }
        XCTAssertEqual(coming(held, nil)[DayDate(now)], "Push")
        XCTAssertEqual(workoutList(parseDoc(held), defaultSettings, day: "Cardio", now, place: .gym, unavailable: [],
                                   starter: nil, kept: ["Bench"]), [])
        // With a lift in it a Cardio day still counts, and has its list.
        let lift = "12/9/26\nCardio\nPlank-60s/\nBench-135-5/\n"
        XCTAssertTrue(parseDoc(lift).entries[0].trains)
        XCTAssertEqual(workoutList(parseDoc(lift), defaultSettings, day: "Cardio", now, place: .gym, unavailable: [],
                                   starter: nil, kept: []), ["Plank", "Bench"])
        // So does a day of nothing but holds with a name of its own.
        XCTAssertTrue(parseDoc("12/9/26\nCore\nPlank-60s/\n").entries[0].trains)
    }

    func testWhatIsOffered() {
        XCTAssertEqual(holdsToOffer(parseDoc(""), defaultSettings), holdCatalog)
        let doc = parseDoc("12/8/26\nPush\nBench-135-5/\nwall sit-60s/\n\n12/9/26\nPull\nL-sit-20s/\nFarmers Walk-70-40m/\n")
        XCTAssertEqual(Array(holdsToOffer(doc, defaultSettings).prefix(3)), ["L-sit", "Wall Sit", "Plank"])
        XCTAssertEqual(holdsToOffer(doc, defaultSettings).count, holdCatalog.count + 1)
        // Counted by reps now: no hold. An exercise switched to time is one.
        let reps = settingTime(settingTime(defaultSettings, "Plank", false), "Bench", true)
        XCTAssertFalse(holdsToOffer(doc, reps).contains("Plank"))
        XCTAssertTrue(holdsToOffer(doc, reps).contains("Bench"))
    }

    func testTheFormOpensOnLastTime() {
        XCTAssertTrue(holdStart([]) == (30, 1))
        XCTAssertTrue(holdStart([sec(60), sec(60), sec(60)]) == (60, 3))
        XCTAssertTrue(holdStart([sec(60), sec(45)]) == (60, 1))
        XCTAssertEqual(holdSummary([sec(60), sec(60), sec(60)]), "3 \u{00D7} 60 sec")
        XCTAssertEqual(holdSummary([sec(150), sec(45)]), "2 min 30 sec, 45 sec")
        XCTAssertEqual(holdSummary([sec(60)]), "60 sec")
    }
}
