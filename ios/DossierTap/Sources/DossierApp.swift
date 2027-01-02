import CoreSpotlight
import DossierCore
import SwiftUI
import UIKit.UIGestureRecognizerSubclass

@main
struct DossierApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        Keypad.watch()
        UIScrollView.appearance().showsVerticalScrollIndicator = false
        // The recap always shows set details now; the old layout choice is gone.
        UserDefaults.standard.removeObject(forKey: "home.recapLayout")
        OneRMCalculator.startOnAuto()
    }
    @StateObject private var model = AppModel.shared
    private let route = AppRoute.shared
    @Environment(\.scenePhase) private var scenePhase
    /// The app has been on screen since it launched.
    @State private var opened = false

    private var scheme: ColorScheme? {
        switch model.prefs.appearance {
        case "light": return .light
        case "system": return nil
        default: return .dark
        }
    }

    /// The iPhone's own look, whatever the app's is. Nil in the background.
    @MainActor private static var phoneIsLight: Bool? {
        guard UIApplication.shared.applicationState != .background,
              let scene = UIApplication.shared.connectedScenes.first(where: { $0 is UIWindowScene }) as? UIWindowScene
        else { return nil }
        return scene.traitCollection.userInterfaceStyle == .light
    }

    var body: some Scene {
        WindowGroup {
            AppRoot()
                .scrollIndicators(.hidden, axes: .vertical)
                .environmentObject(model)
                .tint(Theme.text)
                // Dark by default, like Apple's Fitness app; Light or the system setting in Settings > Appearance.
                .preferredColorScheme(scheme)
                // Widgets link in with dossier:// (see AppRoute).
                .onOpenURL { route.open($0) }
                // An exercise tapped in the iPhone's search (see PhoneSearch).
                .onContinueUserActivity(CSSearchableItemActionType) { found in
                    if let key = found.userInfo?[CSSearchableItemActivityIdentifier] as? String { route.openFound(key) }
                }
                .task {
                    // The rest's end as a local notification, so it still buzzes with the screen off.
                    RestNotifications.observe(model)
                    WidgetPublisher.shared.attach(model)
                    PhoneSearch.shared.attach(model)
                    await LiveWorkoutController.shared.attach(model)
                }
        }
        // The picture iOS opens the icon with keeps to the look picked here.
        .onChange(of: model.prefs.appearance) { _, look in LaunchPicture.follow(look, phoneIsLight: Self.phoneIsLight) }
        .onChange(of: scenePhase) { old, phase in
            // Behind the system's picture of the app, so it opens on Today and never turns to it in view.
            if old == .background {
                model.showForgotten()
                OneRMCalculator.startOnAuto()
            }
            // Write the log out as soon as the app leaves the foreground; pick up a new day on return.
            Disk.waits = phase != .active
            if phase != .active {
                model.saveNow()
                model.keepUnlogged(typing: Unsaved.isOverWorkout)
                WidgetPublisher.shared.publish(model)
            }
            // iOS may have drawn new ones since: after an update, or for another size of the screen.
            if phase == .background { LaunchPicture.follow(model.prefs.appearance, phoneIsLight: nil) }
            if phase == .active {
                // Back in the app on a new day: the old one gives way to it, never swapped in one frame. Not on
                // launch, where there is nothing on screen to change.
                withAnimation(opened ? Theme.spring : nil) { model.wake() }
                opened = true
                RestNotifications.appOpened(model)
                Task {
                    // Both read files, so not while the app comes up.
                    await LaunchGate.calm()
                    LaunchPicture.follow(model.prefs.appearance, phoneIsLight: Self.phoneIsLight)
                    PlaceFinder.shared.look(model)
                    NoteInbox.takeIn(model)
                }
                Task {
                    await HealthSync.shared.refreshRecorded()
                    await HealthSync.shared.fillClasses()
                }
            }
        }
    }
}

/// The whole app on the user's own log, or on the walkthrough's sample while that runs. A new identity for each, so no
/// screen ever carries anything over from one to the other, nor from one topic's sample to the next.
private struct AppRoot: View {
    @EnvironmentObject private var own: AppModel

    var body: some View {
        let tour = Walkthrough.shared
        let model = tour.sample ?? own
        RootView(launching: !tour.hasRun)
            .id(ObjectIdentifier(model))
            .sharing(model)
            .environment(model.route)
    }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(AppRoute.self) private var route
    /// The app was only just opened: nothing comes up by itself yet.
    @State private var launching: Bool
    @Environment(\.colorScheme) private var colorScheme
    @State private var showSummary = false
    /// The lifting basics may open: what was on screen before has gone.
    @State private var basicsReady = false
    @State private var celebrateSummary = true
    /// The workout as it looked when Finish was tapped.
    @State private var finishedScreen: UIView?
    /// What Finish does, once the summary is on its way.
    @State private var finishing: CardChange?
    @State private var shakeDraft: ShakeDraft?
    /// A closed iPhone Duo: the tabs stand beside the page, so nothing floats over its bottom edge.
    @State private var tabsBeside = false
    @State private var showSaveProblem = false
    /// "I need your feedback" is up.
    @State private var asksFeedback = false

    init(launching: Bool) { _launching = State(initialValue: launching) }

    var body: some View {
        ZStack {
            if model.showWelcome {
                SetupFlow()
                    .transition(Theme.slide(.leading))
            } else {
                // Every device uses the phone's tabs and paging, iPad and a foldable's inner screen included, so
                // opening the phone or resizing a window changes the layout inside each tab, never where things live.
                PhonePages(sessionActive: model.sessionActive, covered: finishedScreen != nil, today: { phoneToday }, workout: { phoneWorkout })
                    // Up to the top of the screen, like a UIKit root, so UIKit hands the status bar's inset to the
                    // pages itself. Laid out below the status bar instead, every pushed screen jumped when its slide
                    // landed: one frame drawn 62 pt too high, then settled 10 pt lower than it slid in (build 23,
                    // measured frame by frame). Include the side safe areas too. UIKit can then place the tabs
                    // beside the camera when the window has vertical controls and inset the pages itself.
                    // With no tab bar under them, the pages run to the bottom of the screen too: cut at the home
                    // indicator's strip, a list ended in a line through a row above an empty black band.
                    .ignoresSafeArea(.container, edges: [.top, .horizontal])
                    // The pages make their own room for the keypad. Making it here too shortened the whole tab
                    // controller in one frame: the tab bar jumped to mid-screen behind every card with a number pad.
                    // Both together at the bottom: taken one by one, a keypad put the home indicator's strip back
                    // and the tabs beside the page rose with it.
                    .ignoresSafeArea(tabsBeside ? .all : .keyboard, edges: .bottom)
            }

            // Finish switches tabs at once: the workout stays in view until the summary has slid over it.
            if let finishedScreen {
                ScreenPicture(picture: finishedScreen)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    // Down behind the summary, which covers all but a dimmed strip of it.
                    .transition(Theme.slide(.bottom))
            }
        }
        .background { KeepsFullRate() }
        .modifier(OpensGate(launching: $launching))
        // Only the narrow outer screen: open, the two halves of a page fade out at their own bottom edges.
        .onGeometryChange(for: Bool.self) {
            $0.safeAreaInsets.leading + $0.safeAreaInsets.trailing > 0 && $0.size.width < 500
        } action: { tabsBeside = $0 }
        .animation(Theme.spring, value: model.showWelcome)
        // The chart of the exercise on screen, over the whole app like every other card.
        .cardCover(item: Binding(get: { route.progressExercise.map(ProgressCardTarget.init) },
                                 set: { if $0 == nil { route.progressExercise = nil } }),
                   swipeAnywhere: false) { target in
            WorkoutProgressCard(name: target.name)
                .sharing(model)
        }
        .cardCover(isPresented: Bindable(route).logsCardio, tall: true) {
            CardioCard { entry in
                withAnimation(Theme.spring) { model.logCardio(entry) }
                route.logsCardio = false
            }
            .environmentObject(model)
        }
        // The guided walkthrough, once, over the app it is about.
        .task(id: tourIsDue) {
            guard tourIsDue else { return }
            // Today stands for a moment once setup has given way to it.
            await LaunchGate.opened()
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { Walkthrough.shared.begin(model) }
        }
        // Brand new lifters: the lifting basics once, right after the walkthrough, or once setup has gone.
        .task(id: basicsAreDue) {
            basicsReady = false
            guard basicsAreDue else { return }
            await LaunchGate.opened()
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { basicsReady = true }
        }
        .cardCover(isPresented: Binding(
            get: { basicsAreDue && basicsReady },
            set: { if !$0 { model.finishBeginnerIntro() } }
        ), tall: true) {
            BeginnerTipsView(doneTitle: "Start lifting", onDone: { model.finishBeginnerIntro() })
        }
        .modifier(AsksFeedback(due: feedbackIsDue, up: $asksFeedback))
        .cardCover(isPresented: $showSummary, tall: true, backdropOpacity: colorScheme == .dark ? 1 : 0.12,
                   // The summary covers the workout's picture now, and closing the summary shows Today. By a clock
                   // from the tap, a slow phone took the picture away first and showed Today before the summary.
                   onOpened: { withAnimation(Theme.pop) { finishedScreen = nil } }, underWay: { finishing?.run() }) {
            SummarySheet(celebrate: celebrateSummary)
                .environmentObject(model)
        }
        // Closed straight away: Today shows behind it, never the workout again.
        .onChange(of: showSummary) { _, up in
            guard !up else { return }
            finishing?.run()
            finishing = nil
            finishedScreen = nil
            // Every exercise was deleted on the summary.
            withAnimation(Theme.spring) { _ = model.endIfNothingLeft() }
        }
        .overlay(alignment: .top) {
            if model.saveBlocked == nil, let error = model.saveError ?? model.storageNote {
                ProblemNote(problem: error) { model.dismissProblem() }
                    .padding(.top, 8)
                    // Past the status bar too.
                    .transition(Theme.transition(.move(edge: .top).combined(with: .offset(y: -80))))
            }
        }
        .animation(Theme.spring, value: model.saveError)
        // Today and the Workout tab hold the whole card. On the others a message over the tabs opens it.
        .overlay(alignment: .bottom) {
            let shown = model.saveBlocked != nil && route.tab != .today && !model.inWorkout
            GeometryReader { page in
                let end = page.frame(in: .global).maxY
                ZStack(alignment: .bottom) {
                    Color.clear.allowsHitTesting(false)
                    if shown, let why = model.saveBlocked {
                        Button(SaveProblemCard.title(why)) { showSaveProblem = true }
                            .buttonStyle(.glassCapsule)
                            .padding(.bottom, end - min(end, TabBarEdge.top ?? end) + 12)
                            .accessibilityHint("Shows what you can do")
                            .transition(Theme.rise)
                    }
                }
            }
            .animation(Theme.spring, value: shown)
        }
        .onChange(of: model.saveBlocked) { _, why in
            if let why { AccessibilityNotification.Announcement(SaveProblemCard.title(why)).post() }
        }
        .cardCover(isPresented: $showSaveProblem) {
            SaveProblemSheet().environmentObject(model)
        }
        .overlay {
            // Covers everything: nothing can be logged until the log on disk is safe.
            if let problem = model.logProblem {
                LogProblemView(problem: problem)
                    .transition(Theme.rise)
            }
        }
        .animation(Theme.spring, value: model.logProblem)
        // The save error is a message VoiceOver users would otherwise never hear.
        .onChange(of: model.saveError) { _, error in
            if let error { AccessibilityNotification.Announcement(error.spoken).post() }
        }
        .animation(Theme.spring, value: model.storageNote)
        .onChange(of: model.storageNote) { _, note in
            if let note { AccessibilityNotification.Announcement(note.spoken).post() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .dossierStorageProblem)) { _ in
            // The sample has no files: a message is about the user's own, and waits for their screens.
            if !model.isSample { model.showStorageProblems() }
        }
        .onChange(of: showSummary) { _, up in if !up { Walkthrough.shared.note(.closedSummary) } }
        // The date can change with the app open (midnight, a new time zone): pick up the new day straight away.
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            withAnimation(Theme.spring) { model.wake() }
        }
        // Setup and the walkthrough are laid out for portrait only: the phone holds portrait while one is up.
        .onChange(of: holdsPortrait, initial: true) { _, hold in OrientationLock.set(portraitOnly: hold) }
        .onAppear {
            // Anything reported while the stores loaded, before this view could listen.
            if !model.isSample { model.showStorageProblems() }
            WindowControls.clear()
            ShakeCapture.install()
            ShakeCapture.enabled = model.prefs.shakeToReport
        }
        .onReceive(NotificationCenter.default.publisher(for: .dossierShake)) { note in
            guard model.prefs.shakeToReport, shakeDraft == nil, let image = note.object as? UIImage else { return }
            let draft = ShakeDraft(image: image, context: ShakeContext.describe(model: model, route: route), when: Date())
            // Under the walkthrough's window the report would open unseen.
            guard !Walkthrough.shared.isRunning else { return }
            guard asksFeedback else { shakeDraft = draft; return }
            // That card asks for a shake, so one made right there opens the report, once the card is out of its way.
            asksFeedback = false
            Task {
                repeat { try? await Task.sleep(for: .milliseconds(100)) } while AsksFeedback.cardIsUp
                shakeDraft = draft
                model.setFeedbackDue(false)
            }
        }
        .cardCover(item: $shakeDraft, tall: true) { draft in
            ShakeReportSheet(draft: draft)
                .environmentObject(model)
        }
        .modifier(AgeCheck(ready: !launching && !model.isSample))
        // What was being filled in when iOS closed the app.
        .task { await route.reopen() }
        .qaCooldownHook()
        #if DEBUG
        // Simulator QA: a simulator has no motion sensor, so this opens the report sheet a shake would.
        .task {
            guard ProcessInfo.processInfo.arguments.contains("-qaShake") else { return }
            try? await Task.sleep(for: .seconds(2))
            guard let window = ShakeCapture.keyWindow() else { return }
            NotificationCenter.default.post(name: .dossierShake, object: ShakeCapture.image(of: window))
        }
        // Simulator QA (tools/SummaryQA): opens the finish summary for today's logged workout, already settled.
        .task {
            guard ProcessInfo.processInfo.arguments.contains("-qaSummary") else { return }
            try? await Task.sleep(for: .seconds(1))
            celebrateSummary = false
            showSummary = true
        }
        // Simulator QA (tools/PlanIconQA): History open on the next suggested workout day.
        .task {
            guard ProcessInfo.processInfo.arguments.contains("-qaPlanIcon") else { return }
            try? await Task.sleep(for: .seconds(1))
            let today = model.todayDate
            let days = model.suggestedDayTypes(through: today.adding(days: 10))
            let day = days.filter { $0.key > today && !isRestDay($0.value) }.keys.min() ?? today.adding(days: 1)
            route.openDay(day)
        }
        #endif
    }

    private var holdsPortrait: Bool {
        model.showWelcome || model.showTutorial || model.showBeginnerIntro || Walkthrough.shared.isRunning
    }

    private var basicsAreDue: Bool {
        model.showBeginnerIntro && !Walkthrough.shared.isRunning && !launching && model.logProblem == nil
    }

    private var feedbackIsDue: Bool {
        model.prefs.feedbackDue && model.workoutFinished && route.tab == .today && !showSummary && !launching
            && !model.isSample && !Walkthrough.shared.isRunning && !basicsAreDue && shakeDraft == nil
            && model.logProblem == nil && model.saveBlocked == nil
    }

    private var tourIsDue: Bool { model.showTutorial && !model.isSample && !launching && !model.hasUnreadFiles }

    /// The summary sets out first. Today laid out anew under it, the log read for it and its own page took their time
    /// before anything moved.
    private func finishWorkout(at end: Date? = nil) {
        guard !showSummary else { return }
        // Settings > Today's workout > Summary after Finish. Off: Finish lands straight on Today.
        guard model.prefs.showSummary, model.finishCompletes else {
            _ = model.finish(at: end)
            return
        }
        finishing = CardChange { if !model.finish(at: end) { showSummary = false } }
        finishedScreen = ScreenPicture.take()
        celebrateSummary = true
        showSummary = true
    }

    /// Today tab: always Home. During a session Home shows what is in progress and Back to workout.
    private var phoneToday: some View {
        NavigationStack {
            HomeView { finishWorkout(at: $0) }
                .staysPutBehindCards()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(Theme.background)
        }
    }

    /// Workout tab: exists only while a session is underway. The tab bar stays visible.
    private var phoneWorkout: some View {
        NavigationStack {
            WorkoutView(onFinish: { finishWorkout() })
                .readsSideBars()
                .staysPutBehindCards()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(Theme.background)
        }
    }
}

