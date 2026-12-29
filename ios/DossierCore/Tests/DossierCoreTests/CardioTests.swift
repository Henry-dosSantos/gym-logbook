import XCTest
@testable import DossierCore

final class CardioTests: XCTestCase {
    func testBackdatedWalkAndUndoRepeatedWalk() {
        let walk = CardioEntry(activity: .walk, place: .indoor, minutes: 24, incline: 6, speed: 3, speedUnit: "mph")
        let later = "12/15/26\nLegs\nSquat-405-5/405-4/\n"
        let day = DayDate(now).adding(days: -1)
        let first = insertWorkout(later, on: day, dayName: "Cardio", [], now, cardio: [walk])
        let second = insertWorkout(first, on: day, dayName: "Cardio", [], now, cardio: [walk])
        let doc = parseDoc(second)
        XCTAssertEqual(workoutDays(doc, defaultSettings, now).count, 2)
        XCTAssertEqual(cardioEntries(doc.entries[0]), [walk, walk])
        XCTAssertEqual(deleteCardio(second, entry: 0, bout: 1), first)
        XCTAssertEqual(deleteCardio(second, entry: 1, bout: 0), second)
        XCTAssertTrue(second.hasSuffix(later))
    }

    func testClassLogsAsItsOwnWorkout() {
        let cls = CardioEntry(activity: .solidCore, place: .indoor, minutes: 50, classType: "S 50 · Full body", startTime: "18:00")
        let fresh = logClass("", cls, day: "[solidcore]", now)
        let one = parseDoc(fresh).entries
        XCTAssertEqual(one.count, 1)
        XCTAssertEqual(one[0].dayRaw, "[solidcore]")
        XCTAssertEqual(cardioEntries(one[0]), [cls])
        // After lifting today it is the next session, not a line in the lifting day.
        let after = parseDoc(logClass(startDay("", "Push", now) + "Bench-135-5/\n", cls, day: "Solid Core", now)).entries
        XCTAssertEqual(after.count, 2)
        XCTAssertEqual(after[1].session, 2)
        XCTAssertEqual(after[1].dayRaw, "Solid Core")
        XCTAssertEqual(cardioEntries(after[1]).first?.startTime, "18:00")
        XCTAssertEqual(cardioEntries(after[1]), [cls])
        XCTAssertTrue(cardioEntries(after[0]).isEmpty)
        // A started, empty class day takes the line.
        let started = parseDoc(logClass(startDay("", "Solid Core", now), cls, day: "Solid Core", now)).entries
        XCTAssertEqual(started.count, 1)
        XCTAssertEqual(cardioEntries(started[0]), [cls])
    }

    func testSportIsLoggedByNameAndIsNoLift() {
        let roll = CardioEntry(activity: .other, place: .indoor, minutes: 90, sport: "BJJ")
        let alone = logCardio("", roll, now)
        let entry = parseDoc(alone).entries[0]
        XCTAssertEqual(entry.dayRaw, "BJJ")
        XCTAssertEqual(cardioEntries(entry), [roll])
        XCTAssertEqual(roll.name, "BJJ")
        XCTAssertEqual(roll.summary, "90 min")
        XCTAssertTrue(countingLines(entry).isEmpty)
        // The log alone says what it is.
        XCTAssertTrue(isSport("bjj"))
        XCTAssertTrue(isActivityDay("BJJ"))
        XCTAssertEqual(cardioSpec("BJJ")?.activity, .other)
        XCTAssertNil(cardioSpec("Bench Press"))
        // The second one gets the same name.
        XCTAssertEqual(parseDoc(logCardio("", roll, now)).entries[0].dayRaw, "BJJ")
        // During a lifting day it is a line of that day.
        let push = parseDoc(logCardio(startDay("", "Push", now) + "Bench-135-5/\n", roll, now)).entries
        XCTAssertEqual(push.count, 1)
        XCTAssertEqual(push[0].dayRaw, "Push")
        XCTAssertEqual(countingLines(push[0]).count, 1)
    }

    func testSportNamesThatDontFitAWorkout() {
        func day(_ sport: String) -> String? {
            parseDoc(logCardio("", CardioEntry(activity: .other, place: .indoor, minutes: 60, sport: sport), now)).entries[0].dayRaw
        }
        XCTAssertEqual(day("Jiu-Jitsu"), "Jiu Jitsu")
        // Would read as a day of lifting legs.
        XCTAssertEqual(day("Leg day"), "Cardio")
    }

