import XCTest
@testable import DossierCore

/// Names, notes, dates and numbers nobody would plan for. Each one was tried by hand once and broke something.
final class EdgeCaseTests: XCTestCase {
    let st = defaultSettings
    let now = Date(timeIntervalSince1970: 1_798_000_000)
    func probe(_ label: String, _ ok: Bool, _ info: String = "") { XCTAssertTrue(ok, "\(label) \(info.debugDescription)") }

    func testNames() {
        let names = ["Curl (cable)", "21s", "100s", "Max", "T\u{2013}bar row", "T\u{2014}bar", "Superset", "Superset press", "Bench 5x5", "5x5 Bench", "3 way raise", "7 8 squat",
                     "Legs", "(x)", "Note", "Note: hi", "Café curl", "Cafe\u{301} curl", "\u{1F4AA} curl", "Curl)", "(Curl", "Curl (warm-up)", "İ press", "ß", "ﬁ", "{cardio}", "Light", "Failure", "fail", "Walk", "2x", "10x bench", "bench\u{2028}x", "Bench\u{0001}x", "Bench\rx", "Bench\tx", "Bench,x", "12 max", "max 12 x", "Bench\u{00A0}press", "Bench ٣", "1RM", "30s plank", "45 degree press", "Bench\u{200B}", "RPE @8"]
        for raw in names {
            let n = cleanExerciseName(raw)
            if n.isEmpty { continue }
            var t = startDay("12/1/26\nLegs\nSquat-225-5/\n\n12/3/26\nLegs\nSquat-225-5/\n", "Push", now)
            probe("idempotent", cleanExerciseName(n) == n, raw)
            for i in 1...3 {
                t = logSet(t, n, SetInput(weight: .number(100), reps: i), st, now)
                let s = todayState(parseDoc(t), st, now)
                let ex = s.exercises.first { $0.key == exerciseKey(n, st.aliases) }
                probe("logSet\(i)", ex?.sets.count == i && s.exercises.count == 1 && s.day == "Push", raw + " -> " + n + " :: " + t)
                if ex?.sets.count != i { break }
            }
            let bw = logSet(startDay("", "Push", now), n, SetInput(weight: nil, reps: 8), st, now)
            probe("bodyweight", todayState(parseDoc(bw), st, now).exercises.first?.key == exerciseKey(n, st.aliases), raw + " :: " + bw)
            let w = logWarmup(startDay("", "Push", now), n, SetInput(weight: .number(50), reps: 8), st, now)
            probe("warmup", todayWarmups(parseDoc(w), st, n, now).count == 1, raw + " :: " + w)
            let base = logSet(startDay("", "Push", now), "Bench", SetInput(weight: .number(100), reps: 5), st, now)
            let r = renameExercise(base, from: "Bench", to: raw, st)
            probe("rename", todayState(parseDoc(r), st, now).exercises.first?.key == exerciseKey(n, st.aliases), raw + " :: " + r)
        }
    }
    func testDays() {
        let days = ["Upper - 5/3/1", "Upper-5/3/1", "5/3/1", "5/3/1 Bench", "5/3 day", "10/10/10 burner", "1/2 Murph", "3x5", "3x5 Strength", "Push-1", "Push - 2", "Push 2", "Day 1", "#2", "Push #2", "(light)", "(home gym)", "Superset:", "Superset day:", "Push.", "Max-out", "Max-1", "Push\nPull", "{cardio}", "{cardio}{}", "2026", "12", "12/22", "Chest, back", "Note: legs", "Push (light)", "5x5-A", "A-5x5", "Arms/Abs", "Legs-12 min", "💪", "Rest", "12-3-30", "Full body (3 day)", "Push – heavy", "Push–3x5"]
        for d in days {
            for t0 in ["", "12/1/26\nLegs\nSquat-225-5/\n"] {
                let before = parseDoc(t0).entries.count
                let t = startDay(t0, d, now)
                let doc = parseDoc(t)
                let s = todayState(doc, st, now)
                probe("startDay", doc.entries.count == before + 1 && s.started && s.exercises.isEmpty && s.day != nil, d + " :: \(s.day ?? "nil") " + t)
                let l = logSet(t, "Bench", SetInput(weight: .number(100), reps: 5), st, now)
                let ls = todayState(parseDoc(l), st, now)
                probe("day+logSet", ls.setCount == 1 && ls.exercises.first?.name == "Bench", d + " :: " + l)
                if t0.isEmpty { continue }
                let r = renameWorkout(t0, entry: 0, to: d)
                let rd = parseDoc(r)
                probe("renameWorkout", rd.entries.count == 1 && rd.entries[0].dayRaw != nil && exercisesOf(rd.entries[0], st).count == 1, d + " :: " + r)
                let base = logSet(startDay(t0, "Push", now), "Bench", SetInput(weight: .number(100), reps: 5), st, now)
                let sd = todayState(parseDoc(setDay(base, d, now)), st, now)
                probe("setDay", sd.setCount == 1 && sd.day != nil, d)
                let ins = insertWorkout(t0, on: DayDate(year: 2026, month: 12, day: 5), dayName: d, [PlannedExercise(name: "Bench", sets: [SetInput(weight: .number(100), reps: 5)])], now)
                let id = parseDoc(ins)
                probe("insert", id.entries.count == 2 && exercisesOf(id.entries[1], st).count == 1, d + " :: " + ins)
            }
        }
    }
    func testNotes() {
        let notes = ["warm-up", "Warm up", "warmup", "felt 3/10", "(x)", ")", "(", "a;b", "@8", "rpe 9", "5-3", "12/22", "a\nb", "–", "💪", "x:", "", "  ", "Superset:", "-", ";", "@8; hi", "light", "home"]
        for n in notes {
            var t = startDay("", "Push", now)
            for i in 1...3 { t = logSet(t, "Bench", SetInput(weight: .number(100), reps: i), st, now) }
            for i in 0..<3 {
                let a = setSetNote(t, entry: 0, "Bench", i, n, st)
                let s = todayState(parseDoc(a), st, now)
                probe("setNote\(i)", s.setCount == 3, n + " :: " + a)
                let u = undoSet(a, "Bench", st, now)
                let us = todayState(parseDoc(u), st, now)
                probe("undo\(i)", us.exercises.first?.sets.map(\.reps) == [1, 2], n + " :: " + u)
                probe("back\(i)", setSetNote(a, entry: 0, "Bench", i, "", st) == t || RPE.split(n).rpe != nil, n)
            }
            let e = setExerciseNote(t, entry: 0, "Bench", n, st)
            probe("exNote", todayState(parseDoc(e), st, now).setCount == 3, n + " :: " + e)
            probe("exBack", setExerciseNote(e, entry: 0, "Bench", "", st) == t, n + " :: " + e)
            let w = setWorkoutNote(t, n, now)
            let trimmed = n.trimmingCharacters(in: .whitespacesAndNewlines)
            probe("wNote", todayState(parseDoc(w), st, now).setCount == 3 && (trimmed.isEmpty || workoutNote(parseDoc(w), now) != nil), n + " :: " + w)
        }
        // written by hand
        for t in ["12/22/26\nPush\nBench-135-8/135-8 (felt 3/10)/\n", "12/22/26\nPush\nBench-135-8/135-8 (a/b/c)/\n"] {
            XCTAssertEqual(undoSet(t, "Bench", st, Date(timeIntervalSince1970: 1_797_950_000)), "12/22/26\nPush\nBench-135-8/\n")
        }
    }
    func testCalendars() {
        for id: Calendar.Identifier in [.buddhist, .japanese, .islamicUmmAlQura, .hebrew, .persian, .chinese, .iso8601] {
            let cal = Calendar.log(on: Calendar(identifier: id))
            let t = startDay("", "Push", now, calendar: cal)
            let l = logSet(t, "Bench", SetInput(weight: .number(100), reps: 5), st, now, calendar: cal)
            probe("calendar \(id)", todayState(parseDoc(l), st, now, calendar: cal).setCount == 1, l)
        }
    }
    func testLines() {
        let long = String(repeating: "9", count: 400)
        for line in ["Bench-135-99999999999999999999999/", "Bench-\(long)-5/", "Bench-135-\(long)/", "Bench-\(long)-\(long)/", "Bench-0-0/", "Bench-135-0/", "Bench-99999999999999999-5/", "Bench-0.00001-5/", "3x99999999999999999999999 Bench", "Bench-99999999999999999999x5", "0/0/0", "2/30/26 Push", "2/29/27", "12/22/0", "13/1/26", "12/22/026", "12/22/99999", "12/22/26 #99999999999999999999", "12/22/26 #0"] {
            let t = "12/1/26\nPush\nBench-135-5/\n\n12/22/26\nPush\n" + line + "\n"
            let doc = parseDoc(t)
            let n2 = Date(timeIntervalSince1970: 1_797_950_000)
            _ = todayState(doc, st, n2).exercises.map { $0.sets.map { $0.logText + $0.repsPhrase + "\($0.reps)" } }
            _ = prefill(doc, st, "Bench", today: [], n2); _ = predictedSets(doc, st, "Bench", n2)
            _ = workoutInsight(doc, st, n2) { a, b, c in "\(a) \(b) \(c)" }
            _ = progressList(doc, st, n2); _ = recordStars(doc, st); _ = workoutDays(doc, st, n2); _ = weightStep(doc, st, "Bench")
            _ = progressPoints(doc, st, "bench", n2); _ = summarize(t, n2); _ = importReview(t, now: n2)
            for ex in todayState(doc, st, n2).exercises { for s in ex.sets { if let w = s.weight?.value { _ = Plates.load(w, unit: "lb"); _ = jsNumber(w) } } }
            _ = doc.entries.map { DayDate(year: $0.year ?? 2026, month: $0.month, day: $0.day).date() }
            _ = daysOff(doc, n2)
            _ = mergeLogs(t, t, n2)
        }
    }
}
/// The same random numbers on every run, so a failure can be repeated from its seed.
private struct Rng: RandomNumberGenerator {
    var s: UInt64
    mutating func next() -> UInt64 {
        s = s &* 6364136223846793005 &+ 1442695040888963407
        var x = s
        x ^= x >> 33
        x = x &* 0xff51afd7ed558ccd
        x ^= x >> 33
        return x
    }
}

