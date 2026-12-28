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
            var settings = defaultSettings
            settings.aliases = aliases
            return leavingOutEnough(names, listed: listed, parseDoc(""), settings, dayKey: "legs", local(2026, 1, 6, 12))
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

    /// Workouts called `day`, a day apart from Jan 1 2026, each with these exercises.
    private func workouts(_ day: String, _ lists: [[String]]) -> Doc {
        parseDoc(lists.enumerated().map { i, names in
            "1/\(i + 1)/26\n\(day)\n" + names.map { "\($0)-100-8/\n" }.joined()
        }.joined(separator: "\n"))
    }

    /// Henry, Dec 28 2026: "ive already hit that muscle enough. goes for several exercises/muscle groups."
    func testNothingMoreIsOfferedForAMuscleThatHasEnough() {
        let now = local(2026, 1, 20, 12)
        func left(_ names: [String], _ listed: [String], _ doc: Doc, _ day: String) -> [String] {
            leavingOutEnough(names, listed: listed, doc, defaultSettings, dayKey: day, now)
        }
        // One lift each for the calves, biceps and side of the shoulders, whatever it is called.
        let legs = workouts("Legs", Array(repeating: ["RDLs", "Leg curls", "Leg press", "Calf raises"], count: 4))
        XCTAssertEqual(left(["Leg press calf raises", "Machine calf raises", "Leg curls"], ["RDLs", "Calf raises"], legs, "legs"),
                       ["Leg curls"])
        let pull = workouts("Pull", [["Chin ups", "Rows", "Hammer curls"], ["Chin ups", "Rows", "Cable curls"],
                                     ["Chin ups", "Rows", "Hammer curls"]])
        XCTAssertEqual(left(["Cable curls", "Shrugs", "Lat pulldowns"], ["Chin ups", "Rows", "Hammer curls"], pull, "pull"), ["Shrugs"])
        // Someone who does two gets two, and not a third.
        let two = workouts("Push", Array(repeating: ["Bench", "Incline DB", "Tricep pushdowns"], count: 4))
        XCTAssertEqual(left(["Incline DB", "Bench"], ["Bench"], two, "push"), ["Incline DB", "Bench"])
        XCTAssertEqual(left(["Chest flies", "Lat raises"], ["Bench", "Incline DB"], two, "push"), ["Lat raises"])
        let curls = workouts("Pull", Array(repeating: ["Rows", "Hammer curls", "Cable curls"], count: 3))
        XCTAssertEqual(left(["Cable curls", "Spider curls"], ["Rows", "Hammer curls"], curls, "pull"), ["Cable curls", "Spider curls"])
        XCTAssertEqual(left(["Spider curls"], ["Rows", "Hammer curls", "Cable curls"], curls, "pull"), [])
        // Two of one kind done together stay two.
        let pulls = workouts("Pull", Array(repeating: ["Pull ups", "Wide grip pull ups"], count: 3))
        XCTAssertEqual(left(["Wide grip pull ups"], ["Pull ups"], pulls, "pull"), ["Wide grip pull ups"])
        // A small lift is no main one. The other way round it is.
        let quads = workouts("Legs", [["Leg press"], ["Leg extensions"], ["Leg press"], ["Leg extensions"]])
        XCTAssertEqual(left(["Leg press"], ["Leg extensions"], quads, "legs"), ["Leg press"])
        XCTAssertEqual(left(["Leg extensions"], ["Leg press"], quads, "legs"), [])
        // Nothing learned yet: a flat and an incline press are two lifts.
        XCTAssertEqual(left(["Incline bench press", "Machine calf raises"], ["Bench press", "Calf raises"], parseDoc(""), "push"),
                       ["Incline bench press"])
    }

    /// Calf raises done in place of the list's machine calf raises: those are over for today.
    func testWhatWasDoneInAnotherWayIsOver() {
        let now = local(2026, 1, 20, 12)
        func over(_ open: [String], _ done: [String], _ doc: Doc, _ day: String) -> [String] {
            doneInAnotherWay(open, by: done, doc, defaultSettings, dayKey: day, now)
        }
        let legs = workouts("Legs", Array(repeating: ["RDLs", "Leg press", "Leg extensions", "Machine calf raises"], count: 4))
        XCTAssertEqual(over(["Leg press", "Machine calf raises"], ["Calf raises"], legs, "legs"), ["Machine calf raises"])
        XCTAssertEqual(over(["Machine calf raises"], ["Calf raises"], parseDoc(""), "legs"), ["Machine calf raises"])
        XCTAssertEqual(over(["Leg press"], ["Leg curls"], legs, "legs"), [], "another muscle")
        let pull = workouts("Pull", Array(repeating: ["Rows", "Hammer curls"], count: 4))
        XCTAssertEqual(over(["Rows", "Hammer curls"], ["Cable curls"], pull, "pull"), ["Hammer curls"])
        // Dips between two presses say nothing about which one they are for.
        let push = workouts("Push", Array(repeating: ["Bench", "Incline DB"], count: 4))
        XCTAssertEqual(over(["Incline DB"], ["Weighted dips"], push, "push"), [])
        let quads = workouts("Legs", Array(repeating: ["Leg press"], count: 4))
        XCTAssertEqual(over(["Leg press"], ["Leg extensions"], quads, "legs"), [], "a small lift is no main one")
        let both = workouts("Pull", [["Pull ups"], ["Pull ups", "Wide grip pull ups"], ["Pull ups", "Wide grip pull ups"], ["Pull ups"]])
        XCTAssertEqual(over(["Pull ups"], ["Wide grip pull ups"], both, "pull"), [], "done together now and then")
    }

    /// A list the app puts together itself has no two calf raises either.
    func testAWorkoutPutTogetherHasNoTwoOfAKind() {
        let doc = workouts("Legs", [["Squats", "Calf raises"], ["Squats", "Seated calf raises"], ["Squats", "Standing calf raises"]])
        let names = suggestedWorkout(doc, defaultSettings, dayName: "Lower", on: DayDate(year: 2026, month: 1, day: 20),
                                     local(2026, 1, 20, 12)).exercises.map(\.name)
        XCTAssertEqual(names.filter { $0.localizedCaseInsensitiveContains("calf") }.count, 1, "\(names)")
        XCTAssertTrue(names.contains("Squats"))
    }

    func testMusclesByName() {
        let expected: [(Muscle?, [String])] = [
            (.calves, ["Calf raises", "Leg press calf raises", "Calf extensions (each leg)", "Toe press"]),
            (.hamstrings, ["RDLs", "DB RDLs", "Lying leg curl", "Nordic curls"]), (.quads, ["Leg press", "Leg Extensions", "Squats", "Lunges"]),
            (.glutes, ["Hip thrust", "Hip abduction"]), (.chest, ["Bench", "Incline DB", "Weighted dips", "Pec deck"]),
            (.lats, ["Weighted Chin Ups", "Lat pulldown", "Close grip pull ups"]), (.upperBack, ["Underhand Rows", "T bar rows"]),
            (.traps, ["Shrugs"]), (.lowerBack, ["Deadlifts", "Back extensions"]), (.sideDelts, ["DB Lat Raises", "Upright row"]),
            (.rearDelts, ["Rear delt flies", "Reverse pec deck", "Face pulls"]), (.frontDelts, ["Overhead press", "Front raises"]),
            (.biceps, ["Hammer Curls", "EZ bar curls"]), (.forearms, ["Wrist curls", "Reverse curls"]),
            (.triceps, ["Tricep Pushdowns", "Skull crushers"]), (.abs, ["Weighted Sit Ups"]), (nil, ["Zz One", "Power clean"]),
        ]
        for (what, names) in expected { for name in names { XCTAssertEqual(muscle(name), what, name) } }
    }

    func testANewDayStartsWhereTheLastWorkoutWas() {
        XCTAssertEqual(lastPlace(parseDoc("")), .gym)
        XCTAssertEqual(lastPlace(log(["Bench", "Bench@home"])), .home)
        XCTAssertEqual(lastPlace(log(["Bench@home", "Bench"])), .gym)
        XCTAssertEqual(lastPlace(parseDoc("1/1/26\nPush (home)\nBench-100-8/\n\n1/2/26\nWalk\nWalk - 20 min\n")), .home,
                       "a walk says nothing about the place")
    }
}
