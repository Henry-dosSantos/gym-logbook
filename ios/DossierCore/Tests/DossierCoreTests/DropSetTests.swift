import XCTest
@testable import DossierCore

/// A drop belongs to its set: written in the set's brackets, shown under it, and never a set of its own.
final class DropSetTests: XCTestCase {
    private let now = local(2026, 12, 28, 18)
    private let plain = "12/21/26\nPush\nBench-230-9/230-8/230-8/\n\n12/28/26\nPush\nBench-230-9/235-8/\n"
    private func lb(_ w: Double, _ reps: Int) -> SetInput { SetInput(weight: .number(w), reps: reps) }

    private func bench(_ text: String, entry: Int = 1) -> TodayExercise {
        exercisesOf(parseDoc(text).entries[entry], defaultSettings).first { $0.key == "bench" }!
    }

    func testWrittenInTheBracketsOfItsSet() {
        let once = addDrop(plain, entry: 1, "Bench", 1, lb(185, 7), defaultSettings)
        XCTAssertEqual(once, plain.replacingOccurrences(of: "235-8/", with: "235-8 (drop 185-7)/"))
        let twice = addDrop(once, entry: 1, "Bench", 1, lb(145, 6), defaultSettings)
        XCTAssertEqual(twice, plain.replacingOccurrences(of: "235-8/", with: "235-8 (drop 185-7, 145-6)/"))
        XCTAssertEqual(bench(twice).sets.map(\.drops), [[], [lb(185, 7), lb(145, 6)]])
        XCTAssertEqual(bench(twice).sets.map(\.plain), bench(plain).sets)
        // No words of anyone's.
        XCTAssertEqual(bench(twice).setNotes, [])
    }

    func testRPEAndNoteKeepTheDropsAndTheyKeepThem() {
        var text = addDrop(plain, entry: 1, "Bench", 1, lb(185, 7), defaultSettings)
        text = setSetNote(text, entry: 1, "Bench", 1, "paused; slow", defaultSettings)
        text = setSetRPE(text, entry: 1, "Bench", 1, 8, defaultSettings)
        XCTAssertTrue(text.hasSuffix("235-8 (@8; drop 185-7; paused; slow)/\n"), text)
        XCTAssertEqual(bench(text).setNote(1), "paused; slow")
        XCTAssertEqual(bench(text).rpe(1), 8)
        text = addDrop(text, entry: 1, "Bench", 1, lb(145, 6), defaultSettings)
        text = setSetNote(text, entry: 1, "Bench", 1, "", defaultSettings)
        text = setSetRPE(text, entry: 1, "Bench", 1, nil, defaultSettings)
        XCTAssertTrue(text.hasSuffix("235-8 (drop 185-7, 145-6)/\n"), text)
    }

    func testChangedAndDeleted() {
        var text = addDrop(plain, entry: 1, "Bench", 0, lb(185, 7), defaultSettings)
        text = addDrop(text, entry: 1, "Bench", 0, lb(145, 6), defaultSettings)
        XCTAssertEqual(bench(editDrop(text, entry: 1, "Bench", 0, at: 0, lb(190, 5), defaultSettings)).sets[0].drops,
                       [lb(190, 5), lb(145, 6)])
        XCTAssertEqual(editDrop(text, entry: 1, "Bench", 0, at: 4, nil, defaultSettings), text)
        text = editDrop(text, entry: 1, "Bench", 0, at: 1, nil, defaultSettings)
        // The set itself changes, its drop stays; deleted, the drop goes with it.
        let edited = editSet(text, entry: 1, "Bench", 0, lb(225, 9), defaultSettings)
        XCTAssertTrue(edited.contains("Bench-225-9 (drop 185-7)/235-8/"), edited)
        XCTAssertEqual(editSet(text, entry: 1, "Bench", 0, nil, defaultSettings), plain.replacingOccurrences(of: "\nBench-230-9/235", with: "\nBench-235"))
        XCTAssertEqual(editDrop(text, entry: 1, "Bench", 0, at: 0, nil, defaultSettings), plain)
    }

    func testEveryKindOfDropComesBack() {
        for drop in [lb(185, 7), SetInput(weight: nil, reps: 12), SetInput(weight: .number(60), pair: true, count: 8.5),
                     SetInput(weight: .max, reps: 6), SetInput(weight: .number(95), reps: 0, failure: true),
                     SetInput(weight: nil, reps: 0, failure: true), SetInput(weight: .number(25), measure: .seconds(30)),
                     SetInput(weight: .band(Band(color: nil, thickness: .medium)!), reps: 10)] {
            let text = addDrop(plain, entry: 1, "Bench", 1, drop, defaultSettings)
            XCTAssertEqual(bench(text).sets[1].drops, [drop], text)
            XCTAssertTrue(parseDoc(text).lines.allSatisfy(\.flags.isEmpty))
        }
    }

