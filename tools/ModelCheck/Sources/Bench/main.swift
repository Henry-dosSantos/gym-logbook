import DossierCore
import Foundation
@testable import Model

func ms(_ body: () -> Void) -> Double {
    let d = ContinuousClock().measure(body)
    return Double(d.components.seconds) * 1000 + Double(d.components.attoseconds) / 1e15
}

@MainActor var times: [(String, [Double])] = []
@MainActor func note(_ what: String, _ body: () -> Void) {
    let t = ms(body)
    if let i = times.firstIndex(where: { $0.0 == what }) { times[i].1.append(t) } else { times.append((what, [t])) }
}

@MainActor func run() {
    var model: AppModel!
    note("launch") { model = AppModel() }
    let m = model!
    Disk.waits = false
    guard m.logProblem == nil, m.doc.entries.count > 50 else { fatalError("log not loaded: \(m.logProblem as Any) \(m.logURL as Any) \(m.doc.entries.count)") }
    print("lines \(m.doc.lines.count) entries \(m.doc.entries.count) started \(m.today.started)")
    // LOOP=start or LOOP=widgets: one thing over and over, for a profiler.
    if let loop = ProcessInfo.processInfo.environment["LOOP"] {
        m.start("Push")
        for n in 0..<300 {
            if loop == "start" { m.leaveWorkout(); note(loop) { m.start(n % 2 == 0 ? "Pull" : "Push") } }
            if loop == "widgets" { m.draft = SetInput(weight: .number(100), reps: 5); m.logDraft(); note(loop) { _ = WidgetPublisher.snapshot(of: m) } }
        }
        return times.forEach { print($0.0, $0.1.sorted()[$0.1.count / 2]) }
    }
    note("start") { m.start("Push") }
    func after(_ s: String) {
        note("  \(s): lock screen, watch, alert") { _ = m.liveState; _ = m.watchState; _ = m.restAlert; _ = m.restPlates }
        note("  \(s): page") {
            _ = m.workoutSteps; _ = m.loggedSteps; _ = m.gains(m.current ?? "", m.currentSets)
            if let c = m.current { _ = m.lastNote(c); _ = m.recordIndex(entry: m.currentEntry, c); _ = m.progressionHint(c); _ = m.currentRamp; _ = m.currentSupportsEach }
        }
        note("  \(s): tabs behind") { _ = m.weekStrip(); _ = m.dayContents(m.todayDate); _ = m.offeredDays }
        note("  \(s): widgets") { _ = WidgetPublisher.snapshot(of: m) }
        note("  \(s): save") { m.saveNow() }
        note("  \(s): history") { _ = m.history }
        note("  \(s): progress") { _ = m.progressExercises }
        note("  \(s): names") { _ = m.allNames }
        note("  \(s): chart") { _ = m.chart(for: m.key("Bench")) }
    }
    for step in m.workoutSteps.prefix(4) {
        note("select") { m.select(step.name) }
        after("select")
        for _ in 0..<3 {
            if m.draft.weight == nil { m.draft.weight = .number(100) }
            note("log set") { m.logDraft() }
            after("log set")
        }
        note("undo") { m.undo() }
        after("undo")
        note("log set") { m.logDraft() }
        note("edit set") { m.editSet(at: 0, to: SetInput(weight: .number(95), reps: 7)) }
    }
    let old = m.doc.entries.dropLast(40).last { $0.lines.contains { $0.kind == .exercise && !isWarmupLine($0) } }!.index
    let ex = m.doc.entries[old].lines.first { $0.kind == .exercise }!.name!
    note("edit an old set") { m.editSet(entry: old, ex, at: 0, to: SetInput(weight: .number(95), reps: 7)) }
    after("edit an old set")
    note("setting") { m.setShowRPE(!m.prefs.showRPE) }
    note("finish") { m.finish() }
    for (what, t) in times {
        let s = t.sorted()
        print(String(format: "%7.2f ms median  %7.2f max  %3d  ", s[s.count / 2], s.last!, s.count) + what)
    }
}
MainActor.assumeIsolated { run() }
