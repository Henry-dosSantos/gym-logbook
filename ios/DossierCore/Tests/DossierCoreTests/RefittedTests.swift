import XCTest
@testable import DossierCore

/// A saved plan when another effort or place is picked on Today.
final class RefittedTests: XCTestCase {
    private let now = DayDate(year: 2026, month: 12, day: 30).date()
    private let doc = parseDoc("12/28/26\nPush\nBench-200-5/200-5/180-5/\nDips-10/9/\n")

    private func set(_ w: Double?, _ reps: Int) -> SetInput { SetInput(weight: w.map { .number($0) }, reps: reps) }
    private func plan(_ sets: [SetInput], _ name: String = "Bench") -> PlannedWorkout {
        PlannedWorkout(date: DayDate(now), dayName: "Push", exercises: [PlannedExercise(name: name, sets: sets)])
    }
    private func fit(_ plan: PlannedWorkout, _ old: Effort, _ new: Effort) -> [SetInput] {
        refitted(plan, doc, defaultSettings, now, from: old, to: new).exercises[0].sets
    }
    private func suggested(_ effort: Effort, _ name: String = "Bench") -> [SetInput] {
        plannedSuggestion(doc, defaultSettings, name, now, effort: effort)
    }

    func testAsSuggestedFollowsWhole() {
        let light = fit(plan(suggested(.full)), .full, .light)
        XCTAssertEqual(light, suggested(.light))
        XCTAssertEqual(light.map(\.weight), [.number(170), .number(170)])
        XCTAssertEqual(fit(plan(light), .light, .full), suggested(.full))
        XCTAssertEqual(fit(plan(suggested(.full)), .full, .maintain).count, 2)
        XCTAssertEqual(fit(plan(suggested(.full, "Dips"), "Dips"), .full, .light).count, 1)
    }

    func testNeverDoneHasASetLess() {
        XCTAssertEqual(fit(plan(suggested(.full, "Curls"), "Curls"), .full, .light).count, 2)
    }

    func testMadeAtFullBeforeAnEasierDay() {
        XCTAssertEqual(fit(plan(suggested(.full)), .light, .maintain), suggested(.maintain))
    }

    func testTypedSetsStay() {
        var sets = suggested(.full)
        sets[0] = set(222, 3)
        let light = fit(plan(sets), .full, .light)
        XCTAssertEqual(light, [set(222, 3), suggested(.light)[1], sets[2]])
        let own = [set(300, 1), set(300, 1)]
        XCTAssertEqual(fit(plan(own), .full, .light), own)
    }
}
