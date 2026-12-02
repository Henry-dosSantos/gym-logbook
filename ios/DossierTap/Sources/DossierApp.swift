import SwiftUI

@main
struct DossierApp: App {
    @StateObject private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .tint(Theme.text)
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
    @State private var sheet: RootSheet?

    var body: some View {
        ZStack {
            NavigationStack {
                Group {
                    if model.inWorkout {
                        WorkoutView()
                            .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity),
                                                    removal: .opacity))
                    } else {
                        HomeView()
                            .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(Theme.background)
                .toolbar { toolbar }
            }
            .animation(Theme.spring, value: model.inWorkout)

            if showIntro {
                // Never blocks taps: the app underneath can be used straight away.
                IntroView { showIntro = false }
                    .allowsHitTesting(false)
            }
        }
        // The toolbar buttons are system-styled, so tick when one of them opens a sheet.
        .sensoryFeedback(.impact(weight: .light), trigger: sheet) { _, new in new != nil }
        .sheet(item: $sheet) { which in
            Group {
                switch which {
                case .progress: ProgressScreen()
                case .settings: SettingsScreen()
                case .summary: SummarySheet()
                }
            }
            .environmentObject(model)
        }
        .overlay(alignment: .top) {
            if let error = model.saveError {
                Text(error)
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .glassEffect(.regular, in: Capsule())
                    .padding(.top, 8)
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if model.inWorkout {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Finish") {
                    model.finish()
                    sheet = .summary
                }
                .fontWeight(.semibold)
            }
        } else {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Progress", systemImage: "chart.line.uptrend.xyaxis") { sheet = .progress }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Settings", systemImage: "gearshape") { sheet = .settings }
            }
        }
    }
}

enum RootSheet: String, Identifiable {
    case progress, settings, summary
    var id: String { rawValue }
}
