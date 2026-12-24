import SwiftUI

/// The mark is drawn, then its three lines part and sweep off the screen, the outer one first, with the app between
/// them. The screen underneath is live throughout. Let SwiftUI remove the cover when that actually finishes, including
/// when the system shortens or skips the animation.
struct IntroView: View {
    let onFinish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var phase
    @State private var playing = false

    var body: some View {
        Opening(time: reduceMotion ? OpeningLines.whole : playing ? OpeningLines.end : 0, light: colorScheme == .light)
            .ignoresSafeArea()
            // A plain fade only under Reduce Motion.
            .opacity(reduceMotion && playing ? 0 : 1)
            .accessibilityHidden(true)
            .task(id: phase) {
                // Let the initial tab layout finish before starting the sweep on a cold launch.
                guard phase != .background, !playing else { return }
                // Something of iOS's over the app from the start (a question, a call) keeps it inactive: the first
                // screen still comes up behind it instead of staying black until that is answered.
                if phase == .active { await Task.yield() } else { try? await Task.sleep(for: .seconds(1)) }
                guard !Task.isCancelled else { return }
                let play = reduceMotion ? Animation.easeInOut(duration: 0.18).delay(0.08)
                    : .linear(duration: OpeningLines.end)
                withAnimation(play, completionCriteria: .removed) {
                    playing = true
                } completion: {
                    onFinish()
                    LaunchGate.open()
                }
            }
    }
}

/// One moment of the opening, `time` seconds in. One clock runs all of it, so the lines set off from exactly where the
/// drawing left them. A Canvas, as the lines end far outside the screen and it draws no more than the screen.
private struct Opening: View, Animatable {
    var time: Double
    let light: Bool
    var animatableData: Double {
        get { time }
        set { time = newValue }
    }

    var body: some View {
        ZStack {
            // Matches LaunchBackground while the window switches to the saved app appearance.
            if time <= OpeningLines.whole { Color.black.transition(.identity) }
            Canvas { canvas, size in
                let now = OpeningLines(time: time, light: light, screen: size)
                canvas.fill(now.cover(CGRect(origin: .zero, size: size)), with: .color(.black),
                            style: FillStyle(eoFill: true))
                canvas.fill(now.white, with: .color(.white))
            }
        }
    }
}

/// Where the three lines are at one moment. Around each goes a thin black edge, half of the mark's own gap, so a white
/// line stays clear of the white words it crosses.
private struct OpeningLines {
    /// The mark is whole and its lines start to part; the last of them has left the screen.
    static let whole = 0.44, end = 0.96

    private struct Line {
        var radii: ClosedRange<CGFloat>
        var angles: ClosedRange<Double>
        /// The black along its outer side, and along its inner one.
        var edge: CGFloat, innerEdge: CGFloat
        /// How much of it is still white. On a light app the white closes up as the line sets off and leaves it black:
        /// white lines could not be seen there.
        var white: CGFloat
    }

    private let hub: CGPoint
    private let lines: [Line]
    private let parting: Bool

    init(time: Double, light: Bool, screen: CGSize) {
        let mark: CGFloat = 192, unit = mark / 1024
        let settled: CGFloat = Spring(duration: 0.42, bounce: 0.18).value(target: 1, time: time)
        let grown = (0.86 + 0.14 * settled) * unit
        let gone = max(0, time - Self.whole) / (Self.end - Self.whole)
        // They leave at speed: slowed to a stop, the last ones hung in the corners.
        let sweep = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.45, y: 0), endControlPoint: UnitPoint(x: 0.6, y: 0.75))
        let draw = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.26, y: 0), endControlPoint: UnitPoint(x: 0.16, y: 1))

        // Their center goes off to the left as they grow, which flattens them. Only growing, they were a circle
        // opening from the middle again.
        let from = screen.width / 2 + mark * (DossierPlate.hub.x - 0.5), to = -0.6 * screen.width
        hub = CGPoint(x: from + (to - from) * sweep.value(at: min(1, gone / 0.9)), y: screen.height / 2)
        let far = hypot(screen.width - to, screen.height / 2) + 4

        lines = DossierPlate.lines.enumerated().map { index, radii in
            let part = CGFloat(sweep.value(at: min(1, max(0, (gone - 0.1 * Double(2 - index)) / 0.8))))
            let inner = radii.lowerBound * grown, width = (radii.upperBound - radii.lowerBound) * grown
            let start = inner + (far - inner) * part
            let edge = 8 * grown + (3 - 8 * grown) * min(1, 4 * part)
            let drawn = 180 * draw.value(at: min(1, max(0, (time - 0.04 * Double(index)) / 0.3)))
            return Line(radii: start...(start + width * (1 + part)),
                        angles: index == 1 ? (90 - drawn)...90 : -90...(drawn - 90),
                        edge: edge,
                        // The bore is black through and through until the inner line moves.
                        innerEdge: index == 0 ? inner + (edge - inner) * min(1, 6 * part) : edge,
                        white: light ? 1 - UnitCurve.easeInOut.value(at: min(1, part / 0.18)) : 1)
        }
        parting = gone > 0
    }

    /// The black in front of the app: all of the screen but the room between the lines.
    func cover(_ screen: CGRect) -> Path {
        var path = Path(screen.insetBy(dx: -1, dy: -1))
        guard parting else { return path }
        var inner: CGFloat = 0
        for line in lines {
            let outer = line.radii.lowerBound - line.innerEdge
            if outer - inner > 0.01 { path.addBand(around: hub, inner...outer) }
            inner = line.radii.upperBound + line.edge
        }
        return path
    }

    var white: Path {
        var path = Path()
        for line in lines where line.white > 0.001 && line.angles.upperBound > line.angles.lowerBound {
            let gone = (line.radii.upperBound - line.radii.lowerBound) * (1 - line.white) / 2
            path.addBand(around: hub, (line.radii.lowerBound + gone)...(line.radii.upperBound - gone), line.angles)
        }
        return path
    }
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