/// Resolve bounds at touch-down. Moving a page never publishes geometry changes.
private final class DragRegion: UIView {
    static let regions = NSHashTable<DragRegion>.weakObjects()
    /// Only drags toward the left are kept from the pager (a row that swipes left); rightward ones still page.
    var leftwardOnly = false
    /// A region in a hidden or transparent ancestor (a view on its way out) must not reserve touches.
    var isHiddenOnScreen: Bool {
        var view: UIView? = self
        while let current = view {
            if current.isHidden || current.alpha < 0.01 { return true }
            view = current.superview
        }
        return false
    }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { Self.regions.add(self) }
        else { Self.regions.remove(self) }
    }
}

private struct ReservedDrag: UIViewRepresentable {
    var leftwardOnly = false
    func makeUIView(context: Context) -> DragRegion {
        let view = DragRegion()
        view.leftwardOnly = leftwardOnly
        view.isUserInteractionEnabled = false
        return view
    }
    func updateUIView(_ view: DragRegion, context: Context) {}
}

extension View {
    func reservesHorizontalDrag() -> some View { background { ReservedDrag() } }
    /// Keeps leftward drags from the tab pager; a drag to the right still changes tabs.
    func reservesLeftwardDrag(_ on: Bool = true) -> some View {
        background { if on { ReservedDrag(leftwardOnly: true) } }
    }
}

/// Re-renders its page when the session starts or ends, without rebuilding the hosting controller.
private struct PageHost<Content: View>: View {
    @EnvironmentObject private var model: AppModel
    let content: () -> Content

    var body: some View {
        let _ = model.sessionActive
        content()
    }
}

/// On a turned iPhone a page draws nothing below its bottom edge (just above the tab bar, see
/// `PhoneTabs.fitPagesAboveBar`): a list stops at the bar instead of scrolling on under it. Cards are full-screen
/// covers, not part of the page, so they still reach the bottom.
private struct ClearOfTabBar: ViewModifier {
    @Environment(\.verticalSizeClass) private var vSize

    func body(content: Content) -> some View {
        content.clipShape(AboveBottom(on: vSize == .compact))
    }

    /// The view's own rect, open far past every edge but the bottom.
    private struct AboveBottom: Shape {
        let on: Bool
        func path(in rect: CGRect) -> Path {
            let far: CGFloat = 4000
            return Path(CGRect(x: rect.minX - far, y: rect.minY - far, width: rect.width + far * 2,
                               height: rect.height + far + (on ? 0 : far)))
        }
    }
}

