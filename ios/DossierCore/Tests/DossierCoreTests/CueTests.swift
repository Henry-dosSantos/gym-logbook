import XCTest
@testable import DossierCore

final class CueTests: XCTestCase {
    private func has(_ name: String, _ fragment: String, file: StaticString = #filePath, line: UInt = #line) {
        guard let c = cue(for: name) else { return XCTFail("no cue for \(name)", file: file, line: line) }
        XCTAssertTrue(c.contains(fragment), "\(name): \(c)", file: file, line: line)
    }

    func testMatchesTheUsersSpellings() {
        has("Bench", "shoulder blades")
        has("Incline db", "30 degrees")
        has("Db lat raises", "Lead with your elbows")
        has("Tricep pushdowns", "elbows to your sides")
        has("Weighted pull ups", "dead hang")
        has("Weighted sit ups", "ribs toward your hips")
        has("Horizontal rows", "Sit tall")
        has("Leg curls", "heels all the way")
        has("Leg extensions", "quads")
        has("Squat", "Brace hard")
        has("Calf raises", "deep stretch")
    }

    func testSpecificRowsWinOverGeneralOnes() {
        has("Incline db curls", "arms hang behind")
        has("Hammer curls", "thumbs up")
        has("Leg press", "lower back")
        has("Front squat", "elbows high")
        has("RDL", "hamstrings stretch")
        has("Lat pulldown", "upper chest")
        has("Overhead press", "ribs down")
        has("Db row", "toward your hip")
        has("Barbell row", "45 degrees")
    }

    func testEveryCueIsOneShortSentence() {
        for name in ["Bench", "Squat", "Deadlift", "Curls", "Face pulls", "Dips", "Shrugs", "Hip thrust", "Lunges"] {
            let c = cue(for: name)!
            XCTAssertEqual(c.filter { $0 == "." }.count, 1, c)
            XCTAssertTrue(c.hasSuffix("."), c)
            XCTAssertLessThanOrEqual(c.count, 110, c)
        }
    }

    func testNoCueForUnknownOrEmpty() {
        XCTAssertNil(cue(for: "Sled push"))
        XCTAssertNil(cue(for: ""))
    }
}
