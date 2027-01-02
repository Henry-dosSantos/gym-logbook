import SwiftUI

/// The system's spinner for a wait nobody can time. It comes up only once the wait has gone on for a moment: most are over
/// before that, and a spinner that comes and goes at once is a flicker that says nothing.
struct Waiting: View {
    /// In an export row, keep the symbol's space even at larger text sizes.
    var symbol: String? = nil
    @State private var shown = false

    var body: some View {
        ZStack {
            if let symbol {
                Image(systemName: symbol)
                    .opacity(shown ? 0 : 1)
                    .accessibilityHidden(true)
            }
            if shown {
                ProgressView()
                    .accessibilityLabel("Preparing file")
                    .transition(Theme.grow())
            }
        }
        .task {
            do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
            withAnimation(Theme.reduceMotion ? nil : Theme.snappy) { shown = true }
        }
    }
}

/// Only the full import page lights up. The blur stays still as the opacity changes.
struct FileEdgeGlow: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Group {
            if reduceMotion || reduceTransparency || phase != .active {
                rim
            } else {
                rim.phaseAnimator([false, true]) { content, bright in
                    content.opacity(bright ? 1 : 0.55)
                } animation: { _ in .easeInOut(duration: 1.35) }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var rim: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.radiusLarge, style: .continuous)
        let orange = Theme.finished
        let light = LinearGradient(colors: [orange, orange.opacity(0.3), orange],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
        return ZStack {
            if reduceTransparency {
                shape.strokeBorder(orange, lineWidth: 1)
            } else {
                shape.stroke(light, lineWidth: 22)
                    .blur(radius: 15)
                    .opacity(0.62)
                shape.stroke(light, lineWidth: 6)
                    .blur(radius: 3)
                shape.strokeBorder(light, lineWidth: 1.5)
            }
        }
        .clipShape(shape)
    }
}
