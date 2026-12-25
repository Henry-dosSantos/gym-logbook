import DossierCore
import Foundation
@testable import Model

/// How long the app takes for what a tap sets off, on the log in its home folder: the quickest of a few times, in ms.
@MainActor func times() -> [String: Double] {
    var best: [String: Double] = [:]
    func time(_ what: String, _ body: () -> Void) {
        let t = ContinuousClock().measure(body), ms = Double(t.components.seconds) * 1000 + Double(t.components.attoseconds) / 1e15
        best[what] = min(best[what] ?? .infinity, ms)
    }
    var opened: AppModel!
    time("opening the app") { opened = AppModel() }
    let m = opened!
    guard m.doc.entries.count > 50 else { fail("the log didn't open") }
    Disk.waits = false
    // The moment before the first tap, in which the app works out what the tabs show (`warmSoon`).
    m.warmSoon(after: .zero)
    RunLoop.main.run(until: Date().addingTimeInterval(2.5))
    func behind(_ tap: String) {
        time("the page after \(tap)") {
            _ = m.workoutSteps; _ = m.loggedSteps; _ = m.gains(m.current ?? "", m.currentSets)
            if let c = m.current { _ = m.lastNote(c); _ = m.recordIndex(entry: m.currentEntry, c); _ = m.progressionHint(c); _ = m.currentRamp }
        }
        time("the lock screen and watch after \(tap)") { _ = m.liveState; _ = m.watchState; _ = m.restAlert }
        time("the widgets after \(tap)") { _ = WidgetPublisher.snapshot(of: m) }
        time("Today after \(tap)") { _ = m.weekStrip(); _ = m.dayContents(m.todayDate); _ = m.offeredDays }
        time("History after \(tap)") { _ = m.history }
        time("Progress after \(tap)") { _ = m.progressExercises; _ = m.allNames }
        time("a chart after \(tap)") { _ = m.chart(for: m.key(m.current ?? "Bench")) }
    }
    for day in ["Pull", "Legs", "Push"] {
        m.leaveWorkout()
        time("Start") { m.start(day) }
        behind("Start")
    }
    for round in 0..<4 {
        for step in m.workoutSteps.prefix(2) {
            time("select") { m.select(step.name) }
            m.draft = SetInput(weight: .number(Double(100 + round)), reps: 5)
            time("Log set") { m.logDraft() }
            behind("Log set")
            m.draft.reps = 6
            m.logDraft()
            behind("Log set")
            time("Undo") { m.undo() }
            behind("Undo")
            time("an edited set") { m.editSet(at: 0, to: SetInput(weight: .number(95), reps: 7 + round)) }
            time("saving") { m.saveNow() }
        }
    }
    time("Finish") { _ = m.finish() }
    return best
}

/// A tap touches one workout, so eight times as many of them may not make it much slower. Both logs are timed here and
/// now, so it says the same on any machine.
@MainActor func speed(short: String, long: String) {
    func times(_ log: String, _ name: String) -> [String: Double] {
        let place = home + "-" + name, documents = place + "/Documents"
        try? FileManager.default.removeItem(atPath: place)
        try! FileManager.default.createDirectory(atPath: documents, withIntermediateDirectories: true)
        try! FileManager.default.copyItem(atPath: log, toPath: documents + "/Dossier log.txt")
        let (p, out) = launch(["times"], home: place)
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard let found = try? JSONDecoder().decode([String: Double].self, from: data) else { fail("no times for the \(name) log") }
        return found
    }
    let a = times(short, "short"), b = times(long, "long"), whole = b["opening the app"]!
    var slow: [String] = []
    for (what, ms) in b.sorted(by: { $0.value > $1.value }) where what != "opening the app" {
        // Up to three times as long, or next to nothing beside working everything out as on opening the app.
        let most = max(3 * a[what]!, whole / 20), bad = ms > most
        print(String(format: "%8.2f ms, short log %8.2f  ", ms, a[what]!) + what + (bad ? String(format: "  TOO SLOW, at most %.2f", most) : ""))
        if bad { slow.append(what) }
    }
    print(String(format: "%8.2f ms, short log %8.2f  opening the app", whole, a["opening the app"]!))
    if !slow.isEmpty { fail("slower as the log grows: " + slow.joined(separator: ", ")) }
    print("ok: no tap grows with the log")
}
