import XCTest
@testable import DossierCore

/// Planks, carries, runs and second workouts from another app all end up in the log.
final class ImportEverythingTests: XCTestCase {
    private let now = local(2026, 11, 23, 10)

    private func convert(_ text: String, units: String = "lb", storeIn: String? = nil) throws -> CSVImport {
        let csv = try XCTUnwrap(convertCSV(text, units: units, storeIn: storeIn))
        let doc = parseDoc(csv.log)
        XCTAssertTrue(doc.flags.isEmpty, "\(doc.flags) in\n\(csv.log)")
        return csv
    }

    // MARK: Hevy

    func testHevyPlankRunAndCarry() throws {
        let csv = try convert("""
        title,start_time,end_time,description,exercise_title,superset_id,exercise_notes,set_index,set_type,weight_kg,reps,distance_km,duration_seconds,rpe
        Push Day,"26 Oct 2026, 07:30","26 Oct 2026, 08:35",,Bench Press (Barbell),,,0,normal,80,8,,,
        Push Day,"26 Oct 2026, 07:30","26 Oct 2026, 08:35",,Plank,,,0,normal,,,,60,
        Push Day,"26 Oct 2026, 07:30","26 Oct 2026, 08:35",,Plank,,,1,normal,10,,,45,
        Push Day,"26 Oct 2026, 07:30","26 Oct 2026, 08:35",,Farmers Walk,,,0,normal,32,,0.04,,
        Push Day,"26 Oct 2026, 07:30","26 Oct 2026, 08:35",,Treadmill,,,0,normal,,,5,1500,
        Push Day,"26 Oct 2026, 07:30","26 Oct 2026, 08:35",,Walking,,,0,normal,,,,,
        """)
        XCTAssertEqual(csv.log, """
        10/26/26
        Push Day
        Barbell Bench Press-80-8/
        Plank-60s/10-45s/
        Farmers Walk-32-40m/
        {cardio}{"activity":"jog","distance":5,"distanceUnit":"km","minutes":25,"place":"indoor"}

        """)
        XCTAssertEqual(csv.noRepsRows, 1, "nothing was done in the last row")
        XCTAssertNil(csv.assumedDistanceUnit)
        let day = try XCTUnwrap(workoutDays(parseDoc(csv.log), defaultSettings, now).first)
        XCTAssertEqual(day.exercises.map { $0.sets.map(\.repsPhrase) }, [["8 reps"], ["60 sec", "45 sec"], ["40 m"]])
    }

    func testMilesOfACarryBecomeYards() throws {
        let csv = try convert("title,start_time,exercise_title,weight_lbs,reps,distance_miles,duration_seconds\nA,2026-02-01,Farmers Walk,70,,0.025,\nA,2026-02-01,Rowing Machine,,,1.5,600\n")
        XCTAssertEqual(csv.log, "2/1/26\nA\nFarmers Walk-70-44yd/\n{cardio}{\"activity\":\"row\",\"distance\":1.5,\"distanceUnit\":\"mi\",\"minutes\":10,\"place\":\"indoor\"}\n")
    }

    // MARK: Strong

