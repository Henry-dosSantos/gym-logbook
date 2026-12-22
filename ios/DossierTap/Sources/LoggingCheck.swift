import DossierCore
import Foundation

/// TEMPORARY: scripted check of the workout logging fixes, on the real model. Removed after its CI run.
@MainActor
enum LoggingCheck {
    static var out: [String] = []
    static func ok(_ name: String, _ pass: Bool, _ detail: @autoclosure () -> String = "") {
        out.append("QA \(pass ? "PASS" : "FAIL") \(name)\(pass ? "" : " | " + detail())")
    }
    static func at(_ day: Int, _ h: Int, _ m: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: day, hour: h, minute: m))!
    }
    static let base = """
    12/8/26
    Push
    Bench (warm-up)-135-8/185-5/
    Bench-225-5/225-5/215-6/
    Incline DB-80-8/80-8/
    Overhead Press-135-6/135-5/
    Superset:
    Tricep Pushdowns-70-12/70-11/
    Cable Flys-30-12/30-11/
    """

    static func run() async {
        let m = AppModel.shared
        func fresh() {
            AppModel.qaNow = at(15, 18, 0)
            do { try m.importLog(base, merge: false) } catch { ok("import", false, "\(error)") }
            m.start("Push")
        }
        func names() -> [String] { m.workoutSteps.map(\.name) }
        func set(_ w: Double, _ r: Int) -> SetInput { SetInput(weight: .number(w), reps: r) }

        // Deleting an exercise with nothing logged.
        fresh()
        ok("starts with last Push", names().count == 5, "\(names()) started \(m.today.started)")
        m.select("Incline DB")
        let del = m.deleteExerciseForUndo("Incline DB")
        ok("delete unlogged offers Undo", del != nil)
        ok("delete unlogged leaves the list", !names().contains("Incline DB") && names().count == 4, "\(names())")
        ok("next exercise comes up", m.current == "Overhead Press", "\(m.current ?? "nil")")
        ok("not suggested again", !m.next.contains("Incline DB"), "\(m.next)")
        if let del { ok("undo offered", m.canUndoDelete(del)); m.undoDeleteExercise(del) }
        ok("undo brings it back in place", names().firstIndex(of: "Incline DB") == 1 && m.current == "Incline DB", "\(names()) \(m.current ?? "nil")")
        _ = m.deleteExerciseForUndo("Incline DB")
        m.select("Bench"); m.logDraft()
        ok("still gone after a set", !names().contains("Incline DB"), "\(names())")
        m.saveNow()
        let again = AppModel()
        ok("still gone after a relaunch", !again.workoutSteps.map(\.name).contains("Incline DB") && again.today.setCount == 1, "\(again.workoutSteps.map(\.name)) \(again.today.setCount)")
        m.select("Incline DB")
        ok("picked again, it is back", names().contains("Incline DB"))
        let logged = m.deleteExerciseForUndo("Bench")
        ok("delete logged", logged != nil && !names().contains("Bench") && m.today.setCount == 0, "\(names())")
        if let logged {
            m.select("Overhead Press"); m.logDraft()
            ok("undo not offered after another set", !m.canUndoDelete(logged))
        }

        // Warm-up mode.
        fresh()
        m.select("Bench")
        m.setWarmupMode(true); m.draft = set(135, 5); m.logDraft()
        ok("watch log in warm-up mode is a warm-up", m.currentWarmups == [set(135, 5)] && m.currentSets.isEmpty, m.text)
        m.setWarmupMode(false); m.draft = set(225, 5); m.logDraft()
        m.beginEditingWarmup(0)
        m.editSet(at: 0, to: set(225, 3))
        ok("fixing a set leaves the warm-up tiles", m.draft == set(135, 5) && m.warmupMode, "\(m.draft)")
        m.changeEffort(.light); m.changeEffort(.full)
        ok("effort leaves the warm-up tiles", m.draft == set(135, 5), "\(m.draft)")
        m.undo()
        ok("undo leaves warm-up mode", !m.warmupMode && m.draft == set(225, 3) && m.currentSets.isEmpty && m.currentWarmups == [set(135, 5)], "\(m.draft) \(m.currentWarmups)")

        // Ramp.
        fresh()
        m.select("Bench")
        let filled = m.fillRamp()
        ok("ramp fills", filled > 0 && m.currentWarmups.count == filled, "\(filled)")
        m.unfillRamp(filled)
        ok("ramp undo, workout provisional again", m.currentWarmups.isEmpty && m.sessionProvisional, m.text)

        // Edited numbers.
        fresh()
        m.select("Overhead Press")
        m.draft.count += 0.5
        let half = m.draft
        m.select("Bench"); m.select("Overhead Press")
        ok("half rep survives switching", m.draft == half, "\(m.draft) vs \(half)")
        m.toggleFailure()
        let fail = m.draft
        m.select("Bench"); m.select("Overhead Press")
        ok("failure survives switching", m.draft == fail, "\(m.draft) vs \(fail)")

        // Supersets.
        fresh()
        ok("superset from last time", m.supersets.count == 1, "\(m.supersets)")
        m.select("Tricep Pushdowns"); m.logDraft()
        ok("superset moves on", m.current == "Cable Flys" && m.arrivedFrom != nil, "\(m.current ?? "nil")")
        ok("header written", m.text.components(separatedBy: "Superset:").count == 3, m.text)
        m.select("Tricep Pushdowns")
        m.editSet(at: 0, to: nil)
        ok("no empty header, provisional again", m.text.components(separatedBy: "Superset:").count == 2 && m.sessionProvisional, m.text)
        m.logDraft()
        _ = m.deleteExerciseForUndo("Tricep Pushdowns")
        ok("undo forgets the deleted partner", m.arrivedFrom == nil)
        fresh()
        m.select("Bench"); m.logDraft()
        m.joinSuperset("Overhead Press", onto: "Bench")
        m.moveStep("Incline DB", to: names().count - 1)
        m.renameExercise("Overhead Press", to: "Military Press")
        ok("rename keeps the superset", m.supersets.contains(["Bench", "Military Press"]), "\(m.supersets) \(names())")
        ok("rename keeps the time", m.lastActivity("Military Press") != nil)

        // Past midnight.
        fresh()
        AppModel.qaNow = at(15, 23, 50)
        m.select("Bench"); m.logDraft()
        m.moveStep("Overhead Press", to: 0)
        m.joinSuperset("Incline DB", onto: "Bench")
        m.setRemovedForCheck("Cable Flys")
        let order = names(), groups = m.supersets
        AppModel.qaNow = at(16, 0, 20)
        m.wake()
        ok("midnight: order", names() == order, "\(names()) vs \(order)")
        ok("midnight: supersets", m.supersets == groups && !groups.isEmpty, "\(m.supersets) vs \(groups)")
        ok("midnight: start and times", m.sessionStartedAt != nil && m.lastActivity("Bench") != nil)
        ok("midnight: date shown", m.sessionDate == DayDate(year: 2026, month: 12, day: 15), "\(m.sessionDate)")
        m.select("Bench"); m.logDraft()
        ok("midnight: same entry", m.text.contains("12/15") && !m.text.contains("12/16") && m.today.setCount == 2, m.text)
        ok("midnight: order after a set", Set(names()) == Set(order) && m.supersets == groups, "\(names()) \(m.supersets)")
        let hook = m.onFinished
        var finished: FinishedWorkout?
        m.onFinished = { finished = $0 }
        _ = m.finish()
        ok("midnight: Health workout", finished.map { $0.end > $0.start && $0.setCount == 2 } ?? false, "\(String(describing: finished))")
        fresh()
        AppModel.qaNow = at(15, 23, 58)
        AppModel.qaNow = at(16, 0, 5)
        m.wake()
        ok("midnight: a just started workout stays", m.sessionProvisional && m.today.started)
        AppModel.qaNow = at(16, 5, 0)
        m.wake()
        ok("4 am: an empty one ends", !m.today.started && !m.text.contains("12/15"), m.text)

        // Cardio counts as activity.
        fresh()
        m.select("Bench"); m.logDraft()
        AppModel.qaNow = at(15, 18, 50)
        m.logCardio(CardioEntry(activity: .walk, place: .indoor, minutes: 40))
        AppModel.qaNow = at(15, 18, 55)
        finished = nil
        _ = m.finish()
        ok("cardio: Health workout runs to the end", finished?.end == at(15, 18, 55), "\(String(describing: finished))")
        m.onFinished = hook

        // A Start link in the middle of a workout with nothing logged.
        fresh()
        AppRoute.shared.startWorkout()
        try? await Task.sleep(for: .milliseconds(1500))
        ok("start link keeps an empty workout", m.sessionProvisional && AppRoute.shared.tab == .workout, "\(m.today.started) \(AppRoute.shared.tab)")
        AppRoute.shared.tab = .today
        try? await Task.sleep(for: .milliseconds(1500))
        ok("leaving the tab still ends it", !m.today.started)

        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try? (out + ["QA DONE"]).joined(separator: "\n").write(to: dir.appendingPathComponent("logging-check.txt"), atomically: true, encoding: .utf8)
    }
}