    func testOtherWordsStayWords() {
        for note in ["dropped the bar", "drop 12", "drop 3x8", "drop", "drop 185-7, easy", "drop in reps", "last drop 185-7"] {
            let text = plain.replacingOccurrences(of: "235-8/", with: "235-8 (\(note))/")
            XCTAssertEqual(bench(text).sets[1].drops, [], note)
            XCTAssertEqual(bench(text).setNote(1), note)
        }
        let typed = plain.replacingOccurrences(of: "235-8/", with: "235-8 (Drop set 185-7)/")
        XCTAssertEqual(bench(typed).sets[1].drops, [lb(185, 7)])
    }

    /// A log with drops gives the same targets, records, goals and charts as one without.
    func testNothingCountsThem() {
        var text = plain
        for i in 0..<3 { text = addDrop(text, entry: 0, "Bench", i, lb(300, 20), defaultSettings) }
        for i in 0..<2 { text = addDrop(text, entry: 1, "Bench", i, lb(300, 20), defaultSettings) }
        let a = parseDoc(plain), b = parseDoc(text), today = bench(plain).sets
        XCTAssertEqual(targetSets(a, defaultSettings, "Bench", now), targetSets(b, defaultSettings, "Bench", now))
        XCTAssertEqual(heaviest(a, defaultSettings, "Bench"), heaviest(b, defaultSettings, "Bench"))
        for effort in Effort.allCases {
            for count in 0...2 {
                func next(_ doc: Doc, _ sets: [SetInput]) -> [SetInput?] {
                    let done = Array(sets.prefix(count))
                    return [prefill(doc, defaultSettings, "Bench", today: done, now, effort: effort),
                            predictedNextSet(doc, defaultSettings, "Bench", today: done, now, effort: effort)]
                }
                XCTAssertEqual(next(a, today), next(b, bench(text).sets))
            }
        }
        XCTAssertEqual(bestReps(a, defaultSettings, "Bench", at: lb(230, 1)), bestReps(b, defaultSettings, "Bench", at: lb(230, 1)))
        XCTAssertEqual(lastTime(b, defaultSettings, "Bench", now)?.sets.map(\.plain), lastTime(a, defaultSettings, "Bench", now)?.sets)
        XCTAssertEqual(lastTime(b, defaultSettings, "Bench", now)?.sets.first?.drops, [lb(300, 20)])
        XCTAssertEqual(PlannedExercise(name: "Bench", sets: bench(text).sets).sets, today)
    }

    func testSuggested() {
        func next(_ set: SetInput, last: SetInput? = nil, step: Double = 5, assisted: Bool = false, top: Double? = nil) -> SetInput {
            DropSet.suggested(after: set, last: last, step: step, assisted: assisted, top: top)
        }
        XCTAssertEqual(next(lb(230, 9)), lb(185, 7))
        var dropped = lb(230, 9)
        dropped.drops = [lb(185, 7)]
        XCTAssertEqual(next(dropped), lb(150, 6))
        // Last time's drop, at the same weight only.
        var before = lb(230, 10)
        before.drops = [lb(170, 12)]
        XCTAssertEqual(next(lb(230, 9), last: before), lb(170, 12))
        XCTAssertEqual(next(lb(235, 9), last: before), lb(190, 7))
        XCTAssertEqual(next(dropped, last: before), lb(150, 6))
        XCTAssertEqual(next(lb(10, 1)), lb(5, 1))
        XCTAssertEqual(next(lb(5, 1)), lb(5, 1))
        XCTAssertEqual(next(lb(60, 8), step: 2.5, assisted: true), lb(75, 6))
        XCTAssertEqual(next(SetInput(weight: .max, reps: 10), top: 200), lb(160, 8))
        XCTAssertEqual(next(SetInput(weight: .max, reps: 10)), SetInput(weight: .max, reps: 8))
        XCTAssertEqual(next(SetInput(weight: .number(100), reps: 0, failure: true)), SetInput(weight: .number(80), reps: 0, failure: true))
        let band = Band(color: nil, thickness: .medium)!
        XCTAssertEqual(next(SetInput(weight: .band(band), reps: 10)).weight, .band(band.stepped(-1)))
    }

    func testSuggestedWithoutAWeightAndForATime() {
        func next(_ set: SetInput, last: SetInput? = nil) -> SetInput {
            DropSet.suggested(after: set, last: last, step: 5, assisted: false, top: nil)
        }
        func sec(_ n: Double, _ w: Double? = nil) -> SetInput { SetInput(weight: w.map(Weight.number), measure: .seconds(n)) }
        let pullups = SetInput(weight: nil, reps: 10)
        XCTAssertEqual(next(pullups), SetInput(weight: nil, reps: 8))
        XCTAssertEqual(next(SetInput(weight: nil, reps: 1)), SetInput(weight: nil, reps: 1))
        XCTAssertEqual(next(sec(60)), sec(50))
        XCTAssertEqual(next(sec(5)), sec(5))
        XCTAssertEqual(next(sec(3)), sec(3))
        XCTAssertEqual(next(sec(60, 50)), sec(50, 40))
        XCTAssertEqual(next(SetInput(weight: .number(100), measure: .distance(40, "m"))),
                       SetInput(weight: .number(80), measure: .distance(40, "m")))
        XCTAssertEqual(next(SetInput(weight: nil, measure: .distance(40, "m"))), SetInput(weight: nil, measure: .distance(35, "m")))
        // Last time's drop, not when that set counted something else.
        var before = pullups
        before.drops = [SetInput(weight: nil, reps: 4)]
        XCTAssertEqual(next(pullups, last: before), SetInput(weight: nil, reps: 4))
        XCTAssertEqual(next(sec(60), last: before), sec(50))
    }

