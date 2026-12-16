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
    /// The user's other sport (their own word, e.g. "BJJ"), the weekday numbers (1 Sunday ... 7 Saturday) they
    /// train it, and the effort to lift at on those days.
    var sportName: String = ""
    var sportDays: [Int] = []
    var sportEffort: Effort = .maintain
    /// The date ("12/2") apartment mode was switched on. It only counts on that date, so it resets every day.
    var apartmentDate: String?
    /// Exercise keys the apartment gym cannot do.
    var apartmentUnavailable: [String] = []
    /// How day types cycle, and the user's own list for `.custom`.
    var split: SplitPreset = .auto
    var customSplit: [String] = []
    /// Rest timer: on by default (it can be turned off in Settings or the workout's title menu).
    var restTimer = true
    /// 1:30 unless Settings says otherwise. A saved value is kept.
    var restSeconds = 90
    /// A notification when the rest ends (with the rest timer on). On by default: it is how the phone buzzes with
    /// the screen off.
    var restNotify = true
    /// The welcome screen has been dealt with (started fresh or imported), or the log already had workouts.
    var onboarded = false
    /// Exercise keys hidden from the picker's lists (a typo, one you no longer do). Searching still finds them.
    var hiddenExercises: [String] = []
    /// "dark" (the default), "light" or "system".
    var appearance: String = "dark"
    /// The first-run walkthrough has been finished or skipped. Missing in older files, so people who set up before the
    /// tutorial existed see it once too.
    var tutorialSeen = false
    /// Kept so an older prefs file still loads. Swipes no longer rewrite it.
    var workoutOrder: [String] = []
    var workoutOrderDate: String = ""
    /// Completed warm-up sets leave the exercise screen. Off, they stay, marked with a W.
    var hideWarmups = true
    /// Shake the phone to capture the screen and write a report. On unless turned off.
    var shakeToReport = true
    /// The schedule the user chose (rotation or weekly). Nil until they touch it: the one guessed from the log is used.
    var schedule: Schedule?
    /// The first hint that the day name swipes and taps has been seen.
    var seenDayHint = false

    init() {}

    /// Tolerant of older files: every key is optional, so a prefs file from before a key existed still loads.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        finished = try c.decodeIfPresent(String.self, forKey: .finished)
        units = try c.decodeIfPresent(String.self, forKey: .units) ?? "lb"
        effort = try c.decodeIfPresent(Effort.self, forKey: .effort) ?? .full
        lightPromptDismissed = try c.decodeIfPresent(String.self, forKey: .lightPromptDismissed)
        // Older files called these bjjDays and bjjEffort.
        let old = try decoder.container(keyedBy: LegacyKeys.self)
        sportName = try c.decodeIfPresent(String.self, forKey: .sportName) ?? ""
        sportDays = try c.decodeIfPresent([Int].self, forKey: .sportDays)
            ?? old.decodeIfPresent([Int].self, forKey: .bjjDays) ?? []
        sportEffort = try c.decodeIfPresent(Effort.self, forKey: .sportEffort)
            ?? old.decodeIfPresent(Effort.self, forKey: .bjjEffort) ?? .maintain
        apartmentDate = try c.decodeIfPresent(String.self, forKey: .apartmentDate)
        apartmentUnavailable = try c.decodeIfPresent([String].self, forKey: .apartmentUnavailable) ?? []
        split = try c.decodeIfPresent(SplitPreset.self, forKey: .split) ?? .auto
        customSplit = try c.decodeIfPresent([String].self, forKey: .customSplit) ?? []
        restTimer = try c.decodeIfPresent(Bool.self, forKey: .restTimer) ?? true
        restSeconds = try c.decodeIfPresent(Int.self, forKey: .restSeconds) ?? 90
        restNotify = try c.decodeIfPresent(Bool.self, forKey: .restNotify) ?? true
        onboarded = try c.decodeIfPresent(Bool.self, forKey: .onboarded) ?? false
        hiddenExercises = try c.decodeIfPresent([String].self, forKey: .hiddenExercises) ?? []
        appearance = try c.decodeIfPresent(String.self, forKey: .appearance) ?? "dark"
        tutorialSeen = try c.decodeIfPresent(Bool.self, forKey: .tutorialSeen) ?? false
        workoutOrder = try c.decodeIfPresent([String].self, forKey: .workoutOrder) ?? []
        workoutOrderDate = try c.decodeIfPresent(String.self, forKey: .workoutOrderDate) ?? ""
        hideWarmups = try c.decodeIfPresent(Bool.self, forKey: .hideWarmups) ?? true
        shakeToReport = try c.decodeIfPresent(Bool.self, forKey: .shakeToReport) ?? true
        schedule = try c.decodeIfPresent(Schedule.self, forKey: .schedule)
        seenDayHint = try c.decodeIfPresent(Bool.self, forKey: .seenDayHint) ?? false
    }

    private enum CodingKeys: String, CodingKey {
        case finished, units, effort, lightPromptDismissed, sportName, sportDays, sportEffort, apartmentDate, apartmentUnavailable
        case split, customSplit, restTimer, restSeconds, restNotify, onboarded, hiddenExercises, appearance, tutorialSeen
        case workoutOrder, workoutOrderDate, hideWarmups, shakeToReport, schedule, seenDayHint
    }

    private enum LegacyKeys: String, CodingKey {
        case bjjDays, bjjEffort
    }
}

