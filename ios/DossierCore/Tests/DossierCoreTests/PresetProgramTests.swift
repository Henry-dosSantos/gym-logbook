import XCTest
@testable import DossierCore

final class PresetProgramTests: XCTestCase {
    private let presets: [SplitPreset] = [.pushPullLegs, .upperLower, .upperLowerAB, .fullBody, .beginner]

    func testEveryPresetDayHasExercises() {
        for split in presets {
            XCTAssertEqual(PresetProgram.days(split).map(\.day), split.days, "\(split)")
            for day in split.days {
                let names = PresetProgram.exercises(split, for: day) ?? []
                XCTAssertGreaterThanOrEqual(names.count, 4, "\(split) \(day)")
                XCTAssertEqual(Set(names.map { normName($0) }).count, names.count, "\(split) \(day) repeats a name")
            }
        }
        XCTAssertTrue(PresetProgram.days(.auto).isEmpty)
        XCTAssertTrue(PresetProgram.days(.custom).isEmpty)
    }

    /// A name of its own would be a second exercise beside the one the catalog offers.
    func testNamesComeFromTheCatalog() {
        for split in presets {
            for day in split.days {
                for name in PresetProgram.exercises(split, for: day) ?? [] {
                    XCTAssertTrue(exerciseCatalog.contains(name), "\(name) on \(split) \(day) is not in the catalog")
                }
            }
        }
    }

    func testEachExerciseFitsItsDay() {
        for split in presets {
            for (day, names) in PresetProgram.days(split) {
                for name in names {
                    XCTAssertTrue(fitsWorkoutDay(name, dayKey: normalizeDay(day).key, allowUnsorted: false),
                                  "\(name) should fit \(day)")
                }
            }
        }
    }

    func testPushPullLegsIsTheDevelopersDays() {
        XCTAssertEqual(PresetProgram.exercises(.pushPullLegs, for: "Pull"),
                       ["Lat Pulldown", "Seated Cable Row", "Hammer Curl", "Shrugs"])
        XCTAssertEqual(bodyPart("Shrugs"), .back)
    }

    func testStarterFollowsTheSplitUntilLogged() {
        let empty = parseDoc("")
        XCTAssertEqual(starterExercises(empty, dayKey: "upper a", split: .upperLowerAB),
                       PresetProgram.exercises(.upperLowerAB, for: "Upper A"))
        XCTAssertEqual(starterExercises(empty, dayKey: "push", split: .pushPullLegs),
                       PresetProgram.exercises(.pushPullLegs, for: "Push"))
        XCTAssertNil(starterExercises(empty, dayKey: "push", split: .auto))
        XCTAssertNil(starterExercises(empty, dayKey: "push", split: .upperLower))
        let done = parseDoc("12/1\nFull body\nSquat-135-5/\n")
        XCTAssertNil(starterExercises(done, dayKey: "full body", split: .fullBody))
    }
}