/// Every page is cut where the home indicator's strip begins, below the floating tab bar: a list scrolling there
/// ended in a hard line through a row. It dissolves into the page over the last points above that cut instead.
private struct SoftPageEnd: ViewModifier {
    private let height: CGFloat = 28

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            // The overlay's own bottom is the safe area's (the tab bar's top): reach down to the page's real end.
            GeometryReader { proxy in
                LinearGradient(colors: [Theme.background.opacity(0), Theme.background], startPoint: .top, endPoint: .bottom)
                    .frame(width: proxy.size.width, height: height)
                    .offset(y: proxy.safeAreaInsets.bottom - height)
                    // An open Duo's tabs stand at the side: its page ends just under the buttons, which stay clear.
                    .opacity(proxy.safeAreaInsets.bottom > 0 ? 1 : 0)
            }
            .frame(height: 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// A controller entering from offscreen temporarily loses its side safe area.
/// Hold that space during the slide so the page doesn't reflow on landing.
private protocol SteadySides: UIViewController {
    func holdSides()
    /// Nil on the Workout page.
    var life: PageLife? { get }
    /// The page as it was when it was last left.
    var look: PageLook? { get set }
}

/// A picture of a page that was left. Tapped again, the page slides in as this at once: the page itself, back in the
/// window, takes several frames to be laid out (up to 97 ms on an iPhone 16 Pro) and takes over as soon as it is.
@MainActor private struct PageLook {
    let view: UIView
    private let style: UIUserInterfaceStyle
    private let news: Int?
    private let workout: WorkoutMark?

    /// `workout`: what the Workout page showed.
    init?(_ page: SteadySides, workout: WorkoutMark? = nil) {
        guard let shown = page.viewIfLoaded, shown.window != nil,
              let view = shown.snapshotView(afterScreenUpdates: false) else { return nil }
        self.view = view
        style = shown.traitCollection.userInterfaceStyle
        news = page.life?.mark
        self.workout = workout
    }

    /// Of a page that is laid out behind the one on screen. Nil if nothing came out: an empty page must never slide in.
    init?(filming page: SteadySides, workout: WorkoutMark? = nil) {
        guard let shown = page.viewIfLoaded, shown.window != nil else { return nil }
        var drawn = false
        let image = UIGraphicsImageRenderer(bounds: shown.bounds, format: .preferred()).image { _ in
            drawn = shown.drawHierarchy(in: shown.bounds, afterScreenUpdates: true)
        }
        guard drawn, let picture = image.cgImage, !Self.isEmpty(picture) else { return nil }
        view = UIImageView(image: image)
        style = shown.traitCollection.userInterfaceStyle
        news = nil
        self.workout = workout
    }

    /// One color all over.
    private static func isEmpty(_ picture: CGImage) -> Bool {
        let (width, height) = (16, 32)
        var gray = [UInt8](repeating: 0, count: width * height)
        let made = gray.withUnsafeMutableBytes { bytes -> Bool in
            guard let small = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                        bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                        bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            small.interpolationQuality = .medium
            small.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard made, let least = gray.min(), let most = gray.max() else { return true }
        return most - least < 12
    }

    /// Still fits. `exactly`: and nothing it shows has changed since.
    func fits(_ size: CGSize, _ traits: UITraitCollection, exactly page: SteadySides?) -> Bool {
        view.bounds.size == size && style == traits.userInterfaceStyle && (page.map { $0.life?.mark == news } ?? true)
    }

    /// The same for the Workout page, which may have been made anew since.
    func fits(_ size: CGSize, _ traits: UITraitCollection, workout now: WorkoutMark?) -> Bool {
        workout != nil && workout == now && fits(size, traits, exactly: nil)
    }
}

/// Differs once the Workout page would look different. (Comparing a log with itself costs nothing.)
private struct WorkoutMark: Equatable {
    let text: String
    let exercise: String?
}

private final class PageController<Content: View>: UIHostingController<Content>, SteadySides {
    /// Nil on the Workout page, which only exists while it is needed.
    var life: PageLife?
    var look: PageLook?

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        life?.show(true)
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        // Behind a full screen it is still the page the user comes back to.
        if tabBarController?.selectedViewController !== self { life?.show(false) }
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        holdSides()
        (tabBarController as? PhoneTabs)?.holdBottom(of: self)
    }

    func holdSides() {
        guard isViewLoaded, let host = tabBarController as? PhoneTabs else { return }
        let inset = host.pageSides
        var extra = additionalSafeAreaInsets
        let now = view.safeAreaInsets
        extra.left = max(0, (inset.left - now.left + extra.left).rounded())
        extra.right = max(0, (inset.right - now.right + extra.right).rounded())
        if extra != additionalSafeAreaInsets { additionalSafeAreaInsets = extra }
    }
}

private struct PhonePages<Today: View, Workout: View>: UIViewControllerRepresentable {
    @Environment(AppRoute.self) private var route
    @EnvironmentObject private var model: AppModel
    let sessionActive: Bool
    /// The workout's picture is over the tabs (Finish with its summary).
    let covered: Bool
    @ViewBuilder let today: () -> Today
    @ViewBuilder let workout: () -> Workout

    private static func dressed<V: View>(_ view: V, _ tab: AppTab, _ model: AppModel, _ route: AppRoute,
                                         life: PageLife?) -> some View {
        view
            // No dark band at the top of any page: bars float as glass items over the content.
            .scrollEdgeEffectHidden(true, for: .top)
            .modifier(SoftPageEnd())
            .modifier(ClearOfTabBar())
            // Over the page and its soft end, under the tab bar.
            .modifier(PlanOnPage(tab: tab))
            .tint(Theme.text).scrollIndicators(.hidden, axes: .vertical)
            .sharing(model, life: life).environment(route)
            .background { KeepsFullRate() }
    }

    private func host<V: View>(_ view: V, _ tab: AppTab, _ title: String, _ icon: String) -> UIViewController {
        let life = tab == .workout ? nil : PageLife(model, shown: tab == .today)
        let page = PageController(rootView: Self.dressed(view, tab, model, route, life: life))
        page.life = life
        page.tabBarItem = UITabBarItem(title: title, image: UIImage(systemName: icon), tag: 0)
        page.tabBarItem.accessibilityIdentifier = "tab.\(tab.rawValue)"
        return page
    }

    func makeUIViewController(context: Context) -> PhoneTabs {
        let tabs = PhoneTabs()
        tabs.route = route
        tabs.prepareContent = { [weak model] in
            model?.warmSoon(after: .zero)
        }
        tabs.endUntouched = { [weak model] in
            guard let model, model.sessionProvisional else { return false }
            model.leftWorkoutTab()
            return !model.sessionActive
        }
        tabs.workoutNow = { [weak model] in
            guard let model, model.sessionActive || model.resumesHere else { return nil }
            return WorkoutMark(text: model.text, exercise: model.current)
        }
        route.leadIn = { [weak tabs] opening, change in
            if let tabs { tabs.openWorkout(opening, change) } else { change() }
        }
        route.openingChanged = { [weak tabs] in tabs?.rehearseSoon() }
        tabs.rehearsal = { [weak model] in
            guard let model, !model.isSample, !model.hasUnreadFiles, !model.isStaged else { return nil }
            return AppModel(rehearsing: model)
        }
        tabs.stagePage = { [workout] copy in
            PageController(rootView: Self.dressed(PageHost(content: workout), .workout, copy, copy.route, life: nil))
        }
        tabs.makeWorkout = { [workout] in
            host(PageHost(content: workout), .workout, RestTab.title, RestTab.symbol)
        }
        tabs.install([
            (.today, host(PageHost(content: today), .today, "Today", "house")),
            (.history, host(HistoryScreen(initialModel: model), .history, "History", "calendar")),
            (.progress, host(ProgressScreen(), .progress, "Progress", "chart.line.uptrend.xyaxis")),
            (.settings, host(SettingsScreen(), .settings, "Settings", "gearshape"))
        ])
        tabs.delegate = tabs
        return tabs
    }

    func updateUIViewController(_ tabs: PhoneTabs, context: Context) {
        tabs.covered = covered
        // Kept as it was while the workout went on: Finish and Discard change it before the page has gone.
        if sessionActive { tabs.workoutSeen = WorkoutMark(text: model.text, exercise: model.current) }
        tabs.setWorkout(sessionActive)
        tabs.show(route.tab)
        let rest = RestTab.Rest(ends: model.restEnds, total: model.restTotal, overSince: model.restOverSince)
        let counts = route.tab != .workout && sessionActive && (rest.ends != nil || rest.overSince != nil)
        tabs.showRest(counts ? rest : nil)
        tabs.rehearseSoon()
    }
}

/// Recognize short horizontal motion before a scroll view's normal pan threshold.
/// Keep tracking in window coordinates while the page moves beneath the finger.
private final class PageDrag: UIPanGestureRecognizer {
    private(set) var origin = CGPoint.zero

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if numberOfTouches == 0, let touch = touches.first {
            origin = touch.location(in: nil)
        }
        super.touchesBegan(touches, with: event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesMoved(touches, with: event)
        guard state == .possible, let touch = touches.first else { return }
        let point = touch.location(in: nil)
        let dx = abs(point.x - origin.x)
        let dy = abs(point.y - origin.y)
        guard max(dx, dy) >= 4 else { return }
        // Nothing but sideways: take it at once. Anything else gets until 10 pt (where a scroll view would start
        // anyway) to show which way it is going: a thumb about to scroll often drifts a few points across first, and
        // a quick flick often starts on a slant.
        if dx > dy * 3 { state = .began }
        else if max(dx, dy) >= 10 { state = dx > dy * PageDrag.slant ? .began : .failed }
    }

    /// How much more sideways than vertical a drag must be to page.
    static let slant: CGFloat = 1.4
}

/// Which gesture owns the current touch. A page drag claims it at recognition, so a control under the finger
/// (the exercise name, the workout name) never acts on a touch the pager already took.
/// Touched only on the main thread (gesture callbacks); plain statics so UIKit coordinators can use them.
enum PageGesture {
    static private(set) var lastActivity = Date.distantPast
    static private(set) var tracking = false
    static func began() { tracking = true; lastActivity = Date() }
    static func ended() { tracking = false; lastActivity = Date() }
    /// Holds in progress (a number being dragged, a row lifted, a button repeating). The pager never begins
    /// while one is, so a finger drifting sideways during a hold can't change tabs.
    static private(set) var holds = 0
    static func hold() { holds += 1 }
    static func release() { holds = max(0, holds - 1) }
    /// True while a page drag runs and briefly after it settles.
    static var ownsRecentTouch: Bool { tracking || Date().timeIntervalSince(lastActivity) < 0.35 }
}

/// UIKit owns both interactive and programmatic tab transitions. The route changes only on commit.
/// Pages: Today, Workout (only while a session is underway), History, Progress, Settings.
private final class PhoneTabs: UITabBarController, UITabBarControllerDelegate, UIGestureRecognizerDelegate {
    var route: AppRoute!
    var prepareContent: (() -> Void)?
    /// Builds the Workout page. Called once per session, so there is never more than one workout view.
    var makeWorkout: (() -> UIViewController)?
    /// Ends a workout with nothing logged as its tab is left; true when it did.
    var endUntouched: (() -> Bool)?
    /// What the workout is now, and what its page last showed.
    var workoutNow: (() -> WorkoutMark?)?
    var workoutSeen: WorkoutMark?
    private var fixed: [(AppTab, UIViewController)] = []
    private var workoutPage: UIViewController?
    /// The Workout page as it was when it went, for Continue.
    private var workoutLook: PageLook?
    /// Both pages on their way as pictures.
    private struct Lead {
        let holder: UIView
        let picture: UIView
        let start: CFTimeInterval
    }
    /// The one a button began (`openWorkout`), until the Workout page is there to take over.
    private var ahead: Lead?
    /// The page that button is on. Its picture is taken already.
    private weak var leftEarly: UIViewController?
    private var pendingWorkout: Bool?
    /// Nothing the bar does shows now: a picture of the workout is over it until the summary is up.
    var covered = false
    /// The workout is over and its item is about to leave the bar (see `removeWhenStill`).
    private var workoutLeaving = false
    private var pages: [AppTab] { (viewControllers ?? []).compactMap { self.tab(of: $0) } }
    private var transition: PageInteraction?
    private var direction = 0
    private var startIndex = 0
    private var typing = false
    private var settling = false
    /// The slide in flight, so a new swipe can land it at once instead of waiting for it.
    private weak var runningSlide: Slide?
    /// The first or last page while a finger pulls it past the end (it follows with resistance, then springs back).
    private weak var edgePage: UIView?
    /// The bar just gained or lost the Workout item. Selection waits one pass, so the bar has its new item
    /// positions before the selection moves across it.
    private var barChanging = false
    /// A tab was tapped while a released swipe was still landing: the tap, not the swipe, says where to go.
    private var tappedWhileLanding = false
    /// The current touch landed on a row that keeps leftward drags (`reservesLeftwardDrag`).
    private var leftReserved = false
    /// A tapped tab's slide. It plays outside UIKit's tab transition: UIKit ignores every touch until a
    /// non-interactive transition completes, so taps made during the old 0.3 s slide never reached the bar.
    private var tapSlide: TapSlide?
    /// When a tab last slid in, and its page was laid out.
    private var joinedAt: CFTimeInterval = -1
    /// Glides the pages the rest of the way after a slide was landed early (see `carry`).
    private var catchUp: UIViewPropertyAnimator?
    /// The window's own width class, last seen (see `updateTabTraits`).
    private var windowWidth: UIUserInterfaceSizeClass = .unspecified

    private let restTab = RestTab()

    /// The rest being counted, on the Workout item. Nil: the item as it always is.
    func showRest(_ rest: RestTab.Rest?) {
        guard let item = workoutPage?.tabBarItem else { return }
        restTab.busy = { [weak self] in
            guard let self else { return false }
            return self.tapSlide != nil || self.transition != nil || self.settling || self.barChanging
                || self.transitionCoordinator != nil || self.catchUp != nil
        }
        restTab.show(rest, on: item, in: tabBar)
    }

    func install(_ pages: [(AppTab, UIViewController)]) {
        fixed = pages
        viewControllers = pages.map(\.1)
    }

    private func tab(of page: UIViewController) -> AppTab? {
        if page === workoutPage { return .workout }
        return fixed.first { $0.1 === page }?.0
    }

    private func page(for tab: AppTab) -> UIViewController? {
        tab == .workout ? workoutPage : fixed.first { $0.0 == tab }?.1
    }

    /// Insert or remove the Workout tab without changing the selected page or rebuilding any other page. `now`: its
    /// item, already on its way out, leaves the bar with this call.
    func setWorkout(_ active: Bool, now: Bool = false) {
        guard active != (workoutPage != nil) else {
            // Taken up again before its item had left: it stays.
            pendingWorkout = nil
            workoutLeaving = false
            return
        }
        if workoutLeaving && !now { return }
        // Never change the page list under an interactive or settling transition: indexes would shift mid-swipe.
        guard transition == nil, !settling else { pendingWorkout = active; return }
        // Nor under a tapped tab's slide: apply it once the slide lands.
        if let running = transitionCoordinator {
            pendingWorkout = active
            afterLanding(running) { [weak self] in
                guard let self, let pending = self.pendingWorkout else { return }
                self.setWorkout(pending)
            }
            return
        }
        pendingWorkout = nil
        if !active, !now, !covered, let workoutPage, viewIfLoaded?.window != nil,
           selectedViewController === workoutPage || tapSlide != nil {
            // The page goes first, the item after it. Taken out under a moving selection, the item was gone in one
            // frame, the others jumped into its room, and the selection passed over History on its way to Today.
            workoutLeaving = true
            if selectedViewController === workoutPage, let today = page(for: .today) {
                // Finish and Discard land on Today, as if its tab was tapped.
                barChanging = true
                slide(to: today)
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.barChanging = false
                    if self.workoutLeaving, self.route.tab == .workout { self.route.tab = .today }
                }
            }
            removeWhenStill()
            return
        }
        workoutLeaving = false
        let selected = selectedViewController
        if active {
            guard let page = makeWorkout?() else { return }
            workoutPage = page
        } else {
            if let page = workoutPage as? SteadySides {
                // Made anew it stands at its top.
                let look = selected === page ? self.look(of: page) : page.look
                workoutLook = Self.atTop(page.view) ? look : nil
            }
            workoutPage = nil
        }
        var list = fixed.map(\.1)
        if let workoutPage { list.insert(workoutPage, at: 1) }
        let keeps = selected.map { page in list.contains { $0 === page } } ?? false
        // The Workout item grows into the bar and shrinks out of it with the system's own item animation while the
        // page on screen stays.
        let animated = keeps && viewIfLoaded?.window != nil && !UIAccessibility.isReduceMotionEnabled
        var staging: UIView?
        if active, keeps, route.tab == .workout, let workoutPage, viewIfLoaded?.window != nil {
            staging = stage(workoutPage)
        }
        setViewControllers(list, animated: animated)
        updateTabTraits()
        assert(pages.map(\.rawValue) == tabOrder(sessionActive: workoutPage != nil))
        if let selected, keeps {
            selectedViewController = selected
        } else {
            selectedIndex = 0
            if route.tab == .workout {
                // The session ended while Workout showed: Today is where it lands (the summary covers it).
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.workoutPage == nil, self.route.tab == .workout else { return }
                    self.route.tab = .today
                }
            }
        }
        if viewIfLoaded?.window != nil {
            // Give the bar its new item positions now, and move the selection on the next pass. Selecting Workout in
            // the same pass (Start) sent the selection to where the second item used to be, then back to the new one.
            tabBar.setNeedsLayout()
            tabBar.layoutIfNeeded()
            // An item that leaves while the selection stays put holds up nothing: a swipe can start in the same pass.
            barChanging = active || page(for: route.tab) !== selectedViewController
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.barChanging = false
                self.show(self.route.tab)
                staging?.removeFromSuperview()
            }
        }
        if active, viewIfLoaded?.window != nil {
            // Starting a workout invalidates the log indexes built at launch. Rebuilt once the slide to Workout has
            // landed, away from the main thread. The pages themselves were laid out here too, both at once, and the first
            // taps of the workout waited for them.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                guard let self, self.transition == nil, !self.settling, self.transitionCoordinator == nil else { return }
                self.prepareContent?()
            }
        }
    }

    /// Takes the Workout item out of the bar once the page and the selection stand still on another tab.
    private func removeWhenStill(after wait: TimeInterval = Slide.duration) {
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self, self.workoutLeaving else { return }
            let still = self.tapSlide == nil && !self.barChanging && self.transition == nil && !self.settling
                && self.transitionCoordinator == nil
            if still { self.setWorkout(false, now: true) } else { self.removeWhenStill(after: 0.04) }
        }
    }

    /// Builds and lays out the new Workout page behind the page on screen, before the bar changes. Built as its slide
    /// began, it held that up: the bar opened a gap for the fifth item, then everything stood still, then the page came.
    /// It stays there until the slide takes it.
    private func stage(_ page: UIViewController) -> UIView {
        let staging = UIView(frame: view.bounds)
        staging.isUserInteractionEnabled = false
        staging.accessibilityElementsHidden = true
        view.insertSubview(staging, at: 0)
        // The class `updateTabTraits` gives every page once it is in the list.
        if traitOverrides.contains(UITraitHorizontalSizeClass.self) { page.traitOverrides.horizontalSizeClass = .regular }
        page.loadViewIfNeeded()
        page.view.frame = staging.bounds
        staging.addSubview(page.view)
        page.view.layoutIfNeeded()
        return staging
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        // What shows beside a page pulled past the end.
        view.backgroundColor = .systemGroupedBackground
        let pan = PageDrag(target: self, action: #selector(track(_:)))
        pan.maximumNumberOfTouches = 1
        pan.delegate = self
        view.addGestureRecognizer(pan)
        // Turning the phone or an iPad: the pages fit above the bar again. (Width changes come through
        // `updateTabTraits`: this controller's own width class is held compact.)
        registerForTraitChanges([UITraitHorizontalSizeClass.self, UITraitVerticalSizeClass.self]) { (self: Self, _) in
            OrientationLock.refresh(self.view.window)
            self.view.setNeedsLayout()
            self.show(self.route.tab)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(backOnScreen),
                                               name: UIApplication.didBecomeActiveNotification, object: nil)
        for name in [UIResponder.keyboardWillShowNotification, UIResponder.keyboardWillHideNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(keyboard(_:)), name: name, object: nil)
        }
    }

    @objc private func backOnScreen() { rehearseSoon() }

    @objc private func keyboard(_ note: Notification) {
        // Turning or folding an iPhone Duo also says "will show", for a keyboard of no height with nobody typing, and
        // no "will hide" follows: the tabs went away and page swipes with them. Only a keyboard on screen counts.
        let end = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect ?? .zero
        typing = note.name == UIResponder.keyboardWillShowNotification && end.height > 0
        show(route.tab)
    }

    // MARK: Tab placement

    /// Keep the phone-style tabs on larger windows, including iPad, and let UIKit
    /// choose the physical edge. The content always receives the window's real traits.
    private func updateTabTraits() {
        guard isViewLoaded, let window = view.window else { return }
        let real = window.traitCollection.horizontalSizeClass
        guard real != .unspecified else { return }
        let wide = real == .regular
        if wide != traitOverrides.contains(UITraitHorizontalSizeClass.self) {
            if wide { traitOverrides.horizontalSizeClass = .compact } else { traitOverrides.remove(UITraitHorizontalSizeClass.self) }
        }
        for page in viewControllers ?? [] where wide != page.traitOverrides.contains(UITraitHorizontalSizeClass.self) {
            if wide { page.traitOverrides.horizontalSizeClass = .regular } else { page.traitOverrides.remove(UITraitHorizontalSizeClass.self) }
        }
        if real != windowWidth {
            // A foldable opened or closed, an iPad window resized.
            let first = windowWidth == .unspecified
            windowWidth = real
            if !first {
                OrientationLock.refresh(window)
                show(route.tab)
            }
        }
    }

    fileprivate var pageSides: UIEdgeInsets {
        viewIfLoaded?.safeAreaInsets ?? .zero
    }

    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        updateTabTraits()
        if let window = view.window { FullRate.install(in: window) }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updateTabTraits()
        fitPagesAboveBar()
        for page in viewControllers ?? [] { (page as? SteadySides)?.holdSides() }
    }

    /// A turned iPhone: every page ends just above the floating tab bar, so the bar never sits on a button, a tile
    /// or a row (Henry: "nothing should be overlapping"). UIKit's own bottom inset there covers only the home
    /// indicator, which left the workout's +/- buttons and the chart's period pills under the bar. Pages also clip at
    /// that edge (`clearOfTabBar`), so lists stop above the bar instead of scrolling under it.
    private func fitPagesAboveBar() {
        let pages = viewControllers ?? []
        let compact = traitCollection.verticalSizeClass == .compact
        guard compact, !isTabBarHidden, let shown = selectedViewController else {
            for page in pages {
                if heldBottom != nil, page === selectedViewController {
                    holdBottom(of: page)
                } else if page.additionalSafeAreaInsets.bottom != 0 {
                    page.additionalSafeAreaInsets.bottom = 0
                }
            }
            return
        }
        let barTop = tabBar.convert(tabBar.bounds, to: view).minY
        guard barTop > view.bounds.midY else { return }
        let need = view.bounds.maxY - barTop + 6
        let base = shown.view.safeAreaInsets.bottom - shown.additionalSafeAreaInsets.bottom
        let extra = max(0, (need - base).rounded())
        for page in pages where abs(page.additionalSafeAreaInsets.bottom - extra) > 0.5 {
            page.additionalSafeAreaInsets.bottom = extra
        }
    }

    /// Where the page on screen ends while the bar makes way for the keyboard: where it ended with the bar there. The bar
    /// takes its room at the end of the page with it, so a page scrolled to its very end slipped down by that much as
    /// its search opened, and stayed there once the bar was back. All of this happens behind the keyboard.
    private var heldBottom: CGFloat?

    fileprivate func holdBottom(of page: UIViewController) {
        guard let held = heldBottom, page === selectedViewController, page.viewIfLoaded?.window != nil else { return }
        // Turned, `fitPagesAboveBar` places the pages as soon as the bar is back.
        if !isTabBarHidden, traitCollection.verticalSizeClass == .compact {
            heldBottom = nil
            return
        }
        let base = page.view.safeAreaInsets.bottom - page.additionalSafeAreaInsets.bottom
        let missing = max(0, held - base)
        // The bar gives its room back a moment after it is asked to return.
        if !isTabBarHidden, missing < 0.5 { heldBottom = nil }
        if abs(page.additionalSafeAreaInsets.bottom - missing) > 0.01 { page.additionalSafeAreaInsets.bottom = missing }
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        heldBottom = nil
        // The pages' fit above the bar moves with the rotation.
        coordinator.animate(alongsideTransition: { _ in
            self.view.setNeedsLayout()
            self.view.layoutIfNeeded()
        })
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !prepared else { return }
        prepared = true
        // Building the History, Progress and Settings pages (and the log indexes behind them) blocks the main
        // thread for a moment. So it waits until the app is on screen, then goes one piece per run-loop turn so a
        // first scroll or tap is never held up long.
        LaunchGate.whenCalm { [weak self] in
            self?.prepareInTurns([.history, .progress, .settings], content: true)
        }
    }

    private func prepareInTurns(_ targets: [AppTab], content: Bool) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            // Never lay out a hidden page under a slide or drag in progress; try again next turn.
            if self.transition != nil || self.settling || self.transitionCoordinator != nil || self.tapSlide != nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self.prepareInTurns(targets, content: content) }
                return
            }
            if content {
                self.prepareContent?()
                // The pages are laid out with what that is working out.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self.prepareInTurns(targets, content: false) }
                return
            }
            guard let first = targets.first else { return }
            self.preparePages([first])
            self.prepareInTurns(Array(targets.dropFirst()), content: false)
        }
    }

    private var prepared = false

    private func preparePages(_ targets: [AppTab]) {
        // Detached hosting views lack the window's traits and safe area. Lay out
        // the real views in-window without changing tab selection or keeping
        // inactive pages mounted during scrolling.
        let staging = UIView(frame: view.bounds)
        staging.isUserInteractionEnabled = false
        staging.accessibilityElementsHidden = true
        view.insertSubview(staging, at: 0)
        defer { staging.removeFromSuperview() }
        for tab in targets {
            guard let page = self.page(for: tab), page !== selectedViewController, page.viewIfLoaded?.superview == nil else { continue }
            page.loadViewIfNeeded()
            page.view.frame = staging.bounds
            staging.addSubview(page.view)
            page.view.setNeedsLayout()
            page.view.layoutIfNeeded()
            page.view.removeFromSuperview()
        }
    }

    func show(_ tab: AppTab) {
        view.setNeedsLayout()
        guard transition == nil, !settling, !barChanging else { return }
        // A tapped tab is still sliding in: pick up the route once it lands.
        if let running = transitionCoordinator {
            afterLanding(running) { [weak self] in
                guard let self else { return }
                self.show(self.route.tab)
            }
            return
        }
        // Workout asked for before its tab exists (or after it is gone) falls back to Today.
        let target = self.page(for: tab) ?? self.page(for: .today)
        if let target, selectedViewController !== target {
            if tab == .history, route.historyDay != nil, target.viewIfLoaded?.window == nil, viewIfLoaded?.window != nil {
                openDay(on: target)
                return
            }
            slide(to: target)
        }
        // The bar stays visible while logging; it hides only for the keyboard.
        // Typing on a card leaves it alone: the card is already over it.
        let hideBar = typing && presentedViewController == nil
        if isTabBarHidden != hideBar {
            if hideBar { heldBottom = selectedViewController?.viewIfLoaded?.safeAreaInsets.bottom }
            setTabBarHidden(hideBar, animated: !UIAccessibility.isReduceMotionEnabled)
        }
    }

    /// Runs `then` on the turn after the slide in flight lands. Quick taps used to be lost here: a tap during a
    /// slide lands it at once (`Slide.finishNow`), which runs the coordinator's completions on the spot, but UIKit
    /// still reports the coordinator until the end of the turn. A completion added to it then is refused (or never
    /// called), so the tapped tab was never shown. Now a refused one runs next turn, and a late check covers the
    /// rest. `then` must be safe to run twice; `show` and `setWorkout` are.
    private func afterLanding(_ running: UIViewControllerTransitionCoordinator, then: @escaping () -> Void) {
        let queued = running.animate(alongsideTransition: nil) { _ in DispatchQueue.main.async(execute: then) }
        if !queued {
            DispatchQueue.main.async(execute: then)
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + Slide.duration + 0.15, execute: then)
        }
    }

    /// Lands a tapped tab's slide where it was heading, at once.
    private func landTapSlide() {
        guard let slide = tapSlide else { return }
        let before = slide.page.map { [($0, Self.offset(of: $0))] } ?? []
        tapSlide = nil
        slide.land()
        carry(before)
    }

    /// Lands a released swipe's slide now (a new swipe or tap is starting), without the page jumping.
    private func landRunningSlide() {
        guard let slide = runningSlide else { return }
        let before = slide.offsets()
        slide.finishNow()
        carry(before)
    }

    /// How far a page is from where it rests, on screen right now (points).
    private static func offset(of page: UIView) -> CGFloat {
        (page.layer.presentation() ?? page.layer).affineTransform().tx
    }

    /// A slide still landing was finished at once so the next swipe or tap could start, which made the page jump the
    /// rest of the way in a single frame: a quick second swipe looked like a cut. The pages' holder now takes over
    /// what was left and glides it out (bounds, so UIKit's frames and the next slide's transforms are untouched),
    /// while the next slide runs on top. `before` is where each page of the landed slide was just before it landed.
    private func carry(_ before: [(UIView, CGFloat)]) {
        guard !UIAccessibility.isReduceMotionEnabled, let page = selectedViewController?.viewIfLoaded,
              let container = page.superview else { return }
        var left = before.first { $0.0 === page }?.1 ?? 0
        if let running = catchUp {
            // Still gliding from an earlier landing: keep where it is and add the new remainder.
            running.stopAnimation(true)
            left -= container.bounds.origin.x
        }
        catchUp = nil
        guard abs(left) > 0.5 else {
            container.bounds.origin.x = 0
            return
        }
        container.bounds.origin.x = -left
        // Critically damped and starting at the speed of a page that far out, so it carries on at about the pace it
        // had instead of stopping and starting again: an even ease-out, settled in about 0.35 s.
        let glide = UIViewPropertyAnimator(duration: 0.4, timingParameters: UISpringTimingParameters(
            mass: 1, stiffness: 256, damping: 32, initialVelocity: CGVector(dx: 16, dy: 0)))
        glide.isUserInteractionEnabled = true
        glide.addAnimations { container.bounds.origin.x = 0 }
        glide.addCompletion { [weak self] _ in
            if self?.catchUp === glide { self?.catchUp = nil }
        }
        catchUp = glide
        glide.startAnimation()
    }

    /// A day was asked for: History finds it behind the page on screen, then slides in with it. Asked as the slide
    /// began, the page came in at its top and jumped to the day half way.
    private func openDay(on history: UIViewController) {
        barChanging = true
        let staging = stage(history)
        var gone = false
        let go: () -> Void = { [weak self] in
            guard let self, !gone else { return }
            gone = true
            self.route.historyStands = nil
            self.barChanging = false
            // Not taken in time: it slides in all the same, and is never waited for twice.
            let day = self.route.historyDay
            self.route.historyDay = nil
            self.show(self.route.tab)
            if let day { self.route.historyDay = day }
            staging.removeFromSuperview()
        }
        route.historyStands = go
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { go() }
    }

    /// Shows `target` at once (no UIKit transition, so touches keep working), then slides it in from its side over
    /// a picture of the page it replaces. A tap during the slide takes it over (`join`). `going`: what the tap changes,
    /// run once the slide is under way.
    private func slide(to target: UIViewController, tapped: Bool = false, going: () -> Void = {}) {
        if tapped, let running = tapSlide, join(running, to: target, going: going) { return }
        landTapSlide()
        let list = viewControllers ?? []
        guard let current = selectedViewController, current !== target, view.window != nil,
              let from = list.firstIndex(where: { $0 === current }), let to = list.firstIndex(where: { $0 === target }),
              let old = current.viewIfLoaded, old.window != nil else {
            going()
            select(target)
            return
        }
        let begun = target === workoutPage ? ahead : nil
        if begun == nil { dropLead() }
        ahead = nil
        let picture = begun?.picture ?? old.snapshotView(afterScreenUpdates: false)
        let oldFrame = old.convert(old.bounds, to: view)
        let lead = begun ?? (tapped ? picture.flatMap { self.lead(to: target, over: $0, at: oldFrame, forward: to > from) } : nil)
        if let current = current as? SteadySides, current !== leftEarly { current.look = look(of: current) }
        leftEarly = nil
        going()
        if tapped { endIfUntouched(leaving: current) }
        // iOS 26 fades to a page selected in code, over half a second, and puts it in place only after this: there was
        // nothing to slide yet, and the fade was all that showed. (iOS 27 does neither.)
        select(target)
        view.layoutIfNeeded()
        // The page itself takes over from its picture, in the same place at the same speed.
        defer { lead?.holder.removeFromSuperview() }
        guard let picture else { return }
        glide(target, from: current, over: picture, at: oldFrame, forward: to > from, since: lead?.start)
    }

    /// Before the page comes in, so Today slides in without the workout. Its item leaves the bar once all stands.
    private func endIfUntouched(leaving current: UIViewController) {
        guard current === workoutPage, !workoutLeaving, endUntouched?() == true else { return }
        workoutLeaving = true
        removeWhenStill()
    }

    /// A tab tapped while the last one still slides in. The pages on screen stay side by side as on one strip, which
    /// turns to the new page from where it is and at the speed it has. Landed first and glided out under the next
    /// slide, the pages came at the slides' own pace and not at the finger's (Henry, build 45). No page is ever just
    /// there: one that is on screen already is gone back to, any other comes in beside what shows.
    private func join(_ running: TapSlide, to target: UIViewController, going: () -> Void) -> Bool {
        let list = viewControllers ?? []
        guard catchUp == nil, ahead == nil, let current = selectedViewController, current !== target, view.window != nil,
              let from = list.firstIndex(where: { $0 === current }), let to = list.firstIndex(where: { $0 === target }),
              let old = current.viewIfLoaded, old.window != nil, running.page === old else { return false }
        let now = CACurrentMediaTime()
        let frame = old.convert(old.bounds, to: view), width = frame.width
        var place = running.course.at(now)
        func shows(_ slot: Int) -> Bool { abs(place.x + CGFloat(slot) * width) < width - 0.5 }

        // A page that came a moment ago may not have been drawn yet: a picture of it would be empty.
        let drawn = now - joinedAt > 0.05
        let last = current as? SteadySides
        if drawn, let last { last.look = look(of: last) ?? last.look }
        let picture = (drawn ? old.snapshotView(afterScreenUpdates: false) : nil) ?? last?.look?.view
            ?? old.snapshotView(afterScreenUpdates: false)

        var strip = running.pictures.filter { shows($0.slot) }
        let again = strip.first { $0.owner === target }
        // What stands in for the new page until it is laid out. Without it the last slide simply runs on until then.
        let standIn = again?.view ?? lookThatFits(target, frame.size)?.view
        // Not on screen yet, it isn't missed. Laying out the new page takes long enough for it to come.
        if let picture, shows(0) || standIn == nil || strip.isEmpty {
            strip.append(TapSlide.Picture(view: picture, slot: 0, owner: current))
        }
        let slots = strip.map(\.slot)
        let slot = again?.slot ?? (to > from ? (slots.max() ?? 0) + 1 : (slots.min() ?? 0) - 1)
        strip.removeAll { $0.owner === target }
        for index in strip.indices { strip[index].slot -= slot }

        func course(since start: CFTimeInterval) -> TapSlide.Course {
            TapSlide.Course(from: place.x + CGFloat(slot) * width, speed: place.speed, start: start, pace: TapSlide.quickPace)
        }
        var way = course(since: now)
        var holder: UIView?
        if let standIn, let above = coverUnderBar() {
            running.handOver()
            for part in strip {
                part.view.frame = frame
                above.addSubview(part.view)
                TapSlide.move(part.view, along: way, beside: CGFloat(part.slot) * width)
            }
            standIn.frame = frame
            above.addSubview(standIn)
            TapSlide.move(standIn, along: way)
            CATransaction.flush()
            holder = above
        }
        going()
        endIfUntouched(leaving: current)
        select(target)
        view.layoutIfNeeded()
        joinedAt = CACurrentMediaTime()
        if holder == nil {
            // The last slide ran on meanwhile.
            place = running.course.at(joinedAt)
            way = course(since: joinedAt)
            running.handOver()
        }
        tapSlide = nil
        defer { holder?.removeFromSuperview() }
        guard let page = target.viewIfLoaded, let container = page.superview else { return true }
        for part in strip {
            part.view.frame = container.convert(frame, from: view)
            part.view.isUserInteractionEnabled = false
            container.insertSubview(part.view, belowSubview: page)
            TapSlide.move(part.view, along: way, beside: CGFloat(part.slot) * width)
        }
        TapSlide.move(page, along: way)
        run(TapSlide(page: page, pictures: strip, course: way))
        return true
    }

    /// Holds a slide until it has landed.
    private func run(_ slide: TapSlide) {
        tapSlide = slide
        let left = max(0, slide.course.start + slide.course.duration - CACurrentMediaTime())
        DispatchQueue.main.asyncAfter(deadline: .now() + left) { [weak self] in
            // Taken over by a later tap, its page may be sliding again.
            guard let self, self.tapSlide === slide else { return }
            slide.land()
            self.tapSlide = nil
        }
    }

    /// A button on Today opens the workout with `change`, which takes up to a quarter of a second with the page it opens
    /// (recorded on an iPhone 16 Pro, build 36). Both pages move off first, as pictures: of the workout as it was left, or
    /// as the rehearsal showed it (`rehearse`). Without either nothing moves before the page is there. Today setting off
    /// alone, with the workout after it, was one movement too many (Henry, build 37). The page that is left no longer
    /// draws what the change does to it.
    func openWorkout(_ opening: WorkoutOpening?, _ change: () -> Void) {
        guard let current = selectedViewController as? SteadySides, current !== workoutPage,
              let old = current.viewIfLoaded, old.window != nil, transition == nil, !settling, !barChanging,
              !workoutLeaving, tapSlide == nil, transitionCoordinator == nil, ahead == nil else { return change() }
        current.look = look(of: current)
        leftEarly = current
        let frame = old.convert(old.bounds, to: view)
        if let opening, let look = ready(opening, frame.size), let picture = old.snapshotView(afterScreenUpdates: false) {
            ahead = lead(with: look, over: picture, at: frame, forward: current === page(for: .today))
        }
        current.life?.show(false)
        change()
        func undone() {
            guard selectedViewController === current else { return }
            dropLead()
            leftEarly = nil
            current.life?.show(true)
        }
        // It opened nothing after all.
        if route.tab != .workout { undone() } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: undone) }
    }

    /// A picture of the workout as `opening` will show it.
    private func ready(_ opening: WorkoutOpening, _ size: CGSize) -> PageLook? {
        if case .start = opening {} else {
            let left = workoutPage.map { ($0 as? SteadySides)?.look } ?? workoutLook
            if let left, left.fits(size, view.traitCollection, workout: workoutNow?()) { return left }
        }
        guard let rehearsed, rehearsed.scene == scene(for: opening),
              rehearsed.look.fits(size, view.traitCollection, exactly: nil) else { return nil }
        return rehearsed.look
    }

    // MARK: Rehearsal

    /// All a picture of the workout depends on. Anything that changes in the app makes another one of it.
    private struct Scene: Equatable {
        let opening: WorkoutOpening
        let news: Int?
        let day: DateComponents
        let size: CGSize
        let words: UIContentSizeCategory
        let style: UIUserInterfaceStyle
    }

    private func scene(for opening: WorkoutOpening) -> Scene {
        Scene(opening: opening, news: (page(for: .today) as? SteadySides)?.life?.mark,
              day: Calendar.current.dateComponents([.year, .month, .day], from: Date()), size: view.bounds.size,
              words: traitCollection.preferredContentSizeCategory, style: traitCollection.userInterfaceStyle)
    }

    /// The model the workout is rehearsed in, one step at a time; nil if it can't be. Then its page.
    var rehearsal: (() -> AppModel?)?
    var stagePage: ((AppModel) -> UIViewController)?
    private var rehearsed: (scene: Scene, look: PageLook)?
    /// Counts what makes a rehearsal under way worthless.
    private var take = 0
    private var rehearsalWait: Timer?

    /// Today is on screen and nothing moves or waits for the finger.
    private var isCalm: Bool {
        prepared && LaunchGate.isCalm && viewIfLoaded?.window != nil && selectedViewController === page(for: .today)
            && !covered && !typing && presentedViewController == nil && !CardStack.isUp && !route.isPlanOpen(on: .today) && !Walkthrough.shared.isRunning
            && transition == nil && !settling && !barChanging && !workoutLeaving && tapSlide == nil && catchUp == nil
            && ahead == nil && transitionCoordinator == nil && UIApplication.shared.applicationState == .active
            && ProcessInfo.processInfo.systemUptime - FullRate.lastTouch > 1
    }

    /// Makes the workout Today's button would open, in a copy of the app that is thrown away again, and keeps a picture
    /// of it. A new workout takes a quarter of a second to work out and lay out. Done on the tap, Start stood still for
    /// that long. In steps, each shorter than the whole, and given up as soon as the screen is touched.
    func rehearseSoon(after time: TimeInterval = 0.5) {
        take += 1
        rehearsalWait?.invalidate()
        guard let opening = route.opening, route.tab == .today else { return }
        if let rehearsed, rehearsed.scene == scene(for: opening) { return }
        rehearsalWait = Timer.scheduledTimer(withTimeInterval: time, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.route.tab == .today else { return }
                // A card, a finger, a slide: later. In the background: the app says so when it is back.
                if self.isCalm { self.rehearse(opening) }
                else if UIApplication.shared.applicationState == .active { self.rehearseSoon(after: 0.7) }
            }
        }
    }

    private func rehearse(_ opening: WorkoutOpening) {
        guard ready(opening, view.bounds.size) == nil else { return }
        let take = self.take, scene = self.scene(for: opening)
        // Nothing is left of a rehearsal broken off.
        func next(_ wait: TimeInterval = 0.03, _ clear: @escaping () -> Void = {}, _ step: @escaping () -> Void) {
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
                guard let self else { return clear() }
                guard self.take == take, self.isCalm, self.scene(for: opening) == scene else {
                    clear()
                    if self.take == take { self.rehearseSoon() }
                    return
                }
                step()
            }
        }
        func film(_ page: SteadySides) {
            let set = stage(page)
            // In the tabs a page has their bar under it.
            if let today = self.page(for: .today)?.viewIfLoaded, page !== workoutPage {
                let there = today.safeAreaInsets, here = page.view.safeAreaInsets
                page.additionalSafeAreaInsets = UIEdgeInsets(top: max(0, there.top - here.top), left: max(0, there.left - here.left),
                                                             bottom: max(0, there.bottom - here.bottom),
                                                             right: max(0, there.right - here.right))
                page.view.layoutIfNeeded()
            }
            // What the page measures of itself is in its second layout.
            next(0.1, { set.removeFromSuperview() }) { [weak self] in
                page.view.layoutIfNeeded()
                if let self {
                    if page === self.workoutPage {
                        if let look = PageLook(filming: page, workout: self.workoutNow?()) { page.look = look }
                    } else if let look = PageLook(filming: page) {
                        self.rehearsed = (scene, look)
                    }
                }
                page.view.removeFromSuperview()
                set.removeFromSuperview()
            }
        }
        if opening == .back {
            // The page is there: only its picture is old.
            guard let page = workoutPage as? SteadySides, page.viewIfLoaded?.window == nil else { return }
            return film(page)
        }
        guard let copy = rehearsal?() else { return }
        next {
            if case .start(let day) = opening { copy.start(day) } else { copy.resume() }
            guard copy.sessionActive else { return }
            next { [weak self] in
                if let page = self?.stagePage?(copy) as? SteadySides { film(page) }
            }
        }
    }

    private func dropLead() {
        ahead?.holder.removeFromSuperview()
        ahead = nil
    }

    private func look(of page: SteadySides) -> PageLook? {
        PageLook(page, workout: page === workoutPage ? workoutSeen : nil)
    }

    /// No list in it is scrolled down.
    private static func atTop(_ view: UIView) -> Bool {
        if let list = view as? UIScrollView, list.bounds.height > 200, list.contentOffset.y + list.adjustedContentInset.top > 2 {
            return false
        }
        return view.subviews.allSatisfy(atTop)
    }

    /// The same for a tapped tab. Nil without a picture that will do.
    private func lead(to target: UIViewController, over picture: UIView, at frame: CGRect, forward: Bool) -> Lead? {
        guard let look = lookThatFits(target, frame.size) else { return nil }
        return lead(with: look, over: picture, at: frame, forward: forward)
    }

    private func lookThatFits(_ target: UIViewController, _ size: CGSize) -> PageLook? {
        guard let page = target as? SteadySides, let look = page.look else { return nil }
        // Today turns into another page when a workout starts or ends: only as it still is. So does the workout.
        let fits = page === workoutPage
            ? look.fits(size, view.traitCollection, workout: workoutNow?())
            : look.fits(size, view.traitCollection, exactly: tab(of: target) == .today ? page : nil)
        return fits ? look : nil
    }

    /// Both pages move off as pictures, under the bar, and are on screen before the new page is laid out: what moves is
    /// drawn outside the app, which can then be busy.
    private func lead(with look: PageLook, over picture: UIView, at frame: CGRect, forward: Bool) -> Lead? {
        guard catchUp == nil, let holder = coverUnderBar() else { return nil }
        picture.frame = frame
        holder.addSubview(picture)
        let shift = (forward ? 1 : -1) * frame.width
        look.view.frame = frame
        holder.addSubview(look.view)
        let start = CACurrentMediaTime()
        TapSlide.move(picture, from: 0, to: -shift, since: start)
        TapSlide.move(look.view, from: shift, to: 0, since: start)
        CATransaction.flush()
        return Lead(holder: holder, picture: picture, start: start)
    }

    /// Over the pages and under the tab bar, for pictures that move.
    private func coverUnderBar() -> UIView? {
        var bar: UIView = tabBar
        while let next = bar.superview, next !== view { bar = next }
        guard bar.superview === view else { return nil }
        let holder = UIView(frame: view.bounds)
        holder.isUserInteractionEnabled = false
        holder.accessibilityElementsHidden = true
        holder.backgroundColor = view.backgroundColor
        view.insertSubview(holder, belowSubview: bar)
        return holder
    }

    private func select(_ page: UIViewController) {
        if #available(iOS 27, *) { selectedViewController = page; return }
        // The bar's highlight stops moving along with the fade: whatever in the bar changed places glides there from
        // where it was, with the page. (After a tap the bar has moved it already, and nothing does.)
        func all(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(all) }
        let before = all(tabBar).map { ($0, $0.layer.position) }
        UIView.performWithoutAnimation {
            selectedViewController = page
            tabBar.layoutIfNeeded()
        }
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        for (part, was) in before where part.layer.position != was && part.isDescendant(of: tabBar) {
            let glide = CASpringAnimation(perceptualDuration: Slide.duration, bounce: 0)
            glide.keyPath = "position"
            glide.fromValue = was
            glide.duration = glide.settlingDuration
            part.layer.add(glide, forKey: "select")
        }
    }

    /// Slides `target`, already the selected page, in from its side over `picture`, the page it replaced. `since`: when
    /// the pictures of both began to move (`lead`).
    private func glide(_ target: UIViewController, from left: UIViewController, over picture: UIView, at oldFrame: CGRect,
                       forward: Bool, since: CFTimeInterval?) {
        guard let page = target.viewIfLoaded, let container = page.superview else { return }
        picture.frame = container.convert(oldFrame, from: view)
        picture.isUserInteractionEnabled = false
        container.insertSubview(picture, belowSubview: page)
        let start = since ?? CACurrentMediaTime()
        let shift = CGFloat(forward ? 1 : -1) * container.bounds.width
        TapSlide.move(page, from: shift, to: 0, since: start)
        TapSlide.move(picture, from: 0, to: -shift, since: start)
        joinedAt = CACurrentMediaTime()
        run(TapSlide(page: page, pictures: [TapSlide.Picture(view: picture, slot: forward ? -1 : 1, owner: left)],
                     course: TapSlide.Course(from: shift, speed: 0, start: start, pace: TapSlide.pace)))
    }

    func tabBarController(_ controller: UITabBarController, shouldSelect page: UIViewController) -> Bool {
        // A finger still holds a page mid-swipe: it wins. A workout that is over takes no more taps.
        guard transition == nil || settling, !barChanging, !(workoutLeaving && page === workoutPage) else { return false }
        let busy = settling || transitionCoordinator != nil
        // A released swipe is still landing: land it now, so quick taps in a row all count, the same way quick
        // swipes do.
        if busy { landRunningSlide() }
        if transition != nil || settling || transitionCoordinator != nil {
            // Still not landed: take the tap as the route, and the landing slide picks it up.
            if let tab = self.tab(of: page) {
                if settling { tappedWhileLanding = true }
                route.tab = tab
                show(tab)
            }
            return false
        }
        guard let tab = self.tab(of: page) else { return true }
        if selectedViewController === page {
            // Not the page behind an open Edit plan.
            if !busy, !route.isPlanOpen(on: tab) { NotificationCenter.default.post(name: .repeatTab, object: tab.rawValue) }
            return true
        }
        // Before the other page slides in: it shows the plan as it is now.
        route.leavePlan(on: route.tab)
        // Switch here rather than letting UIKit run a transition that would swallow the next taps.
        slide(to: page, tapped: true) { route.tab = tab }
        return false
    }

    func tabBarController(_ controller: UITabBarController, didSelect page: UIViewController) {
        guard transition == nil, !settling, let tab = self.tab(of: page) else { return }
        route.tab = tab
        show(route.tab)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        // A finger tracking a page (not yet released) keeps it. A page still settling does not turn a new touch
        // away: `gestureRecognizerShouldBegin` lands it first, so quick flicks in a row all count.
        leftReserved = false
        guard !typing, transition == nil || settling, presentedViewController == nil,
              touch.view?.isDescendant(of: tabBar) != true else { return false }
        // Ownership is decided here, once, from where the finger first lands.
        let under = DragRegion.regions.allObjects.filter {
            $0.window === view.window && $0.isDescendant(of: view) && !$0.isHiddenOnScreen
                && $0.bounds.contains(touch.location(in: $0))
        }
        if under.contains(where: { !$0.leftwardOnly }) { return false }
        leftReserved = !under.isEmpty
        return true
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let pan = gestureRecognizer as? PageDrag else { return true }
        // The walkthrough goes from tab to tab itself.
        guard !Walkthrough.shared.isRunning else { return false }
        guard PageGesture.holds == 0 else { return false }
        let dx = pan.location(in: nil).x - pan.origin.x
        guard abs(dx) > abs(pan.location(in: nil).y - pan.origin.y) * PageDrag.slant else { return false }
        // The finger landed on a row that swipes left: that way is the row's.
        if leftReserved && dx < 0 { return false }
        // A menu is open inside this page (Settings > Schedule): a swipe to the right closes it, never pages.
        if dx > 0, let menu = selectedViewController.flatMap({ pushedMenu(in: $0) }) {
            // iOS 26 navigation pops from anywhere in the content, following the finger: leave the touch to it.
            let contentPop: UIGestureRecognizer? = menu.interactiveContentPopGestureRecognizer
            if contentPop?.isEnabled != true {
                DispatchQueue.main.async { menu.popViewController(animated: true) }
            }
            return false
        }
        // The last page change is still settling (or a tapped tab is sliding in): land it now and start from there.
        landTapSlide()
        if settling || (transition == nil && transitionCoordinator != nil) { landRunningSlide() }
        guard transition == nil, !settling, !barChanging, transitionCoordinator == nil else { return false }
        // A swipe never lands on a workout that is over.
        if workoutLeaving { setWorkout(false, now: true) }
        // With no page that way, the page follows the finger a little and springs back.
        return (viewControllers ?? []).indices.contains(selectedIndex + (dx < 0 ? 1 : -1))
            || !UIAccessibility.isReduceMotionEnabled
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        (other.view as? UIScrollView)?.panGestureRecognizer === other
    }

    /// The navigation stack inside a page that has something pushed on it (an open Settings menu), if any.
    private func pushedMenu(in page: UIViewController) -> UINavigationController? {
        if let nav = page as? UINavigationController, nav.viewControllers.count > 1, nav.viewIfLoaded?.window != nil {
            return nav
        }
        for child in page.children {
            if let nav = pushedMenu(in: child) { return nav }
        }
        return nil
    }

    @objc private func track(_ pan: PageDrag) {
        let dx = pan.location(in: nil).x - pan.origin.x
        let width = max(1, view.bounds.width)
        if pan.state == .began {
            landTapSlide()
            PageGesture.began()
            tappedWhileLanding = false
            startIndex = selectedIndex
            direction = dx < 0 ? 1 : -1
            // A page still springing back from a pull starts the new drag from rest.
            if let page = selectedViewController?.viewIfLoaded, page.transform != .identity {
                page.layer.removeAllAnimations()
                page.transform = .identity
            }
            if (viewControllers ?? []).indices.contains(startIndex + direction) {
                if let page = selectedViewController as? SteadySides { page.look = look(of: page) }
                transition = PageInteraction()
                selectedIndex = startIndex + direction
            } else {
                edgePage = selectedViewController?.viewIfLoaded
            }
        }
        if let page = edgePage {
            if pan.state == .began || pan.state == .changed {
                // Only away from the end: dragging back past the start holds the page still.
                let pull = direction < 0 ? max(0, dx) : min(0, dx)
                page.transform = CGAffineTransform(translationX: CGFloat(edgePull(Double(pull), width: Double(width))), y: 0)
                return
            }
            edgePage = nil
            PageGesture.ended()
            UIView.animate(withDuration: 0.5, delay: 0, usingSpringWithDamping: 0.8, initialSpringVelocity: 0,
                           options: [.allowUserInteraction, .beginFromCurrentState]) {
                page.transform = .identity
            }
            return
        }
        let travel = -CGFloat(direction) * dx
        let progress = max(0, min(1, travel / width))
        if pan.state == .changed || pan.state == .began {
            transition?.update(progress)
            return
        }
        let velocity = -CGFloat(direction) * pan.velocity(in: nil).x
        let commit = pageCommits(travel: travel, velocity: velocity, width: width, released: pan.state == .ended)
        guard let interaction = transition else {
            PageGesture.ended()
            return
        }
        settling = true
        let pages = self.pages
        let destination = pages[startIndex + direction]
        let original = pages[startIndex]
        var finished = false
        let complete: (Bool) -> Void = { [weak self] success in
            guard let self, !finished else { return }
            finished = true
            PageGesture.ended()
            self.transition = nil
            self.settling = false
            if success && self.route.tab == original && !self.tappedWhileLanding { self.route.tab = destination }
            self.tappedWhileLanding = false
            if let pending = self.pendingWorkout { self.setWorkout(pending) }
            self.show(self.route.tab)
        }
        let registered = transitionCoordinator?.animate(alongsideTransition: nil) { ctx in
            complete(!ctx.isCancelled && commit)
        } ?? false
        // Settle like the Home Screen: a critically damped spring that starts at the finger's own speed, so the page
        // keeps moving at release and lands in 0.2-0.34 s.
        interaction.settle(commit: commit, progress: progress, velocity: velocity, width: width)
        if !registered {
            // A flick let go before UIKit started the slide: finishing now dropped the slide and the page cut
            // straight over. Finish when the slide lands instead (with a late check in case it never starts).
            interaction.whenLanded { complete(commit && $0) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { complete(commit) }
        }
    }

    func tabBarController(_ tabBarController: UITabBarController,
                          animationControllerForTransitionFrom fromVC: UIViewController,
                          to toVC: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        // Only a swipe uses UIKit's transition. A tapped tab or a route change switches at once and slides with
        // `slide(to:)`, because UIKit drops touches for the whole of a non-interactive transition.
        guard transition != nil else { return nil }
        let slide = Slide(direction: CGFloat(direction), interactive: true)
        runningSlide = slide
        return slide
    }

    func tabBarController(_ tabBarController: UITabBarController,
                          interactionControllerFor animationController: UIViewControllerAnimatedTransitioning)
        -> UIViewControllerInteractiveTransitioning? {
        guard let transition, let slide = animationController as? Slide else { return nil }
        transition.slide = slide
        return transition
    }
}

