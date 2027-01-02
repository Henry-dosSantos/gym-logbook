import Combine
import DossierCore
import DossierLink
import DossierStore
import Foundation
import SwiftUI

struct ExtraTraining: Codable, Equatable, Identifiable {
    var id = UUID()
    var name = ""
    var days: [Int] = []
    var effort: Effort = .maintain
}

/// Small app state that is not part of the log.
/// Settings > Today's workout: the two looks of Today's Plan and Completed cards.
enum FinishedLayout {
    static let line = "line"
    static let rows = "rows"
}

/// Settings > Today's workout > Sound after Finish. The raw value is the file's name in Resources/Sounds.
enum FinishChoice: String, Codable, CaseIterable {
    case twoNotes = "two-notes", oneNote = "one-note", plate, silent
}

struct Prefs: Codable, Equatable {
    /// The date ("12/2") the user tapped Finish, so Home shows the summary instead of the workout.
    var finished: String?
    /// Existing files store numeric weights in the unit selected before display conversion.
    var units: String = "lb"
    var baseUnits: String?
    var logUnit: String { baseUnits ?? units }
    /// The effort last chosen on Home, offered again next time.
    var effort: Effort = .full
    /// The user's other sport (their own word, e.g. "BJJ"), the weekday numbers (1 Sunday ... 7 Saturday) they
    /// train it, and the effort to lift at on those days.
    var additionalTraining: [ExtraTraining] = []
    var exerciseUnits: [String: String] = [:]

    func training(on date: Date) -> [ExtraTraining] {
        let weekday = Calendar.log.component(.weekday, from: date)
        var sessions = additionalTraining.filter { $0.days.contains(weekday) && !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }
        if sportDays.contains(weekday) {
            sessions.insert(ExtraTraining(name: sportName.isEmpty ? "Other training" : sportName, days: sportDays, effort: sportEffort), at: 0)
        }
        return sessions
    }