    func testWalkAfterLiftingIsReversible() {
        let lift = "12/15/26\nPush\nBench-405-5/405-4/\n"
        let walk = CardioEntry(activity: .walk, place: .indoor, minutes: 20)
        let mixed = logCardio(lift, walk, now)
        XCTAssertEqual(deleteCardio(mixed, entry: 0, bout: 0), lift)
        XCTAssertEqual(todayState(parseDoc(mixed), defaultSettings, now).setCount, 2)
        XCTAssertTrue(isCardioDay("Cardio day"))
        XCTAssertFalse(isCardioDay("Upper"))
    }

    func testMilePaceRoundTrip() {
        let run = CardioEntry(activity: .jog, place: .indoor, minutes: 23, milePaceSeconds: 495)
        XCTAssertEqual(CardioEntry.read(run.logText), run)
        XCTAssertEqual(run.summary, "8:15 min/mi · 23 min")
        XCTAssertNil(run.paceSeconds)
    }

    func testKmPaceRoundTripAndOldLinesRead() {
        let run = CardioEntry(activity: .walk, place: .indoor, minutes: 30, kmPaceSeconds: 600)
        XCTAssertEqual(CardioEntry.read(run.logText), run)
        XCTAssertEqual(run.summary, "10:00 min/km · 30 min")
        // A line written before the field existed still reads, with no km pace.
        let old = CardioEntry.read("{cardio}{\"activity\":\"walk\",\"minutes\":20,\"place\":\"indoor\"}")
        XCTAssertNil(old?.kmPaceSeconds)
        XCTAssertEqual(old?.minutes, 20)
    }

    private let now = local(2026, 12, 15, 9)

    func testOldLogDecodesWithoutCardio() {
        let text = "12/1/26\nPush\nBench-100-5/90-8/\n"
        let doc = parseDoc(text)
        XCTAssertEqual(doc.entries.count, 1)
        XCTAssertNil(doc.lines.first { $0.kind == .cardio })
        let sets = exercisesOf(doc.entries[0], defaultSettings)
        XCTAssertEqual(sets.map(\.name), ["Bench"])
        XCTAssertEqual(sets.first?.sets.map(\.reps), [5, 8])
        XCTAssertTrue(cardioEntries(doc.entries[0]).isEmpty)
    }

    func testRoundTripAndOptionalFields() throws {
        let full = CardioEntry(activity: .walk, place: .outdoor, minutes: 20, incline: 6, speed: 3.5,
                               speedUnit: "mph", distance: 2)
        let text = logCardio("", full, now)
        let back = try XCTUnwrap(parseDoc(text).lines.compactMap(\.cardio).first)
        XCTAssertEqual(back, full)
        XCTAssertEqual(back.summary, "Incline 6% · 3.5 mph · 2 mi · 20 min")

        let json = #"{"activity":"row","place":"indoor","minutes":15}"#
        let sparse = try JSONDecoder().decode(CardioEntry.self, from: Data(json.utf8))
        XCTAssertEqual(sparse.activity, .row)
        XCTAssertEqual(sparse.minutes, 15)
        XCTAssertNil(sparse.incline)
        XCTAssertNil(sparse.speed)
        XCTAssertNil(sparse.paceSeconds)
        XCTAssertNil(sparse.distance)
        XCTAssertNil(sparse.resistance)
        XCTAssertNil(sparse.cadence)
    }

    func testCardioIsExcludedFromRecordsAndPredictions() {
        let walk = CardioEntry(activity: .walk, place: .indoor, minutes: 20, incline: 6, speed: 3.5, speedUnit: "mph")
        let strength = """
        12/1/26
        Push
        Bench-100-5/

        12/8/26
        Push
        Bench-110-5/
        """
        let log = strength + "\n" + walk.logText + "\n"
        let doc = parseDoc(log)
        let plain = parseDoc(strength)
        XCTAssertEqual(exercisesOf(doc.entries[1], defaultSettings).map(\.name), ["Bench"])
        XCTAssertEqual(cardioEntries(doc.entries[1]).map(\.name), ["Indoor Walk"])
        XCTAssertEqual(recordStars(doc, defaultSettings), recordStars(plain, defaultSettings))
        XCTAssertEqual(progressList(doc, defaultSettings, now).map(\.name), ["Bench"])
        XCTAssertEqual(predictedSets(doc, defaultSettings, "Bench", now),
                       predictedSets(plain, defaultSettings, "Bench", now))
    }

