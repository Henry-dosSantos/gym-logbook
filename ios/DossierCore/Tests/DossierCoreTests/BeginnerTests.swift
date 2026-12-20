import XCTest
@testable import DossierCore

final class BeginnerTests: XCTestCase {
    func testPresetIsPushPullLegsFourByThree() {
        XCTAssertEqual(SplitPreset.beginner.days, ["Push", "Pull", "Legs"])
        XCTAssertEqual(SplitPreset.beginner.title, "Brand new lifter")
        XCTAssertEqual(BeginnerProgram.setsPerExercise, 3)
        for (_, exercises) in BeginnerProgram.days { XCTAssertEqual(exercises.count, 4) }
    }

    func testLatPulldownsInsteadOfWeightedPullUps() {
        let pull = BeginnerProgram.exercises(for: "Pull")!
        XCTAssertTrue(pull.contains { $0.lowercased().contains("pulldown") })
        XCTAssertFalse(pull.contains { $0.lowercased().contains("pull up") || $0.lowercased().contains("pull-up") })
    }

    func testEachExerciseFitsItsDay() {
        for (day, exercises) in BeginnerProgram.days {
            for name in exercises {
                XCTAssertTrue(fitsWorkoutDay(name, dayKey: normalizeDay(day).key, allowUnsorted: false),
                              "\(name) should fit \(day)")
            }
        }
    }

    func testStarterOnlyUntilTheDayIsLogged() {
        let empty = parseDoc("")
        XCTAssertEqual(starterExercises(empty, dayKey: "push"), BeginnerProgram.exercises(for: "Push"))
        XCTAssertNil(starterExercises(empty, dayKey: "arms"))
        let done = parseDoc("12/1\nPush\nBench-135-8/\n")
        XCTAssertNil(starterExercises(done, dayKey: "push"))
        XCTAssertNotNil(starterExercises(done, dayKey: "legs"))
    }

    func testEveryTipIsKept() {
        XCTAssertEqual(beginnerTips.flatMap(\.tips).count, 15)
    }
}
