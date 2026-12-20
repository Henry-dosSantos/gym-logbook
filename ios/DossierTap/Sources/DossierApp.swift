import DossierCore
import SwiftUI
import UIKit.UIGestureRecognizerSubclass

@main
struct DossierApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        UIScrollView.appearance().showsVerticalScrollIndicator = false
        // The recap always shows set details now; the old layout choice is gone.
        UserDefaults.standard.removeObject(forKey: "home.recapLayout")
    }
    @StateObject private var model = AppModel.shared
    private let route = AppRoute.shared
    @Environment(\.scenePhase) private var scenePhase

    private var scheme: ColorScheme? {
        switch model.prefs.appearance {
        case "light": return .light
        case "system": return nil
        default: return .dark
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .scrollIndicators(.hidden, axes: .vertical)
                .environmentObject(model)
                .environment(route)
                .tint(Theme.text)
                // Dark by default, like Apple's Fitness app; Light or the system setting in Settings > Appearance.
                .preferredColorScheme(scheme)
                // Widgets link in with dossier:// (see AppRoute).
                .onOpenURL { route.open($0) }
                .task {
                    // The rest's end as a local notification, so it still buzzes with the screen off.
                    RestNotifications.observe(model)
                    WidgetPublisher.shared.attach(model)
                    await LiveWorkoutController.shared.attach(model)
                }
        }
        .onChange(of: scenePhase) { _, phase in
            // Write the log out as soon as the app leaves the foreground; pick up a new day on return.
            if phase != .active {
                model.saveNow()
                WidgetPublisher.shared.publish(model)
            }
            if phase == .active { model.wake() }
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(AppRoute.self) private var route
    @State private var showIntro = true
    @State private var showSummary = false
    @State private var celebrateSummary = true
    @State private var shakeDraft: ShakeDraft?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        @Bindable var navigation = route
        ZStack {
            if model.showWelcome {
                SetupFlow()
                    .transition(.opacity)
            } else {
                if UIDevice.current.userInterfaceIdiom == .pad {
                    TabView(selection: $navigation.tab) {
                        Tab("Today", systemImage: "figure.strengthtraining.traditional", value: AppTab.today) {
                            today
                        }
                        Tab("History", systemImage: "calendar", value: AppTab.history) {
                            HistoryScreen()
                        }
                        Tab("Progress", systemImage: "chart.line.uptrend.xyaxis", value: AppTab.progress) {
                            ProgressScreen()
                        }
                        Tab("Settings", systemImage: "gearshape", value: AppTab.settings) {
                            SettingsScreen(isTab: true)
                        }
                    }
                    .tabViewStyle(.sidebarAdaptable)
                    // No dark band at the top of any page: bars float as glass items over the content.
                    .scrollEdgeEffectHidden(true, for: .top)
                } else {
                    PhonePages(sessionActive: model.sessionActive, today: { phoneToday }, workout: { phoneWorkout })
                }
            }

            if showIntro {
                // Never blocks taps: the app underneath can be used straight away.
                IntroView { showIntro = false }
                    .allowsHitTesting(false)
            }
        }
        .animation(Theme.spring, value: model.showWelcome)
        // The chart of the exercise on screen, over the whole app like every other card.
        .cardCover(item: Binding(get: { route.progressExercise.map(ProgressCardTarget.init) },
                                 set: { if $0 == nil { route.progressExercise = nil } }),
                   swipeAnywhere: false) { target in
            WorkoutProgressCard(name: target.name)
                .environmentObject(model)
        }
        .cardCover(isPresented: Binding(
            get: { model.showTutorial && !showIntro && model.logProblem == nil },
            set: { if !$0 { model.finishTutorial() } }
        ), tall: true) {
            TutorialView(onDone: { model.finishTutorial() })
        }
        // Brand new lifters: the lifting basics once, right after the tutorial.
        .cardCover(isPresented: Binding(
            get: { model.showBeginnerIntro && !model.showTutorial && !showIntro && model.logProblem == nil },
            set: { if !$0 { model.finishBeginnerIntro() } }
        ), tall: true) {
            BeginnerTipsView(doneTitle: "Start lifting", onDone: { model.finishBeginnerIntro() })
        }
        .cardCover(isPresented: $showSummary, tall: true, backdropOpacity: 1) {
            SummarySheet(celebrate: celebrateSummary)
                .environmentObject(model)
        }
        .overlay(alignment: .top) {
            if let error = model.saveError ?? model.storageNote {
                Text(error)
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    // Not interactive: it is a message, not a control.
                    .glassEffect(.regular, in: Capsule())
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(Theme.spring, value: model.saveError)
        .overlay {
            // Covers everything: nothing can be logged until the log on disk is safe.
            if let problem = model.logProblem {
                LogProblemView(problem: problem)
                    .transition(.opacity)
            }
        }
        .animation(Theme.spring, value: model.logProblem)
        // The save error is a message VoiceOver users would otherwise never hear.
        .onChange(of: model.saveError) { _, error in
            if let error { AccessibilityNotification.Announcement(error).post() }
        }
        .animation(Theme.spring, value: model.storageNote)
        .onChange(of: model.storageNote) { _, note in
            if let note { AccessibilityNotification.Announcement(note).post() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .dossierStorageProblem)) { _ in
            model.showStorageProblems()
        }
        // The date can change with the app open (midnight, a new time zone): pick up the new day straight away.
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            model.wake()
        }
        // Setup and the tutorial are laid out for portrait only: the phone holds portrait while one is up.
        .onChange(of: holdsPortrait, initial: true) { _, hold in OrientationLock.set(portraitOnly: hold) }
        .onAppear {
            // Anything reported while the stores loaded, before this view could listen.
            model.showStorageProblems()
            ShakeCapture.install()
            ShakeCapture.enabled = model.prefs.shakeToReport
        }
        .onReceive(NotificationCenter.default.publisher(for: .dossierShake)) { note in
            guard model.prefs.shakeToReport, shakeDraft == nil, let image = note.object as? UIImage else { return }
            shakeDraft = ShakeDraft(image: image, context: ShakeContext.describe(model: model, route: route), when: Date())
        }
        .cardCover(item: $shakeDraft, tall: true) { draft in
            ShakeReportSheet(draft: draft)
                .environmentObject(model)
        }
    }

    private var holdsPortrait: Bool {
        model.showWelcome || model.showTutorial || model.showBeginnerIntro
    }

    private func finishWorkout() {
        // Settings > Finished workout > Summary after Finish. Off: Finish lands straight on Today.
        guard model.prefs.showSummary else { return }
        celebrateSummary = true
        showSummary = true
    }

    /// iPhone Today tab: always Home. During a session Home shows what is in progress and Back to workout.
    private var phoneToday: some View {
        NavigationStack {
            HomeView()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(Theme.background)
        }
    }

    /// iPhone Workout tab: exists only while a session is underway. The tab bar stays visible.
    private var phoneWorkout: some View {
        NavigationStack {
            WorkoutView(onFinish: finishWorkout)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(Theme.background)
        }
    }

    /// iPad. Not started: Home. In a workout: the workout, with the tab bar hidden so it has the whole screen.
    private var today: some View {
        NavigationStack {
            Group {
                if model.inWorkout {
                    WorkoutView(onFinish: finishWorkout)
                        .transition(reduceMotion ? .opacity
                            : .asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
                } else {
                    HomeView()
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96)))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Theme.background)
            .toolbar(model.inWorkout ? .hidden : .visible, for: .tabBar)
        }
        .animation(Theme.spring, value: model.inWorkout)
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
    func reservesLeftwardDrag() -> some View { background { ReservedDrag(leftwardOnly: true) } }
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

private struct PhonePages<Today: View, Workout: View>: UIViewControllerRepresentable {
    @Environment(AppRoute.self) private var route
    @EnvironmentObject private var model: AppModel
    let sessionActive: Bool
    @ViewBuilder let today: () -> Today
    @ViewBuilder let workout: () -> Workout

    private func host<V: View>(_ view: V, _ tab: AppTab, _ title: String, _ icon: String) -> UIViewController {
        let page = UIHostingController(rootView: view.environmentObject(model).environment(route)
            .tint(Theme.text).scrollIndicators(.hidden, axes: .vertical)
            // No dark band at the top of any page: bars float as glass items over the content.
            .scrollEdgeEffectHidden(true, for: .top))
        page.tabBarItem = UITabBarItem(title: title, image: UIImage(systemName: icon), tag: 0)
        page.tabBarItem.accessibilityIdentifier = "tab.\(tab.rawValue)"
        return page
    }

    func makeUIViewController(context: Context) -> PhoneTabs {
        let tabs = PhoneTabs()
        tabs.route = route
        tabs.prepareContent = { [weak model] in
            _ = model?.historyByDate
            _ = model?.progressExercises
        }
        tabs.makeWorkout = { [workout] in
            host(PageHost(content: workout), .workout, "Workout", "figure.strengthtraining.traditional")
        }
        tabs.install([
            (.today, host(PageHost(content: today), .today, "Today", "house")),
            (.history, host(HistoryScreen(initialModel: model), .history, "History", "calendar")),
            (.progress, host(ProgressScreen(), .progress, "Progress", "chart.line.uptrend.xyaxis")),
            (.settings, host(SettingsScreen(isTab: true), .settings, "Settings", "gearshape"))
        ])
        tabs.delegate = tabs
        return tabs
    }

    func updateUIViewController(_ tabs: PhoneTabs, context: Context) {
        tabs.setWorkout(sessionActive)
        tabs.show(route.tab)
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
        // Clearly sideways: take it at once. A quick flick often starts on a slant, so anything else gets until
        // 10 pt (where a scroll view would start anyway) to show which way it is going.
        if dx > dy * 1.35 { state = .began }
        else if max(dx, dy) >= 10 { state = dx > dy * PageDrag.slant ? .began : .failed }
    }

    /// How much more sideways than vertical a drag must be to page.
    static let slant: CGFloat = 1.2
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
    private var fixed: [(AppTab, UIViewController)] = []
    private var workoutPage: UIViewController?
    private var pendingWorkout: Bool?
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
    private var tapSlide: UIViewPropertyAnimator?
    /// The tabs on their side, in place of the bar, while the window is wide or short (see `usesRail`).
    private let rail = TabRail()

    func install(_ pages: [(AppTab, UIViewController)]) {
        fixed = pages
        viewControllers = pages.map(\.1)
        syncRailItems(animated: false)
    }

    private func tab(of page: UIViewController) -> AppTab? {
        if page === workoutPage { return .workout }
        return fixed.first { $0.1 === page }?.0
    }

    private func page(for tab: AppTab) -> UIViewController? {
        tab == .workout ? workoutPage : fixed.first { $0.0 == tab }?.1
    }

    /// Insert or remove the Workout tab without changing the selected page or rebuilding any other page.
    func setWorkout(_ active: Bool) {
        guard active != (workoutPage != nil) else { pendingWorkout = nil; return }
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
        let selected = selectedViewController
        if active {
            guard let page = makeWorkout?() else { return }
            workoutPage = page
        } else {
            workoutPage = nil
        }
        var list = fixed.map(\.1)
        if let workoutPage { list.insert(workoutPage, at: 1) }
        let keeps = selected.map { page in list.contains { $0 === page } } ?? false
        // The Workout item grows into the bar and shrinks out of it with the system's own item animation while the
        // page on screen stays. When that page is the one going (Finish), the change is a cut under the summary.
        let animated = keeps && viewIfLoaded?.window != nil && !UIAccessibility.isReduceMotionEnabled
        setViewControllers(list, animated: animated)
        syncRailItems(animated: animated)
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
            barChanging = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.barChanging = false
                self.show(self.route.tab)
            }
        }
        if active, viewIfLoaded?.window != nil {
            // Starting a workout invalidates the log indexes built at launch. Rebuilt once the slide to Workout has
            // landed, so laying out the other pages never competes with it.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                guard let self, self.transition == nil, !self.settling, self.transitionCoordinator == nil else { return }
                self.prepareContent?()
                self.preparePages([.history, .progress])
            }
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        // What shows beside a page pulled past the end.
        view.backgroundColor = .systemBackground
        let pan = PageDrag(target: self, action: #selector(track(_:)))
        pan.maximumNumberOfTouches = 1
        pan.delegate = self
        view.addGestureRecognizer(pan)
        rail.onSelect = { [weak self] tab in
            guard let self, let page = self.page(for: tab) else { return }
            // The same path as a tap on the bar: it slides the page in (or scrolls it to the top when it is the
            // page on screen).
            _ = self.tabBarController(self, shouldSelect: page)
            self.rail.select(self.railTab, animated: true)
        }
        rail.alpha = 0
        view.addSubview(rail)
        // Turning the phone, opening a foldable, resizing an iPad window: bar or rail, and where the rail goes.
        registerForTraitChanges([UITraitHorizontalSizeClass.self, UITraitVerticalSizeClass.self]) { (self: Self, _) in
            self.view.setNeedsLayout()
            self.show(self.route.tab)
        }
        for name in [UIResponder.keyboardWillShowNotification, UIResponder.keyboardWillHideNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(keyboard(_:)), name: name, object: nil)
        }
    }

    @objc private func keyboard(_ note: Notification) {
        typing = note.name == UIResponder.keyboardWillShowNotification
        show(route.tab)
    }

    // MARK: Rail

    /// Wide (iPad, a foldable open, a large iPhone turned) or short (any iPhone turned): the tabs go in a rail at
    /// the side, so the pages get the whole height.
    private var usesRail: Bool {
        traitCollection.horizontalSizeClass == .regular || traitCollection.verticalSizeClass == .compact
    }

    /// iPhone turned with the Dynamic Island on the left (interface landscape right): the rail takes the right side.
    private var railOnRight: Bool {
        traitCollection.verticalSizeClass == .compact
            && view.window?.windowScene?.effectiveGeometry.interfaceOrientation == .landscapeRight
    }

    /// The tab the rail marks: the route's, or Today when the route names a page that is gone.
    private var railTab: AppTab? {
        (page(for: route.tab) ?? page(for: .today)).flatMap { tab(of: $0) }
    }

    private func syncRailItems(animated: Bool) {
        let items = (viewControllers ?? []).compactMap { page in
            tab(of: page).map { TabRail.Item(tab: $0, title: page.tabBarItem.title ?? "", image: page.tabBarItem.image) }
        }
        rail.setItems(items, animated: animated && view.window != nil)
        rail.select(railTab, animated: false)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        layoutRail()
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        // The rail can change sides when the phone turns over: it moves with the rotation.
        coordinator.animate(alongsideTransition: { _ in
            self.view.setNeedsLayout()
            self.view.layoutIfNeeded()
        })
    }

    private func layoutRail() {
        let window = view.window?.safeAreaInsets ?? view.safeAreaInsets
        let right = railOnRight
        // Room for the rail beside the page. On an iPhone with the Dynamic Island the side margin already has it;
        // elsewhere (an iPad, an iPhone without the island) the page moves in by what is missing.
        var extra = UIEdgeInsets.zero
        if usesRail {
            let need = max(0, TabRail.room - (right ? window.right : window.left))
            if right { extra.right = need } else { extra.left = need }
        }
        if additionalSafeAreaInsets != extra { additionalSafeAreaInsets = extra }
        let side = (right ? window.right : window.left) + (right ? extra.right : extra.left)
        let top = window.top + TabRail.gap
        let available = max(0, view.bounds.height - top - window.bottom - TabRail.gap)
        let height = min(rail.preferredHeight, available)
        let x = right ? view.bounds.width - side / 2 - TabRail.width / 2 : side / 2 - TabRail.width / 2
        rail.frame = CGRect(x: x, y: top + (available - height) / 2, width: TabRail.width, height: height)
        view.bringSubviewToFront(rail)
        let shown = usesRail && !typing
        rail.isUserInteractionEnabled = shown
        let alpha: CGFloat = shown ? 1 : 0
        if rail.alpha != alpha {
            UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0.15 : 0.25, delay: 0,
                           options: [.allowUserInteraction, .beginFromCurrentState]) {
                self.rail.alpha = alpha
                self.rail.transform = shown || UIAccessibility.isReduceMotionEnabled
                    ? .identity : CGAffineTransform(scaleX: 0.9, y: 0.9)
            }
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !prepared else { return }
        prepared = true
        // Building the History, Progress and Settings pages (and the log indexes behind them) blocks the main
        // thread for a moment. Done during the launch intro it froze the mark mid-glide, so it waits until the
        // intro has gone, then goes one piece per run-loop turn so a first scroll or tap is never held up long.
        LaunchGate.afterIntro { [weak self] in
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
                self.prepareInTurns(targets, content: false)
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
        rail.select(railTab, animated: true)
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
        if let target, selectedViewController !== target { slide(to: target) }
        // The bar stays visible while logging; it hides only for the keyboard, and gives way to the rail.
        let hideBar = typing || usesRail
        if isTabBarHidden != hideBar { setTabBarHidden(hideBar, animated: false) }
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
        guard let animator = tapSlide else { return }
        tapSlide = nil
        animator.stopAnimation(false)
        animator.finishAnimation(at: .end)
    }

    /// Shows `target` at once (no UIKit transition, so touches keep working), then slides it in from its side over
    /// a picture of the page it replaces. A tap during the slide lands it and starts the next one.
    private func slide(to target: UIViewController) {
        landTapSlide()
        let list = viewControllers ?? []
        guard let current = selectedViewController, current !== target, view.window != nil,
              let from = list.firstIndex(where: { $0 === current }), let to = list.firstIndex(where: { $0 === target }),
              let old = current.viewIfLoaded, old.window != nil else {
            selectedViewController = target
            return
        }
        let picture = old.snapshotView(afterScreenUpdates: false)
        let oldFrame = old.convert(old.bounds, to: view)
        selectedViewController = target
        view.layoutIfNeeded()
        guard let picture, let page = target.viewIfLoaded, let container = page.superview else { return }
        picture.frame = container.convert(oldFrame, from: view)
        picture.isUserInteractionEnabled = false
        container.insertSubview(picture, belowSubview: page)
        let shift = CGFloat(to > from ? 1 : -1) * container.bounds.width
        page.transform = CGAffineTransform(translationX: shift, y: 0)
        // The same critically damped spring a released swipe lands with.
        let animator = UIViewPropertyAnimator(duration: Slide.duration, timingParameters: UISpringTimingParameters(dampingRatio: 1))
        animator.isUserInteractionEnabled = true
        animator.addAnimations {
            page.transform = .identity
            picture.transform = CGAffineTransform(translationX: -shift, y: 0)
        }
        animator.addCompletion { [weak self] _ in
            page.transform = .identity
            picture.removeFromSuperview()
            if self?.tapSlide === animator { self?.tapSlide = nil }
        }
        tapSlide = animator
        animator.startAnimation()
    }

    func tabBarController(_ controller: UITabBarController, shouldSelect page: UIViewController) -> Bool {
        // A finger still holds a page mid-swipe: it wins.
        guard transition == nil || settling, !barChanging else { return false }
        let busy = settling || transitionCoordinator != nil
        // A released swipe is still landing: land it now, so quick taps in a row all count, the same way quick
        // swipes do.
        if busy { runningSlide?.finishNow() }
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
            if !busy { NotificationCenter.default.post(name: .repeatTab, object: tab.rawValue) }
            return true
        }
        // Switch here rather than letting UIKit run a transition that would swallow the next taps.
        route.tab = tab
        slide(to: page)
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
              touch.view?.isDescendant(of: tabBar) != true, touch.view?.isDescendant(of: rail) != true else { return false }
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
        if settling || (transition == nil && transitionCoordinator != nil) { runningSlide?.finishNow() }
        guard transition == nil, !settling, !barChanging, transitionCoordinator == nil else { return false }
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
        let complete: (Bool) -> Void = { [weak self] success in
            guard let self else { return }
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
        if !registered { complete(commit) }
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
        // Released before UIKit started the transition: settle now.
        if let pending { self.pending = nil; settle(commit: pending.0, progress: pending.1, velocity: pending.2, width: pending.3) }
    }

    private var pending: (Bool, CGFloat, CGFloat, CGFloat)?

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
        animator.continueAnimation(withTimingParameters: spring,
                                   durationFactor: CGFloat(seconds / max(0.01, animator.duration)))
    }
}

private final class Slide: NSObject, UIViewControllerAnimatedTransitioning {
    let direction: CGFloat
    /// True when a finger drives it (`PageInteraction`); false for a tapped tab, which plays on its own.
    let interactive: Bool
    private var animator: UIViewPropertyAnimator?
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
