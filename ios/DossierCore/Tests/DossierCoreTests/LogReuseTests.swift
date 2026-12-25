import Foundation
import XCTest
@testable import DossierCore

/// What is kept from one set to the next must be what the whole log would give.
final class LogReuseTests: XCTestCase {
    private let log = "12/1/26\nPush\nBench-185-5/\n12/3/26\nPull\nRows-100-8/\n12/8/26\nPush\nBench-190-5/"

    func testRecordsGoOnFromTheWorkoutsBefore() {
        let before = parseDoc(log), after = parseDoc(log + "200-5/\nRows-120-8/")
        XCTAssertTrue(sameBeforeLastWorkout(before, after))
        var run = before.entries.dropLast().reduce(into: RecordRun()) { $0.add($1, defaultSettings) }
        run.add(after.entries.last!, defaultSettings)
        XCTAssertEqual(run.stars, recordStars(after, defaultSettings))
        XCTAssertEqual(run.stars.count, 2)
    }

    func testAnEarlierChangeIsSeen() {
        let doc = parseDoc(log)
        XCTAssertFalse(sameBeforeLastWorkout(doc, parseDoc(log.replacingOccurrences(of: "185", with: "285"))))
        XCTAssertFalse(sameBeforeLastWorkout(doc, parseDoc(log + "\n12/9/26\nLegs")))
        XCTAssertFalse(sameBeforeLastWorkout(doc, parseDoc(log.replacingOccurrences(of: "12/8/26", with: "12/7/26"))))
        XCTAssertFalse(sameBeforeLastWorkout(parseDoc(""), parseDoc("")))
    }

    func testAskingAgainGivesTheSameLog() {
        var first = parseDoc(log)
        first.finished = "12/8"
        let again = parseDoc(log)
        XCTAssertNil(again.finished)
        XCTAssertTrue(first.sameLog(as: again))
        // Equal as strings, not as long: every position after it differs.
        let one = parseDoc("12/1\nPush\nCaf\u{E9}-1-1/"), two = parseDoc("12/1\nPush\nCafe\u{301}-1-1/")
        XCTAssertNotEqual(one.length, two.length)
    }
}
