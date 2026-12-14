import SwiftUI

@main
struct DossierApp: App {
    @StateObject private var model = AppModel.shared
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
                .tint(Theme.text)
                // Dark by default, like Apple's Fitness app; Light or the system setting in Settings > Appearance.
                .preferredColorScheme(scheme)
                .task { await LiveWorkoutController.shared.attach(model) }
        }
        .onChange(of: scenePhase) { _, phase in
            // Write the log out as soon as the app leaves the foreground; pick up a new day on return.
            if phase != .active { model.saveNow() }
            if phase == .active { model.wake() }
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showIntro = true
    @State private var showSummary = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if model.showWelcome {
                WelcomeView()
                    .transition(.opacity)
            } else {
                TabView {
                    Tab("Today", systemImage: "figure.strengthtraining.traditional") {
                        today
                    }
                    Tab("History", systemImage: "calendar") {
                        HistoryScreen()
                    }
                    Tab("Progress", systemImage: "chart.line.uptrend.xyaxis") {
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
        // The rest's end as a local notification, so it still buzzes with the screen off.
        .onChange(of: model.restEnds) { _, end in
            if let end, end.timeIntervalSinceNow > 1 {
                RestNotifications.schedule(at: end, body: "Rest done \u{00B7} " + (model.restNextText ?? "next set"))
            } else {
                RestNotifications.cancel()
            }
        }
        .fullScreenCover(isPresented: Binding(
            get: { model.showTutorial && !showIntro },
            set: { if !$0 { model.finishTutorial() } }
        )) {
            TutorialView(onDone: { model.finishTutorial() })
        }
        .sheet(isPresented: $showSummary) {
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
