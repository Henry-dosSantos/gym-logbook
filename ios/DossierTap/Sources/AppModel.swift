import DossierCore
import DossierStore
import Foundation
import SwiftUI

/// Small app state that is not part of the log.
struct Prefs: Codable, Equatable {
    /// The date ("12/2") the user tapped Finish, so Home shows the summary instead of the workout.
    var finished: String?
    /// Label only: the log has no units.
    var units: String = "lb"
    /// The effort last chosen on Home, offered again next time.
    var effort: Effort = .full
    /// The date ("12/2") the "Tough day?" prompt was dismissed, so it stays away for the rest of the day.
    var lightPromptDismissed: String?

    init() {}

    /// Tolerant of older files: every key is optional, so a prefs file from before a key existed still loads.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        finished = try c.decodeIfPresent(String.self, forKey: .finished)
        units = try c.decodeIfPresent(String.self, forKey: .units) ?? "lb"
        effort = try c.decodeIfPresent(Effort.self, forKey: .effort) ?? .full
        lightPromptDismissed = try c.decodeIfPresent(String.self, forKey: .lightPromptDismissed)
    }

    private enum CodingKeys: String, CodingKey {
        case finished, units, effort, lightPromptDismissed
    }
}

/// Holds the log text (the source of truth, same format as the web app), and everything the screens show,
/// worked out again after each change. Every tap becomes one edit to the text.
@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var text: String
    @Published private(set) var settings: Settings
    @Published private(set) var prefs: Prefs
    @Published private(set) var saveError: String?

    // Derived from the text; refreshed by `refresh()`.
    @Published private(set) var today: TodayState
    @Published private(set) var choices: [DayChoice] = []
    @Published private(set) var next: [String] = []
    @Published private(set) var last: LastTime?
    @Published private(set) var target = 3

    /// The exercise on screen, and the set the buttons are building.
    @Published private(set) var current: String?
    @Published var draft = SetInput(weight: nil, reps: 8)
    @Published private(set) var step: Double = 5
    /// When the last set was logged, for the rest timer.
    @Published private(set) var lastSetAt: Date?

    /// The effort picked on Home for the day about to start, and why it was chosen for you (a long break).
    @Published private(set) var effort: Effort = .full
    @Published private(set) var effortReason: String?
    /// "Tough day?" is on screen: the last set fell well short of the suggestion on a full day.
    @Published private(set) var showLightPrompt = false
    /// The set the buttons were prefilled with, to compare with what was logged.
    private var suggested: SetInput?

    private(set) var doc: Doc
    private let store: TextStore?
    private var saveTask: Task<Void, Never>?

    init() {
        let store = try? TextStore.applicationSupport()
        self.store = store
        let text = ((try? store?.load("text")) ?? nil) ?? ""
        var settings = defaultSettings
        if let data = (try? store?.loadData("settings")) ?? nil,
           let saved = try? JSONDecoder().decode(Settings.self, from: data) {
            settings = saved
        }
        var prefs = Prefs()
        if let data = (try? store?.loadData("prefs")) ?? nil,
           let saved = try? JSONDecoder().decode(Prefs.self, from: data) {
            prefs = saved
        }
        self.text = text
        self.settings = settings
        self.prefs = prefs
        doc = parseDoc(text)
        today = todayState(doc, settings, Date())
        let starting = startingEffort(doc, remembered: prefs.effort, Date())
        effort = starting.effort
        effortReason = starting.reason
        refresh()
        pickCurrent()
    }

    var now: Date { Date() }

    /// Today's workout is underway (started and not finished).
    var inWorkout: Bool { today.started && prefs.finished != today.date }

    /// Today's effort once the day is started, as written in the log.
    var todayEffort: Effort { todayEntry(doc, now).map(effortOf) ?? .full }

    var currentSets: [SetInput] {
        guard let current else { return [] }
        let key = exerciseKey(current, settings.aliases)
        return today.exercises.first(where: { $0.key == key })?.sets ?? []
    }

    /// Enough sets of the current exercise for today (as many as last time).
    var currentDone: Bool { current != nil && currentSets.count >= target }

    var allNames: [String] { allExercises(doc, settings) }

    // MARK: Actions

    func start(_ day: String) {
        apply(startDay(text, day, now, effort: effort))
        setPrefs { $0.finished = nil }
        pickCurrent()
    }

    /// The effort picked on Home: remembered for next time, and no longer "chosen for you".
    func chooseEffort(_ new: Effort) {
        effort = new
        effortReason = nil
        setPrefs { $0.effort = new }
    }

    /// Switches today's effort mid-workout and fills the current set again to match.
    func changeEffort(_ new: Effort) {
        apply(setEffort(text, new, now))
        showLightPrompt = false
        if let current { draft = fill(current) }
    }

    func acceptLight() { changeEffort(.light) }

    func dismissLightPrompt() {
        showLightPrompt = false
        setPrefs { $0.lightPromptDismissed = today.date }
    }

    func select(_ name: String) {
        current = name
        showLightPrompt = false
        refreshCurrent()
        draft = fill(name)
    }

    func logDraft() {
        guard let current else { return }
        let missed = todayEffort == .full && suggested.map { missedBadly(suggested: $0, logged: draft) } == true
        apply(logSet(text, current, draft, settings, now))
        lastSetAt = now
        draft = fill(current)
        if missed && prefs.lightPromptDismissed != today.date { showLightPrompt = true }
    }

    func undo() {
        guard let current, let removed = currentSets.last else { return }
        apply(undoSet(text, current, settings, now))
        // Back to the set that was taken back, ready to fix and log again.
        draft = removed
        suggested = nil
        showLightPrompt = false
        if currentSets.isEmpty { lastSetAt = nil }
    }

    func goNext() {
        if let name = next.first { select(name) }
    }

    func rename(_ day: String) { apply(setDay(text, day, now)) }

    func finish() { setPrefs { $0.finished = today.date } }

    func resume() {
        setPrefs { $0.finished = nil }
        pickCurrent()
    }

    // Weight and reps buttons.

    func weightUp() {
        switch draft.weight {
        case nil: draft.weight = .number(step)
        case let .number(w): draft.weight = .number(snap(w + step))
        case .max: break
        }
    }

    func weightDown() {
        switch draft.weight {
        case nil: break
        case let .number(w): draft.weight = w - step <= 0 ? nil : .number(snap(w - step))
        case .max: draft.weight = .number(heaviest(doc, settings, current ?? "") ?? 100)
        }
    }

    func repsUp() { draft.reps = min(draft.reps + 1, 100) }
    func repsDown() { draft.reps = max(draft.reps - 1, 1) }
    func togglePair() { draft.pair.toggle() }

    // MARK: Settings and the log

    func updateSettings(_ new: Settings) {
        settings = new
        if let data = try? JSONEncoder().encode(new) { try? store?.saveData("settings", data) }
        refresh()
        refreshCurrent()
    }

    func setUnits(_ units: String) { setPrefs { $0.units = units } }

    /// Replaces the whole log (Paste in Settings).
    func replaceLog(_ new: String) {
        apply(new.replacingOccurrences(of: "\r\n", with: "\n"))
        pickCurrent()
    }

    /// The day may have changed while the app was away.
    func wake() {
        refresh()
        if !today.started {
            let starting = startingEffort(doc, remembered: prefs.effort, now)
            effort = starting.effort
            effortReason = starting.reason
        }
        if current == nil || !today.started { pickCurrent() }
    }

    // MARK: Internals

    /// The next set for `name` at today's effort, remembered as the suggestion.
    private func fill(_ name: String) -> SetInput {
        let set = prefill(doc, settings, name, today: currentSets, now, effort: todayEffort)
        suggested = set
        return set
    }

    private func snap(_ w: Double) -> Double { (w * 100).rounded() / 100 }

    private func apply(_ new: String) {
        guard new != text else { return }
        text = new
        doc = parseDoc(new)
        refresh()
        refreshCurrent()
        scheduleSave()
    }

    private func refresh() {
        today = todayState(doc, settings, now)
        choices = dayChoices(doc)
        next = upNext(doc, settings, now, current: current, dayKey: today.started ? nil : choices.first?.key)
    }

    private func refreshCurrent() {
        next = upNext(doc, settings, now, current: current, dayKey: today.started ? nil : choices.first?.key)
        guard let current else {
            last = nil
            target = 3
            return
        }
        last = lastTime(doc, settings, current, now)
        target = targetSets(doc, settings, current, now, effort: todayEffort)
        step = weightStep(doc, settings, current)
    }

    /// The exercise to show on opening: the last one touched today if it still needs sets, else the next one.
    private func pickCurrent() {
        if let latest = today.exercises.last,
           latest.sets.count < targetSets(doc, settings, latest.name, now, effort: todayEffort) {
            select(latest.name)
        } else if today.started, let name = upNext(doc, settings, now).first {
            select(name)
        } else {
            current = nil
            refreshCurrent()
        }
    }

    private func setPrefs(_ change: (inout Prefs) -> Void) {
        change(&prefs)
        if let data = try? JSONEncoder().encode(prefs) { try? store?.saveData("prefs", data) }
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    func saveNow() {
        guard let store else { return }
        do {
            try store.save("text", text)
            saveError = nil
        } catch {
            saveError = "Could not save: \(error.localizedDescription)"
        }
    }
}
