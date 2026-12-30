@testable import DossierCore
@testable import DossierLink
import DossierStore
import Foundation
@testable import Model

/// One workout never shows through another, and none ends or begins by itself: two on one day, over midnight and 4 am at New
/// Year, today's from another app, and a set from the Lock Screen while an old workout is being changed.
@MainActor func sessions() {
    let m = opened()
    func expect(_ holds: Bool, _ what: String) { if !holds { fail("\(what): on \(m.current ?? "nothing"), \(m.today), supersets \(m.supersets), \(m.sessionID)") } }
    func set(_ weight: Double, _ reps: Int) -> SetInput { SetInput(weight: .number(weight), reps: reps) }
    func log(_ name: String, _ set: SetInput) { m.select(name); m.draft = set; m.logDraft() }
    func to(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) {
        var date = Calendar.log.dateComponents([.year], from: Date())
        (date.month, date.day, date.hour, date.minute) = (month, day, hour, minute)
        Clock.ahead = Calendar.log.date(from: date)!.timeIntervalSince(Date())
        m.wake()
    }
    to(12, 31, 12)

    // A superset made in a workout that was left, or deleted, isn't in the next one of the day.
    m.start("Zz Push")
    m.addToToday(["Zz A", "Zz B"])
    m.joinSuperset("Zz B", onto: "Zz A")
    expect(m.supersets == [["Zz A", "Zz B"]], "made")
    m.leaveWorkout()
    m.start("Zz Other")
    m.addToToday(["Zz A", "Zz B"])
    expect(m.supersets.isEmpty, "one of a workout that was left")
    m.joinSuperset("Zz B", onto: "Zz A")
    log("Zz A", set(100, 5))
    log("Zz B", set(50, 5))
    let made = m.doc.entries.count - 1
    m.deleteWorkout(entry: made, dateLine: m.dateLine(entry: made)!)
    m.start("Zz Push")
    m.addToToday(["Zz A", "Zz B"])
    expect(m.supersets.isEmpty, "one of a workout that was deleted")
    m.leaveWorkout()

    // From before midnight at New Year until 4 am it is one workout. The set tapped at 4:06 with the app open all along
    // goes with it, and then it is over.
    to(12, 31, 23, 30)
    m.start("Zz Night")
    m.addToToday(["Zz A"])
    log("Zz A", set(100, 5))
    let night = m.sessionID
    Clock.ahead += 3600
    m.wake()
    log("Zz A", set(100, 6))
    expect(m.sessionID == night && m.currentSets.count == 2, "past midnight")
    Clock.ahead += 3.6 * 3600
    m.draft = set(100, 7)
    m.logDraft()
    expect(m.workout(entry: m.doc.entries.count - 1)?.exercises.first?.sets == [set(100, 5), set(100, 6), set(100, 7)], "the set at 4 am")
    expect(!m.today.started && !m.sessionActive && m.restEnds == nil, "a new day after it")

    // Today's workout from another app is done, not under way.
    let today = m.todayDate.logText
    try! m.importLog("\(today)\nZz Import\nZz A-100-5/\n", merge: true)
    expect(m.today.started && m.workoutFinished && !m.sessionActive, "today's, imported")
    // The one under way stays so, and last.
    m.startSession("Zz Second")
    m.addToToday(["Zz B"])
    log("Zz B", set(60, 5))
    try! m.importLog("\(today)\nZz Third\nZz C-90-5/90-4/\n", merge: true)
    expect(m.sessionActive && m.today.day == "Zz Second", "imported beside one under way")

    // Edit workout is open on an old one. A set logged from the Lock Screen meanwhile stays when it is closed with X.
    let before = m.text, since = m.now, old = m.doc.entries.count - 9
    let lift = m.workout(entry: old)!.exercises[0].name
    m.editSet(entry: old, lift, at: 0, to: set(1, 1))
    m.select("Zz B")
    m.draft = set(65, 4)
    expect(m.logRemotely(advancing: true), "from the Lock Screen")
    m.revertLog(to: before, since: since)
    m.select("Zz B")
    expect(m.currentSets == [set(60, 5), set(65, 4)] && m.workout(entry: old)?.exercises[0].sets.first != set(1, 1), "X in Edit workout")
    expect(m.saveNow(), "saved")

    // The log typed in from the Files app while this one is open: the next save keeps that version in Earlier versions.
    let file = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent(logFileName + ".txt")
    let typed = m.text + "\n12/30/20\nZz Typed\nZz T-100-5/\n"
    try! Data(typed.utf8).write(to: file)
    log("Zz B", set(66, 4))
    expect(m.saveNow(), "saved over it")
    let kept = m.snapshots.filter { $0.reason == "files" }
    expect(kept.count == 1 && (try? m.backups!.read(kept[0])) == typed, "typed in from Files")
    expect((try? String(contentsOf: file, encoding: .utf8)) == m.text, "the file is the app's again")
    // Import and restore replace the log themselves, without going through the normal tap save.
    let changed = typed + "Zz U-50-8/\n"
    try! Data(changed.utf8).write(to: file, options: .atomic)
    try! m.importLog("12/29/20\nZz Fourth\nZz D-120-5/\n", merge: true)
    let saved = m.snapshots.filter { $0.reason == "files" }.compactMap { try? m.backups!.read($0) }
    expect(saved.contains(changed) && saved.contains(typed), "edits made in Files before import")
    expect(m.saveNow() && m.text.contains("Zz Fourth"), "the imported file remains writable")
    // Changed there into something that isn't text: what is logged goes on being saved, and that file stays as it is.
    let bytes = Data([0xFF, 0xFE, 0x31, 0x00])
    try! bytes.write(to: file, options: .atomic)
    expect(m.saveNow(), "saving goes on after a damaged edit in Files")
    expect((try? String(contentsOf: file, encoding: .utf8)) == m.text, "the log is whole again")
    let beside = try! FileManager.default.contentsOfDirectory(at: file.deletingLastPathComponent(), includingPropertiesForKeys: nil)
    expect(beside.contains { $0.lastPathComponent.contains("set aside") && (try? Data(contentsOf: $0)) == bytes }, "the damaged edit is kept")
    print("ok: no workout shows through another")
}