/// One line of Home's plan: an exercise and the set the app expects to start it with.
struct PlanItem: Identifiable {
    let name: String
    let set: SetInput?
    /// Every planned set, in order (each can have its own weight and reps).
    var sets: [SetInput] = []
    var id: String { name }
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
    /// `next` with the set each would start with at today's effort and place, for the Workout's Up next card.
    @Published private(set) var upNextPlan: [PlanItem] = []
    @Published private(set) var last: LastTime?
    @Published private(set) var target = 3
    /// Worked out together with `today` after each change, so views read them without scanning the log again.
    @Published private(set) var todayEffort: Effort = .full
    @Published private(set) var apartment = false
    @Published private(set) var note: String?
    /// The schedule worked out from the log; used until the user picks one.
    @Published private(set) var inferredSchedule = Schedule()
    /// Today is a rest day (planned, or the schedule says so) and no workout has been started.
    @Published private(set) var todayRest = false

    /// The exercise on screen, and the set the buttons are building.
    @Published private(set) var current: String?
    @Published var draft = SetInput(weight: nil, reps: 8)
    /// What − and + move the weight by: 5 lb or 2.5 kg (the smallest plate pair), regardless of the jumps in the history.
    var step: Double { prefs.units == "kg" ? 2.5 : 5 }
    /// When the last set was logged, for the rest timer.
    @Published private(set) var lastSetAt: Date?

    /// The effort picked on Home for the day about to start, and why it was chosen for you (a long break).
    @Published private(set) var effort: Effort = .full
    @Published private(set) var effortReason: String?
    /// The day picked on Home (its key); nil means the predicted one, the first choice.
    @Published private(set) var selectedDayKey: String?
    /// The rest timer: when it ends (nil when not running), how long it was, the whole seconds left, and a count
    /// that goes up each time it runs out (for the finish haptic). Only the model's own loop changes them.
    @Published private(set) var restEnds: Date?
    @Published private(set) var restTotal: TimeInterval = 0
    @Published private(set) var restRemaining = 0
    @Published private(set) var restFinished = 0
    private var restTask: Task<Void, Never>?

    /// "Tough day?" is on screen: the last set fell well short of the suggestion on a full day.
    @Published private(set) var showLightPrompt = false
    /// The set the buttons were prefilled with, to compare with what was logged.
    private var suggested: SetInput?

    private(set) var doc: Doc
    /// Home's plan per day key, until something it depends on changes.
    private var planCache: [String: [PlanItem]] = [:]
    /// Personal-record stars, worked out once per change to the log (see recordStars).
    private var recordCache: [RecordSlot: Int]?
    private var recordCacheText: String?

    /// The set of an exercise in entry that set a personal record, if any.
    func recordIndex(entry: Int?, _ name: String) -> Int? {
        guard let entry else { return nil }
        if recordCache == nil || recordCacheText != doc.text {
            recordCache = recordStars(doc, settings)
            recordCacheText = doc.text
        }
        return recordCache?[RecordSlot(entry: entry, key: key(name))]
    }

    /// Today's entry in the log, while a workout is under way.
    var currentEntry: Int? { todayIndex }
    /// Home's "Last Pull" card per day key; the log only changes through `refresh()`.
    private var lastSessionCache: [String: LastSessionSummary?] = [:]
    /// How many plan rows get a starting weight (Home shows this many).
    static let planShown = 14
    private let store: TextStore?
    /// The log itself: Documents/"Dossier log.txt", visible in the Files app and in the device's iCloud backup.
    private let logStore: TextStore?
    /// Dated copies of the log in Documents/Backups.
    let backups: BackupStore?
    private var saveTask: Task<Void, Never>?

    /// Set by the iCloud Drive mirror (CloudSync, app layer): called with the text after every local save.
    var onSaved: ((String) -> Void)?
    /// Set by the iCloud Drive mirror: called when the app comes back to the foreground.
    var onWake: (() -> Void)?

    init() {
        let store = try? TextStore.applicationSupport()
        self.store = store
        let logStore = try? LogLocation.documents()
        self.logStore = logStore
        backups = try? BackupStore.documents()
        // Earlier builds kept the log in Application Support as "text"; copy it once (never overwriting).
        if let store, let logStore { _ = try? LogLocation.migrate(from: store, to: logStore) }
        let text = ((try? logStore?.load(logFileName)) ?? nil)
            ?? ((try? store?.load("text")) ?? nil) ?? ""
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
        // A log that already has workouts means the welcome screen has nothing to offer.
        if !text.isEmpty { prefs.onboarded = true }
        self.text = text
        self.settings = settings
        self.prefs = prefs
        doc = parseDoc(text)
        today = todayState(doc, settings, Date())
        let starting = startingEffort(doc, remembered: prefs.effort, Date(), bjjDays: Set(prefs.sportDays),
                                      bjjEffort: prefs.sportEffort, sportName: prefs.sportName)
        effort = starting.effort
        effortReason = starting.reason
        refresh()
        pickCurrent()
    }

