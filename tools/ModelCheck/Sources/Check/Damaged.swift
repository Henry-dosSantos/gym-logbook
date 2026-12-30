@testable import DossierCore
@testable import DossierLink
import DossierStore
import Foundation
@testable import Model

/// Logs nobody could have written, by the hundred: numbers without end, dates that don't exist, half lines, strange
/// characters. The app has to open every one, show it, take a set, and never lose a line of it. The log it is on is in
/// damaged.txt in its home folder, for when it crashes.
@MainActor func damaged(seed: UInt64, count: Int) {
    var random = SplitMix(seed: seed)
    func pick<T>(_ all: [T]) -> T { all.randomElement(using: &random)! }
    let numbers = ["0", "00", "-5", "0.5", ".5", "5.", "999999", "99999999999999999999999", "1e9", "1e400", "٣٥", "½", "8,5", "8:5", "999:99", "1.2.3", "12345678.987654321", "2147483648", "9223372036854775807", "٩", "²"]
    let words = ["", " ", "\t", "\r", "\u{A0}", "\u{200B}", "\u{1}", "\0", "🏋️‍♀️", "é", "e\u{301}", "(", ")", "((", "/", "//", "-", "–", "—", ";", ",", ":", "#", "#2", "#99999999999999999999", "s", "kg", "lb", "x", "×", "Max", "failure", "drop", "(drop 100-5)", "(drop -)", "(@8; drop 5-5; hi)", "@11", "Superset:", "Note:", "(warm-up)", "(each)", "Bench", "red band", "60s", "99999999999999s", "40m", "5 mi", "Rest", "Light", "at home", "place:", "<", "&", "%", "\\", "\"", "Not done:", "A Push"]
    let dates = ["0/0", "13/45/26", "2/30/26", "2/29/25", "2/29/24", "12/31/9999", "1/1/00", "1/1/0000", "12/31", "1/1", "99/99/99", "12/25/26 #0", "12/25/26 #3", "12/25/1", "12-25-26", "2026-12-25", "12/25/2026 Push", "1/1/99999999999999999999"]
    let extra = """
        12/1/26
        Core
        Plank-60s/25-45s/
        Farmers Walk-70-40m/
        Banded Pull-red band-10/blue band-9 (easy)/
        Bench (warm-up)-45-10/95-5/
        Bench-235-8 (@8; drop 185-7, 145-6; paused)/235-failure/Max-8/55s-10/
        Assisted Pull Ups-60-8/50-8/
        Rows-3x8-10
        Superset:
        Curls-30s-10/30s-9/
        Dips-12/10.5/
        \(CardioEntry(activity: .walk, place: .indoor, minutes: 30, incline: 5, speed: 3.5, speedUnit: "mph").logText)
        \(CardioEntry(activity: .pilates, place: .indoor, minutes: 50).logText)
        Note: good

        """
    let own = (try? TextStore.applicationSupport())!
    let base = ((try? LogLocation.documents().load(logFileName)) ?? "").components(separatedBy: "\n\n").suffix(14).joined(separator: "\n\n") + "\n\n" + extra
    let today = DayDate(Clock.now).logText
    func say(_ s: String) { print("seed \(seed): \(s)") }

    for round in 1...count {
        var lines = base.components(separatedBy: "\n")
        if Int.random(in: 0..<3, using: &random) == 0 { lines += ["", today, "Push", "Bench-135-5/", "Dips-10/"] }
        for _ in 0..<Int.random(in: 1...12, using: &random) {
            let i = lines.indices.randomElement(using: &random)!
            var line = Array(lines[i])
            let at = Int.random(in: 0...line.count, using: &random)
            switch Int.random(in: 0..<10, using: &random) {
            case 0...2:
                // A number in the line becomes another one.
                if let from = line.firstIndex(where: { $0.isNumber }) {
                    let end = line[from...].firstIndex { !$0.isNumber } ?? line.count
                    line.replaceSubrange(from..<end, with: pick(numbers))
                }
                lines[i] = String(line)
            case 3, 4: line.insert(contentsOf: pick(words), at: at); lines[i] = String(line)
            case 5: lines[i] = String(line.prefix(at))
            case 6: lines[i] = pick(dates) + (pick([true, false]) ? " " + lines[i] : "")
            case 7: lines.insert(pick(lines), at: i)
            case 8: lines.remove(at: i); if lines.isEmpty { lines = [""] }
            default: lines.insert(pick(words) + pick(numbers) + pick(words) + pick(words), at: i)
            }
        }
        let log = lines.joined(separator: pick(["\n", "\n", "\n", "\r\n", "\r"]))
        try! own.save("damaged", log)

        // As a file that comes in, in every way one can.
        let clean = cleanImportedText(Data(log.utf8)) ?? ""
        _ = importReview(clean)
        _ = summarize(clean, Clock.now)
        let merged = mergeLogs(base, clean, Clock.now)
        if sets(merged) < sets(base) { fail("round \(round): \(sets(base)) sets, \(sets(merged)) after a file was added") }
        _ = convertCSV("Date,Exercise,Weight,Reps\n" + log, units: "lb")
        let note = readNote(log, Clock.now, style: NoteStyle(units: "lb"), storeIn: "lb")
        _ = note.days(Clock.now)

        let m = AppModel(sample: log, prefs: Prefs(), settings: defaultSettings)
        _ = answers(m, m.prefs, exercise: true)
        for entry in m.doc.entries.indices { _ = m.workout(entry: entry); _ = m.warmups(entry: entry, "Bench") }
        for name in m.allNames { _ = m.chart(for: m.key(name)); _ = m.suggestedSets(name, on: m.todayDate); _ = m.repRange(name) }
        _ = readableExport(m.doc, m.settings, m.now)
        _ = spreadsheetExport(m.doc, m.settings, m.now)
        _ = spreadsheetExport(m.doc, m.settings, m.now, units: "kg", from: "lb")
        // A day in it, changed.
        let before = m.text, held = sets(before)
        if !m.sessionActive { m.start("Push") }
        m.addToToday(["Bench"])
        m.select("Bench")
        m.draft = SetInput(weight: .number(135), reps: 5)
        if m.warmupMode { m.setWarmupMode(false) }
        m.logDraft()
        guard sets(m.text) == held + 1 else { fail("round \(round): \(held) sets, \(sets(m.text)) after one more") }
        m.undo()
        guard sets(m.text) == held else { fail("round \(round): \(held) sets, \(sets(m.text)) after Undo") }
        // Every line that was there still is.
        func trimmed(_ text: String) -> [String] { text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) } }
        let kept = Set(trimmed(m.text))
        for line in trimmed(before) where !line.isEmpty && !kept.contains(line) {
            fail("round \(round): the line \(line.debugDescription) is gone")
        }
    }
    say("ok: \(count) damaged logs")
}
