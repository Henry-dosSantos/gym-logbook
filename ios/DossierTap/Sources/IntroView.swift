import SwiftUI

/// The mark's lines draw in on black, and the whole of it fades into the app. Nothing waits for it: the app under it is
/// ready before its first line and takes taps throughout, so it stays no longer than it takes to be seen. Let SwiftUI
/// remove the cover when the fade actually finishes, including when the system shortens or skips the animation.
struct IntroView: View {
    let onFinish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @State private var playing = false

    var body: some View {
        // Reduce Motion: the whole mark, standing still, then the same fade.
        Opening(time: playing ? Opening.end : reduceMotion ? Opening.fades : 0)
            .ignoresSafeArea()
            .accessibilityHidden(true)
            .task(id: phase) {
                // Let the initial tab layout finish before the first line on a cold launch.
                guard phase != .background, !playing else { return }
                // Something of iOS's over the app from the start (a question, a call) keeps it inactive: the first
                // screen still comes up behind it instead of staying black until that is answered.
                if phase == .active { await Task.yield() } else { try? await Task.sleep(for: .seconds(1)) }
                guard !Task.isCancelled else { return }
                let play = reduceMotion ? Animation.linear(duration: Opening.end - Opening.fades).delay(0.08)
                    : .linear(duration: Opening.end)
                withAnimation(play, completionCriteria: .removed) {
                    playing = true
                } completion: {
                    onFinish()
                    LaunchGate.open()
                }
            }
    }
}

/// One moment of the opening, `time` seconds in. One clock runs all of it. A single drawing, so the mark and the black
/// around it fade as one.
private struct Opening: View, Animatable {
    /// The last line is in at `drawn`. By `fades` it is a hair from there, so the fade takes over without a stop.
    static let drawn = 0.26, fades = 0.24, end = 0.44

    var time: Double
    var animatableData: Double {
        get { time }
        set { time = newValue }
    }

    var body: some View {
        Canvas { canvas, size in
            canvas.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black))
            canvas.fill(mark(in: size), with: .color(.white))
        }
        .opacity(1 - UnitCurve.easeInOut.value(at: Self.unit((time - Self.fades) / (Self.end - Self.fades))))
    }

    /// The three lines, each a little after the one inside it, the middle one from the other end.
    private func mark(in screen: CGSize) -> Path {
        let part = Self.unit(time / Self.drawn), size: CGFloat = 192
        let hub = CGPoint(x: screen.width / 2 + size * (DossierPlate.hub.x - 0.5), y: screen.height / 2)
        let scale = size / 1024 * (0.88 + 0.12 * CGFloat(1 - pow(1 - part, 3)))
        let draw = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.26, y: 0), endControlPoint: UnitPoint(x: 0.16, y: 1))
        var path = Path()
        for (index, line) in DossierPlate.lines.enumerated() {
            let turn = 180 * draw.value(at: Self.unit((part - 0.1 * Double(index)) / 0.8))
            guard turn > 0 else { continue }
            path.addBand(around: hub, line.lowerBound * scale...line.upperBound * scale,
                         index == 1 ? 90 - turn...90 : -90...(-90 + turn))
        }
        return path
    }

    private static func unit(_ value: Double) -> Double { min(1, max(0, value)) }
}

private extension Path {
    /// A piece of a ring, the right half of it unless told otherwise. Its ends are straight.
    mutating func addBand(around hub: CGPoint, _ radii: ClosedRange<CGFloat>, _ angles: ClosedRange<Double> = -90...90) {
        let start = Angle.degrees(angles.lowerBound), end = Angle.degrees(angles.upperBound)
        move(to: CGPoint(x: hub.x + radii.upperBound * cos(start.radians), y: hub.y + radii.upperBound * sin(start.radians)))
        addArc(center: hub, radius: radii.upperBound, startAngle: start, endAngle: end, clockwise: false)
        if radii.lowerBound > 0 {
            addArc(center: hub, radius: radii.lowerBound, startAngle: end, endAngle: start, clockwise: true)
        } else {
            addLine(to: hub)
        }
        closeSubpath()
    }
}

/// The three solid bands of design/app-icon/AppIcon-4B.svg in its 1024-unit coordinate space.
/// Flat stroke ends leave a straight spine. The two 16-unit gaps and the 44-unit bore are clear.
struct DossierPlate: View {
    let size: CGFloat
    static let hub = UnitPoint(x: 352.0 / 1024, y: 0.5)
    static let lines: [ClosedRange<CGFloat>] = [44...110, 126...254, 270...340]

    var body: some View {
        Path { path in
            for radii in Self.lines {
                path.addBand(around: CGPoint(x: size * Self.hub.x, y: size * Self.hub.y),
                             (radii.lowerBound * size / 1024)...(radii.upperBound * size / 1024))
            }
        }
        .frame(width: size, height: size)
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

    /// The intro has gone, and what setup set moving stands.
    static var isCalm: Bool { isOpen && CACurrentMediaTime() > movesUntil }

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

    /// Returns once nothing of the opening moves any more.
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
