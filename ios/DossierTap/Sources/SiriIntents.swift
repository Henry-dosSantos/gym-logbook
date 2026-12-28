import AppIntents
import DossierCore

// "Log my set in Dossier" and "Undo my set in Dossier" (DossierShortcuts, AppRoute.swift). Apart from `LogSetIntent`,
// which is the button in Control Center and says nothing back: these answer, so they work with the phone out of sight.

struct SayLogSetIntent: AppIntent {
    static var title: LocalizedStringResource = "Log set with Siri"
    static var description = IntentDescription("Logs the set you are on and says which one it was.")
    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let words = await LiveWorkoutController.run { $0.logForSiri() }
        return .result(dialog: "\(words)")
    }
}

struct SayUndoSetIntent: AppIntent {
    static var title: LocalizedStringResource = "Undo set with Siri"
    static var description = IntentDescription("Takes back the last set you logged and says which one it was.")
    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let words = await LiveWorkoutController.run { $0.undoForSiri() }
        return .result(dialog: "\(words)")
    }
}

extension AppModel {
    /// Logs the set on screen, as the Watch does, and says so: "RDLs, 405 for 4. Logged. Rest is 1:30."
    func logForSiri() -> String {
        if let refusal = siriRefusal { return refusal }
        guard let name = current else { return "Pick an exercise in Dossier first." }
        guard cardioSpec(name) == nil else { return "\(properName(name)) is cardio. Log it in Dossier." }
        guard !needsWeight else { return "\(properName(name)) has no weight yet. Set it in Dossier first." }
        guard logRemotely(advancing: true) else { return "That set wasn’t logged. Open Dossier to log it." }
        let done = lastLogged.flatMap { logged in logged.sets.last.map { spoken($0.drops.last ?? $0, of: logged.exercise, warmup: logged.warmup) } }
        var words = "\(done ?? properName(name)). Logged."
        if let end = restEnds {
            words += " Rest is \(RestFormat.clock(Int(end.timeIntervalSince(now).rounded())))."
        }
        return words
    }

    /// Takes back the set logged last: "Undone. RDLs, 405 for 4 is next again."
    func undoForSiri() -> String {
        if let refusal = siriRefusal { return refusal }
        if let last = lastLogged, let set = last.sets.last {
            undoFromWatch(last.id)
            if let drop = set.drops.last { return "Undone. The drop set, \(spoken(drop, of: last.exercise, warmup: false)), is out of your log." }
            return "Undone. \(spoken(set, of: last.exercise, warmup: last.warmup)) is next again."
        }
        // iOS closed the app since, which only remembers the last set while it is open: the exercise on screen has it.
        guard let name = current, cardioSpec(name) == nil, !warmupMode, let set = currentSets.last else {
            return "There is no set to undo."
        }
        undo()
        if let drop = set.drops.last { return "Undone. The drop set, \(spoken(drop, of: name, warmup: false)), is out of your log." }
        return "Undone. \(spoken(set, of: name, warmup: false)) is next again."
    }

    private var siriRefusal: String? {
        if logProblem != nil || hasUnreadFiles { return "Dossier can’t read your log yet. Unlock your iPhone and try again." }
        return sessionActive ? nil : "No workout is going. Start one in Dossier first."
    }

    /// "RDLs, 405 for 4", "Pull Ups, 10 reps", "RDLs warm-up, 225 for 5".
    private func spoken(_ set: SetInput, of name: String, warmup: Bool) -> String {
        let shown = scale(for: name).set(set.plain)
        let load: String
        if shown.weight == nil || shown.failure || shown.measure != nil {
            load = Format.set(shown, units: unit(name))
        } else {
            load = "\(Format.weight(shown.weight)) for \(shown.countText)"
        }
        return "\(properName(name))\(warmup ? " warm-up" : ""), \(load)"
    }
}
