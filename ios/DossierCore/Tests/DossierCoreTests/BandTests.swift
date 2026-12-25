import XCTest
@testable import DossierCore

final class BandTests: XCTestCase {
    private let settings = defaultSettings
    private let now = local(2026, 12, 25, 12)
    private let lift = "Banded Pull"
    private let red = Band(color: .red, thickness: .thick)!

    /// One workout per item, a week apart, the last one today.
    private func log(_ days: String...) -> String {
        zip(["12/11/26", "12/18/26", "12/25/26"].suffix(days.count), days).map { "\($0) Pull\n\($1)\n" }.joined(separator: "\n")
    }

    func testWordsRoundTrip() {
        for color in [nil] + BandColor.allCases.map(Optional.some) {
            for thickness in [nil] + BandThickness.allCases.map(Optional.some) {
                guard let band = Band(color: color, thickness: thickness) else {
                    XCTAssertTrue(color == nil && thickness == nil)
                    continue
                }
                XCTAssertEqual(Band(logText: band.logText), band)
                let set = SetInput(weight: .band(band), reps: 12)
                let line = parseDoc("12/25 Pull\n\(lift)-\(set.logText)/8/\n").lines[1]
                XCTAssertEqual(line.name, lift)
                XCTAssertEqual(line.sets?.compactMap { SetInput($0) }, [set, SetInput(weight: nil, reps: 8)], band.logText)
                XCTAssertEqual(line.flags, [])
            }
        }
        XCTAssertEqual(Band(logText: "Grey Band")?.color, .gray)
        XCTAssertEqual(red.title, "Red thick")
        XCTAssertEqual(Band(color: nil, thickness: .extraThin)?.phrase, "Extra thin band")
        for no in ["band", "", "red", "it band", "thick red band", "red thick bands", "red very thick band"] {
            XCTAssertNil(Band(logText: no), no)
        }
    }

    func testNamesStayWhole() {
        for name in ["Band pull-apart", "Banded face pull", "IT-band"] {
            XCTAssertEqual(parseDoc("12/25 Pull\n\(name)-red band-10/\n").lines[1].name, name)
            XCTAssertEqual(parseDoc("12/25 Pull\n\(name)-10/\n").lines[1].name, name)
        }
        // Failure, a hold, half reps and notes stand after a band as after a weight.
        let line = parseDoc("12/25 Pull\nBanded Pull (slow)-red band-failure/red band-30s/red band-8.5 (paused)/\n").lines[1]
        XCTAssertEqual(line.name, "Banded Pull")
        XCTAssertEqual(line.sets?.compactMap { SetInput.logged($0)?.logText }, ["red band-failure", "red band-30s", "red band-8.5"])
        XCTAssertEqual(lineNotes(line.text)?.sets, [nil, nil, "paused"])
        XCTAssertEqual(parseDoc("12/25 Pull\nBanded Pull-red band-10 (first)/\n").lines[1].name, "Banded Pull")
    }

