import SwiftUI

/// The screen underneath is live throughout: once the plate is drawn, its bore opens until the app shows through all of
/// it. Let SwiftUI remove the cover when that actually finishes, including when the system shortens or skips the animation.
struct IntroView: View {
    let onFinish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @State private var playing = false

    var body: some View {
        ZStack {
            // Match LaunchBackground while the window switches to the saved app appearance.
            Color.black

            DossierPlate(size: 192, drawn: reduceMotion || playing)
                .foregroundStyle(.white)
                .scaleEffect(reduceMotion || playing ? 1 : 0.86, anchor: DossierPlate.hub)
                .animation(.spring(duration: 0.42, bounce: 0.18), value: playing)
        }
        .ignoresSafeArea()
        // A plain fade only under Reduce Motion.
        .opacity(reduceMotion && playing ? 0 : 1)
        .mask {
            Opened(part: playing && !reduceMotion ? 1 : 0).fill(style: FillStyle(eoFill: true)).ignoresSafeArea()
        }
        .accessibilityHidden(true)
        .task(id: phase) {
            // Let the initial tab layout finish before starting the sweep on a cold launch.
            guard phase != .background, !playing else { return }
            // Something of iOS's over the app from the start (a question, a call) keeps it inactive: the first
            // screen still comes up behind it instead of staying black until that is answered.
            if phase == .active { await Task.yield() } else { try? await Task.sleep(for: .seconds(1)) }
            guard !Task.isCancelled else { return }
            let reveal = reduceMotion ? Animation.easeInOut(duration: 0.18).delay(0.08)
                : .timingCurve(0.5, 0, 0.3, 1, duration: 0.34).delay(0.42)
            withAnimation(reveal, completionCriteria: .removed) {
                playing = true
            } completion: {
                onFinish()
                LaunchGate.open()
            }
        }
    }
}

/// Everything but a round hole around the plate's bore. The hole starts at nothing and ends past the furthest corner.
private struct Opened: Shape {
    var part: CGFloat
    var animatableData: CGFloat {
        get { part }
        set { part = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        guard part > 0 else { return path }
        // The plate stands in the middle of the screen, its bore a little left of that.
        let center = CGPoint(x: rect.midX + 192 * (DossierPlate.hub.x - 0.5), y: rect.midY)
        let radius = part * hypot(rect.width / 2 + abs(center.x - rect.midX), rect.height / 2 + 2)
        path.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius))
        return path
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
    /// Setup is handing over to the app, and until when the screen moves after that (`CACurrentMediaTime`).
    private static var held = false
    private static var movesUntil: TimeInterval = 0

    static func afterIntro(_ work: @escaping () -> Void) {
        if isOpen { work() } else { waiting.append(work) }
    }

    /// Returns once the intro has gone, or setup has given way to the app.
    static func opened() async {
        await withCheckedContinuation { go in afterIntro { go.resume() } }
    }

    /// For work heavy enough to stop a slide. After setup Today shows and a card comes up: the other pages, built
    /// before that, held up Start's answer by more than a second on a slow Mac, and the widgets' file stopped the card.
    static func whenCalm(_ work: @escaping () -> Void) {
        afterIntro {
            let wait = movesUntil - CACurrentMediaTime()
            if wait > 0 { DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: work) } else { work() }
        }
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
