@testable import DossierCore
import XCTest

/// Every edit the buttons can make, thousands of times in a row on one log, against a plain list of what the log should say
/// by then: no set, drop, note, RPE or warm-up may go missing, move, or turn up in another exercise or workout.
final class EveryEditTests: XCTestCase {
    private struct Lift: Equatable {
        var key: String
        var sets: [SetInput] = []
        var notes: [String?] = []
        var rpes: [Double?] = []
        var warmups: [SetInput] = []
        var note: String?
    }

    private struct Mix: RandomNumberGenerator {
        var seed: UInt64
        mutating func next() -> UInt64 {
            seed &+= 0x9E37_79B9_7F4A_7C15
            var z = seed
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    /// Typed as people might; the app cleans them as it does here.
    private static let names = [
        "Bench", "Zz Row", "Pull-ups", "T-Bar Row", "Curl (cable)", "Leg Press 45", "21s", "Set 1", "Max Row", "Superset", "Note",
        "Rest pause bench", "Élévations latérales", "懸垂", "Bench 🏋️", "DB Press / Fly", "Row: wide", "Warm-up Squat", "Drop Set Curl", "Light Squat",
        "3x8 Machine", "12/3 Split Squat", "Plank", "100s", "1", "Red band", "Band Pull", "Failure Row", "Assisted Dip", "Cardio Row", "Not done", "S", "x", "Dips–weighted", "Bench press", "Overhead Press'", "Squat #2", "A", "Walk", "Pilates Curl", "Rest", "Home Row", "Push", "Legs", "Day", "Max",
    ]
    private static let notes = [
        "paused", "felt heavy (left)", "drop", "dropped 5", "8/10", "a; b", "slow – 3s", "5-5", "185-7", "Warm-up", "warm up", "é", "🏋️", "185-7, 145-6", "1.5 reps", "Note: x", "@", "@8 paused", "–", "-", "x3", "12/25", "drop set", "Superset:",
    ]

    private func set(_ random: inout Mix) -> SetInput {
        let weights: [Weight?] = [nil, .max, .number(135), .number(62.5), .number(0.5), .number(1234.25), .number(100), .band(Band(color: .red, thickness: nil)!), .band(Band(color: .blue, thickness: .extraThin)!)]
        let weight = weights.randomElement(using: &random)!
        let pair = weight?.value != nil && Int.random(in: 0..<4, using: &random) == 0
        switch Int.random(in: 0..<12, using: &random) {
        case 0: return SetInput(weight: weight, pair: pair, reps: 0, failure: true)
        case 1: return SetInput(weight: weight, pair: pair, measure: .seconds([5, 45, 60, 90, 600].randomElement(using: &random)!))
        case 2: return SetInput(weight: weight, pair: pair, measure: .distance([5, 40, 0.5, 1.25].randomElement(using: &random)!, ["m", "mi", "ft", "km", "yd"].randomElement(using: &random)!))
        case 3: return SetInput(weight: weight, pair: pair, count: 8.5)
        default: return SetInput(weight: weight, pair: pair, reps: [1, 2, 5, 8, 12, 100, 999].randomElement(using: &random)!)
        }
    }

    /// A note as the log gives it back: its dashes are hyphens.
    private func written(_ note: String) -> String? { note.isEmpty ? nil : normalizeDashes(cleanNote(note)) }

    private func read(_ text: String, _ entry: Int) -> [Lift] {
        let doc = parseDoc(text)
        guard doc.entries.indices.contains(entry) else { return [] }
        return exercisesOf(doc.entries[entry], defaultSettings, includeWarmups: true).map { ex in
            Lift(key: ex.key, sets: ex.sets, notes: ex.sets.indices.map { ex.setNote($0) }, rpes: ex.sets.indices.map { ex.rpe($0) },
                 warmups: warmups(doc.entries[entry], ex.name, defaultSettings), note: ex.note)
        }.filter { !$0.sets.isEmpty || !$0.warmups.isEmpty }
    }

    private func run(seed: UInt64, steps: Int) {
        var random = Mix(seed: seed)
        let settings = defaultSettings
        var text = "12/1/26 Push\n\n12/2/26 Pull\n\n12/3/26 Legs\n"
        var logs: [[Lift]] = [[], [], []]
        var trail: [String] = []
        func chance(_ n: Int) -> Bool { Int.random(in: 0..<n, using: &random) == 0 }
        let names = Self.names.shuffled(using: &random).prefix(9).map(cleanExerciseName).filter { !$0.isEmpty }

        for step in 1...steps {
            let e = logs.indices.randomElement(using: &random)!
            var want = logs[e]
            let at = want.indices.randomElement(using: &random), working = want.indices.filter { !want[$0].sets.isEmpty }.randomElement(using: &random)
            let warm = want.indices.filter { !want[$0].warmups.isEmpty }.randomElement(using: &random)
            let new = set(&random)
            var out = text, what = "", name = ""
            let count = want.reduce(0) { $0 + $1.sets.count + $1.warmups.count }
            switch Int.random(in: count > 30 ? 4..<24 : 0..<24, using: &random) {
            case 0...6:
                name = names.randomElement(using: &random)!
                let rpe: Double? = chance(3) ? 8.5 : nil, key = exerciseKey(name, settings.aliases)
                what = "log \(name) \(new.logText)"
                out = logSet(text, entry: e, name, new, settings, rpe: rpe)
                let i = want.firstIndex { $0.key == key } ?? { want.append(Lift(key: key)); return want.count - 1 }()
                want[i].sets.append(new); want[i].notes.append(nil); want[i].rpes.append(rpe)
            case 7, 8:
                guard let i = working else { continue }
                let s = want[i].sets.indices.randomElement(using: &random)!
                name = want[i].key
                what = "edit \(name) \(s) to \(new.logText)"
                out = editSet(text, entry: e, name, s, new, settings)
                var next = new
                next.drops = want[i].sets[s].drops
                want[i].sets[s] = next
            case 9, 10:
                guard let i = working else { continue }
                let s = want[i].sets.indices.randomElement(using: &random)!
                name = want[i].key
                what = "delete \(name) \(s)"
                out = editSet(text, entry: e, name, s, nil, settings)
                want[i].sets.remove(at: s); want[i].notes.remove(at: s); want[i].rpes.remove(at: s)
                if want[i].sets.isEmpty, want[i].warmups.isEmpty { want.remove(at: i) } else if want[i].sets.isEmpty { want[i].note = nil }
            case 11:
                guard let i = working else { continue }
                let s = want[i].sets.indices.randomElement(using: &random)!
                let note = chance(4) ? "" : Self.notes.randomElement(using: &random)!
                name = want[i].key
                what = "note \(name) \(s) \(note)"
                out = setSetNote(text, entry: e, name, s, note, settings)
                want[i].notes[s] = written(note)
            case 12:
                guard let i = working else { continue }
                let s = want[i].sets.indices.randomElement(using: &random)!
                name = want[i].key
                let rpe = [nil, 6, 7.5, 10].randomElement(using: &random)!
                what = "RPE \(name) \(s) \(rpe.map { "\($0)" } ?? "none")"
                out = setSetRPE(text, entry: e, name, s, rpe, settings)
                want[i].rpes[s] = rpe
            case 13:
                guard let i = working else { continue }
                let note = chance(4) ? "" : Self.notes.randomElement(using: &random)!
                name = want[i].key
                what = "exercise note \(name) \(note)"
                out = setExerciseNote(text, entry: e, name, note, settings)
                want[i].note = written(note)
            case 14, 15:
                guard let i = at else { continue }
                name = want[i].key
                let index = Int.random(in: 0...want[i].warmups.count, using: &random)
                what = "warm-up \(name) \(index) \(new.logText)"
                out = index == want[i].warmups.count && chance(2) ? logWarmup(text, entry: e, name, new, settings) : insertWarmup(text, entry: e, name, at: index, new, settings)
                want[i].warmups.insert(new, at: index)
            case 16:
                guard let i = warm else { continue }
                let s = want[i].warmups.indices.randomElement(using: &random)!
                name = want[i].key
                what = "delete warm-up \(name) \(s)"
                out = deleteWarmup(text, entry: e, name, s, settings)
                want[i].warmups.remove(at: s)
                if want[i].sets.isEmpty, want[i].warmups.isEmpty { want.remove(at: i) }
            case 17:
                guard let i = warm else { continue }
                let s = want[i].warmups.indices.randomElement(using: &random)!
                name = want[i].key
                what = "edit warm-up \(name) \(s) to \(new.logText)"
                out = editWarmup(text, entry: e, name, s, new, settings)
                want[i].warmups[s] = new
            case 18:
                guard let i = working else { continue }
                let s = want[i].sets.indices.randomElement(using: &random)!
                name = want[i].key
                what = "make warm-up \(name) \(s)"
                out = makeWarmup(text, entry: e, name, s, settings)
                want[i].warmups.append(want[i].sets.remove(at: s).plain); want[i].notes.remove(at: s); want[i].rpes.remove(at: s)
                if want[i].sets.isEmpty { want[i].note = nil }
            case 19:
                guard let i = warm else { continue }
                let s = want[i].warmups.indices.randomElement(using: &random)!
                name = want[i].key
                what = "make working set \(name) \(s)"
                out = makeWorkingSet(text, entry: e, name, warmup: s, settings)
                want[i].sets.insert(want[i].warmups.remove(at: s), at: 0); want[i].notes.insert(nil, at: 0); want[i].rpes.insert(nil, at: 0)
            case 20:
                guard let i = working else { continue }
                let s = want[i].sets.indices.randomElement(using: &random)!
                name = want[i].key
                what = "drop \(name) \(s) \(new.logText)"
                out = addDrop(text, entry: e, name, s, new, settings)
                want[i].sets[s].drops.append(new)
            case 21:
                guard let i = working, let s = want[i].sets.indices.filter({ !want[i].sets[$0].drops.isEmpty }).randomElement(using: &random) else { continue }
                let d = want[i].sets[s].drops.indices.randomElement(using: &random)!
                name = want[i].key
                what = "edit drop \(name) \(s) \(d)"
                if chance(2) {
                    out = editDrop(text, entry: e, name, s, at: d, new, settings)
                    want[i].sets[s].drops[d] = new
                } else {
                    out = editDrop(text, entry: e, name, s, at: d, nil, settings)
                    want[i].sets[s].drops.remove(at: d)
                }
            case 22:
                guard want.count > 1 else { continue }
                let group = want.shuffled(using: &random).prefix(Int.random(in: 2...3, using: &random)).map(\.key)
                name = group[0]
                if chance(2) {
                    what = "superset \(group)"
                    out = joinSuperset(text, entry: e, group, settings)
                } else {
                    what = "leave superset \(name)"
                    out = leaveSuperset(text, entry: e, name, settings)
                }
            default:
                guard let i = at, chance(2) else { continue }
                name = want[i].key
                what = "delete \(name) whole"
                out = deleteExercise(text, entry: e, name, settings)
                want.remove(at: i)
            }
            trail = trail.suffix(5) + [what]
            // The order is the log's own (a superset moves its lifts together); what is in it is compared by name.
            logs[e] = want
            for (i, lifts) in logs.enumerated() {
                let got = read(out, i)
                if got.sorted(by: { $0.key < $1.key }) != lifts.sorted(by: { $0.key < $1.key }) {
                    let odd = lifts.filter { !got.contains($0) }.map { "\($0)" }, instead = got.filter { !lifts.contains($0) }.map { "\($0)" }
                    return XCTFail("seed \(seed) step \(step), workout \(i), after \(trail.joined(separator: " | "))\nwanted \(odd.joined(separator: "\n"))\ngot \(instead.joined(separator: "\n"))\nbefore:\n\(text)\nafter:\n\(out)")
                }
            }
            text = out
        }
    }

    func testNothingGetsLost() {
        for seed in 1...(UInt64(ProcessInfo.processInfo.environment["EVERY_EDIT"] ?? "") ?? 15) { run(seed: seed, steps: 150) }
    }
}