    func testWhichExercises() throws {
        for name in ["Banded Pull", "Band pull-apart", "Banded face pull", "Band-assisted chin up", "Resistance band row"] {
            XCTAssertTrue(usesBand(settings, name), name)
        }
        for name in ["Bench", "Banded bench press", "Banded leg press", "IT band stretch", "Husband carry", "Cable row"] {
            XCTAssertFalse(usesBand(settings, name), name)
        }
        XCTAssertTrue(offersBand(settings, "Banded bench press"))
        XCTAssertFalse(offersBand(settings, "Bench"))
        let pounds = settingBand(settings, lift, false)
        XCTAssertFalse(usesBand(pounds, lift))
        XCTAssertTrue(offersBand(pounds, lift))
        XCTAssertFalse(usesBand(try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(pounds)), lift))
    }

    /// Sets logged in pounds before there were bands stay as they are; only the next set asks for a band.
    func testOldPoundsStay() {
        let text = log("Banded Pull-2-10/")
        let next = prefill(parseDoc(text), settings, lift, today: [SetInput(weight: .number(2), reps: 10)], now)
        XCTAssertNil(next.weight)
        let after = logSet(text, lift, SetInput(weight: .band(red), reps: 12), settings, now)
        XCTAssertTrue(after.contains("Banded Pull-2-10/red thick band-12/"), after)
        // One set changed: the other stays as written.
        XCTAssertTrue(editSet(after, lift, 0, SetInput(weight: .number(3), reps: 10), settings, now)
            .contains("Banded Pull-3-10/red thick band-12/"))
        let blue = Band(color: .blue, thickness: nil)!
        XCTAssertTrue(editSet(after, lift, 1, SetInput(weight: .band(blue), reps: 9), settings, now)
            .contains("Banded Pull-2-10/blue band-9/"))
    }

    func testNextSetKeepsTheBand() {
        let doc = parseDoc(log("Banded Pull-red thick band-10/red thick band-9/red thick band-8/", "Bench-135-5/"))
        let sets = predictedSets(doc, settings, lift, now)
        XCTAssertEqual(sets?.map(\.weight), Array(repeating: .band(red), count: 3))
        XCTAssertEqual(sets?.map(\.count), [11, 10, 9])
        XCTAssertEqual(prefill(doc, settings, lift, today: [], now).weight, .band(red))
        // Another band today goes on for the next set.
        let blue = SetInput(weight: .band(Band(color: .blue, thickness: .thin)!), reps: 12)
        XCTAssertEqual(predictedNextSet(doc, settings, lift, today: [blue], now)?.weight, blue.weight)
        XCTAssertEqual(prefill(doc, settings, lift, today: [blue], now).weight, blue.weight)
        // A light day keeps the band too.
        XCTAssertEqual(prefill(doc, settings, lift, today: [], now, effort: .light).weight, .band(red))
        // Back to pounds: the last weight, none here.
        XCTAssertNil(prefill(doc, settingBand(settings, lift, false), lift, today: [], now).weight)
    }

    func testSteps() {
        XCTAssertEqual(red.stepped(1).thickness, .extraThick)
        XCTAssertEqual(red.stepped(9).thickness, .extraThick)
        XCTAssertEqual(red.stepped(-9), Band(color: .red, thickness: .extraThin))
        XCTAssertEqual(Band(color: .red, thickness: nil)!.stepped(1).thickness, .medium)
        XCTAssertEqual(red.stepped(0), red)
    }

    func testGainsNeedTheSameBand() {
        let set = SetInput(weight: .band(red), reps: 10)
        XCTAssertEqual(setGain(SetInput(weight: .band(red), reps: 12), over: set)?.text, "+2 reps")
        XCTAssertNil(setGain(SetInput(weight: .band(red.stepped(1)), reps: 12), over: set, bodyweight: true))
        XCTAssertNil(setGain(SetInput(weight: .number(5), reps: 12), over: set, bodyweight: true))
        XCTAssertNil(setGain(SetInput(weight: nil, reps: 12), over: set, bodyweight: true))
    }

    /// Once a band was used the exercise is charted by its reps, the sets in pounds too.
    func testProgressGoesByReps() {
        let doc = parseDoc(log("Banded Pull-2-10/", "Banded Pull-red band-12/red band-11/"))
        let key = exerciseKey(lift, settings.aliases)
        XCTAssertTrue(progressPoints(doc, settings, key, now).isEmpty)
        XCTAssertTrue(chartedPoints(doc, settings, key, now).isEmpty)
        XCTAssertEqual(repsPoints(doc, settings, key, now).map(\.reps), [10, 12])
        XCTAssertEqual(exerciseFacts(doc, settings, now).first { $0.key == key }?.best?.count, 12)
        XCTAssertTrue(recordStars(doc, settings).isEmpty)
        XCTAssertEqual(progressPoints(parseDoc(log("Banded Pull-2-10/")), settings, key, now).count, 1)
    }

    func testSavedPlansAndWords() throws {
        let set = SetInput(weight: .band(red), reps: 12)
        XCTAssertEqual(try JSONDecoder().decode(SetInput.self, from: JSONEncoder().encode(set)), set)
        XCTAssertEqual(plannedSetsSummary([set, set]), "Red thick band \u{00D7} 12 \u{00B7} 2 sets")
        XCTAssertEqual(spokenSet(set), "Red thick band for 12")
        XCTAssertEqual(WeightScale(from: "lb", to: "kg").set(set), set)
    }
}
