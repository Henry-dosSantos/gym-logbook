import DossierCore
import DossierLink
import Foundation

/// What the iPhone does with a set logged on the watch (`AppModel.receive`), on real models with real files, no watch
/// needed. tools/WatchQA/checks.sh copies this into the app and starts it; it writes PASS and FAIL lines to
/// Documents/watch-checks.txt. A new `AppModel()` is the app opened again after iOS closed it.
@MainActor
enum WatchChecks {
    private static var lines: [String] = []
    private static let documents = URL.documentsDirectory
    private static let support = URL.applicationSupportDirectory.appending(path: "Dossier")
    private static var log: URL { documents.appending(path: "Dossier log.txt") }

    private static func check(_ ok: Bool, _ what: String) {
        lines.append("QA \(ok ? "PASS" : "FAIL") checks: \(what)")
        if !ok { lines.append("QA log| " + saved.replacingOccurrences(of: "\n", with: "\nQA log| ")) }
    }

    private static var saved: String { (try? String(contentsOf: log, encoding: .utf8)) ?? "" }

    private static func day(_ back: Int) -> String { DayDate(Date()).adding(days: -back).logText }

    /// The app on a log whose last Push had bench and dips.
    private static func fresh(_ today: String = "") -> AppModel {
        try? FileManager.default.removeItem(at: documents.appending(path: "Backups"))
        for name in ["watch-sets", "prefs", "plans"] { try? FileManager.default.removeItem(at: support.appending(path: name + ".json")) }
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        try? #"{"onboarded":true,"setupDone":true,"tutorialSeen":true,"beginnerTipsSeen":true,"restSeconds":120}"#
            .write(to: support.appending(path: "prefs.json"), atomically: true, encoding: .utf8)
        let past = "\(day(7))\nPush\nBench Press-185-8/185-8/185-8/\nDips-12/12/\n\n\(day(1))\nPull\nRow-100-8/100-8/\n"
        try? (past + today).write(to: log, atomically: true, encoding: .utf8)
        return AppModel()
    }

    private static func started() -> AppModel {
        let model = fresh()
        model.start("Push", first: "Bench Press")
        return model
    }

    private static func tap(_ model: AppModel, ago: Double = 0, settled: Bool = true) -> WatchSet {
        var box = WatchOutbox()
        return box.add(model.watchState, settled: settled, at: Date().addingTimeInterval(-ago))
    }

    private static func sets(_ model: AppModel, _ name: String) -> [SetInput] {
        model.today.exercises.first { $0.name == name }?.sets ?? []
    }

