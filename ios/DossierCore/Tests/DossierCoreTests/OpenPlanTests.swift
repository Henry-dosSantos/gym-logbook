import Foundation
import XCTest
@testable import DossierCore

final class OpenPlanTests: XCTestCase {
    private let day = DayDate(year: 2026, month: 12, day: 28)
    private let sets = [SetInput(weight: .number(225), reps: 8), SetInput(weight: .number(225), reps: 8), SetInput(weight: nil, reps: 8)]

    private func again<T: Codable>(_ value: T) throws -> T {
        try JSONDecoder().decode(T.self, from: JSONEncoder().encode(value))
    }

    func testComesBackAsItWas() throws {
        let plan = PlannedWorkout(date: day, dayName: "Full body",
                                  exercises: [PlannedExercise(name: "Barbell Row", sets: sets, rpes: [8])])
        let open = OpenPlan(used: day, plan: plan, exercise: 0, set: 0)
        XCTAssertEqual(try again(open), open)
        let closed = OpenPlan(used: day, plan: plan)
        XCTAssertEqual(try again(closed), closed)
    }

    func testComesBackOnlyThatDay() {
        func open(_ planned: DayDate) -> OpenPlan {
            OpenPlan(used: day, plan: PlannedWorkout(date: planned, dayName: "Push", exercises: []))
        }
        XCTAssertTrue(open(day).comesBack(on: day))
        XCTAssertTrue(open(day.adding(days: 3)).comesBack(on: day))
        XCTAssertFalse(open(day.adding(days: 3)).comesBack(on: day.adding(days: 1)))
        XCTAssertFalse(open(day.adding(days: -1)).comesBack(on: day))
    }

    func testPlannedRPE() throws {
        var row = PlannedExercise(name: "Barbell Row", sets: sets, rpes: [8, nil, 9.5, 10])
        XCTAssertEqual(row.targets, [8, nil, 9.5])
        XCTAssertEqual(try again(row), row)
        // Fewer or more sets than when it was given.
        row.sets.removeLast()
        XCTAssertNil(row.rpe(2))
        XCTAssertEqual(row.targets, [8, nil])
        row.sets += [sets[0], sets[0]]
        XCTAssertNil(row.rpe(3))
        // None is the same as never given, so a plan like the suggestion is still one.
        XCTAssertEqual(PlannedExercise(name: "Barbell Row", sets: sets, rpes: [nil, nil, nil]), PlannedExercise(name: "Barbell Row", sets: sets))
        XCTAssertEqual(PlannedExercise(name: "Barbell Row", sets: sets).targets, [])
    }

    func testPlansWithoutRPEReadAsBefore() throws {
        let old = #"{"name":"Barbell Row","sets":[{"weight":225,"reps":8}]}"#
        let row = try JSONDecoder().decode(PlannedExercise.self, from: Data(old.utf8))
        XCTAssertNil(row.rpes)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(row), as: UTF8.self).contains("rpes"))
        // Unreadable targets never cost the plan.
        let odd = #"{"name":"Barbell Row","sets":[{"weight":225,"reps":8}],"rpes":"8"}"#
        XCTAssertEqual(try JSONDecoder().decode(PlannedExercise.self, from: Data(odd.utf8)), row)
    }

    func testRPEKeepsAPlanOfItsOwn() {
        let same = [PlannedExercise(name: "Barbell Row", sets: sets)]
        var own = same
        own[0].aim(at: [8, 8, 8])
        let plans = [day: PlannedWorkout(date: day, dayName: "Pull", exercises: own, chosen: true)]
        XCTAssertEqual(plansWithoutCopies(plans, from: day) { _ in same }, plans)
    }
}
