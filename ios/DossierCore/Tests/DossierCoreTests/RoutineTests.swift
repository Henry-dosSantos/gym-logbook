import XCTest
@testable import DossierCore

/// What a day lists (`routine`), on made-up lifters. Each string is one workout, oldest first: its exercises, and a place
/// after an @.
final class RoutineTests: XCTestCase {
    private func log(_ workouts: [String], day: String = "Push") -> Doc {
        var text = ""
        for (i, workout) in workouts.enumerated() {
            let parts = workout.components(separatedBy: "@")
            let place = parts.count > 1 ? " (\(parts[1]))" : ""
            text += "\(1 + i / 28)/\(1 + i % 28)/26\n\(day)\(place)\n"
                + parts[0].split(separator: " ").map { "\($0)-100-8/100-8/\n" }.joined() + "\n"
        }
        return parseDoc(text)
    }

    private func usual(_ workouts: [String], _ place: Place = .gym, unavailable: Set<String> = [],
                       settings: Settings = defaultSettings) -> Routine? {
        let doc = log(workouts)
        return routine(doc, settings, dayKey: "push", before: doc.entries.count, place: place, unavailable: unavailable)
    }

    private func list(_ workouts: [String], _ place: Place = .gym) -> [String] { usual(workouts, place)?.list ?? [] }

    func testNeverDoneAndTheFirstWorkoutIsTheList() {
        XCTAssertNil(usual([]))
        XCTAssertEqual(usual(["Bench Dips Flys"]), Routine(list: ["Bench", "Dips", "Flys"], extras: []))
    }

    func testSkippedOnceStaysWhereItWas() {
        XCTAssertEqual(list(["Bench Dips Flys", "Bench Dips Flys", "Bench Flys"]), ["Bench", "Dips", "Flys"])
        XCTAssertEqual(list(["Bench Dips Flys", "Bench Dips Flys", "Dips Flys"]), ["Bench", "Dips", "Flys"], "the first one")
        XCTAssertEqual(list(["Bench Dips Flys", "Bench Dips Flys", "Flys"]), ["Bench", "Dips", "Flys"], "a one-exercise day")
        XCTAssertEqual(list(["Bench Dips Flys", "Bench"]), ["Bench", "Dips", "Flys"], "only two workouts so far")
    }

    func testSkippedTwiceInARowIsOnlyOffered() {
        XCTAssertEqual(usual(["Bench Dips Flys", "Bench Dips Flys", "Bench Flys", "Bench Flys"]),
                       Routine(list: ["Bench", "Flys"], extras: ["Dips"]))
        // Not in a row: it stays.
        XCTAssertEqual(list(["Bench Dips", "Bench Dips", "Bench", "Bench Dips", "Bench"]), ["Bench", "Dips"])
    }

    func testDoneOnceIsOfferedAndTwiceInARowJoins() {
        let base = ["Bench Dips", "Bench Dips"]
        XCTAssertEqual(usual(base + ["Bench Curls Dips"]), Routine(list: ["Bench", "Dips"], extras: ["Curls"]))
        XCTAssertEqual(usual(base + ["Bench Curls Dips", "Bench Curls Dips"]),
                       Routine(list: ["Bench", "Curls", "Dips"], extras: []))
        // Off the list, it takes two in a row to come back.
        let left = base + ["Bench", "Bench"]
        XCTAssertEqual(list(left + ["Bench Dips"]), ["Bench"])
        XCTAssertEqual(list(left + ["Bench Dips", "Bench Dips"]), ["Bench", "Dips"])
    }

    func testTheOrderIsTheLatestOne() {
        XCTAssertEqual(list(["Bench Dips Flys", "Flys Bench Dips"]), ["Flys", "Bench", "Dips"])
    }

    /// Swapping one exercise for another: both show for one workout, then the new one takes its place.
    func testASwapSettlesAfterTwo() {
        let base = ["Bench Dips Flys", "Bench Dips Flys"]
        XCTAssertEqual(usual(base + ["Bench Press Flys"]), Routine(list: ["Bench", "Dips", "Flys"], extras: ["Press"]))
        XCTAssertEqual(usual(base + ["Bench Press Flys", "Bench Press Flys"]),
                       Routine(list: ["Bench", "Press", "Flys"], extras: ["Dips"]))
    }

    /// A beginner who adds something most weeks never loses what they do.
    func testABeginnerWhoKeepsAdding() {
        XCTAssertEqual(list(["Bench", "Bench Dips", "Bench Dips Flys", "Bench Dips Flys Press"]), ["Bench", "Dips", "Flys"])
    }

    /// The same main lifts with another accessory every time.
    func testRotatingExercisesStayOffTheList() {
        let r = usual(["Bench Dips Aa", "Bench Dips Bb", "Bench Dips Cc", "Bench Dips Dd", "Bench Dips Ee"])
        XCTAssertEqual(r?.list, ["Bench", "Dips"])
        XCTAssertEqual(r?.extras.count, routineExtras, "never a long row of them")
        XCTAssertEqual(r?.extras.first, "Ee", "the latest first")
    }

    func testTwoVersionsOfADayTakeTurns() {
        let a = "Bench Dips Flys", b = "Press Raises Pushdowns"
        XCTAssertEqual(list([a, b, a, b]), ["Bench", "Dips", "Flys"])
        XCTAssertEqual(list([a, b, a, b, a]), ["Press", "Raises", "Pushdowns"])
        XCTAssertEqual(usual([a, b, a, b, a])?.extras.count, 3, "the other version can be reached")
        // One lift skipped within its own version stays, and one shared by both is always there.
        XCTAssertEqual(list(["Bench Dips Flys", b, "Bench Dips Flys", b, "Bench Flys", b]), ["Bench", "Dips", "Flys"])
        XCTAssertEqual(list(["Bench Dips Core", "Press Raises Core", "Bench Dips Core", "Press Raises Core"]),
                       ["Bench", "Dips", "Core"])
    }

