
import XCTest
@testable import DossierCore

final class RecordStarTests: XCTestCase {
    private func stars(_ log: String) -> [(entry: Int, key: String, index: Int)] {
        let doc = parseDoc(log)
        return recordStars(doc, defaultSettings).map { ($0.key.entry, $0.key.key, $0.value) }.sorted { $0.0 < $1.0 }
    }

    func testNoStarOnFirstSession() {
        XCTAssertTrue(stars("12/1/26\nPush\nBench-135-8/135-8/\n").isEmpty)
    }

    func testStarOnlyWhenOldBestBeaten() {
        let log = "12/1/26\nPush\nBench-135-8/\n\n12/3/26\nPush\nBench-135-8/\n\n12/5/26\nPush\nBench-145-8/\n"
        let s = stars(log)
        XCTAssertEqual(s.count, 1)
        XCTAssertEqual(s.first?.index, 0)
        XCTAssertEqual(s.first?.entry, 2)
    }

    func testTieIsNotARecord() {
        let log = "12/1/26\nPush\nBench-135-8/\n\n12/3/26\nPush\nBench-135-8/\n"
        XCTAssertTrue(stars(log).isEmpty)
    }

    func testOnlyOneStarPerSessionAndOlderRecordsStay() {
        let log = """
        12/1/26
        Push
        Bench-135-8/

        12/3/26
        Push
        Bench-140-8/145-8/150-8/

        12/5/26
        Push
        Bench-155-8/
        """
        let s = stars(log)
        XCTAssertEqual(s.count, 2)
        // Middle session: only the highest set (150, index 2).
        XCTAssertEqual(s.first?.entry, 1)
        XCTAssertEqual(s.first?.index, 2)
        // Later record does not erase the older one.
        XCTAssertEqual(s.last?.entry, 2)
    }

    func testNewBestsAgreeWithStars() {
        let log = "12/1/26\nPush\nBench-135-8/\n\n12/15/26\nPush\nBench-145-8/140-8/\n"
        let doc = parseDoc(log)
        var c = DateComponents(); c.year = 2026; c.month = 12; c.day = 15; c.hour = 12
        let now = Calendar.current.date(from: c)!
        let bests = newBests(doc, defaultSettings, now)
        XCTAssertEqual(bests.count, 1)
        XCTAssertEqual(bests.first?.set.reps, 8)
        XCTAssertEqual(bests.first?.set, SetInput(weight: .number(145), reps: 8))
    }
}
