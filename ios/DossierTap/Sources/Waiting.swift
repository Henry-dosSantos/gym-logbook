import SwiftUI

/// The system's spinner for a wait nobody can time. It comes up only once the wait has gone on for a moment: most are over
/// before that, and a spinner that comes and goes at once is a flicker that says nothing.
struct Waiting: View {
    @State private var shown = false

    var body: some View {
        ZStack {
            if shown {
                ProgressView()
                    .preference(key: WaitVisible.self, value: true)
                    .transition(Theme.grow())
            }
        }
        .task {
            do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
            withAnimation(Theme.reduceMotion ? nil : Theme.snappy) { shown = true }
        }
    }
}

/// Let the enclosing row light up on the same frame as its spinner, with just one delay.
struct WaitVisible: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

/// The edges breathe together. Only the opacity changes, so the blur stays still.
struct FileEdgeGlow: View {
    var compact = false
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
        let shape = RoundedRectangle(cornerRadius: compact ? Theme.radius : Theme.radiusLarge, style: .continuous)
        let orange = Theme.finished
        let light = LinearGradient(colors: [orange, orange.opacity(0.3), orange],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
        return ZStack {
            if reduceTransparency {
                shape.strokeBorder(orange, lineWidth: 1)
            } else {
                shape.stroke(light, lineWidth: compact ? 8 : 22)
                    .blur(radius: compact ? 5 : 15)
                    .opacity(0.62)
                shape.stroke(light, lineWidth: compact ? 3 : 6)
                    .blur(radius: compact ? 1.5 : 3)
                shape.strokeBorder(light, lineWidth: compact ? 1 : 1.5)
            }
        }
        .clipShape(shape)
    }
}