/// Drives `Slide`'s animator with the finger, then hands it to a spring at release.
private final class PageInteraction: NSObject, UIViewControllerInteractiveTransitioning {
    var slide: Slide?
    private var context: UIViewControllerContextTransitioning?
    private var animator: UIViewPropertyAnimator?
    /// The latest finger position, kept in case it arrives before the transition starts.
    private var fraction: CGFloat = 0

    func startInteractiveTransition(_ transitionContext: UIViewControllerContextTransitioning) {
        context = transitionContext
        guard let slide else {
            transitionContext.completeTransition(false)
            return
        }
        let animator = slide.propertyAnimator(using: transitionContext)
        animator.pauseAnimation()
        animator.fractionComplete = fraction
        self.animator = animator
        // Released before UIKit started the transition (any flick quicker than about two frames: a short one, or a
        // very fast one). Settling in this same turn continued an animator that had never been on screen, and the page
        // was drawn straight at its end: no slide at all (seen in the simulator, 0 frames moving). Wait until the
        // paused slide has been drawn, then settle.
        if let pending {
            self.pending = nil
            FrameWait.after(2) { [weak self] in
                self?.settle(commit: pending.0, progress: pending.1, velocity: pending.2, width: pending.3)
            }
        }
    }

    private var pending: (Bool, CGFloat, CGFloat, CGFloat)?
    private var landed: ((Bool) -> Void)?
    private var settled = false

