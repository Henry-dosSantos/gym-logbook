import AppIntents
import DossierCore
import SwiftUI
import UIKit

/// The app's tabs, as the tab bar, widgets, quick actions and Shortcuts name them.
/// `workout` exists only while a session is underway (iPhone, iPad and a foldable alike).
enum AppTab: String, Hashable {
    case today, workout, history, progress, settings
}

/// The ways Today opens the workout.
enum WorkoutOpening: Equatable {
    case start(String), resume
    /// Back to the workout under way, at the exercise it was left on.
    case back
}

/// Where the app should be: the selected tab, set by the tab bar and by everything that opens the app at a place
/// (a widget's `dossier://` link, a quick action on the Home Screen icon, a Shortcut).
@MainActor
@Observable final class AppRoute {
    static let shared = AppRoute()
    /// The model this route belongs to when it isn't the app's own: the walkthrough's sample.
    @ObservationIgnored weak var sample: AppModel?
    private var model: AppModel { sample ?? AppModel.shared }
    var tab: AppTab = .today {
        didSet {
            if oldValue != tab {
                noteToday()
                leavePlan(on: oldValue)
            }
            // Leaving the Workout tab with nothing logged ends the provisional workout (its changes become today's plan).
            guard oldValue == .workout, tab != .workout else { return }
            Task { @MainActor in
                // Straight back on it (a Start link or quick action mid-workout, see `startWorkout`): it was never left.
                guard self.tab != .workout else { return }
                self.model.leftWorkoutTab()
            }
        }
    }
    /// Today is the page on screen, and has been for a moment. False from the tap that leaves it: SwiftUI can tell Today
    /// it appeared after it told it it left, and a workout finished later then moved Today up as it slid in from the side.
    @ObservationIgnored private(set) var todayStands = true
    @ObservationIgnored private var tabChanges = 0

