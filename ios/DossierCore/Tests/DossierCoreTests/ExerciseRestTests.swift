import XCTest
@testable import DossierCore

final class ExerciseRestTests: XCTestCase {
    func testMainLifts() {
        for name in ["Bench Press", "Incline bench", "Incline DB", "Squat", "Hack Squat", "Bulgarian split squat", "Deadlift", "RDLs",
                     "Leg press", "Overhead press", "OHP", "DB Shoulder Press", "Barbell row", "Seated cable rows", "T-Bar Row",
                     "Pull ups", "WP weighted pull-ups", "Chin ups", "Lat Pulldown", "Dips", "Tricep dips",
                     "Close grip bench press", "Push ups", "Walking lunges", "Hip thrust", "Power clean", "Hang clean"] {
            XCTAssertTrue(isMainLift(name), name)
        }
    }

    func testSmallerLifts() {
        for name in ["Barbell curl", "Curl bench", "Leg curl", "Leg extension", "Lateral raises", "Cable fly", "Pec deck",
                     "Tricep pushdowns", "Tricep press", "Rope pressdown", "French press", "Skull crushers", "Overhead tricep extension",
                     "Straight arm pulldown", "Face pulls", "Rear delt row", "Shrugs", "Calf press", "Seated calf raises",
                     "Hip abduction", "Plank", "Squat hold", "Cable crunch", "Decline sit ups", "Pallof press", "Back extension",
                     "Wrist curls", "Something new", ""] {
            XCTAssertFalse(isMainLift(name), name)
        }
    }

    func testMainLiftsRestLonger() {
        XCTAssertEqual(ExerciseRest.usual("bench press", base: 90), 120)
        XCTAssertEqual(ExerciseRest.usual("hammer curl", base: 90), 90)
        // Its usual rest is nothing to keep; the one of smaller lifts is.
        XCTAssertEqual(ExerciseRest.keeping(120, for: "bench press", in: ["bench press": 180], usual: 120), [:])
        XCTAssertEqual(ExerciseRest.keeping(90, for: "bench press", in: [:], usual: 120), ["bench press": 90])
    }

    func testStepsAreQuarterMinutesWithinTheRange() {
        XCTAssertEqual(ExerciseRest.stepped(90, up: true), 105)
        XCTAssertEqual(ExerciseRest.stepped(100, up: true), 105)
        XCTAssertEqual(ExerciseRest.stepped(100, up: false), 90)
        XCTAssertEqual(ExerciseRest.stepped(15, up: false), 15)
        XCTAssertEqual(ExerciseRest.stepped(1800, up: true), 1800)
    }

    func testTheLongestRestOfARound() {
        let round = ExerciseRest.longest([(name: "Curls", seconds: 90), (name: "Bench", seconds: 120)])
        XCTAssertEqual(round?.name, "Bench")
        XCTAssertEqual(round?.seconds, 120)
        XCTAssertEqual(round?.others, 90)
        // As long as each other: the one logged last, which comes first.
        XCTAssertEqual(ExerciseRest.longest([(name: "Curls", seconds: 90), (name: "Raises", seconds: 90)])?.name, "Curls")
        XCTAssertEqual(ExerciseRest.longest([(name: "Curls", seconds: 90)])?.others, 0)
        XCTAssertNil(ExerciseRest.longest([]))
    }
}