    /// Runs `then` once the settle's spring finishes (true when the page moved), now or after it starts.
    func whenLanded(_ then: @escaping (Bool) -> Void) {
        if settled, let animator {
            animator.addCompletion { [weak self] position in
                then(position == .end && self?.context?.transitionWasCancelled != true)
            }
        } else {
            landed = then
        }
    }

    func update(_ progress: CGFloat) {
        fraction = progress
        animator?.fractionComplete = progress
        context?.updateInteractiveTransition(progress)
    }

    func settle(commit: Bool, progress: CGFloat, velocity: CGFloat, width: CGFloat) {
        guard let context, let animator else {
            pending = (commit, progress, velocity, width)
            return
        }
        if commit { context.finishInteractiveTransition() } else { context.cancelInteractiveTransition() }
        let reduce = UIAccessibility.isReduceMotionEnabled
        let seconds = reduce ? 0.12 : pageSettleDuration(progress: Double(progress), commit: commit,
                                                           velocity: Double(velocity), width: Double(width))
        let speed = reduce ? 0 : pageSettleVelocity(progress: Double(progress), commit: commit,
                                                     velocity: Double(velocity), width: Double(width))
        animator.isReversed = !commit
        let spring = UISpringTimingParameters(dampingRatio: 1, initialVelocity: CGVector(dx: speed, dy: 0))
        settled = true
        if let landed {
            self.landed = nil
            animator.addCompletion { position in landed(commit && position == .end) }
        }
        // The factor scales what is left of the animator's own length, not all of it. Dividing by the whole length
        // shrank the settle by the share already dragged: a fast flick that went 75% of the way landed in about 60 ms
        // (three or four frames, none if the new page was still laying out), so the page seemed to appear with no
        // slide at all.
        let factor = pageSettleFactor(seconds: seconds, duration: animator.duration,
                                      fractionComplete: Double(animator.fractionComplete), commit: commit)
        animator.continueAnimation(withTimingParameters: spring, durationFactor: CGFloat(factor))
    }
}

