
import XCTest
@testable import DossierCore

final class SupportsEachTests: XCTestCase {
    func testNames() {
        XCTAssertFalse(supportsEach("Bench"))
        XCTAssertFalse(supportsEach("Bench Press"))
        XCTAssertFalse(supportsEach("Squat"))
        XCTAssertFalse(supportsEach("Deadlift"))
        XCTAssertFalse(supportsEach("RDLs"))
        XCTAssertFalse(supportsEach("Weighted Chin Ups"))
        XCTAssertFalse(supportsEach("Barbell Rows"))
        XCTAssertTrue(supportsEach("Hammer Curls"))
        XCTAssertTrue(supportsEach("Concentration Curl"))
        XCTAssertTrue(supportsEach("Dumbbell Curl"))
        XCTAssertTrue(supportsEach("DB Curl"))
        XCTAssertFalse(supportsEach("Curl"))
        XCTAssertFalse(supportsEach("Barbell Curl"))
        XCTAssertFalse(supportsEach("Leg Curls"))
        XCTAssertFalse(supportsEach("Leg Curl"))
        XCTAssertTrue(supportsEach("Dumbbell Press"))
        XCTAssertTrue(supportsEach("DB Press"))
        XCTAssertTrue(supportsEach("Single-Arm Row"))
        XCTAssertTrue(supportsEach("Bulgarian Split Squat"))
        XCTAssertTrue(supportsEach("Lateral Raises"))
    }

    func testLegacyEachStaysEditable() {
        let doc = parseDoc("12/1/26\nPush\nBench-135s-8/\nSquat-225-5/\n")
        XCTAssertTrue(supportsEach("Bench", doc: doc, defaultSettings))
        XCTAssertFalse(supportsEach("Squat", doc: doc, defaultSettings))
    }

    func testRememberedDefault() throws {
        let doc = parseDoc("12/1/26\nPush\nHammer Curls-30-8/\n")
        XCTAssertFalse(defaultEach("Hammer Curls", doc: doc, defaultSettings, lastPair: false))
        let saved = settingEach(defaultSettings, "Hammer Curls", true)
        XCTAssertTrue(defaultEach("Hammer Curls", doc: doc, saved, lastPair: false))
        let off = settingEach(saved, "Hammer Curls", false)
        XCTAssertFalse(defaultEach("Hammer Curls", doc: doc, off, lastPair: true))
        // Never offered where the exercise can't be each.
        XCTAssertFalse(defaultEach("Bench", doc: doc, settingEach(defaultSettings, "Bench", true), lastPair: true))
        // Round trip, and older settings without the field still load.
        let data = try JSONEncoder().encode(saved)
        XCTAssertEqual(try JSONDecoder().decode(Settings.self, from: data), saved)
        let old = try JSONDecoder().decode(ExerciseSetting.self, from: Data(#"{"repLow":5}"#.utf8))
        XCTAssertNil(old.each)
    }
}