final class ImportedTableTests: XCTestCase {
    func testAWeightColumnWithNoUnitIsNotTakenAsKnown() throws {
        let plain = try XCTUnwrap(convertCSV("Date,Exercise,Weight,Reps\n2026-02-10,Row,100,8\n", units: "lb"))
        XCTAssertFalse(plain.unitKnown)
        XCTAssertEqual(plain.log, "2/10/26\nRow-100-8/\n")
        for header in ["Weight (kg)", "weight_lbs"] {
            XCTAssertTrue(try XCTUnwrap(convertCSV("Date,Exercise,\(header),Reps\n2026-02-10,Row,100,8\n", units: "lb")).unitKnown)
        }
    }

    func testRowsWithATimeInPlaceOfRepsAreKept() throws {
        let text = """
        Date,Workout Name,Exercise Name,Set Order,Weight,Reps,Seconds
        2026-02-10,Pull,Row,1,100,8,0
        2026-02-10,Pull,Row,Rest Timer,0,0,90
        2026-02-10,Pull,Plank,1,0,0,60
        2026-02-10,Pull,Farmer carry,1,70,,40
        """
        let csv = try XCTUnwrap(convertCSV(text, units: "lb"))
        XCTAssertEqual(csv.log, "2/10/26\nPull\nRow-100-8/\nPlank-60s/\nFarmer carry-70-40s/\n")
        XCTAssertEqual(csv.noRepsRows, 0)
        XCTAssertEqual(csv.skippedRows, 0)
        XCTAssertEqual(csv.workouts, 1)
    }
}