/// Runs a block after a number of screen refreshes.
private final class FrameWait: NSObject {
    private var left: Int
    private let then: () -> Void
    private var link: CADisplayLink?

    private init(_ frames: Int, _ then: @escaping () -> Void) {
        left = frames
        self.then = then
    }

    static func after(_ frames: Int, _ then: @escaping () -> Void) {
        let wait = FrameWait(frames, then)
        // The link holds the wait until it fires.
        let link = CADisplayLink(target: wait, selector: #selector(tick))
        wait.link = link
        link.add(to: .main, forMode: .common)
    }

    @objc private func tick() {
        left -= 1
        guard left <= 0 else { return }
        link?.invalidate()
        link = nil
        then()
    }
}

/// A tapped tab's slide. Every part of it runs on one spring from one moment, so a page can join it half way.
@MainActor private final class TapSlide {
    /// A page that leaves. `slot`: how many pages beside the one that comes, left of it below zero.
    struct Picture {
        let view: UIView
        var slot: Int
        weak var owner: UIViewController?
    }

    /// Where the page that comes is at any moment: a critically damped spring, which ends at 0.
    struct Course {
        let from: CGFloat
        /// Points a second as it starts.
        let speed: CGFloat
        let start: CFTimeInterval
        let pace: Double
        var duration: TimeInterval { 9.75 / pace }