    /// Settings > Other training by name ("BJJ"), whatever its days.
    var trainingNames: [String] {
        var seen = Set<String>()
        return ([sportName] + additionalTraining.map(\.name))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert(normName($0)).inserted }
    }

    func initialEffort(_ doc: Doc, on now: Date) -> (effort: Effort, reason: String?) {
        // Picked by hand today: that stays, also after a look at another app.
        if let effortDate, effortDate == DayDate(now) { return (effort, nil) }
        let sessions = training(on: now)
        return startingEffort(doc, remembered: effort, now, bjjDays: Set(sessions.flatMap(\.days)),
                              bjjEffort: sessions.contains { $0.effort == .light } ? .light : .maintain,
                              sportName: sessions.map(\.name).joined(separator: " · "))
    }

    var sportName: String = ""
    var sportDays: [Int] = []
    var sportEffort: Effort = .maintain
    /// The day `effort` was picked by hand on Today.
    var effortDate: DayDate?
    /// The date ("12/2") a place was picked on Home before the day started. It only counts on that date: other days
    /// start where the last workout was. (Named for the apartment, the first such place.)
    var apartmentDate: String?
    /// The place picked on `apartmentDate`. Older files only had the apartment.
    var placeChoice: Place = .apartment
    /// Exercise keys the apartment gym cannot do.
    var apartmentUnavailable: [String] = []
    /// Exercise keys that can't be done at home.
    var homeUnavailable: [String] = []
    /// The same for the user's own places, by `Place.key`.
    var placeUnavailable: [String: [String]] = [:]
    /// The places offered beside the gym.
    var placeList = PlaceList()
    /// Rate each set's RPE when logging, and show it on logged sets. Off by default.
    var showRPE = false
    /// Workout names merged into another, newest last, so each can be undone later.
    var dayMerges: [DayMerge] = []
    /// The workouts Today offers, once the user changed the list. Nil: picked from the log.
    var dayList: DayList?
    /// Workout names taken off Today's list (day keys) before there was a `dayList`, which takes them over.
    var hiddenDays: [String] = []
    /// The classes the user said in setup they take (`CardioActivity` raw values). Nil: never said.
    var classes: [String]?
    /// Cardio days and classes the user renamed (day key to kind), so "Reformer" is still a Pilates class.
    var renamedActivities: [String: String] = [:]
    /// Show the estimated 1RM of the set being logged and of logged sets. Off by default.
    var showOneRM = false
    /// The charts of weights draw each day's estimated max. Off: its heaviest set, easier days left out (Henry, 2026-12-27).
    var chartsEstimate = false
    /// The days a goal is likely to be reached, on its graph. On from the start (Henry, 2026-12-30).
    var goalLikely = true
    var rpeOn: Bool { showRPE }
    var oneRMOn: Bool { showOneRM }

    /// The exercises that can't be done at `place`; none at the gym.
    func unavailable(at place: Place) -> [String] {
        switch place {
        case .gym: return []
        case .apartment: return apartmentUnavailable
        case .home: return homeUnavailable
        default: return placeUnavailable[place.key] ?? []
        }
    }

    mutating func setUnavailable(_ keys: [String], at place: Place) {
        switch place {
        case .gym: return
        case .apartment: apartmentUnavailable = keys
        case .home: homeUnavailable = keys
        default: placeUnavailable[place.key] = keys.isEmpty ? nil : keys
        }
    }

    /// The places with a can't-do list, whether or not they are still offered.
    private var limitedPlaces: [Place] { [.apartment, .home] + placeUnavailable.keys.compactMap { Place($0) } }

    /// Whether `key` can't be done somewhere.
    func isUnavailableSomewhere(_ key: String) -> Bool { limitedPlaces.contains { unavailable(at: $0).contains(key) } }

    /// A renamed place keeps its can't-do list, and today's pick when it was that one.
    mutating func renamePlace(_ old: Place, to new: Place) {
        placeList.rename(old, to: new)
        if placeChoice == old { placeChoice = new }
        guard old != new else { return }
        let keys = unavailable(at: old)
        setUnavailable([], at: old)
        setUnavailable(keys, at: new)
    }

    /// Moves `old` (an exercise key) to `new` in every place's can't-do list.
    mutating func moveUnavailable(_ old: String, to new: String) {
        for place in limitedPlaces {
            var keys = unavailable(at: place)
            guard keys.contains(old) else { continue }
            keys.removeAll { $0 == old }
            if !keys.contains(new) { keys.append(new) }
            setUnavailable(keys, at: place)
        }
    }
    /// How day types cycle, and the user's own list for `.custom`.
    var split: SplitPreset = .auto
    var customSplit: [String] = []
    /// The preset a custom split was made from when one of its days was renamed: its other days keep their starting
    /// exercises. Nil for a list the user made.
    var starterSplit: SplitPreset?
    /// Rest timer: on by default (it can be turned off in Settings or the workout's title menu).
    var restTimer = true
    var lockScreen: WorkoutVisibility = .workout
    var island: WorkoutVisibility = .workout
    /// 1:30 unless Settings says otherwise. A saved value is kept. A main lift rests longer (`ExerciseRest.usual`).
    var restSeconds = 90
    /// The rest after a set of one exercise (by key) that was given its own.
    var exerciseRests: [String: Int] = [:]
    /// A notification when the rest ends (with the rest timer on). On by default: it is how the phone buzzes with
    /// the screen off.
    var restNotify = true
    /// One light tap ten seconds before the rest ends, on the iPhone and on the Watch.
    var restHeadsUp = true
    /// The welcome screen has been dealt with (started fresh or imported), or the log already had workouts.
    var onboarded = false
    /// The first-run setup has been finished. Older files have no key: whoever was onboarded already counts as set up.
    var setupDone = false
    /// Exercise keys hidden from the picker's lists (a typo, one you no longer do). Searching still finds them.
    var hiddenExercises: [String] = []
    /// "dark" (the default), "light" or "system".
    var appearance: String = "dark"
    /// The first-run walkthrough has been finished or skipped. Missing in older files, so people who set up before the
    /// walkthrough existed see it once too.
    var tutorialSeen = false
    /// Set up for the first time, and not yet asked for feedback: that waits for the first workout to be done.
    var feedbackDue = false
    /// Ordered exercise keys for the current workout.
    var workoutOrder: [String] = []
    var workoutOrderDate: String = ""
    /// A zero duration disables warm-up rest independently of the working timer.
    var warmupSeconds = WarmupRest.initial
    var powerlifter = false
    var automaticOrder = true
    var completedKeys: [String] = []
    /// Exercises dragged into place this session (keys). Once one has something logged, completion order never moves it.
    var pinnedKeys: [String] = []
    /// This session's supersets (exercise keys, in order), once one was joined or split. Belongs to the session in
    /// `supersetDate`; before that, today's are the ones written in the log and last time's on the same day.
    var supersets: [[String]] = []
    var supersetDate: String = ""
    /// Exercises deleted from this session (keys): the day's plan or last session no longer brings them back. Belongs
    /// to the session in `removedDate`.
    var removedKeys: [String] = []
    var removedDate: String = ""
    /// Exercises switched for another in this session (old key: new name): the day's plan or last session lists the new
    /// one in its place. Belongs to the session in `swapDate`.
    var swaps: [String: String] = [:]
    var swapDate: String = ""
    /// Exercises added to this session by hand (names, in order): on its list from then on, with or without a set logged.
    /// Belongs to the session in `addedDate`.
    var added: [String] = []
    var addedDate: String = ""
    /// The exercises on this session's list when the workout was renamed: a name never used before has no list of its
    /// own, so this one stays. Belongs to the session in `keptDate`.
    var keptList: [String] = []
    /// The supersets on that list (keys).
    var keptSupersets: [[String]] = []
    var keptDate: String = ""
    /// When each exercise of this session was last logged or changed (key: seconds since 1970), for the time beside
    /// its name. Belongs to the session in `activityDate`.
    var lastActivity: [String: Double] = [:]
    var activityDate: String = ""
    /// When this session's Start was tapped (seconds since 1970), for Home's Time tile. The log has no clock
    /// times. Belongs to the session in `sessionStartDate`.
    var sessionStart: Double?
    var sessionStartDate: String = ""
    var selectedLift: String?
    /// Shake the phone to capture the screen and write a report. On unless turned off.
    var shakeToReport = true
    /// The schedule the user chose (rotation or weekly). Nil until they touch it: the one guessed from the log is used.
    var schedule: Schedule?
    /// The first hint that the day name swipes and taps has been seen.
    var seenDayHint = false
    var organization = ProgressOrganization()
    /// Cardio speed: "mph" or "km/h". Nil until chosen in Settings: it follows the weight units.
    var speedUnit: String?
    /// Home's week strip colors each workout (Push, Pull, Legs...). Off by default: done and planned days are told
    /// apart by filled and outlined chips alone.
    var weekColors = false
    /// The workout color palette (`DayPalette.id`) and the user's own color per day (day key to palette slot).
    var colorPalette = DayPalette.classic.id
    var dayColors: [String: Int] = [:]
    /// Custom is on: the colors from the wheel (day key to 0xRRGGBB) go before the palette's. Kept while a palette is on.
    var customColors = false
    var customDayColors: [String: Int] = [:]
    /// How Today's Plan and Completed cards list a workout: `FinishedLayout.line` (each exercise's sets as one row
    /// of pills, the default) or `FinishedLayout.rows` (one numbered line per set).
    var finishedLayout = FinishedLayout.line
    /// Lifting basics for brand new lifters: a small button on Today opens them. Off unless turned on in Settings or
    /// by picking the brand new lifter preset.
    var beginnerTips = false
    /// The lifting basics have been shown once after the walkthrough (they open by themselves when the preset is picked).
    var beginnerTipsSeen = false
    /// How the Apple Watch app lays out logging: `WatchLayout.one` (weight or reps, one at a time, the default) or
    /// `WatchLayout.both` (both rows on one screen).
    var watchLayout = WatchLayout.one
    /// The summary card that opens after Finish. On by default; off, Finish lands straight on Today.
    var showSummary = true
    /// The quiet sound as the summary's check lands (`FinishSound`). Silent mode silences it whatever this says.
    var finishSound = FinishChoice.twoNotes
    /// The Cooldown button after a workout or a class (Summary, Today, the class card). Off unless turned on.
    var cooldownButton = false
    /// The lb/kg switch on Progress (list and charts). Nil: each exercise in its own unit, as on the logging screen.
    /// Display only: the log, goals and plans keep their stored unit.
    var progressUnit: String?

    init() {}

    /// The preset again once a renamed day has its first name back.
    mutating func restorePreset() {
        guard let preset = starterSplit, customSplit == preset.days else { return }
        split = preset
        starterSplit = nil
        customSplit = []
    }

    /// Tolerant of older files: every key is optional, so a prefs file from before a key existed still loads.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        finished = try c.decodeIfPresent(String.self, forKey: .finished)
        units = try c.decodeIfPresent(String.self, forKey: .units) ?? "lb"
        baseUnits = try c.decodeIfPresent(String.self, forKey: .baseUnits)
        effort = try c.decodeIfPresent(Effort.self, forKey: .effort) ?? .full
        // Older files called these bjjDays and bjjEffort.
        let old = try decoder.container(keyedBy: LegacyKeys.self)
        exerciseUnits = try c.decodeIfPresent([String: String].self, forKey: .exerciseUnits) ?? [:]
        additionalTraining = try c.decodeIfPresent([ExtraTraining].self, forKey: .additionalTraining) ?? []
        sportName = try c.decodeIfPresent(String.self, forKey: .sportName) ?? ""
        sportDays = try c.decodeIfPresent([Int].self, forKey: .sportDays)
            ?? old.decodeIfPresent([Int].self, forKey: .bjjDays) ?? []
        sportEffort = try c.decodeIfPresent(Effort.self, forKey: .sportEffort)
            ?? old.decodeIfPresent(Effort.self, forKey: .bjjEffort) ?? .maintain
        effortDate = try? c.decodeIfPresent(DayDate.self, forKey: .effortDate)
        apartmentDate = try c.decodeIfPresent(String.self, forKey: .apartmentDate)
        apartmentUnavailable = try c.decodeIfPresent([String].self, forKey: .apartmentUnavailable) ?? []
        placeChoice = (try? c.decodeIfPresent(Place.self, forKey: .placeChoice)) ?? .apartment
        homeUnavailable = try c.decodeIfPresent([String].self, forKey: .homeUnavailable) ?? []
        placeUnavailable = (try? c.decodeIfPresent([String: [String]].self, forKey: .placeUnavailable)) ?? [:]
        placeList = (try? c.decodeIfPresent(PlaceList.self, forKey: .placeList)) ?? PlaceList()
        showRPE = try c.decodeIfPresent(Bool.self, forKey: .showRPE) ?? false
        dayMerges = (try? c.decodeIfPresent([DayMerge].self, forKey: .dayMerges)) ?? []
        hiddenDays = try c.decodeIfPresent([String].self, forKey: .hiddenDays) ?? []
        dayList = (try? c.decodeIfPresent(DayList.self, forKey: .dayList)) ?? nil
        classes = (try? c.decodeIfPresent([String].self, forKey: .classes)) ?? nil
        renamedActivities = (try? c.decodeIfPresent([String: String].self, forKey: .renamedActivities)) ?? [:]
        showOneRM = try c.decodeIfPresent(Bool.self, forKey: .showOneRM) ?? false
        chartsEstimate = try c.decodeIfPresent(Bool.self, forKey: .chartsEstimate) ?? false
        goalLikely = try c.decodeIfPresent(Bool.self, forKey: .goalLikely) ?? true
        split = try c.decodeIfPresent(SplitPreset.self, forKey: .split) ?? .auto
        customSplit = try c.decodeIfPresent([String].self, forKey: .customSplit) ?? []
        starterSplit = (try? c.decodeIfPresent(SplitPreset.self, forKey: .starterSplit)) ?? nil
        lockScreen = try c.decodeIfPresent(WorkoutVisibility.self, forKey: .lockScreen) ?? .workout
        island = try c.decodeIfPresent(WorkoutVisibility.self, forKey: .island) ?? .workout
        restTimer = try c.decodeIfPresent(Bool.self, forKey: .restTimer) ?? true
        restSeconds = try c.decodeIfPresent(Int.self, forKey: .restSeconds) ?? 90
        exerciseRests = (try? c.decodeIfPresent([String: Int].self, forKey: .exerciseRests)) ?? [:]
        restNotify = try c.decodeIfPresent(Bool.self, forKey: .restNotify) ?? true
        restHeadsUp = try c.decodeIfPresent(Bool.self, forKey: .restHeadsUp) ?? true
        onboarded = try c.decodeIfPresent(Bool.self, forKey: .onboarded) ?? false
        setupDone = try c.decodeIfPresent(Bool.self, forKey: .setupDone) ?? onboarded
        hiddenExercises = try c.decodeIfPresent([String].self, forKey: .hiddenExercises) ?? []
        appearance = try c.decodeIfPresent(String.self, forKey: .appearance) ?? "dark"
        tutorialSeen = try c.decodeIfPresent(Bool.self, forKey: .tutorialSeen) ?? false
        feedbackDue = try c.decodeIfPresent(Bool.self, forKey: .feedbackDue) ?? false
        workoutOrder = try c.decodeIfPresent([String].self, forKey: .workoutOrder) ?? []
        workoutOrderDate = try c.decodeIfPresent(String.self, forKey: .workoutOrderDate) ?? ""
        warmupSeconds = try c.decodeIfPresent(Int.self, forKey: .warmupSeconds) ?? WarmupRest.initial
        powerlifter = try c.decodeIfPresent(Bool.self, forKey: .powerlifter) ?? false
        automaticOrder = try c.decodeIfPresent(Bool.self, forKey: .automaticOrder) ?? true
        selectedLift = try c.decodeIfPresent(String.self, forKey: .selectedLift)
        completedKeys = try c.decodeIfPresent([String].self, forKey: .completedKeys) ?? []
        pinnedKeys = try c.decodeIfPresent([String].self, forKey: .pinnedKeys) ?? []
        supersets = try c.decodeIfPresent([[String]].self, forKey: .supersets) ?? []
        supersetDate = try c.decodeIfPresent(String.self, forKey: .supersetDate) ?? ""
        removedKeys = try c.decodeIfPresent([String].self, forKey: .removedKeys) ?? []
        removedDate = try c.decodeIfPresent(String.self, forKey: .removedDate) ?? ""
        swaps = try c.decodeIfPresent([String: String].self, forKey: .swaps) ?? [:]
        swapDate = try c.decodeIfPresent(String.self, forKey: .swapDate) ?? ""
        added = try c.decodeIfPresent([String].self, forKey: .added) ?? []
        addedDate = try c.decodeIfPresent(String.self, forKey: .addedDate) ?? ""
        keptList = try c.decodeIfPresent([String].self, forKey: .keptList) ?? []
        keptSupersets = try c.decodeIfPresent([[String]].self, forKey: .keptSupersets) ?? []
        keptDate = try c.decodeIfPresent(String.self, forKey: .keptDate) ?? ""
        lastActivity = try c.decodeIfPresent([String: Double].self, forKey: .lastActivity) ?? [:]
        activityDate = try c.decodeIfPresent(String.self, forKey: .activityDate) ?? ""
        sessionStart = try c.decodeIfPresent(Double.self, forKey: .sessionStart)
        sessionStartDate = try c.decodeIfPresent(String.self, forKey: .sessionStartDate) ?? ""
        shakeToReport = try c.decodeIfPresent(Bool.self, forKey: .shakeToReport) ?? true
        schedule = try c.decodeIfPresent(Schedule.self, forKey: .schedule)
        organization = (try? c.decode(ProgressOrganization.self, forKey: .organization)) ?? ProgressOrganization()
        seenDayHint = try c.decodeIfPresent(Bool.self, forKey: .seenDayHint) ?? false
        speedUnit = try c.decodeIfPresent(String.self, forKey: .speedUnit)
        weekColors = try c.decodeIfPresent(Bool.self, forKey: .weekColors) ?? false
        colorPalette = try c.decodeIfPresent(String.self, forKey: .colorPalette) ?? DayPalette.classic.id
        dayColors = (try? c.decodeIfPresent([String: Int].self, forKey: .dayColors)) ?? [:]
        customColors = (try? c.decodeIfPresent(Bool.self, forKey: .customColors)) ?? false
        customDayColors = (try? c.decodeIfPresent([String: Int].self, forKey: .customDayColors)) ?? [:]
        finishedLayout = try c.decodeIfPresent(String.self, forKey: .finishedLayout) ?? FinishedLayout.line
        beginnerTips = try c.decodeIfPresent(Bool.self, forKey: .beginnerTips) ?? false
        beginnerTipsSeen = try c.decodeIfPresent(Bool.self, forKey: .beginnerTipsSeen) ?? false
        watchLayout = try c.decodeIfPresent(String.self, forKey: .watchLayout) ?? WatchLayout.one
        showSummary = try c.decodeIfPresent(Bool.self, forKey: .showSummary) ?? true
        finishSound = (try? c.decodeIfPresent(FinishChoice.self, forKey: .finishSound)) ?? .twoNotes
        cooldownButton = try c.decodeIfPresent(Bool.self, forKey: .cooldownButton) ?? false
        progressUnit = try c.decodeIfPresent(String.self, forKey: .progressUnit).flatMap { ["lb", "kg"].contains($0) ? $0 : nil }
    }

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case finished, exerciseUnits, additionalTraining, units, baseUnits, effort, sportName, sportDays, sportEffort, effortDate, apartmentDate, apartmentUnavailable
        case split, customSplit, starterSplit, lockScreen, island, restTimer, restSeconds, exerciseRests, restNotify, restHeadsUp, onboarded, setupDone, hiddenExercises, appearance, tutorialSeen, feedbackDue
        case workoutOrder, workoutOrderDate, warmupSeconds, powerlifter, automaticOrder, completedKeys, selectedLift, shakeToReport, schedule, seenDayHint, organization
        case speedUnit, weekColors, colorPalette, dayColors, customColors, customDayColors, finishedLayout, watchLayout, showSummary, finishSound, progressUnit
        // A new key: files from when it was on by default hold `true` without anyone having picked it.
        case cooldownButton = "cooldownChosen"
        case placeChoice, homeUnavailable, placeUnavailable, placeList, showRPE, showOneRM, chartsEstimate, goalLikely, dayMerges, hiddenDays, dayList, classes, renamedActivities
        case pinnedKeys, lastActivity, activityDate, sessionStart, sessionStartDate, supersets, supersetDate, removedKeys, removedDate, swaps, swapDate, added, addedDate, keptList, keptSupersets, keptDate
        case beginnerTips, beginnerTipsSeen

        /// Whether a backup carries it. No default on purpose: a new setting has to be put on one side. Nothing read
        /// from Apple Health may ever be on the `true` side, because backups go to iCloud.
        var isBackedUp: Bool {
            switch self {
            // With the log: the day Finish was tapped, and the unit its weights are in.
            case .finished, .units, .baseUnits: return true
            case .exerciseUnits, .speedUnit, .progressUnit, .powerlifter: return true
            case .split, .customSplit, .starterSplit, .schedule, .additionalTraining, .sportName, .sportDays, .sportEffort, .effort: return true
            case .dayMerges, .hiddenDays, .dayList, .classes, .renamedActivities, .hiddenExercises, .organization, .homeUnavailable, .apartmentUnavailable, .placeUnavailable, .placeList: return true
            case .restTimer, .restSeconds, .exerciseRests, .restNotify, .restHeadsUp, .warmupSeconds, .automaticOrder, .showRPE, .showOneRM, .chartsEstimate, .goalLikely: return true
            case .appearance, .weekColors, .colorPalette, .dayColors, .customColors, .customDayColors, .finishedLayout, .watchLayout, .lockScreen, .island: return true
            case .showSummary, .finishSound, .cooldownButton, .shakeToReport, .beginnerTips: return true
            // Seen once is seen: `restoring` never takes these back to unseen.
            case .tutorialSeen, .seenDayHint, .beginnerTipsSeen: return true
            // Setup itself is each phone's own.
            case .onboarded, .setupDone, .feedbackDue: return false
            // The workout or the day under way.
            case .effortDate, .apartmentDate, .placeChoice, .workoutOrder, .workoutOrderDate, .completedKeys, .pinnedKeys: return false
            case .selectedLift, .supersets, .supersetDate, .removedKeys, .removedDate, .swaps, .swapDate, .added, .addedDate, .keptList, .keptSupersets, .keptDate: return false
            case .lastActivity, .activityDate, .sessionStart, .sessionStartDate: return false
            }
        }
    }

    private static let backedUp = Set(CodingKeys.allCases.filter(\.isBackedUp).map(\.rawValue))

    /// What a backup keeps of these.
    var forBackup: [String: JSONValue] { SetupBackup.picking(Self.backedUp, from: self) }

    /// These with a backup's settings in them.
    func restoring(_ saved: [String: JSONValue]) -> Prefs {
        var out = SetupBackup.putting(saved, into: self, keys: Self.backedUp)
        out.tutorialSeen = out.tutorialSeen || tutorialSeen
        out.seenDayHint = out.seenDayHint || seenDayHint
        out.beginnerTipsSeen = out.beginnerTipsSeen || beginnerTipsSeen
        return out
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
    private(set) var settings: Settings {
        // Announced as @Published would, but for a step of a rep range (see `steppingRange`).
        willSet { if !steppingRange { objectWillChange.send() } }
        didSet {
            // History, Progress and the charts show what was logged, whatever the rep ranges are. Worked out again from
            // the whole log at every step of a held range button, behind the workout, they stopped its rolling numbers.
            guard !onlyRangeChanges else { return }
            progressCache = nil; historyCache = nil; chartCache.removeAll(); noteCache.removeAll(); classCache = nil; entryCache = nil; namesCache = nil
            recordCache = nil
            warmSoon()
        }
    }
    /// `settings` is taking a new rep range and nothing else (`setRepRange`).
    private var onlyRangeChanges = false
    /// A step of a range's − and + is being taken: only what reads the range or the set on the tiles is drawn again,
    /// and the rest of the app once the steps have stopped. Every tab drawn again at each one held up the numbers.
    private var steppingRange = false
    private var rangeSettles: Task<Void, Never>?
    @Observable final class RangeSteps { var count = 0 }
    let rangeSteps = RangeSteps()
    @Published private(set) var prefs: Prefs
    @Published private(set) var saveError: Problem?
    /// The class whose card is open on Today (Start on "Solid Core", "Pilates"). Set by `begin`.
    @Published var classToLog: ClassToLog?
    /// Set when the log file is there but did not load. While it is set nothing is written to the log, so the
    /// file can never be saved over; the app shows LogProblemView until it loads or the user sets it aside.
    @Published private(set) var logProblem: LogFile.Problem?
    /// The outcome of the last "Try again" or set-aside, shown on LogProblemView.
    @Published private(set) var logProblemNote: String?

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
    /// Where today's workout is: the day line's tag once started, Home's pick before that.
    @Published private(set) var place: Place = .gym
    var apartment: Bool { place == .apartment }
    /// The user's own places found in the log.
    @Published private(set) var loggedPlaces: [Place] = []
    /// The places to pick from: the gym, the ones in Settings, and today's own even when it was taken off since.
    var places: [Place] {
        let offered = prefs.placeList.offered(logged: loggedPlaces)
        return offered.contains(place) ? offered : offered + [place]
    }
    /// Where a day starts unless another place is picked.
    private(set) var usualPlace: Place = .gym
    @Published private(set) var note: String?
    /// The schedule worked out from the log; used until the user picks one.
    @Published private(set) var inferredSchedule = Schedule()
    /// Today is a rest day (planned, or the schedule says so) and no workout has been started.
    @Published private(set) var todayRest = false

    /// The exercise on screen, and the set the buttons are building.
    @Published private(set) var current: String? {
        didSet {
            cachedSteps = nil
            if oldValue.map(key) != current.map(key) { warmupMode = false; warmupEditing = nil; workingDraft = nil; draftRPE = nil; dropHeld = nil }
        }
    }
    /// The workout screen is logging warm-ups for the exercise on screen: the same tiles and button, its own colour.
    @Published private(set) var warmupMode = false
    /// The warm-up being changed in warm-up mode (its position among today's warm-ups), or nil for a new one.
    @Published private(set) var warmupEditing: Int?
    /// The warm-up being changed was tapped from outside warm-up mode, so saving it goes back there.
    private var editsOneWarmup = false
    /// The working set that was ready before warm-up mode or a drop, put back when that ends.
    private var workingDraft: SetInput?
    /// The tiles hold a drop of the set logged last, and the button adds it to that set.
    var dropMode: Bool { dropHeld != nil }
    @Published private var dropHeld: DropHeld? {
        didSet {
            let end = dropHeld?.rest?.end
            if end != restAside { restAside = end }
        }
    }
    /// When the rest ends that was running as Drop set was tapped. No ring shows it while a drop is on the tiles, but the
    /// end of it is told like any other: the next set was due then.
    @Published private(set) var restAside: Date? { didSet { writeRest() } }
    /// A drop taken back by Undo, offered again for the same set.
    private var dropTakenBack: (lift: String, set: Int, place: Int, drop: SetInput)?
    /// The tiles hold something else than the working set to come, which waits in `workingDraft`.
    private var tilesAside: Bool { warmupMode || dropMode }
    /// In warm-up mode, the working set that comes after the warm-ups.
    var workingSet: SetInput? { warmupMode ? workingDraft : nil }
    // Only what shows the numbers is drawn again as they change. Published on the whole model, each step of a held
    // + or − drew every tab again, and the rolling digits stood still meanwhile.
    @Observable final class DraftBox { var set = SetInput(weight: nil, reps: 8) }
    private let draftBox = DraftBox()
    var draft: SetInput {
        get { draftBox.set }
        set {
            draftBox.set = newValue
            draftChanges.send()
        }
    }
    private let draftChanges = PassthroughSubject<Void, Never>()
    /// Every change, the numbers of the set on screen among them, for what follows the model from outside the views:
    /// the Watch, the Live Activity and the rest alert.
    var changes: some Publisher<Void, Never> { objectWillChange.merge(with: draftChanges) }
    /// The RPE picked for the set about to be logged (RPE switch on). Cleared once the set is logged.
    @Published var draftRPE: Double?
    /// What − and + move the weight by: 5 lb or 2.5 kg (the smallest plate pair), regardless of the jumps in the history.
    var step: Double { prefs.units == "kg" ? 2.5 : 5 }
    /// When the last set was logged, for the rest timer.
    @Published private(set) var lastSetAt: Date?

    /// The effort picked on Home for the day about to start, and why it was chosen for you (a long break).
    @Published private(set) var effort: Effort = .full
    @Published private(set) var effortReason: String?
    /// The day picked on Home (its key); nil means the predicted one, the first choice.
    @Published private(set) var selectedDayKey: String?
    /// The name that led Today's list before another was picked over it, so the list doesn't reorder under a swipe.
    var pickLead: (day: DayDate, name: String)?
    /// The plans before and after the last pick, to go back to (see `pickWorkout`).
    var pickRun: (day: DayDate, before: [DayDate: PlannedWorkout], after: [DayDate: PlannedWorkout])?
    /// The plans, efforts and place before the first of several picks on Today, and the plans after the last (`refitPlans`).
    struct PickedEase {
        var plans: [DayDate: PlannedWorkout]
        var efforts: [DayDate: Effort]
        var place: Place
        var after: [DayDate: PlannedWorkout]
    }
    var pickedEase: PickedEase?
    /// Today's plan at the effort and place changed during the workout (`atWorkoutEffort`).
    var fittedPlan: (plan: PlannedWorkout, fitted: PlannedWorkout)?
    /// The last change of a rep range, to work out the next tap of its − and + from (see `setRepRange`).
    var rangeRun: RangeRun?
    /// The rest timer: when it ends (nil when not running), how long it was, the whole seconds left, and a count
    /// that goes up each time it runs out (for the finish haptic). Only the model's own loop changes them.
    @Published private(set) var restEnds: Date? { didSet { writeRest() } }
    @Published private(set) var restTotal: TimeInterval = 0
    // Only the timer views should redraw on each tick. Publishing on the whole model
    // also invalidated every tab and woke the widget and Live Activity publishers.
    @Observable final class RestClock { var remaining = 0 }
    private let restClock = RestClock()
    private(set) var restRemaining: Int {
        get { restClock.remaining }
        set { restClock.remaining = newValue }
    }
    @Published private(set) var restFinished = 0
    /// When the last rest ran out, while the next set is still to come: the top bar counts on from there. Gone with
    /// the next rest, Skip, Undo and Finish, and after ten minutes: by then it is no longer a rest.
    @Published private(set) var restOverSince: Date? { didSet { writeRest() } }
    private var restOverTask: Task<Void, Never>?
    static let restOverLimit: TimeInterval = 10 * 60
    private var restTask: Task<Void, Never>?

    /// The set the buttons were prefilled with, to compare with what was logged.
    private var suggested: SetInput?
    /// What `fill` last put on the tiles: the suggestion with the exercise's own each/total. Anything else there now
    /// was changed by hand.
    private var filled: SetInput?

    private(set) var doc: Doc {
        didSet {
            syncFinished()
            // Only the date it was finished: nothing below asks for it.
            guard !doc.sameLog(as: oldValue) else { return }
            progressCache = nil; historyCache = nil; chartCache.removeAll(); classCache = nil; entryCache = nil; namesCache = nil; rampCache.removeAll(); weightCache = nil
            // A set logged today leaves the workouts before it as they were. Read again from the whole log for the note
            // over the tiles and the stars, they held up the button at every set.
            if sameBeforeLastWorkout(oldValue, doc) {
                let last = "\(doc.entries.count - 1) "
                noteCache = noteCache.filter { $0.key.hasPrefix(last) }
            } else {
                noteCache.removeAll()
            }
            warmSoon()
        }
    }

    // A query, filter change or tab swipe should never rescan all sessions.
    private var progressCache: (day: DayDate, items: [ExerciseProgress])?
    var progressExercises: [ExerciseProgress] {
        let day = todayDate
        if let progressCache, progressCache.day == day { return progressCache.items }
        let items = Self.progressItems(doc, settings, now, estimated: prefs.chartsEstimate)
        progressCache = (day, items)
        return items
    }

    private nonisolated static func progressItems(_ doc: Doc, _ settings: Settings, _ now: Date, estimated: Bool) -> [ExerciseProgress] {
        var items = progressList(doc, settings, now, estimated: estimated)
        // Warm-up-only exercises have history to browse, but no statistical series.
        for (key, name) in warmupOnlyExercises(doc, settings, except: Set(items.map(\.key))) {
            items.append(ExerciseProgress(key: key, name: properName(name), latest: nil, spark: []))
        }
        return items
    }

    // What History and Progress open with, worked out away from the main thread a moment after the log changed. Asked for
    // first by the tap that opens them, the whole log was read again before anything on screen could move.
    private var warming: Task<Void, Never>?

    func warmSoon(after wait: Duration = .milliseconds(350)) {
        warming?.cancel()
        warming = Task { [weak self] in
            try? await Task.sleep(for: wait)
            guard !Task.isCancelled, let self else { return }
            await self.warm()
        }
    }

    private func warm() async {
        let doc = self.doc, settings = self.settings, now = self.now, day = todayDate, estimated = prefs.chartsEstimate
        let first = Array(Set(goals.goals.keys).union(prefs.organization.pins)).filter { chartCache[$0] == nil }
        let needsHistory = historyCache?.day != day, needsProgress = progressCache?.day != day
        let made = await Task.detached(priority: .utility) {
            // Read once from the whole log after opening the app: the first exercise shown asks for them.
            _ = recordStars(doc, settings)
            return (history: needsHistory ? workoutDays(doc, settings, now) : [],
                    progress: needsProgress ? Self.progressItems(doc, settings, now, estimated: estimated) : [],
                    charts: first.map { ($0, Self.chartData(doc, settings, $0, now)) })
        }.value
        // The log moved on meanwhile: its own turn is coming.
        guard !Task.isCancelled, self.doc.sameLog(as: doc), self.settings == settings, todayDate == day else { return }
        if needsHistory, historyCache?.day != day { keepHistory(made.history, day) }
        if needsProgress, progressCache?.day != day, estimated == prefs.chartsEstimate { progressCache = (day, made.progress) }
        for (key, data) in made.charts where chartCache[key] == nil { chartCache[key] = data }
    }

    /// Home's plan per day key, until something it depends on changes.
    var planCache: [String: [PlanItem]] = [:]
    /// Warm-up ramps worked out for this log, by exercise, working weight and units.
    private var rampCache: [String: WarmupRamp?] = [:]
    /// The last weights of the exercise the Weight card is open on, by exercise, place and units: asked for at every key.
    private var weightCache: (id: String, weights: [Double])?

    /// The last five different weights of the exercise on screen, newest first, as shown.
    var lastWeights: [Double] {
        guard let current else { return [] }
        let id = "\(key(current))|\(draft.pair)|\(place.key)|\(liftUnit)|\(prefs.logUnit)"
        if let weightCache, weightCache.id == id { return weightCache.weights }
        var shown: [Double] = []
        for weight in DossierCore.recentWeights(doc, settings, current, pair: draft.pair, place: place).map(liftScale.shown)
        where !shown.contains(weight) { shown.append(weight) }
        let weights = Array(shown.prefix(5))
        weightCache = (id, weights)
        return weights
    }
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
    private let store: TextStore?
    /// The log itself: Documents/"Dossier log.txt", visible in the Files app and in the device's iCloud backup.
    private let logStore: TextStore?
    /// Opens the log and refuses to save over a file that failed to load.
    private var logFile: LogFile?
    /// Dated copies of the log in Documents/Backups.
    let backups: BackupStore?
    /// Where the app is, and the plans and goals that go with this log. The app has one of each; the walkthrough's
    /// sample has its own.
    let route: AppRoute
    let plans: PlanStore
    let goals: GoalStore
    /// The walkthrough's made-up history. It has no file, no backups and none of the links to the Watch, Apple Health,
    /// iCloud, widgets or notifications: it lives in memory and is gone when the walkthrough ends or the app closes.
    let isSample: Bool
    /// Screens watch the model alone, so a plan or goal that changes counts as the model changing.
    private var storeChanges: [AnyCancellable] = []
    private var saveTask: Task<Void, Never>?
    /// Settings files that were there but still locked when the app opened.
    private var lockedFiles: Set<String> = []
    /// The log came back from iCloud during setup. Its unit was in the settings, which did not come back with it.
    private(set) var restoredUnitUnknown = false
    /// Goes up each time a backup's plans, goals and settings were put back, for the setup pages.
    @Published private(set) var setupRestores = 0

    /// Set by the iCloud backup (CloudSync, app layer): called after every local save with the log, and with the
    /// plans, goals and settings that go with it (nil while they can't be read).
    var onSaved: ((String, @escaping SetupMaker) -> Void)?
    private var setupSaveTask: Task<Void, Never>?
    /// Set by the iCloud Drive mirror: called when the app comes back to the foreground.
    var onWake: (() -> Void)?
    /// Set by the Apple Health link (HealthSync, app layer): called when Finish is tapped on a workout.
    var onFinished: ((FinishedWorkout) -> Void)?

    init() {
        isSample = false
        route = .shared
        plans = .shared
        goals = .shared
        let store = try? TextStore.applicationSupport()
        self.store = store
        let logStore = try? LogLocation.documents()
        self.logStore = logStore
        backups = try? BackupStore.documents()
        // Earlier builds kept the log in Application Support as "text"; copy it once (never overwriting).
        if let store, let logStore { _ = try? LogLocation.migrate(from: store, to: logStore) }
        // A file that is there but fails to read is a problem to show, never an empty log to write over.
        var logFile = logStore.map { LogFile(store: $0, legacy: store) }
        let text = logFile?.load() ?? ((try? store?.load("text")) ?? nil) ?? ""
        self.logFile = logFile
        // Opened by the watch or a widget before the iPhone's first unlock, nothing can be read yet. Those files are
        // read again on waking (`readLockedFiles`), and nothing is saved over them until then.
        let locked = Set(["settings", "prefs", "watch-sets"].filter { store?.isLocked($0) == true })
        lockedFiles = locked
        var settings = defaultSettings
        // A file that is there but does not decode is set aside before defaults can be saved over it.
        if !locked.contains("settings"), let found = store?.loadJSON("settings", as: Settings.self) {
            if let saved = found.value { settings = saved }
            if case .unreadable(let kept) = found { StorageProblem.unreadable("Your settings", kept: kept != nil) }
        }
        var prefs = Prefs()
        if !locked.contains("prefs"), let found = store?.loadJSON("prefs", as: Prefs.self) {
            if let saved = found.value { prefs = saved }
            if case .unreadable(let kept) = found { StorageProblem.unreadable("Your preferences", kept: kept != nil) }
        }
        // A log that already has workouts means the welcome screen has nothing to offer.
        if !text.isEmpty {
            prefs.onboarded = true
            prefs.setupDone = true
        }
        if !locked.contains("watch-sets"), let saved = store?.loadJSON("watch-sets", as: WatchLedger.self).value {
            watchLedger = saved
        }
        self.text = text
        self.settings = settings
        self.prefs = prefs
        learnRenamedActivities(prefs.renamedActivities)
        doc = parseDoc(text)
        doc.finished = prefs.finished
        today = todayState(doc, settings, Date())
        startEffort()
        logProblem = logFile?.problem
        watchStores()
        // Once per install, and only when the log and the settings were both really read.
        if logProblem == nil, !locked.contains("settings"), !UserDefaults.standard.bool(forKey: "benchRangeKept") {
            let kept = keepingOldBenchRange(settings, doc)
            if kept != settings {
                self.settings = kept
                persist("settings", kept)
            }
            UserDefaults.standard.set(true, forKey: "benchRangeKept")
        }
        refresh()
        // A plan from a day off may be today's only now.
        startEffort()
        if today.started {
            // Seed an upgraded session without interpreting historical sets as new completions.
            saveOrder(sessionOrder(workoutSteps))
        }
        pickCurrent()
        // Before the tiles: a drop that was on them sets the rest aside again.
        readRest()
        readUnlogged()
        // Relaunching mid-session goes back into the workout, as before the Workout tab existed.
        if sessionActive { route.tab = .workout }
    }

    /// The walkthrough's sample: `text` with its own route, plans and goals, all in memory. Nothing it does is saved.
    init(sample text: String, prefs: Prefs, settings: Settings) {
        isSample = true
        route = AppRoute()
        plans = PlanStore(inMemory: ())
        goals = GoalStore(inMemory: ())
        store = nil
        logStore = nil
        logFile = nil
        backups = nil
        self.text = text
        self.settings = settings
        self.prefs = prefs
        learnRenamedActivities(prefs.renamedActivities)
        doc = parseDoc(text)
        doc.finished = prefs.finished
        today = todayState(doc, settings, Date())
        route.sample = self
        watchStores()
        refresh()
        pickCurrent()
    }

    /// A copy of `own` in memory, to see what the workout will look like before it is opened. Like the walkthrough's
    /// sample it has no file and none of the links, so what is started in it is never saved and nobody hears of it.
    init(rehearsing own: AppModel) {
        isSample = true
        route = AppRoute()
        plans = PlanStore(copying: own.plans)
        goals = GoalStore(copying: own.goals)
        store = nil
        logStore = nil
        logFile = nil
        backups = nil
        text = own.text
        settings = own.settings
        prefs = own.prefs
        doc = own.doc
        today = own.today
        effort = own.effort
        effortReason = own.effortReason
        selectedDayKey = own.selectedDayKey
        current = own.current
        restOverride = own.restOverride
        stagedPins = own.stagedPins
        recordCache = own.recordCache
        recordCacheText = own.recordCacheText
        route.sample = self
        watchStores()
        refresh()
    }

    /// A workout is staged and nothing of it is logged: there is no state to copy (`init(rehearsing:)`).
    var isStaged: Bool { opening != nil }

    private func watchStores() {
        storeChanges = [
            plans.objectWillChange.sink { [weak self] in
                guard let self else { return }
                if !steppingRange { objectWillChange.send() }
                scheduleSetupBackup()
            },
            goals.objectWillChange.sink { [weak self] in
                self?.objectWillChange.send()
                self?.scheduleSetupBackup()
            },
        ]
    }

    var now: Date { heldNow ?? Date() }
    private var heldNow: Date?

    /// A workout begun before midnight belongs to its day until 4 am. Still on screen after that, what is tapped there goes
    /// with it, and then it ends: at 4 o'clock sharp a set was dropped without a word.
    private func beforeFour<T>(_ act: () -> T) -> T {
        let time = now
        guard heldNow == nil, today.started, opening == nil, todayEntry(doc, time) == nil,
              let last = doc.entries.last, "\(last.month)/\(last.day)" == today.date,
              let held = Calendar.log.date(bySettingHour: 3, minute: 59, second: 0, of: time),
              todayEntry(doc, held) != nil else { return act() }
        heldNow = held
        let out = act()
        heldNow = nil
        wake()
        return out
    }

    /// The workout screen is showing: a session is underway and the user is on it (the Workout tab on iPhone).
    var inWorkout: Bool { sessionActive && !atHome }

    /// Today's session is underway (started and not finished), whichever screen is showing.
    var sessionActive: Bool { today.started && !workoutFinished }

    /// Started with nothing logged yet. Leaving the Workout tab ends a workout like this (`leftWorkoutTab`).
    /// So does one with everything taken back, however long ago it was started.
    var sessionProvisional: Bool { sessionActive && (opening?.newSession == true || nothingLeft) }

    /// Today's workout is in the log with not one set, warm-up, bout or note in it.
    private var nothingLeft: Bool { opening == nil && todayEntry(doc, now)?.isBare == true }

    /// Today's workout is done (Finish was tapped).
    var workoutFinished: Bool { opening == nil && today.started && prefs.finished == today.date }

    /// Home shows while the workout waits. Not saved; reopening the app goes back in.
    /// Derived from the selected tab (anything but Workout is "home"), so navigation has one source of truth on every
    /// device: iPad and a foldable's inner screen use the same tabs as the phone.
    var atHome: Bool {
        get { route.tab != .workout }
        set {
            if newValue {
                if route.tab == .workout { route.tab = .today }
            } else if sessionActive, route.tab != .workout {
                route.tab = .workout
            }
        }
    }

    /// Every past workout, oldest first, for the calendar.
    private var historyCache: (day: DayDate, items: [WorkoutDay], byDate: [DayDate: [WorkoutDay]])?
    var history: [WorkoutDay] {
        let date = todayDate
        if let hit = historyCache, hit.day == date { return hit.items }
        let items = workoutDays(doc, settings, now)
        keepHistory(items, date)
        return items
    }

    private func keepHistory(_ items: [WorkoutDay], _ day: DayDate) {
        historyCache = (day, items, Dictionary(grouping: items, by: { $0.date }))
    }

    var historyByDate: [DayDate: [WorkoutDay]] {
        _ = history
        return historyCache?.byDate ?? [:]
    }

    /// The note written on an exercise the last time it was done, before the workout on screen. Only that last time's.
    private var noteCache: [String: String?] = [:]

    /// A note on an exercise to read while it is done: today's plan's, or last time's.
    struct LiftNote: Equatable {
        let planned: Bool
        let text: String
    }

    /// The plan's first, and last time's where it says something else. The plan's stays while the exercise is on screen: it
    /// is in the log from the first set on, and gone from here then it would move Log set.
    func liftNotes(_ name: String) -> [LiftNote] {
        let planned = planNote(name), last = cardioSpec(name) == nil ? lastNote(name) : nil
        return (planned.map { [LiftNote(planned: true, text: $0)] } ?? [])
            + (last.flatMap { planned != nil && sameNote($0, planned) ? nil : [LiftNote(planned: false, text: $0)] } ?? [])
    }

    func lastNote(_ name: String) -> String? {
        let k = key(name), entry = currentEntry
        let slot = "\(entry ?? -1) \(k)"
        if let hit = noteCache[slot] { return hit }
        let note = lastExerciseNote(history, k, before: entry)
        noteCache[slot] = .some(note)
        return note
    }

    /// The last bout of this cardio, in the units on now, for the form that logs the next one. Nil for a class, whose
    /// length comes with the class picked. `before`: only in workouts before that entry.
    func lastBout(_ name: String, before entry: Int? = nil) -> LastBout? {
        guard let spec = cardioSpec(name), !spec.activity.isClass else { return nil }
        let full = isSport(name) ? name : cardioName(spec.activity, spec.place)
        for day in history.reversed().prefix(400) where day.entry < entry ?? .max {
            guard let bout = cardio(on: day.entry).last(where: {
                // A treadmill walk from the Watch has no incline or speed: the last one typed says more.
                normName($0.name) == normName(full) && ($0.healthID == nil || $0.place == .outdoor)
            })
            else { continue }
            return LastBout(date: day.date, today: day.date == todayDate, entry: bout.withoutHeart.inUnits(metric: speedUnit == "km/h"))
        }
        return nil
    }

    /// Every entry's date as Progress's chart dates it (`entryDates`), and each workout by its entry index.
    /// History's calendar works out years its own way (`workoutDays`), and the two disagree after an entry
    /// written out of date order, so a chart point looked up by History's date often found no workout.
    private var entryCache: (day: DayDate, dates: [Date], byEntry: [Int: WorkoutDay])?
    private var entryLookup: (dates: [Date], byEntry: [Int: WorkoutDay]) {
        let day = todayDate
        if let hit = entryCache, hit.day == day { return (hit.dates, hit.byEntry) }
        let dates = entryDates(doc, now)
        let byEntry = Dictionary(history.map { ($0.entry, $0) }, uniquingKeysWith: { a, _ in a })
        entryCache = (day, dates, byEntry)
        return (dates, byEntry)
    }

    /// The entries a chart point's date belongs to, oldest first.
    func entries(on date: Date) -> [Int] {
        let dates = entryLookup.dates
        let calendar = Calendar.log
        let day = calendar.startOfDay(for: date)
        guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { return [] }
        return dates.indices.filter { dates[$0] >= day && dates[$0] < next }
    }

    /// Entry `index`'s date as the chart dates it, so a session card and its chart point agree on a period.
    func entryDate(_ index: Int) -> Date? {
        let dates = entryLookup.dates
        return dates.indices.contains(index) ? dates[index] : nil
    }

    /// The workout written in entry `index`, if it has one.
    func workout(entry index: Int) -> WorkoutDay? { entryLookup.byEntry[index] }

    var cachedWeek: (date: DayDate, days: [WeekDay])? { didSet { cachedWeeks = [:] } }
    /// The weeks before and after this one, by how many weeks away they are. Only worked out once swiped to.
    var cachedWeeks: [Int: [WeekDay]] = [:]
    var cachedPreview: PlannedWorkout?
    struct ChartData {
        /// What the chart draws: sessions with the whole stack ("Max") stand above the weights.
        let points: [ProgressPoint]
        /// The sessions with a weight, for the 1RM.
        let weighed: [ProgressPoint]
        /// What goals go by: the gym's sessions when there are any (see `goalSessions`), as the two above.
        let goalLine: (points: [ProgressPoint], weighed: [ProgressPoint])
        let reps: [RepsPoint]
        /// The longest set of each session, for an exercise counted by time.
        let times: [ProgressPoint]
        let history: [RecentSession]
        let firstDate: Date?
        /// The places it was logged at (Gym, Apartment, Home, then the user's own by name).
        let places: [Place]
        /// One place's own line, once it has been picked in the filter.
        var byPlace: [Place: (points: [ProgressPoint], weighed: [ProgressPoint])] = [:]

        /// `goal` is on the measure the exercise is counted by now: a time once there is a timed set, else reps or a weight.
        /// The other kind waits until the exercise is switched back.
        func fits(_ goal: Goal) -> Bool { (goal.repsOf == .time) == !times.isEmpty }

        /// The sessions `goal` goes by: see `goalSessions`. None while it waits (`fits`).
        func sessions(for goal: Goal) -> [ProgressPoint] {
            guard fits(goal) else { return [] }
            switch goal.repsOf {
            case nil: return goalLine.weighed
            case .max: return goalLine.points
            case .bodyweight: return reps.map(\.charted)
            case .time: return times
            }
        }
    }
    private var chartCache: [String: ChartData] = [:]
    func chart(for key: String) -> ChartData {
        if let hit = chartCache[key] { return hit }
        let data = Self.chartData(doc, settings, key, now)
        chartCache[key] = data
        return data
    }

    private nonisolated static func chartData(_ doc: Doc, _ settings: Settings, _ key: String, _ date: Date) -> ChartData {
        ChartData(points: chartedPoints(doc, settings, key, date),
                  weighed: progressPoints(doc, settings, key, date, everywhere: true),
                  goalLine: (points: chartedPoints(doc, settings, key, date, everywhere: false),
                             weighed: progressPoints(doc, settings, key, date)),
                  reps: repsPoints(doc, settings, key, date),
                  times: timePoints(doc, settings, key, date),
                  history: exerciseHistory(doc, settings, key, date),
                  firstDate: entryDates(doc, date).first,
                  places: progressPlaces(doc, settings, key))
    }

    /// The goal of an exercise (by key) that goes with what it is counted by now (`ChartData.fits`).
    func openGoal(_ key: String) -> Goal? { goals.goals[key].flatMap { chart(for: key).fits($0) ? $0 : nil } }

    /// The places an exercise was logged at (Gym, Apartment, Home, then the user's own by name), for Progress's place filter.
    func places(for key: String) -> [Place] { chart(for: key).places }

    /// One place's progress line for an exercise: only sessions done there.
    func chartPoints(for key: String, at place: Place) -> (points: [ProgressPoint], weighed: [ProgressPoint]) {
        if let hit = chart(for: key).byPlace[place] { return hit }
        let line = (points: chartedPoints(doc, settings, key, now, place: place),
                    weighed: progressPoints(doc, settings, key, now, place: place))
        chartCache[key]?.byPlace[place] = line
        return line
    }

    /// `classGroups`, until the log changes.
    var classCache: (day: DayDate, groups: [ClassGroup])?

    var visibleLifts: [TodayExercise] {
        guard let index = currentEntry else { return today.exercises }
        return exercisesOf(doc.entries[index], settings, includeWarmups: true)
    }

    /// The log's own answer for `listExtras`, until the log changes: the page asks while a number is dragged.
    private var cachedExtras: [String]?
    /// What `withoutEnough` left of the names asked about, for the list it was asked with, until the log changes.
    private var knownEnough: [[String]: (listed: [String], left: [String])] = [:]
    private var cachedSteps: [WorkoutStep]? { didSet { if cachedSteps == nil { cachedSupersets = [] } } }
    /// Today's supersets (names, in workout order), worked out with `workoutSteps`.
    private var cachedSupersets: [[String]] = []
    private var reordering = false
    /// What had something logged when the drag under way began to hold a change back.
    private var pendingStart: Set<String>?
    /// Exercises that moved up as they were started, newest last, with the saved order before and after.
    private var startMoves: [(session: String, key: String, before: [String], after: [String])] = []

    func beginReorder() { reordering = true }

    func endReorder() {
        reordering = false
        if let begun = pendingStart {
            pendingStart = nil
            orderStarted(since: begun)
        }
    }
    @Published var restOverride: Bool?


    /// Fixes set `index` of `name` in any workout (nil deletes it), from the calendar.
    func editSet(entry: Int, _ name: String, at index: Int, to set: SetInput?) {
        applyRemoval(DossierCore.editSet(text, entry: entry, name, index, set, settings))
        refill()
    }

    /// First launch with nothing to show yet: the welcome screen.
    /// The first-run setup is on screen. Importing during it marks the log onboarded, so setup has its own flag.
    var showWelcome: Bool { !prefs.setupDone }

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

    /// Deletes `name` from today and keeps what Undo needs to put it back exactly (sets, notes, order, selection).
    /// `nil` when there was nothing to take out.
    func deleteExerciseForUndo(_ name: String) -> DeletedExercise? {
        let before = text
        let order = (prefs.workoutOrder, prefs.workoutOrderDate, prefs.completedKeys, prefs.pinnedKeys)
        let removed = removedToday
        let wasCurrent = current.map(key) == key(name), rest = restUnderWay
        deleteExercise(name)
        guard text != before || removedToday != removed else { return nil }
        return DeletedExercise(name: name, before: before, after: text, order: order.0, orderDate: order.1,
                               completed: order.2, pinned: order.3, removed: removed, wasCurrent: wasCurrent, rest: rest)
    }

    /// Undo still puts `deleted` back exactly: nothing else changed the log, and it wasn't added again.
    func canUndoDelete(_ deleted: DeletedExercise) -> Bool {
        text == deleted.after && (text != deleted.before || removedToday.contains(key(deleted.name)))
    }

    /// Puts a deleted exercise back, as long as nothing else changed the log since.
    func undoDeleteExercise(_ deleted: DeletedExercise) {
        guard canUndoDelete(deleted) else { return }
        apply(deleted.before)
        setPrefs {
            $0.workoutOrder = deleted.order
            $0.workoutOrderDate = deleted.orderDate
            $0.completedKeys = deleted.completed
            $0.pinnedKeys = deleted.pinned
            $0.removedKeys = deleted.removed
        }
        refresh()
        if deleted.wasCurrent { select(deleted.name) } else { refill() }
        // It ended with the exercise, and the clock has gone on meanwhile.
        if restEnds == nil, let rest = deleted.rest, rest.end > now { goOn(rest) }
    }

    /// Exercises deleted from the session underway (keys), until they are picked again.
    private var removedToday: [String] {
        guard today.started, prefs.removedDate == sessionID else { return [] }
        return prefs.removedKeys.map(key)
    }

    private func setRemoved(_ name: String, _ removed: Bool) {
        let k = key(name)
        let date = sessionID
        let keys = removedToday.filter { $0 != k } + (removed ? [k] : [])
        guard keys != removedToday else { return }
        cachedSteps = nil
        setPrefs {
            $0.removedKeys = keys
            $0.removedDate = date
        }
    }

    /// Takes `name` out of today's workout: every set and note of it, and its place in the list even with nothing
    /// logged. If it was on screen, the next exercise comes up.
    func deleteExercise(_ name: String) {
        guard let entry = todayIndex else { return }
        let gone = key(name)
        let place = workoutIndex
        if case let .warmup(id, _) = restSource, id == gone { skipRest() }
        // Undo must not go back to an exercise that is no longer there.
        if arrivedFrom.map(key) == gone { arrivedFrom = nil }
        setRemoved(name, true)
        applyRemoval(DossierCore.deleteExercise(text, entry: entry, name, settings))
        if let current, key(current) == gone {
            skipRest()
            lastSetAt = nil
            self.current = nil
            let steps = workoutSteps
            if today.started, let place, !steps.isEmpty {
                // The next one after it that still has something to do, else the first such, else its neighbor.
                let open = steps.indices.filter { i in
                    let name = steps[i].name
                    return !isDone(name) && !todayCardio.contains { key($0.name) == key(name) }
                }
                select(steps[open.first { $0 >= place } ?? open.first ?? min(place, steps.count - 1)].name)
            } else {
                pickCurrent()
            }
        }
    }

    // MARK: Exercises added by hand

    /// Added to the session underway, in order. The list keeps them while nothing is logged to them.
    private var addedToday: [String] {
        today.started && prefs.addedDate == sessionID ? prefs.added : []
    }

    /// Puts `names` on today's list, after what it has; one that was deleted today comes back. Then `shown` comes on
    /// screen, or else the first of them. Several at once leave an exercise that still has sets to do where it is.
    func addToToday(_ names: [String], showing shown: String? = nil) {
        guard logProblem == nil else { return }
        let names = (names + [shown].compactMap { $0 }).map { properName(canonicalName($0)) }.filter { !$0.isEmpty }
        // One that is only on screen, not on the list, was a guess for an empty workout.
        let stays = names.count > 1 && !currentDone && current.map { name in
            notDoneToday[key(name)] == nil && listedSteps(current: nil).contains { key($0.name) == key(name) }
        } == true
        if today.started {
            for name in names { setRemoved(name, false) }
            var listed = Set(listedSteps(current: nil).map { key($0.name) })
            let new = names.filter { listed.insert(key($0)).inserted }
            if !new.isEmpty {
                let all = addedToday + new, session = sessionID
                cachedSteps = nil
                setPrefs {
                    $0.added = all
                    $0.addedDate = session
                }
            }
        }
        if let first = shown ?? (stays ? nil : names.first) { select(first) } else { refreshCurrent() }
    }

    /// The added ones as they were before `new` took the place of another, with what was added since.
    private func addedAgain(_ before: [String], without new: String) -> [String] {
        let known = Set((before + [new]).map(key))
        return before + addedToday.filter { !known.contains(key($0)) }
    }

    // MARK: Another exercise in place of one

    private var swapsToday: [String: String] {
        today.started && prefs.swapDate == sessionID ? prefs.swaps : [:]
    }

    /// `name` has a set or a warm-up in today's workout.
    func hasLogged(_ name: String) -> Bool {
        let k = key(name)
        return today.exercises.contains { $0.key == k && !$0.sets.isEmpty }
            || !todayWarmups(doc, settings, name, now).isEmpty
    }

    /// Puts `pick` in the place of `name` in today's workout: its place in the list and in a superset, and what was
    /// already logged today goes under the new name. Other workouts keep the old one. Nil: nothing to switch.
    func switchExercise(_ name: String, to pick: String) -> SwitchedExercise? {
        guard logProblem == nil, today.started else { return nil }
        let new = canonicalName(pick)
        let old = key(name), k = key(new)
        guard !new.isEmpty, old != k else { return nil }
        // Sets can't become a cardio bout.
        if cardioSpec(new) != nil, hasLogged(name) { return nil }
        let before = text, kept = SessionList(prefs, stagedOrder: stagedOrder, stagedPins: stagedPins)
        let wasCurrent = current.map(key) == old
        let addedBefore = addedToday
        /// `keys` with the new exercise where the old one was, once.
        func swapped(_ keys: [String]) -> [String] {
            keys.contains(old) ? keys.filter { $0 != k }.map { $0 == old ? k : $0 } : keys
        }
        let order = swapped(workoutSteps.map { key($0.name) })
        var groups: [[String]]?
        let pairs = supersets.map { $0.map(key) }
        if pairs.contains(where: { $0.contains(old) }) {
            groups = pairs.map { $0.contains(old) ? swapped($0) : $0.filter { $0 != k } }.filter { $0.count >= 2 }
        }
        if case let .warmup(id, position) = restSource, id == old { restSource = .warmup(k, position) }
        if arrivedFrom.map(key) == old { arrivedFrom = nil }
        editedDrafts[old] = nil
        supersetUndo = nil
        let session = sessionID
        setRemoved(new, false)
        setRemoved(name, true)
        setPrefs {
            if $0.swapDate != session { $0.swaps = [:]; $0.swapDate = session }
            $0.swaps = $0.swaps.mapValues { key($0) == old ? new : $0 }
            $0.swaps[old] = new
            if addedBefore.contains(where: { key($0) == old }) {
                $0.added = addedBefore.filter { key($0) != k }.map { key($0) == old ? new : $0 }
            }
            if let groups {
                $0.supersets = groups
                $0.supersetDate = session
            }
            $0.pinnedKeys = swapped($0.pinnedKeys)
            $0.completedKeys = swapped($0.completedKeys)
            if $0.activityDate == session, let time = $0.lastActivity.removeValue(forKey: old) {
                $0.lastActivity[k] = max(time, $0.lastActivity[k] ?? 0)
            }
        }
        stagedPins = swapped(stagedPins)
        cachedSteps = nil
        if let entry = todayIndex {
            apply(DossierCore.switchExercise(text, entry: entry, from: name, to: new, settings))
        }
        // Off the screen first: `select` keeps what was typed for the exercise it leaves.
        if wasCurrent { current = nil }
        cachedSteps = nil
        if opening?.newSession == true {
            stagedOrder = order
        } else {
            var saved = sessionOrder(workoutSteps)
            saved.keys = order
            saveOrder(saved)
        }
        cachedSteps = nil
        if wasCurrent { select(new) } else { refreshCurrent() }
        objectWillChange.send()
        return SwitchedExercise(from: name, to: new, before: before, after: text, kept: kept, swaps: prefs.swaps,
                                added: addedBefore)
    }

    /// Undo still puts `switched` back exactly: nothing else changed the log or switched an exercise since.
    func canUndoSwitch(_ switched: SwitchedExercise) -> Bool {
        text == switched.after && swapsToday == switched.swaps
    }

    func undoSwitch(_ switched: SwitchedExercise) {
        guard canUndoSwitch(switched) else { return }
        let onScreen = current.map(key) == key(switched.to)
        if case let .warmup(id, position) = restSource, id == key(switched.to) {
            restSource = .warmup(key(switched.from), position)
        }
        editedDrafts[key(switched.to)] = nil
        supersetUndo = nil
        apply(switched.before)
        if onScreen { current = nil }
        let added = addedAgain(switched.added, without: switched.to)
        setPrefs {
            switched.kept.restore(&$0)
            if $0.addedDate == sessionID { $0.added = added }
        }
        stagedOrder = switched.kept.stagedOrder
        stagedPins = switched.kept.stagedPins
        cachedSteps = nil
        refresh()
        if onScreen { select(switched.from) } else { refreshCurrent() }
        objectWillChange.send()
    }

    /// The note on `name` itself for today; empty removes it.
    func setExerciseNote(_ name: String, _ note: String) {
        guard let entry = todayIndex else { return }
        apply(DossierCore.setExerciseNote(text, entry: entry, name, note, settings))
    }

    // MARK: An exercise that couldn't be done

    /// Today's, by key, each with its reason (it can be empty).
    var notDoneToday: [String: String] {
        guard today.started, let entry = todayEntry(doc, now) else { return [:] }
        return Dictionary(DossierCore.notDone(entry, settings).map { (key($0.name), $0.reason) }, uniquingKeysWith: { a, _ in a })
    }

    /// Those of any workout.
    func notDone(on entry: Int) -> [NotDone] {
        doc.entries.indices.contains(entry) ? DossierCore.notDone(doc.entries[entry], settings) : []
    }

    /// Marks `name` as not done today, with a reason or an empty one; nil: it can be done after all. The one on screen
    /// makes way for the next with something left to do.
    func setNotDone(_ name: String, reason: String?) {
        guard logProblem == nil, let entry = todayIndex else { return }
        let revised = DossierCore.setNotDone(text, entry: entry, name, reason: reason, settings)
        guard revised != text else { return }
        let marked = key(name)
        guard reason != nil else {
            applyRemoval(revised)
            objectWillChange.send()
            return
        }
        if case let .warmup(id, _) = restSource, id == marked { skipRest() }
        apply(revised)
        guard current.map(key) == marked, let place = workoutIndex else { return }
        let steps = workoutSteps, missed = notDoneToday
        let open = steps.indices.filter { i in
            let name = steps[i].name
            return missed[key(name)] == nil && !isDone(name) && !todayCardio.contains { key($0.name) == key(name) }
        }
        if let next = open.first(where: { $0 > place }) ?? open.first { select(steps[next].name) }
    }

    /// The weights offered for the next time an exercise is done, in the unit it is shown in: today's heaviest and one
    /// and two steps on. `picked` is the one picked in this workout.
    struct NextTime {
        let unit: String
        let weights: [Double]
        let picked: Double?
    }

    /// Nil with no weight to go on: nothing logged today, bodyweight, Max, a band, cardio.
    func nextTime(_ name: String) -> NextTime? {
        let k = key(name)
        guard let entry = todayEntry(doc, now), cardioSpec(name) == nil, !usesBand(settings, name),
              let sets = today.exercises.first(where: { $0.key == k })?.sets else { return nil }
        let assisted = isAssisted(k)
        guard let lead = leadWeight(sets, assisted: assisted), lead > 0 else { return nil }
        let scale = scale(for: name), unit = unit(name)
        let step = unit == prefs.logUnit ? weightStep(doc, settings, name, units: unit) : unit == "kg" ? 2.5 : 5
        let shown = scale.shown(lead)
        // Less help is the step forward on an assisted exercise.
        let weights = (0..<3).map { snap(shown + Double($0) * (assisted ? -step : step)) }.filter { $0 > 0 }
        return NextTime(unit: unit, weights: weights,
                        picked: nextPick(settings, name, in: entry, now).map(scale.shown))
    }

    /// Picks the weight (as shown) `name` opens at the next time it is done. Nil takes it back. Nothing in this workout
    /// changes, and neither does what was logged.
    func setNextTime(_ name: String, _ weight: Double?) {
        guard logProblem == nil, let entry = todayEntry(doc, now) else { return }
        keepPicks(settingNextPick(settings, name, weight.map { scale(for: name).stored($0) }, in: entry, now))
    }

    /// The bar `name` is done with, for the plates of its sets.
    func setBar(_ name: String, _ weight: Double, unit: String) {
        keepPicks(settingBar(settings, name, weight, unit: unit))
    }

    /// Settings in which only picks, guests or a bar changed: History and the charts stay as they are.
    private func keepPicks(_ new: Settings) {
        guard new != settings else { return }
        onlyRangeChanges = true
        settings = new
        onlyRangeChanges = false
        persist("settings", new)
    }

    /// Why the first set opens at the weight it does, for the line beside "Exercise 2 of 5".
    enum WeightReason: Equatable {
        /// "You picked 90".
        case picked(String)
        /// "Up 5" and "10 reps twice in a row".
        case raised(String, why: String)

        var text: String {
            switch self {
            case let .picked(weight): return "You chose \(weight)"
            case let .raised(change, why): return "\(change): \(why)"
            }
        }

        /// Where the whole of it has no room.
        var short: String {
            switch self {
            case let .picked(weight): return "Chosen: \(weight)"
            case let .raised(change, _): return change
            }
        }

        var isPicked: Bool {
            if case .picked = self { return true }
            return false
        }
    }

    /// Only until the first set is logged: from then on the sets say it themselves.
    @Published private(set) var weightReason: WeightReason?

    private func reason(_ name: String, _ now: Date) -> WeightReason? {
        guard today.started, cardioSpec(name) == nil, currentSets.isEmpty else { return nil }
        let scale = scale(for: name)
        if let weight = pickedWeight(doc, settings, name, now, place: place) {
            return .picked(jsNumber(scale.shown(weight)))
        }
        guard let raise = firstSetRaise(doc, settings, name, now, effort: todayEffort, place: place, units: prefs.logUnit)
        else { return nil }
        // A plan with a weight of its own says nothing about the raise.
        if let planned = plannedSets(name)?.first, planned.weight != raise.to.weight { return nil }
        let from = scale.weight(raise.from.weight)?.value ?? 0, to = scale.weight(raise.to.weight)?.value ?? 0
        let reps = raise.reps == 1 ? "1 rep" : "\(raise.reps) reps"
        let change = jsNumber(snap(abs(to - from)))
        return .raised(to > from ? "Up \(change)" : "\(change) less help", why: "\(reps) twice in a row")
    }

    /// The note on set `index` of the exercise on screen; empty removes it.
    func setSetNote(at index: Int, _ note: String) {
        guard let current, let entry = todayIndex else { return }
        apply(DossierCore.setSetNote(text, entry: entry, current, index, note, settings))
    }

    /// Sets or clears the RPE on set `index` of the exercise on screen.
    func setSetRPE(at index: Int, _ rpe: Double?) {
        guard let current, let entry = todayIndex else { return }
        apply(DossierCore.setSetRPE(text, entry: entry, current, index, rpe, settings))
    }

    /// The RPE written on each set of `name` in a workout (empty when none has one).
    func rpes(entry: Int, _ name: String) -> [Double?] {
        guard doc.entries.indices.contains(entry) else { return [] }
        let k = key(name)
        return exercisesOf(doc.entries[entry], settings).first { $0.key == k }?.rpes ?? []
    }

    /// The whole stack: written "max" in the log.
    func setMax() { draft.weight = .max }

    /// The set on the tiles is done with a band: one is picked, or none yet on an exercise that takes one.
    var showsBand: Bool {
        switch draft.weight {
        case .band: return true
        case nil: return current.map { usesBand(settings, $0) } ?? false
        case .number, .max: return false
        }
    }
    var draftBand: Band? {
        if case let .band(band)? = draft.weight { return band }
        return nil
    }

    func setBand(_ band: Band) {
        draft.weight = .band(band)
        draft.pair = false
    }

    /// Logs the exercise on screen with a band from now on, or by weight again. The sets already logged stay.
    func setUsesBand(_ on: Bool) {
        guard let current else { return }
        setUsesBand(current, on)
        draft = bandFitted(draft, doc, settings, current)
        if let kept = workingDraft { workingDraft = bandFitted(kept, doc, settings, current) }
    }

    func setUsesBand(_ name: String, _ on: Bool) { updateSettings(settingBand(settings, name, on)) }

    /// Counted by time instead of reps.
    func usesTime(_ name: String) -> Bool { DossierCore.usesTime(doc, settings, name) }

    /// Counts `name` by time from now on, or by reps again. The numbers still to come follow: the tiles, today's plan and
    /// the coming ones. Logged sets stay as they are.
    func setUsesTime(_ name: String, _ on: Bool) {
        let old = settings, k = key(name)
        let next = settingTime(settings, name, on)
        guard next != old else { return }
        settings = next
        persist("settings", next)
        // The sets of a plan as suggested become the new suggestion.
        refreshPlans(from: doc, settings: old)
        // Sets typed into a plan by hand are not suggestions, so they are turned over one by one.
        let first = min(sessionDate, todayDate)
        let turned = plans.plans.values.compactMap { plan -> PlannedWorkout? in
            guard plan.date >= first else { return nil }
            var out = plan
            for i in out.exercises.indices where key(out.exercises[i].name) == k {
                out.exercises[i].sets = out.exercises[i].sets.map { timeFitted($0, doc, settings, name) }
            }
            return out == plan ? nil : out
        }
        if !turned.isEmpty {
            do { try plans.set(turned) } catch { StorageProblem.saveFailed("plans", error) }
        }
        if let kept = editedDrafts[k] {
            editedDrafts[k] = (kept.index, timeFitted(kept.suggested, doc, settings, name), timeFitted(kept.draft, doc, settings, name))
        }
        if let current, key(current) == k, cardioSpec(current) == nil {
            // The weight on the tiles stays, with the time or reps of the set that comes next.
            let coming = fill(current)
            func turn(_ set: SetInput) -> SetInput {
                var out = timeFitted(set, doc, settings, name)
                if let time = coming.measure { out.measure = time } else if coming.count > 0 { out.count = coming.count }
                return out
            }
            if tilesAside {
                draft = timeFitted(draft, doc, settings, name)
                workingDraft = workingDraft.map(turn)
            } else {
                draft = turn(draft)
            }
        }
        refreshAll()
    }

    /// Enough sets of the current exercise for today (as many as last time).
    var currentDone: Bool {
        guard let current else { return false }
        if cardioSpec(current) != nil { return todayCardio.contains { key($0.name) == key(current) } }
        return !currentSets.isEmpty && currentSets.count >= target
    }

    /// The last exercise of the list is done, or wherever it is left, every one is.
    var nothingLeftToLog: Bool {
        guard currentDone else { return false }
        if workoutNextName == nil { return true }
        let now = current.map(key), done = Set(prefs.completedKeys.map(key)), missed = notDoneToday
        return workoutSteps.allSatisfy {
            let k = key($0.name)
            return k == now || done.contains(k) || missed[k] != nil
        }
    }

    func saveNote(_ new: String) {
        // Before the first set the plan's note is still the plan's: in the log it would be all the workout has.
        if !savePlansNote(new) { apply(setWorkoutNote(text, new, now)) }
    }

    /// A note the finish card already shows, on its way into the log. `saveNow` takes it along, so leaving the app
    /// before then does not lose it.
    var waitingNote: String?

    func saveWaitingNote() {
        guard let note = waitingNote else { return }
        waitingNote = nil
        saveNote(note)
    }

    /// Kept until the log changes: the exercise card asks for it several times each time it is drawn.
    var allNames: [String] {
        if let namesCache { return namesCache }
        let names = allExercises(doc, settings).map(properName)
        namesCache = names
        return names
    }
    private var namesCache: [String]?

    /// The workouts Today's name list and its swipe go through, in order: the user's own list, or the ones picked from
    /// the log with Cardio and the studio classes.
    var offeredDays: [DayChoice] {
        DossierCore.offeredDays(choices, list: prefs.dayList, hidden: prefs.hiddenDays)
    }

    /// What a name prompt offers to pick from. Rest is left out.
    var workoutNames: [String] { offeredDays.map(\.name) }

    /// Exercise keys today's place cannot do (none at the gym).
    var unavailable: Set<String> { Set(prefs.unavailable(at: place)) }

    /// Exercises done at today's place (any but the gym), for the picker.
    var placeNames: [String] { place == .gym ? [] : placeExercises(doc, settings, place).map(properName) }

    func key(_ name: String) -> String { exerciseKey(name, settings.aliases) }

    /// The days of the chosen split; nil to learn the rotation from the log.
    var splitDays: [String]? {
        switch prefs.split {
        case .auto: return nil
        case .custom: return prefs.customSplit.isEmpty ? nil : prefs.customSplit
        default: return prefs.split.days
        }
    }

    /// The days the schedule goes round: `splitDays` without the ones taken off the list. Nil to learn them from the log.
    var rotationDays: [String]? {
        rotationWithout(doc, split: splitDays, list: prefs.dayList, hidden: prefs.hiddenDays) ?? splitDays
    }

    // MARK: Actions

    /// The day Home would start: the one picked, else the predicted one.
    var selectedChoice: DayChoice? {
        offeredDays.first(where: { $0.key == selectedDayKey }) ?? choices.first
    }

    func selectDay(_ key: String?) {
        selectedDayKey = key
        pickLead = nil
    }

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
        if let starter = starterNames(day.name) {
            let items = starter.map { name -> PlanItem in
                let sets = starterSets(name, on: todayDate)
                return PlanItem(name: name, set: sets.first, sets: sets)
            }
            planCache[day.key] = items
            return items
        }
        if isActivityDay(day.name) { return [] }
        let items = predictedItems(day.name)
        planCache[day.key] = items
        return items
    }

    /// What today's `dayName` would be without a plan: the list Start opens and History shows (`workoutList`). For a
    /// workout never done, the few that would fit it, which `start` hands on.
    func predictedItems(_ dayName: String, effort: Effort? = nil) -> [PlanItem] {
        let effort = effort ?? self.effort
        guard let dayKey = normalizeDay(dayName).key else { return [] }
        let now = self.now
        var names = workoutList(doc, settings, day: dayName, now, place: place, unavailable: unavailable,
                                starter: nil, kept: [])
        if names.isEmpty {
            names = usualExercises(doc, settings, now, dayKey: dayKey, place: place, unavailable: unavailable)
        }
        names = names.map(properName)
        // The full list and its total need a set count for every exercise.
        return names.map { name -> PlanItem in
            // Every set the workout screen would offer, set by set, so a pyramid keeps its shape.
            var sets: [SetInput] = []
            if let predicted = predictedSets(doc, settings, name, now, effort: effort, place: place,
                                             units: prefs.logUnit) {
                sets = predicted
            } else {
                let n = targetSets(doc, settings, name, now, effort: effort, place: place)
                for _ in 0..<max(1, n) {
                    sets.append(prefill(doc, settings, name, today: sets, now, effort: effort, place: place,
                                        units: prefs.logUnit))
                }
            }
            return PlanItem(name: name, set: sets.first, sets: sets)
        }
    }

    /// The last session of `day` before today (date and each exercise's first set); nil if never done.
    func lastSession(for day: DayChoice) -> LastSessionSummary? {
        if let hit = lastSessionCache[day.key] { return hit }
        let summary = lastSessionSummary(doc, settings, dayKey: day.key, now)
        lastSessionCache[day.key] = .some(summary)
        return summary
    }

    // Keep the previous log and completion marker intact until the first actual edit.
    // A staged header is needed by predictions, but must never be saved on backgrounding.
    private struct Opening {
        let text: String
        let doc: Doc
        let selected: String?
        let current: String?
        let newSession: Bool
    }
    private var opening: Opening? { didSet { syncFinished() } }
    // A new, empty workout is provisional. Its manual order must not overwrite a previous session.
    private var stagedOrder: [String] = []
    /// Exercises dragged while the new workout is still provisional.
    private var stagedPins: [String] = []
    /// When Start was tapped for a session not yet saved; written to prefs with its first change.
    private var stagedStart: Date?
    /// The day of the workout underway: still yesterday until 4 am when it started before midnight, so its order,
    /// supersets, times and plan carry on past midnight.
    var sessionDate: DayDate {
        let today = todayDate
        guard let entry = todayEntry(doc, now), entry.day != today.day else { return today }
        return today.adding(days: -1)
    }
    /// The workout on hand: its day, and which one of that day it is.
    var sessionID: String {
        "\(sessionDate.logText)#\(todayEntry(doc, now)?.session ?? 1)"
    }

    private var hasSessionOrder: Bool {
        opening?.newSession != true && (prefs.workoutOrderDate == sessionID ||
            (prefs.workoutOrderDate == today.date && todayEntry(doc, now)?.session == 1))
    }
    // Keep the exact pre-log state while the user can still undo the first set.
    // Only an exact return to the staged log can re-arm the untouched exit.
    private var undoOrigin: (original: Opening, staged: String, finished: String?, order: [String], orderDate: String, completed: [String], selectedLift: String?)?

    private func applyRemoval(_ revised: String) {
        guard revised != text else { return }
        apply(revised)
        guard let origin = undoOrigin, today.started, text == origin.staged else { return }
        // Everything was undone: the workout is provisional again, keeping the order chosen while logging.
        let keptOrder = prefs.workoutOrderDate == sessionID ? prefs.workoutOrder : []
        let keptPins = prefs.pinnedKeys
        opening = origin.original
        undoOrigin = nil
        stagedOrder = keptOrder
        stagedPins = keptPins
        cachedSteps = nil
        setPrefs {
            $0.finished = origin.finished
            $0.workoutOrder = origin.order
            $0.workoutOrderDate = origin.orderDate
            $0.completedKeys = origin.completed
            $0.selectedLift = origin.selectedLift
        }
        skipRest()
        lastSetAt = nil
        scheduleSave()
        if atHome { leaveWorkout() }
    }

    private func enter(_ staged: String, newSession: Bool, listing shown: [String] = []) {
        if newSession && opening?.newSession != true { stagedStart = now }
        stagedOrder = []
        if opening == nil { editedDrafts.removeAll() }
        if let original = opening, newSession && !original.newSession {
            opening = Opening(text: original.text, doc: original.doc, selected: original.selected,
                              current: original.current, newSession: true)
        } else if opening == nil {
            opening = Opening(text: text, doc: doc, selected: selectedDayKey, current: current,
                              newSession: newSession)
        }
        if newSession, !prefs.removedKeys.isEmpty { setPrefs { $0.removedKeys = [] } }
        if newSession, !prefs.swaps.isEmpty { setPrefs { $0.swaps = [:] } }
        if newSession, !prefs.added.isEmpty { setPrefs { $0.added = [] } }
        if newSession, !prefs.keptList.isEmpty { setPrefs { $0.keptList = [] } }
        // Those of a workout left, or deleted, earlier today: it had the same number.
        if newSession, !prefs.supersetDate.isEmpty { setPrefs { ($0.supersets, $0.supersetDate) = ([], "") } }
        if staged != text {
            selectedDayKey = nil
            text = staged
            doc = parseDoc(staged)
            refresh()
        }
        if !shown.isEmpty {
            let session = sessionID
            setPrefs {
                $0.keptList = shown
                $0.keptSupersets = []
                $0.keptDate = session
            }
            cachedSteps = nil
        }
        pickCurrent()
        // After staging, so the session counts as active and iPhone can open the Workout tab.
        atHome = false
    }

    /// A typed workout name as the log can hold it. A name already in use stays exactly as it is.
    private func dayName(_ typed: String) -> String {
        if choices.contains(where: { $0.name == typed }) { return typed }
        let name = typedDay(typed)
        return name.isEmpty ? "Workout" : name
    }

    /// A workout name typed by hand: the spelling you already have, or a new name with its words capitalized.
    func typedDay(_ typed: String, renaming old: String? = nil) -> String {
        typedDayName(typed, known: workoutNames + choices.map(\.name) + daysToAdd, renaming: old)
    }

    func start(_ day: String) {
        guard !today.started else { return }
        let dayKey = normalizeDay(day).key
        // Never done: the log has no list for it, so the one on Today goes with it.
        let new = dayKey.map { lastSessionSummary(doc, settings, dayKey: $0, now) == nil } ?? false
        let shown = new ? choices.first { $0.key == dayKey }.map { plan(for: $0).map(\.name) } ?? [] : []
        enter(startDay(text, day, now, effort: effort, place: place, finished: doc.finished), newSession: true, listing: shown)
    }

    func startSession(_ day: String) {
        enter(DossierCore.startSession(opening?.text ?? text, day, now, effort: effort, place: place),
              newSession: true)
    }

    /// The Workout tab was left for another tab. With nothing logged (or everything undone) the workout quietly ends,
    /// so Today looks as if it was never started, but what was changed stays: the order and the weight and reps on
    /// screen become today's plan, which the next Start uses.
    func leftWorkoutTab() {
        guard sessionProvisional else { return }
        rememberDraft()
        var plan = provisionalPlan()
        plan?.chosen = true
        editedDrafts.removeAll()
        let left = (effort: todayEffort, place: place)
        if !endIfNothingLeft() { leaveWorkout() }
        if var plan {
            // Its numbers are the ones at the effort and place changed during the workout: Today says so too.
            if !today.started {
                if left.effort != effort { chooseEffort(left.effort) }
                if left.place != place { setPlace(left.place) }
            }
            plan.effort = plans.plan(on: plan.date)?.effort
            do { try plans.set(plan) } catch { StorageProblem.saveFailed("plans", error) }
            dropPicks(against: plan)
            selectDay(nil)
            refreshAll()
        }
    }

    /// Today's workout as it stands on screen, as a plan, when it differs from what Start would have given.
    private func provisionalPlan() -> PlannedWorkout? {
        guard let day = today.day else { return nil }
        let steps = workoutSteps
        guard !steps.isEmpty else { return nil }
        // An exercise was dragged, deleted or added: a change worth keeping.
        var changed = !stagedPins.isEmpty || !removedToday.isEmpty || !addedToday.isEmpty
        let planned = todayPlan
        let exercises = steps.map { step -> PlannedExercise in
            let name = step.name
            if cardioSpec(name) != nil { return PlannedExercise(name: name, sets: plannedSets(name) ?? []) }
            var sets = plannedSets(name)
                ?? predictedSets(doc, settings, name, now, effort: todayEffort, place: place, units: prefs.logUnit)
                ?? []
            if sets.isEmpty {
                let one = prefill(doc, settings, name, today: [], now, effort: todayEffort, place: place,
                                  units: prefs.logUnit)
                sets = Array(repeating: one, count: max(1, targetCount(name)))
            }
            // Weight and reps changed on screen (any exercise this session): its sets that matched the suggestion take
            // the new values.
            if let edit = editedDrafts[key(name)] {
                changed = true
                let (suggested, working) = (edit.suggested, edit.draft)
                sets = sets.enumerated().map { i, set in
                    i == 0 || (set.weight == suggested.weight && set.count == suggested.count && set.measure == suggested.measure) ? working : set
                }
            }
            return PlannedExercise(name: name, sets: sets, rpes: planned?.exercise(name, settings.aliases)?.targets ?? [],
                                   note: planned?.exercise(name, settings.aliases)?.note)
        }
        guard changed else { return nil }
        var plan = PlannedWorkout(date: todayDate, dayName: day, exercises: exercises, supersets: supersets)
        plan.note = notedPlan?.note
        plan.carried = plans.plan(on: sessionDate)?.carried?.filter { plan.exercise($0.name, settings.aliases) != nil }
        plan.assigned = plan.stillAssigned(from: plans.plan(on: sessionDate), settings.aliases)
        return plan
    }

    /// Everything in today's workout was taken back: it goes from the log, and Today is as it was before Start, with the
    /// same workout planned. True when it did. An earlier workout of the day is the finished one again.
    @discardableResult
    func endIfNothingLeft() -> Bool {
        guard logProblem == nil, nothingLeft, let entry = todayIndex else { return false }
        let origin = undoOrigin.flatMap { $0.original.newSession ? $0 : nil }
        setWarmupMode(false)
        editedDrafts.removeAll()
        removeToday(entry)
        if let origin {
            setPrefs {
                $0.workoutOrder = origin.order
                $0.workoutOrderDate = origin.orderDate
                $0.completedKeys = origin.completed
                $0.selectedLift = origin.selectedLift
            }
            cachedSteps = nil
        }
        selectedDayKey = origin?.original.selected
        pickCurrent()
        if route.tab == .workout { route.tab = .today }
        return true
    }

    /// Takes today's workout out of the log. The one before it, if it now is the last, was over when this one began.
    private func removeToday(_ entry: Int) {
        skipRest()
        lastSetAt = nil
        apply(DossierCore.deleteWorkout(text, entry: entry))
        undoOrigin = nil
        finishedLate = nil
        guard todayEntry(doc, now) != nil else { return }
        setPrefs { $0.finished = today.date }
        refreshAll()
    }

    /// Back to Home. A session with nothing logged yet is discarded; a logged one waits.
    func leaveWorkout() {
        guard let original = opening else { atHome = true; return }
        // Only off the Workout tab: a removal made from History must not pull the user to Today.
        defer { if route.tab == .workout { route.tab = .today } }
        opening = nil
        stagedOrder = []
        if text != original.text {
            text = original.text
            doc = original.doc
            refresh()
        }
        selectedDayKey = original.selected
        current = original.current
        atHome = today.started && !workoutFinished
        if let current { select(current) } else { refreshCurrent() }
    }

    /// The one line the finish screen leads with.
    var insightHeadline: String {
        let key = today.day?.lowercased()
        let match = choices.first { $0.key == key || $0.name.lowercased() == key }
        // Only what is on today's list: under a new name the plan is a guess, and a deleted exercise wasn't missed.
        let listed = Set(workoutSteps.map { self.key($0.name) })
        let planned = match.map { plan(for: $0).map(\.name).filter { listed.contains(self.key($0)) } } ?? []
        return workoutInsight(doc, settings, now, planned: planned) { name, weight, reps in
            // An assisted lift done with no help comes as 0.
            let set = SetInput(weight: weight > 0 ? .number(weight) : nil, reps: reps)
            return Format.set(scale(for: name).set(set), units: unit(name))
        }.headline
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
        let efforts = planEfforts()
        effort = new
        effortReason = nil
        setPrefs {  // also drops the cached plan
            $0.effort = new
            $0.effortDate = DayDate(now)
        }
        refitPlans(from: efforts, place: place)
    }

    /// Switches today's effort mid-workout and fills the current set again to match.
    func changeEffort(_ new: Effort) {
        changeHeader(DossierCore.setEffort(text, new, now))
        refill()
    }

    func setApartment(_ on: Bool) { setPlace(on ? .apartment : .gym) }

    /// Home's place pick before the day starts; the day menu's choice once it has (written on the day line).
    func setPlace(_ new: Place) {
        if today.started {
            changeHeader(setTags(text, DayTags(effort: todayEffort, place: new), now))
            refill()
        } else {
            let old = place
            setPrefs {
                $0.apartmentDate = today.date
                $0.placeChoice = new
            }
            place = new
            refitPlans(from: planEfforts(), place: old)
            refreshAll()
        }
    }

    /// Marks an exercise as not possible at today's place (or possible again).
    func setUnavailable(_ name: String, _ unavailable: Bool) {
        let k = key(name)
        let place = place
        setPrefs {
            $0.setUnavailable($0.unavailable(at: place).filter { $0 != k } + (unavailable ? [k] : []), at: place)
        }
        refreshAll()
    }

    // MARK: Places

    /// The place's icon, the same everywhere it shows (Today, the workout title, Progress, Settings).
    func symbol(_ place: Place) -> String { prefs.placeList.icon(of: place) }
    func setSymbol(_ symbol: String, of place: Place) { setPrefs { $0.placeList.setIcon(symbol, of: place) } }

    /// Adds a place, or puts one back on the list.
    func addPlace(_ place: Place) { setPrefs { $0.placeList.add(place) } }

    /// Takes a place off the list. The workouts done there keep it, also one under way.
    func removePlace(_ gone: Place) {
        setPrefs { $0.placeList.remove(gone) }
        if !today.started, place == gone { setPlace(.gym) }
    }

    /// The place `typed` would be called, and whether another one already has that name.
    func typedPlace(_ typed: String, renaming old: Place? = nil) -> (place: Place, taken: Bool)? {
        let known = places + prefs.placeList.removable(logged: loggedPlaces)
        guard let new = DossierCore.typedPlace(typed, known: known, renaming: old) else { return nil }
        return (new, new != old && known.contains(new))
    }

    /// Renames a place on the list and on every workout done there. The sets stay as they are.
    func renamePlace(_ old: Place, to new: Place) {
        guard old != .gym, new != .gym, old.title != new.title else { return }
        // Nothing changes while the log couldn't be read, or the list and the log would disagree.
        guard logProblem == nil else { return }
        setPrefs { $0.renamePlace(old, to: new) }
        let renamed = DossierCore.renamePlace(text, from: old, to: new)
        guard let original = opening else {
            apply(renamed)
            refreshAll()
            return
        }
        // A workout just started, with nothing logged yet, stays that way: the log under it is renamed too.
        let under = DossierCore.renamePlace(original.text, from: old, to: new)
        if under != original.text {
            snapshotToday()
            opening = Opening(text: under, doc: parseDoc(under), selected: original.selected, current: original.current,
                              newSession: original.newSession)
        }
        text = renamed
        doc = parseDoc(renamed)
        refreshAll()
        scheduleSave()
    }

    func setShowRPE(_ on: Bool) { setPrefs { $0.showRPE = on } }
    func setShowOneRM(_ on: Bool) { setPrefs { $0.showOneRM = on } }
    func setGoalLikely(_ on: Bool) { setPrefs { $0.goalLikely = on } }
    func setChartsEstimate(_ on: Bool) {
        guard on != prefs.chartsEstimate else { return }
        // The small lines on Progress too.
        progressCache = nil
        setPrefs { $0.chartsEstimate = on }
        warmSoon()
    }

    func setExtraTraining(_ sessions: [ExtraTraining]) {
        let efforts = planEfforts()
        setPrefs { $0.additionalTraining = sessions; $0.effortDate = nil }
        rerunStartingEffort()
        refreshPlans(from: doc, efforts: efforts)
    }

    func setSportName(_ name: String) {
        setPrefs { $0.sportName = name }
        rerunStartingEffort()
    }

    func setSportDays(_ days: [Int]) {
        let efforts = planEfforts()
        setPrefs { $0.sportDays = days.sorted(); $0.effortDate = nil }
        rerunStartingEffort()
        refreshPlans(from: doc, efforts: efforts)
    }

    func setSportEffort(_ new: Effort) {
        let efforts = planEfforts()
        setPrefs { $0.sportEffort = new; $0.effortDate = nil }
        rerunStartingEffort()
        refreshPlans(from: doc, efforts: efforts)
    }

    /// The schedule in force: the one the user chose, else the one guessed from the log.
    var schedule: Schedule {
        if let chosen = prefs.schedule { return chosen }
        // A guessed week never holds a workout the user took off the list.
        var guess = inferredSchedule
        guess.weekly = guess.weekly.map { isDayRemoved($0) ? restDayName : $0 }
        return guess
    }

    /// Saves the user's choice of schedule; from then on it is theirs, not a guess.
    func setSchedule(_ new: Schedule) {
        var chosen = new
        chosen.guessed = false
        setPrefs { $0.schedule = chosen }
        refreshAll()
    }

    func setSplit(_ new: SplitPreset) {
        // Setup passing over it unchanged keeps a renamed preset's starting exercises (`starterSplit`).
        guard new != prefs.split else { return }
        setPrefs {
            $0.starterSplit = nil
            // Picking the brand new lifter preset turns the lifting tips on (they can be turned off in Settings).
            if new == .beginner, $0.split != .beginner { $0.beginnerTips = true }
            $0.split = new
            for day in new.days { $0.dayList?.add(day) }
        }
        refresh()
    }

    // MARK: Classes in setup

    /// The classes the user takes: said in setup or logged, and not taken off the list since.
    var classesTaken: Set<CardioActivity> {
        var out = Set((prefs.classes ?? []).compactMap(CardioActivity.init))
        out.formUnion(classGroups.map(\.activity))
        return out.filter { !isDayRemoved(className($0)) }
    }

    /// What the user calls a class: their own name for it, or the app's.
    func className(_ activity: CardioActivity) -> String {
        offeredDays.first { classActivity($0.name) == activity }?.name ?? activity.title
    }

    /// Their workouts are classes and nothing else (setup's "Mostly classes").
    var mostlyClasses: Bool {
        prefs.split == .custom && !prefs.customSplit.isEmpty && prefs.customSplit.allSatisfy { isClassDay($0) }
    }

    /// Setup's answer. The classes taken are on Today's list; the other one leaves it, unless it was ever logged.
    /// Taking none leaves the list as it is for everyone.
    func setClasses(_ new: Set<CardioActivity>) {
        let before = classesTaken, logged = Set(classGroups.map(\.activity))
        let all = CardioActivity.allCases.filter(\.isClass).map { (activity: $0, name: className($0)) }
        let answer = all.map(\.activity).filter(new.contains).map(\.rawValue)
        if prefs.classes != answer { setPrefs { $0.classes = answer } }
        guard new != before else { return }
        setPrefs {
            for (activity, name) in all {
                let key = normalizeDay(name).key ?? activity.rawValue
                if new.contains(activity) || new.isEmpty {
                    $0.hiddenDays.removeAll { $0 == key }
                    if !new.isEmpty { $0.dayList?.add(name) }
                } else if !logged.contains(activity) {
                    if $0.dayList != nil { $0.dayList?.remove(name) }
                    else if !$0.hiddenDays.contains(key) { $0.hiddenDays.append(key) }
                }
            }
        }
        refresh()
    }

    /// The classes themselves are what comes round, instead of lifting days.
    func setMostlyClasses(_ classes: Set<CardioActivity>) {
        let names = CardioActivity.allCases.filter(classes.contains).map(className)
        // The same classes in the user's own order stay in it.
        guard !names.isEmpty, prefs.split != .custom || Set(prefs.customSplit) != Set(names) else { return }
        setPrefs {
            $0.starterSplit = nil
            $0.customSplit = names
            $0.split = .custom
        }
        refresh()
    }

    func setBeginnerTips(_ on: Bool) { setPrefs { $0.beginnerTips = on } }

    /// The lifting basics open once by themselves, right after the walkthrough, for someone who picked the brand new
    /// lifter preset; never over a workout.
    var showBeginnerIntro: Bool {
        prefs.beginnerTips && prefs.split == .beginner && !prefs.beginnerTipsSeen && prefs.tutorialSeen && !inWorkout
    }

    func finishBeginnerIntro() { setPrefs { $0.beginnerTipsSeen = true } }

    // MARK: Workout names

    /// Renames a workout everywhere in the log (tags and notes on the day line stay). Renaming to a name already in
    /// use merges the two, so it can be unmerged later.
    func renameDayName(_ old: String, to new: String) {
        let name = cleanDayName(new)
        guard !name.isEmpty, normalizeDay(old).key != normalizeDay(name).key else { return }
        if isNameTaken(name) {
            _ = mergeDayName(old, into: name)
            return
        }
        keepActivity(old, as: name)
        // Nothing goes by the old name now: a workout called that later is what its own name says.
        if let key = normalizeDay(old).key, prefs.renamedActivities[key] != nil {
            forgetRenamedActivity(key)
            setPrefs { $0.renamedActivities[key] = nil }
        }
        moveDayName(old, to: name)
        apply(renameDay(text, from: old, to: name).text)
        refresh()
    }

    /// A renamed class or cardio day stays one.
    private func keepActivity(_ old: String, as new: String) {
        guard let kept = renamedActivity(old, to: new) else { return }
        learnRenamedActivities([kept.key: kept.kind])
        setPrefs { $0.renamedActivities[kept.key] = kept.kind }
    }

    /// Whether `name` is a workout in the log or in the split.
    func isDayName(_ name: String) -> Bool {
        guard let key = normalizeDay(cleanDayName(name)).key else { return false }
        return choices.contains { $0.key == key } || doc.entries.contains { $0.dayKey == key }
    }

    /// Whether a rename to `name` joins two workouts: also with one that is only on the list (Cardio, never logged).
    func isNameTaken(_ name: String) -> Bool {
        let key = normalizeDay(cleanDayName(name)).key
        return isDayName(name) || offeredDays.contains { $0.key == key }
    }

    /// Renames one logged workout (History's Edit workout); other workouts with that name keep it.
    func renameWorkout(entry: Int, to new: String) {
        let name = typedDay(new, renaming: doc.entries.first { $0.index == entry }?.dayRaw)
        guard !name.isEmpty else { return }
        let next = DossierCore.renameWorkout(text, entry: entry, to: name)
        guard next != text else { return }
        if !isNameTaken(name), let old = doc.entries.first(where: { $0.index == entry })?.dayRaw { keepActivity(old, as: name) }
        if entry == currentEntry { keepList() }
        apply(next)
        refresh()
    }

    /// Merges `old` into `into`: every workout called `old` is called `into` from now on. Returns the record, for
    /// Undo; it is also kept in prefs for Unmerge later.
    @discardableResult
    func mergeDayName(_ old: String, into: String) -> DayMerge? {
        let result = mergeDays(text, from: old, into: into, now)
        guard var merge = result.merge else {
            // Nothing logged under `old`: it is only a day of the split or a plan.
            if let from = normalizeDay(old).key, let to = normalizeDay(into).key, from != to {
                moveDayName(old, to: into)
                refresh()
            }
            return nil
        }
        let before = (split: splitDays, weekly: prefs.schedule?.weekly, listed: prefs.dayList?.names)
        moveDayName(old, to: into)
        if splitDays != before.split { merge.split = before.split }
        if prefs.schedule?.weekly != before.weekly { merge.weekly = before.weekly }
        if prefs.dayList?.names != before.listed { merge.listed = before.listed }
        apply(result.text)
        setPrefs { $0.dayMerges.append(merge) }
        refresh()
        return merge
    }

    /// Gives the workouts a merge changed their old name back, and forgets the merge.
    func unmerge(_ merge: DayMerge) {
        apply(unmergeDays(text, merge))
        setPrefs {
            $0.dayMerges.removeAll { $0.id == merge.id }
            // The split and the week go back too, unless they were changed since.
            if let split = merge.split, $0.split == .custom,
               $0.customSplit == renamedDays(split, from: merge.from, to: merge.into, once: true) {
                $0.customSplit = split
                $0.restorePreset()
            }
            if let weekly = merge.weekly,
               $0.schedule?.weekly == renamedDays(weekly, from: merge.from, to: merge.into, once: false) {
                $0.schedule?.weekly = weekly
            }
            // On the list in its old place, or at the end when the list was changed since.
            if let listed = merge.listed, let list = $0.dayList {
                if list.names == renamedDays(listed, from: merge.from, to: merge.into, once: true) {
                    $0.dayList = DayList(names: listed, removed: list.removed, known: list.known)
                } else {
                    $0.dayList?.add(merge.from)
                }
            }
        }
        refresh()
    }

    /// The list as it stands, for a change to it. The first change makes it the user's own.
    var dayList: DayList {
        var list = prefs.dayList ?? DayList(names: offeredDays.filter { !prefs.hiddenDays.contains($0.key) }.map(\.name),
                                            removed: prefs.hiddenDays.reversed().map(properName))
        // Workouts new since the last change are on it; today's plan of one taken off is not.
        for day in offeredDays where !list.leavesOut(day.name) { list.add(day.name) }
        return list
    }

    /// Changes which workouts Today offers and their order. Nothing in the log changes.
    func setDayList(_ new: DayList) {
        var list = new
        list.learn(doc)
        setPrefs {
            $0.dayList = list
            $0.hiddenDays = []
        }
        // A coming day where only the workout was picked goes back to the schedule. A plan with exercises stays.
        let kept = plans.plans.filter { !($0.value.exercises.isEmpty && !$0.value.isRest && list.leavesOut($0.value.dayName)) }
        if kept.count != plans.plans.count {
            do { try plans.replace(kept) } catch { StorageProblem.saveFailed("plans", error) }
            pickRun = nil
        }
        if let key = selectedDayKey, !list.contains(key) { selectDay(nil) }
        refresh()
    }

    func changeDayList(_ change: (inout DayList) -> Void) {
        var list = dayList
        change(&list)
        setDayList(list)
    }

    /// What Undo needs to put a workout back on the list, and Today as it was.
    struct RemovedDay {
        fileprivate let list: DayList
        fileprivate let plans: [DayDate: PlannedWorkout]
        fileprivate let plansAfter: [DayDate: PlannedWorkout]
        fileprivate let selected: String?
        fileprivate let lead: (day: DayDate, name: String)?
    }

    /// Takes `name` off the list, also when it is today's workout: Today then goes on to what the schedule has without it.
    /// Left as today's plan, or as the name Today had opened on, it came straight back at the top of the list.
    @discardableResult
    func removeDay(_ name: String) -> RemovedDay {
        let list = dayList, coming = plans.plans, selected = selectedDayKey, lead = pickLead
        let key = normalizeDay(name).key
        func same(_ other: String?) -> Bool { other.map { normalizeDay($0).key == key } ?? false }
        // The last one stays.
        if !today.started, list.names.count > 1 {
            let planned = coming[todayDate]?.effort, wasPlanned = same(coming[todayDate]?.dayName)
            if same(pickLead?.name) { pickLead = nil }
            if wasPlanned {
                do { try plans.replace(coming.filter { $0.key != todayDate }) } catch { StorageProblem.saveFailed("plans", error) }
                pickRun = nil
            }
            changeDayList { $0.remove(name) }
            followPlannedEffort(before: planned)
            refreshAll()
            // A weekly schedule names it for today all the same, or one deleted before it.
            if !todayRest, offeredDays.contains(where: { $0.key == key || wasPlanned && isDayRemoved($0.name) }),
               let next = dayList.names.first(where: { !same($0) }) {
                pickWorkout(next, on: todayDate)
            }
        } else {
            changeDayList { $0.remove(name) }
        }
        return RemovedDay(list: list, plans: coming, plansAfter: plans.plans, selected: selected, lead: lead)
    }

    func putBack(_ removed: RemovedDay) {
        let same = plans.plans == removed.plansAfter
        setDayList(removed.list)
        guard same else { return }
        if plans.plans != removed.plans { putBackPlans(removed.plans, on: todayDate) }
        selectedDayKey = removed.selected
        pickLead = removed.lead
        refresh()
    }

    /// Whether the user took `name` off the list.
    func isDayRemoved(_ name: String) -> Bool {
        prefs.dayList?.leavesOut(name) ?? prefs.hiddenDays.contains(normalizeDay(name).key ?? "")
    }

    /// Workouts that could be put on the list: the ones taken off it, then every other one in the log, the latest
    /// first, then Cardio and the classes.
    var daysToAdd: [String] {
        let list = dayList
        var out = DayList(names: list.removed)
        for day in dayChoices(doc, split: splitDays, limit: .max) { out.add(day.name) }
        for name in ["Cardio", CardioActivity.solidCore.title, CardioActivity.pilates.title] { out.add(name) }
        return out.names.filter { !list.contains($0) }
    }

    /// Renames a workout from the list, also one never logged (Cardio, a name just added). Returns the merge when the
    /// new name was in use.
    @discardableResult
    func renameListedDay(_ old: String, to new: String) -> DayMerge? {
        setDayList(dayList)
        if isNameTaken(new) { return mergeDayName(old, into: cleanDayName(new)) }
        renameDayName(old, to: new)
        return nil
    }

    /// Everything that names a workout follows a rename or a merge: the split, the weekly schedule, its color and
    /// the coming plans. A preset's days are fixed, so a preset with a renamed day becomes the user's own list; left
    /// as it was, the old name came straight back as the next workout.
    private func moveDayName(_ old: String, to new: String) {
        let key = normalizeDay(old).key
        func names(_ days: [String]) -> Bool { days.contains { normalizeDay($0).key == key } }
        setPrefs {
            if names($0.split.days) {
                $0.customSplit = renamedDays($0.split.days, from: old, to: new, once: true)
                $0.starterSplit = $0.split
                $0.split = .custom
            } else if names($0.customSplit) {
                $0.customSplit = renamedDays($0.customSplit, from: old, to: new, once: true)
                $0.restorePreset()
            }
            // Workouts moved to a hidden name would leave the list with it.
            $0.hiddenDays.removeAll { $0 == normalizeDay(new).key }
            $0.dayList?.rename(old, to: new)
            if let weekly = $0.schedule?.weekly, names(weekly) {
                $0.schedule?.weekly = renamedDays(weekly, from: old, to: new, once: false)
            }
            if let slot = $0.dayColors.removeValue(forKey: DayColors.key(old)), $0.dayColors[DayColors.key(new)] == nil {
                $0.dayColors[DayColors.key(new)] = slot
            }
            if let color = $0.customDayColors.removeValue(forKey: DayColors.key(old)), $0.customDayColors[DayColors.key(new)] == nil {
                $0.customDayColors[DayColors.key(new)] = color
            }
        }
        updatePlans { $0.dayName = names([$0.dayName]) ? new : $0.dayName }
    }

    /// Changes every saved plan that `change` changes.
    private func updatePlans(_ change: (inout PlannedWorkout) -> Void) {
        let changed = plans.plans.values.compactMap { plan -> PlannedWorkout? in
            var next = plan
            change(&next)
            // What an away day held before the trip comes back later, so it changes too.
            next.under = next.under?.map { held in
                var held = held
                change(&held)
                return held
            }
            return next == plan ? nil : next
        }
        do { try plans.set(changed) } catch { StorageProblem.saveFailed("plans", error) }
    }

    func setCustomSplit(_ days: [String]) {
        let known = prefs.customSplit
        let safe = days.map { known.contains($0) ? $0 : cleanDayName($0) }.filter { !$0.isEmpty }
        setPrefs {
            $0.customSplit = safe
            // A day added to the rotation is offered too.
            for day in safe where !known.contains(day) { $0.dayList?.add(day) }
        }
        refresh()
    }

    func setVisibility(_ key: WritableKeyPath<Prefs, WorkoutVisibility>, _ value: WorkoutVisibility) {
        setPrefs { $0[keyPath: key] = value }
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

    func organizeProgress(_ change: (inout ProgressOrganization) -> Void) {
        setPrefs { change(&$0.organization) }
    }

    func setAppearance(_ value: String) { setPrefs { $0.appearance = value } }
    func setWeekColors(_ on: Bool) { setPrefs { $0.weekColors = on } }
    func setColorPalette(_ id: String) {
        setPrefs {
            $0.colorPalette = id
            $0.customColors = false
        }
    }

    /// Every workout keeps the color it has until another is chosen on the wheel.
    func setCustomColors() { setPrefs { $0.customColors = true } }

    /// `hex`: 0xRRGGBB, from the wheel. Two workouts may have the same one.
    func setCustomColor(_ name: String, _ hex: Int) { setPrefs { $0.customDayColors[DayColors.key(name)] = hex } }

    /// The workouts to color: the split's days, then the other days from the log.
    var colorDays: [String] {
        var out: [String] = []
        for name in (splitDays ?? []) + choices.map(\.name) where !isRestDay(name) {
            let k = DayColors.key(name)
            if !k.isEmpty, !out.contains(where: { DayColors.key($0) == k }) { out.append(name) }
        }
        return out
    }

    /// Workout colors as picked, whether or not the Color setting is on.
    var dayColorScheme: DayColors {
        DayColors(palette: DayPalette.named(prefs.colorPalette), days: colorDays, saved: prefs.dayColors,
                  own: prefs.customColors ? prefs.customDayColors : [:])
    }

    /// Workout colors for the week strip and calendar; nil with the Plain setting.
    var dayColorsShown: DayColors? { prefs.weekColors ? dayColorScheme : nil }

    /// Gives `name` the palette's `slot`. A day that had that color takes `name`'s old one, so no two match.
    func setDayColor(_ name: String, slot: Int) {
        let current = dayColorScheme
        var saved = current.slots
        let k = DayColors.key(name)
        let old = current.slot(name)
        for (other, s) in saved where s == slot && other != k { saved[other] = old }
        saved[k] = slot
        setPrefs { $0.dayColors = saved }
    }
    func setFinishedLayout(_ value: String) { setPrefs { $0.finishedLayout = value } }
    func setWatchLayout(_ value: String) { setPrefs { $0.watchLayout = value } }
    func setShowSummary(_ on: Bool) { setPrefs { $0.showSummary = on } }
    func setFinishSound(_ value: FinishChoice) { setPrefs { $0.finishSound = value } }
    func setCooldownButton(_ on: Bool) { setPrefs { $0.cooldownButton = on } }

    // Warm-ups: their own "Name (warm-up)-" line. Left out of volume, bests, and progress.

    /// Today's warm-up sets of the exercise on screen.
    var currentWarmups: [SetInput] {
        guard let current else { return [] }
        return todayWarmups(doc, settings, current, now)
    }

    func logWarmup(_ set: SetInput, for name: String, seconds: Int) -> Bool {
        guard current == name else { return false }
        let revised = DossierCore.logWarmup(text, name, set, settings, now)
        guard revised != text else { return false }
        apply(revised, logged: true)
        touch(name)
        noteLogged(name, warmup: true)
        setWarmupSeconds(seconds)
        startRest(source: .warmup(key(name), currentWarmups.count - 1), warmup: seconds)
        return true
    }

    /// Removes today's warm-up set `index` of the exercise on screen.
    func deleteWarmup(_ index: Int) {
        guard let current else { return }
        deleteWarmup(index, of: current)
    }

    /// Changes today's warm-up `index` of `name` in place. Never starts, restarts or stops a rest, and never
    /// touches the working-set draft or the exercise on screen.
    @discardableResult
    func editWarmup(_ index: Int, of name: String, to set: SetInput) -> Bool {
        guard let entry = todayEntry(doc, now) else { return false }
        let revised = DossierCore.editWarmup(text, entry: entry.index, name, index, set, settings)
        // Saving unchanged values is still a successful save, as long as the warm-up exists.
        guard revised != text else { return todayWarmups(doc, settings, name, now).indices.contains(index) }
        apply(revised)
        touch(name)
        return true
    }

    /// Puts deleted warm-ups back where they were, in one change (Undo). A warm-up rest still running for a later warm-up
    /// of the same exercise keeps pointing at the same set.
    func restoreWarmups(_ sets: [SetInput], of name: String, at index: Int) {
        guard let entry = todayEntry(doc, now) else { return }
        var revised = text
        if let gone = warmupsGone, gone.after == text, gone.name == name, gone.sets == sets {
            // Nothing logged since: the very same lines, in the same places.
            revised = gone.before
        } else {
            for (offset, set) in sets.enumerated() {
                revised = DossierCore.insertWarmup(revised, entry: entry.index, name, at: index + offset, set, settings)
            }
        }
        warmupsGone = nil
        guard revised != text else { return }
        if case let .warmup(id, position) = restSource, id == key(name), position >= index {
            restSource = .warmup(id, position + sets.count)
        }
        apply(revised)
        touch(name)
    }

    /// Removes every warm-up of `name` from today's workout, in one change. A rest running after one of them ends.
    func deleteWarmups(of name: String) {
        guard let entry = todayEntry(doc, now) else { return }
        if case let .warmup(id, _) = restSource, id == key(name) { skipRest() }
        let before = text, sets = DossierCore.warmups(entry, name, settings)
        var revised = text
        for i in sets.indices.reversed() {
            revised = DossierCore.deleteWarmup(revised, entry: entry.index, name, i, settings)
        }
        applyRemoval(revised)
        warmupsGone = (name, sets, before, text)
        touch(name)
    }

    /// The log around the last `deleteWarmups`, so its Undo can put back exactly what was there.
    private var warmupsGone: (name: String, sets: [SetInput], before: String, after: String)?

    /// Removes today's warm-up `index` of `name` (not necessarily the exercise on screen).
    func deleteWarmup(_ index: Int, of name: String) {
        guard let entry = todayEntry(doc, now) else { return }
        if case let .warmup(id, position) = restSource, id == key(name) {
            if position == index { skipRest() }
            else if position > index { restSource = .warmup(id, position - 1) }
        }
        applyRemoval(DossierCore.deleteWarmup(text, entry: entry.index, name, index, settings))
        touch(name)
    }

    /// Turns working set `index` of `name` in workout `entry` into its last warm-up (any workout, today included).
    func makeWarmup(entry: Int, _ name: String, at index: Int) {
        let before = text
        applyRemoval(DossierCore.makeWarmup(text, entry: entry, name, index, settings))
        if entry == todayIndex, text != before { switched = (before, text, name) }
        afterSwitch(entry: entry, name)
    }

    /// Turns warm-up `index` of `name` in workout `entry` into set 1. A warm-up rest running for it now counts
    /// as a working rest; one for a later warm-up keeps pointing at the same set.
    func makeWorkingSet(entry: Int, _ name: String, warmup index: Int) {
        let revised = DossierCore.makeWorkingSet(text, entry: entry, name, warmup: index, settings)
        guard revised != text else { return }
        if entry == todayIndex, case let .warmup(id, position) = restSource, id == key(name) {
            if position == index { restSource = .working }
            else if position > index { restSource = .warmup(id, position - 1) }
        }
        if entry == todayIndex, let current, key(current) == key(name), let editing = warmupEditing {
            // The warm-up being changed on the tiles is gone with it.
            if editing == index { stopEditingWarmup() } else if editing > index { warmupEditing = editing - 1 }
        }
        let before = text
        apply(revised)
        if entry == todayIndex, text != before { switched = (before, text, name) }
        afterSwitch(entry: entry, name)
    }

    /// The set of today that last changed sides, warm-up to regular or back, with the log before and after it. The Undo
    /// under the sets puts it back as long as nothing else changed: it took the set out of the log for good.
    private var switched: (before: String, after: String, name: String)?

    /// Fixes warm-up `index` of `name` in any workout (nil deletes it), from Edit workout.
    func editWarmup(entry: Int, _ name: String, at index: Int, to set: SetInput?) {
        if entry == todayIndex {
            if let set { editWarmup(index, of: name, to: set) } else { deleteWarmup(index, of: name) }
            return
        }
        applyRemoval(set.map { DossierCore.editWarmup(text, entry: entry, name, index, $0, settings) }
                     ?? DossierCore.deleteWarmup(text, entry: entry, name, index, settings))
    }

    /// After a set changes sides: the working-set prefill is worked out again (kept aside in warm-up mode).
    private func afterSwitch(entry: Int, _ name: String) {
        guard entry == todayIndex else { refill(); return }
        touch(name)
        refill()
        if currentSets.isEmpty { lastSetAt = nil }
    }

    /// Works out the next working set again after a change: on the tiles, or kept aside in warm-up mode, where the
    /// tiles hold a warm-up.
    private func refill() {
        guard let current else { return }
        let next = fill(current)
        if tilesAside { workingDraft = next } else { draft = next }
    }

    /// Warm-up mode on the workout screen. Entering starts from the working set that was ready (as the old sheet did);
    /// leaving puts that working set back.
    func setWarmupMode(_ on: Bool) {
        guard on != warmupMode || warmupEditing != nil else { return }
        if on { setDropAside() }
        editsOneWarmup = false
        if on {
            guard let current, cardioSpec(current) == nil else { return }
            if !warmupMode { workingDraft = draft }
            warmupEditing = nil
            warmupMode = true
        } else {
            warmupMode = false
            warmupEditing = nil
            if let saved = workingDraft { draft = saved }
            workingDraft = nil
        }
    }

    /// Warm-up mode, changing warm-up `index`: its values go on the tiles and the button saves them.
    func beginEditingWarmup(_ index: Int) {
        guard let current, currentWarmups.indices.contains(index) else { return }
        setDropAside()
        if !warmupMode {
            workingDraft = draft
            editsOneWarmup = true
        }
        warmupMode = true
        warmupEditing = index
        draft = currentWarmups[index]
    }

    /// The warm-up on the tiles is no longer being changed: back to where it was tapped, the working sets or warm-up mode.
    func stopEditingWarmup() {
        guard warmupEditing != nil else { return }
        setWarmupMode(!editsOneWarmup)
    }

    /// Logs (or saves the warm-up being changed) from the tiles. Warm-up mode stays on for the next warm-up, unless it
    /// was only on to change that one.
    @discardableResult
    func logWarmupDraft() -> Bool {
        guard warmupMode, let current else { return false }
        if let index = warmupEditing {
            let saved = editWarmup(index, of: current, to: draft)
            if saved {
                if editsOneWarmup { setWarmupMode(false) } else { warmupEditing = nil }
            }
            return saved
        }
        let set = draft
        guard logWarmup(set, for: current, seconds: prefs.warmupSeconds) else { return false }
        sayLogged(current, set, as: "Warm-up")
        return true
    }

    /// The exercise on screen is an assisted one: its weight is help, so less of it is progress.
    var currentAssisted: Bool { current.map { isAssisted(key($0)) } ?? false }

    /// The 1RM switch, for one exercise: help says nothing about a one-rep max.
    func showsOneRM(_ name: String) -> Bool { prefs.oneRMOn && !isAssisted(key(name)) }

    // MARK: Warm-up ramp

    /// The ramp toward the working set on the tiles (shown units), learned from the warm-ups typed before today.
    /// Nil once a working set is logged, for cardio, or with nothing to warm up for.
    var currentRamp: WarmupRamp? {
        guard let current, currentSets.isEmpty, cardioSpec(current) == nil else { return nil }
        let working = displaySet(warmupMode ? (workingDraft ?? draft) : draft)
        let id = "\(key(current))|\(working.logText)|\(liftUnit)|\(prefs.logUnit)|\(todayIndex ?? -1)"
        if let cached = rampCache[id] { return cached }
        let ramp = warmupRamp(doc, settings, current, toward: working, before: todayIndex ?? doc.entries.count,
                              scale: liftScale, unit: liftUnit)
        rampCache[id] = ramp
        return ramp
    }

    /// The part of the ramp still to do (shown units): warm-ups already logged today count toward it, so only the
    /// heavier steps are left. Empty when there is nothing left to fill.
    var rampToFill: [SetInput] {
        guard let ramp = currentRamp else { return [] }
        let logged = currentWarmups.map(displaySet)
        guard !logged.isEmpty else { return ramp.sets }
        // Half a step: a warm-up of 275 lb is 124.7 kg, and after a switch to kg the ramp's 125 is that one, not another.
        let same = liftUnit == "kg" ? 1.25 : 2.5
        if currentAssisted {
            // Help comes down through the ramp: what is left is under the least help logged.
            let least = logged.compactMap { $0.weight?.value }.min() ?? .infinity
            return ramp.sets.filter { ($0.weight?.value ?? 0) <= least - same }
        }
        let heaviest = logged.compactMap { $0.weight?.value }.max() ?? 0
        return ramp.sets.filter { ($0.weight?.value ?? 0) >= heaviest + same }
    }

    /// One tap: logs the rest of the ramp as today's warm-ups of the exercise on screen, in one change (one Undo
    /// in the log's history). No rest starts: they are filled in, not done yet. Returns how many were added.
    @discardableResult
    func fillRamp() -> Int {
        guard let current else { return 0 }
        let sets = rampToFill.map { set -> SetInput in
            var stored = set
            stored.weight = logWeight(set.weight)
            return stored
        }
        guard !sets.isEmpty else { return 0 }
        var revised = text
        for set in sets { revised = DossierCore.logWarmup(revised, current, set, settings, now) }
        guard revised != text else { return 0 }
        apply(revised, logged: true)
        touch(current)
        return sets.count
    }

    /// Takes back the last `count` warm-ups of the exercise on screen (the Undo after a ramp fill, offered only while
    /// the warm-ups are still the ones it left).
    func unfillRamp(_ count: Int) {
        guard let current else { return }
        var revised = text
        for _ in 0..<count {
            guard let entry = todayEntry(parseDoc(revised), now) else { break }
            let n = DossierCore.warmups(entry, current, settings).count
            guard n > 0 else { break }
            revised = DossierCore.deleteWarmup(revised, entry: entry.index, current, n - 1, settings)
        }
        applyRemoval(revised)
        // One of them was on the tiles.
        if let editing = warmupEditing, !currentWarmups.indices.contains(editing) { stopEditingWarmup() }
        touch(current)
    }

    /// The warm-up sets of `name` in any workout, for the calendar.
    func warmups(entry: Int, _ name: String) -> [SetInput] {
        guard doc.entries.indices.contains(entry) else { return [] }
        return DossierCore.warmups(doc.entries[entry], name, settings)
    }

    /// Puts the log back as it was at `since` (History's Edit workout closed with X): every change made there is
    /// undone. Sets logged meanwhile on the watch, the Lock Screen or by Siri were not made there, so they stay.
    /// `marks`: as they were then, when the workout was moved to another day.
    func revertLog(to snapshot: String, since: Date, marks: WorkoutMarks? = nil) {
        if let marks { putBack(marks) }
        guard snapshot != text else { return }
        apply(snapshot)
        for arrival in arrivals where arrival.at >= since {
            if case let .logged(kept) = logFromWatch(text, arrival.ticket, number: arrival.number, settings, now) {
                apply(kept)
            }
        }
        refresh()
        refill()
    }

    /// What goes by the date of a workout and isn't in the log: which one is finished, and the weights picked for next time.
    struct WorkoutMarks: Codable {
        let finished: String?
        let picks: [String: NextPick]
    }

    var workoutMarks: WorkoutMarks {
        WorkoutMarks(finished: prefs.finished, picks: settings.exercises.compactMapValues(\.nextPick))
    }

    private func putBack(_ marks: WorkoutMarks) {
        setPrefs { $0.finished = marks.finished }
        var next = settings
        for (key, pick) in marks.picks { next.exercises[key]?.nextPick = pick }
        keepPicks(next)
    }

    /// The latest day a workout can be moved to: today, or the day before the workout under way, which has to stay the
    /// last one in the log. Nil for the one under way itself.
    func latestDay(entry: Int) -> DayDate? {
        guard sessionActive else { return todayDate }
        return entry == currentEntry ? nil : sessionDate.adding(days: -1)
    }

    /// A move worked out ahead (`readyMove`), and the log it is right for.
    private var readied: (from: String, entry: Int, day: DayDate, moved: (text: String, entry: Int))?

    /// Works out beside the main thread what `moveWorkout` needs, so the move itself takes next to nothing: the new log
    /// read, and what the app shows from it. Changes nothing.
    func readyMove(entry: Int, to day: DayDate) async {
        let text = self.text, settings = self.settings, now = self.now
        let current = self.current, place = self.place, unavailable = self.unavailable
        let dayKey = today.started ? nil : choices.first?.key
        let listed = workoutSteps.map(\.name), split = splitDays, effort = todayEffort, units = prefs.logUnit
        let moved = await Task.detached(priority: .userInitiated) { () -> (text: String, entry: Int)? in
            guard let moved = DossierCore.moveWorkout(text, entry: entry, to: day, now) else { return nil }
            // Kept with the log that was read: asked again, each is there.
            let doc = parseDoc(moved.text)
            _ = recordStars(doc, settings)
            _ = workoutDays(doc, settings, now)
            _ = inferSchedule(doc, settings, now)
            _ = dayChoices(doc, split: split)
            let next = upNext(doc, settings, now, current: current, dayKey: dayKey, place: place, unavailable: unavailable)
            for name in Set(listed + next + [current].compactMap { $0 }) {
                _ = predictedSets(doc, settings, name, now, effort: effort, place: place, units: units)
                _ = targetSets(doc, settings, name, now, effort: effort, place: place)
                _ = lastTime(doc, settings, name, now, place: place)
                _ = prefill(doc, settings, name, today: [], now, place: place, units: units)
            }
            return moved
        }.value
        guard !Task.isCancelled, let moved, self.text == text else { return }
        readied = (text, entry, day, moved)
    }

    /// Takes a workout to another day with everything in it. Returns its new place in the log.
    func moveWorkout(entry: Int, to day: DayDate) -> Int? {
        guard logProblem == nil, let latest = latestDay(entry: entry), day <= latest,
              let old = workout(entry: entry)?.date, old != day, doc.entries.indices.contains(entry) else { return nil }
        let ready = readied.flatMap { $0.entry == entry && $0.day == day && $0.from == text ? $0.moved : nil }
        readied = nil
        guard let moved = ready ?? DossierCore.moveWorkout(text, entry: entry, to: day, now) else { return nil }
        let session = doc.entries[entry].session
        let active = sessionActive
        // Moved to today it is a finished workout, never one under way.
        if !active, day == todayDate { setPrefs { $0.finished = "\(day.month)/\(day.day)" } }
        apply(moved.text)
        guard doc.entries.indices.contains(moved.entry) else { return nil }
        let from = (day: old, session: session), to = (day: day, session: doc.entries[moved.entry].session)
        let kept = settings, finished = prefs.finished
        keepPicks(movingGuests(movingPicks(settings, from: from, to: to), from: from, to: to))
        // Today's went to another day: the one before it was over long ago.
        if !active, todayEntry(doc, now) != nil, prefs.finished != today.date { setPrefs { $0.finished = today.date } }
        // `apply` has worked everything out: again only when more than the log changed.
        if settings != kept || prefs.finished != finished { refreshAll() }
        refill()
        return moved.entry
    }

    /// Where a workout was done.
    func place(entry: Int) -> Place? {
        guard doc.entries.indices.contains(entry), doc.entries[entry].dayLine != nil else { return nil }
        return tagsOf(doc.entries[entry]).place
    }

    func setPlace(entry: Int, _ new: Place) {
        guard entry != currentEntry else { return setPlace(new) }
        apply(DossierCore.setPlace(text, entry: entry, new))
        refill()
    }

    /// How hard a workout was meant to be. Nil without a name, as `place`.
    func effort(entry: Int) -> Effort? {
        guard doc.entries.indices.contains(entry), doc.entries[entry].dayLine != nil else { return nil }
        return tagsOf(doc.entries[entry]).effort
    }

    /// Changes it on any workout. Its sets stay as they were done; what is suggested next follows, as an easier day is no
    /// measure for it.
    func setEffort(entry: Int, _ new: Effort) {
        guard entry != currentEntry else { return changeEffort(new) }
        apply(DossierCore.setEffort(text, entry: entry, new))
        refill()
    }

    /// Deletes a workout as `deleteWorkout` does, and keeps what Undo needs to put it back exactly.
    func deleteWorkoutForUndo(entry: Int, dateLine: String) -> DeletedWorkout? {
        let workout = workout(entry: entry), before = text, finished = prefs.finished, coming = plans.plans
        deleteWorkout(entry: entry, dateLine: dateLine)
        // One emptied before it was deleted has nothing to bring back.
        guard text != before, let workout else { return nil }
        return DeletedWorkout(name: workout.dayName ?? "Workout", date: workout.date, entries: [entry], before: before,
                              after: text, finished: finished, plans: coming, plansAfter: plans.plans)
    }

    /// `day` has something to clear: a workout in the log, or one coming. Not the plan of a workout under way.
    func canClear(_ day: DayDate) -> Bool {
        if historyByDate[day] != nil { return true }
        guard day >= todayDate, day > todayDate || !today.started,
              let name = plans.plan(on: day)?.dayName ?? suggestedDayTypes(through: day)[day] else { return false }
        return !isRestDay(name)
    }

    /// Clear day: every workout logged on `day` is deleted. A coming day with none becomes Rest, as when Rest is picked
    /// for it, so its workout waits for the next day. Nil when there was nothing to clear.
    func clearDayForUndo(_ day: DayDate) -> DeletedWorkout? {
        guard canClear(day) else { return nil }
        let before = text, finished = prefs.finished, coming = plans.plans
        // From the last one up: the places of the others stay what they are.
        let logged = (historyByDate[day] ?? []).sorted { $0.entry > $1.entry }
        guard !logged.isEmpty else {
            let name = coming[day]?.dayName ?? suggestedDayTypes(through: day)[day] ?? "Workout"
            if day == todayDate { selectDay(nil) }
            pickWorkout(restDayName, on: day)
            guard plans.plans != coming else { return nil }
            return DeletedWorkout(name: name, date: day, entries: [], before: before, after: text, finished: finished,
                                  plans: coming, plansAfter: plans.plans, cleared: true)
        }
        // The workout under way comes back with its list, its exercise on screen and its rest.
        let kept = deletionForUndo("") {
            for workout in logged {
                if let line = dateLine(entry: workout.entry) { deleteWorkout(entry: workout.entry, dateLine: line) }
            }
        }
        guard let kept else { return nil }
        return DeletedWorkout(name: logged.count == 1 ? logged[0].dayName ?? "Workout" : "\(logged.count) workouts", date: day,
                              entries: logged.map(\.entry), before: before, after: text, finished: finished, plans: coming,
                              plansAfter: plans.plans, cleared: true, kept: kept)
    }

    /// Undo still puts `deleted` back exactly: nothing else changed the log since, or the plans where only they changed.
    func canUndoDelete(_ deleted: DeletedWorkout) -> Bool {
        text == deleted.after && (!deleted.entries.isEmpty || plans.plans == deleted.plansAfter)
    }

    func undoDeleteWorkout(_ deleted: DeletedWorkout) {
        guard canUndoDelete(deleted) else { return }
        if let kept = deleted.kept { return undo(kept) }
        if deleted.entries.isEmpty { return putBackPlans(deleted.plans, on: deleted.date) }
        setPrefs { $0.finished = deleted.finished }
        let same = plans.plans == deleted.plansAfter
        apply(deleted.before)
        if same, plans.plans != deleted.plans {
            do { try plans.replace(deleted.plans) } catch { StorageProblem.saveFailed("plans", error) }
            refreshAll()
        }
        if current == nil { pickCurrent() }
        refill()
    }

    /// Does `delete` (a set, a warm-up, an exercise or cardio of any workout), and keeps what Undo needs to put it back
    /// exactly. Nil when it changed nothing.
    func deletionForUndo(_ title: String, _ delete: () -> Void) -> Deletion? {
        let before = text, finished = prefs.finished, coming = plans.plans, on = current, home = atHome, rest = restUnderWay
        let list = SessionList(prefs, stagedOrder: stagedOrder, stagedPins: stagedPins)
        delete()
        guard text != before else { return nil }
        return Deletion(title: title, before: before, after: text, finished: finished, plans: coming, plansAfter: plans.plans,
                        list: list, current: on, atHome: home, rest: rest)
    }

    /// Undo still puts `deleted` back exactly: nothing else changed the log since.
    func canUndo(_ deleted: Deletion) -> Bool { text == deleted.after }

    func undo(_ deleted: Deletion) {
        guard canUndo(deleted) else { return }
        let same = plans.plans == deleted.plansAfter
        apply(deleted.before)
        setPrefs {
            deleted.list.restore(&$0)
            $0.finished = deleted.finished
        }
        cachedSteps = nil
        if same, plans.plans != deleted.plans {
            do { try plans.replace(deleted.plans) } catch { StorageProblem.saveFailed("plans", error) }
        }
        refreshAll()
        atHome = deleted.atHome
        // To the exercise it was on: what came back is seen there.
        if today.started, let on = deleted.current { select(on) } else if current == nil { pickCurrent() }
        refill()
        if restEnds == nil, let rest = deleted.rest, rest.end > now { goOn(rest) }
    }

    /// The date line of a workout, to tell later that it is still the one at its place.
    func dateLine(entry: Int) -> String? {
        doc.entries.indices.contains(entry) ? doc.entries[entry].dateLine.text : nil
    }

    /// Removes a whole past workout, from the calendar. Only the one that has this date line: the log may have changed
    /// since it was picked.
    func deleteWorkout(entry: Int, dateLine: String) {
        guard self.dateLine(entry: entry) == dateLine else { return }
        if entry == currentEntry {
            removeToday(entry)
        } else {
            apply(DossierCore.deleteWorkout(text, entry: entry))
        }
        refill()
    }

    func setRestSeconds(_ seconds: Int) { setPrefs { $0.restSeconds = seconds } }

    func setRestNotify(_ on: Bool) { setPrefs { $0.restNotify = on } }

    func setRestHeadsUp(_ on: Bool) { setPrefs { $0.restHeadsUp = on } }

    func setWarmupSeconds(_ seconds: Int) { setPrefs { $0.warmupSeconds = seconds } }
    func setAutomaticOrder(_ on: Bool) { setPrefs { $0.automaticOrder = on } }
    func setPowerlifter(_ on: Bool) { setPrefs { $0.powerlifter = on } }
    func saveUnits(_ units: [String: String]) {
        setPrefs { $0.exerciseUnits.merge(units) { _, new in new } }
    }

    func setShakeToReport(_ on: Bool) {
        setPrefs { $0.shakeToReport = on }
        ShakeCapture.enabled = on
    }

    /// "Get started": the welcome screen is done and Home opens on an empty log.
    func completeOnboarding() { setPrefs { $0.onboarded = true; $0.setupDone = true } }

    /// Settings, Set up again: the setup pages come back over the app. The log and every setting stay.
    func restartSetup() { setPrefs { $0.setupDone = false } }

    /// The end of setup. `tour`: the walkthrough opens next; otherwise it counts as seen (it stays in Settings).
    func finishSetup(tour: Bool) {
        setPrefs {
            $0.onboarded = true
            $0.setupDone = true
            $0.tutorialSeen = !tour
        }
    }

    /// The walkthrough shows after the welcome screen, once, and never over a workout in progress.
    var showTutorial: Bool { prefs.setupDone && !prefs.tutorialSeen && !inWorkout }

    func finishTutorial() { setPrefs { $0.tutorialSeen = true } }

    /// Someone new: "I need your feedback" comes up after their first workout, once.
    func setFeedbackDue(_ due: Bool) { setPrefs { $0.feedbackDue = due } }

    // MARK: Rest timer

    private var restSource: RestSource?
    /// The exercise the rest under way comes after a working set of, and whether −15, +15 or the ring changed that rest.
    private var restExercise: String?
    /// The longest rest of the others in that superset round, 0 without one. A shorter one would never be used.
    private var restFloor = 0
    private var restChanged = false
    /// How long that rest is from its first second to its last. `restTotal` is the time a full ring stands for, which
    /// turning the ring can leave longer.
    private var restLength: TimeInterval = 0
    /// A finger has the ring's end: the rest neither counts down on screen nor runs out under it.
    private var restTurning = false

    /// The rest after a working set of `name`: its own, or the usual one.
    func workingRest(_ name: String) -> Int { prefs.exerciseRests[key(name)] ?? usualRest(name) }

    /// The rest from Settings, longer for a main lift. Asked by its key, so names grouped as one exercise agree.
    func usualRest(_ name: String) -> Int { ExerciseRest.usual(key(name), base: prefs.restSeconds) }

    /// Every rest after a set of `name` is this long from now on. One under way stays as it is.
    func setRest(_ name: String, _ seconds: Int) {
        let kept = ExerciseRest.keeping(seconds, for: key(name), in: prefs.exerciseRests, usual: usualRest(name))
        if kept != prefs.exerciseRests { setPrefs { $0.exerciseRests = kept } }
    }

    /// After −15, +15 or a turn of the ring: the exercise and the length this rest got, to keep for it. Nil once it is kept, and for a
    /// warm-up's rest.
    var restOffer: (name: String, seconds: Int)? {
        guard restChanged, restEnds != nil, restSource == .working, let name = restExercise,
              let seconds = ExerciseRest.offer(restLength, now: workingRest(name)), seconds >= restFloor else { return nil }
        return (name, seconds)
    }

    /// Keep: every rest after a set of that exercise is this long from now on, until another one is kept.
    func keepRest() {
        guard let offer = restOffer else { return }
        setRest(offer.name, offer.seconds)
    }

    private func longestRest(_ round: [String]) -> (name: String, seconds: Int, others: Int)? {
        ExerciseRest.longest(round.map { (name: $0, seconds: workingRest($0)) })
    }

    /// `round`: the exercises this rest comes after, more than one after a superset round. The longest rest among them counts.
    func startRest(source: RestSource = .working, after round: [String] = [], warmup: Int = 0) {
        let longest = longestRest(round)
        guard let duration = source.duration(enabled: prefs.restTimer, working: longest?.seconds ?? prefs.restSeconds,
                                             warmup: warmup) else { return }
        restSource = source
        restExercise = longest?.name
        restFloor = longest?.others ?? 0
        restChanged = false
        forgetRestAside()
        endRestOver()
        let seconds = TimeInterval(duration)
        restTurning = false
        restLength = seconds
        restTotal = seconds
        restEnds = now.addingTimeInterval(seconds)
        restRemaining = duration
        countRest()
    }

    private func countRest() {
        runRestLoop()
        if !isSample { RestSpeaker.shared.beginRest() }
    }

    /// Moves the end by `seconds` (negative to shorten); never below now.
    func addRest(_ seconds: Int) {
        guard let end = restEnds else { return }
        let old = max(0, end.timeIntervalSince(now))
        let new = max(0, old + TimeInterval(seconds))
        restChanged = true
        restLength += new - old
        restTotal = max(1, restTotal + (new - old))
        restEnds = now.addingTimeInterval(new)
        restRemaining = Int(new.rounded(.up))
    }

    /// The ring's end was taken. What is left of the rest now, or nil when none runs.
    func beginRestTurn() -> TimeInterval? {
        guard let end = restEnds, end > now else { return nil }
        restTurning = true
        return end.timeIntervalSince(now)
    }

    /// The finger let go of the ring at `seconds`; nil leaves the rest as it was (nothing turned, or the touch was taken
    /// away). It is set only here: at every step of the turn it would draw the workout again, and the Lock Screen and the
    /// Watch with it.
    func endRestTurn(at seconds: Int?) {
        guard restTurning else { return }
        restTurning = false
        guard let seconds, let end = restEnds else { return }
        let left = TimeInterval(seconds)
        restChanged = true
        restLength = RestTurn.length(of: restLength, left: max(0, end.timeIntervalSince(now)), turnedTo: seconds)
        restTotal = max(restTotal, left)
        restEnds = now.addingTimeInterval(left)
        restRemaining = seconds
    }

    /// Stops the timer without the finish haptic, a rest set aside by a drop too.
    func skipRest() {
        forgetRestAside()
        restSource = nil
        restTurning = false
        endRestOver()
        restTask?.cancel()
        restTask = nil
        restEnds = nil
        restRemaining = 0
        if !isSample { RestSpeaker.shared.cancel() }
    }

    private func forgetRestAside() {
        if restAside != nil { dropHeld?.rest = nil }
    }

    private func countRestOver(from end: Date) {
        let left = Self.restOverLimit - now.timeIntervalSince(end)
        restOverTask?.cancel()
        guard left > 0, sessionActive else { return endRestOver() }
        restOverSince = end
        restOverTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(left))
            if !Task.isCancelled { self?.endRestOver() }
        }
    }

    private func endRestOver() {
        restOverTask?.cancel()
        restOverTask = nil
        if restOverSince != nil { restOverSince = nil }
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
        guard let end = restEnds ?? restAside else { return false }
        if restTurning { return true }
        let left = end.timeIntervalSince(now)
        if left <= 0 {
            // One change alone: the notification stays on the Lock Screen (RestNotifications).
            if restEnds == nil { forgetRestAside() } else { restEnds = nil }
            restSource = nil
            restRemaining = 0
            restFinished += 1
            countRestOver(from: end)
            // Spoken only when the rest has just ended with the app on screen (see RestSpeaker).
            if !isSample { RestSpeaker.shared.finish(late: -left, restSpeech) }
            return false
        }
        let whole = restEnds == nil ? 0 : Int(left.rounded(.up))
        if whole != restRemaining { restRemaining = whole }
        return true
    }

    private static let restKey = "restUnderWay", loggedKey = "lastSetLogged"
    /// What was kept has been read, so it may be written over.
    private var restRead = false

    /// Kept at every change and not only as the app is left: a set from the Watch or the Lock Screen starts a rest in an app
    /// that iOS may close moments later. A rest set aside by a drop is kept as the rest it is.
    private func writeRest() {
        guard restRead, !isSample else { return }
        var kept: KeptRest?
        if let end = restEnds ?? restOverSince {
            kept = rest(to: end)
        } else if let rest = dropHeld?.rest {
            kept = KeptRest(session: sessionID, end: rest.end, total: rest.total, length: rest.length, source: rest.source,
                            exercise: rest.exercise, floor: rest.floor, changed: rest.changed)
        }
        Self.keep(kept, Self.restKey)
    }

    private func rest(to end: Date) -> KeptRest {
        KeptRest(session: sessionID, end: end, total: restTotal, length: restLength, source: restSource,
                 exercise: restExercise, floor: restFloor, changed: restChanged)
    }

    /// The rest running now, for an Undo of what ends it.
    private var restUnderWay: KeptRest? { restEnds.map(rest(to:)) }

    private func goOn(_ kept: KeptRest) {
        restSource = kept.source
        restExercise = kept.exercise
        restFloor = kept.floor
        restChanged = kept.changed
        restLength = kept.length
        restTotal = kept.total
        restEnds = kept.end
        restRemaining = Int(kept.end.timeIntervalSince(now).rounded(.up))
        countRest()
    }

    private static func keep<Value: Encodable>(_ value: Value?, _ key: String) {
        if let data = value.flatMap({ try? JSONEncoder().encode($0) }) {
            UserDefaults.standard.set(data, forKey: key)
        } else {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    private static func kept<Value: Decodable>(_ key: String) -> Value? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(Value.self, from: $0) }
    }

    /// iOS closed the app during a rest: it goes on from where the clock is now. Once, as soon as the log can be read.
    private func readRest() {
        guard !restRead, !isSample, logProblem == nil, lockedFiles.isEmpty else { return }
        restRead = true
        newestLogged = newestLogged ?? Self.kept(Self.loggedKey)
        guard restEnds == nil, let kept: KeptRest = Self.kept(Self.restKey) else { return }
        switch sessionActive && prefs.restTimer ? kept.state(at: now, session: sessionID, limit: Self.restOverLimit) : .gone {
        case .running: goOn(kept)
        case .over: countRestOver(from: kept.end)
        case .gone: writeRest()
        }
    }

    func select(_ name: String) {
        arrivedFrom = nil
        setDropAside()
        rememberDraft()
        let selected = key(name)
        // Picked again after it was deleted: it is part of the workout again.
        if removedToday.contains(selected) { setRemoved(name, false) }
        current = properName(name)
        if today.started, hasSessionOrder, prefs.selectedLift != selected {
            setPrefs { $0.selectedLift = selected }
        }
        refreshCurrent()
        if cardioSpec(name) == nil {
            draft = fill(name)
            // Numbers changed earlier this session for this exercise (and not logged yet) come back.
            if let kept = editedDrafts[key(name)], kept.index == currentSets.count { draft = kept.draft }
        }
    }

    /// Weight and reps changed on screen but not logged, per exercise (key), for the whole session: switching
    /// exercises keeps them, and leaving an unlogged workout turns them into today's plan.
    private var editedDrafts: [String: (index: Int, suggested: SetInput, draft: SetInput)] = [:]

    private func rememberDraft() {
        guard let current, cardioSpec(current) == nil, let suggested, let filled else { return }
        let working = tilesAside ? (workingDraft ?? draft) : draft
        let k = key(current)
        if working != filled {
            editedDrafts[k] = (currentSets.count, suggested, working)
        } else {
            editedDrafts[k] = nil
        }
    }

    // MARK: Numbers not logged, after iOS closed the app

    /// What the file holds. A workout with nothing logged waits in `stagedBefore` until the app is on screen.
    private var unlogged: UnloggedSets?
    private var unloggedRead = false
    private var stagedBefore: UnloggedSets?

    /// The app is being left, and iOS may close it: what stands on the tiles and isn't logged goes into a file beside the
    /// log. `typing`: a card over the workout has something typed on it, so the workout is needed even with nothing changed.
    func keepUnlogged(typing: Bool = false) {
        guard !isSample, unloggedRead, stagedBefore == nil, logProblem == nil, let store else { return }
        let kept = unloggedNow(typing)
        guard kept != unlogged else { return }
        do {
            try Disk.writeNow("unlogged") {
                if let kept { return try store.saveJSON("unlogged", kept) }
                try FileManager.default.removeItem(at: store.url(for: "unlogged", ext: "json"))
            }
            unlogged = kept
        } catch {}
    }

    private func unloggedNow(_ typing: Bool) -> UnloggedSets? {
        guard sessionActive else { return nil }
        // Only looked at: what is on screen now is no change to come back to while the app runs.
        let before = editedDrafts
        defer { editedDrafts = before }
        rememberDraft()
        var kept = UnloggedSets(day: todayDate, session: sessionID, lift: current.map(key), done: currentSets.count,
                                next: editedDrafts.mapValues { .init(index: $0.index, suggested: $0.suggested, draft: $0.draft) },
                                rpe: prefs.rpeOn ? draftRPE : nil)
        if warmupMode {
            kept.aside = .warmup(draft, editing: warmupEditing, alone: warmupEditing != nil && editsOneWarmup)
        } else if dropMode {
            kept.aside = .drop(draft)
        }
        if opening?.newSession == true, let day = today.day {
            var plan = provisionalPlan()
            plan?.chosen = true
            guard plan != nil || typing || !kept.isEmpty else { return nil }
            kept.staged = .init(day: day, another: opening.flatMap { todayEntry($0.doc, now) } != nil, started: stagedStart, plan: plan)
        }
        return kept.isEmpty ? nil : kept
    }

    /// Once, as soon as the files can be read.
    private func readUnlogged() {
        guard !unloggedRead, !isSample, logProblem == nil, lockedFiles.isEmpty, let store, !store.isLocked("unlogged") else { return }
        unloggedRead = true
        guard let kept = store.loadJSON("unlogged", as: UnloggedSets.self).value else { return }
        unlogged = kept
        if kept.staged != nil {
            stagedBefore = kept
        } else if sessionActive, kept.session == sessionID {
            putBack(kept)
        }
    }

    /// The numbers go back on the tiles, each only for the set it was meant for: the Watch may have logged that one since.
    private func putBack(_ kept: UnloggedSets) {
        if let lift = kept.lift, current.map(key) != lift, let step = workoutSteps.first(where: { key($0.name) == lift }) {
            select(step.name)
        }
        for (name, next) in kept.next where editedDrafts[name] == nil {
            editedDrafts[name] = (next.index, next.suggested, next.draft)
        }
        refreshNext(now)
        guard let current, key(current) == kept.lift, cardioSpec(current) == nil, currentSets.count == kept.done else { return }
        if let next = kept.next[key(current)], next.index == kept.done { draft = next.draft }
        if prefs.rpeOn { draftRPE = kept.rpe }
        switch kept.aside {
        case let .warmup(set, editing, alone):
            if !alone { setWarmupMode(true) }
            if let editing { beginEditingWarmup(editing) }
            if warmupMode, warmupEditing == editing { draft = set }
        case let .drop(set):
            beginDrop()
            if dropMode { draft = set }
        case nil: break
        }
    }

    /// A workout that was started and changed with nothing logged when iOS closed the app is in no file. It begins again
    /// as it stood, on the same day only. True when it did.
    func beginUnlogged() -> Bool {
        guard let kept = stagedBefore, let was = kept.staged else { return false }
        stagedBefore = nil
        guard kept.day == todayDate, logProblem == nil, !sessionActive, today.started == was.another else { return false }
        // As leaving the Workout tab does (`leftWorkoutTab`): what was changed is today's plan, and Start goes by it.
        if let plan = was.plan {
            do { try plans.set(plan) } catch { StorageProblem.saveFailed("plans", error) }
            dropPicks(against: plan)
            selectDay(nil)
            refreshAll()
        }
        begin(was.day, newSession: was.another)
        guard sessionActive else { return false }
        if let started = was.started { stagedStart = started }
        putBack(kept)
        return true
    }

    func cardio(on entry: Int) -> [CardioEntry] {
        guard doc.entries.indices.contains(entry) else { return [] }
        return cardioEntries(doc.entries[entry])
    }

    var todayCardio: [CardioEntry] { currentEntry.map(cardio(on:)) ?? [] }

    func undoCardio(named name: String) {
        guard let entry = currentEntry, let index = todayCardio.lastIndex(where: { key($0.name) == key(name) }) else { return }
        applyRemoval(DossierCore.deleteCardio(text, entry: entry, bout: index))
        Spoken.say("\(name) undone.")
    }

    // MARK: Walks, runs and rides from the Apple Watch (HealthSync.recorded)

    /// The recorded ones that are not in the log yet, newest first.
    func boutsToOffer(_ recorded: [RecordedBout]) -> [RecordedBout] {
        logProblem == nil && !isSample ? DossierCore.boutsToOffer(recorded, doc, now) : []
    }

    /// Writes a recorded bout on the day it was done, as if it had been typed there. True when it is in the log.
    func addRecorded(_ bout: RecordedBout) -> Bool {
        guard logProblem == nil else { return false }
        let entry = bout.entry(metric: speedUnit == "km/h"), day = DayDate(bout.start)
        if day == todayDate { logCardio(entry) } else { logPastWorkout(on: day, dayName: "Cardio", [], cardio: [entry]) }
        return recordedBout(doc, id: bout.id) != nil
    }

    /// Takes a recorded bout back out, with its workout when nothing else is in it.
    func removeRecorded(_ bout: RecordedBout) {
        guard let place = recordedBout(doc, id: bout.id) else { return }
        let revised = DossierCore.deleteCardio(text, entry: place.entry, bout: place.bout)
        let underWay = place.entry == currentEntry && sessionActive
        if !underWay, parseDoc(revised).entries[place.entry].isBare, let line = dateLine(entry: place.entry) {
            deleteWorkout(entry: place.entry, dateLine: line)
        } else {
            applyRemoval(revised)
        }
    }

    /// Writes a cardio bout. From Home it stays on Home. During a workout it stays on the workout.
    func logCardio(_ entry: CardioEntry) {
        let stayHome = !inWorkout
        let timestamp = now
        let standalone = !today.started || (isActivityDay(today.day) && today.exercises.isEmpty)
        let revised = DossierCore.logCardio(text, entry, timestamp, finished: doc.finished)
        guard revised != text else {
            saveError = Problem(title: "This activity wasn’t logged", advice: "Check its numbers, then try again.")
            return
        }
        apply(revised, save: false, logged: true)
        touch(entry.name)
        if stayHome {
            atHome = true
            if standalone { setPrefs { $0.finished = today.date } }
        }
        saveTask?.cancel()
        saveNow()
        if !isSample { Spoken.say("\(entry.name) logged, \(entry.summary).") }
    }

    // MARK: Heart rate of a class (HealthSync.fillClasses)

    /// The classes without one, of the last `days` or of the whole log.
    func classesToRead(days: Int?) -> [ClassToRead] {
        guard takesHeart else { return [] }
        return DossierCore.classesToRead(doc, now, since: days.map { todayDate.adding(days: -$0) })
    }

    /// Not while a workout is under way: Undo there goes by the log as it was.
    private var takesHeart: Bool { logProblem == nil && !isSample && opening == nil && !sessionActive }

    func addHeart(_ heart: ClassHeart, to one: ClassToRead) {
        guard takesHeart else { return }
        apply(DossierCore.addHeart(text, heart, to: one, now))
    }

    // MARK: Planks and holds from the Cardio card

    /// Logged there as a hold: counted by time, and neither cardio nor a sport.
    func isHold(_ name: String) -> Bool { cardioSpec(name) == nil && usesTime(name) }

    var holdsToOffer: [String] { DossierCore.holdsToOffer(doc, settings) }

    /// The timed sets of the last workout that had this hold, and its day.
    func lastHold(_ name: String) -> (date: DayDate, sets: [SetInput])? {
        let k = key(name)
        for day in history.reversed() {
            let sets = day.exercises.first { $0.key == k }?.sets.filter { $0.seconds != nil } ?? []
            if !sets.isEmpty { return (day.date, sets) }
        }
        return nil
    }

    /// Writes sets of a hold the way `logCardio` writes a bout: from Home it stays on Home, during a workout they are
    /// sets of that workout. No rest starts.
    func logHold(_ name: String, _ sets: [SetInput]) {
        guard !sets.isEmpty else { return }
        let stayHome = !inWorkout
        let standalone = !today.started || (isActivityDay(today.day) && today.exercises.isEmpty)
        let revised = DossierCore.logHold(text, name, sets, settings, now, place: place,
                                          superset: today.started ? superset(of: name) : [], finished: doc.finished)
        guard revised != text else {
            saveError = Problem(title: "This exercise wasn’t logged", advice: "Check its numbers, then try again.")
            return
        }
        editedDrafts[key(name)] = nil
        apply(revised, save: false, logged: true)
        touch(name)
        supersetUndo = nil
        if sessionActive, !warmupMode, let current, key(current) == key(name) { refill() }
        if stayHome {
            atHome = true
            if standalone { setPrefs { $0.finished = today.date } }
        }
        saveTask?.cancel()
        saveNow()
    }

    // MARK: Studio classes

    /// Starts `name` the way its kind needs. A class (core class, Pilates) with no exercises planned is a preset:
    /// it is logged after it happens, on its class card, so it opens that card instead of a workout. Anything else
    /// is a normal workout. Every Start path goes through here, so a class typed into New workout or picked from a
    /// suggestion never becomes a lifting day with sets.
    func begin(_ typed: String, newSession: Bool = false) {
        let name = dayName(typed)
        if classActivity(name) != nil, !hasPlannedExercises(name) {
            route.tab = .today
            classToLog = ClassToLog(name: name)
        } else if newSession {
            startSession(name)
        } else {
            start(name)
        }
    }

    private func hasPlannedExercises(_ name: String) -> Bool {
        let wanted = normalizeDay(name).key
        return choices.first { $0.key == wanted }.map { !plan(for: $0).isEmpty } ?? false
    }

    /// Writes a class that already happened as a workout of its own, named as the user calls it ("Solid Core"),
    /// and shows it as finished: no logging screen.
    func logClass(_ entry: CardioEntry, name: String) {
        // Mid-workout it joins that workout, like any other bout, so the open session is not cut off.
        if sessionActive { logCardio(entry); return }
        let revised = DossierCore.logClass(text, entry, day: name, now, finished: doc.finished)
        guard revised != text else {
            saveError = Problem(title: "This class wasn’t logged", advice: "Check its time, then try again.")
            return
        }
        apply(revised, save: false, logged: true)
        atHome = true
        setPrefs { $0.finished = today.date }
        saveTask?.cancel()
        saveNow()
    }

    func logDraft() { beforeFour(logTiles) }

    private func logTiles() {
        // The Watch and the Lock Screen log what the tiles show: in warm-up mode that is a warm-up.
        if warmupMode { logWarmupDraft(); return }
        if dropMode { logDrop(); return }
        guard let current, cardioSpec(current) == nil else { return }
        let group = superset(of: current)
        apply(logSet(text, current, draft, settings, now, rpe: prefs.rpeOn ? draftRPE : nil, superset: group), logged: true)
        draftRPE = nil
        editedDrafts[key(current)] = nil
        touch(current)
        noteLogged(current, warmup: false)
        lastSetAt = now
        draft = fill(current)
        moveOn(from: current, in: group)
        if let set = today.exercises.first(where: { $0.key == key(current) })?.sets.last { sayLogged(current, set) }
    }

    /// After a set or a drop of `current`, done with `group`: the next exercise of a superset, and the rest.
    private func moveOn(from current: String, in group: [String]) {
        supersetUndo = nil
        // A superset: straight on to the next exercise of the round, and the rest only once the round is over.
        var rests = true
        let members = supersetMembers(group)
        switch supersetStep(members.map { ($0.name, $0.done) }, after: current, settings.aliases) {
        case let .partner(name):
            rests = false
            skipRest()
            select(name)
            arrivedFrom = current
        case let .round(name):
            select(name)
            arrivedFrom = current
        case .alone:
            break
        }
        if prefs.restTimer && rests { startRest(after: supersetRound(members, after: current, settings.aliases)) }
    }

    // MARK: Drop sets

    /// What waits while a drop is on the tiles.
    private struct DropHeld {
        /// How many sets the exercise had: with one more or fewer the drop's set is no longer the last.
        let sets: Int
        /// The rest that was running, which goes on when nothing is dropped after all.
        var rest: (end: Date, total: TimeInterval, length: TimeInterval, source: RestSource?, exercise: String?, floor: Int, changed: Bool)?
        /// The superset exercise that was on screen, and the one its set came from.
        var partner: (name: String, from: String)?
    }

    /// The set a drop would go with: the one logged last, on the exercise a superset, or the Watch, just moved on from
    /// too.
    private var dropBase: (name: String, index: Int, set: SetInput)? {
        guard !warmupMode, let name = arrivedFrom ?? current, cardioSpec(name) == nil,
              let sets = today.exercises.first(where: { $0.key == key(name) })?.sets, let set = sets.last else { return nil }
        return (name, sets.count - 1, set)
    }

    var canDrop: Bool { dropBase != nil }

    /// Names the set a drop would go with, for the Watch: a tap that comes late, or twice, must not begin one on another set.
    var dropToken: String? {
        guard sessionActive, !dropMode, let base = dropBase else { return nil }
        return "\(sessionID)|\(key(base.name))|\(base.index)|\(base.set.drops.count)"
    }

    func dropFromWatch(_ token: String?) {
        guard let token, token == dropToken, logProblem == nil else { return }
        beginDrop()
    }

    /// On to `name` once the last planned set of `logged` was logged away from the phone. Undo and Drop set still go back to it.
    func goOn(to name: String, after logged: String) {
        select(name)
        arrivedFrom = logged
    }

    /// While a drop is on the tiles: which one of its set it is (1-based), and what it comes down from.
    var dropNumber: Int? { dropMode ? (currentSets.last?.drops.count ?? 0) + 1 : nil }
    var droppedFrom: SetInput? { dropMode ? currentSets.last.map { $0.drops.last ?? $0.plain } : nil }

    /// Which way the page turns as a drop begins, or is left: a superset may be on another exercise by then.
    func dropPageForward() -> Bool? {
        guard let held = dropHeld else { return undoPageForward() }
        guard let partner = held.partner, let here = workoutIndex,
              let there = workoutSteps.firstIndex(where: { key($0.name) == key(partner.name) }) else { return nil }
        return there > here
    }

    /// All of today's drops, for the tap you feel as one is logged.
    var dropCount: Int { today.exercises.reduce(0) { $0 + $1.sets.reduce(0) { $0 + $1.drops.count } } }

    /// Sets to come as they are shown (`sets`, in the unit of `name`; the first is number `from`), each with the drops its
    /// last time had, at the weights Drop set would offer. Only for looking at: plans and logging never have them.
    func remindingDrops(_ name: String, _ sets: [SetInput], from: Int = 0) -> [SetInput] {
        guard let before = lastTime(doc, settings, name, now, place: place)?.sets, before.contains(where: { !$0.drops.isEmpty })
        else { return sets }
        let scale = scale(for: name), step = unit(name) == "kg" ? 2.5 : 5.0
        return sets.enumerated().map { i, set in
            guard before.indices.contains(from + i) else { return set }
            let last = scale.set(before[from + i])
            let top = set.weight == .max && !last.drops.isEmpty ? heaviest(doc, settings, name).map(scale.shown) : nil
            var out = set
            for _ in last.drops {
                out.drops.append(DropSet.suggested(after: out, last: last, step: step, assisted: isAssisted(key(name)), top: top))
            }
            return out
        }
    }

    /// Drop set: no rest, and less weight on the tiles, to log onto the set just done.
    func beginDrop() {
        guard !dropMode, let base = dropBase, let entry = todayIndex else { return }
        // A line only typing could have made ("3x8") has no place for it.
        guard addDrop(text, entry: entry, base.name, base.index, base.set, settings) != text else {
            saveError = Problem(title: "No drop set can be added here", advice: "This set was typed in another way. Edit the set, then try again.")
            return
        }
        var held = DropHeld(sets: base.index + 1)
        if let from = arrivedFrom, let current {
            held.partner = (current, from)
            select(from)
        }
        if let end = restEnds, end > now {
            held.rest = (end, restTotal, restLength, restSource, restExercise, restFloor, restChanged)
        }
        skipRest()
        workingDraft = draft
        dropHeld = held
        draft = suggestedDrop(base.index, base.set)
        if held.rest != nil { countRest() }
    }

    private func suggestedDrop(_ index: Int, _ set: SetInput) -> SetInput {
        guard let current else { return set.plain }
        if let back = dropTakenBack, back.lift == key(current), back.set == index, back.place == set.drops.count { return back.drop }
        // In the unit on the tiles, so it is a weight that can be loaded.
        let before = last.flatMap { $0.sets.indices.contains(index) ? $0.sets[index] : nil }
        let top = set.weight == .max ? heaviest(doc, settings, current).flatMap { displayWeight(.number($0))?.value } : nil
        var out = DropSet.suggested(after: displaySet(set), last: before.map(displaySet), step: liftStep,
                                    assisted: currentAssisted, top: top)
        let same = before.flatMap { $0.drops.indices.contains(set.drops.count) ? $0.drops[set.drops.count].weight : nil }
        out.weight = liftScale.input(out.weight, original: same)
        return out
    }

    /// The drop leaves the tiles, and the working set that was ready comes back.
    private func endDrop() {
        guard dropMode else { return }
        dropHeld = nil
        if let saved = workingDraft { draft = saved }
        workingDraft = nil
    }

    /// Drop set tapped again: nothing was dropped, so the rest goes on and a superset is where it was.
    func leaveDrop() {
        // A rest that ran out this very moment is told first.
        tickRest()
        guard let held = dropHeld else { return }
        endDrop()
        if let partner = held.partner {
            select(partner.name)
            arrivedFrom = partner.from
        }
        goOnResting(held)
    }

    /// The drop is left for something else, another exercise or a warm-up: nothing was dropped, so the rest goes on.
    private func setDropAside() {
        guard dropMode else { return }
        tickRest()
        guard let held = dropHeld else { return }
        endDrop()
        goOnResting(held)
    }

    private func goOnResting(_ held: DropHeld) {
        guard let rest = held.rest, rest.end > now else { return }
        restSource = rest.source
        restExercise = rest.exercise
        restFloor = rest.floor
        restChanged = rest.changed
        restLength = rest.length
        restTotal = rest.total
        restEnds = rest.end
        restRemaining = Int(rest.end.timeIntervalSince(now).rounded(.up))
        countRest()
    }

    /// Logs the tiles as a drop of the last set. The set count stays; the rest starts, as after a set.
    private func logDrop() {
        guard let current, let entry = todayIndex, !currentSets.isEmpty else { return endDrop() }
        let revised = addDrop(text, entry: entry, current, currentSets.count - 1, draft, settings)
        guard revised != text else { return }
        let drop = draft
        apply(revised)
        endDrop()
        dropTakenBack = nil
        touch(current)
        noteLogged(current, warmup: false)
        lastSetAt = now
        moveOn(from: current, in: superset(of: current))
        sayLogged(current, drop, as: "Drop")
    }

    /// Adds the drop Drop set would offer to set `index` of `name` in any workout, to be fixed there.
    func putDrop(entry: Int, _ name: String, to index: Int) {
        guard let sets = workout(entry: entry)?.exercises.first(where: { $0.key == key(name) })?.sets, sets.indices.contains(index) else { return }
        let scale = scale(for: name), set = scale.set(sets[index])
        let top = set.weight == .max ? heaviest(doc, settings, name).map(scale.shown) : nil
        var drop = DropSet.suggested(after: set, last: nil, step: unit(name) == "kg" ? 2.5 : 5, assisted: isAssisted(key(name)), top: top)
        // Too light to go down: the weight as it is written, not turned over and back.
        drop.weight = scale.input(drop.weight, original: (sets[index].drops.last ?? sets[index]).weight)
        let revised = DossierCore.addDrop(text, entry: entry, name, index, drop, settings)
        guard revised != text else {
            saveError = Problem(title: "No drop set can be added here", advice: "This set was typed in another way. Edit the set, then try again.")
            return
        }
        apply(revised)
        if entry == todayIndex { touch(name) }
        refill()
    }

    /// Fixes drop `position` of set `index` of `name` in any workout (nil deletes it).
    func editDrop(entry: Int, _ name: String, at index: Int, _ position: Int, to drop: SetInput?) {
        applyRemoval(DossierCore.editDrop(text, entry: entry, name, index, at: position, drop, settings))
        if entry == todayIndex { touch(name) }
        refill()
    }

    // MARK: A whole exercise at once

    /// The sets of `name` still to do as its card shows them, when they can all be logged as they are: none of them
    /// waits for a weight, and it is no cardio.
    func setsToLogAll(_ name: String, planned: [SetInput]) -> [SetInput] {
        guard logProblem == nil, cardioSpec(name) == nil else { return [] }
        let done = loggedCount(name)
        let left = Array(planned.dropFirst(done).prefix(max(0, targetCount(name) - done)))
        let bare = left.contains { $0.weight == nil && $0.measure == nil }
        return bare && !bodyweightPossible(doc, settings, name) ? [] : left
    }

    /// Logs `sets` of `name` in one go, as after a workout logged late: no rest starts, and the screen stays where it is.
    func logAll(_ name: String, _ sets: [SetInput]) -> LoggedAll? {
        guard logProblem == nil, cardioSpec(name) == nil, !sets.isEmpty else { return nil }
        let k = key(name), onScreen = current.map(key) == k
        let before = text, group = superset(of: name)
        let kept = SessionList(prefs, stagedOrder: stagedOrder, stagedPins: stagedPins)
        let edited = editedDrafts[k]
        if onScreen {
            setWarmupMode(false)
            endDrop()
        }
        let shown = onScreen ? draft : nil, offered = (suggested, filled)
        var next = text
        for set in sets { next = logSet(next, name, set, settings, now, superset: group) }
        guard next != before else { return nil }
        editedDrafts[k] = nil
        apply(next, logged: true)
        touch(name)
        supersetUndo = nil
        if onScreen {
            draftRPE = nil
            draft = fill(name)
        }
        return LoggedAll(name: name, count: sets.count, before: before, after: text, kept: kept, draft: shown,
                         suggested: offered.0, filled: offered.1,
                         edited: edited.map { .init(index: $0.index, suggested: $0.suggested, draft: $0.draft) })
    }

    /// Undo still takes back just those sets: nothing else changed the log since.
    func canUndoLogAll(_ logged: LoggedAll) -> Bool { text == logged.after && today.started }

    func undoLogAll(_ logged: LoggedAll) {
        guard canUndoLogAll(logged) else { return }
        applyRemoval(logged.before)
        // Nothing was logged before it: the workout is provisional again, with its own order (`applyRemoval`).
        if opening == nil {
            setPrefs { logged.kept.restore(&$0) }
        } else {
            stagedOrder = logged.kept.stagedOrder
            stagedPins = logged.kept.stagedPins
        }
        cachedSteps = nil
        refresh()
        let k = key(logged.name)
        if let edited = logged.edited { editedDrafts[k] = (edited.index, edited.suggested, edited.draft) }
        if current.map(key) == k {
            setWarmupMode(false)
            endDrop()
            refill()
            // With what it was offered as, or a set taken back before Log all counts as typed and comes back each time.
            if let shown = logged.draft { (draft, suggested, filled) = (shown, logged.suggested, logged.filled) }
        }
        refreshCurrent()
    }

    // MARK: Supersets

    /// Where Log set takes the screen next, worked out before the set is logged (for the page's slide direction):
    /// true forward, false back, nil when it stays.
    func pageAfterLog() -> Bool? {
        guard let current, cardioSpec(current) == nil else { return nil }
        let group = superset(of: current)
        guard group.count >= 2 else { return nil }
        let members = supersetMembers(group, logging: dropMode ? nil : current)
        switch supersetStep(members.map { ($0.name, $0.done) }, after: current, settings.aliases) {
        case .partner: return true
        case .round: return false
        case .alone: return nil
        }
    }

    private func loggedCount(_ name: String) -> Int {
        let k = key(name)
        return today.exercises.first { $0.key == k }?.sets.count ?? 0
    }

    private func isDone(_ name: String) -> Bool { loggedCount(name) >= targetCount(name) }

    /// The superset `group` with the sets each has now, or will have once a set of `logging` is in. One marked "couldn't
    /// do it" has nothing left to do, so the round passes over it.
    private func supersetMembers(_ group: [String], logging: String? = nil) -> [(name: String, done: Bool, sets: Int)] {
        guard !group.isEmpty else { return [] }
        let k = logging.map(key), missed = notDoneToday
        return group.map { name in
            let count = loggedCount(name) + (key(name) == k ? 1 : 0)
            return (name, count >= targetCount(name) || (count == 0 && missed[key(name)] != nil), count)
        }
    }

    /// Today's supersets, by name, each in workout order.
    var supersets: [[String]] {
        _ = workoutSteps
        return cachedSupersets
    }

    /// The superset `name` is in today (itself included, in order), or empty.
    func superset(of name: String) -> [String] {
        let k = key(name)
        return supersets.first { $0.contains { key($0) == k } } ?? []
    }

    /// The supersets this session was set up with (keys): the ones joined or split here, else the ones written in
    /// today's log and, for exercises in none of those, last time's on the same day.
    private var supersetKeys: [[String]] {
        if prefs.supersetDate == sessionID {
            // Through `key` again, each once: two members can have become one exercise since (a rename, a group).
            return prefs.supersets.map { group in
                var seen = Set<String>()
                return group.map(key).filter { seen.insert($0).inserted }
            }
        }
        var groups: [[String]] = []
        if let entry = todayEntry(doc, now) {
            groups = DossierCore.supersets(entry, settings.aliases).map { $0.map(key) }
        }
        let dayKey = today.day.flatMap { normalizeDay($0).key }
        var last = dayKey.map { lastSessionSupersets(doc, settings, dayKey: $0, now).map { $0.map(key) } } ?? []
        // Renamed to a name never used before: the list is the one from before, with its supersets.
        if !keptToday.isEmpty, dayKey.flatMap({ lastSessionSummary(doc, settings, dayKey: $0, now) }) == nil {
            last = prefs.keptSupersets.map { $0.map(key) }
        }
        // Paired, or taken apart, in today's plan.
        if let planned = todayPlan?.supersets { last = planned.map { $0.map(key) } }
        for group in last {
            let taken = Set(groups.joined())
            if group.allSatisfy({ !taken.contains($0) }) { groups.append(group) }
        }
        return groups
    }

    /// Keeps each superset together in the workout order, where its first exercise is.
    private func adjoinSupersets(_ steps: [WorkoutStep]) -> (steps: [WorkoutStep], groups: [[String]]) {
        let keys = steps.map { key($0.name) }
        let position = Dictionary(keys.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        let groups = supersetKeys
            .map { group in group.filter { position[$0] != nil }.sorted { position[$0]! < position[$1]! } }
            .filter { $0.count >= 2 }
        guard !groups.isEmpty else { return (steps, []) }
        var out: [WorkoutStep] = []
        var placed = Set<String>()
        for (i, step) in steps.enumerated() where !placed.contains(keys[i]) {
            if let group = groups.first(where: { $0.contains(keys[i]) }) {
                for member in group where placed.insert(member).inserted { out.append(steps[position[member]!]) }
            } else {
                placed.insert(keys[i])
                out.append(step)
            }
        }
        let names = groups.map { group in group.map { steps[position[$0]!].name } }
        return (out, names)
    }

    /// The last superset change, until it is undone, a set is logged, or a few seconds pass.
    struct SupersetUndo: Identifiable, Equatable {
        let id = UUID()
        let title: String
        let groups: [[String]]
        let order: [String]
        let orderDate: String
        let pinned: [String]
        let hadSessionGroups: Bool
        static func == (a: Self, b: Self) -> Bool { a.id == b.id }
    }
    @Published private(set) var supersetUndo: SupersetUndo?

    /// The superset exercise whose set just brought the screen here; Undo goes back to it. Any other move clears it.
    @Published private(set) var arrivedFrom: String?

    /// Which way Undo turns the page, when it goes back to another exercise.
    func undoPageForward() -> Bool? {
        guard let from = arrivedFrom, let here = workoutIndex,
              let there = workoutSteps.firstIndex(where: { key($0.name) == key(from) }) else { return nil }
        return there > here
    }

    /// `name` was dropped on `target` in the workout list: it joins target's superset (or the two start one), just
    /// after the last exercise of it.
    func joinSuperset(_ name: String, onto target: String) {
        let k = key(name), t = key(target)
        guard k != t else { return }
        rememberSupersets("Superset made")
        var groups = supersets.map { $0.map(key) }.map { $0.filter { $0 != k } }.filter { $0.count >= 2 }
        if let i = groups.firstIndex(where: { $0.contains(t) }) {
            groups[i].append(k)
        } else {
            groups.append([t, k])
        }
        // Right after the last exercise of the superset it joins.
        let group = groups.first { $0.contains(k) }!
        var keys = workoutSteps.map { key($0.name) }
        keys.removeAll { $0 == k }
        let after = group.filter { $0 != k }.compactMap { keys.firstIndex(of: $0) }.max() ?? (keys.count - 1)
        keys.insert(k, at: min(after + 1, keys.count))
        setSupersets(groups, order: keys, moved: name)
    }

    /// `name` was dragged out of its superset, to `destination` in the workout list.
    func leaveSuperset(_ name: String, to destination: Int) {
        let k = key(name)
        guard supersets.contains(where: { $0.contains { key($0) == k } }) else { return }
        rememberSupersets("Superset split")
        let groups = supersets.map { $0.map(key).filter { $0 != k } }.filter { $0.count >= 2 }
        var keys = workoutSteps.map { key($0.name) }
        keys.removeAll { $0 == k }
        keys.insert(k, at: max(0, min(destination, keys.count)))
        setSupersets(groups, order: keys, moved: name)
    }

    func undoSuperset() {
        guard let undo = supersetUndo else { return }
        supersetUndo = nil
        setPrefs {
            $0.supersets = undo.groups
            // Always this session's own from here: the log may already hold the change being undone, and with no
            // date the groups would be read back from it.
            $0.supersetDate = sessionID
            $0.workoutOrder = undo.order
            $0.workoutOrderDate = undo.orderDate
            $0.pinnedKeys = undo.pinned
        }
        cachedSteps = nil
        objectWillChange.send()
        writeSupersets()
    }

    func clearSupersetUndo(_ id: UUID) { if supersetUndo?.id == id { supersetUndo = nil } }

    private func rememberSupersets(_ title: String) {
        let own = prefs.supersetDate == sessionID
        supersetUndo = SupersetUndo(title: title, groups: own ? prefs.supersets : supersetKeys,
                                    order: prefs.workoutOrder, orderDate: prefs.workoutOrderDate,
                                    pinned: prefs.pinnedKeys, hadSessionGroups: own)
    }

    private func setSupersets(_ groups: [[String]], order: [String], moved name: String) {
        let date = sessionID
        setPrefs {
            $0.supersets = groups
            $0.supersetDate = date
        }
        cachedSteps = nil
        if opening?.newSession == true {
            stagedOrder = order
            if !stagedPins.contains(key(name)) { stagedPins.append(key(name)) }
        } else {
            let keep = hasSessionOrder
            setPrefs { $0.pinnedKeys = (keep ? $0.pinnedKeys.filter { $0 != key(name) } : []) + [key(name)] }
            var saved = sessionOrder(workoutSteps)
            saved.keys = order
            saveOrder(saved)
            touch(name)
        }
        cachedSteps = nil
        objectWillChange.send()
        writeSupersets()
    }

    /// Writes today's supersets into the log: exercises with sets logged move into their block; ones taken out of
    /// a superset come out of it. Nothing is written for a workout not started yet.
    private func writeSupersets() {
        guard opening == nil, let entry = todayIndex else { return }
        let wanted = supersets
        let logged = Set(today.exercises.map(\.key))
        var out = text
        let inLog = DossierCore.supersets(parseDoc(out).entries[entry], settings.aliases)
        for name in inLog.joined() {
            let k = key(name)
            let group = wanted.first { $0.contains { key($0) == k } }.map { Set($0.map(key)) }
            let block = Set(inLog.first { $0.contains(name) }!.map(key))
            if group == nil || !block.isSubset(of: group!) {
                out = DossierCore.leaveSuperset(out, entry: entry, name, settings)
            }
        }
        for group in wanted {
            let members = group.filter { logged.contains(key($0)) }
            guard !members.isEmpty else { continue }
            let blocks = DossierCore.supersets(parseDoc(out).entries[entry], settings.aliases)
            let keys = Set(members.map(key))
            if blocks.contains(where: { Set($0.map(key)) == keys }) { continue }
            out = DossierCore.joinSuperset(out, entry: entry, members, settings)
        }
        if out != text { apply(out) }
    }

    func undo() {
        // One step back: a drop that isn't logged yet leaves the tiles.
        if dropMode { return leaveDrop() }
        // Just moved on by a superset: Undo takes back the set that moved it, on its own exercise.
        if let from = arrivedFrom, today.exercises.contains(where: { $0.key == key(from) }) {
            select(from)
        }
        arrivedFrom = nil
        if let last = switched, last.after == text, let current, key(current) == key(last.name) {
            switched = nil
            setWarmupMode(false)
            apply(last.before)
            afterSwitch(entry: todayIndex ?? 0, last.name)
            return
        }
        undoLastSet()
    }

    private func undoLastSet() {
        // Undo takes back a working set, so the tiles go back to working sets with it.
        setWarmupMode(false)
        guard let current, let removed = currentSets.last else { return }
        // The newest drop first, then the set it belongs to.
        if let drop = removed.drops.last, let entry = todayIndex {
            let index = currentSets.count - 1, place = removed.drops.count - 1
            applyRemoval(DossierCore.editDrop(text, entry: entry, current, index, at: place, nil, settings))
            dropTakenBack = (key(current), index, place, drop)
            touch(current)
            skipRest()
            Spoken.say("Drop undone.")
            return
        }
        let removedRPE = currentExercise?.rpe(currentSets.count - 1)
        applyRemoval(undoSet(text, current, settings, now))
        draftRPE = removedRPE
        touch(current)
        // Back to the set that was taken back, ready to fix and log again.
        draft = removed
        suggested = nil
        skipRest()
        if currentSets.isEmpty { lastSetAt = nil }
        Spoken.say("Set \(currentSets.count + 1) undone.")
    }

    /// Undo for Siri when `lastLogged` can't say which set it was: always a set or its last drop, never only a drop that isn't
    /// logged yet leaving the tiles. The set as it was, or nil when nothing was taken back.
    func takeBackLastSet() -> (name: String, set: SetInput)? {
        guard !warmupMode, logProblem == nil else { return nil }
        if !dropMode, let from = arrivedFrom, today.exercises.contains(where: { $0.key == key(from) }) { select(from) }
        endDrop()
        arrivedFrom = nil
        guard let current, cardioSpec(current) == nil, let set = currentSets.last else { return nil }
        let before = text
        undoLastSet()
        return text == before ? nil : (current, set)
    }

    // MARK: Undo on the Apple Watch

    /// A set as it was logged, for the watch's Undo.
    struct Logged: Codable {
        var id = UUID().uuidString
        let session: String
        let exercise: String
        let warmup: Bool
        /// The exercise's sets up to this one.
        let sets: [SetInput]
    }

    /// Kept like the rest, for the Watch's Undo and Siri's once iOS has closed the app.
    private var newestLogged: Logged? {
        didSet { if restRead, !isSample { Self.keep(newestLogged, Self.loggedKey) } }
    }

    private func noteLogged(_ name: String, warmup: Bool) {
        newestLogged = Logged(session: sessionID, exercise: name, warmup: warmup, sets: loggedSets(name, warmup: warmup))
    }

    private func loggedSets(_ name: String, warmup: Bool) -> [SetInput] {
        warmup ? todayWarmups(doc, settings, name, now) : today.exercises.first { $0.key == key(name) }?.sets ?? []
    }

    /// The set logged last, while it is still the last of its exercise as it was logged. Changed, moved or taken back on
    /// the phone, it is no longer the watch's to take back.
    var lastLogged: Logged? {
        guard let logged = newestLogged, sessionActive, logged.session == sessionID,
              loggedSets(logged.exercise, warmup: logged.warmup) == logged.sets else { return nil }
        return logged
    }

    /// Undo on the watch's rest screen: the set goes back on the tiles, ready to fix, and the rest stops. The screen may
    /// have moved on to another exercise with that set: it comes back too. Only the set that was on the watch's screen, so a
    /// tap that comes twice, or late, takes back nothing else.
    func undoFromWatch(_ id: String?) {
        guard let logged = lastLogged, logged.id == id, let set = logged.sets.last, logProblem == nil else { return }
        newestLogged = nil
        endDrop()
        if current.map(key) != key(logged.exercise) { select(logged.exercise) }
        arrivedFrom = nil
        // Edit workout closed with X puts the sets from outside back: not this one.
        arrivals.removeAll { $0.ticket.warmup == logged.warmup && key($0.ticket.exercise) == key(logged.exercise)
            && $0.number == logged.sets.count && $0.ticket.drop == (set.drops.isEmpty ? nil : set.drops.count) }
        guard logged.warmup else { return undoLastSet() }
        deleteWarmup(logged.sets.count - 1, of: logged.exercise)
        skipRest()
        setWarmupMode(false)
        setWarmupMode(true)
        draft = set
    }

    // MARK: Sets logged on the Apple Watch

    /// The watch sets already dealt with, so one sent again is never logged again.
    private(set) var watchLedger = WatchLedger()
    /// Logged, but the log's file could not be written yet: sent again, they only need saving.
    private var unsavedTaps: Set<String> = []
    /// The sets logged away from the app's own screen since it opened (the watch, the Lock Screen, Siri), for `revertLog`.
    private var arrivals: [(at: Date, ticket: WatchTicket, number: Int)] = []

    /// Logs the tiles with `log`, for `logRemotely`, and keeps that they came from there.
    func arriving(_ log: () -> Bool) -> Bool {
        let ticket = watchTicket, number = buildingNumber
        guard log() else { return false }
        if let ticket { arrivals = (arrivals + [(now, ticket, number)]).suffix(100) }
        return true
    }

    /// The workout and numbers a Log set tap on the watch is for, handed to the watch with the state.
    var watchTicket: WatchTicket? {
        guard let current, today.started, cardioSpec(current) == nil else { return nil }
        return WatchTicket(date: sessionDate, session: todayEntry(doc, now)?.session ?? 1, day: today.day,
                           effort: todayEffort, place: place, exercise: current, warmup: warmupMode,
                           replaces: warmupMode && warmupEditing != nil, set: draft,
                           rpe: prefs.rpeOn && !tilesAside ? draftRPE : nil, drop: dropNumber)
    }

    /// The number of the set (or warm-up) being built.
    private var buildingNumber: Int {
        warmupMode ? (warmupEditing ?? currentWarmups.count) + 1 : dropMode ? currentSets.count : currentSets.count + 1
    }

    /// The rest Log set would start now, in seconds.
    var restAfterSet: Double? {
        if warmupMode, warmupEditing != nil { return nil }
        let source: RestSource = warmupMode ? .warmup(current.map(key) ?? "", currentWarmups.count) : .working
        let round = current.map {
            supersetRound(supersetMembers(superset(of: $0), logging: dropMode ? nil : $0), after: $0, settings.aliases)
        } ?? []
        return source.duration(enabled: prefs.restTimer, working: longestRest(round)?.seconds ?? prefs.restSeconds,
                               warmup: warmupMode ? prefs.warmupSeconds : 0).map(Double.init)
    }

    enum WatchReceipt {
        /// The set is in the log file, from this tap or an earlier try of it.
        case saved
        /// Not written: the workout already had a set with this number.
        case skipped
        /// Can't be saved now (the iPhone has not been unlocked since it restarted, or the file could not be
        /// written). The watch keeps the set and sends it again.
        case later
    }

    /// A Log set tap from the watch, sent again until this answers `saved` or `skipped`. The set being built is logged
    /// as the phone's own button would. One that comes late goes into the workout it was done in: started again if iOS
    /// closed the app before anything was in the log, finished, or from another day.
    func receive(_ tap: WatchSet) -> WatchReceipt {
        guard !hasUnreadFiles else { return .later }
        // Known already. The log was saved before the id was, so there is nothing left to do.
        if watchLedger.has(tap.id) { return .saved }
        guard let data = tap.ticket, let ticket = try? JSONDecoder().decode(WatchTicket.self, from: data) else {
            StorageProblem.report("A set from your Watch wasn’t logged", "It couldn’t be read. Log it here instead.")
            remember(tap)
            return .skipped
        }
        var receipt = WatchReceipt.saved
        if !unsavedTaps.contains(tap.id) { reopen(for: ticket) }
        if !unsavedTaps.contains(tap.id), !logLive(tap, ticket) {
            let group = isUnderway(ticket) ? superset(of: ticket.exercise) : []
            switch logFromWatch(text, ticket, number: tap.number, superset: group, settings, now) {
            case let .logged(revised):
                applyLate(revised, tap, ticket)
                arrivals = (arrivals + [(now, ticket, tap.number)]).suffix(100)
            case .already:
                receipt = .skipped
                // A fresh tap sees at once, on the wrist, that the phone was further along.
                if now.timeIntervalSince(tap.at) > 30 {
                    let what = "\(ticket.drop != nil ? "The drop of set" : ticket.warmup ? "Warm-up" : "Set") \(tap.number) of \(ticket.exercise)"
                    StorageProblem.report("\(what) was already logged", "It came from your Watch too, and wasn’t added again.")
                }
            case .unusable:
                receipt = .skipped
                StorageProblem.report("A set of \(ticket.exercise) wasn’t logged", "It came from your Watch. Log it here instead.")
            }
        }
        saveTask?.cancel()
        guard saveNow() else {
            unsavedTaps.insert(tap.id)
            return .later
        }
        unsavedTaps.remove(tap.id)
        remember(tap)
        // The watch forgets the set once it has the answer, so its id is in the file before that.
        Disk.finish()
        return receipt
    }

    private func remember(_ tap: WatchSet) {
        watchLedger.add(tap.id)
        persist("watch-sets", watchLedger)
    }

    /// Starts the ticket's workout again when it was today's and is gone: nothing had been logged yet, so it was only
    /// in memory when iOS closed the app.
    private func reopen(for ticket: WatchTicket) {
        guard opening == nil, ticket.date == todayDate, let day = ticket.day,
              watchEntry(doc, ticket, now) == nil else { return }
        let last = todayEntry(doc, now)
        guard ticket.session == (last?.session ?? 0) + 1, last == nil || workoutFinished else { return }
        effort = ticket.effort
        if last == nil { start(day) } else { startSession(day) }
        guard today.started else { return }
        select(ticket.exercise)
        setWarmupMode(ticket.warmup)
    }

    /// The ticket's workout is the one Today shows.
    private func isUnderway(_ ticket: WatchTicket) -> Bool {
        guard let entry = todayEntry(doc, now) else { return false }
        return ticket.date == sessionDate && ticket.session == entry.session
    }

    /// Logs `tap` as Log set on the phone would, when it is for the set being built. False when it is for another one.
    private func logLive(_ tap: WatchSet, _ ticket: WatchTicket) -> Bool {
        guard sessionActive, isUnderway(ticket), let current, key(current) == key(ticket.exercise),
              ticket.warmup == warmupMode, ticket.replaces == (warmupMode && warmupEditing != nil), ticket.drop == dropNumber, tap.number == buildingNumber else { return false }
        // What was on the wrist is what was lifted.
        if tap.settled {
            if draft != ticket.set { draft = ticket.set }
            if draftRPE == nil, prefs.rpeOn, !dropMode { draftRPE = ticket.rpe }
        }
        guard logRemotely(advancing: true) else { return false }
        let late = now.timeIntervalSince(tap.at)
        if late > 3 { touch(current, at: tap.at) }
        // The rest began with the tap, whenever the phone got it.
        if let end = restEnds, late > 3 || tap.restEnd != nil {
            let real = tap.restEnd ?? end.addingTimeInterval(-max(0, late))
            if real <= now {
                skipRest()
            } else {
                restTotal = max(restTotal, real.timeIntervalSince(tap.at))
                restLength = restTotal
                restEnds = real
                restRemaining = Int(real.timeIntervalSince(now).rounded(.up))
            }
        }
        return true
    }

    /// Publishes a log with a late watch set in it. What is on screen stays, apart from the next set's numbers when
    /// the set was for the same exercise. No rest starts.
    private func applyLate(_ revised: String, _ tap: WatchSet, _ ticket: WatchTicket) {
        let underway = isUnderway(ticket)
        if let original = opening, original.newSession, !underway {
            // A workout just started, with nothing logged yet, stays that way: the set goes into the log under it too.
            guard case let .logged(under) = logFromWatch(original.text, ticket, number: tap.number, settings, now) else {
                return
            }
            opening = Opening(text: under, doc: parseDoc(under), selected: original.selected, current: original.current,
                              newSession: true)
            text = revised
            doc = parseDoc(revised)
            refreshAll()
            return
        }
        apply(revised, save: false, logged: underway)
        if today.started, current == nil { pickCurrent() }
        guard underway else { return }
        touch(ticket.exercise, at: tap.at)
        if let current, key(current) == key(ticket.exercise), !ticket.warmup { refill() }
    }

    /// Fixes set `index` of the exercise on screen (nil deletes it). The next set's prefill is worked out again.
    func editSet(at index: Int, to set: SetInput?) {
        guard let current else { return }
        applyRemoval(DossierCore.editSet(text, current, index, set, settings, now))
        touch(current)
        refill()
        if currentSets.isEmpty { lastSetAt = nil }
    }

    /// The name to log under: the spelling already in the log when the key matches (so "bench press" from the
    /// catalog and "Bench Press" in the log are one exercise), else the typed name cleaned up.
    func canonicalName(_ name: String) -> String {
        let k = key(name)
        let known = today.exercises.map(\.name) + next + allNames
        return properName(known.first(where: { key($0) == k }) ?? cleanExerciseName(name))
    }

    /// Renames an exercise everywhere in the log. Its settings, goal and apartment flag follow it; if the new name
    /// is another exercise, the two become one.
    func renameExercise(_ old: String, to new: String) {
        let name = cleanExerciseName(new)
        guard !name.isEmpty else { return }
        // Only the capitals change. `old` is the name as shown, which can already read right while the log does not.
        if normName(name) == normName(old) {
            // Without the aliases: exercises combined with this one keep their own names.
            var plain = settings
            plain.aliases = []
            let next = DossierCore.renameExercise(text, from: old, to: name, plain)
            if next != text { apply(next) }
            return
        }
        let oldKey = key(old)
        let newKey = key(name)
        if oldKey != newKey {
            var s = settings
            if let rule = s.exercises[oldKey] {
                if s.exercises[newKey] == nil { s.exercises[newKey] = rule } else if s.exercises[newKey]?.bar == nil { s.exercises[newKey]?.bar = rule.bar }
                s.exercises[oldKey] = nil
            }
            s.guests = s.guests?.map { guest in
                var guest = guest
                if key(guest.carried.name) == oldKey { guest.carried.name = name }
                return guest
            }
            if s != settings {
                settings = s
                persist("settings", s)
            }
            goals.move(from: oldKey, to: newKey)
            // It holds the old name.
            supersetUndo = nil
            if restExercise.map(key) == oldKey { restExercise = name }
            let session = today.started ? sessionID : nil
            setPrefs {
                if let session {
                    // A list the log doesn't write (a preset, a plan) still says the old name today.
                    if $0.swapDate != session { $0.swaps = [:]; $0.swapDate = session }
                    $0.swaps = $0.swaps.mapValues { key($0) == oldKey ? name : $0 }
                    if let other = $0.swaps[oldKey] { $0.swaps[newKey] = other } else { $0.swaps[oldKey] = name }
                }
                let oldUnit = $0.exerciseUnits.removeValue(forKey: oldKey)
                if $0.exerciseUnits[newKey] == nil { $0.exerciseUnits[newKey] = oldUnit }
                let oldRest = $0.exerciseRests.removeValue(forKey: oldKey)
                if $0.exerciseRests[newKey] == nil { $0.exerciseRests[newKey] = oldRest }
                if $0.selectedLift == oldKey { $0.selectedLift = newKey }
                $0.workoutOrder = $0.workoutOrder.map { $0 == oldKey ? newKey : $0 }
                $0.completedKeys = $0.completedKeys.map { $0 == oldKey ? newKey : $0 }
                $0.pinnedKeys = $0.pinnedKeys.map { $0 == oldKey ? newKey : $0 }
                $0.removedKeys = $0.removedKeys.map { $0 == oldKey ? newKey : $0 }
                $0.supersets = $0.supersets.map { $0.map { $0 == oldKey ? newKey : $0 } }
                $0.keptList = $0.keptList.map { key($0) == oldKey ? name : $0 }
                $0.added = $0.added.map { key($0) == oldKey ? name : $0 }
                $0.keptSupersets = $0.keptSupersets.map { $0.map { $0 == oldKey ? newKey : $0 } }
                if let time = $0.lastActivity.removeValue(forKey: oldKey) {
                    $0.lastActivity[newKey] = max(time, $0.lastActivity[newKey] ?? 0)
                }
                $0.organization.move(from: oldKey, to: newKey)
                if $0.hiddenExercises.contains(oldKey) { $0.hiddenExercises.removeAll { $0 == oldKey || $0 == newKey } }
            }
            // Coming plans too, or the old name is logged again from the plan.
            let aliases = settings.aliases
            updatePlans { plan in
                guard let i = plan.exercises.firstIndex(where: { exerciseKey($0.name, aliases) == oldKey }) else { return }
                let merged = plan.exercise(name, aliases) != nil
                func renamed(_ given: String) -> String { exerciseKey(given, aliases) == oldKey ? name : given }
                if let was = plan.assigned {
                    plan.assigned = merged ? Assigned(names: was.names.filter { renamed($0) == $0 }, open: was.open.filter { renamed($0) == $0 })
                        : Assigned(names: was.names.map(renamed), open: was.open.map(renamed))
                }
                if merged { plan.exercises.remove(at: i) } else { plan.exercises[i].name = name }
                plan.carried = plan.carried?.compactMap { carried in
                    let k = exerciseKey(carried.name, aliases)
                    // One of the two is the day's own.
                    if merged, k == oldKey || k == newKey { return nil }
                    var carried = carried
                    if k == oldKey { carried.name = name }
                    return carried
                }
            }
            stagedOrder = stagedOrder.map { $0 == oldKey ? newKey : $0 }
            stagedPins = stagedPins.map { $0 == oldKey ? newKey : $0 }
            cachedSteps = nil
            if prefs.isUnavailableSomewhere(oldKey) {
                setPrefs { $0.moveUnavailable(oldKey, to: newKey) }
            }
        }
        let onScreen = current.map { key($0) == oldKey } ?? false
        // Numbers changed for it and not logged yet.
        if let kept = editedDrafts.removeValue(forKey: oldKey), editedDrafts[newKey] == nil { editedDrafts[newKey] = kept }
        let tiles = tilesNow
        apply(DossierCore.renameExercise(text, from: old, to: name, settings))
        if onScreen {
            current = canonicalName(name)
            putBack(tiles)
            refreshCurrent()
        }
    }

    /// What stands on the tiles beside the working set. Another name for the exercise on screen takes it along: the warm-up or
    /// the drop that was on them became the next working set.
    private typealias Tiles = (warmup: Bool, editing: Int?, warmups: Int, draft: SetInput, working: SetInput?, rpe: Double?,
                               drop: DropHeld?)

    private var tilesNow: Tiles { (warmupMode, warmupEditing, currentWarmups.count, draft, workingDraft, draftRPE, dropHeld) }

    private func putBack(_ tiles: Tiles) {
        warmupMode = tiles.warmup
        // Combined with another one its warm-ups are counted anew.
        warmupEditing = currentWarmups.count == tiles.warmups ? tiles.editing : nil
        workingDraft = tiles.working
        draftRPE = tiles.rpe
        dropHeld = tiles.drop
        // Gone back to the working set while the log had no such exercise.
        if tilesAside { draft = tiles.draft }
    }

    /// The rename to undo, for `RenamedExercise.time`: on the page or card it was made on, and on the Workout page.
    @Published private(set) var renameUndo: RenamedExercise?

    private var renameState: RenamedExercise.State {
        .init(text: text, settings: settings, goals: goals.goals, celebrated: goals.celebrated, plans: plans.plans)
    }

    /// `renameExercise`, with Undo. `merged`: the new name is another exercise.
    func renameWithUndo(_ old: String, to new: String, merged: Bool) {
        guard logProblem == nil else { return }
        let before = renameState, prefs = prefs, shown = current
        let list = SessionList(prefs, stagedOrder: stagedOrder, stagedPins: stagedPins)
        renameExercise(old, to: new)
        let after = renameState
        guard after.text != before.text || after.settings != before.settings || after.plans != before.plans
            || self.prefs.added != prefs.added else { return }
        renameUndo = RenamedExercise(from: old, to: canonicalName(new), merged: merged, at: now, before: before, after: after,
                                     prefs: prefs, list: list, current: shown, finished: self.prefs.finished)
    }

    /// The one to offer now: anything else changed since ends it, and so does its time, also where no bar counted it.
    var shownRenameUndo: RenamedExercise? {
        guard let undo = renameUndo, now.timeIntervalSince(undo.at) < RenamedExercise.time, text == undo.after.text,
              settings == undo.after.settings, prefs.finished == undo.finished, plans.plans == undo.after.plans,
              goals.goals == undo.after.goals else { return nil }
        return undo
    }

    func clearRenameUndo(_ id: UUID) { if renameUndo?.id == id { renameUndo = nil } }

    /// Both names again, with the settings, goal, unit, rest and places each had, in the log, the plans and today's list.
    func undoRename() {
        guard let undo = shownRenameUndo else { return }
        let onScreen = current.map(key) == key(undo.to)
        renameUndo = nil
        supersetUndo = nil
        settings = undo.before.settings
        persist("settings", settings)
        applyRemoval(undo.before.text)
        goals.putBack(undo.before.goals, celebrated: undo.before.celebrated)
        do { try plans.replace(undo.before.plans) } catch { StorageProblem.saveFailed("plans", error) }
        let session = sessionID
        let added = addedAgain(undo.prefs.addedDate == session ? undo.prefs.added : [], without: undo.to)
        setPrefs {
            undo.list.restore(&$0)
            let old = undo.prefs
            if $0.addedDate == session { $0.added = added }
            $0.exerciseUnits = old.exerciseUnits
            $0.exerciseRests = old.exerciseRests
            $0.selectedLift = old.selectedLift
            $0.keptList = old.keptList
            $0.keptSupersets = old.keptSupersets
            $0.organization = old.organization
            $0.hiddenExercises = old.hiddenExercises
            $0.apartmentUnavailable = old.apartmentUnavailable
            $0.homeUnavailable = old.homeUnavailable
            $0.placeUnavailable = old.placeUnavailable
        }
        stagedOrder = undo.list.stagedOrder
        stagedPins = undo.list.stagedPins
        cachedSteps = nil
        refreshAll()
        // Unless another exercise was picked since.
        if onScreen, let shown = undo.current, [undo.from, undo.to].contains(where: { key($0) == key(shown) }) {
            if restExercise.map(key) == key(undo.to) { restExercise = shown }
            let tiles = tilesNow
            current = shown
            putBack(tiles)
        }
        refreshCurrent()
        objectWillChange.send()
    }

    func goNext() { pageWorkout(forward: true) }

    /// The exercises of this session, in a fixed order. A swipe only changes which one is on screen.
    var workoutSteps: [WorkoutStep] {
        if let cachedSteps { return cachedSteps }
        let steps = listedSteps(current: current)
        let byKey = Dictionary(uniqueKeysWithValues: steps.map { (key($0.name), $0) })
        let ordered = sessionOrder(steps).keys.compactMap { byKey[$0] }
        let joined = adjoinSupersets(ordered)
        cachedSteps = joined.steps
        cachedSupersets = joined.groups
        return joined.steps
    }

    /// What is on this session's list, before the order it was given.
    private func listedSteps(current: String?) -> [WorkoutStep] {
        // Bouts participate in navigation without counting as strength sets.
        let removed = Set(removedToday)
        let logged = visibleLifts.map { WorkoutStep(name: $0.name, sets: $0.sets.count) }
            + todayCardio.map { WorkoutStep(name: $0.name, sets: 0) }
            // One that couldn't be done stays, also when it was only added today. Not once it was switched for another.
            + (currentEntry.map(notDone(on:)) ?? []).filter { !removed.contains(key($0.name)) }
                .map { WorkoutStep(name: $0.name, sets: 0) }
        let template = todayPlan?.exercises.map(\.name) ?? todayList
        // Only the day's own exercises (plan or last session), what was added or logged today, and the one on screen.
        // Adding the suggestions (next) pulled in exercises from other days and made the list shift as you swiped.
        let swaps = swapsToday
        let over = Set(doneOtherwise(template, current: current))
        let listed = template.map { swaps[key($0)] ?? $0 }.filter { !over.contains(key($0)) } + addedToday
        return fixedWorkoutOrder(template: listed.filter { !removed.contains(key($0)) }, logged: logged,
                                 upcoming: [], current: current, aliases: settings.aliases)
    }

    /// Of `template`, the day's own list, what was done in another way today (`doneInAnotherWay`), by key: calf raises
    /// logged, the machine calf raises on the list don't come next any more. They are back once those sets are taken
    /// back. One picked for today by hand stays (added, switched to), and so does one with anything logged or marked, the
    /// one on screen and a superset's.
    private func doneOtherwise(_ template: [String], current: String?) -> [String] {
        guard today.started else { return [] }
        let swaps = swapsToday
        let own = Set(template.map { key(swaps[key($0)] ?? $0) })
        let others = today.exercises.filter { !$0.sets.isEmpty && !own.contains($0.key) }.map(\.name)
        guard !others.isEmpty else { return [] }
        var stays = Set(addedToday.map(key)).union(swaps.keys).union(swaps.values.map(key)).union(removedToday)
            .union(visibleLifts.map(\.key)).union(notDoneToday.keys).union(supersetKeys.joined())
        if let current { stays.insert(key(current)) }
        return doneInAnotherWay(template.filter { !stays.contains(key($0)) }, by: others, doc, settings, dayKey: todayKey, now)
            .map(key)
    }

    /// `keys`, today's order, with what was done in another way where it stood, so Undo puts it back there.
    private func withDoneOtherwise(_ keys: [String]) -> [String] {
        let template = todayPlan?.exercises.map(\.name) ?? todayList
        let over = doneOtherwise(template, current: current)
        guard !over.isEmpty else { return keys }
        let saved = hasSessionOrder ? prefs.workoutOrder.map(key) : [], swaps = swapsToday
        let own = template.map { key(swaps[key($0)] ?? $0) }
        var out = keys
        for name in over where !out.contains(name) {
            let stood = saved.contains(name) ? saved : own
            let before = stood.prefix { $0 != name }.last { out.contains($0) }
            out.insert(name, at: before.flatMap { out.firstIndex(of: $0) }.map { $0 + 1 } ?? 0)
        }
        return out
    }

    private var todayKey: String? { today.day.flatMap { normalizeDay($0).key } }

    /// The lifts on today's list with no set logged. Not one brought along from another workout: it goes back there.
    var skippedLifts: [String] {
        let swaps = swapsToday, plan = todayPlan
        let listed = Set((plan?.exercises.map(\.name) ?? todayList).map { key(swaps[key($0)] ?? $0) })
        return workoutSteps.filter {
            $0.sets == 0 && cardioSpec($0.name) == nil && listed.contains(key($0.name))
                && plan?.carried($0.name, settings.aliases) == nil
        }.map(\.name)
    }

    func targetCount(_ name: String) -> Int {
        plannedSets(name)?.count ?? targetSets(doc, settings, name, now, effort: todayEffort, place: place)
    }

    /// `starting`: the ones just begun, to move up after the last one done (`SessionOrder`).
    private func sessionOrder(_ steps: [WorkoutStep], starting: [String] = []) -> SessionOrder {
        let same = hasSessionOrder
        let done = steps.filter { $0.sets > 0 && $0.sets >= targetCount($0.name) }
        // Dragged exercises with anything logged (a set, a warm-up, a bout) are set in stone.
        let pinned = starting.isEmpty ? [] : Set((same ? prefs.pinnedKeys : stagedPins).map(key))
        let begun = starting.isEmpty ? [] : begunToday
        return SessionOrder(saved: same ? prefs.workoutOrder.map(key) : stagedOrder,
                            available: steps.map { key($0.name) },
                            previous: same ? prefs.completedKeys.map(key) : [],
                            done: Set((done.map(\.name) + todayCardio.map(\.name)).map(key)),
                            starting: starting, begun: begun, fixed: pinned.intersection(begun), dragged: pinned,
                            groups: starting.isEmpty ? [] : supersets.map { $0.map(key) })
    }

    /// The exercises with anything logged today: a set, a warm-up, a bout.
    private var begunToday: Set<String> {
        guard let entry = currentEntry else { return [] }
        return Set((today.exercises.filter { !$0.sets.isEmpty }.map(\.name) + cardio(on: entry).map(\.name)
            + doc.entries[entry].lines.filter(isWarmupLine).compactMap(\.name)).map(key))
    }

    /// The log changed: an exercise begun since then moves up to the last one done, unless the order is the user's own.
    /// Its first set taken back, it goes back down to where it stood.
    private func orderStarted(since before: Set<String>) {
        let steps = workoutSteps, now = begunToday
        let new = now.subtracting(before), gone = before.subtracting(now)
        if let last = startMoves.last, last.session == sessionID, new.isEmpty, gone.contains(last.key), prefs.workoutOrder == last.after {
            startMoves.removeLast()
            var order = sessionOrder(steps)
            order.keys = last.before
            return saveOrder(order)
        }
        // One renamed or switched is not new. Nor is a whole workout that came back with its order: opened, undeleted.
        guard prefs.automaticOrder, !new.isEmpty, gone.isEmpty, !(before.isEmpty && new.count > 1 && hasSessionOrder) else {
            return saveOrder(sessionOrder(steps))
        }
        let stood = sessionOrder(steps).keys
        let order = sessionOrder(steps, starting: steps.map { key($0.name) }.filter(new.contains))
        saveOrder(order)
        if order.keys != stood, new.count == 1, let started = new.first {
            startMoves.append((sessionID, started, withDoneOtherwise(stood), prefs.workoutOrder))
        }
    }

    /// When the session underway started (Start tapped). Nil for one started before this was saved.
    var sessionStartedAt: Date? {
        guard sessionActive else { return nil }
        if opening?.newSession == true { return stagedStart }
        guard prefs.sessionStartDate == sessionID, let t = prefs.sessionStart else { return nil }
        return Date(timeIntervalSince1970: t)
    }

    /// When `name` was last logged or changed in this session.
    func lastActivity(_ name: String) -> Date? {
        guard today.started, prefs.activityDate == sessionID, let t = prefs.lastActivity[key(name)] else { return nil }
        return Date(timeIntervalSince1970: t)
    }

    private func touch(_ name: String, at time: Date? = nil) {
        guard today.started else { return }
        let date = sessionID
        let k = key(name)
        let t = (time ?? now).timeIntervalSince1970
        setPrefs {
            if $0.activityDate != date { $0.lastActivity = [:]; $0.activityDate = date }
            $0.lastActivity[k] = t
        }
    }

    func moveStep(_ name: String, to destination: Int) {
        var order = sessionOrder(workoutSteps)
        guard let from = order.keys.firstIndex(of: key(name)), order.keys.indices.contains(destination),
              from != destination else { return }
        order.keys.insert(order.keys.remove(at: from), at: destination)
        let k = key(name)
        if opening?.newSession == true {
            stagedOrder = order.keys
            if !stagedPins.contains(k) { stagedPins.append(k) }
            cachedSteps = nil
            objectWillChange.send()
        } else {
            let keep = hasSessionOrder
            if !keep || !prefs.pinnedKeys.contains(k) {
                setPrefs { prefs in prefs.pinnedKeys = (keep ? prefs.pinnedKeys : []) + [k] }
            }
            saveOrder(order)
            touch(name)
        }
    }

    private func saveOrder(_ order: SessionOrder) {
        let date = sessionID
        let selected = current.map(key) ?? (hasSessionOrder ? prefs.selectedLift : nil)
        let keys = withDoneOtherwise(order.keys)
        guard prefs.selectedLift != selected || prefs.workoutOrder != keys || prefs.completedKeys != order.completed ||
              prefs.workoutOrderDate != date else { return }
        cachedSteps = nil
        setPrefs {
            $0.selectedLift = selected
            $0.workoutOrder = keys
            $0.workoutOrderDate = date
            $0.completedKeys = order.completed
        }
    }

    /// Where `current` sits in `workoutSteps`.
    var workoutIndex: Int? {
        guard let current else { return nil }
        let k = key(current)
        return workoutSteps.firstIndex { key($0.name) == k }
    }

    struct LoggedStep: Identifiable {
        let id: String
        let lift: TodayExercise?
        let bouts: [CardioEntry]
    }

    /// The two recaps interleave cardio and strength in the same order as the logger.
    var loggedSteps: [LoggedStep] {
        let lifts = Dictionary(uniqueKeysWithValues: visibleLifts.map { ($0.key, $0) })
        let bouts = Dictionary(grouping: todayCardio) { key($0.name) }
        return workoutSteps.compactMap { step in
            let id = key(step.name)
            guard lifts[id] != nil || bouts[id] != nil else { return nil }
            return LoggedStep(id: id, lift: lifts[id], bouts: bouts[id] ?? [])
        }
    }

    var orderedToday: [TodayExercise] { loggedSteps.compactMap(\.lift) }

    /// The exercise a forward swipe or Next would land on.
    var workoutNextName: String? { workoutName(forward: true) }

    /// The one a swipe either way would land on. Nil at the end of the list.
    func workoutName(forward: Bool) -> String? {
        let steps = workoutSteps
        guard let index = workoutIndex, steps.count > 1 else { return nil }
        let missed = notDoneToday
        let result = swipeWorkout(steps, from: index, forward: forward) { missed[key($0.name)] != nil }
        let name = result.order[result.index].name
        return key(name) == key(current ?? "") ? nil : name
    }

    /// Move to the next or previous exercise. The list does not change.
    func pageWorkout(forward: Bool) {
        let steps = workoutSteps
        guard let index = workoutIndex, steps.count > 1 else { return }
        let missed = notDoneToday
        let result = swipeWorkout(steps, from: index, forward: forward) { missed[key($0.name)] != nil }
        select(result.order[result.index].name)
    }

    func rename(_ day: String) {
        keepList()
        let name = typedDay(day, renaming: today.day)
        changeHeader(setDay(text, name.isEmpty ? "Workout" : name, now))
    }

    /// Before today's workout changes its name: remembers its list, for a name that has none of its own.
    private func keepList() {
        let names = workoutSteps.map(\.name)
        let groups = supersets.map { $0.map(key) }
        let session = sessionID
        setPrefs {
            $0.keptList = names
            $0.keptSupersets = groups
            $0.keptDate = session
        }
    }

    // MARK: Another workout in place of today's

    /// The workouts today's can be switched to. A class is logged after it happens, on a card of its own.
    var switchNames: [String] { workoutNames.filter { classActivity($0) == nil || hasPlannedExercises($0) } }

    /// Makes the workout under way `name`, with that workout's own exercises, in the way History picks one for a day: a
    /// plan made for its next time comes along. Everything logged stays in today's workout, in its order, before what the
    /// other one brings. What was added, deleted or switched by hand belonged to the workout before. Nil: nothing to switch.
    func switchWorkout(to name: String) -> SwitchedWorkout? {
        guard logProblem == nil, sessionActive, let entry = todayIndex, let newKey = normalizeDay(name).key,
              newKey != todayKey else { return nil }
        rememberDraft()
        let before = text, kept = keptWorkout, session = sessionID
        let on = current, tiles = tilesAside ? tilesNow : nil
        // Those with a set, a warm-up or a bout, as they stand in the list. One marked "couldn't do it" is in the log too.
        let bouts = Set(todayCardio.map { key($0.name) })
        let logged = workoutSteps.filter { hasLogged($0.name) || bouts.contains(key($0.name)) }.map { key($0.name) }
        let missed = notDoneToday
        let removed = removedToday.filter { missed[$0] != nil }
        // Never done: the log has no list for it, so the one Today would show goes with it (see `start`).
        let new = lastSessionSummary(doc, settings, dayKey: newKey, now) == nil && starterNames(name) == nil
        let shown = new ? predictedItems(name).map(\.name) : []
        planForSwitch(to: name, entry: entry)
        supersetUndo = nil
        setPrefs {
            ($0.keptList, $0.keptSupersets, $0.keptDate) = (shown, [], session)
            ($0.added, $0.addedDate) = ([], session)
            ($0.swaps, $0.swapDate) = ([:], session)
            ($0.removedKeys, $0.removedDate) = (removed, session)
            // The log has the supersets of what was done; the others are the new workout's.
            ($0.supersets, $0.supersetDate) = ([], "")
        }
        if opening?.newSession == true {
            (stagedOrder, stagedPins) = ([], [])
        } else {
            setPrefs {
                ($0.workoutOrder, $0.workoutOrderDate) = (logged, session)
                $0.pinnedKeys = $0.pinnedKeys.filter { logged.contains(key($0)) }
            }
        }
        cachedSteps = nil
        // Off the screen first: the list keeps what is on it.
        current = nil
        changeHeader(setDay(text, name, now))
        cachedSteps = nil
        writeSupersets()
        let listed = Set((todayPlan?.exercises.map(\.name) ?? todayList).map(key))
        if let on, listed.contains(key(on)), logged.contains(key(on)), !isDone(on), !bouts.contains(key(on)) {
            // Half done, and part of the new one too.
            select(on)
            if let tiles { putBack(tiles) }
        } else if isCardioDay(name), listed.isEmpty {
            select(todayCardio.last?.name ?? cardioCatalog[0])
        } else if let first = workoutSteps.first(where: { step in
            let k = key(step.name)
            return listed.contains(k) && !logged.contains(k) && notDoneToday[k] == nil
        }) {
            select(first.name)
        } else if let on, logged.contains(key(on)) {
            select(on)
        } else {
            pickCurrent()
        }
        objectWillChange.send()
        return SwitchedWorkout(to: name, before: before, after: text, kept: kept, keptAfter: keptWorkout)
    }

    /// Undo still puts `switched` back exactly: the log, the list and the plans are as the switch left them.
    func canUndoSwitch(_ switched: SwitchedWorkout) -> Bool {
        let now = keptWorkout, then = switched.keptAfter
        return text == switched.after && now.added == then.added && now.list.removed == then.list.removed
            && now.list.swaps == then.list.swaps && now.plans == then.plans && now.start == then.start
            && now.finished == then.finished
    }

    func undoSwitch(_ switched: SwitchedWorkout) {
        guard canUndoSwitch(switched) else { return }
        let kept = switched.kept, session = sessionID
        supersetUndo = nil
        current = nil
        changeHeader(switched.before)
        if plans.plans != kept.plans {
            do { try plans.replace(kept.plans) } catch { StorageProblem.saveFailed("plans", error) }
            startEffort()
        }
        setPrefs {
            kept.list.restore(&$0)
            ($0.added, $0.addedDate) = (kept.added, session)
            ($0.keptList, $0.keptSupersets, $0.keptDate) = (kept.keptList, kept.keptSupersets, kept.keptDate)
        }
        (stagedOrder, stagedPins) = (kept.list.stagedOrder, kept.list.stagedPins)
        todaySelection(kept.selected)
        cachedSteps = nil
        refreshAll()
        if let on = kept.current { select(on) } else { pickCurrent() }
        objectWillChange.send()
    }

    private var keptWorkout: SwitchedWorkout.Kept {
        .init(list: SessionList(prefs, stagedOrder: stagedOrder, stagedPins: stagedPins), added: addedToday,
              keptList: prefs.keptList, keptSupersets: prefs.keptSupersets, keptDate: prefs.keptDate, plans: plans.plans,
              current: current, selected: (opening ?? undoOrigin?.original)?.selected, start: sessionStartedAt,
              finished: prefs.finished)
    }

    /// Picks `name` for today as it would have been picked before Start. Left with nothing logged, Today has it then.
    private func planForSwitch(to name: String, entry: Int) {
        // Yesterday's until 4 am, or a second workout: the day's plan was for another.
        guard sessionDate == todayDate, todayEntry(doc, now)?.session == 1 else { return }
        let without = opening?.newSession == true ? opening!.doc : parseDoc(DossierCore.deleteWorkout(text, entry: entry))
        let effort = plans.plan(on: todayDate)?.effort
        let next = pickingWorkout(name, on: todayDate, plans.plans, schedule, without, settings, now, split: rotationDays)
        do { try plans.replace(next) } catch { StorageProblem.saveFailed("plans", error) }
        if plans.plan(on: todayDate)?.effort != effort { startEffort() }
        pickLead = nil
        todaySelection(nil)
    }

    /// The name Today goes back to when this workout is left with nothing logged.
    private func todaySelection(_ key: String?) {
        func picking(_ old: Opening) -> Opening {
            Opening(text: old.text, doc: old.doc, selected: key, current: old.current, newSession: old.newSession)
        }
        if let old = opening { opening = picking(old) }
        if let old = undoOrigin?.original { undoOrigin?.original = picking(old) }
    }

    /// What this session lists without a plan.
    var todayList: [String] {
        workoutList(doc, settings, day: today.day, now, place: place, unavailable: unavailable,
                    starter: starterNames(today.day, during: true), kept: keptToday)
    }

    /// Offered under the list with one tap: done on this day lately, but not part of it (`dayExtras`). Not what is
    /// already listed, nor for a muscle that has had enough by then (`leavingOutEnough`), or was taken off today.
    var listExtras: [String] {
        guard today.started else { return [] }
        let hidden = Set(workoutSteps.map { key($0.name) } + removedToday)
        let offered = cachedExtras ?? dayExtras(doc, settings, day: today.day, now, place: place, unavailable: unavailable)
        cachedExtras = offered
        return withoutEnough(offered.filter { !hidden.contains(key($0)) }).map(properName)
    }

    /// What comes next: `next` without what today's list has enough of. Whatever suggests from `next` takes this.
    var upcoming: [String] { withoutEnough(next) }

    /// The same for the picker of another workout, called `day` with `names` in it.
    func upcoming(for day: String?, with names: [String]) -> [String] {
        let there = Set(names.map(key))
        return leavingOutEnough(next.filter { !there.contains(key($0)) }, listed: names, doc, settings,
                                dayKey: day.flatMap { normalizeDay($0).key }, now)
    }

    /// `upNextPlan` for the card beside the workout.
    var upcomingPlan: [PlanItem] {
        let offered = Set(upcoming)
        return upNextPlan.filter { offered.contains($0.name) }
    }

    /// One that couldn't be done today rules nothing out: another way of doing it is what helps then.
    private func withoutEnough(_ names: [String]) -> [String] {
        guard !names.isEmpty else { return names }
        let missed = Set((currentEntry.map(notDone(on:)) ?? []).map { key($0.name) })
        let listed = workoutSteps.map(\.name).filter { !missed.contains(key($0)) }
        if let known = knownEnough[names], known.listed == listed { return known.left }
        if knownEnough.count > 8 { knownEnough.removeAll() }
        let left = leavingOutEnough(names, listed: listed, doc, settings, dayKey: todayKey, now)
        knownEnough[names] = (listed, left)
        return left
    }

    /// The list this session had before it was renamed, or that Today showed for a workout never done before.
    var keptToday: [String] { today.started && prefs.keptDate == sessionID ? prefs.keptList : [] }

    private func changeHeader(_ new: String) {
        guard opening?.newSession == true else { apply(new); return }
        guard text != new else { return }
        text = new
        doc = parseDoc(new)
        refreshAll()
    }

    /// Whether `finish` completes a workout: not one only looked at, or with nothing left in it.
    var finishCompletes: Bool { opening == nil && today.started && !(nothingLeft && logProblem == nil && todayIndex != nil) }

    /// `end`: when the workout ended, for one finished long after its last set (`forgottenFinish`).
    func finish(at end: Date? = nil) -> Bool { beforeFour { finishNow(at: end) } }

    private func finishNow(at end: Date?) -> Bool {
        if opening != nil {
            leaveWorkout()
            return false
        }
        // Its workout is gone already. Between midnight and 4 am, yesterday's finished one was under way again, and Start
        // did nothing.
        guard today.started else { return false }
        // All of it taken back: nothing was completed, so no summary either.
        if endIfNothingLeft() { return false }
        endDrop()
        // Read before Finish ends the session (the start time belongs to the session underway).
        let finished = finishedWorkout(at: end)
        finishedTimes = finished.map { ($0.start, $0.end) }
        undoOrigin = nil
        skipRest()
        finishedLate = sessionDate == todayDate ? nil : now
        setPrefs { $0.finished = today.date }
        // Nothing but walks from the Watch: Health has them already.
        let fromHealth = today.exercises.isEmpty && !todayCardio.isEmpty && todayCardio.allSatisfy { $0.healthID != nil }
        if let finished, !fromHealth { onFinished?(finished) }
        // The Workout tab goes away; Today shows the completed day under the summary.
        route.tab = .today
        return true
    }

    /// The last set's time, when more than an hour has passed since: Finish was probably forgotten, and Today offers to
    /// finish the workout there. Nil once "Keep going" was tapped, until another set is logged.
    var forgottenFinish: Date? {
        guard !isSample, opening == nil, sessionActive, let last = lastSetTime,
              now.timeIntervalSince(last) > 60 * 60, last != keptGoing else { return nil }
        return last
    }
    private var keptGoing: Date?

    /// Hours after the last set: Today first, where the workout can be finished at that set.
    func showForgotten() {
        if forgottenFinish != nil, route.tab == .workout { atHome = true }
    }

    /// The workout goes on after all.
    func keepGoing() {
        keptGoing = lastSetTime
        objectWillChange.send()
        atHome = false
    }

    /// When anything was last logged or changed in this session.
    private var lastSetTime: Date? {
        guard today.started, prefs.activityDate == sessionID, let last = prefs.lastActivity.values.max() else { return nil }
        return Date(timeIntervalSince1970: last)
    }

    /// `resume` comes back to the exercise that was on screen (the first case of `pickCurrent`).
    var resumesHere: Bool { hasSessionOrder && prefs.selectedLift != nil && prefs.selectedLift == current.map(key) }

    func resume() {
        guard workoutFinished else { return }
        enter(text, newSession: false)
    }

    // Per-exercise display units. Persist every set in the log's original unit for trends and records.
    func unit(_ name: String) -> String {
        exerciseUnit(name, aliases: settings.aliases, overrides: prefs.exerciseUnits,
                     powerlifter: prefs.powerlifter, general: prefs.units)
    }
    func scale(for name: String) -> WeightScale { WeightScale(from: prefs.logUnit, to: unit(name)) }
    /// Progress shows every weight in the unit picked on its lb/kg switch, or each exercise's own until one is picked.
    func progressUnit(_ name: String) -> String { prefs.progressUnit ?? unit(name) }
    func progressScale(for name: String) -> WeightScale { WeightScale(from: prefs.logUnit, to: progressUnit(name)) }
    /// The side the Progress list's switch shows lit: the picked unit, else the app's weight unit.
    var progressListUnit: String { prefs.progressUnit ?? prefs.units }
    func setProgressUnit(_ unit: String) {
        guard ["lb", "kg"].contains(unit), unit != prefs.progressUnit else { return }
        setPrefs { $0.progressUnit = unit }
    }
    var liftUnit: String { current.map(unit) ?? prefs.units }
    func toggleLiftUnit() {
        guard let current else { return }
        let id = key(current)
        let new = liftUnit == "lb" ? "kg" : "lb"
        setPrefs { $0.exerciseUnits[id] = new }
    }

    var scale: WeightScale { WeightScale(from: prefs.logUnit, to: prefs.units) }
    private var liftScale: WeightScale { WeightScale(from: prefs.logUnit, to: liftUnit) }
    func displayWeight(_ weight: Weight?) -> Weight? { liftScale.weight(weight) }
    func logWeight(_ weight: Weight?) -> Weight? { liftScale.input(weight) }
    func displaySet(_ set: SetInput) -> SetInput { liftScale.set(set) }

    /// The best set at the weight on the tiles when that is not the weight of `before`, last time's same set. Nil at that
    /// weight, and for a weight never lifted.
    func bestHere(than before: SetInput) -> SetInput? {
        guard let current, !tilesAside, let weight = draft.weight?.value else { return nil }
        if before.pair == draft.pair, let then = before.weight?.value, abs(then - weight) < 0.01 { return nil }
        return bestReps(doc, settings, current, at: draft, place: place)
    }

    /// What each of today's sets of `name` gained on the same set last time, in the unit it is shown in.
    func gains(_ name: String, _ sets: [SetInput]) -> [SetGain?] {
        let isCurrent = current.map { key($0) == key(name) } ?? false
        let before = isCurrent ? last : lastTime(doc, settings, name, now, place: place)
        guard let before else { return [] }
        let scale = scale(for: name)
        return setGains(sets.map(scale.set), over: before.sets.map(scale.set), assisted: isAssisted(key(name)),
                        bodyweight: isCurrent ? bodyweightOK : bodyweightPossible(doc, settings, name), units: unit(name))
    }

    private var liftStep: Double { liftUnit == "kg" ? 2.5 : 5 }

    // Weight and reps buttons.

    /// Up to the next multiple of the step: 122 goes to 125, 125 to 130.
    func weightUp() {
        switch displayWeight(draft.weight) {
        case nil where showsBand: draft.weight = Band(color: nil, thickness: .medium).map(Weight.band)
        case let .band(band)?: draft.weight = .band(band.stepped(1))
        case nil: draft.weight = logWeight(.number(liftStep))
        case let .number(w): draft.weight = logWeight(.number(stepped(w, up: true)))
        case .max: break
        }
    }

    /// Hold-and-drag on the weight tile: the weight on screen as a number in the lift's unit (0 for bodyweight),
    /// or nil when it can't be dragged (Max, no band yet). For a band, the place of its thickness.
    var dragWeightStart: Double? {
        switch displayWeight(draft.weight) {
        case nil where showsBand: return nil
        case let .band(band)?: return band.thickness.flatMap { BandThickness.allCases.firstIndex(of: $0) }.map(Double.init)
        case nil: return 0
        case let .number(w): return w
        case .max: return nil
        }
    }

    /// The weight `steps` increments from `start` (display units), within bounds: bodyweight at the bottom for
    /// exercises that allow it, one step otherwise. Computed from the start every time, so no rounding builds up.
    func dragWeight(from start: Double, steps: Int) {
        if let band = draftBand {
            let all = BandThickness.allCases
            let thickness = all[min(all.count - 1, max(0, Int(start) + steps))]
            if thickness != band.thickness { draft.weight = Band(color: band.color, thickness: thickness).map(Weight.band) }
            return
        }
        let lower = bodyweightOK ? 0 : liftStep
        let value = dragAdjustedValue(start: start, steps: steps, increment: liftStep, lower: lower, upper: 2000)
        let next: Weight? = value <= 0 ? nil : logWeight(.number(snap(value)))
        if next != draft.weight { draft.weight = next }
    }

    /// Hold-and-drag on the reps tile: half a rep per step (8, 8.5, 9), 1 to `mostReps`. The +/- buttons stay whole
    /// reps. A time goes by the same steps as its buttons, from the time `measure` it had when the hold began.
    func dragReps(from start: Double, measure: SetMeasure? = nil, steps: Int) {
        if let measure {
            let next = measure.stepped(by: steps)
            if next != draft.measure { draft.measure = next }
            return
        }
        let next = dragAdjustedValue(start: start, steps: steps, increment: 0.5, lower: 1, upper: mostReps)
        if draft.failure { draft.failure = false }
        if next != draft.count { draft.count = next }
    }

    /// Down to the previous multiple of the step: 122 goes to 120, 120 to 115. Below one step it becomes
    /// bodyweight only for an exercise that can be done without weight; otherwise it stays at one step.
    func weightDown() {
        switch displayWeight(draft.weight) {
        case nil: break
        case let .band(band)?: draft.weight = .band(band.stepped(-1))
        case let .number(w):
            let next = stepped(w, up: false)
            if next > 0 { draft.weight = logWeight(.number(next)) }
            else { draft.weight = bodyweightOK ? nil : logWeight(.number(liftStep)) }
        case .max: draft.weight = .number(heaviest(doc, settings, current ?? "") ?? 100)
        }
    }

    private func stepped(_ w: Double, up: Bool) -> Double {
        steppedValue(w, up: up, step: liftStep, converted: liftUnit != prefs.logUnit)
    }

    /// The exercise on screen can be done without weight ("Pull ups", "Dips"), so Bodyweight is offered.
    @Published private(set) var bodyweightOK = true

    /// No weight set on an exercise that needs one: Log set asks for the weight first.
    var needsWeight: Bool { current != nil && draft.weight == nil && !bodyweightOK }

    /// From "to failure", + and - go back to a count, starting at the reps the set had before.
    func repsUp() {
        if let measure = draft.measure { draft.measure = measure.stepped(up: true); return }
        if draft.failure { draft.failure = false; draft.reps = max(draft.reps, 1); return }
        // From a half rep (8.5), up to the next whole rep (9).
        draft.count = min(draft.count.rounded(.down) + 1, mostReps)
    }
    func repsDown() {
        if let measure = draft.measure { draft.measure = measure.stepped(up: false); return }
        if draft.failure { draft.failure = false; draft.reps = max(draft.reps, 1); return }
        // From a half rep (8.5), down to the whole rep below it (8).
        draft.count = max(draft.count.rounded(.up) - 1, 1)
    }
    /// The set taken to failure without a count ("95-failure" in the log), or back to a count.
    func toggleFailure() {
        draft.failure.toggle()
        if !draft.failure { draft.reps = max(draft.reps, 1) }
    }
    func togglePair() {
        draft.pair.toggle()
        if let current { updateSettings(settingEach(settings, current, draft.pair)) }
    }

    // MARK: Settings and the log

    func updateSettings(_ new: Settings) {
        settings = new
        persist("settings", new)
        refreshAll()
    }

    /// "Reps to move up": the top of the range of every exercise without its own.
    func setTopReps(_ reps: Int) { setProgression(settingTopReps(settings, reps)) }

    /// "Weight to add", in the log's unit.
    func setWeightToAdd(_ weight: Double) { setProgression(setGlobal(settings, .increment, weight, units: prefs.logUnit)) }

    /// The suggestions follow at once: the coming plans' sets as suggested, and the numbers on the tiles unless they
    /// were changed by hand.
    private func setProgression(_ new: Settings) {
        guard new != settings else { return }
        let old = settings
        let shown = tilesAside ? workingDraft : draft, asFilled = filled != nil && sameNumbers(shown, filled)
        settings = new
        persist("settings", new)
        refreshPlans(from: doc, settings: old)
        refreshAll()
        if sessionActive, let current, cardioSpec(current) == nil, asFilled { refill() }
    }

    /// The rep range of an exercise, and the sets still to come that go with it. Whatever the new range leaves outside
    /// gets the reps and weight that fit it (`fittingRange`): the numbers on the tiles, today's plan and the coming
    /// ones. Logged sets stay. So do numbers typed or changed by hand that are still inside the range, and any typed
    /// into the plan of another day.
    ///
    /// Taps one after the other count from the numbers before the first of them, so going back to the range it began
    /// with puts everything back. `kept`: the day whose plan was just saved as it should be. `stepping`: one step of
    /// − and +, held or dragged, with more on the way.
    func setRepRange(_ name: String, _ range: ClosedRange<Int>, keeping kept: DayDate? = nil, stepping: Bool = false) {
        guard range != repRange(name) else { return }
        steppingRange = stepping
        defer { steppingRange = false }
        let k = key(name)
        let onScreen = current.map(key) == k && cardioSpec(name) == nil && filled != nil
        let done = today.exercises.first { $0.key == k }?.sets.count ?? 0
        let shown = onScreen ? (tilesAside ? workingDraft ?? draft : draft) : editedDrafts[k]?.draft
        var start = RangeRun(key: k, day: todayDate, done: done, rule: settings.exercises[k], range: repRange(name),
                             plans: plans.plans, plansAfter: [:], byHand: !onScreen || !sameNumbers(shown, filled),
                             draft: shown, draftAfter: nil, draftRange: repRange(name))
        if let run = rangeRun, run.key == k, run.day == todayDate, run.done == done {
            if run.plansAfter == plans.plans { (start.rule, start.range, start.plans) = (run.rule, run.range, run.plans) }
            if run.draftAfter == shown { (start.draftRange, start.draft, start.byHand) = (run.draftRange, run.draft, run.byHand) }
        }
        var before = settings
        before.exercises[k] = start.rule
        onlyRangeChanges = true
        settings = settingRepRange(settings, name, range, on: todayDate)
        onlyRangeChanges = false
        rangeSteps.count += 1
        persist("settings", settings)

        let assisted = isAssisted(k), units = prefs.logUnit
        let session = today.started ? sessionDate : todayDate
        var next = start.plans
        for (day, plan) in start.plans where !plan.isRest && day != kept && day >= min(session, todayDate) {
            // Only this exercise: a drag through the range does this at every step.
            let places = plan.exercises.indices.filter { key(plan.exercises[$0].name) == k }
            guard !places.isEmpty else { continue }
            var own = plan
            own.exercises = places.map { plan.exercises[$0] }
            let now = day == session
            var fitted = refreshedPlan(own, before: doc, after: doc, settings, self.now,
                                       effort: now ? effort : dayEffort(on: day),
                                       beforeSettings: before, place: now ? pickedPlace : dayPlace(on: day), units: units) ?? own
            if now {
                for (i, exercise) in own.exercises.enumerated() {
                    var sets = fitted.exercises[i].sets
                    for j in sets.indices {
                        sets[j] = j < done && j < exercise.sets.count ? exercise.sets[j]
                            : fittingRange(sets[j], to: range, from: start.range, units: units, assisted: assisted)
                    }
                    fitted.exercises[i].sets = sets
                }
            }
            for (i, place) in places.enumerated() { next[day]?.exercises[place] = fitted.exercises[i] }
        }
        do { try plans.replace(next) } catch { StorageProblem.saveFailed("plans", error) }
        if onScreen && sessionActive {
            // Nothing else on the page hangs on this range, and all of it worked out again made a drag stutter.
            planCache.removeAll()
            cachedSteps = nil
            cachedPreview = nil
            refreshCurrentValues(self.now)
            if stepping { settleRange(all: false) }
        } else if stepping {
            settleRange(all: true)
        } else {
            refreshAll()
        }

        let hand = start.byHand ? start.draft.map {
            fittingRange($0, to: range, from: start.draftRange, units: units, assisted: assisted)
        } : nil
        if onScreen {
            let pair = shown?.pair
            refill()
            var working = hand ?? (tilesAside ? workingDraft : draft) ?? draft
            if let pair { working.pair = pair }
            if tilesAside { workingDraft = working } else { draft = working }
        } else if let hand, editedDrafts[k]?.index == done {
            editedDrafts[k]?.draft = hand
        }
        start.plansAfter = plans.plans
        start.draftAfter = onScreen ? (tilesAside ? workingDraft : draft) : editedDrafts[k]?.draft
        rangeRun = start
    }

    /// The rest of the app takes the new range a moment after the last step. What is saved has it already.
    private func settleRange(all: Bool) {
        rangeSettles?.cancel()
        rangeSettles = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, let self else { return }
            withAnimation(Theme.quick) { if all { self.refreshAll() } else { self.objectWillChange.send() } }
        }
    }

    /// The same weight and reps or time, whatever each/total says.
    private func sameNumbers(_ a: SetInput?, _ b: SetInput?) -> Bool {
        a?.weight == b?.weight && a?.count == b?.count && a?.failure == b?.failure && a?.measure == b?.measure
    }

    /// Something could not be read when the app opened and has not been read since.
    var hasUnreadFiles: Bool { !lockedFiles.isEmpty || logProblem != nil }

    /// Reads what was locked when the app opened, before anything is written.
    private func readLockedFiles() {
        goals.readIfLocked()
        plans.readIfLocked()
        guard let store else { return }
        for name in lockedFiles where !store.isLocked(name) {
            lockedFiles.remove(name)
            if name == "settings", let saved = store.loadJSON(name, as: Settings.self).value { settings = saved }
            if name == "prefs", let saved = store.loadJSON(name, as: Prefs.self).value {
                prefs = saved
                learnRenamedActivities(saved.renamedActivities)
                syncFinished()
            }
            if name == "watch-sets", let saved = store.loadJSON(name, as: WatchLedger.self).value { watchLedger = saved }
        }
    }

    /// Writes settings or prefs beside the log. A failure is shown, never dropped.
    private func persist<Value: Encodable & Sendable>(_ name: String, _ value: Value) {
        guard !isSample else { return }
        // Not read yet: these are defaults, and the real ones are still in the file.
        guard !lockedFiles.contains(name) else { return }
        guard let store else { return StorageProblem.saveFailed(name, CocoaError(.fileWriteUnknown)) }
        Disk.write(name) { try store.saveJSON(name, value) } done: { [weak self] error in
            if let error { return StorageProblem.saveFailed(name, error) }
            StorageProblem.recovered(name)
            self?.scheduleSetupBackup()
        }
    }

    /// A storage message for the banner (see StorageProblem). It clears itself; a failed log save stays until fixed.
    @Published private(set) var storageNote: Problem?
    private var storageNoteTask: Task<Void, Never>?

    func showStorageProblems() {
        // While the log itself can't be saved, its own message says it all.
        guard storageNote == nil, saveBlocked == nil, let message = StorageProblem.next() else { return }
        storageNote = message
        storageNoteTask?.cancel()
        storageNoteTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled else { return }
            self?.storageNote = nil
            self?.showStorageProblems()
        }
    }

    /// The message was tapped away. The next one, if any, comes up.
    func dismissProblem() {
        saveError = nil
        storageNoteTask?.cancel()
        storageNote = nil
        showStorageProblems()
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
                if s.exercises[primaryKey] == nil { s.exercises[primaryKey] = rule } else if s.exercises[primaryKey]?.bar == nil { s.exercises[primaryKey]?.bar = rule.bar }
                s.exercises[k] = nil
            }
            goals.move(from: k, to: primaryKey)
            if let rest = prefs.exerciseRests[k] {
                setPrefs {
                    $0.exerciseRests[k] = nil
                    if $0.exerciseRests[primaryKey] == nil { $0.exerciseRests[primaryKey] = rest }
                }
            }
            if prefs.isUnavailableSomewhere(k) {
                setPrefs { $0.moveUnavailable(k, to: primaryKey) }
            }
        }
        planCache.removeAll()
        cachedPreview = nil
        updateSettings(DossierCore.groupExercises(s, primary: primary, others: others))
    }

    /// Takes one name back out of its group; it is its own exercise again, with its own history.
    func ungroupExercise(_ member: String) {
        planCache.removeAll()
        cachedPreview = nil
        updateSettings(DossierCore.ungroupExercise(settings, member))
    }

    /// "mph" or "km/h" for cardio, from Settings (kilograms imply km/h until it is chosen).
    var speedUnit: String { prefs.speedUnit ?? (prefs.units == "kg" ? "km/h" : "mph") }
    /// The pace that goes with the speed unit: minutes per mile, or per kilometre in metric.
    var paceUnit: String { speedUnit == "km/h" ? "min/km" : "min/mi" }

    func setSpeedUnit(_ unit: String) {
        guard ["mph", "km/h"].contains(unit) else { return }
        setPrefs { $0.speedUnit = unit }
    }

    func setUnits(_ units: String) {
        guard ["lb", "kg"].contains(units), units != prefs.units else { return }
        // A new log can start in either unit. Existing records, goals and plans retain their base.
        let empty = text.isEmpty && plans.plans.isEmpty && goals.goals.isEmpty
        setPrefs {
            if !empty && $0.baseUnits == nil { $0.baseUnits = $0.units }
            if empty { $0.baseUnits = nil }
            $0.units = units
        }
    }

    func useImportedUnit(_ unit: String) {
        restoredUnitUnknown = false
        setPrefs { $0.units = unit; $0.baseUnits = nil }
        refreshAll()
    }

    // MARK: Backups and imports

    var snapshots: [Snapshot] { backups?.list() ?? [] }

    /// `original` is the imported text before any fixes the user approved in the import review. When it differs,
    /// it is kept as its own backup ("Imported file as written") before anything is replaced, so nothing typed in
    /// the file is lost.
    func importLog(_ incoming: String, merge: Bool, original: String? = nil) throws {
        if let original, original != incoming {
            guard let backups else { throw CocoaError(.fileWriteUnknown) }
            // Without a setup: putting the file back as written must not touch the plans or settings.
            try backups.snapshotBefore("import original", original, now)
        }
        try takeIn(merge ? mergeLogs(text, incoming, now) : normalizeImportedText(incoming))
    }

    /// The log with what was imported, in place of the one there is.
    private func takeIn(_ new: String) throws {
        // One dated today is a finished workout, never one under way. The one that is under way stays so.
        let finished = prefs.finished
        if !sessionActive, let entry = todayEntry(parseDoc(new), now) {
            setPrefs { $0.finished = "\(entry.month)/\(entry.day)" }
        }
        do { try replaceLog(new, reason: "import") } catch {
            setPrefs { $0.finished = finished }
            throw error
        }
        setPrefs { $0.onboarded = true }
    }

    // MARK: Workouts from a coach

    /// For the user's own AI, with their names, so that the coach's exercises land on the ones they have.
    var coachPrompt: String {
        coachImportPrompt(now, units: prefs.logUnit, workouts: workoutNames.filter { !isRestDay($0) },
                          exercises: exerciseList(doc, settings.aliases).map { properName($0.name) })
    }

    /// What adding `workouts` would do to the log and the plans. Nothing is changed.
    func incoming(_ workouts: [IncomingWorkout], _ choices: [Int: IncomingChoice]) -> IncomingResult {
        addingIncoming(workouts, choices, log: text, plans: plans.plans, settings, now, started: today.started,
                       underWay: sessionActive, units: prefs.logUnit, effort: { self.dayEffort(on: $0) }, place: { self.dayPlace(on: $0) })
    }

    /// Adds them: what was done to the log, what is to come to the plans. Both are in Earlier versions as they were.
    func addIncoming(_ workouts: [IncomingWorkout], _ choices: [Int: IncomingChoice]) throws {
        let result = incoming(workouts, choices)
        // A log or plans that couldn't be read yet are never written over.
        guard logProblem == nil, !plans.locked else { throw LogFileError.notLoaded }
        if result.log != text {
            try takeIn(result.log)
        } else if let backups {
            try backups.snapshotBefore("import", text, setup: setupBackup(), now)
        }
        // The log moved the plans on: they are added to what is there now. What was just logged is known by then.
        let added = incoming(workouts, choices)
        var next = added.plans
        if !added.displaced.isEmpty {
            next = plansFollowingSchedule(next, schedule, doc, now, split: rotationDays, displaced: added.displaced)
        }
        try plans.replace(next)
        if next[todayDate] != nil { restOverride = nil }
        setPrefs { $0.onboarded = true }
        selectDay(nil)
        refreshAll()
    }

    /// Adds the workouts of a shared note (`NoteInbox`).
    func addShared(_ log: String) throws { try importLog(log, merge: true) }

    func restore(_ snapshot: Snapshot) throws {
        guard let backups else { throw CocoaError(.fileReadUnknown) }
        let restored = try backups.read(snapshot)
        guard !restored.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        try replaceLog(restored, reason: "restore", setup: backups.readSetup(snapshot))
    }

    /// The plans, goals and settings as a backup keeps them. Nil while any of them has not been read, when what is in
    /// memory is only the defaults.
    func setupBackup() -> Data? { setupMaker()() }

    typealias SetupMaker = @Sendable () -> Data?

    /// `setupBackup` as things stand now, to be written out later and off the main thread.
    func setupMaker() -> SetupMaker {
        guard !isSample, lockedFiles.isEmpty, !plans.locked, !goals.locked else { return { nil } }
        let settings = settings, prefs = prefs, goals = goals.goals, celebrated = self.goals.celebrated
        let plans = plans.plans, choices = DeviceChoices.current()
        return {
            SetupBackup(settings: settings, goals: goals, celebrated: celebrated,
                        plans: plans.values.sorted { $0.date < $1.date },
                        prefs: prefs.forBackup, choices: choices).data()
        }
    }

    /// A plan, goal or setting changed: back it up once the changes stop for a moment. (Leaving the app does too,
    /// through `saveNow`, which also covers the choices kept in UserDefaults.)
    private func scheduleSetupBackup() {
        guard onSaved != nil else { return }
        setupSaveTask?.cancel()
        setupSaveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, let self, self.logProblem == nil else { return }
            self.onSaved?(self.persistedText, self.setupMaker())
        }
    }

    /// Puts a backup's plans, goals and settings in place of these. What it lacks stays as it is.
    private func putBack(_ data: Data) {
        guard let saved = SetupBackup(data: data) else {
            StorageProblem.report("Only the log was put back", "The plans, goals and settings in this backup couldn’t be read, so yours were kept.")
            return
        }
        let restored = prefs.restoring(saved.prefs)
        // Before anything is worked out again, or a renamed class in the log is taken for a lifting day.
        // A name given since that backup is no class any more.
        for name in prefs.renamedActivities.keys where restored.renamedActivities[name] == nil { forgetRenamedActivity(name) }
        learnRenamedActivities(restored.renamedActivities)
        if let rules = saved.settings {
            settings = rules
            persist("settings", rules)
        }
        if restored.appearance != prefs.appearance {
            // As when it is picked in Settings, so Dark never cuts to Light.
            AppearanceFade.run(to: restored.appearance) { setPrefs { $0 = restored } }
        } else {
            setPrefs { $0 = restored }
        }
        if saved.prefs["units"] != nil { restoredUnitUnknown = false }
        if let found = saved.goals { goals.putBack(found, celebrated: saved.celebrated ?? [:]) }
        if let found = saved.plans {
            do { try plans.putBack(found) } catch { StorageProblem.saveFailed("plans", error) }
        }
        DeviceChoices.putBack(saved.choices)
        selectDay(nil)
        refreshAll()
        rerunStartingEffort()
        pickCurrent()
        setupRestores += 1
    }

    /// Publish only after the recovery copy and atomic write have succeeded.
    /// `setup` is the backup's plans, goals and settings; nil keeps the ones here.
    private func replaceLog(_ new: String, reason: String, setup: Data? = nil, mirror: Bool = true) throws {
        guard logProblem == nil else { throw LogFileError.notLoaded }
        guard let logFile else { throw CocoaError(.fileWriteUnknown) }
        // An earlier save still under way never lands on the new log.
        Disk.finish()
        try BackupStore.replaceLog(in: logFile, backups: backups, current: text, setup: setupBackup(),
                                   replacement: new, reason: reason, now: now)
        saveTask?.cancel()
        undoOrigin = nil
        // Numbers on the tiles that weren't logged belong to the log that goes. Kept, a warm-up on screen brought its
        // old working weight back over the one the restored log suggests.
        (warmupMode, warmupEditing, workingDraft, filled, dropHeld) = (false, nil, nil, nil, nil)
        editedDrafts.removeAll()
        apply(new, save: false)
        undoOrigin = nil
        pickCurrent()
        saveError = nil
        if saveBlocked != nil { savesAgain() }
        // After the log, which would otherwise move the plans and goals along with it.
        if let setup { putBack(setup) }
        if mirror { onSaved?(new, setupMaker()) }
    }

    /// The log as saved to the file: while a new session is only staged (not started), its edits are not saved yet.
    var persistedText: String { opening?.text ?? text }

    /// Puts back a daily copy from iCloud. What is here now is saved as a snapshot first.
    func restoreCloudCopy(_ copy: String, setup: Data?) throws {
        guard !copy.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        try replaceLog(copy, reason: "restore", setup: setup)
    }

    /// The workout being finished, for Apple Health: its start (Start tapped) and end, the day name, and whether
    /// it was cardio only. Nil when the start time is not known (a session started before it was saved).
    private func finishedWorkout(at ended: Date?) -> FinishedWorkout? {
        guard today.started, let start = sessionStartedAt else { return nil }
        let finish = now
        // Finish tapped long after the last set (forgot to tap it at the gym): end at the last set plus a few minutes.
        var end = finish
        if let ended {
            end = ended
        } else if let lastSet = lastSetTime {
            if finish.timeIntervalSince(lastSet) > 30 * 60 { end = lastSet.addingTimeInterval(5 * 60) }
        }
        guard end > start else { return nil }
        let cardio = todayCardio
        let cardioOnly = today.exercises.isEmpty && !cardio.isEmpty
        let year = Calendar.log.component(.year, from: start)
        return FinishedWorkout(id: "\(year)-\(sessionID)", start: start, end: end, day: today.day,
                               setCount: today.setCount,
                               cardio: cardioOnly ? cardio.first?.activity : nil,
                               outdoor: cardio.first?.place == .outdoor && cardioOnly)
    }

    /// The plans, goals and settings that go with the log iCloud gave back, when they reached this phone after it.
    func adoptSetupFromCloud(_ setup: Data) -> Bool {
        guard logProblem == nil else { return false }
        do {
            guard let backups else { throw CocoaError(.fileWriteUnknown) }
            try backups.snapshotBefore("icloud", persistedText, setup: setupBackup(), now)
            putBack(setup)
            return true
        } catch {
            return false
        }
    }

    func adoptFromCloud(_ cloudText: String, setup: Data?) -> Bool {
        guard cloudText != text else { return true }
        do {
            let restoring = text.isEmpty && !prefs.setupDone && prefs.units == "lb"
            restoredUnitUnknown = restoring
            try replaceLog(cloudText, reason: "icloud", setup: setup, mirror: false)
            setPrefs { $0.onboarded = true }
            return true
        } catch {
            restoredUnitUnknown = false
            saveError = Problem(title: "The iCloud copy wasn’t put back", advice: "The log on this \(Device.name) hasn’t changed.")
            return false
        }
    }

    /// Adds the workouts logged on this phone to the log iCloud had all along, and takes the plans, goals and settings that
    /// go with it. Both logs as they were are in Earlier versions first. Not during a workout (`CloudSync.check`).
    func combineWithCloud(_ cloudText: String, setup: Data?) -> Bool {
        let units = setup.flatMap { SetupBackup(data: $0) }?.prefs
        var cloudUnit = prefs.logUnit
        for key in ["units", "baseUnits"] { if case let .string(unit)? = units?[key] { cloudUnit = unit } }
        // Weights it can't put in the old log's unit stay out of it, in Earlier versions.
        let mine = logInUnits(text, from: prefs.logUnit, to: cloudUnit)
        let finished = prefs.finished
        do {
            guard let backups else { throw CocoaError(.fileWriteUnknown) }
            try backups.snapshotBefore("icloud other phone", cloudText, setup: setup, now)
            let new = mine.map { mergeLogs(cloudText, $0, now) } ?? cloudText
            try replaceLog(new, reason: "icloud", setup: setup, mirror: false)
            // Today's workout was finished here, and the old phone's settings know nothing of it.
            setPrefs {
                $0.onboarded = true
                $0.finished = todayEntry(parseDoc(new), now).map { "\($0.month)/\($0.day)" } ?? finished
            }
            refreshAll()
            pickCurrent()
            if mine == nil {
                StorageProblem.report("Your new workouts weren’t added", "Your old log is back from iCloud. What you logged on this \(Device.name) is in Earlier versions.")
            }
            return true
        } catch {
            saveError = Problem(title: "The iCloud copy wasn’t put back", advice: "The log on this \(Device.name) hasn’t changed.")
            return false
        }
    }

    /// The log file in Documents, for comparing modification dates with the iCloud copy.
    var logURL: URL? { logStore?.url(for: logFileName) }

    /// The day may have changed while the app was away.
    func wake() {
        readLockedFiles()
        // A log that was only locked (the phone had not been unlocked yet) loads now.
        if logProblem != nil { retryLog() }
        // Finished past midnight a while ago: on to the new day.
        if let late = finishedLate, now.timeIntervalSince(late) > 10 * 60 {
            finishedLate = nil
            syncFinished()
        }
        // Nothing logged and its day is over (4 am, as for a logged one): it quietly ends.
        if opening != nil, todayEntry(doc, now) == nil { leaveWorkout() }
        // One finished with nothing in it. On another tab it may still be open in Edit workout.
        if route.tab == .today { endIfNothingLeft() }
        onWake?()
        if Calendar.log != datedBy { zoneChanged() } else { refresh() }
        // A place is picked for the day, kept without its year: a year on, that pick was made again.
        if let picked = prefs.apartmentDate, picked != today.date { setPrefs { $0.apartmentDate = nil } }
        rerunStartingEffort()
        tickRest()
        if let end = restOverSince { countRestOver(from: end) }
        if saveBlocked != nil { saveNow() }
        showForgotten()
        if current == nil || !today.started { pickCurrent() }
        readRest()
        readUnlogged()
    }

    // MARK: Internals

    /// The calendar, with its time zone, that the dates of the charts and lists were worked out in.
    private var datedBy = Calendar.log

    /// The iPhone is in another time zone. A workout's date is the start of its day, so the ones worked out before stood on
    /// the day before, west of there.
    private func zoneChanged() {
        datedBy = Calendar.log
        progressCache = nil
        historyCache = nil
        chartCache.removeAll()
        entryCache = nil
        classCache = nil
        refreshAll()
        warmSoon()
    }

    /// Works out Home's effort again (a new day, or the sport settings changed) while today is not started.
    private func rerunStartingEffort() {
        guard !today.started else { return }
        startEffort()
        planCache.removeAll()
        cachedPreview = nil
    }

    /// The effort picked for today's workout in Edit plan, else the one the day starts at. Its plan's sets are for it, also
    /// while the workout is under way.
    private func startEffort() {
        let planned = plans.plan(on: today.started ? sessionDate : todayDate)?.effort
        let starting: (effort: Effort, reason: String?) = planned.map { ($0, nil) } ?? prefs.initialEffort(doc, on: now)
        if effort != starting.effort { effort = starting.effort }
        if effortReason != starting.reason { effortReason = starting.reason }
    }

    /// Today's plan changed: Home's effort follows the one picked for it. `before`: the one picked before the change.
    func followPlannedEffort(before: Effort?) {
        if plans.plan(on: todayDate)?.effort != before { rerunStartingEffort() }
    }

    /// The next set for `name` at today's effort, remembered as the suggestion.
    private func fill(_ name: String) -> SetInput {
        let done = currentSets
        let set: SetInput
        if let planned = plannedSets(name), done.count < planned.count {
            set = planned[done.count]
        } else if let predicted = predictedNextSet(doc, settings, name, today: done, now, effort: todayEffort,
                                                   place: place, units: prefs.logUnit) {
            // Nothing planned: the same set of the +1 prediction (eased on a light day), moved with today's last one.
            set = predicted
        } else {
            set = prefill(doc, settings, name, today: done, now, effort: todayEffort,
                          place: place, units: prefs.logUnit)
        }
        suggested = set
        var out = set
        if !supportsEach(name, doc: doc, settings) {
            out.pair = false
        } else if done.isEmpty, let saved = settings.exercises[key(name)]?.each {
            // The each/total choice last set for this exercise.
            out.pair = saved
        }
        out = timeFitted(bandFitted(out, doc, settings, name), doc, settings, name)
        filled = out
        return out
    }

    /// Whether the exercise on screen can be logged as "each" (by name, or because it was logged as each before).
    var currentSupportsEach: Bool {
        guard let current else { return false }
        return supportsEach(current, doc: doc, settings)
    }

    private func snap(_ w: Double) -> Double { (w * 100).rounded() / 100 }

    /// The first change of each day keeps the log as the day started, so any day can be gone back to.
    private func snapshotToday() {
        guard !isSample else { return }
        let before = persistedText, now = self.now
        let day = Calendar.log.dateComponents([.year, .month, .day], from: now)
        guard !before.isEmpty, day != copiedDay else { return }
        guard let backups else { return StorageProblem.report(Self.noCopyToday, "Your log itself is saved. Dossier tries again the next time it changes.") }
        copiedDay = day
        let setup = setupMaker()
        // Handed over before the log it is a copy of is written over.
        Disk.write("copy of the day") {
            try backups.snapshotBeforeFirstChangeToday(before, setup: setup(), now)
        } done: { [weak self] error in
            guard error != nil else { return }
            self?.copiedDay = nil
            StorageProblem.report(Self.noCopyToday, "Your log itself is saved. Dossier tries again the next time it changes.")
        }
    }
    /// The day whose copy is made, so it is looked for once and not at every change.
    private var copiedDay: DateComponents?
    private static let noCopyToday = "Today’s backup copy wasn’t made"

    /// `logged`: something was done, so it takes the notes its plan has for it along. Anything else can have taken back the
    /// last of a workout, and the plan's note goes with it.
    func apply(_ new: String, save: Bool = true, logged: Bool = false) {
        // Nothing changes while the log on disk has not loaded: a change here could not be saved.
        guard logProblem == nil else { return }
        var new = new
        if new != text, let plan = notedPlan {
            new = logged ? addPlanNotes(new, before: doc, plan, settings, now) : droppingPlanNote(new, plan, now)
        }
        guard new != text else { return }
        snapshotToday()
        if let original = opening {
            let manual = stagedOrder
            let pins = stagedPins
            let date = sessionID
            let started = (stagedStart ?? now).timeIntervalSince1970
            stagedOrder = []
            stagedPins = []
            undoOrigin = (original, text, prefs.finished, prefs.workoutOrder, prefs.workoutOrderDate, prefs.completedKeys, prefs.selectedLift)
            opening = nil
            setPrefs {
                $0.finished = nil
                if original.newSession {
                    $0.selectedLift = nil
                    $0.workoutOrder = manual
                    $0.completedKeys = []
                    $0.pinnedKeys = pins
                    $0.lastActivity = [:]
                    $0.activityDate = date
                    $0.workoutOrderDate = date
                    $0.sessionStart = started
                    $0.sessionStartDate = date
                }
            }
        }
        text = new
        let before = doc, begun = begunToday
        doc = parseDoc(new)  // the one parse of a tap
        noteGuests()
        refreshPlans(from: before)
        refreshAll()
        if today.started {
            if reordering { pendingStart = pendingStart ?? begun }
            else { orderStarted(since: begun) }
        }
        if save { scheduleSave() }
    }

    /// A lift left in another workout and put on today's plan is logged: this day must not learn it (`Guest`).
    private func noteGuests() {
        guard let carried = plans.plan(on: sessionDate)?.carried, let entry = todayEntry(doc, now) else { return }
        keepPicks(markingGuests(settings, carried, in: entry, now))
    }

    /// Everything derived from the log, each value once: today, the day flags, the day choices, up next, and the
    /// values for the current exercise.
    func refreshAll() {
        refresh()
        refreshCurrentValues(now)
        // Goals follow the log: reached when a workout reaches them, open again if that workout is edited below.
        // Never while the log hasn't loaded, which would read as every workout gone.
        if logProblem == nil, !doc.entries.isEmpty { goals.recordReached(doc, settings, now) }
    }

    /// Today, its flags, the day choices and up next.
    private func refresh() {
        let now = self.now
        planCache.removeAll()
        lastSessionCache.removeAll()
        cachedSteps = nil
        cachedExtras = nil
        knownEnough.removeAll()
        cachedWeek = nil
        cachedPreview = nil
        today = todayState(doc, settings, now)
        let entry = todayEntry(doc, now)
        let tags = entry.map(tagsOf)
        todayEffort = tags?.effort ?? .full
        let logged = customPlaces(doc)
        if logged.map(\.title) != loggedPlaces.map(\.title) { loggedPlaces = logged }
        usualPlace = startingPlace()
        fittedPlan = nil
        place = tags?.place ?? pickedPlace
        note = workoutNote(doc, now)
        choices = listedChoices(doc, split: splitDays, list: prefs.dayList, hidden: prefs.hiddenDays)
        inferredSchedule = inferSchedule(doc, settings, now)
        followSchedule()
        let scheduled = today.started ? nil : suggestedDayTypes(through: todayDate)[todayDate]
        if today.started {
            todayRest = false
        } else if let plan = plans.plan(on: todayDate) {
            todayRest = plan.isRest
        } else {
            todayRest = scheduled.map { isRestDay($0) } ?? false
        }
        let planned = plans.plan(on: todayDate).flatMap { $0.isRest ? nil : $0 }
        if let lead = pickLead, lead.day != todayDate { selectDay(nil) }
        if !today.started, let lead = pickLead?.name {
            // Picked on Today: the list stays as it was, and the name showing is today's plan or suggestion.
            choices = planFirst(choices, PlannedWorkout(date: todayDate, dayName: lead, exercises: []))
            selectedDayKey = todayRest ? nil : normalizeDay(planned?.dayName ?? scheduled ?? lead).key
        } else if !today.started, let planned {
            choices = planFirst(choices, planned)
        } else if !today.started, !todayRest, plans.plan(on: todayDate) == nil, let name = scheduled {
            // No plan for today: the schedule's day type for today comes first.
            choices = planFirst(choices, PlannedWorkout(date: todayDate, dayName: name, exercises: []))
        }
        refreshNext(now)
    }

    /// Where a new day starts: where the last workout was, unless that place was taken off the list since.
    /// The place today's workout starts at: the one picked today, else the usual one.
    var pickedPlace: Place { prefs.apartmentDate == today.date ? prefs.placeChoice : usualPlace }

    private func startingPlace() -> Place {
        let last = lastPlace(doc)
        return prefs.placeList.offered(logged: loggedPlaces).contains(last) ? last : .gym
    }

    /// Up next, and the set each of those would start with.
    private func refreshNext(_ now: Date) {
        next = nextUp(now)
        upNextPlan = next.map { name in
            PlanItem(name: name, set: comingSet(name))
        }
    }

    /// The set the tiles will hold once `name` is on screen, in the order `fill` looks: changed there before, planned,
    /// predicted, then worked out.
    func comingSet(_ name: String) -> SetInput {
        let done = today.started ? today.exercises.first { $0.key == key(name) }?.sets ?? [] : []
        if let kept = editedDrafts[key(name)], kept.index == done.count { return kept.draft }
        var set: SetInput
        if let planned = plannedSets(name), done.count < planned.count {
            set = planned[done.count]
        } else if let predicted = predictedNextSet(doc, settings, name, today: done, now, effort: todayEffort,
                                                   place: place, units: prefs.logUnit) {
            set = predicted
        } else {
            set = prefill(doc, settings, name, today: done, now, effort: todayEffort, place: place, units: prefs.logUnit)
        }
        if done.isEmpty, let saved = settings.exercises[key(name)]?.each { set.pair = saved }
        // Reads the whole log, so asked only about a pair.
        if set.pair, !supportsEach(name, doc: doc, settings) { set.pair = false }
        return timeFitted(bandFitted(set, doc, settings, name), doc, settings, name)
    }

    private func nextUp(_ now: Date) -> [String] {
        let missed = notDoneToday
        return planOrdered(upNext(doc, settings, now, current: current, dayKey: today.started ? nil : choices.first?.key,
                            place: place, unavailable: unavailable).map(properName), excluding: current)
            .filter { !removedToday.contains(key($0)) && missed[key($0)] == nil }
    }

    /// After the exercise on screen changed: up next and the values for it.
    private func refreshCurrent() {
        let now = self.now
        refreshNext(now)
        refreshCurrentValues(now)
    }

    private func refreshCurrentValues(_ now: Date) {
        let why = current.flatMap { reason($0, now) }
        if why != weightReason { weightReason = why }
        guard let current else {
            last = nil
            target = 3
            return
        }
        // Set only when they change: each of them draws every tab again.
        let possible = bodyweightPossible(doc, settings, current)
        if possible != bodyweightOK { bodyweightOK = possible }
        let before = lastTime(doc, settings, current, now, place: place)
        if before != last { last = before }
        // The set it goes with is no longer the last one.
        if let held = dropHeld, held.sets != currentSets.count { endDrop() }
        let count = targetCount(current)
        if count != target { target = count }
        findClosest(current)
    }

    /// The lift closest to one that was never done. Looked for as that one comes on screen (about a millisecond), so its
    /// card comes with the page and never after it.
    @Published private(set) var closest: (lift: String, found: Substitute)?

    private func findClosest(_ name: String) {
        guard last == nil, !bodyweightOK, currentSets.isEmpty, cardioSpec(name) == nil, !usesBand(settings, name) else { return }
        let found = DossierCore.closestLift(doc, settings, to: name, now).map { (lift: key(name), found: $0) }
        if found?.lift != closest?.lift || found?.found != closest?.found { closest = found }
    }

    /// For the lift on screen, while it waits for its first weight.
    var closestLift: Substitute? {
        guard needsWeight, !warmupMode, last == nil, currentSets.isEmpty, let closest,
              closest.lift == current.map(key) else { return nil }
        return closest.found
    }

    /// Its weight and reps go on the tiles, to log or to change.
    func useClosest() {
        guard let set = closestLift?.last else { return }
        draft = set
    }

    /// The exercise to show on opening: the last one touched today if it still needs sets, else the next one.
    private func pickCurrent() {
        if today.started, hasSessionOrder, let selected = prefs.selectedLift,
           let step = workoutSteps.first(where: { key($0.name) == selected }) {
            select(step.name)
        } else if today.started, today.exercises.isEmpty, let bout = todayCardio.last {
            select(bout.name)
        } else if today.started, isActivityDay(today.day), today.exercises.isEmpty, todayPlan?.exercises.isEmpty != false {
            select(classActivity(today.day)?.title ?? cardioCatalog[0])
        } else if let latest = today.exercises.last,
           latest.sets.count < (plannedSets(latest.name)?.count
               ?? targetSets(doc, settings, latest.name, now, effort: todayEffort, place: place)) {
            select(latest.name)
        } else if today.started, hasSessionOrder,
                  let pending = workoutSteps.first(where: {
                      !prefs.completedKeys.contains(key($0.name)) && notDoneToday[key($0.name)] == nil
                  }) {
            select(pending.name)
        } else if today.started,
                  let name = withoutEnough(planOrdered(upNext(doc, settings, now, place: place, unavailable: unavailable),
                                                       excluding: nil)).first(where: {
                                             !removedToday.contains(key($0)) && notDoneToday[key($0)] == nil
                                         }) {
            select(name)
        } else {
            current = nil
            refreshCurrent()
        }
    }

    /// When Finish was tapped, if that was already past midnight. The workout then stays on Today, with Continue
    /// workout, until the app is opened again later; finished before midnight, it goes with its day.
    private var finishedLate: Date?
    /// When the workout just finished began and ended, for its summary. The log has no clock times. Nil when its start
    /// was never saved.
    private(set) var finishedTimes: (start: Date, end: Date)?

    /// Tells the log which workout is finished, so the new day starts at midnight after it (`Doc.finished`).
    private func syncFinished() {
        let day = opening == nil && finishedLate == nil ? prefs.finished : nil
        if doc.finished != day { doc.finished = day }
    }

    private func setPrefs(_ change: (inout Prefs) -> Void) {
        change(&prefs)
        syncFinished()
        cachedPreview = nil
        cachedWeek = nil
        planCache.removeAll()
        persist("prefs", prefs)
    }

    /// Writes the log at once, without holding up the tap that changed it. The backup follows when the taps pause.
    private func scheduleSave() {
        guard logProblem == nil, let logFile else { return }
        let persisted = persistedText
        let keep = keepEditedFile()
        Disk.write("log") { try logFile.save(persisted, changed: keep, aside: Self.tellAside) } done: { [weak self] error in
            if let error { self?.blockSaves(error) } else { self?.logSaved() }
        }
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, let self else { return }
            saveWaitingNote()
            if saveBlocked == nil { onSaved?(persistedText, setupMaker()) }
        }
    }

    // MARK: A log that did not load

    /// Reads the log again. Returns true when it loaded.
    @discardableResult
    func retryLog() -> Bool {
        guard logProblem != nil, var file = logFile else { return logProblem == nil }
        let loaded = file.load()
        logFile = file
        guard file.problem == nil else {
            logProblem = file.problem
            logProblemNote = "Still can’t read it. Nothing was changed."
            return false
        }
        adoptLoadedLog(loaded)
        return true
    }

    /// The user's choice to carry on without the file that failed to load. It is moved, untouched, next to the
    /// log in the Files app; the app then opens with whatever could be read of it (nothing, if it was unreadable).
    func setLogAside() {
        guard logProblem != nil, var file = logFile else { return }
        do {
            let result = try file.setAside(now: Date())
            logFile = file
            adoptLoadedLog(result.text)
        } catch {
            logFile = file
            if file.problem == nil {
                // The file is safely aside; only saving the readable part failed.
                adoptLoadedLog(file.recoverable ?? "")
                blockSaves(error)
            } else {
                logProblemNote = "Couldn’t move the file. Nothing was changed."
            }
        }
    }

    private func adoptLoadedLog(_ loaded: String) {
        logProblem = nil
        logProblemNote = nil
        saveTask?.cancel()
        undoOrigin = nil
        apply(loaded, save: false)
        undoOrigin = nil
        pickCurrent()
        if !loaded.isEmpty { setPrefs { $0.onboarded = true } }
    }

    /// True when the log is in its file, and everything handed over before it in its own.
    @discardableResult
    func saveNow() -> Bool {
        // Never write over a log that did not load.
        guard logProblem == nil, let logFile else { return false }
        saveWaitingNote()
        saveTask?.cancel()
        do {
            let persisted = persistedText
            let keep = keepEditedFile()
            try Disk.writeNow("log") { try logFile.save(persisted, changed: keep, aside: Self.tellAside) }
            logSaved()
            onSaved?(persisted, setupMaker())
            return true
        } catch {
            blockSaves(error)
            return false
        }
    }

    /// The log was changed in the Files app while this one was open: that version goes to Earlier versions before the one
    /// here is written over it.
    private func keepEditedFile() -> @Sendable (String) throws -> Void {
        let backups = backups, now = now
        return { other in
            guard let backups else { throw CocoaError(.fileWriteUnknown) }
            try backups.snapshotBefore("files", other, now)
            Task { @MainActor in
                StorageProblem.report("Your log was also changed in Files", "That version is in Settings, under Earlier versions.")
            }
        }
    }

    /// Changed there into something that can't be read as text: the file itself stays, next to the log.
    private nonisolated static let tellAside: @Sendable (URL) -> Void = { url in
        let name = url.deletingPathExtension().lastPathComponent
        Task { @MainActor in
            StorageProblem.report("Your log was changed in Files", "Part of it can’t be read there. That file is now “\(name)”, and the log here is unharmed.")
        }
    }

    /// Only when it changes something: setting either redraws everything on screen.
    private func logSaved() {
        if saveError != nil { saveError = nil }
        if saveBlocked != nil { savesAgain() }
    }

    // MARK: A log that can't be saved

    /// Why the log is not in its file. Nil while everything is saved.
    enum SaveBlock { case full, other }
    @Published private(set) var saveBlocked: SaveBlock?
    private var saveRetry: Task<Void, Never>?

    private func blockSaves(_ error: Error) {
        let why = StorageProblem.isFull(error) ? SaveBlock.full : .other
        if saveBlocked != why { saveBlocked = why }
        // The settings' own message, if it came first.
        storageNoteTask?.cancel()
        if storageNote != nil { storageNote = nil }
        guard saveRetry == nil else { return }
        saveRetry = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                guard !Task.isCancelled, let self, self.saveBlocked != nil else { return }
                self.saveNow()
            }
        }
    }

    /// Back in its file. The settings beside it failed for the same reason, so they are written again too.
    private func savesAgain() {
        saveBlocked = nil
        saveRetry?.cancel()
        saveRetry = nil
        persist("settings", settings)
        persist("prefs", prefs)
        showStorageProblems()
    }
}