    func testNamesAndPlaces() {
        XCTAssertEqual(cardioCatalog.count, 14)
        XCTAssertEqual(cardioSpec("Indoor Walk")?.activity, .walk)
        XCTAssertEqual(cardioSpec("outdoor jog")?.place, .outdoor)
        XCTAssertEqual(cardioSpec("Indoor Other cardio")?.activity, .other)
        XCTAssertNil(cardioSpec("Bench Press"))
        XCTAssertNil(cardioSpec("Barbell Row"))
    }

    func testCardioOnlyWorkoutAppearsInHistory() throws {
        let walk = CardioEntry(activity: .walk, place: .indoor, minutes: 20)
        let doc = parseDoc(logCardio("", walk, now))
        let history = workoutDays(doc, defaultSettings, now)
        XCTAssertEqual(history.count, 1)
        let day = try XCTUnwrap(history.first)
        XCTAssertEqual(day.dayName, "Cardio")
        XCTAssertTrue(day.exercises.isEmpty)
        XCTAssertEqual(cardioEntries(doc.entries[day.entry]), [walk])
    }

    func testBoutInTheOtherUnits() {
        let walk = CardioEntry(activity: .walk, place: .indoor, minutes: 30, incline: 3, speed: 3.4, speedUnit: "mph")
        XCTAssertEqual(walk.inUnits(metric: false), walk)
        XCTAssertEqual(walk.inUnits(metric: true).summary, "Incline 3% · 5.5 km/h · 30 min")
        let run = CardioEntry(activity: .jog, place: .outdoor, minutes: 25, distance: 5, distanceUnit: "km", kmPaceSeconds: 300)
        XCTAssertEqual(run.inUnits(metric: true), run)
        let miles = run.inUnits(metric: false)
        XCTAssertEqual(miles.milePaceSeconds, 483)
        XCTAssertNil(miles.kmPaceSeconds)
        XCTAssertEqual(miles.distance, 3.1)
        XCTAssertEqual(miles.distanceUnit, "mi")
        // Lines from before units were written are miles.
        XCTAssertEqual(CardioEntry(activity: .walk, place: .indoor, minutes: 10, speed: 3).inUnits(metric: false).speed, 3)
    }

    func testPaceSummary() {
        let row = CardioEntry(activity: .row, place: .indoor, minutes: 20, distance: 5000, distanceUnit: "m",
                              paceSeconds: 125)
        XCTAssertEqual(row.summary, "2:05 /500 m · 5000 m · 20 min")
    }

    func testClassRoundTripNamesItsOwnWorkout() {
        let pilates = CardioEntry(activity: .pilates, place: .indoor, minutes: 50, classType: "Reformer Flow", level: "1.5")
        XCTAssertEqual(CardioEntry.read(pilates.logText), pilates)
        XCTAssertEqual(pilates.name, "Pilates")
        XCTAssertEqual(pilates.summary, "Reformer Flow · Level 1.5 · 50 min")
        let core = CardioEntry(activity: .solidCore, place: .indoor, minutes: 30, classType: "P 30 · Core + lower")
        XCTAssertEqual(core.summary, "P 30 · Core + lower · 30 min")
        // Logged from Home with nothing started, the workout is named after the class.
        let text = logCardio("", core, now)
        XCTAssertEqual(parseDoc(text).entries.first?.dayRaw, "Core class")
        XCTAssertEqual(cardioEntries(parseDoc(text).entries[0]), [core])
        XCTAssertEqual(CardioEntry(activity: .pilates, place: .indoor, minutes: 50, level: "All levels").summary,
                       "All levels · 50 min")
    }

