import SwiftUI

/// The screen underneath is live throughout. Let SwiftUI remove the cover when the fade
/// actually finishes, including when the system shortens or skips the animation.
struct IntroView: View {
    let onFinish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @State private var playing = false

    var body: some View {
        ZStack {
            // Match LaunchBackground while the window switches to the saved app appearance.
            Color.black.opacity(playing ? 0 : 1)

            DossierPlate(size: 192, drawn: reduceMotion || playing)
                .foregroundStyle(.white)
                .scaleEffect(reduceMotion || playing ? 1 : 0.86, anchor: DossierPlate.hub)
                .animation(.spring(duration: 0.42, bounce: 0.18), value: playing)
                // Clear the mark just ahead of the backdrop so it never obscures the first screen.
                .opacity(playing ? 0 : 1)
                .animation(.easeInOut(duration: 0.14).delay(reduceMotion ? 0.06 : 0.41), value: playing)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .task(id: phase) {
            // Let the initial tab layout finish before starting the sweep on a cold launch.
            guard phase != .background, !playing else { return }
            // Something of iOS's over the app from the start (a question, a call) keeps it inactive: the first
            // screen still comes up behind it instead of staying black until that is answered.
            if phase == .active { await Task.yield() } else { try? await Task.sleep(for: .seconds(1)) }
            guard !Task.isCancelled else { return }
            let reveal = Animation.easeInOut(duration: 0.18).delay(reduceMotion ? 0.08 : 0.46)
            withAnimation(reveal, completionCriteria: .removed) {
                playing = true
            } completion: {
                onFinish()
                LaunchGate.open()
            }
        }
    }
}

/// The three solid bands of design/app-icon/AppIcon-4B.svg in its 1024-unit coordinate space.
/// Flat stroke ends leave a straight spine. The two 16-unit gaps and the 44-unit bore are clear.
struct DossierPlate: View {
    let size: CGFloat
    var drawn = true
    static let hub = UnitPoint(x: 352.0 / 1024, y: 0.5)

    var body: some View {
        ZStack {
            band(44...110, delay: 0)
            band(126...254, delay: 0.04, reverse: true)
            band(270...340, delay: 0.08)
        }
        .frame(width: size, height: size)
    }

    private func band(_ radii: ClosedRange<CGFloat>, delay: Double, reverse: Bool = false) -> some View {
        let unit = size / 1024
        let radius = (radii.lowerBound + radii.upperBound) / 2
        let start = Angle.degrees(reverse ? 90 : -90)
        return Path { path in
            path.addArc(center: CGPoint(x: size * Self.hub.x, y: size * Self.hub.y),
                        radius: radius * unit, startAngle: start, endAngle: -start, clockwise: reverse)
        }
        .trim(from: 0, to: drawn ? 1 : 0)
        .stroke(lineWidth: (radii.upperBound - radii.lowerBound) * unit)
        .animation(.timingCurve(0.26, 0, 0.16, 1, duration: 0.30).delay(delay), value: drawn)
    }
}

/// Work that can wait until the launch intro has finished, so nothing heavy runs on the main thread while the
/// mark is moving (a blocked frame there shows as a jump). Runs at once if the intro is already over.
@MainActor
enum LaunchGate {
    private static var isOpen = false
    private static var waiting: [() -> Void] = []
    /// How long building the other pages waits once the gate opens. After setup a card comes up first: built before
    /// it, they held up Start's answer by more than a second on a slow Mac, and the card came over the leaving setup.
    private(set) static var calm: TimeInterval = 0

    static func afterIntro(_ work: @escaping () -> Void) {
        if isOpen { work() } else { waiting.append(work) }
    }

    /// Returns once the intro has gone, or setup has faded out to the app.
    static func opened() async {
        await withCheckedContinuation { go in afterIntro { go.resume() } }
    }

    /// Setup is about to fade out to the app: closed until `open`.
    static func hold() {
        isOpen = false
        calm = 1.2
    }

    static func open() {
        guard !isOpen else { return }
        isOpen = true
        let queued = waiting
        waiting = []
        queued.forEach { $0() }
        calm = 0
    }
}
