import SwiftUI

@main
struct DossierApp: App {
    @StateObject private var log = LogModel()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        Theme.registerFonts()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(log)
                .preferredColorScheme(.dark)
        }
        .onChange(of: scenePhase) { _, phase in
            // Write the log out as soon as the app leaves the foreground, without waiting for the debounce.
            if phase == .active {
                log.syncLiveActivity()
            } else {
                log.saveNow()
                WorkoutSession.shared.flush()
            }
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var log: LogModel
    @StateObject private var tutorial = TutorialGate()
    @State private var showIntro = true

    var body: some View {
        ZStack {
            EditorScreen()
            if showIntro {
                // Never blocks taps: the log underneath can be used straight away, as on the web.
                IntroView {
                    showIntro = false
                    if !TutorialGate.seen { tutorial.present() }
                }
                .allowsHitTesting(false)
            }
            if tutorial.presented {
                TutorialView { tutorial.dismiss() }
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
        .environmentObject(tutorial)
        .background(Theme.background)
        .animation(Theme.ease(0.24), value: tutorial.presented)
        .onAppear { log.syncLiveActivity() }
    }
}
