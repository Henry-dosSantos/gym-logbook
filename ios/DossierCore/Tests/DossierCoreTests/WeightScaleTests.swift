import XCTest
@testable import DossierCore

final class WeightScaleTests: XCTestCase {
    func testTravelPreservesStoredWeightAndRepEdits() {
        for (base, travel) in [("lb", "kg"), ("kg", "lb")] {
            let scale = WeightScale(from: base, to: travel)
            let home = WeightScale(from: base, to: base)
            for w in [2.5, 20, 55.25, 135, 182.125, 405] {
                let original = SetInput(weight: .number(w), pair: true, reps: 5)
                var abroad = scale.set(original)
                abroad.reps = 4
                let edited = scale.edit(abroad, original: original)
                XCTAssertEqual(edited?.weight, original.weight)
                XCTAssertEqual(edited?.reps, 4)
                XCTAssertEqual(edited?.pair, true)
                // The log's own unit shows two decimals too, and an untouched edit still returns the stored weight.
                XCTAssertEqual(home.shown(w), (w * 100).rounded() / 100)
                XCTAssertEqual(home.edit(home.set(original), original: original), original)
                XCTAssertEqual(scale.shown(scale.stored(w.rounded())), w.rounded())
            }
            XCTAssertNil(scale.weight(nil))
            XCTAssertEqual(scale.weight(.max), .max)
        }
    }

    func testShownWeightsHaveTwoDecimalsAndNeverDrift() {
        let kg = WeightScale(from: "lb", to: "kg")
        let lb = WeightScale(from: "lb", to: "lb")
        // 60 kg typed on a log kept in lb: six decimals stored, two shown in either unit.
        let stored = kg.stored(60)
        XCTAssertEqual(stored, 132.277357)
        XCTAssertEqual(kg.shown(stored), 60)
        XCTAssertEqual(lb.shown(stored), 132.28)
        // Switching units back and forth, saving unchanged each time, never moves the stored weight.
        var weight: Weight? = .number(stored)
        for _ in 0..<50 {
            weight = kg.input(kg.weight(weight), original: weight)
            weight = lb.input(lb.weight(weight), original: weight)
        }
        XCTAssertEqual(weight, .number(stored))
    }

    func testMaxIsOfferedForMachinesAndCablesOnly() {
        for name in ["Leg press", "Cable fly", "Lat pulldown", "Chest press machine", "Shoulder press"] {
            XCTAssertTrue(offersMax(name), name)
        }
        for name in ["Bench press", "Squat", "Deadlift", "DB curl", "Pull ups", "Barbell row"] {
            XCTAssertFalse(offersMax(name), name)
        }
    }

    func testMixedTravelAndHomeSessions() {
        let scale = WeightScale(from: "lb", to: "kg")
        XCTAssertEqual(scale.shown(405), 183.7)
        let now = local(2026, 12, 17, 14)
        let old = "12/16/26\nPush\nBench-405-5/405-4/\n"
        let log = logSet(startDay(old, "Push", now), "Bench",
                         SetInput(weight: scale.input(.number(100)), reps: 3), defaultSettings, now)
        XCTAssertTrue(log.hasPrefix(old))
        let doc = parseDoc(log)
        let sessions = workoutDays(doc, defaultSettings, now)
        XCTAssertEqual(sessions.count, 2)
        XCTAssertEqual(sessions.first?.exercises.first?.sets.first?.weight, .number(405))
        XCTAssertEqual(scale.weight(sessions.last?.exercises.first?.sets.first?.weight), .number(100))
        let markdown = readableExport(doc, defaultSettings, now, units: "kg", from: "lb")
        XCTAssertTrue(markdown.contains("183.7×5"))
        XCTAssertTrue(markdown.contains("100×3"))
        XCTAssertFalse(markdown.contains("405×"))
    }
}