    private func noteToday() {
        todayStands = false
        tabChanges += 1
        guard tab == .today else { return }
        let change = tabChanges
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            if self?.tabChanges == change { self?.todayStands = true }
        }
    }

    /// What Today's main button opens the workout with; nil while it does something else. The tabs get a picture of
    /// that workout ready, so the button only has to slide it in.
    @ObservationIgnored var opening: WorkoutOpening? { didSet { if opening != oldValue { openingChanged?() } } }
    @ObservationIgnored var openingChanged: (() -> Void)?
    /// Set by the tabs: moves the pages, then runs the change that opens the workout.
    @ObservationIgnored var leadIn: ((WorkoutOpening?, () -> Void) -> Void)?

    /// For a button that opens the workout from another tab. The pages move at once, whatever `change` takes, when
    /// `opening` says which workout they will show.
    func toWorkout(_ opening: WorkoutOpening?, _ change: () -> Void) {
        if let leadIn { leadIn(opening, change) } else { change() }
    }

    /// A workout day History should open on, requested from Home. History takes it and clears it.
    var historyDay: DayDate?
    var historyEntry: Int?
    var historyExercise: String?
    /// Told by History once it stands at the day it was asked for.
    @ObservationIgnored var historyStands: (() -> Void)?

    /// A day tapped on Home: History slides in with that day open (every tab change slides).
    func openDay(_ date: DayDate) {
        historyEntry = nil
        historyExercise = nil
        historyPlan = nil
        historyDay = date
        tab = .history
    }

    func showWorkout(_ day: WorkoutDay, exercise: String? = nil) {
        historyEntry = day.entry
        historyExercise = exercise.map { "\(day.entry)-\($0)" }
        historyPlan = nil
        historyDay = day.date
        tab = .history
    }
    /// Edit plan, on the tab it was opened on. It stays open there while another tab is on screen.
    var todayPlan: PlanTarget? { didSet { planChanged(from: oldValue, to: todayPlan, on: .today) } }
    var historyPlan: PlanTarget? { didSet { planChanged(from: oldValue, to: historyPlan, on: .history) } }
    /// Set by each open Edit plan: saves what was changed there for the rest of the app.
    @ObservationIgnored var savesPlan: [AppTab: () -> Void] = [:]

    func isPlanOpen(on tab: AppTab) -> Bool {
        tab == .today ? todayPlan != nil : tab == .history && historyPlan != nil
    }

    /// The tab is left, or about to be: every other one shows the plan as it is now.
    func leavePlan(on old: AppTab) {
        savesPlan[old]?()
        // Work on today's plan is over once the workout is on screen. (With none open the model is left alone: it is only
        // being made when the app opens in a workout.)
        guard tab == .workout, todayPlan != nil || historyPlan != nil else { return }
        let today = model.todayDate
        if todayPlan?.date == today { todayPlan = nil }
        if historyPlan?.date == today { historyPlan = nil }
    }

    private func planChanged(from old: PlanTarget?, to new: PlanTarget?, on page: AppTab) {
        guard old?.key != new?.key else { return }
        savesPlan[page] = nil
        if let old { PlanDesk.clear(by: old.key) }
        guard let new else { return }
        // One day is only ever open once.
        if page == .today, historyPlan?.date == new.date { historyPlan = nil }
        if page == .history, todayPlan?.date == new.date { todayPlan = nil }
    }

    /// Edit plan again, as it stood when iOS closed the app behind another one.
    func reopenPlan() async {
        guard sample == nil, let was = PlanDesk.last() else { return }
        await LaunchGate.opened()
        let model = self.model
        guard was.plan.comesBack(on: model.todayDate), model.prefs.setupDone, !model.hasUnreadFiles, model.logProblem == nil,
              !model.sessionActive, !model.workoutFinished || was.plan.plan.date > model.todayDate,
              tab == .today, todayPlan == nil, historyPlan == nil, !CardStack.isUp, !Task.isCancelled else {
            return PlanDesk.clear(by: was.key)
        }
        todayPlan = PlanTarget(date: was.plan.plan.date, key: was.key)
    }

    /// The app as it stood when iOS closed it behind another one: back on the screen something was being filled in on, and
    /// that screen opens its card (`Unsaved`). A past day waits for its tab while a workout is going.
    func reopen() async {
        guard sample == nil else { return }
        await reopenPlan()
        await LaunchGate.opened()
        let model = self.model
        guard model.prefs.setupDone, !model.hasUnreadFiles, model.logProblem == nil, tab == .today || tab == .workout,
              !Task.isCancelled else { return }
        if tab == .today, withAnimation(Theme.spring, { model.beginUnlogged() }) { return }
        if tab == .today, KeptEdit.before(model) != nil || DayEditorTarget.before(model) != nil {
            tab = .history
            return
        }
        if let goal = Unsaved.value(.goal, as: KeptGoal.self), model.progressExercises.contains(where: { $0.key == goal.key }) {
            if tab == .today { tab = .progress }
            let page = tab
            await Unsaved.settled()
            guard tab == page, !CardStack.isUp, !Task.isCancelled else { return }
            progressExercise = goal.name
            return
        }
        let host = Unsaved.value(.cardio, as: KeptCardio.self)?.host
        guard host != nil || Unsaved.has(.hold) else { return }
        await Unsaved.settled()
        guard !CardStack.isUp, !Task.isCancelled else { return }
        if case let .classLog(name)? = host {
            if tab == .today { model.classToLog = ClassToLog(name: name) }
        } else if host == .card || Unsaved.has(.hold) {
            logsCardio = true
        }
    }

    /// The exercise whose progress card is drawn over the whole app, above the tab bar. Nil hides it.
    var progressExercise: String?
    /// The cardio card over the whole app, on whatever tab is showing: asked for from the Home Screen icon.
    var logsCardio = false

    /// `dossier://today`, `dossier://start`, `dossier://history`, `dossier://progress`,
    /// `dossier://cardio`, `dossier://settings`. Unknown links are ignored.
    func open(_ url: URL) {
        guard url.scheme == "dossier" else { return }
        leaveTour()
        switch url.host() ?? "" {
        case "start": startWorkout()
        case "today": tab = .today
        case "workout": startWorkout()
        case "history": tab = .history
        case "progress": tab = .progress
        case "cardio": logCardio()
        case "settings": tab = .settings
        default: break
        }
    }

    /// An exercise tapped in the iPhone's search: its chart, over whatever is on screen.
    func openFound(_ key: String) {
        leaveTour()
        search?.cancel()
        search = Task { @MainActor in
            await LaunchGate.opened()
            let model = self.model
            guard model.prefs.setupDone, !model.hasUnreadFiles, !Task.isCancelled else { return }
            // Combined with another one, renamed or deleted since the iPhone was told: the list of them all.
            guard let name = model.progressExercises.first(where: { $0.key == model.key(key) })?.name else {
                tab = .progress
                return
            }
            // A chart already open turns into this one. Any other card goes first; one with something to lose asks, and
            // is waited for.
            if progressExercise == nil {
                var asked = 0
                for _ in 0..<80 where CardStack.isUp {
                    if CardStack.count != asked {
                        asked = CardStack.count
                        NotificationCenter.default.post(name: .closeTopCard, object: nil)
                    }
                    try? await Task.sleep(for: .milliseconds(250))
                    if Task.isCancelled { return }
                }
                guard !CardStack.isUp else { return }
            }
            progressExercise = name
        }
    }
    @ObservationIgnored private var search: Task<Void, Never>?

    /// Today, in the workout: back into it when one is going, otherwise start the day Home suggests. After Finish
    /// it only shows Today (Home has Keep going).
    func startWorkout() {
        leaveTour()
        let model = self.model
        // The app may still hold yesterday: a widget's link can arrive before the app has picked up the new day.
        model.wakeIfDayChanged()
        // A workout is going: straight to it. Passing through Today counted as leaving it, which ended a workout
        // with nothing logged yet.
        if model.prefs.setupDone, model.sessionActive {
            withAnimation(Theme.spring) { model.atHome = false }
            return
        }
        tab = .today
        guard model.prefs.setupDone, model.logProblem == nil else { return }
        if !model.today.started, let day = model.selectedChoice {
            // A class is logged once it is over, and cardio from its card on Today: neither starts a workout.
            if isActivityDay(day.name), model.plan(for: day).isEmpty {
                if classActivity(day.name) != nil { model.classToLog = ClassToLog(name: day.name) }
                return
            }
            withAnimation(Theme.spring) { model.begin(day.name) }
        }
    }

    /// The cardio card, once the app is on screen. Left on the tab it is on: a workout going on stays open under it.
    private func logCardio() {
        LaunchGate.onceOpen { [weak self] in
            guard let self, self.model.prefs.setupDone, self.model.logProblem == nil else { return }
            self.progressExercise = nil
            self.logsCardio = true
        }
    }

    /// Something outside the app asks for a place in it: the walkthrough makes way.
    func leaveTour() {
        if sample == nil { Walkthrough.shared.end() }
    }

    /// A Home Screen quick action (long press on the icon); its type is the link's host ("start", "history", ...).
    func perform(_ item: UIApplicationShortcutItem) {
        if let url = URL(string: "dossier://" + item.type) { open(url) }
    }
}