    var now: Date { Date() }

    /// Today's workout is underway (started and not finished).
    var inWorkout: Bool { today.started && prefs.finished != today.date && !atHome }

    /// Today's workout is done (Finish was tapped).
    var workoutFinished: Bool { today.started && prefs.finished == today.date }

    /// Home was tapped mid-workout: Home shows, the workout waits. Not saved; reopening the app goes back in.
    @Published var atHome = false

    /// Every past workout, oldest first, for the calendar.
    var history: [WorkoutDay] { workoutDays(doc, settings, now) }

    /// Fixes set `index` of `name` in any workout (nil deletes it), from the calendar.
    func editSet(entry: Int, _ name: String, at index: Int, to set: SetInput?) {
        apply(DossierCore.editSet(text, entry: entry, name, index, set, settings))
        if let current { draft = fill(current) }
    }

    /// First launch with nothing to show yet: the welcome screen.
    var showWelcome: Bool { !prefs.onboarded }

    var currentSets: [SetInput] {
        guard let current else { return [] }
        let key = exerciseKey(current, settings.aliases)
        return today.exercises.first(where: { $0.key == key })?.sets ?? []
    }

    /// The exercise on screen as logged today (its sets and notes); nil before its first set.
    var currentExercise: TodayExercise? {
        guard let current else { return nil }
        let key = exerciseKey(current, settings.aliases)
        return today.exercises.first(where: { $0.key == key })
    }

    /// Today's entry, by its position in the log.
    private var todayIndex: Int? { todayEntry(doc, now)?.index }

    /// Takes `name` out of today's workout: every set and note of it. If it was on screen, the next exercise comes up.
    func deleteExercise(_ name: String) {
        guard let entry = todayIndex else { return }
        let gone = key(name)
        apply(DossierCore.deleteExercise(text, entry: entry, name, settings))
        if let current, key(current) == gone {
            skipRest()
            lastSetAt = nil
            showLightPrompt = false
            self.current = nil
            pickCurrent()
        }
    }

    /// The note on `name` itself for today; empty removes it.
    func setExerciseNote(_ name: String, _ note: String) {
        guard let entry = todayIndex else { return }
        apply(DossierCore.setExerciseNote(text, entry: entry, name, note, settings))
    }

    /// The note on set `index` of the exercise on screen; empty removes it.
    func setSetNote(at index: Int, _ note: String) {
        guard let current, let entry = todayIndex else { return }
        apply(DossierCore.setSetNote(text, entry: entry, current, index, note, settings))
    }

    /// The whole stack: written "max" in the log.
    func setMax() { draft.weight = .max }

    /// Enough sets of the current exercise for today (as many as last time).
    var currentDone: Bool { current != nil && currentSets.count >= target }

    func saveNote(_ new: String) { apply(setWorkoutNote(text, new, now)) }

    var allNames: [String] { allExercises(doc, settings).map(properName) }

    /// Exercise keys the apartment gym cannot do.
    var unavailable: Set<String> { Set(prefs.apartmentUnavailable) }

    /// Exercises done in apartment sessions, for the picker.
    var apartmentNames: [String] { apartmentExercises(doc, settings).map(properName) }

    func key(_ name: String) -> String { exerciseKey(name, settings.aliases) }

    /// The days of the chosen split; nil to learn the rotation from the log.
    private var splitDays: [String]? {
        switch prefs.split {
        case .auto: return nil
        case .custom: return prefs.customSplit.isEmpty ? nil : prefs.customSplit
        default: return prefs.split.days
        }
    }

    // MARK: Actions

    /// The day Home would start: the one picked, else the predicted one.
    var selectedChoice: DayChoice? {
        choices.first(where: { $0.key == selectedDayKey }) ?? choices.first
    }

    func selectDay(_ key: String) { selectedDayKey = key }

    /// The "reads your mind" preview for Home: the exercises of `day` in order, each with the set it would start
    /// with at the effort and apartment setting picked now.
    func plan(for day: DayChoice) -> [PlanItem] {
        if let hit = planCache[day.key] { return hit }
        // A plan made on the calendar for today wins over the prediction.
        if let planned = todayPlan, normalizeDay(planned.dayName).key == day.key {
            let items = planned.exercises.map { PlanItem(name: $0.name, set: $0.sets.first, sets: $0.sets) }
            planCache[day.key] = items
            return items
        }
        let now = self.now
        // The 3-4 exercises this day usually has, not every exercise ever done on it.
        let names = usualExercises(doc, settings, now, dayKey: day.key, apartment: apartment, unavailable: unavailable)
            .map(properName)
        // Only the rows Home shows get a set; the rest are just counted.
        let items = names.enumerated().map { i, name -> PlanItem in
            guard i < Self.planShown else { return PlanItem(name: name, set: nil) }
            // Every set the workout screen would offer, set by set, so a pyramid keeps its shape.
            var sets: [SetInput] = []
            if let predicted = predictedSets(doc, settings, name, now, effort: effort, apartment: apartment,
                                             units: prefs.units) {
                sets = predicted
            } else {
                let n = targetSets(doc, settings, name, now, effort: effort, apartment: apartment)
                for _ in 0..<max(1, n) {
                    sets.append(prefill(doc, settings, name, today: sets, now, effort: effort, apartment: apartment,
                                        units: prefs.units))
                }
            }
            return PlanItem(name: name, set: sets.first, sets: sets)
        }
        planCache[day.key] = items
        return items
    }