/// An exercise of today switched for another, kept for a few seconds so Undo can put it back.
struct SwitchedExercise: Identifiable {
    let id = UUID()
    let from: String
    let to: String
    let before: String
    let after: String
    let kept: SessionList
    let swaps: [String: String]
    /// The exercises added by hand, from before it.
    let added: [String]
}

/// Today's workout just switched for another, kept for a few seconds so Undo can go back.
struct SwitchedWorkout: Identifiable {
    /// What a switch changes beside the log.
    struct Kept {
        let list: SessionList
        let added, keptList: [String]
        let keptSupersets: [[String]]
        let keptDate: String
        let plans: [DayDate: PlannedWorkout]
        /// The exercise on screen, and the workout Today had picked.
        let current, selected: String?
        let start: Date?
        let finished: String?
    }
    let id = UUID()
    let to: String
    let before, after: String
    let kept, keptAfter: Kept
}

/// The sets of one exercise logged in one go, kept for a few seconds so Undo can take them back.
struct LoggedAll: Identifiable {
    struct Edited { let index: Int, suggested, draft: SetInput }
    let id = UUID()
    let name: String
    let count: Int
    let before: String
    let after: String
    let kept: SessionList
    /// The set that was on the tiles, when the exercise was on screen.
    let draft: SetInput?
    /// What was offered there, to tell whether the tiles were changed by hand.
    let suggested, filled: SetInput?
    /// Numbers changed for it and not logged.
    let edited: Edited?
}