final class RandomTapTests: XCTestCase {
    /// Random taps against a plain model of what the log should hold.
    func testFuzz() {
        let st = defaultSettings
        for seed in 0..<UInt64(ProcessInfo.processInfo.environment["SEEDS"].flatMap { Int($0) } ?? 60) {
            var g = Rng(s: seed &* 7919 &+ 13)
            var now = Date(timeIntervalSince1970: 1_798_000_000)
            let old = "Notes from 2025\n12/1/25 Push\nBench-light-15/135-8-2/ (ok)\nPull-ups-8/8\n\n12/3\nLegs (home)\nSuperset:\nSquat-225-5/\nCurl (slow)-30-10 (3/10)/30-9/\nrandom words\n\n12/20/26\nDeadlift\nDeadlift-315-5/\n12/21/26\nDeadlift\nDeadlift-315-5/\nPlank-60s/"
            var t = startDay(old, "Push", now)
            let names = ["Bench", "Curl (cable)", "T\u{2013}bar row", "Pull-ups", "21s", "Deadlift", "Push", "Café \u{1F4AA}"].map { $0 == "Pull-ups" || $0 == "Bench" ? $0 : cleanExerciseName($0) }
            func k(_ n: String) -> String { exerciseKey(n, st.aliases) }
            var model: [String: [String]] = [:], warm: [String: [String]] = [:]
            var groups: [String] = []
            var trail: [String] = []
            func rs() -> SetInput {
                let w: Weight? = [nil, .max, .number(135), .number(62.5), .number(0.5)].randomElement(using: &g)!
                let c = [1.0, 8, 8.5, 100].randomElement(using: &g)!
                return SetInput(weight: w, pair: w?.value != nil && Bool.random(using: &g), count: c, failure: Int.random(in: 0..<6, using: &g) == 0)
            }
            for _ in 0..<40 {
                let n = names.randomElement(using: &g)!, key = k(n)
                let e = parseDoc(t).entries.count - 1
                let c = model[key]?.count ?? 0, wc = warm[key]?.count ?? 0
                let before = t
                let op = Int.random(in: 0..<16, using: &g)
                trail.append("\(op) \(n)")
                switch op {
                case 0...4:
                    let s = rs(); t = logSet(t, n, s, st, now, rpe: Bool.random(using: &g) ? 8.5 : nil, superset: groups.contains(where: { k($0) == key }) ? groups : []); model[key, default: []].append(s.logText)
                case 5: let s = rs(); t = logWarmup(t, n, s, st, now); warm[key, default: []].append(s.logText)
                case 6 where c > 0: t = undoSet(t, n, st, now); model[key]!.removeLast()
                case 7 where c > 0: let i = Int.random(in: 0..<c, using: &g), s = rs(); t = editSet(t, n, i, s, st, now); model[key]![i] = s.logText
                case 8 where c > 0: let i = Int.random(in: 0..<c, using: &g); t = editSet(t, n, i, nil, st, now); model[key]!.remove(at: i)
                case 9 where c > 0: t = setSetNote(t, entry: e, n, Int.random(in: 0..<c, using: &g), ["felt 3/10", "warm up", "a (b) c", "", "12/22 x-5"].randomElement(using: &g)!, st)
                case 10 where c > 0: t = setExerciseNote(t, entry: e, n, ["warm-up", "slow/fast", "", "hi"].randomElement(using: &g)!, st)
                case 11 where c > 0: let i = Int.random(in: 0..<c, using: &g); t = makeWarmup(t, entry: e, n, i, st); warm[key, default: []].append(model[key]!.remove(at: i))
                case 12 where wc > 0: let i = Int.random(in: 0..<wc, using: &g); t = makeWorkingSet(t, entry: e, n, warmup: i, st); model[key, default: []].insert(warm[key]!.remove(at: i), at: 0)
                case 13 where wc > 0: let i = Int.random(in: 0..<wc, using: &g)
                    if Bool.random(using: &g) { t = deleteWarmup(t, entry: e, n, i, st); let x = warm[key]!.remove(at: i); if Bool.random(using: &g) { t = insertWarmup(t, entry: e, n, at: i, SetInput(parseDoc("1/1\nA-" + x + "/").lines[1].sets![0])!, st); warm[key]!.insert(x, at: i) } }
                    else { let s = rs(); t = editWarmup(t, entry: e, n, i, s, st); warm[key]![i] = s.logText }
                case 14:
                    if Bool.random(using: &g) { groups = Array(names.shuffled(using: &g).prefix(Int.random(in: 2...3, using: &g))); t = joinSuperset(t, entry: e, groups, st) }
                    else { t = leaveSuperset(t, entry: e, n, st); groups = [] }
                case 15:
                    switch Int.random(in: 0..<6, using: &g) {
                    case 0: t = setWorkoutNote(t, ["felt 5-3", "12/22", "Superset:", "", "Bench-135-5/"].randomElement(using: &g)!, now)
                    case 1: t = setDay(t, ["Upper - 5/3/1", "Push", "12/22", "Push - 2", "(light)", "A-5x5"].randomElement(using: &g)!, now)
                    case 2: t = setTags(t, DayTags(effort: .light, place: .home), now)
                    case 3: t = logCardio(t, CardioEntry(activity: .walk, place: .indoor, minutes: 20), now)
                    case 4: t = deleteExercise(t, entry: e, n, st); model[key] = []; warm[key] = []
                    default: now = now.addingTimeInterval(5)
                    }
                default: break
                }
                let doc = parseDoc(t), s = todayState(doc, st, now)
                var got: [String: [String]] = [:]; for x in s.exercises { got[x.key] = x.sets.map(\.logText) }
                var gw: [String: [String]] = [:]; for x in names { gw[k(x)] = todayWarmups(doc, st, x, now).map(\.logText) }
                let ok = got.filter { !$0.value.isEmpty } == model.filter { !$0.value.isEmpty } && gw.filter { !$0.value.isEmpty } == warm.filter { !$0.value.isEmpty } && t.hasPrefix(old) && doc.entries.count == 5
                if !ok {
                    XCTFail("seed \(seed), \(trail.last!): \(before.debugDescription) became \(t.debugDescription)")
                    break
                }
            }
        }
    }

