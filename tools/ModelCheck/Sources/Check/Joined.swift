@testable import DossierCore
import DossierStore
import Foundation
@testable import Model

/// A new phone is used before iCloud says what it holds. Nothing may be written there until it does, and an old log that
/// turns up then keeps its workouts and gets the new ones: `late` after the new workout, `during` it, or `none` at all.
@MainActor func joined(_ how: String) {
    let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["ICLOUD"] ?? "").appendingPathComponent("Documents")
    let copy = folder.appendingPathComponent("\(logFileName).txt")
    func cloud() -> String? { try? String(contentsOf: copy, encoding: .utf8) }
    CloudAnswer.silent = true
    CloudSync.lookEvery = 0.3
    let m = seen()
    func set() {
        m.select("Zz A")
        m.draft = SetInput(weight: .number(100), reps: 5)
        m.logDraft()
    }
    m.start("Zz Push")
    m.addToToday(["Zz A"])
    set()
    if how != "during" { m.finish() }
    guard m.saveNow() else { fail("not saved") }
    severalLooks()
    guard cloud() == nil else { fail("written to iCloud before it answered") }
    guard CloudSync.shared.waiting == .answer else { fail("doesn't say it is waiting") }
    let mine = m.persistedText

    if how == "none" {
        CloudAnswer.silent = false
        severalLooks()
        guard cloud() == mine, CloudSync.shared.waiting == nil else { fail("no backup once iCloud answered") }
        return print("ok: \(how)")
    }

    // The old phone's, in kg. The log is listed first and what goes with it later.
    let old = "3/1/2024\nZz Legs\nZz B-60-5/62.5-5/\n\n3/4/2024\nZz Pull\nZz C-40-8/\n"
    var prefs = Prefs()
    prefs.units = "kg"
    prefs.finished = "3/4"
    let setup = SetupBackup(settings: nil, goals: nil, celebrated: nil, plans: nil, prefs: prefs.forBackup, choices: [:]).data()!
    try! Data(old.utf8).write(to: copy)
    severalLooks()
    guard cloud() == old, m.persistedText == mine else { fail("combined without the old log's unit") }
    try! setup.write(to: setupURL(besideLog: copy))
    severalLooks()
    if how == "during" {
        guard cloud() == old, m.sessionActive, m.persistedText == mine else { fail("changed during a workout") }
        guard CloudSync.shared.waiting == .finish else { fail("doesn't say the logs are combined later") }
        set()
        m.finish()
        guard m.saveNow() else { fail("not saved") }
        severalLooks()
    }
    let log = m.persistedText, doc = parseDoc(log)
    guard log.hasPrefix(old.trimmingCharacters(in: .newlines)), doc.entries.count == 3, sets(log) == (how == "during" ? 5 : 4) else {
        fail("not both logs: \(log)")
    }
    guard m.prefs.logUnit == "kg", let weight = doc.entries[2].lines.compactMap(\.sets).first?.first?.weight?.value,
          abs(weight - 45.359237) < 0.0001 else { fail("wrong unit: \(log)") }
    guard m.workoutFinished, !m.sessionActive else { fail("today's workout is no longer finished") }
    guard cloud() == log, CloudSync.shared.waiting == nil else { fail("iCloud doesn't hold both: \(cloud() ?? "")") }
    let kept = m.snapshots.compactMap { try? m.backups?.read($0) }
    guard kept.contains(old), kept.contains(where: { $0.contains("Zz A-100-5") }) else { fail("not in Earlier versions") }
    print("ok: \(how)")
}

/// Time for several looks at iCloud.
@MainActor private func severalLooks() { RunLoop.main.run(until: Date().addingTimeInterval(2)) }