    func testWarmupLeavesItBehind() {
        let text = addDrop(plain, entry: 1, "Bench", 1, lb(185, 7), defaultSettings)
        XCTAssertEqual(makeWarmup(text, entry: 1, "Bench", 1, defaultSettings), makeWarmup(plain, entry: 1, "Bench", 1, defaultSettings))
    }

    func testFromTheWatchNeverTwice() {
        let ticket = WatchTicket(date: DayDate(year: 2026, month: 12, day: 28), session: 1, day: "Push", exercise: "Bench",
                                 set: lb(185, 7), drop: 1)
        guard case let .logged(out) = logFromWatch(plain, ticket, number: 2, defaultSettings, now) else { return XCTFail() }
        XCTAssertEqual(out, addDrop(plain, entry: 1, "Bench", 1, lb(185, 7), defaultSettings))
        XCTAssertEqual(logFromWatch(out, ticket, number: 2, defaultSettings, now), .already)
        // Its set is gone: the lift is kept as a set.
        guard case let .logged(alone) = logFromWatch(plain, ticket, number: 3, defaultSettings, now) else { return XCTFail() }
        XCTAssertEqual(bench(alone).sets.count, 3)
        let old = try? JSONDecoder().decode(WatchTicket.self, from: JSONEncoder().encode(WatchTicket(
            date: ticket.date, session: 1, day: nil, exercise: "Bench", set: lb(185, 7))))
        XCTAssertNil(old?.drop)
        XCTAssertNotNil(old)
    }

    func testSpreadsheetAndBack() throws {
        var text = addDrop(plain, entry: 1, "Bench", 1, lb(185, 7), defaultSettings)
        text = addDrop(text, entry: 1, "Bench", 1, lb(145, 6), defaultSettings)
        let rows = spreadsheetRows(parseDoc(text), defaultSettings, now, scale: WeightScale(from: "lb", to: "lb"))
        XCTAssertEqual(rows.map(\.type), [nil, nil, nil, nil, nil, "Drop set", "Drop set"])
        XCTAssertEqual(rows.suffix(3).map(\.set), [2, 2, 2])
        guard case let .csv(sheet)? = readXlsx(spreadsheetExport(parseDoc(text), defaultSettings, now)) else { return XCTFail("not a table") }
        let back = parseDoc(try XCTUnwrap(convertCSV(sheet, units: "lb")).log)
        XCTAssertEqual(back.entries.map { exercisesOf($0, defaultSettings).map(\.sets) },
                       parseDoc(text).entries.map { exercisesOf($0, defaultSettings).map(\.sets) })
        let csv = "Date,Workout,Exercise,Set,Weight (lb),Reps,Set type\n2026-12-28,Push,Bench,1,235,8,\n"
            + "2026-12-28,Push,Bench,1,185,7,Drop set\n2026-12-28,Push,Bench,1,145,6,dropset\n2026-12-28,Push,Row,1,100,8,dropset\n"
        XCTAssertEqual(try XCTUnwrap(convertCSV(csv, units: "lb")).log, "12/28/26\nPush\nBench-235-8 (drop 185-7; drop 145-6)/\nRow-100-8/\n")
        XCTAssertEqual(bench(try XCTUnwrap(convertCSV(csv, units: "lb")).log, entry: 0).sets[0].drops, [lb(185, 7), lb(145, 6)])
    }

    func testReadableExportSaysThem() {
        let text = addDrop(plain, entry: 1, "Bench", 1, lb(185, 7), defaultSettings)
        XCTAssertTrue(readableExport(parseDoc(text), defaultSettings, now).contains("235×8 (drop set: 185×7)"))
    }

    func testShownInAnotherUnit() {
        var set = lb(220, 5)
        set.drops = [lb(110, 8)]
        let kg = WeightScale(from: "lb", to: "kg").set(set)
        XCTAssertEqual(kg.drops.first?.weight?.value ?? 0, 49.9, accuracy: 0.01)
    }

    func testNoteWithADrop() {
        let line = "12/28/26\nPush\nBench-100-9 (drop 80-7; paused)/\n"
        let kept = readNote(line, now, style: NoteStyle(units: "lb", dayFirst: false, decimalComma: false), storeIn: "lb")
        XCTAssertEqual(kept.days(now).first?.rows, [.exercise(name: "Bench", sets: ["100 × 9 ↓ 80 × 7"], notes: ["paused"])])
        let kg = readNote(line, now, style: NoteStyle(units: "kg", dayFirst: false, decimalComma: false), storeIn: "lb")
        let set = bench(kg.log, entry: 0).sets[0]
        XCTAssertEqual(set.weight?.value ?? 0, 220.46, accuracy: 0.01)
        XCTAssertEqual(set.drops.first?.weight?.value ?? 0, 176.37, accuracy: 0.01)
    }
}
