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
                XCTAssertEqual(home.set(original), original)
                XCTAssertEqual(scale.shown(scale.stored(w.rounded())), w.rounded())
            }
            XCTAssertNil(scale.weight(nil))
            XCTAssertEqual(scale.weight(.max), .max)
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