// MARK: - Home Screen quick actions

/// Hands quick actions to `AppRoute`, both on a cold launch and when the app was already running. The items are
/// `QuickActions`.
final class AppDelegate: NSObject, UIApplicationDelegate {
    /// The watch link starts here, not in the scene, because a tap on the Apple Watch can launch the app in the
    /// background with no window.
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        WatchLink.shared.attach(AppModel.shared)
        // Started out of sight, by the Watch or the Lock Screen: after an update that can be before the first opening, and
        // the picture that one starts with is painted in time. Asked a moment later: here every launch says background.
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            guard application.applicationState == .background, application.isProtectedDataAvailable else { return }
            LaunchPicture.follow(AppModel.shared.prefs.appearance, phoneIsLight: nil)
        }
        return true
    }

    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if let item = options.shortcutItem {
            // Wait for the model and views to exist before moving.
            Task { @MainActor in AppRoute.shared.perform(item) }
        }
        let config = UISceneConfiguration(name: nil, sessionRole: session.role)
        config.delegateClass = QuickActionSceneDelegate.self
        return config
    }

    /// Portrait and landscape, except while setup or the walkthrough holds portrait (`OrientationLock`).
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?)
        -> UIInterfaceOrientationMask {
        OrientationLock.mask(for: window)
    }
}

final class QuickActionSceneDelegate: NSObject, UIWindowSceneDelegate {
    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        Task { @MainActor in
            AppRoute.shared.perform(shortcutItem)
            completionHandler(true)
        }
    }
}

// MARK: - Shortcuts app (and Siri, Spotlight, the Action button)

struct StartWorkoutIntent: AppIntent {
    static var title: LocalizedStringResource = "Start workout"
    static var description = IntentDescription("Opens Dossier on today’s workout, starting the suggested day.")
    static var openAppWhenRun = true
    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        AppRoute.shared.startWorkout()
        return .result()
    }
}

struct OpenHistoryIntent: AppIntent {
    static var title: LocalizedStringResource = "Open history"
    static var description = IntentDescription("Opens Dossier on the workout calendar.")
    static var openAppWhenRun = true
    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        AppRoute.shared.leaveTour()
        AppRoute.shared.tab = .history
        return .result()
    }
}

struct OpenProgressIntent: AppIntent {
    static var title: LocalizedStringResource = "Open progress"
    static var description = IntentDescription("Opens Dossier on your progress charts.")
    static var openAppWhenRun = true
    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        AppRoute.shared.leaveTour()
        AppRoute.shared.tab = .progress
        return .result()
    }
}

/// Ready-made in the Shortcuts app with no setup, so each can be added to the Home Screen as its own icon
/// (Shortcuts > Dossier Tap > long press > Add to Home Screen).
struct DossierShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartWorkoutIntent(),
                    phrases: ["Start a workout in \(.applicationName)", "Start my \(.applicationName) workout"],
                    shortTitle: "Start workout",
                    systemImageName: "figure.strengthtraining.traditional")
        AppShortcut(intent: SayLogSetIntent(),
                    phrases: ["Log my set in \(.applicationName)", "Log a set in \(.applicationName)",
                              "Log set in \(.applicationName)"],
                    shortTitle: "Log set",
                    systemImageName: "checkmark.circle")
        AppShortcut(intent: SayUndoSetIntent(),
                    phrases: ["Undo my set in \(.applicationName)", "Undo my last set in \(.applicationName)",
                              "Undo set in \(.applicationName)"],
                    shortTitle: "Undo set",
                    systemImageName: "arrow.uturn.backward")
        AppShortcut(intent: OpenHistoryIntent(),
                    phrases: ["Open my \(.applicationName) history"],
                    shortTitle: "History",
                    systemImageName: "calendar")
        AppShortcut(intent: OpenProgressIntent(),
                    phrases: ["Show my \(.applicationName) progress"],
                    shortTitle: "Progress",
                    systemImageName: "chart.line.uptrend.xyaxis")
    }
}
