import SwiftUI

@main
struct DossierApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel.shared
    @StateObject private var route = AppRoute.shared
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
                .environmentObject(model)
                .environmentObject(route)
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
    @EnvironmentObject private var route: AppRoute
    @State private var showIntro = true
    @State private var showSummary = false
    @State private var shakeDraft: ShakeDraft?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if model.showWelcome {
                WelcomeView()
                    .transition(.opacity)
            } else {
                TabView(selection: $route.tab) {
                    Tab("Today", systemImage: "figure.strengthtraining.traditional", value: AppTab.today) {
                        today
                    }
                    Tab("History", systemImage: "calendar", value: AppTab.history) {
                        HistoryScreen()
                    }
                    Tab("Progress", systemImage: "chart.line.uptrend.xyaxis", value: AppTab.progress) {
                        ProgressScreen()
                    }
                }
                // iPad: the bar sits at the top and turns into a sidebar when there is room.
                .tabViewStyle(.sidebarAdaptable)
                .transition(.opacity)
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
        .cardCover(isPresented: $showSummary, tall: true) {
            SummarySheet()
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
                    WorkoutView(onFinish: { showSummary = true })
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
