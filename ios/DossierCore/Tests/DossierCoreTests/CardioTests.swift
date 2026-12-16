import XCTest
@testable import DossierCore

final class CardioTests: XCTestCase {
    private let now = local(2026, 12, 15, 9)

    func testOldLogDecodesWithoutCardio() {
        let text = "12/1/26\nPush\nBench-100-5/90-8/\n"
        let doc = parseDoc(text)
        XCTAssertEqual(doc.entries.count, 1)
        XCTAssertNil(doc.lines.first { $0.kind == .cardio })
        let sets = exercisesOf(doc.entries[0], defaultSettings)
        XCTAssertEqual(sets.map(\.name), ["Bench"])
        XCTAssertEqual(sets.first?.sets.map(\.reps), [5, 8])
        XCTAssertTrue(cardioEntries(doc.entries[0]).isEmpty)
    }

    func testRoundTripAndOptionalFields() throws {
        let full = CardioEntry(activity: .walk, place: .outdoor, minutes: 20, incline: 6, speed: 3.5,
                               speedUnit: "mph", distance: 2)
        let text = logCardio("", full, now)
        let back = try XCTUnwrap(parseDoc(text).lines.compactMap(\.cardio).first)
        XCTAssertEqual(back, full)
        XCTAssertEqual(back.summary, "Incline 6% · 3.5 mph · 2 mi · 20 min")

        let json = #"{"activity":"row","place":"indoor","minutes":15}"#
        let sparse = try JSONDecoder().decode(CardioEntry.self, from: Data(json.utf8))
        XCTAssertEqual(sparse.activity, .row)
        XCTAssertEqual(sparse.minutes, 15)
        XCTAssertNil(sparse.incline)
        XCTAssertNil(sparse.speed)
        XCTAssertNil(sparse.paceSeconds)
        XCTAssertNil(sparse.distance)
        XCTAssertNil(sparse.resistance)
        XCTAssertNil(sparse.cadence)
    }

    func testCardioIsExcludedFromRecordsAndPredictions() {
        let walk = CardioEntry(activity: .walk, place: .indoor, minutes: 20, incline: 6, speed: 3.5, speedUnit: "mph")
        let strength = """
        12/1/26
        Push
        Bench-100-5/

        12/8/26
        Push
        Bench-110-5/
        """
        let log = strength + "\n" + walk.logText + "\n"
        let doc = parseDoc(log)
        let plain = parseDoc(strength)
        XCTAssertEqual(exercisesOf(doc.entries[1], defaultSettings).map(\.name), ["Bench"])
        XCTAssertEqual(cardioEntries(doc.entries[1]).map(\.name), ["Indoor Walk"])
        XCTAssertEqual(recordStars(doc, defaultSettings), recordStars(plain, defaultSettings))
        XCTAssertEqual(progressList(doc, defaultSettings, now).map(\.name), ["Bench"])
        XCTAssertEqual(predictedSets(doc, defaultSettings, "Bench", now),
                       predictedSets(plain, defaultSettings, "Bench", now))
    }

    func testNamesAndPlaces() {
        XCTAssertEqual(cardioCatalogue.count, 14)
        XCTAssertEqual(cardioSpec("Indoor Walk")?.activity, .walk)
        XCTAssertEqual(cardioSpec("outdoor jog")?.place, .outdoor)
        XCTAssertEqual(cardioSpec("Indoor Other cardio")?.activity, .other)
        XCTAssertNil(cardioSpec("Bench Press"))
        XCTAssertNil(cardioSpec("Barbell Row"))
    }

    func testPaceSummary() {
        let row = CardioEntry(activity: .row, place: .indoor, minutes: 20, distance: 5000, distanceUnit: "m",
                              paceSeconds: 125)
        XCTAssertEqual(row.summary, "2:05 /500 m · 5000 m · 20 min")
    }
}
