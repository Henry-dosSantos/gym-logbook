import SwiftUI

/// The app opens straight on its first screen: no logo, no animation (Henry, 2026-12-27). What comes by itself waits
/// until iOS has finished opening the icon, about this long after the first screen is up.
struct OpensGate: ViewModifier {
    @Binding var launching: Bool
    @Environment(\.scenePhase) private var phase

    func body(content: Content) -> some View {
        content.task(id: phase) {
            // Started in the background, by the Watch for one, nothing is on screen yet.
            guard phase != .background, launching else { return }
            // Something of iOS's over the app from the start (a question, a call) keeps it inactive.
            try? await Task.sleep(for: .seconds(phase == .active ? 0.3 : 1))
            guard !Task.isCancelled else { return }
            launching = false
            LaunchGate.open()
        }
    }
}

/// Work that can wait until the app is on screen, so nothing heavy runs on the main thread while it comes up. Runs at
/// once if it is already there.
@MainActor
enum LaunchGate {
    private static var isOpen = false
    private static var waiting: [() -> Void] = []
    /// Setup is handing over to the app, and until when the screen moves after that (`CACurrentMediaTime`).
    private static var held = false
    private static var movesUntil: TimeInterval = 0

    /// The app is on screen, and what setup set moving stands.
    static var isCalm: Bool { isOpen && CACurrentMediaTime() > movesUntil }

    static func onceOpen(_ work: @escaping () -> Void) {
        if isOpen { work() } else { waiting.append(work) }
    }

    /// Returns once the app is on screen, or setup has given way to the app.
    static func opened() async {
        await withCheckedContinuation { go in onceOpen { go.resume() } }
    }

    /// For work heavy enough to stop a slide. After setup Today shows and a card comes up: the other pages, built
    /// before that, held up Start's answer by more than a second on a slow Mac, and the widgets' file stopped the card.
    static func whenCalm(_ work: @escaping () -> Void) {
        onceOpen {
            let wait = movesUntil - CACurrentMediaTime()
            if wait > 0 { DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: work) } else { work() }
        }
    }

    /// Returns once nothing of setup's end moves any more either.
    static func calm() async {
        await withCheckedContinuation { go in whenCalm { go.resume() } }
    }

    /// Setup is about to give way to the app: closed until `open`.
    static func hold() {
        isOpen = false
        held = true
    }

    static func open() {
        guard !isOpen else { return }
        isOpen = true
        if held { movesUntil = CACurrentMediaTime() + 1.4 }
        held = false
        let queued = waiting
        waiting = []
        queued.forEach { $0() }
    }
}