    func testClassNamesAndCatalog() {
        XCTAssertEqual(classActivity("Solid Core"), .solidCore)
        XCTAssertEqual(classActivity("[solidcore]"), .solidCore)
        XCTAssertEqual(classActivity("Core class"), .solidCore)
        XCTAssertNil(classActivity("Core"))
        XCTAssertEqual(classActivity("Pilates day"), .pilates)
        XCTAssertNil(classActivity("Push"))
        XCTAssertTrue(isActivityDay("Pilates"))
        XCTAssertTrue(isActivityDay("Cardio"))
        XCTAssertFalse(isCardioDay("Pilates"))
        XCTAssertEqual(cardioSpec("pilates")?.activity, .pilates)
        XCTAssertFalse(cardioCatalog.contains("Pilates"))
        XCTAssertFalse(cardioCatalog.contains { $0.contains("Core class") })
        XCTAssertEqual(cardioCatalog.count, 14)
        XCTAssertEqual(solidCoreClasses.filter { $0.minutes == 30 }.count, 3)
        XCTAssertEqual(solidCoreClasses.count, 11)
        // No studio brand names ship in the lists.
        XCTAssertFalse((solidCoreClasses + pilatesClasses).contains { $0.name.range(of: #"[A-Za-z]\d"#, options: .regularExpression) != nil || $0.name.contains(":") })
        XCTAssertEqual(studioClasses(.walk), [])
    }

    func testHeartRateRoundTripAndSummary() {
        let pilates = CardioEntry(activity: .pilates, place: .indoor, minutes: 50, classType: "Reformer Flow",
                                  avgHeartRate: 128, maxHeartRate: 161)
        XCTAssertEqual(CardioEntry.read(pilates.logText), pilates)
        XCTAssertEqual(pilates.summary, "Reformer Flow \u{00B7} 128 bpm avg, 161 max \u{00B7} 50 min")
        // A line from before heart rate existed still reads, with none.
        let old = CardioEntry.read(#"{cardio}{"activity":"walk","minutes":20,"place":"indoor"}"#)
        XCTAssertNotNil(old)
        XCTAssertNil(old?.avgHeartRate)
        XCTAssertEqual(CardioEntry.heartRateText(avg: nil, max: 150), "150 bpm max")
        XCTAssertNil(CardioEntry.heartRateText(avg: nil, max: nil))
    }

    func testHeartRateStaysOutOfOffDeviceCopies() {
        let pilates = CardioEntry(activity: .pilates, place: .indoor, minutes: 50, classType: "Reformer Flow",
                                  avgHeartRate: 128, maxHeartRate: 161)
            .with(ClassHeart(average: 128, highest: 161, zones: [HeartZone(from: nil, seconds: 600), HeartZone(from: 131, seconds: 900)]))
        let walk = CardioEntry(activity: .walk, place: .indoor, minutes: 20, incline: 6)
        let log = "12/15/26\nPilates\n\(pilates.logText)\n\(walk.logText)\nBench-185-5/\n"
        let copy = CardioEntry.withoutHeartRate(log)
        XCTAssertTrue(log.contains("heartRateZones"))
        XCTAssertFalse(copy.contains("eartRate"))
        // Zones alone go too.
        var zones = pilates
        zones.avgHeartRate = nil
        zones.maxHeartRate = nil
        XCTAssertFalse(logForICloud("12/15/26\nPilates\n\(zones.logText)\n").contains("eartRate"))
        let bare = CardioEntry(activity: .pilates, place: .indoor, minutes: 50, classType: "Reformer Flow")
        XCTAssertEqual(copy, "12/15/26\nPilates\n\(bare.logText)\n\(walk.logText)\nBench-185-5/\n")
        // Nothing to take off: the very same text comes back.
        XCTAssertEqual(CardioEntry.withoutHeartRate(copy), copy)
        let plain = "12/15/26\nLegs\nSquat-405-5/\n"
        XCTAssertEqual(CardioEntry.withoutHeartRate(plain), plain)
    }

    func testAPaceIsReadWithOrWithoutItsColon() {
        for (text, seconds) in [("8:30", 510), ("830", 510), ("1015", 615), ("8", 480), ("12", 720), ("8:", 480), ("8:05", 485),
                                ("805", 485), ("0830", 510), ("100", 60), ("575", 575), ("90", 90), ("12345", 3600)] {
            XCTAssertEqual(CardioEntry.typedPace(text, most: 3600), seconds, text)
        }
        // The split of a rower: 500 m in about two minutes.
        for (text, seconds) in [("2:00", 120), ("200", 120), ("2", 120), ("145", 105), ("120", 80), ("55", 55), ("3000", 600)] {
            XCTAssertEqual(CardioEntry.typedPace(text, most: 600), seconds, text)
        }
        for text in ["", "0", "0:00", "000", "1:75", ":", ":30", "abc"] { XCTAssertNil(CardioEntry.typedPace(text, most: 3600), text) }
        // The number on the tile typed over with itself changes nothing, colon or not.
        for seconds in stride(from: 60, through: 1800, by: 1) {
            let text = CardioEntry.paceText(seconds)
            XCTAssertEqual(CardioEntry.typedPace(text, most: 3600), seconds, text)
            XCTAssertEqual(CardioEntry.typedPace(text.replacingOccurrences(of: ":", with: ""), most: 3600), seconds, text)
        }
    }
}