        func at(_ time: CFTimeInterval) -> (x: CGFloat, speed: CGFloat) {
            let t = max(0, time - start), push = Double(speed) + pace * Double(from), fade = exp(-pace * t)
            let x = (Double(from) + push * t) * fade
            return (CGFloat(x), CGFloat(push * fade - pace * x))
        }
    }

    private(set) weak var page: UIView?
    private(set) var pictures: [Picture]
    let course: Course

    init(page: UIView, pictures: [Picture], course: Course) {
        self.page = page
        self.pictures = pictures
        self.course = course
    }

    /// Where it was heading, at once.
    func land() {
        page?.layer.removeAnimation(forKey: Self.key)
        pictures.forEach { $0.view.removeFromSuperview() }
    }

    /// The next slide takes those of its pictures it still needs.
    func handOver() {
        land()
        pictures = []
    }

    private static let key = "tab"
    /// Until the spring is within half a point.
    static var duration: TimeInterval { Slide.duration * 1.25 }
    static var pace: Double { 7.8 / Slide.duration }
    /// Tabs tapped one after another.
    static var quickPace: Double { pace * 1.35 }

    /// Along `course`, `beside` points from it. Drawn from its own numbers: a spring that starts at a speed of its own,
    /// the same one for every page on the strip.
    static func move(_ view: UIView, along course: Course, beside: CGFloat = 0) {
        let path = CAKeyframeAnimation(keyPath: "transform.translation.x")
        let steps = max(2, Int((course.duration * 120).rounded(.up)))
        path.values = (0...steps).map { step -> CGFloat in
            guard step < steps else { return beside }
            return course.at(course.start + course.duration * Double(step) / Double(steps)).x + beside
        }
        path.calculationMode = .linear
        path.duration = course.duration
        path.beginTime = view.layer.convertTime(course.start, from: nil)
        path.fillMode = .both
        path.isRemovedOnCompletion = false
        path.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        view.layer.add(path, forKey: key)
    }

