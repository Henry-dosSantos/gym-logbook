import XCTest
@testable import DossierCore

final class LogUnitTests: XCTestCase {
    private let log = """
    12/30/26
    Push
    Bench (warm-up)-45-10/95-5/
    Bench (felt heavy)-135-8 (@8; drop 95-7; paused)/140-6.5/
    Db press-60s-8/
    Pull ups-10/9/
    Plank-60s/
    Run-30 min

    """

    func testWeightsChangeAndNothingElse() throws {
        let kg = try XCTUnwrap(logInUnits(log, from: "lb", to: "kg"))
        func sets(_ text: String) -> [[SetEntry]] { parseDoc(text).lines.compactMap(\.sets) }
        let before = sets(log).flatMap { $0 }, after = sets(kg).flatMap { $0 }
        XCTAssertEqual(before.count, after.count)
        for (a, b) in zip(before, after) {
            XCTAssertEqual(b.weight?.value ?? -1, a.weight?.value.map { $0 * 0.45359237 } ?? -1, accuracy: 0.0001)
            XCTAssertEqual([a.reps, a.seconds], [b.reps, b.seconds])
            XCTAssertEqual(a.pair, b.pair)
            XCTAssertEqual(a.drops.count, b.drops.count)
        }
        XCTAssertEqual(after.flatMap(\.drops).first?.weight?.value ?? 0, 95 * 0.45359237, accuracy: 0.0001)
        XCTAssertEqual(parseDoc(kg).lines.map(\.warmup), parseDoc(log).lines.map(\.warmup))
        for words in ["@8", "paused", "felt heavy", "Pull ups-10/9/", "Plank-60s/", "Run-30 min"] {
            XCTAssertTrue(kg.contains(words), "\(words) in \(kg)")
        }
        // Shown again in the unit it was logged in, it is the weight that was typed.
        XCTAssertEqual(WeightScale(from: "kg", to: "lb").shown(after[0].weight!.value!), 45)
    }

    func testTheSameUnitChangesNothing() {
        XCTAssertEqual(logInUnits(log, from: "lb", to: "lb"), log)
    }

    func testWhatCannotBeReadIsNotGuessed() {
        XCTAssertNil(logInUnits("12/30/26\nPush\nBench-155x3/\n", from: "lb", to: "kg"))
    }
}
