import XCTest
@testable import DossierCore

// Walks and runs recorded by an Apple Watch: which are offered, how they are written, and that none reaches iCloud.

final class RecordedBoutTests: XCTestCase {
    private func walk(_ id: String, _ day: Int, minutes: Double = 32.4, meters: Double? = 2600) -> RecordedBout {
        RecordedBout(id: id, start: local(2026, 12, day, 17), activity: .walk, place: .outdoor, minutes: minutes, meters: meters)
    }
    private let now = local(2026, 12, 25, 20)

    func testEntry() {
        let entry = walk("A", 25).entry(metric: false)
        XCTAssertEqual(entry.summary, "1.6 mi \u{00B7} 32 min")
        XCTAssertEqual(CardioEntry.read(entry.logText), entry)
        XCTAssertEqual(walk("A", 25).entry(metric: true).distance, 2.6)
        XCTAssertNil(walk("A", 25, meters: 10).entry(metric: false).distanceUnit)
        XCTAssertEqual(walk("A", 25, minutes: 0.2).entry(metric: false).minutes, 1)
    }

    func testOffersOnlyWhatIsNotLogged() {
        let bouts = [walk("A", 23), walk("B", 24), walk("C", 25)]
        XCTAssertEqual(boutsToOffer(bouts, parseDoc(""), now).map(\.id), ["C", "B", "A"])
        // B was added from the Watch, A typed by hand, two minutes off.
        let typed = CardioEntry(activity: .walk, place: .indoor, minutes: 30)
        let log = "12/23/26\nCardio\n\(typed.logText)\n\n12/24/26\nCardio\n\(walk("B", 24).entry(metric: false).logText)\n"
        XCTAssertEqual(boutsToOffer(bouts, parseDoc(log), now).map(\.id), ["C"])
        let place = recordedBout(parseDoc(log), id: "B")
        XCTAssertEqual(place?.entry, 1)
        XCTAssertEqual(place?.bout, 0)
        XCTAssertNil(recordedBout(parseDoc(log), id: "C"))
    }

    func testNothingFromHealthGoesToICloud() {
        let line = walk("B", 24).entry(metric: false).logText
        let hand = CardioEntry(activity: .walk, place: .indoor, minutes: 30).logText
        let log = "12/22/26\nLegs\nSquat-405-5/\n\(line)\n\(hand)\n\n12/24/26\nCardio\n\(line)\n\n12/25/26\nPush\nBench-185-5/\n"
        XCTAssertEqual(logForICloud(log), "12/22/26\nLegs\nSquat-405-5/\n\(hand)\n\n12/25/26\nPush\nBench-185-5/\n")
        XCTAssertEqual(logForICloud(logForICloud(log)), logForICloud(log))
        XCTAssertEqual(logForICloud("12/24/26\nCardio\n\(line)\n"), "")
        let plain = "12/15/26\nLegs\nSquat-405-5/\n"
        XCTAssertEqual(logForICloud(plain), plain)
    }
}
