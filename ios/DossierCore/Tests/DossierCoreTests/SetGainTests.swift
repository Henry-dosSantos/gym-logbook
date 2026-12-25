import XCTest
@testable import DossierCore

final class SetGainTests: XCTestCase {
    private func s(_ w: Double?, _ reps: Double, pair: Bool = false) -> SetInput {
        SetInput(weight: w.map { .number($0) }, pair: pair, count: reps)
    }
    private func max(_ reps: Double) -> SetInput { SetInput(weight: .max, count: reps) }

    func testRepsAndWeight() {
        XCTAssertEqual(setGain(s(290, 4), over: s(290, 3.5))?.text, "+\u{00BD} rep")
        XCTAssertEqual(setGain(s(290, 4), over: s(290, 3.5))?.spoken, "half a rep more than last time")
        XCTAssertEqual(setGain(s(275, 5), over: s(275, 3))?.text, "+2 reps")
        XCTAssertEqual(setGain(s(275, 4), over: s(275, 3))?.text, "+1 rep")
        XCTAssertEqual(setGain(s(275, 5.5), over: s(275, 4))?.text, "+1\u{00BD} reps")
        XCTAssertEqual(setGain(s(110, 5, pair: true), over: s(100, 7, pair: true))?.text, "+10 lb")
        XCTAssertEqual(setGain(s(82.5, 5), over: s(80, 5), units: "kg")?.text, "+2.5 kg")
        XCTAssertEqual(setGain(max(10), over: max(8))?.text, "+2 reps")
        XCTAssertEqual(setGain(s(nil, 12), over: s(nil, 10))?.text, "+2 reps")
    }

    func testNothingIsSaidWithoutAGain() {
        XCTAssertNil(setGain(s(40, 8), over: s(45, 3)))
        XCTAssertNil(setGain(s(45, 6), over: s(45, 6)))
        XCTAssertNil(setGain(s(45, 5), over: s(45, 6)))
        XCTAssertNil(setGain(max(10), over: s(230, 8)))
        XCTAssertNil(setGain(s(230, 8), over: max(3)))
        XCTAssertNil(setGain(s(60, 8, pair: true), over: s(50, 8)))
        XCTAssertNil(setGain(s(60, 8), over: s(nil, 8)))
        XCTAssertNil(setGain(SetInput(weight: .number(95), reps: 0, failure: true), over: s(95, 8)))
        XCTAssertNil(setGain(s(95, 8), over: SetInput(weight: .number(95), reps: 0, failure: true)))
        XCTAssertEqual(setGain(SetInput(weight: .number(100), reps: 0, failure: true), over: s(95, 8))?.text, "+5 lb")
        let plank = SetInput(weight: nil, measure: .seconds(60))
        XCTAssertNil(setGain(plank, over: s(nil, 10)))
    }

    func testBodyweightAndHelp() {
        XCTAssertEqual(setGain(s(25, 5), over: s(nil, 10), bodyweight: true)?.text, "+25 lb")
        XCTAssertNil(setGain(s(nil, 12), over: s(25, 5), bodyweight: true))
        XCTAssertEqual(setGain(s(40, 8), over: s(50, 8), assisted: true)?.text, "\u{2212}10 lb")
        XCTAssertNil(setGain(s(60, 12), over: s(50, 8), assisted: true))
        XCTAssertEqual(setGain(s(nil, 3), over: s(20, 8), assisted: true)?.text, "\u{2212}20 lb")
    }

    func testEachSetAgainstTheSameNumber() {
        let gains = setGains([s(100, 5), s(100, 6), s(100, 7)], over: [s(100, 5), s(100, 5)])
        XCTAssertEqual(gains.map { $0?.text }, [nil, "+1 rep", nil])
    }
}
