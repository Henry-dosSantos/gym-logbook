import Foundation
import XCTest
@testable import DossierCore

/// A change is read on from the version of the log before it, and answers about earlier workouts are kept. After any
/// change, everything has to be what reading the whole log again gives: here after thousands of random ones.
final class ReadOnTests: XCTestCase {
    private var random = SplitMix(seed: 1)

    private struct SplitMix: RandomNumberGenerator {
        var seed: UInt64
        mutating func next() -> UInt64 {
            seed &+= 0x9E37_79B9_7F4A_7C15
            var z = seed
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    // MARK: What is compared

    private func describe(_ line: Line) -> String {
        "\(line.n) \(line.from) \(line.to) \(line.byte) \(line.kind) \(line.text.debugDescription) \(String(describing: line.month)) "
            + "\(String(describing: line.day)) \(String(describing: line.year)) \(String(describing: line.rest)) \(line.session) "
            + "\(String(describing: line.name)) \(line.inherited) \(String(describing: line.sets)) \(String(describing: line.shorthand)) "
            + "\(String(describing: line.setsText)) \(line.flags) \(line.warmup) \(line.counts) \(line.usable) \(line.cardio?.logText ?? "")"
    }

    private func describe(_ entry: Entry) -> String {
        "\(entry.index) \(entry.dateLine.n) \(entry.month) \(entry.day) \(String(describing: entry.dayLine?.n)) \(String(describing: entry.dayRaw)) "
            + "\(String(describing: entry.dayKey)) \(entry.lines.map(\.n)) \(entry.counting.map(\.n)) \(entry.tags) \(String(describing: entry.trio))"
    }

    private func describe(_ sessions: [Session]) -> [String] {
        sessions.map { "\($0.entry.index) \($0.sets) \($0.setsText)" }
    }

    /// Everything about the text itself.
    private func compareReading(_ a: Doc, _ b: Doc, _ step: String) {
        XCTAssertEqual(a.lines.count, b.lines.count, step)
        XCTAssertEqual(a.year, b.year, step)
        XCTAssertEqual(a.flags, b.flags, step)
        XCTAssertEqual(a.entries.count, b.entries.count, step)
        for (x, y) in zip(a.lines, b.lines) where describe(x) != describe(y) { return XCTFail("\(step): \(describe(x))\nis \(describe(y))") }
        for (x, y) in zip(a.entries, b.entries) where describe(x) != describe(y) { return XCTFail("\(step): \(describe(x))\nis \(describe(y))") }
    }

    /// What the app works out from it.
    private func compareAnswers(_ a: Doc, _ b: Doc, _ now: Date, _ settings: Settings, _ step: String) {
        let aliases = settings.aliases, count = b.entries.count
        let names = exerciseList(b, aliases)
        XCTAssertEqual(exerciseList(a, aliases), names, step)
        for before in Set([count, max(0, count - 1), count / 2]) {
            let x = spellingIndex(a, before, aliases), y = spellingIndex(b, before, aliases)
            XCTAssertEqual(x.known, y.known, step)
            XCTAssertEqual(x.latest, y.latest, step)
            XCTAssertEqual(x.order, y.order, step)
            XCTAssertEqual(rankDayTypes(a, before, "push", ""), rankDayTypes(b, before, "push", ""), step)
        }
        for name in names.map(\.name).shuffled(using: &random).prefix(4) {
            let key = exerciseKey(name, aliases)
            for before in [count, max(0, count - 1)] {
                XCTAssertEqual(describe(sessionsOf(a, key, before, aliases, true)), describe(sessionsOf(b, key, before, aliases, true)), step)
                XCTAssertEqual(describe(sessionsOf(a, key, before, aliases, false)), describe(sessionsOf(b, key, before, aliases, false)), step)
                for place in [Place.gym, .home] {
                    XCTAssertEqual(describe(referenceSessions(a, key, before, aliases, place: place)),
                                   describe(referenceSessions(b, key, before, aliases, place: place)), step)
                }
                XCTAssertEqual(measuredLastTime(a, key, before, aliases), measuredLastTime(b, key, before, aliases), step)
            }
            let done = [SetInput(weight: .number(100), reps: 8)]
            for today in [[], done] {
                XCTAssertEqual(prefill(a, settings, name, today: today, now), prefill(b, settings, name, today: today, now), step)
                XCTAssertEqual(predictedNextSet(a, settings, name, today: today, now), predictedNextSet(b, settings, name, today: today, now), step)
            }
            XCTAssertEqual(weightStep(a, settings, name), weightStep(b, settings, name), step)
            XCTAssertEqual(heaviest(a, settings, name), heaviest(b, settings, name), step)
            XCTAssertEqual(supportsEach(name, doc: a, settings), supportsEach(name, doc: b, settings), step)
            for place in [nil, Place.home] {
                XCTAssertEqual(progressPoints(a, settings, key, now, place: place), progressPoints(b, settings, key, now, place: place), step)
                XCTAssertEqual(chartedPoints(a, settings, key, now, place: place), chartedPoints(b, settings, key, now, place: place), step)
            }
            XCTAssertEqual(repsPoints(a, settings, key, now), repsPoints(b, settings, key, now), step)
            XCTAssertEqual(exerciseHistory(a, settings, key, now), exerciseHistory(b, settings, key, now), step)
        }
        XCTAssertEqual(todayState(a, settings, now), todayState(b, settings, now), step)
        XCTAssertEqual(entryDays(a, now), entryDays(b, now), step)
        XCTAssertEqual(workoutDays(a, settings, now), workoutDays(b, settings, now), step)
        XCTAssertEqual(dayChoices(a), dayChoices(b), step)
        let schedule = inferSchedule(b, settings, now)
        XCTAssertEqual(inferSchedule(a, settings, now), schedule, step)
        XCTAssertEqual(weeklyGuess(a, now), weeklyGuess(b, now), step)
        XCTAssertEqual(weekStrip(a, settings, schedule, now), weekStrip(b, settings, schedule, now), step)
        XCTAssertEqual(rotationCycle(a, split: ["Push", "Legs"]), rotationCycle(b, split: ["Push", "Legs"]), step)
        XCTAssertEqual(rotationCycle(a, split: nil), rotationCycle(b, split: nil), step)
        for day in ["push", "legs"] {
            for place in [Place.gym, .home] {
                XCTAssertEqual(upNext(a, settings, now, dayKey: day, place: place), upNext(b, settings, now, dayKey: day, place: place), step)
                XCTAssertEqual(usualExercises(a, settings, now, dayKey: day, place: place), usualExercises(b, settings, now, dayKey: day, place: place), step)
                XCTAssertEqual(routine(a, settings, dayKey: day, before: count, place: place),
                               routine(b, settings, dayKey: day, before: count, place: place), step)
            }
            XCTAssertEqual(typicalSessionSize(a, settings, now, dayKey: day), typicalSessionSize(b, settings, now, dayKey: day), step)
        }
        XCTAssertEqual(recordStars(a, settings), recordStars(b, settings), step)
        XCTAssertEqual(customPlaces(a), customPlaces(b), step)
        XCTAssertEqual(entryDates(a, now), entryDates(b, now), step)
        XCTAssertEqual(progressList(a, settings, now), progressList(b, settings, now), step)
        let planned = [DayDate(now).adding(days: 1): PlannedWorkout(date: DayDate(now).adding(days: 1), dayName: "Push",
                                                                    exercises: [PlannedExercise(name: "Bench", sets: [])])]
        XCTAssertEqual(plansFollowingSchedule(planned, schedule, a, now), plansFollowingSchedule(planned, schedule, b, now), step)
    }

    // MARK: The random log

    private let exercises = ["Bench", "Bench press", "Squat", "Db curls", "Pull ups", "Plank", "Deadlift", "Assisted dips", "Caf\u{E9} rows",
                             "Curl (cable)", "Push", "21s"]
    private let days = ["Push", "Pull", "Legs", "Upper (light)", "Push (home)", "Core class", "Heavy push - exam", "Bench", ""]

    private func anySet() -> SetInput {
        switch Int.random(in: 0..<8, using: &random) {
        case 0: return SetInput(weight: nil, reps: Int.random(in: 1...20, using: &random))
        case 1: return SetInput(weight: .number(95), reps: 0, failure: true)
        case 2: return SetInput(weight: .max, reps: 4)
        case 3: return SetInput(weight: nil, measure: .seconds(60))
        default:
            return SetInput(weight: .number(Double(Int.random(in: 4...60, using: &random)) * 5), pair: Bool.random(using: &random),
                            count: Double(Int.random(in: 2...30, using: &random)) / 2)
        }
    }

    private func startingLog(_ workouts: Int, years: Bool) -> String {
        var out = Bool.random(using: &random) ? "2026\n" : "Bench-100-5/\nsome words\n"
        var date = DayDate(year: 2026, month: 12, day: 24).adding(days: -workouts * 2)
        for _ in 0..<workouts {
            date = date.adding(days: Int.random(in: 0...3, using: &random))
            out += years ? date.logText : "\(date.month)/\(date.day)"
            out += "\n" + days.randomElement(using: &random)! + "\n"
            for _ in 0..<Int.random(in: 0...5, using: &random) {
                out += exercises.randomElement(using: &random)! + (Int.random(in: 0..<6, using: &random) == 0 ? " (warm-up)-" : "-")
                    + (0..<Int.random(in: 1...4, using: &random)).map { _ in anySet().logText + "/" }.joined() + "\n"
            }
            if Bool.random(using: &random) { out += "Note: fine \u{2013} good\n" }
            if Bool.random(using: &random) { out += "\n" }
        }
        return out
    }

    /// One change: mostly what a tap does, now and then anything a text editor could do.
    private func change(_ text: String, _ now: inout Date, _ settings: Settings) -> (String, String) {
        let doc = parseDoc(text), count = doc.entries.count
        let name = exercises.randomElement(using: &random)!
        // Mostly one of the last workouts.
        let entry = count == 0 ? 0 : max(0, count - 1 - (Bool.random(using: &random) ? 0 : Int.random(in: 0..<min(count, 12), using: &random)))
        switch Int.random(in: 0..<23, using: &random) {
        case 0...5: return ("log", logSet(text, name, anySet(), settings, now))
        case 6: return ("undo", undoSet(text, name, settings, now))
        case 7: return ("warm-up", logWarmup(text, name, anySet(), settings, now))
        case 8: return ("log old", logSet(text, entry: entry, name, anySet(), settings))
        case 9: return ("edit", editSet(text, entry: entry, name, 0, Bool.random(using: &random) ? nil : anySet(), settings))
        case 10: return ("delete exercise", deleteExercise(text, entry: entry, name, settings))
        case 11: return ("delete workout", deleteWorkout(text, entry: entry))
        case 12, 13:
            now = now.addingTimeInterval(86_400 * Double(Int.random(in: 0...2, using: &random)))
            return ("start", startSession(text, days.randomElement(using: &random)!, now))
        case 14: return ("note", setWorkoutNote(text, ["", "Good", "12/2", "Push"].randomElement(using: &random)!, now))
        case 15: return ("day", setDay(text, days.randomElement(using: &random)!, now))
        case 16: return ("rename workout", count == 0 ? text : renameWorkout(text, entry: entry, to: days.randomElement(using: &random)!))
        case 17: return ("rename exercise", renameExercise(text, from: name, to: exercises.randomElement(using: &random)!, settings))
        case 18:
            let date = DayDate(now).adding(days: -Int.random(in: 0...20, using: &random))
            return ("past day", insertWorkout(text, on: date, dayName: "Push", [PlannedExercise(name: name, sets: [anySet()])], now))
        case 19: return ("effort", setEffort(text, Effort.allCases.randomElement(using: &random)!, now))
        case 20:
            let date = DayDate(now).adding(days: -Int.random(in: 0...20, using: &random))
            return ("move", moveWorkout(text, entry: entry, to: date, now)?.text ?? text)
        default:
            // Anything at all, anywhere near the end.
            var units = Array(text.unicodeScalars)
            let at = max(0, units.count - Int.random(in: 0...min(units.count, 400), using: &random))
            if Bool.random(using: &random) {
                units.removeSubrange(at..<min(units.count, at + Int.random(in: 0...30, using: &random)))
            } else {
                let piece = ["\n", "\r\n", "12/2\n", "\n1/5/27\nPull\n", "Push", "-", "/", "(", "e\u{301}", "\u{1F4AA}", "\n\n", "Squat-100-5/\n",
                             "Superset:\n", "2026"].randomElement(using: &random)!
                units.insert(contentsOf: piece.unicodeScalars, at: at)
            }
            return ("typing", String(String.UnicodeScalarView(units)))
        }
    }

    func testAnyChangeReadsAsTheWholeLogDoes() {
        for seed in 1...9 {
            random = SplitMix(seed: UInt64(seed))
            var now = local(2026, 12, 25, 18)
            let settings = seed % 2 == 0 ? defaultSettings : Settings(aliases: [["bench", "bench press"], ["squat", "back squat"]])
            var text = startingLog(seed % 3 == 0 ? 3 : 40, years: seed % 4 != 0)
            var past = [text]
            for step in 0..<150 {
                var what = "undone", next = past.randomElement(using: &random)!
                if Int.random(in: 0..<10, using: &random) > 0 { (what, next) = change(text, &now, settings) }
                text = next
                past = past.suffix(4) + [text]
                let kept = parseDoc(text), whole = readDoc(text), at = "seed \(seed), step \(step), \(what)"
                XCTAssertEqual(kept.text, text)
                compareReading(kept, whole, at)
                if step % 5 == 0 || what == "undone" { compareAnswers(kept, whole, now, settings, at) }
                if testRun!.failureCount > 0 { return print("LOG\n" + text) }
            }
        }
    }

    /// A workout anywhere in a long log is taken to another day: the text is what taking it out and writing it in again
    /// gives, and everything worked out before the change that is kept still holds.
    func testAWorkoutMovedAnywhereInALongLog() {
        for seed in 1...4 {
            random = SplitMix(seed: UInt64(seed + 50))
            let now = local(2026, 12, 25, 18), settings = defaultSettings
            var text = startingLog(300, years: seed % 2 == 0)
            for step in 0..<12 {
                let doc = parseDoc(text), entry = Int.random(in: 0..<doc.entries.count, using: &random)
                compareAnswers(doc, readDoc(text), now, settings, "seed \(seed), before step \(step)")
                let day = entryDays(doc, now)[entry]
                let to = min(DayDate(now), day.adding(days: Int.random(in: 1...40, using: &random) * (Bool.random(using: &random) ? 1 : -1)))
                let moved = moveWorkout(text, entry: entry, to: to, now), plain = movedInTwoSteps(text, entry, to, now)
                XCTAssertEqual(moved?.text, plain?.text, "seed \(seed), step \(step), \(entry) to \(to)")
                XCTAssertEqual(moved?.entry, plain?.entry)
                guard let moved else { continue }
                XCTAssertEqual(moved.text.filter { !$0.isWhitespace }.count - text.filter { !$0.isWhitespace }.count,
                               parseDoc(moved.text).entries[moved.entry].dateLine.text.filter { !$0.isWhitespace }.count
                                   - doc.entries[entry].dateLine.text.filter { !$0.isWhitespace }.count, "nothing else is lost")
                text = moved.text
                compareReading(parseDoc(text), readDoc(text), "seed \(seed), step \(step)")
                compareAnswers(parseDoc(text), readDoc(text), now, settings, "seed \(seed), step \(step)")
                if testRun!.failureCount > 0 { return }
            }
        }
    }

    /// The plain way: out of the log, the rest read again, and in where it belongs.
    private func movedInTwoSteps(_ text: String, _ index: Int, _ date: DayDate, _ now: Date) -> (text: String, entry: Int)? {
        let doc = readDoc(text), entry = doc.entries[index]
        guard entryDays(doc, now)[index] != date else { return nil }
        let last = entry.lines.last(where: { $0.kind != .blank }) ?? entry.dateLine
        let body = text.jsSlice(entry.dateLine.to, max(entry.dateLine.to, last.to))
        let without = deleteWorkout(text, entry: index), others = readDoc(without), days = entryDays(others, now)
        let same = days.indices.filter { days[$0] == date }
        let session = same.isEmpty ? 1 : same.map { others.entries[$0].session }.max()! + 1
        let block = date.logText + (entry.dateLine.rest.map { $0.isEmpty ? "" : " " + $0 } ?? "") + (session > 1 ? " #\(session)" : "") + body
        let next = same.last.map { $0 + 1 } ?? days.firstIndex { $0 > date } ?? days.count
        if next < days.count {
            let at = others.entries[next].dateLine.from
            return (without.jsSlice(0, at) + block + "\n\n" + without.jsSlice(at), next)
        }
        return (without.jsTrimEnd() + "\n\n" + block + "\n", days.count)
    }

    /// The records so far are kept at every 128th workout: a change just before one, or just after, counts from there on.
    func testARecordInAnOldWorkoutCountsForThoseAfterIt() {
        let day = DayDate(year: 2026, month: 1, day: 1)
        var text = (0..<300).map { "\(day.adding(days: $0).logText)\nPush\nBench-\(100 + $0 / 3)-5/\n" }.joined(separator: "\n")
        _ = recordStars(parseDoc(text), defaultSettings)
        for entry in [290, 256, 255, 254, 200, 129, 128, 127, 126, 5, 0] {
            for weight in [900.0, 50] {
                text = editSet(text, entry: entry, "Bench", 0, SetInput(weight: .number(weight), reps: 5), defaultSettings)
                XCTAssertEqual(recordStars(parseDoc(text), defaultSettings), recordStars(readDoc(text), defaultSettings), "\(entry) \(weight)")
            }
        }
    }

    /// Without this, the first test would pass by reading everything again each time.
    func testASetLoggedTodayReadsTodayOnly() {
        random = SplitMix(seed: 5)
        let now = local(2026, 12, 25, 18)
        let text = startSession(startingLog(60, years: true) + "Superset:\n", "Push", now)
        let before = parseDoc(text)
        let after = parseDoc(logSet(text, "Bench", SetInput(weight: .number(100), reps: 5), defaultSettings, now))
        XCTAssertEqual(after.entries.count, before.entries.count)
        for (a, b) in zip(before.entries, after.entries).dropLast() { XCTAssertTrue(a === b) }
        XCTAssertFalse(before.entries.last === after.entries.last)
        XCTAssertFalse(before.sameLog(as: after))
    }
}