    /// Critically damped, at the pace a released swipe lands with. The view itself already stands at the end.
    static func move(_ view: UIView, from: CGFloat, to: CGFloat, since start: CFTimeInterval) {
        let spring = CASpringAnimation(keyPath: "transform.translation.x")
        spring.mass = 1
        spring.stiffness = pace * pace
        spring.damping = 2 * pace
        spring.fromValue = from
        spring.toValue = to
        spring.duration = duration
        spring.beginTime = view.layer.convertTime(start, from: nil)
        spring.fillMode = .both
        // The picture that leaves stays gone, the page that comes stays put, until `land`.
        spring.isRemovedOnCompletion = false
        spring.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        view.layer.add(spring, forKey: key)
    }
}

private final class Slide: NSObject, UIViewControllerAnimatedTransitioning {
    let direction: CGFloat
    /// True when a finger drives it (`PageInteraction`); false for a tapped tab, which plays on its own.
    let interactive: Bool
    private var animator: UIViewPropertyAnimator?
    private weak var fromView: UIView?
    private weak var toView: UIView?
    init(direction: CGFloat, interactive: Bool) {
        self.direction = direction
        self.interactive = interactive
    }
    static var duration: TimeInterval { UIAccessibility.isReduceMotionEnabled ? 0.12 : 0.3 }
    func transitionDuration(using context: UIViewControllerContextTransitioning?) -> TimeInterval { Self.duration }

    func animateTransition(using context: UIViewControllerContextTransitioning) {
        propertyAnimator(using: context).startAnimation()
    }

    func interruptibleAnimator(using context: UIViewControllerContextTransitioning) -> UIViewImplicitlyAnimating {
        propertyAnimator(using: context)
    }

    /// Lands the slide where it is heading, at once (a new swipe is starting). Does nothing while a finger still
    /// scrubs it or before it has started.
    func finishNow() {
        guard let animator, animator.state == .active, animator.isRunning else { return }
        animator.stopAnimation(false)
        animator.finishAnimation(at: .current)
    }

    /// Where each of the two pages is on screen right now, in points from where it rests.
    func offsets() -> [(UIView, CGFloat)] {
        [fromView, toView].compactMap { $0 }.map { ($0, ($0.layer.presentation() ?? $0.layer).affineTransform().tx) }
    }

    /// One animator per transition: the finger scrubs it, then a spring finishes or reverses it.
    func propertyAnimator(using context: UIViewControllerContextTransitioning) -> UIViewPropertyAnimator {
        if let animator { return animator }
        let duration = transitionDuration(using: context)
        // A tap: the same critically damped spring a released swipe uses. A swipe: linear, so it tracks the finger 1:1.
        let animator = interactive
            ? UIViewPropertyAnimator(duration: duration, curve: .linear)
            : UIViewPropertyAnimator(duration: duration, timingParameters: UISpringTimingParameters(dampingRatio: 1))
        self.animator = animator
        guard let from = context.view(forKey: .from), let to = context.view(forKey: .to),
              let target = context.viewController(forKey: .to) else {
            animator.addCompletion { _ in context.completeTransition(false) }
            animator.addAnimations {}
            return animator
        }
        let shift = direction * context.containerView.bounds.width
        to.frame = context.finalFrame(for: target)
        to.transform = CGAffineTransform(translationX: shift, y: 0)
        context.containerView.addSubview(to)
        fromView = from
        toView = to
        animator.addAnimations {
            from.transform = CGAffineTransform(translationX: -shift, y: 0)
            to.transform = .identity
        }
        animator.addCompletion { [weak self] _ in
            let success = !context.transitionWasCancelled
            if !success { to.removeFromSuperview() }
            from.transform = .identity
            to.transform = .identity
            context.completeTransition(success)
            self?.animator = nil
        }
        return animator
    }
}

extension Notification.Name {
    static let repeatTab = Notification.Name("DossierTap.repeatTab")
}

private struct TabScrollTop: ViewModifier {
    let page: AppTab
    @State private var position = ScrollPosition()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.scrollPosition($position)
            .onReceive(NotificationCenter.default.publisher(for: .repeatTab)) { event in
                guard event.object as? String == page.rawValue else { return }
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.32)) {
                    position.scrollTo(edge: .top)
                }
            }
    }
}

extension View {
    func returnToTop(on tab: AppTab) -> some View { modifier(TabScrollTop(page: tab)) }
}
