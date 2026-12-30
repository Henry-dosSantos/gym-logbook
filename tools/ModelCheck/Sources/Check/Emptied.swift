@testable import DossierCore
import DossierStore
import Foundation
@testable import Model

/// The only workout deleted stays deleted, however often the app is looked at again or opened. A new phone, and one whose log
/// was lost, still get iCloud's back.
@MainActor func emptied() {
    let folder = ProcessInfo.processInfo.environment["ICLOUD"] ?? ""
    let copy = URL(fileURLWithPath: folder).appendingPathComponent("Documents/\(logFileName).txt")
    let m = seen()
    m.start("Zz Push")
    m.addToToday(["Zz A"])
    m.select("Zz A")
    m.draft = SetInput(weight: .number(100), reps: 5)
    m.logDraft()
    m.finish()
    guard m.saveNow() else { fail("not saved") }
    look(m)
    let log = m.persistedText
    guard (try? String(contentsOf: copy, encoding: .utf8)) == log, !log.isEmpty else { fail("no copy in iCloud") }

    m.deleteWorkout(entry: 0, dateLine: m.dateLine(entry: 0)!)
    guard m.saveNow(), m.persistedText.isEmpty else { fail("not deleted: \(m.persistedText)") }
    look(m)
    guard m.persistedText.isEmpty else { fail("deleted, and back after a look at another app") }
    guard answer(home) == "" else { fail("deleted, and back once the app is opened again") }
    guard answer(home + "-new") == log else { fail("a new phone didn't get the log") }
    // Another phone's log is no copy of this one's.
    try! Data((log + "\n12/1/20\nZz Pull\nZz B-50-5/\n").utf8).write(to: copy)
    guard answer(home)?.contains("Zz Pull") == true else { fail("another phone's log didn't come") }
    // Lost, not deleted.
    try! FileManager.default.removeItem(at: LogLocation.documents().url(for: logFileName))
    guard answer(home)?.contains("Zz Pull") == true else { fail("a lost log didn't come back") }
    print("ok: a deleted workout stays deleted")
}

/// Opened as on a phone, with iCloud.
@MainActor func seen() -> AppModel {
    let m = opened()
    Task { await CloudSync.shared.attach(m) }
    settle()
    return m
}

@MainActor private func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.7)) }

/// Off to another app and back.
@MainActor private func look(_ m: AppModel) {
    settle()
    m.wake()
    settle()
}

/// The log of the phone with this home folder, once it was opened.
@MainActor private func answer(_ home: String) -> String? {
    try? FileManager.default.createDirectory(atPath: home + "/Documents", withIntermediateDirectories: true)
    // iOS writes these by itself.
    UserDefaults.standard.synchronize()
    let (p, out) = launch(["seen"], home: home)
    let data = out.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return String(data: data, encoding: .utf8)
}
