import XCTest
@testable import DossierCore

final class RepBestsTests: XCTestCase {
    private let now = local(2026, 12, 20)
    private let log = """
    11/1/26
    Push
    Bench (warm-up)-400-5/
    Bench-275-6.5/225-10/

    11/8/26
    Push (home)
    Bench-315-1/275-6/290-3/

    11/15/26
    Push
    Bench-290-4/max-12/300-failure/275-6/
    Pull Up-10/8/

    11/20/26
    Push
    Incline DB-60s-10/65s-8/60-5/

    """

    private func bests(_ key: String, _ text: String? = nil, assisted: Bool = false) -> [RepBest] {
        let doc = parseDoc(text ?? log)
        return repBests(exerciseHistory(doc, defaultSettings, key, now), assisted: assisted)
    }

    func testHeaviestForAtLeastThatManyReps() {
        let b = bests("bench")
        XCTAssertEqual(b.map(\.reps), Array(1...10))
        XCTAssertEqual(b.map { $0.set.weight?.value }, [315, 290, 290, 290, 275, 275, 225, 225, 225, 225])
        // The first time a weight was done keeps the tile: 275 for 6 and more came first on Nov 1 (6.5 reps count as 6).
        XCTAssertEqual(b.map(\.entry), [1, 1, 1, 2, 0, 0, 0, 0, 0, 0])
    }

    func testOnlyAsManyAsWereDone() {
        XCTAssertEqual(bests("bench", "11/1/26\nPush\nBench-225-3/\n").map(\.reps), [1, 2, 3])
        XCTAssertEqual(bests("pull up"), [])
        XCTAssertEqual(repBests([], upTo: 0), [])
    }

    func testAssistedGoesByLeastHelp() {
        let text = "11/1/26\nPull\nAssisted Pull Ups-50-8/30-5/\n\n11/8/26\nPull\nAssisted Pull Ups-40-8/2/\n"
        let b = bests("assisted pull ups", text, assisted: true)
        XCTAssertEqual(b.map { assistance($0.set.weight) }, [0, 0, 30, 30, 30, 40, 40, 40])
    }

    func testRecentWeightsNewestFirst() {
        let doc = parseDoc(log)
        XCTAssertEqual(recentWeights(doc, defaultSettings, "Bench"), [275, 300, 290, 315, 225])
        XCTAssertEqual(recentWeights(doc, defaultSettings, "Bench", limit: 2), [275, 300])
        XCTAssertEqual(recentWeights(doc, defaultSettings, "Incline DB", pair: true), [65, 60])
        XCTAssertEqual(recentWeights(doc, defaultSettings, "Pull Up"), [])
        XCTAssertEqual(recentWeights(doc, defaultSettings, "Never Done"), [])
    }

    func testMachinesKeepToTheirPlace() {
        let text = "11/1/26\nLegs\nLeg Press-400-8/\n\n11/8/26\nLegs (home)\nLeg Press-200-8/\n"
        let doc = parseDoc(text)
        XCTAssertEqual(recentWeights(doc, defaultSettings, "Leg Press"), [400])
        XCTAssertEqual(recentWeights(doc, defaultSettings, "Leg Press", place: .home), [200])
        XCTAssertEqual(recentWeights(doc, defaultSettings, "Leg Press", place: .apartment), [200, 400])
    }

    func testShortList() {
        XCTAssertEqual(shortList(["Bench", "Incline DB", "Dips", "Skull Crushers"]), "Bench, Incline DB and 2 more")
        XCTAssertEqual(shortList(["Bench", "Dips"]), "Bench and Dips")
        XCTAssertEqual(shortList(["Bench"]), "Bench")
        XCTAssertEqual(shortList(["Single Arm Incline Dumbbell Rear Delt Rows", "Bench"]), "2 exercises")
        XCTAssertEqual(shortList(["Single Arm Incline Dumbbell Rear Delt Rows"]), "1 exercise")
        XCTAssertEqual(shortList([]), "")
    }
}
