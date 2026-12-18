import SwiftUI
import UIKit.UIGestureRecognizerSubclass

@main
struct DossierApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        UIScrollView.appearance().showsVerticalScrollIndicator = false
        let defaults = UserDefaults.standard
        if let layout = defaults.string(forKey: RecapLayout.key), RecapLayout(rawValue: layout) == nil {
            defaults.set(RecapLayout.overview.rawValue, forKey: RecapLayout.key)
        }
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
                WelcomeView()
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
                } else {
                    PhonePages(inWorkout: model.inWorkout) { today }
                }
            }

            if showIntro {
                // Never blocks taps: the app underneath can be used straight away.
                IntroView { showIntro = false }
                    .allowsHitTesting(false)
            }
        }
        .animation(Theme.spring, value: model.showWelcome)
        .overlay {
            if let name = route.progressExercise {
                WorkoutProgressCard(name: name) {
                    withAnimation(Theme.spring) { route.progressExercise = nil }
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(Theme.spring, value: route.progressExercise)
        .cardCover(isPresented: Binding(
            get: { model.showTutorial && !showIntro },
            set: { if !$0 { model.finishTutorial() } }
        ), tall: true) {
            TutorialView(onDone: { model.finishTutorial() })
        }
        .cardCover(isPresented: $showSummary, tall: true, backdropOpacity: 1) {
            SummarySheet(celebrate: celebrateSummary)
                .environmentObject(model)
        }
        .overlay(alignment: .top) {
            if let error = model.saveError {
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
        // The save error is a message VoiceOver users would otherwise never hear.
        .onChange(of: model.saveError) { _, error in
            if let error { AccessibilityNotification.Announcement(error).post() }
        }
        .onAppear {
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

    /// Not started: Home. In a workout: the workout, with the tab bar hidden so it has the whole screen.
    private var today: some View {
        NavigationStack {
            Group {
                if model.inWorkout {
                    WorkoutView(onFinish: {
                        celebrateSummary = true
                        showSummary = true
                    })
                        .transition(reduceMotion ? .opacity
                            : .asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
                } else {
                    HomeView(onViewSummary: {
                        celebrateSummary = false
                        showSummary = true
                    })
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
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { Self.regions.add(self) }
        else { Self.regions.remove(self) }
    }
}

private struct ReservedDrag: UIViewRepresentable {
    func makeUIView(context: Context) -> DragRegion {
        let view = DragRegion()
        view.isUserInteractionEnabled = false
        return view
    }
    func updateUIView(_ view: DragRegion, context: Context) {}
}

extension View {
    func reservesHorizontalDrag() -> some View { background { ReservedDrag() } }
}

private struct TodayHost<Content: View>: View {
    @EnvironmentObject private var model: AppModel
    let content: () -> Content

    var body: some View {
        let _ = model.inWorkout
        content()
    }
}

private struct PhonePages<Today: View>: UIViewControllerRepresentable {
    @Environment(AppRoute.self) private var route
    @EnvironmentObject private var model: AppModel
    let inWorkout: Bool
    @ViewBuilder let today: () -> Today

    func makeUIViewController(context: Context) -> PhoneTabs {
        let tabs = PhoneTabs()
        tabs.route = route
        tabs.prepareContent = { [weak model] in
            _ = model?.historyByDate
            _ = model?.progressExercises
        }
        func host<V: View>(_ view: V, _ title: String, _ icon: String) -> UIViewController {
            let page = UIHostingController(rootView: view.environmentObject(model).environment(route)
                .tint(Theme.text).scrollIndicators(.hidden, axes: .vertical))
            page.tabBarItem = UITabBarItem(title: title, image: UIImage(systemName: icon), tag: 0)
            return page
        }
        tabs.viewControllers = [
            host(TodayHost(content: today), "Today", "figure.strengthtraining.traditional"),
            host(HistoryScreen(initialModel: model), "History", "calendar"),
            host(ProgressScreen(), "Progress", "chart.line.uptrend.xyaxis"),
            host(SettingsScreen(isTab: true), "Settings", "gearshape")
        ]
        tabs.delegate = tabs
        return tabs
    }

    func updateUIViewController(_ tabs: PhoneTabs, context: Context) {
        tabs.training = inWorkout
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
        state = dx > dy * 1.35 ? .began : .failed
    }
}

/// UIKit owns both interactive and programmatic tab transitions. The route changes only on commit.
private final class PhoneTabs: UITabBarController, UITabBarControllerDelegate, UIGestureRecognizerDelegate {
    var route: AppRoute!
    var training = false {
        didSet {
            guard training != oldValue, viewIfLoaded?.window != nil else { return }
            // Starting a workout invalidates the log indexes built at launch.
            DispatchQueue.main.async { [weak self] in
                guard let self, self.transition == nil, !self.settling else { return }
                self.prepareContent?()
                self.preparePages([.history, .progress])
            }
        }
    }
    var prepareContent: (() -> Void)?
    private let pages: [AppTab] = [.today, .history, .progress, .settings]
    private var transition: UIPercentDrivenInteractiveTransition?
    private var direction = 0
    private var startIndex = 0
    private var typing = false
    private var settling = false

    override func viewDidLoad() {
        super.viewDidLoad()
        let pan = PageDrag(target: self, action: #selector(track(_:)))
        pan.maximumNumberOfTouches = 1
        pan.delegate = self
        view.addGestureRecognizer(pan)
        for name in [UIResponder.keyboardWillShowNotification, UIResponder.keyboardWillHideNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(keyboard(_:)), name: name, object: nil)
        }
    }

    @objc private func keyboard(_ note: Notification) {
        typing = note.name == UIResponder.keyboardWillShowNotification
        show(route.tab)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !prepared else { return }
        prepared = true
        prepareContent?()
        preparePages([.history, .progress, .settings])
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
        for (tab, page) in zip(pages, viewControllers ?? []) where targets.contains(tab) {
            guard page !== selectedViewController, page.viewIfLoaded?.superview == nil else { continue }
            page.loadViewIfNeeded()
            page.view.frame = staging.bounds
            staging.addSubview(page.view)
            page.view.setNeedsLayout()
            page.view.layoutIfNeeded()
            page.view.removeFromSuperview()
        }
    }

    func show(_ tab: AppTab) {
        guard transition == nil, !settling, let i = pages.firstIndex(of: tab) else { return }
        if selectedIndex != i { selectedIndex = i }
        let hidden = typing || (training && i == 0)
        if isTabBarHidden != hidden { setTabBarHidden(hidden, animated: false) }
    }

    func tabBarController(_ controller: UITabBarController, shouldSelect page: UIViewController) -> Bool {
        guard transition == nil, !settling else { return false }
        if selectedViewController === page {
            NotificationCenter.default.post(name: .repeatTab, object: pages[selectedIndex].rawValue)
        }
        return true
    }

    func tabBarController(_ controller: UITabBarController, didSelect page: UIViewController) {
        guard transition == nil, !settling, pages.indices.contains(selectedIndex) else { return }
        route.tab = pages[selectedIndex]
        show(route.tab)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard !typing, !settling, transition == nil, presentedViewController == nil,
              touch.view?.isDescendant(of: tabBar) != true else { return false }
        return !DragRegion.regions.allObjects.contains {
            $0.window === view.window && $0.isDescendant(of: view) && $0.bounds.contains(touch.location(in: $0))
        }
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let pan = gestureRecognizer as? PageDrag else { return true }
        let dx = pan.location(in: nil).x - pan.origin.x
        guard abs(dx) > abs(pan.location(in: nil).y - pan.origin.y) * 1.35 else { return false }
        return pages.indices.contains(selectedIndex + (dx < 0 ? 1 : -1)) || (training && selectedIndex == 0)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        (other.view as? UIScrollView)?.panGestureRecognizer === other
    }

    @objc private func track(_ pan: PageDrag) {
        let dx = pan.location(in: nil).x - pan.origin.x
        let width = max(1, view.bounds.width)
        if pan.state == .began {
            startIndex = selectedIndex
            direction = dx < 0 ? 1 : -1
            if pages.indices.contains(startIndex + direction) {
                transition = UIPercentDrivenInteractiveTransition()
                selectedIndex = startIndex + direction
            }
        }
        let travel = -CGFloat(direction) * dx
        let progress = max(0, min(1, travel / width))
        if pan.state == .changed || pan.state == .began {
            transition?.update(progress)
            return
        }
        let projected = travel - CGFloat(direction) * pan.velocity(in: nil).x * 0.16
        let commit = pan.state == .ended && travel > 0 && projected > width * 0.24
        guard let animator = transition else {
            if commit && training && startIndex == 0 && direction < 0 { AppModel.shared.leaveWorkout() }
            return
        }
        settling = true
        let destination = pages[startIndex + direction]
        let original = pages[startIndex]
        let complete: (Bool) -> Void = { [weak self] success in
            guard let self else { return }
            self.transition = nil
            self.settling = false
            if success && self.route.tab == original { self.route.tab = destination }
            self.show(self.route.tab)
        }
        let registered = transitionCoordinator?.animate(alongsideTransition: nil) { ctx in
            complete(!ctx.isCancelled && commit)
        } ?? false
        if commit { animator.finish() } else { animator.cancel() }
        if !registered { complete(commit) }
    }

    func tabBarController(_ tabBarController: UITabBarController,
                          animationControllerForTransitionFrom fromVC: UIViewController,
                          to toVC: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        transition == nil ? nil : Slide(direction: CGFloat(direction))
    }

    func tabBarController(_ tabBarController: UITabBarController,
                          interactionControllerFor animationController: UIViewControllerAnimatedTransitioning)
        -> UIViewControllerInteractiveTransitioning? { transition }
}

private final class Slide: NSObject, UIViewControllerAnimatedTransitioning {
    let direction: CGFloat
    init(direction: CGFloat) { self.direction = direction }
    func transitionDuration(using context: UIViewControllerContextTransitioning?) -> TimeInterval {
        UIAccessibility.isReduceMotionEnabled ? 0.12 : 0.28
    }
    func animateTransition(using context: UIViewControllerContextTransitioning) {
        guard let from = context.view(forKey: .from), let to = context.view(forKey: .to),
              let target = context.viewController(forKey: .to) else {
            context.completeTransition(false)
            return
        }
        let shift = direction * context.containerView.bounds.width
        to.frame = context.finalFrame(for: target)
        to.transform = CGAffineTransform(translationX: shift, y: 0)
        context.containerView.addSubview(to)
        UIView.animate(withDuration: transitionDuration(using: context), delay: 0, options: .curveLinear) {
            from.transform = CGAffineTransform(translationX: -shift, y: 0)
            to.transform = .identity
        } completion: { _ in
            let success = !context.transitionWasCancelled
            if !success { to.removeFromSuperview() }
            context.completeTransition(success)
            from.transform = .identity
            to.transform = .identity
        }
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