    /// The last session of `day` before today (date and each exercise's first set); nil if never done.
    func lastSession(for day: DayChoice) -> LastSessionSummary? {
        if let hit = lastSessionCache[day.key] { return hit }
        let summary = lastSessionSummary(doc, settings, dayKey: day.key, now)
        lastSessionCache[day.key] = .some(summary)
        return summary
    }

    func start(_ day: String) {
        selectedDayKey = nil
        apply(startDay(text, day, now, effort: effort, apartment: apartment))
        setPrefs { $0.finished = nil }
        pickCurrent()
    }

    /// Another workout today, after the one already logged. The earlier session stays in the log.
    func startSession(_ day: String) {
        apply(DossierCore.startSession(text, day, now, effort: effort, apartment: apartment))
        setPrefs {
            $0.finished = nil
            $0.workoutOrder = []
            $0.workoutOrderDate = ""
        }
        atHome = false
        pickCurrent()
    }

    /// The one line the finish screen leads with.
    var insightHeadline: String {
        let key = today.day?.lowercased()
        let match = choices.first { $0.key == key || $0.name.lowercased() == key }
        let planned = match.map { plan(for: $0).map(\.name) } ?? []
        return workoutInsight(doc, settings, now, planned: planned).headline
    }

    /// Starts the day on a chosen exercise instead of the predicted first one (a tap on a Home plan row).
    func start(_ day: String, first name: String) {
        start(day)
        select(name)
    }

    /// The effort picked on Home: remembered for next time, and no longer "chosen for you".
    func markDayHintSeen() {
        guard !prefs.seenDayHint else { return }
        setPrefs { $0.seenDayHint = true }
    }

