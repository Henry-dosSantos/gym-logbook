
import XCTest
@testable import DossierCore

final class PlannedSetsTests: XCTestCase {
    private func n(_ w: Double, _ r: Int) -> SetInput { SetInput(weight: .number(w), reps: r) }

    func testPerSetPlanRoundTrips() throws {
        let plan = PlannedWorkout(date: DayDate(year: 2026, month: 12, day: 17), dayName: "Pull", exercises: [
            PlannedExercise(name: "Rows", sets: [n(210, 2), n(185, 4), n(185, 4)]),
        ])
        let data = try JSONEncoder().encode([plan])
        let back = try JSONDecoder().decode([PlannedWorkout].self, from: data)
        XCTAssertEqual(back, [plan])
        XCTAssertEqual(back[0].exercises[0].sets.map(\.reps), [2, 4, 4])
    }

    func testOlderSingleTargetWithSetAndCountBecomesIdenticalSets() throws {
        let json = #"{"name":"Bench","set":{"weight":135,"reps":8},"count":3}"#
        let ex = try JSONDecoder().decode(PlannedExercise.self, from: Data(json.utf8))
        XCTAssertEqual(ex.sets, [n(135, 8), n(135, 8), n(135, 8)])
    }

    func testOlderFlatWeightRepsCountBecomesIdenticalSets() throws {
        let json = #"{"name":"Squat","weight":225,"reps":5,"count":2}"#
        let ex = try JSONDecoder().decode(PlannedExercise.self, from: Data(json.utf8))
        XCTAssertEqual(ex.sets, [n(225, 5), n(225, 5)])
    }

    func testCurrentShapeWithSetsIsKeptAsIs() throws {
        let json = #"{"name":"Rows","sets":[{"weight":210,"reps":2},{"weight":185,"reps":4}]}"#
        let ex = try JSONDecoder().decode(PlannedExercise.self, from: Data(json.utf8))
        XCTAssertEqual(ex.sets, [n(210, 2), n(185, 4)])
    }

    func testSummary() {
        XCTAssertEqual(plannedSetsSummary([n(210, 2), n(210, 2)]), "210 lb \u{00D7} 2 \u{00B7} 2 sets")
        XCTAssertEqual(plannedSetsSummary([n(210, 2)]), "210 lb \u{00D7} 2")
        XCTAssertEqual(plannedSetsSummary([n(210, 2), n(185, 4), n(185, 4)]), "185\u{2013}210 lb \u{00B7} 3 sets")
        XCTAssertEqual(plannedSetsSummary([n(100, 8), n(100, 6), n(100, 5)]), "100 lb \u{00D7} 5\u{2013}8 \u{00B7} 3 sets")
        XCTAssertEqual(plannedSetsSummary([SetInput(weight: nil, reps: 10), SetInput(weight: nil, reps: 10)]), "10 reps \u{00B7} 2 sets")
        XCTAssertEqual(plannedSetsSummary([]), "")
    }

    func testSuggestedPlanKeepsPerSetShape() {
        let log = "12/1/26\nPull\nRows-210-2/185-4/185-4/\n\n12/8/26\nPull\nRows-210-2/185-4/185-4/\n"
        let doc = parseDoc(log)
        let plan = suggestedWorkout(doc, defaultSettings, dayName: "Pull", on: DayDate(year: 2026, month: 12, day: 17), Date())
        let rows = plan.exercises.first { $0.name == "Rows" }
        XCTAssertEqual(rows?.sets.count, 3)
        let weights = rows?.sets.map { $0.weight } ?? []
        XCTAssertNotEqual(weights.first, weights.last, "a pyramid keeps different weights per set")
    }
}
