import DossierCore
import SwiftUI

/// One session on the strip, or the goal.
struct StripPoint: Equatable {
    let date: Date
    let load: Double
}

/// The stretch of time under a finger that is moving or zooming the chart. Only what moves reads it: the plot, the window
/// on the strip and the dates. Kept in the chart's own state, every step of a drag had the readout, the places, the goal
/// and the accessibility chart worked out again, too much for 120 frames a second (Henry, 2026-12-27).
@MainActor @Observable final class LiveWindow {
    /// Nil when no finger is on it: the chart's own zoom, or its period, is shown.
    var shown: ClosedRange<Date>?
}

/// The whole line, small, under the chart (Henry's pick, 2026-12-27): a window on it is what the chart shows. Its middle
/// moves it through time, its ends zoom, and no finger is ever on the part being looked at.
struct HistoryStrip: View {
    let line: [StripPoint]
    let goal: StripPoint?
    /// What the strip runs over, and the stretch of it in the chart with no finger on it.
    let whole: ClosedRange<Date>
    let window: ClosedRange<Date>
    let live: LiveWindow
    /// What the finger holds, and how far it has gone across, in time.
    let pulled: (StripGrip, TimeInterval) -> Void
    let ended: () -> Void
    /// A tap beside the window: it comes there, this much later or earlier.
    let moved: (TimeInterval) -> Void

    /// What the finger holds, and its place when it took hold.
    @State private var held: (grip: StripGrip, x: CGFloat)?

    static let height: CGFloat = 52

    var body: some View {
        GeometryReader { geo in
            let scale = StripScale(bounds: whole, width: geo.size.width)
            StripLine(line: line, goal: goal, whole: whole).equatable()
                .background(Theme.tile)
                .clipShape(StripWindow.shape)
                .overlay { LiveStripWindow(live: live, window: window, scale: scale, held: held != nil) }
                // A little past its edges: at either end of the strip half of a fingertip is outside it.
                .contentShape(Rectangle().inset(by: -8))
                .onTapGesture { point in
                    let (left, right) = scale.edges(window)
                    if point.x < left || point.x > right { moved(scale.time(point.x - (left + right) / 2)) }
                }
                // A drag up or down that starts here scrolls the page.
                .gesture(SidewaysScrub(changed: { point, across in
                    let from = point.x - across
                    let now = held ?? (scale.grip(at: from, window), from)
                    if held == nil { held = now }
                    pulled(now.grip, scale.time(point.x - now.x))
                }, ended: { _ in
                    held = nil
                    ended()
                }, rest: 0.2))
        }
        .frame(height: Self.height)
        .reservesHorizontalDrag()
        .sensoryFeedback(.selection, trigger: held != nil) { _, now in now }
        .accessibilityElement()
        .accessibilityLabel("Time shown")
        .accessibilityValue("\(window.lowerBound.dayAndYear) to \(window.upperBound.dayAndYear)")
        .accessibilityAdjustableAction { direction in
            let shown = window.upperBound.timeIntervalSince(window.lowerBound)
            moved(direction == .increment ? shown : -shown)
        }
    }
}

/// Reads the finger's window, and nothing else does on the strip.
private struct LiveStripWindow: View {
    let live: LiveWindow
    let window: ClosedRange<Date>
    let scale: StripScale
    let held: Bool

    var body: some View {
        let (left, right) = scale.edges(live.shown ?? window)
        StripWindow(left: left, right: right, lift: held ? 1 : 0)
            .animation(Theme.quick, value: held)
            .allowsHitTesting(false)
    }
}

/// The window and what stands back beside it, in one drawing: nothing is laid out again while it moves.
private struct StripWindow: View, Animatable {
    static let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)

    var left: Double
    var right: Double
    /// 1 under a finger: the edge is thicker.
    var lift: Double

    var animatableData: AnimatablePair<AnimatablePair<Double, Double>, Double> {
        get { AnimatablePair(AnimatablePair(left, right), lift) }
        set {
            left = newValue.first.first
            right = newValue.first.second
            lift = newValue.second
        }
    }

    var body: some View {
        Canvas { context, size in
            let whole = CGRect(origin: .zero, size: size)
            let window = CGRect(x: left, y: 0, width: max(1, right - left), height: size.height)
            var beside = Path(whole)
            beside.addPath(Self.shape.path(in: window))
            var shade = context
            shade.clip(to: Self.shape.path(in: whole))
            shade.fill(beside, with: .color(Theme.tile.opacity(0.7)), style: FillStyle(eoFill: true))
            let edge = 2.5 + lift
            context.stroke(Self.shape.path(in: window.insetBy(dx: edge / 2, dy: edge / 2)), with: .color(Theme.text), lineWidth: edge)
            // A grip at each end.
            for x in [window.minX + 8, window.maxX - 8] {
                let grip = CGRect(x: x - 2, y: size.height / 2 - 9, width: 4, height: 18)
                context.fill(Path(roundedRect: grip, cornerRadius: 2), with: .color(Theme.text))
            }
        }
    }
}

/// Drawn again only for another line, not while the window moves over it.
private struct StripLine: View, Equatable {
    let line: [StripPoint]
    let goal: StripPoint?
    let whole: ClosedRange<Date>

    var body: some View {
        Canvas { context, size in
            let loads = line.map(\.load) + (goal.map { [$0.load] } ?? [])
            guard let low = loads.min(), let high = loads.max() else { return }
            let span = max(1, whole.upperBound.timeIntervalSince(whole.lowerBound)), inset = 9.0
            func place(_ point: StripPoint) -> CGPoint {
                CGPoint(x: point.date.timeIntervalSince(whole.lowerBound) / span * size.width,
                        y: high == low ? size.height / 2 : inset + (size.height - inset * 2) * (high - point.load) / (high - low))
            }
            let points = line.map(place)
            guard let first = points.first, let last = points.last else { return }
            var path = Path()
            path.move(to: first)
            for (a, b) in zip(points, points.dropFirst()) {
                let dx = (b.x - a.x) * 0.25
                path.addCurve(to: b, control1: CGPoint(x: a.x + dx, y: a.y), control2: CGPoint(x: b.x - dx, y: b.y))
            }
            var area = path
            area.addLine(to: CGPoint(x: last.x, y: size.height))
            area.addLine(to: CGPoint(x: first.x, y: size.height))
            area.closeSubpath()
            context.fill(area, with: .linearGradient(Gradient(colors: [Theme.text.opacity(0.22), Theme.text.opacity(0)]),
                                                     startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            context.stroke(path, with: .color(Theme.text), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            if let goal {
                let spot = place(goal)
                var rule = Path()
                rule.move(to: last)
                rule.addLine(to: spot)
                context.stroke(rule, with: .color(Theme.mid), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                context.fill(Path(ellipseIn: CGRect(x: spot.x - 5, y: spot.y - 2.5, width: 5, height: 5)), with: .color(Theme.accent))
            }
        }
    }
}