    func testThreeVersionsTakeTurns() {
        let a = "Bench Dips", b = "Press Raises", c = "Flys Pushdowns"
        XCTAssertEqual(list([a, b, c, a, b, c]), ["Bench", "Dips"])
        XCTAssertEqual(list([a, b, c, a, b, c, a]), ["Press", "Raises"])
    }

    /// One odd day must not make a steady lifter look like someone with two versions.
    func testAnOddDayIsNotAVersion() {
        let steady = "Bench Dips Flys Raises"
        for odd in 0..<6 {
            var workouts = Array(repeating: steady, count: 6)
            workouts[odd] = "Curls"
            XCTAssertEqual(list(workouts), ["Bench", "Dips", "Flys", "Raises"], "odd day \(odd)")
        }
    }

    func testEachPlaceHasItsOwnList() {
        let workouts = ["Bench Dips Cable", "Bench Dips Cable", "Bench Pushups@home", "Bench Pushups@home"]
        XCTAssertEqual(list(workouts), ["Bench", "Dips", "Cable"], "short days at home take nothing off the gym's")
        XCTAssertEqual(list(workouts, .home), ["Bench", "Pushups"])
        // A place not used for this day yet: the day's usual list, less what the place can't do.
        XCTAssertEqual(usual(workouts, .apartment, unavailable: ["cable", "bench"])?.list.contains("Cable"), false)
        XCTAssertEqual(list(["Bench Dips@home"]), ["Bench", "Dips"], "never done at the gym")
        XCTAssertEqual(usual(["Bench Dips@home", "Bench Dips@home"], .home, unavailable: ["dips"]),
                       Routine(list: ["Bench"], extras: []), "marked not available there")
    }

    /// Two names merged into one count as one exercise.
    func testMergedNamesCountTogether() {
        var settings = defaultSettings
        settings.aliases.append(["bench", "benchpress"])
        XCTAssertEqual(usual(["Bench Dips", "Bench Dips", "Benchpress Dips", "Benchpress Dips"], settings: settings),
                       Routine(list: ["Benchpress", "Dips"], extras: []))
    }

    func testTodayDoesNotCountUntilTomorrow() {
        let doc = log(["Bench Dips", "Bench Dips", "Bench Curls"])
        let now = local(2026, 1, 3, 12)
        XCTAssertEqual(dayTemplate(doc, defaultSettings, day: "Push", now, starter: nil, kept: []), ["Bench", "Dips"])
        XCTAssertEqual(dayExtras(doc, defaultSettings, day: "Push", now), [])
        XCTAssertEqual(dayExtras(doc, defaultSettings, day: "Push", local(2026, 1, 5, 12)), ["Curls"])
        XCTAssertEqual(dayExtras(doc, defaultSettings, day: nil, now), [])
    }

    /// Henry, Dec 26 2026: "+ Calf Raises" stood under a workout that had Seated Calf Raises in it.
    func testNothingIsOfferedThatIsThereInAnotherWay() {
        func left(_ names: [String], _ listed: [String], _ aliases: [[String]] = []) -> [String] {
            leavingOutAlike(names, listed: listed, aliases)
        }
        XCTAssertEqual(left(["Calf Raises", "Curls"], ["RDLs", "Seated Calf Raises", "Leg Extensions"]), ["Curls"])
        XCTAssertEqual(left(["Seated Calf Raises"], ["Calf Raise Machine"]), [], "both ways round")
        XCTAssertEqual(left(["Weighted Chin Ups", "Rows"], ["Chin Ups"]), ["Rows"])
        XCTAssertEqual(left(["Curls"], ["Leg Curls"]), ["Curls"], "another muscle")
        XCTAssertEqual(left(["Leg Curls"], ["Leg Extensions", "Leg Press"]), ["Leg Curls"])
        XCTAssertEqual(left(["Calf Raises"], ["Calf Raises", "Seated Calf Raises"]), ["Calf Raises"], "listed itself")
        XCTAssertEqual(left(["Rows"], ["Row"].filter { cardioSpec($0) != nil }), ["Rows"], "cardio is no lift")
        XCTAssertEqual(left(["Calf Raises"], []), ["Calf Raises"])
        // As the workout page asks it, from a log.
        let doc = parseDoc(["Seated calf raises", "Calf raises", "Seated calf raises", "Seated calf raises"].enumerated()
            .map { "1/\($0 + 1)/26\nLegs\nRDLs-405-4/\n\($1)-210-8/\n" }.joined(separator: "\n"))
        let offered = dayExtras(doc, defaultSettings, day: "Legs", local(2026, 1, 6, 12))
        XCTAssertEqual(offered, ["Calf raises"])
        XCTAssertEqual(left(offered, ["RDLs", "Seated calf raises"]), [])
    }

    func testANewDayStartsWhereTheLastWorkoutWas() {
        XCTAssertEqual(lastPlace(parseDoc("")), .gym)
        XCTAssertEqual(lastPlace(log(["Bench", "Bench@home"])), .home)
        XCTAssertEqual(lastPlace(log(["Bench@home", "Bench"])), .gym)
        XCTAssertEqual(lastPlace(parseDoc("1/1/26\nPush (home)\nBench-100-8/\n\n1/2/26\nWalk\nWalk - 20 min\n")), .home,
                       "a walk says nothing about the place")
    }
}