/// An exercise renamed, or merged into another, with everything that moved with it, to put back.
struct RenamedExercise: Identifiable {
    /// What a rename moves.
    struct State {
        let text: String
        let settings: Settings
        let goals: [String: Goal]
        let celebrated: [String: Bool]
        let plans: [DayDate: PlannedWorkout]
    }

    static let time: TimeInterval = 10

    let id = UUID()
    let from: String
    let to: String
    let merged: Bool
    let at: Date
    let before, after: State
    /// The settings and the session's list from before it.
    let prefs: Prefs
    let list: SessionList
    /// The exercise that was on screen.
    let current: String?
    /// Finish was tapped for this day, or not, right after it.
    let finished: String?

    var title: String { merged ? "Merged into \(to)" : "Renamed to \(to)" }
}

/// What the session underway keeps of its list, to put back.
struct SessionList {
    let order, completed, pinned, removed: [String]
    let orderDate, removedDate, supersetDate, swapDate, activityDate: String
    let supersets: [[String]]
    let swaps: [String: String]
    let activity: [String: Double]
    let stagedOrder, stagedPins: [String]

    init(_ prefs: Prefs, stagedOrder: [String], stagedPins: [String]) {
        order = prefs.workoutOrder
        completed = prefs.completedKeys
        pinned = prefs.pinnedKeys
        removed = prefs.removedKeys
        orderDate = prefs.workoutOrderDate
        removedDate = prefs.removedDate
        supersetDate = prefs.supersetDate
        swapDate = prefs.swapDate
        activityDate = prefs.activityDate
        supersets = prefs.supersets
        swaps = prefs.swaps
        activity = prefs.lastActivity
        self.stagedOrder = stagedOrder
        self.stagedPins = stagedPins
    }