    func testStrongUnitColumnsAreRead() throws {
        let csv = try convert("""
        Date;Workout Name;Exercise Name;Set Order;Weight;Weight Unit;Reps;RPE;Distance;Distance Unit;Seconds;Notes;Workout Notes;Workout Duration
        2021-05-01 10:00:00;"Full body";"Deadlift (Barbell)";1;100;kgs;5;;;;0;"";"";1h 2m
        2021-05-01 10:00:00;"Full body";"Running";1;0;kgs;0;;5;km;1500;"";"";1h 2m
        2021-05-01 10:00:00;"Full body";"Cycling (Indoor)";1;;;;;2.4;mi.;2100;"";"";1h 2m
        """)
        XCTAssertEqual(csv.units, "kg")
        XCTAssertTrue(csv.unitKnown, "the Weight Unit column says")
        XCTAssertTrue(csv.log.contains("Barbell Deadlift-100-5/"))
        XCTAssertTrue(csv.log.contains(#"{"activity":"jog","distance":5,"distanceUnit":"km","minutes":25,"place":"outdoor"}"#), csv.log)
        XCTAssertTrue(csv.log.contains(#"{"activity":"cycling","distance":2.4,"distanceUnit":"mi","minutes":35,"place":"indoor"}"#), csv.log)
        XCTAssertNil(csv.assumedDistanceUnit)
    }

    func testRowsInTwoWeightUnitsAreBroughtToOne() throws {
        let csv = try convert("Date,Exercise Name,Set Order,Weight,Weight Unit,Reps\n2026-02-01,Bench,1,220,lbs,5\n2026-02-01,Bench,2,100,kg,5\n")
        XCTAssertEqual(csv.log, "2/1/26\nBench-220-5/220.462262-5/\n")
    }

    func testDistancesWithoutAUnit() throws {
        let head = "Date,Workout Name,Exercise Name,Set Order,Weight,Reps,Distance,Seconds\n"
        let miles = try convert(head + "2026-02-01,Cardio,Running,1,0,0,3.1,1500\n")
        XCTAssertTrue(miles.log.contains(#""distance":3.1,"distanceUnit":"mi""#))
        XCTAssertEqual(miles.assumedDistanceUnit, "mi")
        let km = try convert(head + "2026-02-01,Cardio,Running,1,0,0,5,1500\n", units: "kg")
        XCTAssertEqual(km.assumedDistanceUnit, "km")
        let meters = try convert(head + "2026-02-01,Cardio,Running,1,0,0,5000,1800\n2026-02-01,Cardio,Sled Push,1,90,0,20,15\n", units: "kg")
        XCTAssertTrue(meters.log.contains(#""distance":5,"distanceUnit":"km""#))
        XCTAssertTrue(meters.log.contains("Sled Push-90-15s (20 m)/"), meters.log)
    }

    func testCardioOfEveryKindKeepsItsName() throws {
        let head = "Date,Workout Name,Exercise Name,Set Order,Weight,Reps,Distance,Seconds\n"
        let csv = try convert(head + "2026-02-01,,Swimming,1,0,0,0,1800\n2026-02-01,,Foam Rolling,1,0,0,0,900\n2026-02-01,,Rest Timer,Rest Timer,0,0,0,900\n")
        XCTAssertTrue(csv.log.hasPrefix("2/1/26\nCardio\n"))
        XCTAssertEqual(cardioEntries(parseDoc(csv.log).entries[0]).map(\.summary), ["Swimming \u{00B7} 30 min", "Foam Rolling \u{00B7} 15 min"])
    }

    /// "Row" with reps is the lift, and a walk that is not a walk stays a set.
    func testSetsThatSoundLikeCardio() throws {
        let head = "Date,Workout Name,Exercise Name,Set Order,Weight,Reps,Distance,Seconds\n"
        let csv = try convert(head + "2026-02-01,A,Rowing (Machine),1,90,10,0,0\n2026-02-01,A,Farmers Walk,1,60,0,0,40\n2026-02-01,A,Monster Walk,1,0,0,0,30\n2026-02-01,A,Running,1,0,0,3,0\n")
        XCTAssertEqual(csv.log, "2/1/26\nA\nMachine Rowing-90-10/\nFarmers Walk-60-40s/\nMonster Walk-30s/\nRunning-3mi/\n")
    }

    // MARK: Timed and measured sets in the log

    func testMeasuresReadBackAsWritten() {
        for (set, text) in [(SetInput(weight: nil, measure: .seconds(60)), "60s"),
                            (SetInput(weight: .number(25), measure: .seconds(90)), "25-90s"),
                            (SetInput(weight: .number(70), pair: true, measure: .distance(40, "m")), "70s-40m"),
                            (SetInput(weight: nil, measure: .distance(5, "m")), "5meters"),
                            (SetInput(weight: .max, measure: .distance(0.5, "mi")), "max-0.5mi"),
                            (SetInput(weight: nil, measure: .distance(50, "yd")), "50yd"),
                            (SetInput(weight: nil, measure: .distance(100, "ft")), "100ft")] {
            XCTAssertEqual(set.logText, text)
            let doc = parseDoc("11/1/26\nA\nSled-\(text)/\n")
            XCTAssertTrue(doc.flags.isEmpty, text)
            XCTAssertEqual(exercisesOf(doc.entries[0], defaultSettings).first?.sets, [set], text)
        }
        XCTAssertEqual(parseDoc("11/1/26\nA\nPlank-2m/\n").flags.count, 1, "two minutes, most likely: still asked about")
        XCTAssertEqual(SetInput(weight: nil, measure: .seconds(150)).repsPhrase, "2 min 30 sec")
    }

    func testATimedSetCanBeFixedAndDeleted() {
        let text = "11/1/26\nA\nPlank-60s/45s (shaky)/\n"
        var set = exercisesOf(parseDoc(text).entries[0], defaultSettings)[0].sets[0]
        set.measure = set.measure?.with(75)
        XCTAssertEqual(editSet(text, entry: 0, "Plank", 0, set, defaultSettings), "11/1/26\nA\nPlank-75s/45s (shaky)/\n")
        set.count = 12
        XCTAssertEqual(editSet(text, entry: 0, "Plank", 0, set, defaultSettings), "11/1/26\nA\nPlank-12/45s (shaky)/\n")
        XCTAssertEqual(editSet(text, entry: 0, "Plank", 1, nil, defaultSettings), "11/1/26\nA\nPlank-60s/\n")
    }

    func testATimedSetSurvivesAPlan() throws {
        for set in [SetInput(weight: .number(25), measure: .seconds(60)), SetInput(weight: nil, measure: .distance(40, "yd"))] {
            XCTAssertEqual(try JSONDecoder().decode(SetInput.self, from: JSONEncoder().encode(set)), set)
        }
    }

    /// A timed set has no reps: it must not move the next target or look like a missed set.
    func testTimedSetsStayOutOfSuggestions() {
        let log = "11/20/26\nA\nSled-90-8/90-20s/90-8/\n"
        let plain = "11/20/26\nA\nSled-90-8/90-8/\n"
        for today in [[], [SetInput(weight: .number(90), reps: 8)]] {
            XCTAssertEqual(prefill(parseDoc(log), defaultSettings, "Sled", today: today, now),
                           prefill(parseDoc(plain), defaultSettings, "Sled", today: today, now))
        }
        XCTAssertFalse(missedBadly(suggested: SetInput(weight: nil, reps: 8), logged: SetInput(weight: nil, measure: .seconds(60))))
    }

    // MARK: A second workout on a day already logged

    func testAnotherWorkoutOnALoggedDayIsAdded() {
        let existing = "11/21/26\nPush\nBench-225-5/\n\n11/22/26\nPull\nRow-100-8/\n"
        let incoming = "11/21/26\nAbs\nCrunch-20-15/\n"
        let merged = mergeLogs(existing, incoming, now)
        XCTAssertEqual(merged, "11/21/26\nPush\nBench-225-5/\n\n11/21/26 #2\nAbs\nCrunch-20-15/\n\n11/22/26\nPull\nRow-100-8/\n")
        XCTAssertEqual(importCounts(existing, incoming, now).newSessions, 1)
        XCTAssertEqual(mergeLogs(merged, incoming, now), merged, "a second import adds nothing")
        XCTAssertEqual(importCounts(merged, incoming, now).newSessions, 0)
        XCTAssertTrue(mergeLogs(existing, "11/21/26 Abs\nCrunch-20-15/\n", now).contains("\n11/21/26 Abs #2\n"))
        XCTAssertEqual(parseDoc(mergeLogs(existing, "11/21/26 Abs\nCrunch-20-15/\n", now)).entries[1].dayRaw, "Abs")
    }

    func testTheSameWorkoutFromAnotherAppStaysOut() {
        let existing = "11/21/26\nPush\nBench-225-5/225-5/225-4/\nDips-12/10/\n"
        for incoming in ["11/21/26\nPush Day\nBarbell Bench Press-225-5/225-5/225-4/\nChest Dip-12/10/\n",
                         "11/21/26\nEvening Workout\nBarbell Bench Press-225-5/225-5/225-4/\nChest Dip-12/10/\n",
                         "11/21/26\nEvening Workout\nBench-225-5/225-5/225-4/\nCable fly-30-12/\n",
                         "11/21/26 #2\nPush\nBench-225-5/225-5/\n"] {
            XCTAssertEqual(mergeLogs(existing, incoming, now), existing, incoming)
        }
    }

    /// A workout changed in the app after it was imported is still that workout.
    func testAnImportedWorkoutThatWasEditedIsNotAddedAgain() {
        let file = "11/21/26\nMorning\nRow-90-8/90-8/90-7/\nCurl-30-10/\n\n11/21/26\nEvening\nBench-100-5/100-4/\nFly-20-12/\n"
        let edited = mergeLogs("", file, now).replacingOccurrences(of: "Morning", with: "Pull")
            .replacingOccurrences(of: "Row-90-8/90-8/90-7/", with: "Machine row-90-8/90-8/90-7/")
            .replacingOccurrences(of: "100-4/", with: "100-6/")
        XCTAssertEqual(mergeLogs(edited, file, now), edited)
    }

    func testOnlyTheMissingOneOfTwoIsAdded() {
        let existing = "11/21/26\nPull\nRow-100-8/\n"
        let incoming = "11/21/26\nPush\nBench-225-5/\n\n11/21/26 #2\nPull\nRow-100-8/\n"
        XCTAssertEqual(mergeLogs(existing, incoming, now), "11/21/26\nPull\nRow-100-8/\n\n11/21/26 #2\nPush\nBench-225-5/\n")
        // A marked one keeps its number when it is free, and gets the next when it is not.
        let two = "11/21/26\nPull\nRow-100-8/\n\n11/21/26 #2\nAbs\nCrunch-15/\n"
        let doc = parseDoc(mergeLogs(two, "11/21/26 #2\nLegs\nSquat-300-5/\n", now))
        XCTAssertEqual(doc.entries.map(\.session), [1, 2, 3])
        XCTAssertEqual(doc.entries.map(\.dayKey), ["pull", "abs", "legs"])
    }

    func testTwoDifferentCardioDaysOnOneDate() {
        let walk = CardioEntry(activity: .walk, place: .outdoor, minutes: 30).logText
        let swim = CardioEntry(activity: .other, place: .indoor, minutes: 40, classType: "Swimming").logText
        let merged = mergeLogs("11/21/26\nCardio\n\(walk)\n", "11/21/26\nCardio\n\(swim)\n", now)
        XCTAssertEqual(parseDoc(merged).entries.count, 2)
        XCTAssertEqual(mergeLogs(merged, "11/21/26\nCardio\n\(swim)\n", now), merged)
    }

    /// The walk that ended a lifting day is not that day.
    func testAShortWorkoutInsideABiggerOneIsItsOwn() {
        let walk = CardioEntry(activity: .walk, place: .outdoor, minutes: 25).logText
        let log = "11/21/26\nPush\nBench-300-2/290-4/280-4/\nFly-95-6/95-6/\n\(walk)\n"
        XCTAssertEqual(importCounts(log, "11/21/26\nCardio\n\(walk)\n", now).newSessions, 1)
    }

    /// The workout being logged is the log's last one, and stays it.
    func testTodaysWorkoutStaysTheOneBeingLogged() {
        let existing = "11/22/26\nPull\nRow-100-8/\n\n11/23/26\nPush\nBench-225-5/\n"
        let merged = mergeLogs(existing, "11/23/26\nAbs\nCrunch-20-15/\n", now)
        let doc = parseDoc(merged)
        XCTAssertEqual(doc.entries.map(\.dayKey), ["pull", "abs", "push"])
        XCTAssertEqual(todayEntry(doc, now)?.dayKey, "push")
        XCTAssertEqual(mergeLogs(merged, "11/23/26\nAbs\nCrunch-20-15/\n", now), merged)
    }

    /// The same kilogram file into a pound log, twice.
    func testAConvertedFileIsNotAddedTwice() throws {
        let text = "Date,Workout Name,Exercise Name,Weight,Reps\n2026-01-01,A,Bench,82.5,5\n2026-01-01,B,Squat,102.5,5\n"
        let log = try convert(text, units: "kg", storeIn: "lb").log
        let merged = mergeLogs("11/22/26\nPull\nRow-100-8/\n", log, now)
        XCTAssertEqual(parseDoc(merged).entries.count, 3)
        XCTAssertEqual(mergeLogs(merged, log, now), merged)
    }

    /// An imported plank and carry are not borrowed for another day, where they read "8 reps". On their own day they stay.
    /// A suggestion is a number of reps, so a plank or a carry is on no suggested list: it came out as "8 reps".
    func testTimedExercisesAreNotSuggested() {
        let log = "11/15/26\nPull\nRow-135-8/135-8/\n\n11/18/26\nPull\nRow-135-8/135-8/\n\n"
            + "11/21/26\nCore and carries\nPlank-60s/25-150s/\nFarmers Walk-70-40m/\nLat Pulldown-100-10/\n"
        let doc = parseDoc(log)
        let day = DayDate(year: 2026, month: 12, day: 1)
        XCTAssertEqual(upNext(doc, defaultSettings, now, dayKey: "pull"), ["Row", "Lat Pulldown"])
        XCTAssertEqual(upNext(doc, defaultSettings, now, dayKey: "core and carries").first, "Lat Pulldown")
        XCTAssertEqual(dayTemplate(doc, defaultSettings, day: "Core and carries", now, starter: nil, kept: []), ["Lat Pulldown"])
        XCTAssertEqual(suggestedWorkout(doc, defaultSettings, dayName: "Core and carries", on: day, now).exercises.map(\.name),
                       ["Lat Pulldown"])
        // Done for reps the last time: an exercise like any other again.
        let reps = parseDoc(log + "\n11/22/26\nCore and carries\nPlank-15/\n")
        XCTAssertTrue(upNext(reps, defaultSettings, now, dayKey: "pull").contains("Plank"))
        XCTAssertEqual(dayTemplate(reps, defaultSettings, day: "Core and carries", now, starter: nil, kept: []), ["Plank"])
    }

    /// Today, History and Start read these three: they must agree when the last Pull was planks alone.
    func testAPlankOnlySessionDoesNotHideTheLiftsBeforeIt() {
        let doc = parseDoc("11/15/26\nPull\nRow-135-8/135-8/\nPull ups-10/\n\n11/18/26\nPull\nPlank-60s/60s/\n")
        let day = DayDate(year: 2026, month: 12, day: 1)
        XCTAssertEqual(dayTemplate(doc, defaultSettings, day: "Pull", now, starter: nil, kept: []), ["Row", "Pull ups"])
        XCTAssertEqual(suggestedWorkout(doc, defaultSettings, dayName: "Pull", on: day, now).exercises.map(\.name), ["Row", "Pull Ups"])
        XCTAssertEqual(Set(usualExercises(doc, defaultSettings, now, dayKey: "pull")), ["Row", "Pull ups"])
    }

    func testADayOfPlanksAloneSuggestsNothingFromOtherDays() {
        let doc = parseDoc("11/15/26\nPush\nBench-135-8/\n\n11/18/26\nPush\nBench-135-8/\n\n"
            + "11/21/26\nPlanks\nPlank-60s/60s/\nSide Plank-30s/\n")
        let day = DayDate(year: 2026, month: 12, day: 1)
        XCTAssertEqual(usualExercises(doc, defaultSettings, now, dayKey: "planks"), [])
        XCTAssertEqual(dayTemplate(doc, defaultSettings, day: "Planks", now, starter: nil, kept: []), [])
        XCTAssertEqual(suggestedWorkout(doc, defaultSettings, dayName: "Planks", on: day, now).exercises, [])
        XCTAssertEqual(usualExercises(doc, defaultSettings, now, dayKey: "push"), ["Bench"])
    }
}