    func chooseEffort(_ new: Effort) {
        effort = new
        effortReason = nil
        setPrefs { $0.effort = new }  // also drops the cached plan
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

    /// Home's apartment switch before the day starts; the day menu's toggle once it has.
    func toggleApartment() { setApartment(!apartment) }

    func setApartment(_ on: Bool) {
        if today.started {
            apply(setTags(text, DayTags(effort: todayEffort, apartment: on), now))
            if let current { draft = fill(current) }
        } else {
            setPrefs { $0.apartmentDate = on ? today.date : nil }
            refreshAll()
        }
    }

    /// Marks an exercise as not possible at the apartment gym (or possible again).
    func setUnavailable(_ name: String, _ unavailable: Bool) {
        let k = key(name)
        setPrefs {
            $0.apartmentUnavailable.removeAll { $0 == k }
            if unavailable { $0.apartmentUnavailable.append(k) }
        }
        refreshAll()
    }

    func setSportName(_ name: String) {
        setPrefs { $0.sportName = name }
        rerunStartingEffort()
    }

    func setSportDays(_ days: [Int]) {
        setPrefs { $0.sportDays = days.sorted() }
        rerunStartingEffort()
    }

    func setSportEffort(_ new: Effort) {
        setPrefs { $0.sportEffort = new }
        rerunStartingEffort()
    }

    /// The schedule in force: the one the user chose, else the one guessed from the log.
    var schedule: Schedule { prefs.schedule ?? inferredSchedule }

    /// Saves the user's choice of schedule; from then on it is theirs, not a guess.
    func setSchedule(_ new: Schedule) {
        var chosen = new
        chosen.guessed = false
        setPrefs { $0.schedule = chosen }
        refreshAll()
    }

    func setSplit(_ new: SplitPreset) {
        setPrefs { $0.split = new }
        refresh()
    }

    func setCustomSplit(_ days: [String]) {
        setPrefs { $0.customSplit = days }
        refresh()
    }

    func setRestTimer(_ on: Bool) {
        setPrefs { $0.restTimer = on }
        if !on { skipRest() }
    }

    /// Hidden from the picker's lists (still found by search).
    var hidden: Set<String> { Set(prefs.hiddenExercises) }

    func setHidden(_ name: String, _ hide: Bool) {
        let k = key(name)
        setPrefs {
            $0.hiddenExercises.removeAll { $0 == k }
            if hide { $0.hiddenExercises.append(k) }
        }
    }

    func setAppearance(_ value: String) { setPrefs { $0.appearance = value } }

    // Warm-ups: their own "Name (warm-up)-" line. Left out of volume, bests, and progress. They do not start the rest timer.

    /// Today's warm-up sets of the exercise on screen.
    var currentWarmups: [SetInput] {
        guard let current else { return [] }
        return todayWarmups(doc, settings, current, now)
    }

    /// Logs the set on the buttons as a warm-up. It does not count toward volume, bests, or progress,
    /// and it does not start the rest timer or the Lock Screen countdown.
    func logWarmup() {
        guard let current else { return }
        apply(DossierCore.logWarmup(text, current, draft, settings, now))
    }

    /// Removes today's warm-up set `index` of the exercise on screen.
    func deleteWarmup(_ index: Int) {
        guard let current, let entry = todayEntry(doc, now) else { return }
        apply(DossierCore.deleteWarmup(text, entry: entry.index, current, index, settings))
    }

    /// The warm-up sets of `name` in any workout, for the calendar.
    func warmups(entry: Int, _ name: String) -> [SetInput] {
        guard doc.entries.indices.contains(entry) else { return [] }
        return DossierCore.warmups(doc.entries[entry], name, settings)
    }

    /// Removes a whole past workout, from the calendar.
    func deleteWorkout(entry: Int) {
        apply(DossierCore.deleteWorkout(text, entry: entry))
        if let current { draft = fill(current) }
    }

    func setRestSeconds(_ seconds: Int) { setPrefs { $0.restSeconds = seconds } }

    func setRestNotify(_ on: Bool) { setPrefs { $0.restNotify = on } }

    func setHideWarmups(_ on: Bool) { setPrefs { $0.hideWarmups = on } }

    func setShakeToReport(_ on: Bool) {
        setPrefs { $0.shakeToReport = on }
        ShakeCapture.enabled = on
    }

    /// "Get started": the welcome screen is done and Home opens on an empty log.
    func completeOnboarding() { setPrefs { $0.onboarded = true } }

    /// The walkthrough shows after the welcome screen, once, and never over a workout in progress.
    var showTutorial: Bool { prefs.onboarded && !prefs.tutorialSeen && !inWorkout }

    func finishTutorial() { setPrefs { $0.tutorialSeen = true } }

    // MARK: Rest timer

    func startRest() {
        let seconds = TimeInterval(prefs.restSeconds)
        restTotal = seconds
        restEnds = now.addingTimeInterval(seconds)
        restRemaining = prefs.restSeconds
        runRestLoop()
        RestSpeaker.shared.beginRest()
    }

    /// Moves the end by `seconds` (negative to shorten); never below now.
    func addRest(_ seconds: Int) {
        guard let end = restEnds else { return }
        let old = max(0, end.timeIntervalSince(now))
        let new = max(0, old + TimeInterval(seconds))
        restEnds = now.addingTimeInterval(new)
        restTotal = max(1, restTotal + (new - old))
        restRemaining = Int(new.rounded(.up))
    }

    /// Stops the timer without the finish haptic.
    func skipRest() {
        restTask?.cancel()
        restTask = nil
        restEnds = nil
        restRemaining = 0
        RestSpeaker.shared.cancel()
    }

    private func runRestLoop() {
        restTask?.cancel()
        restTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled, let self else { return }
                if !self.tickRest() { return }
            }
        }
    }

    /// Returns false once the timer is over.
    @discardableResult
    private func tickRest() -> Bool {
        guard let end = restEnds else { return false }
        let left = end.timeIntervalSince(now)
        if left <= 0 {
            restEnds = nil
            restRemaining = 0
            restFinished += 1
            RestSpeaker.shared.finish()
            return false
        }
        let whole = Int(left.rounded(.up))
        if whole != restRemaining { restRemaining = whole }
        return true
    }

    func select(_ name: String) {
        current = properName(name)
        showLightPrompt = false
        refreshCurrent()
        if cardioSpec(name) == nil { draft = fill(name) }
    }

    func cardio(on entry: Int) -> [CardioEntry] {
        guard doc.entries.indices.contains(entry) else { return [] }
        return cardioEntries(doc.entries[entry])
    }

    /// Writes a cardio bout. From Home it stays on Home. During a workout it stays on the workout.
    func logCardio(_ entry: CardioEntry) {
        let stayHome = !inWorkout
        apply(DossierCore.logCardio(text, entry, now))
        if stayHome { atHome = true }
    }

    func logDraft() {
        guard let current else { return }
        let missed = todayEffort == .full && suggested.map { missedBadly(suggested: $0, logged: draft) } == true
        apply(logSet(text, current, draft, settings, now))
        lastSetAt = now
        draft = fill(current)
        if prefs.restTimer { startRest() }
        if missed && prefs.lightPromptDismissed != today.date { showLightPrompt = true }
    }

    func undo() {
        guard let current, let removed = currentSets.last else { return }
        apply(undoSet(text, current, settings, now))
        // Back to the set that was taken back, ready to fix and log again.
        draft = removed
        suggested = nil
        showLightPrompt = false
        skipRest()
        if currentSets.isEmpty { lastSetAt = nil }
    }

    /// Fixes set `index` of the exercise on screen (nil deletes it). The next set's prefill is worked out again.
    func editSet(at index: Int, to set: SetInput?) {
        guard let current else { return }
        apply(DossierCore.editSet(text, current, index, set, settings, now))
        draft = fill(current)
        if currentSets.isEmpty { lastSetAt = nil }
    }

    /// The name to log under: the spelling already in the log when the key matches (so "bench press" from the
    /// catalogue and "Bench Press" in the log are one exercise), else the typed name cleaned up.
    func canonicalName(_ name: String) -> String {
        let k = key(name)
        let known = today.exercises.map(\.name) + next + allNames
        return properName(known.first(where: { key($0) == k }) ?? cleanExerciseName(name))
    }

    /// Renames an exercise everywhere in the log. Its settings, goal and apartment flag follow it; if the new name
    /// is another exercise, the two become one.
    func renameExercise(_ old: String, to new: String) {
        let name = cleanExerciseName(new)
        guard !name.isEmpty, name != old else { return }
        let oldKey = key(old)
        let newKey = key(name)
        if oldKey != newKey {
            var s = settings
            if let rule = s.exercises[oldKey] {
                if s.exercises[newKey] == nil { s.exercises[newKey] = rule }
                s.exercises[oldKey] = nil
                settings = s
                if let data = try? JSONEncoder().encode(s) { try? store?.saveData("settings", data) }
            }
            GoalStore.shared.move(from: oldKey, to: newKey)
            if prefs.apartmentUnavailable.contains(oldKey) {
                setPrefs {
                    $0.apartmentUnavailable.removeAll { $0 == oldKey }
                    if !$0.apartmentUnavailable.contains(newKey) { $0.apartmentUnavailable.append(newKey) }
                }
            }
        }
        let onScreen = current.map { key($0) == oldKey } ?? false
        apply(DossierCore.renameExercise(text, from: old, to: name, settings))
        if onScreen {
            current = canonicalName(name)
            refreshCurrent()
        }
    }

    func goNext() { pageWorkout(forward: true) }

    /// The exercises of this session, in a fixed order. A swipe only changes which one is on screen.
    var workoutSteps: [WorkoutStep] {
        let logged = today.exercises.map { WorkoutStep(name: $0.name, sets: $0.sets.count) }
        let template: [String]
        if let planned = todayPlan {
            template = planned.exercises.map(\.name)
        } else if let day = today.day, let key = normalizeDay(day).key,
                  let summary = lastSessionSummary(doc, settings, dayKey: key, now) {
            template = summary.items.map(\.name)
        } else {
            template = []
        }
        // Only the day's own exercises (plan or last session), what was logged today, and the one on screen.
        // Adding the suggestions (next) pulled in exercises from other days and made the list shift as you swiped.
        return fixedWorkoutOrder(template: template, logged: logged, upcoming: [], current: current,
                                 aliases: settings.aliases)
    }

    /// Where `current` sits in `workoutSteps`.
    var workoutIndex: Int? {
        guard let current else { return nil }
        let k = key(current)
        return workoutSteps.firstIndex { key($0.name) == k }
    }

    /// Today's logged exercises in the session order, for the summary and Finish.
    var orderedToday: [TodayExercise] {
        var rank: [String: Int] = [:]
        for (i, step) in workoutSteps.enumerated() where rank[key(step.name)] == nil {
            rank[key(step.name)] = i
        }
        return today.exercises.sorted { (rank[key($0.name)] ?? .max) < (rank[key($1.name)] ?? .max) }
    }

    /// The exercise a forward swipe or Next would land on.
    var workoutNextName: String? {
        let steps = workoutSteps
        guard let index = workoutIndex, steps.count > 1 else { return nil }
        let result = swipeWorkout(steps, from: index, forward: true)
        let name = result.order[result.index].name
        return key(name) == key(current ?? "") ? nil : name
    }

    /// Move to the next or previous exercise. The list does not change.
    func pageWorkout(forward: Bool) {
        let steps = workoutSteps
        guard let index = workoutIndex, steps.count > 1 else { return }
        let result = swipeWorkout(steps, from: index, forward: forward)
        select(result.order[result.index].name)
    }

    func rename(_ day: String) { apply(setDay(text, day, now)) }

    func finish() {
        atHome = false
        setPrefs { $0.finished = today.date }
    }

    func resume() {
        atHome = false
        setPrefs { $0.finished = nil }
        pickCurrent()
    }

    // Weight and reps buttons.

    /// Up to the next multiple of the step: 122 goes to 125, 125 to 130.
    func weightUp() {
        switch draft.weight {
        case nil: draft.weight = .number(step)
        case let .number(w): draft.weight = .number(snap((steps(w).rounded(.down) + 1) * step))
        case .max: break
        }
    }

    /// Down to the previous multiple of the step: 122 goes to 120, 120 to 115. Below one step it becomes
    /// bodyweight only for an exercise that can be done without weight; otherwise it stays at one step.
    func weightDown() {
        switch draft.weight {
        case nil: break
        case let .number(w):
            let next = snap((steps(w).rounded(.up) - 1) * step)
            if next > 0 { draft.weight = .number(next) }
            else { draft.weight = bodyweightOK ? nil : .number(step) }
        case .max: draft.weight = .number(heaviest(doc, settings, current ?? "") ?? 100)
        }
    }

    /// `w` in steps, with float noise taken off (137.5 / 2.5 is exactly 55, not 54.999...).
    private func steps(_ w: Double) -> Double { (w / step * 1000).rounded() / 1000 }

    /// The exercise on screen can be done without weight ("Pull ups", "Dips"), so Bodyweight is offered.
    @Published private(set) var bodyweightOK = true

    /// No weight set on an exercise that needs one: Log set asks for the weight first.
    var needsWeight: Bool { current != nil && draft.weight == nil && !bodyweightOK }

    func repsUp() { draft.reps = min(draft.reps + 1, 100) }
    func repsDown() { draft.reps = max(draft.reps - 1, 1) }
    func togglePair() {
        draft.pair.toggle()
        if let current { updateSettings(settingEach(settings, current, draft.pair)) }
    }

    // MARK: Settings and the log

    func updateSettings(_ new: Settings) {
        settings = new
        if let data = try? JSONEncoder().encode(new) { try? store?.saveData("settings", data) }
        refreshAll()
    }

    /// Makes `others` the same exercise as `primary` without rewriting the log: they become one alias group, so
    /// their history, chart and suggestions are shared, and ungrouping later gives each its own history back. A
    /// rule, goal or apartment flag of a grouped exercise moves to the primary when the primary has none.
    func groupExercises(primary: String, others: [String]) {
        let primaryKey = key(primary)
        var s = settings
        for other in others {
            let k = key(other)
            guard k != primaryKey else { continue }
            if let rule = s.exercises[k] {
                if s.exercises[primaryKey] == nil { s.exercises[primaryKey] = rule }
                s.exercises[k] = nil
            }
            GoalStore.shared.move(from: k, to: primaryKey)
            if prefs.apartmentUnavailable.contains(k) {
                setPrefs {
                    $0.apartmentUnavailable.removeAll { $0 == k }
                    if !$0.apartmentUnavailable.contains(primaryKey) { $0.apartmentUnavailable.append(primaryKey) }
                }
            }
        }
        planCache.removeAll()
        updateSettings(DossierCore.groupExercises(s, primary: primary, others: others))
    }

    /// Takes one name back out of its group; it is its own exercise again, with its own history.
    func ungroupExercise(_ member: String) {
        planCache.removeAll()
        updateSettings(DossierCore.ungroupExercise(settings, member))
    }

    /// Changing units changes the default step (2.5 in kg, 5 in lb), so the plan and the buttons are worked out again.
    func setUnits(_ units: String) {
        guard units != prefs.units else { return }
        setPrefs { $0.units = units }
        refreshAll()
    }

    /// Replaces the whole log (an import, from the welcome screen or Settings).
    func replaceLog(_ new: String) {
        _ = try? backups?.snapshotBefore("import", text, now)
        apply(normalizeImportedText(new))
        setPrefs { $0.onboarded = true }
        pickCurrent()
    }

    /// Adds sessions from a converted log whose dates are not already here.
    func importMerged(_ incoming: String) {
        _ = try? backups?.snapshotBefore("import", text, now)
        apply(mergeLogs(text, incoming, now))
        setPrefs { $0.onboarded = true }
        pickCurrent()
    }

    // MARK: Backups

    /// Snapshots, newest first (for Settings).
    var snapshots: [Snapshot] { backups?.list() ?? [] }

    /// Puts a snapshot back as the log, after saving the current log as a snapshot of its own.
    func restore(_ snapshot: Snapshot) {
        guard let backups, let restored = try? backups.read(snapshot) else { return }
        _ = try? backups.snapshotBefore("restore", text, now)
        apply(restored)
        pickCurrent()
        saveNow()
    }

    /// The iCloud copy is newer than this device's (edited on another device): keep this device's log as a
    /// snapshot and take the iCloud one. Not pushed back to iCloud, since that is where it came from.
    func adoptFromCloud(_ cloudText: String) {
        guard cloudText != text else { return }
        _ = try? backups?.snapshotBefore("icloud", text, now)
        apply(cloudText)
        setPrefs { $0.onboarded = true }
        pickCurrent()
        saveTask?.cancel()
        try? logStore?.save(logFileName, text)
    }

    /// The log file in Documents, for comparing modification dates with the iCloud copy.
    var logURL: URL? { logStore?.url(for: logFileName) }

    /// The day may have changed while the app was away.
    func wake() {
        onWake?()
        refresh()
        rerunStartingEffort()
        tickRest()
        if current == nil || !today.started { pickCurrent() }
    }

    // MARK: Internals

    /// Works out Home's effort again (a new day, or the sport settings changed) while today is not started.
    private func rerunStartingEffort() {
        guard !today.started else { return }
        let starting = startingEffort(doc, remembered: prefs.effort, now, bjjDays: Set(prefs.sportDays),
                                      bjjEffort: prefs.sportEffort, sportName: prefs.sportName)
        effort = starting.effort
        effortReason = starting.reason
        planCache.removeAll()
    }

    /// The next set for `name` at today's effort, remembered as the suggestion.
    private func fill(_ name: String) -> SetInput {
        let done = currentSets
        let set: SetInput
        if let planned = plannedSets(name), done.count < planned.count {
            set = planned[done.count]
        } else if let predicted = predictedSets(doc, settings, name, now, effort: todayEffort,
                                                apartment: apartment, units: prefs.units),
                  done.count < predicted.count {
            // Nothing planned: the next set is the same index of the +1 prediction (eased on a light day).
            set = predicted[done.count]
        } else {
            set = prefill(doc, settings, name, today: done, now, effort: todayEffort,
                          apartment: apartment, units: prefs.units)
        }
        suggested = set
        var out = set
        if !supportsEach(name, doc: doc, settings) {
            out.pair = false
        } else if done.isEmpty, let saved = settings.exercises[key(name)]?.each {
            // The each/total choice last set for this exercise.
            out.pair = saved
        }
        return out
    }

    /// Whether the exercise on screen can be logged as "each" (by name, or because it was logged as each before).
    var currentSupportsEach: Bool {
        guard let current else { return false }
        return supportsEach(current, doc: doc, settings)
    }

    private func snap(_ w: Double) -> Double { (w * 100).rounded() / 100 }

    func apply(_ new: String) {
        guard new != text else { return }
        // The first change of each day keeps the log as the day started, so any day can be gone back to.
        _ = try? backups?.snapshotBeforeFirstChangeToday(text, now)
        text = new
        doc = parseDoc(new)  // the one parse of a tap
        refreshAll()
        scheduleSave()
    }

    /// Everything derived from the log, each value once: today, the day flags, the day choices, up next, and the
    /// values for the current exercise.
    func refreshAll() {
        refresh()
        refreshCurrentValues(now)
    }

    /// Today, its flags, the day choices and up next.
    private func refresh() {
        let now = self.now
        planCache.removeAll()
        lastSessionCache.removeAll()
        today = todayState(doc, settings, now)
        let entry = todayEntry(doc, now)
        let tags = entry.map(tagsOf)
        todayEffort = tags?.effort ?? .full
        apartment = tags?.apartment ?? (prefs.apartmentDate == today.date)
        note = workoutNote(doc, now)
        choices = dayChoices(doc, split: splitDays)
        inferredSchedule = inferSchedule(doc, settings, now)
        let scheduled = today.started ? nil : suggestedDayTypes(through: todayDate)[todayDate]
        if today.started {
            todayRest = false
        } else if let plan = PlanStore.shared.plan(on: todayDate) {
            todayRest = plan.isRest
        } else {
            todayRest = scheduled.map { isRestDay($0) } ?? false
        }
        if !today.started, let planned = todayPlan {
            choices = planFirst(choices, planned)
        } else if !today.started, !todayRest, PlanStore.shared.plan(on: todayDate) == nil, let name = scheduled {
            // No plan for today: the schedule's day type for today comes first.
            choices = planFirst(choices, PlannedWorkout(date: todayDate, dayName: name, exercises: []))
        }
        refreshNext(now)
    }

    /// Up next, and the set each of those would start with.
    private func refreshNext(_ now: Date) {
        next = nextUp(now)
        upNextPlan = next.map { name in
            PlanItem(name: name, set: prefill(doc, settings, name, today: [], now, effort: todayEffort,
                                              apartment: apartment, units: prefs.units))
        }
    }

    private func nextUp(_ now: Date) -> [String] {
        planOrdered(upNext(doc, settings, now, current: current, dayKey: today.started ? nil : choices.first?.key,
                            apartment: apartment, unavailable: unavailable).map(properName), excluding: current)
    }

    /// After the exercise on screen changed: up next and the values for it.
    private func refreshCurrent() {
        let now = self.now
        refreshNext(now)
        refreshCurrentValues(now)
    }

    private func refreshCurrentValues(_ now: Date) {
        guard let current else {
            last = nil
            target = 3
            return
        }
        bodyweightOK = bodyweightPossible(doc, settings, current)
        last = lastTime(doc, settings, current, now, apartment: apartment)
        target = plannedSets(current)?.count
            ?? targetSets(doc, settings, current, now, effort: todayEffort, apartment: apartment)
    }

    /// The exercise to show on opening: the last one touched today if it still needs sets, else the next one.
    private func pickCurrent() {
        if let latest = today.exercises.last,
           latest.sets.count < (plannedSets(latest.name)?.count
               ?? targetSets(doc, settings, latest.name, now, effort: todayEffort, apartment: apartment)) {
            select(latest.name)
        } else if today.started,
                  let name = planOrdered(upNext(doc, settings, now, apartment: apartment, unavailable: unavailable),
                                         excluding: nil).first {
            select(name)
        } else {
            current = nil
            refreshCurrent()
        }
    }

    private func setPrefs(_ change: (inout Prefs) -> Void) {
        change(&prefs)
        planCache.removeAll()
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
        guard let logStore else { return }
        do {
            try logStore.save(logFileName, text)
            saveError = nil
            onSaved?(text)
        } catch {
            saveError = "Could not save: \(error.localizedDescription)"
        }
    }
}
