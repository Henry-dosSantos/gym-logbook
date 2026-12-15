import XCTest
@testable import DossierCore

// The Lock Screen reads today's exercise, the sets actually finished, and the load for the next one.

final class WorkoutGlanceTests: XCTestCase {
    private let morning = local(2026, 11, 23, 10)
    private let early = local(2026, 11, 23, 2)

    func testLastSetAndNextFromHistory() {
        let text = """
        11/21
        Push
        Bench-225-5/205-8/

        11/23
        Push
        Bench-225-5/
        """
        let glance = workoutGlance(parseDoc(text), nil, morning)
        XCTAssertEqual(glance?.exercise, "Bench")
        XCTAssertEqual(glance?.setCount, 1)
        XCTAssertEqual(glance?.lastDetail, "225 × 5")
        XCTAssertEqual(glance?.nextTarget, "205 × 8")
    }

    func testHalfTypedNextWeightDoesNotCount() {
        let text = """
        11/23
        Push
        Bench-225-5/205
        """
        let glance = workoutGlance(parseDoc(text), nil, morning)
        XCTAssertEqual(glance?.setCount, 1)
        XCTAssertEqual(glance?.lastDetail, "225 × 5")
    }

    func testCursorPicksTheExercise() {
        let text = """
        11/23
        Push
        Bench-225-5/
        Row-135-8/
        """
        let doc = parseDoc(text)
        let bench = doc.lines.first { $0.name == "Bench" }!
        let glance = workoutGlance(doc, bench.from, morning)
        XCTAssertEqual(glance?.exercise, "Bench")
        XCTAssertEqual(glance?.setCount, 1)
    }

    func testNoExerciseYet() {
        XCTAssertNil(workoutGlance(parseDoc("11/23\nPush\n"), nil, morning))
    }

    func testYesterdayAfterFourIsNotActive() {
        XCTAssertNil(workoutGlance(parseDoc("11/22\nPush\nSquat-315-3/\n"), nil, morning))
    }

    func testYesterdayBeforeFourIsActive() {
        let glance = workoutGlance(parseDoc("11/22\nPush\nSquat-315-3/\n"), nil, early)
        XCTAssertEqual(glance?.exercise, "Squat")
        XCTAssertEqual(glance?.lastDetail, "315 × 3")
    }

    func testPairAndMax() {
        let text = """
        11/23
        Push
        Curl-60s-8/
        Raise-max-10/
        """
        let doc = parseDoc(text)
        let curl = workoutGlance(doc, doc.lines.first { $0.name == "Curl" }!.from, morning)
        XCTAssertEqual(curl?.lastDetail, "60s × 8")
        let raise = workoutGlance(doc, nil, morning)
        XCTAssertEqual(raise?.exercise, "Raise")
        XCTAssertEqual(raise?.lastDetail, "max × 10")
    }

    func testShorthandIsATargetNotACompletedSet() {
        let glance = workoutGlance(parseDoc("11/23\nPush\nCurl-3x6-8/\n"), nil, morning)
        XCTAssertEqual(glance?.setCount, 0)
        XCTAssertEqual(glance?.nextTarget, "3 × 6–8")
    }

    func testRestStartsOnANewSetAndHoldsWhileTheSetCountHolds() {
        let glance = WorkoutGlance(exercise: "Bench", setCount: 1, lastDetail: "225 × 5", nextTarget: "225 × 5")
        let start = morning
        let first = restClock(previous: nil, glance: glance, now: start, duration: 90)
        XCTAssertEqual(first?.start, start)
        XCTAssertEqual(first?.end, start.addingTimeInterval(90))

        let later = start.addingTimeInterval(20)
        let held = restClock(previous: first, glance: glance, now: later, duration: 90)
        XCTAssertEqual(held?.start, start)

        let longer = restClock(previous: first, glance: glance, now: later, duration: 120)
        XCTAssertEqual(longer?.start, start)
        XCTAssertEqual(longer?.end, start.addingTimeInterval(120))

        var next = glance
        next.setCount = 2
        let restarted = restClock(previous: first, glance: next, now: later, duration: 90)
        XCTAssertEqual(restarted?.start, later)
        XCTAssertEqual(restarted?.setCount, 2)
    }

    func testNoRestBeforeTheFirstSet() {
        let glance = WorkoutGlance(exercise: "Bench", setCount: 0, lastDetail: "", nextTarget: "225 × 5")
        XCTAssertNil(restClock(previous: nil, glance: glance, now: morning, duration: 90))
    }
}