    func testEditingKeepsTheWordsOfOtherSets() {
        let st = defaultSettings
        let log = "12/1/26\nPush\nBench-light-15/135-8-2/100-5/\nCurl (warm-up)-light-10 (easy)/20-5/\n"
        XCTAssertEqual(editSet(log, entry: 0, "Bench", 2, SetInput(weight: .number(105), reps: 5), st),
                       log.replacingOccurrences(of: "100-5", with: "105-5"))
        XCTAssertEqual(setSetNote(log, entry: 0, "Bench", 0, "slow", st), log.replacingOccurrences(of: "15/", with: "15 (slow)/"))
        XCTAssertEqual(editWarmup(log, entry: 0, "Curl", 1, SetInput(weight: .number(25), reps: 5), st),
                       log.replacingOccurrences(of: "20-5", with: "25-5"))
    }
}

/// Random pieces of a log in any order, and files that are not what they say.
final class GarbageTests: XCTestCase {
    func testGarbage() {
        let bits = ["12/22/26", "12/3", "\n", "\n", "\r\n", " ", "Push", "Bench", "-", "/", "135", "8", "(", ")", "x", "max", "Superset:", "{cardio}", "{cardio}{\"activity\":\"walk\",\"place\":\"indoor\",\"minutes\":1e300}", "{cardio}{\"activity\":\"walk\",\"place\":\"indoor\",\"minutes\":-5,\"resistance\":3}", "light", "#2", "99999999999999999999", "0", ".5", "s", "\u{0301}", "\u{1F468}\u{200D}\u{1F469}", "\u{0}", "\u{FEFF}", "–", "(warm-up)", "failure", ",", "\t", "2026", "Note:", "@8"]
        let st = defaultSettings, now = Date(timeIntervalSince1970: 1_798_000_000)
        for seed in 0..<UInt64(400) {
            var g = Rng(s: seed &* 104729 &+ 7)
            let t = (0..<Int.random(in: 1...60, using: &g)).map { _ in bits.randomElement(using: &g)! }.joined()
            let doc = parseDoc(t)
            if doc.lines.map(\.text).joined(separator: "\n") != t { XCTFail("roundtrip \(seed)") }
            _ = workoutDays(doc, st, now); _ = progressList(doc, st, now); _ = recordStars(doc, st); _ = importReview(t, now: now)
            _ = dayChoices(doc); _ = inferSchedule(doc, st, now); _ = todayState(doc, st, now); _ = summarize(t, now); _ = daysOff(doc, now)
            _ = workoutInsight(doc, st, now) { a, b, c in "\(a)\(b)\(c)" }
            _ = convertCSV(t.replacingOccurrences(of: "-", with: ","), units: "lb")
            for e in doc.entries { for c in cardioEntries(e) { _ = c.summary }
                for x in exercisesOf(e, st, includeWarmups: true) {
                    _ = predictedSets(doc, st, x.name, now); _ = weightStep(doc, st, x.name); _ = warmups(e, x.name, st)
                    for i in x.sets.indices {
                        let r = editSet(t, entry: e.index, x.name, i, nil, st)
                        let after = parseDoc(r)
                        if r != t, after.entries.count != doc.entries.count { XCTFail("delete \(seed) \(t.debugDescription) -> \(r.debugDescription)") }
                        _ = makeWarmup(t, entry: e.index, x.name, i, st); _ = setSetNote(t, entry: e.index, x.name, i, "a", st)
                    }
                } }
            let m = mergeLogs(t, "12/5/26\nA\nB-1-1/\n\n12/5/26\nC\nD-1-1/\n", now)
            let had = doc.entries.count
            let n = parseDoc(m).entries.count
            if n != had && n != had + 2 && parseDoc(normalizeImportedText(t)).entries.count == had { XCTFail("merge \(seed) \(had) \(n)") }
            var s = startDay(t, "Push", now); s = logSet(s, "Bench", SetInput(weight: .number(5), reps: 5), st, now)
            let ts = todayState(parseDoc(s), st, now)
            if ts.exercises.first(where: { $0.key == "bench" })?.sets.last?.logText != "5-5" { XCTFail("start \(seed) \(t.debugDescription) => \(s.suffix(60).debugDescription)") }
        }
        // the same bytes as a spreadsheet
        for seed in 0..<UInt64(300) { var g = Rng(s: seed); let d = Data([0x50, 0x4B, 3, 4] + (0..<400).map { _ in UInt8.random(in: 0...255, using: &g) } + [0x50, 0x4B, 5, 6] + (0..<18).map { _ in UInt8.random(in: 0...255, using: &g) }); _ = cleanImportedText(d); _ = readXlsx(d) }
        let csv = "Date,Workout Name,Exercise Name,Weight,Reps\n2026-12-05 08:00:00,Push,Bench,100,5\n2026-12-05 18:00:00,Pull,Row,100,99999999999999999999999\n2026-12-05 18:00:00,Pull,Row,1e400,5\n"
        let made = convertCSV(csv, units: "lb")?.log ?? ""
        let have = "12/1/26\nA\nB-1-1/"
        XCTAssertEqual(importCounts(have, made, now).newSessions, 2)
        let merged = mergeLogs(have, made, now)
        XCTAssertEqual(parseDoc(merged).entries.count, 3, "two workouts on one date both come in")
        XCTAssertEqual(mergeLogs(merged, made, now), merged, "and only once")
    }
}