    func restore(_ prefs: inout Prefs) {
        prefs.workoutOrder = order
        prefs.completedKeys = completed
        prefs.pinnedKeys = pinned
        prefs.removedKeys = removed
        prefs.workoutOrderDate = orderDate
        prefs.removedDate = removedDate
        prefs.supersetDate = supersetDate
        prefs.swapDate = swapDate
        prefs.activityDate = activityDate
        prefs.supersets = supersets
        prefs.swaps = swaps
        prefs.lastActivity = activity
    }
}

/// A workout deleted in History, or a day cleared there, kept for a few seconds so Undo can bring it back.
struct DeletedWorkout: Identifiable, Equatable {
    let id = UUID()
    let name: String
    let date: DayDate
    /// The places in the log, in the order they were deleted. None for a planned day.
    let entries: [Int]
    let before: String
    let after: String
    let finished: String?
    let plans: [DayDate: PlannedWorkout]
    let plansAfter: [DayDate: PlannedWorkout]
    /// By Clear day.
    var cleared = false
    /// What a workout under way needs besides the log.
    var kept: Deletion?
    static func == (a: Self, b: Self) -> Bool { a.id == b.id }
}

/// Something deleted from a workout, kept for a few seconds so Undo can bring it back.
struct Deletion: Identifiable {
    let id = UUID()
    /// "Set 2 deleted".
    let title: String
    let before, after: String
    let finished: String?
    let plans, plansAfter: [DayDate: PlannedWorkout]
    let list: SessionList
    /// The exercise that was on screen.
    let current: String?
    let atHome: Bool
    let rest: KeptRest?

    static func set(_ index: Int, warmup: Bool = false, drop: Int? = nil) -> String {
        "\(drop != nil ? "Drop" : warmup ? "Warm-up" : "Set") \((drop ?? index) + 1) deleted"
    }
}

/// An exercise deleted from today, kept for a few seconds so Undo can bring it back.
struct DeletedExercise: Identifiable, Equatable {
    let id = UUID()
    let name: String
    let before: String
    let after: String
    let order: [String]
    let orderDate: String
    let completed: [String]
    let pinned: [String]
    let removed: [String]
    let wasCurrent: Bool
    let rest: KeptRest?
    static func == (a: Self, b: Self) -> Bool { a.id == b.id }
}
