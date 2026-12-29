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
    /// The slowest counts, not the quickest: each time is another workout.
    func time(_ what: String, after before: () -> Void, _ body: () -> Void) {
        before()
        let t = ContinuousClock().measure(body), ms = Double(t.components.seconds) * 1000 + Double(t.components.attoseconds) / 1e15
        best[what] = max(best[what] ?? 0, ms)
    }
    func wait(_ body: @escaping @MainActor () async -> Void) {
        var done = false
        Task { @MainActor in
            await body()
            done = true
        }
        while !done { RunLoop.main.run(until: Date().addingTimeInterval(0.002)) }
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
        time("a chart after \(tap)") { _ = m.chart(for: m.key("Bench")) }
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
    // What a lift that was never done shows as it is picked (`findClosest`), and the cards that open over the workout.
    for name in ["Preacher Curl Machine", "Seated Shoulder Press Machine"] {
        time("a new lift") { m.select(name) }
        time("the closest lift") { _ = closestLift(m.doc, m.settings, to: name, m.now) }
    }
    time("Switch exercise") {
        let today = Set(m.workoutSteps.map { m.key($0.name) })
        _ = substitutes(m.doc, m.settings, for: "Bench", among: m.allNames.filter { cardioSpec($0) == nil },
                        excluding: today.union(m.hidden), m.now)
    }
    m.select(m.workoutSteps[0].name)
    time("the usual of a day") { _ = usualOn(m.doc, m.settings, day: "Push", m.now) }
    time("the summary's bests") { _ = newBests(m.doc, m.settings, m.now) }
    time("Finish") { _ = m.finish() }
    time("the summary's leftovers") { _ = m.leftOver() }
    // Around the workout: the weeks beside this one, a trip, and a past workout done again, copied and moved.
    let home = m.todayDate, past = m.history[m.history.count - 30]
    for weeks in [-1, 1, 5] { time("a week swiped to") { _ = m.weekStrip(weeks) } }
    for days in [6, 40, 364] {
        time("a tap on a trip's last day") { _ = m.workoutAfterTrip(from: home.adding(days: 1), until: home.adding(days: days)) }
    }
    time("going away") { m.goAway(from: home.adding(days: 1), until: home.adding(days: 60)) }
    time("the trip on Today") { _ = m.trip(on: home.adding(days: 1)); _ = m.nextWorkout(after: home.adding(days: 60)) }
    time("back early") { m.backEarly(on: home.adding(days: 1)) }
    time("a past day's sets") { for ex in past.exercises { _ = m.recordIndex(entry: past.entry, ex.name); _ = m.warmups(entry: past.entry, ex.name) } }
    time("a class done last") { _ = m.lastBout("Treadmill Walk") }
    // As the card does it: the tap is answered first, the log is worked out beside it and then taken in.
    for back in [3, 8, 30, 200, 330] where back < m.history.count {
        let old = m.history[m.history.count - back], day = old.date.adding(days: back % 2 == 0 ? 1 : -1)
        let sets = m.history.reduce(0) { $0 + $1.exercises.reduce(0) { $0 + $1.sets.count } }
        time("a moved workout, worked out ahead", after: { wait { await m.readyMove(entry: old.entry, to: day) } }) {
            _ = m.moveWorkout(entry: old.entry, to: day)
        }
        guard m.history.reduce(0, { $0 + $1.exercises.reduce(0) { $0 + $1.sets.count } }) == sets,
              m.history.contains(where: { $0.date == day && $0.exercises == old.exercises }) else { fail("a moved workout lost something") }
    }
    // The app leaves the screen before that is done: all of it in one go.
    for back in [5, 40, 90] where back < m.history.count {
        let old = m.history[m.history.count - back]
        time("a moved workout, at once", after: {}) { _ = m.moveWorkout(entry: old.entry, to: old.date.adding(days: 1)) }
    }
    return best
}

/// A tap touches one workout, so eight times as many of them may not make it much slower. Both logs are timed here and
/// now, so it says the same on any machine. Each in three processes, one after the other in turn, and the quickest counts:
/// another program busy for a moment slows one of them, a slower app slows all three.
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
    var a: [String: Double] = [:], b: [String: Double] = [:]
    for _ in 0..<3 {
        a.merge(times(short, "short"), uniquingKeysWith: min)
        b.merge(times(long, "long"), uniquingKeysWith: min)
    }
    let whole = b["opening the app"]!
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