    static func run() {
        // The normal tap.
        var model = started()
        var one = tap(model)
        check(model.receive(one) == .saved && sets(model, "Bench Press").count == 1, "a tap logs the set")
        check(saved.contains("Bench Press-185-"), "the set is in the file when the watch hears so")
        check(model.restEnds != nil, "its rest starts")
        check(model.watchState.setNumber == 2 && model.watchLedger.recent == [one.id], "the answer names the set, set 2 is next")
        _ = model.receive(one)
        check(sets(model, "Bench Press").count == 1, "the same tap again logs nothing")

        // iOS closed the app after the set was saved, before the answer.
        model = AppModel()
        check(model.receive(one) == .saved && sets(model, "Bench Press").count == 1, "sent again to the app opened again: still one")
        try? FileManager.default.removeItem(at: support.appending(path: "watch-sets.json"))
        model = AppModel()
        check(model.receive(one) == .skipped && sets(model, "Bench Press").count == 1, "even with the list of taps gone: still one")

        // The first set of a workout with nothing in the log, after iOS closed the app.
        model = started()
        one = tap(model, ago: 20)
        model = AppModel()
        check(!model.today.started, "a workout with nothing logged is gone with the app")
        check(model.receive(one) == .saved && sets(model, "Bench Press").count == 1 && model.today.day == "Push",
              "its first set brings the workout back")
        check(saved.contains("\(day(0))\nPush\nBench Press-185-"), "and is in the file")
        check(model.current == "Bench Press" && model.sessionActive, "the workout goes on from there")
        let left = model.restEnds?.timeIntervalSinceNow ?? 0
        check(left > 90 && left < 101, "the rest counts from the tap (\(Int(left)) s of 120 left)")

        // Two sets kept while the phone was away.
        model = started()
        var box = WatchOutbox()
        let phone = model.watchState
        for _ in 0..<2 { box.add(box.shown(phone), settled: true, at: Date().addingTimeInterval(-600)) }
        check(box.sets.map { model.receive($0) } == [.saved, .saved] && sets(model, "Bench Press").count == 2,
              "two kept sets are logged in order")
        check(model.restEnds == nil, "a rest that is long over does not start")

        // The phone moved to another exercise meanwhile.
        model = started()
        one = tap(model)
        model.select("Dips")
        check(model.receive(one) == .saved && sets(model, "Bench Press").count == 1 && sets(model, "Dips").isEmpty
              && model.current == "Dips", "a late set goes to its own exercise, the screen stays")

        // The same set typed on the phone.
        model = started()
        one = tap(model, ago: 60)
        model.logDraft()
        check(model.receive(one) == .skipped && sets(model, "Bench Press").count == 1, "logged by hand meanwhile: not twice")

        // Undone.
        model = started()
        one = tap(model)
        _ = model.receive(one)
        model.undo()
        _ = model.receive(one)
        check(sets(model, "Bench Press").isEmpty, "undone stays undone")

        // Finished before the last set came.
        model = started()
        _ = model.receive(tap(model))
        one = tap(model, ago: 60)
        _ = model.finish()
        check(model.receive(one) == .saved && sets(model, "Bench Press").count == 2 && model.workoutFinished,
              "a set after Finish is added, the workout stays finished")

        // Yesterday's set, with today's workout just started.
        model = started()
        let ticket = WatchTicket(date: DayDate(Date()).adding(days: -1), session: 1, day: "Pull", exercise: "Row",
                                 set: SetInput(weight: .number(100), reps: 5))
        var old = model.watchState
        (old.exercise, old.setNumber, old.ticket) = ("Row", 3, try? JSONEncoder().encode(ticket))
        box = WatchOutbox()
        one = box.add(old, settled: true)
        check(model.receive(one) == .saved && saved.contains("Row-100-8/100-8/100-5/") && !saved.contains(day(0)),
              "yesterday's set goes into yesterday")
        check(model.sessionProvisional && model.current == "Bench Press", "and the workout just started stays as it was")
        _ = model.receive(tap(model))
        check(saved.contains("100-5/") && saved.contains("\(day(0))\nPush\nBench Press-"), "both are in the file")

        // What counts: the numbers on the wrist, or the phone's while a + is on its way.
        model = started()
        one = tap(model)
        let shown = model.draft
        model.weightUp()
        _ = model.receive(one)
        check(sets(model, "Bench Press").first == shown, "the numbers on the wrist are logged")
        model = started()
        one = tap(model, settled: false)
        model.weightUp()
        let up = model.draft
        _ = model.receive(one)
        check(up != shown && sets(model, "Bench Press").first == up, "+ then Log set logs the new weight")

        // Skipped on the watch before the phone had the set.
        model = started()
        one = tap(model, ago: 5)
        one.restEnd = Date()
        _ = model.receive(one)
        check(model.restEnds == nil, "a rest skipped on the watch does not start again")

        // The log can't be opened yet.
        model = started()
        one = tap(model)
        try? FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: log.path)
        model = AppModel()
        check(model.receive(one) == .later, "a locked log: the watch keeps the set")
        try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: log.path)
        model.wake()
        check(model.receive(one) == .saved && sets(model, "Bench Press").count == 1, "unlocked: the set goes in")

        // Edit workout closed with X.
        model = started()
        _ = model.receive(tap(model))
        let (before, opened) = (model.text, Date())
        _ = model.receive(tap(model))
        model.revertLog(to: before, since: opened)
        check(sets(model, "Bench Press").count == 2, "Edit workout closed with X keeps a set that came in meanwhile")

        // Warm-ups.
        model = started()
        model.setWarmupMode(true)
        one = tap(model)
        check(one.warmup && model.receive(one) == .saved && model.currentWarmups.count == 1 && sets(model, "Bench Press").isEmpty,
              "a warm-up is logged as a warm-up")
        model.setWarmupMode(false)
        _ = model.receive(one)
        check(model.currentWarmups.count == 1 && sets(model, "Bench Press").isEmpty, "and never twice")

        // Undo on the watch.
        model = started()
        one = tap(model)
        _ = model.receive(one)
        let undo = model.watchState.undo
        check(undo != nil, "the rest after a set can be undone from the watch")
        model.undoFromWatch("another set")
        check(sets(model, "Bench Press").count == 1, "a late tap for another set takes back nothing")
        model.undoFromWatch(undo)
        check(sets(model, "Bench Press").isEmpty && model.restEnds == nil && model.watchState.setNumber == 1
                && model.draft.weight == .number(185), "Undo: the set is back to fix, and the rest stops")
        model.undoFromWatch(undo)
        _ = model.receive(one)
        check(sets(model, "Bench Press").isEmpty, "Undo twice, and the set sent again: still undone")
        check(model.receive(tap(model)) == .saved && sets(model, "Bench Press").count == 1 && model.watchState.undo != undo,
              "logged again after Undo: one set, with its own Undo")
        _ = model.receive(tap(model))
        _ = model.receive(tap(model))
        check(model.current == "Dips" && model.watchState.undo != nil, "the last set moves on to the next exercise")
        model.undoFromWatch(model.watchState.undo)
        check(model.current == "Bench Press" && sets(model, "Bench Press").count == 2 && model.watchState.setNumber == 3,
              "Undo goes back to the exercise the set was for")
        _ = model.receive(tap(model))
        model.select("Bench Press")
        model.editSet(at: 2, to: SetInput(weight: .number(190), reps: 8))
        check(model.watchState.undo == nil, "changed on the iPhone: nothing left to undo on the watch")
        model = started()
        model.setWarmupMode(true)
        _ = model.receive(tap(model))
        let warmup = model.currentWarmups.last
        model.undoFromWatch(model.watchState.undo)
        check(model.currentWarmups.isEmpty && model.warmupMode && model.draft == warmup && model.restEnds == nil,
              "Undo takes back a warm-up as a warm-up")

        // What the voice says when a rest ends.
        model = started()
        _ = model.receive(tap(model))
        // 4: bench in an old log keeps its range of 1 to 4 (`keepingOldBenchRange`), so 8 reps last time ask for its top.
        check(model.restSpeech == "Time's up. Bench Press. 185 for 4.",
              "the voice says the rest is over, then the next set: \(model.restSpeech)")
        _ = model.receive(tap(model))
        _ = model.receive(tap(model))
        check(model.restSpeech.hasPrefix("Time's up. Dips. "), "then the next exercise: \(model.restSpeech)")

        // The next set moves with the one before it.
        model = started()
        model.draft = SetInput(weight: .number(195), reps: 8)
        model.logDraft()
        check(model.draft.weight == .number(195), "10 more on set 1: 10 more on set 2 (\(model.draft))")

        lines.append("QA checks done")
        try? lines.joined(separator: "\n").write(to: documents.appending(path: "watch-checks.txt"), atomically: true, encoding: .utf8)
    }
}
