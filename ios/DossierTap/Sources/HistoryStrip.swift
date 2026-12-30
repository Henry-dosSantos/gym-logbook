import DossierCore
import SwiftUI
import UIKit.UIGestureRecognizerSubclass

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
    /// How the chart follows them there. It changes only together with `shown`, and stays for the last of its glide.
    @ObservationIgnored var glide: ZoomGlide?
    /// Changes once a finger that raced along stops without lifting: the height fits what is shown again.
    private(set) var rests = 0
    @ObservationIgnored private var rest: Task<Void, Never>?
    /// How many fingers hold the window on the strip. Only that window reads it.
    private(set) var fingers = 0
    /// What they hold. Nothing is drawn from it.
    @ObservationIgnored var pull: StripPull?
    /// They came down while others had the chart: they hold nothing until they have all lifted.
    @ObservationIgnored var idle = false

    /// How many times longer a stretch the chart shows while the window races along the strip (`ZoomGlide.opening`).
    func opening(within whole: ClosedRange<Date>) -> Double {
        guard let shown, pull != nil else { return 0 }
        return glide?.opening(of: shown, within: whole) ?? 0
    }

    func hold(_ count: Int) {
        if fingers != count { withAnimation(Theme.quick) { fingers = count } }
    }

    /// The chart looks far past its sides only while it races (`ZoomGlide`). A finger held still sends nothing more, so
    /// this asks again a moment after its last move. `change`: how the plot takes it.
    func looksAgain(_ change: @escaping @MainActor (() -> Void) -> Void) {
        rest?.cancel()
        guard let window = shown, let margin = glide?.margin, margin > 0.7 else { return }
        rest = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled, let self, shown == window, glide != nil else { return }
            glide?.rest()
            change { self.rests += 1 }
        }
    }

    /// The fingers on the strip are gone.
    func letGo() {
        pull = nil
        idle = false
        hold(0)
    }
}

/// The whole line, small, under the chart (Henry's pick, 2026-12-27): a window on it is what the chart shows. Its middle
/// moves it through time, its ends zoom, one finger on each if you like (`StripPull`), and no finger is ever on the part
/// being looked at.
struct HistoryStrip: View {
    let line: [StripPoint]
    let goal: StripPoint?
    /// What the strip runs over, and the stretch of it in the chart with no finger on it.
    let whole: ClosedRange<Date>
    let window: ClosedRange<Date>
    let live: LiveWindow
    /// The fingers on it have moved, or are others than before.
    let pulled: ([StripFinger], StripScale) -> Void
    let ended: () -> Void
    /// A tap beside the window: it comes there, this much later or earlier.
    let moved: (TimeInterval) -> Void

    static let height: CGFloat = 52

    var body: some View {
        GeometryReader { geo in
            let scale = StripScale(bounds: whole, width: geo.size.width)
            StripLine(line: line, goal: goal, whole: whole).equatable()
                .background(Theme.tile)
                .clipShape(StripWindow.shape)
                .overlay { LiveStripWindow(live: live, window: window, scale: scale) }
                // A little past its edges: at either end of the strip half of a fingertip is outside it.
                .contentShape(Rectangle().inset(by: -8))
                .onTapGesture { point in
                    // Not a second finger's, while the first holds the window.
                    guard live.pull == nil else { return }
                    let (left, right) = scale.edges(window)
                    if point.x < left || point.x > right { moved(scale.time(point.x - (left + right) / 2)) }
                }
                // A drag up or down that starts here scrolls the page.
                .gesture(StripTouch(changed: { pulled($0, scale) }, ended: ended))
        }
        .frame(height: Self.height)
        .reservesHorizontalDrag()
        .accessibilityElement()
        .accessibilityLabel("Time shown")
        .accessibilityValue("\(window.lowerBound.dayAndYear) to \(window.upperBound.dayAndYear)")
        .accessibilityAdjustableAction { direction in
            let shown = window.upperBound.timeIntervalSince(window.lowerBound)
            moved(direction == .increment ? shown : -shown)
        }
    }
}

/// Reads the fingers' window, and nothing else does on the strip.
private struct LiveStripWindow: View {
    let live: LiveWindow
    let window: ClosedRange<Date>
    let scale: StripScale

    var body: some View {
        let (left, right) = scale.edges(live.shown ?? window)
        HeldWindow(lift: live.fingers > 0 ? 1 : 0, left: left, right: right)
            .allowsHitTesting(false)
            .sensoryFeedback(.selection, trigger: live.fingers) { old, new in new > old }
    }
}

/// The edge gets thicker by itself: the window is under the fingers from the first point, with no animation of its own, and
/// both in one would cut that short.
private struct HeldWindow: View, Animatable {
    /// 1 under a finger.
    var lift: Double
    let left: Double
    let right: Double

    var animatableData: Double {
        get { lift }
        set { lift = newValue }
    }

    var body: some View { StripWindow(left: left, right: right, lift: lift) }
}

/// The window and what stands back beside it, in one drawing: nothing is laid out again while it moves.
private struct StripWindow: View, Animatable {
    static let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)

    var left: Double
    var right: Double
    /// 1 under a finger: the edge is thicker.
    let lift: Double

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(left, right) }
        set {
            left = newValue.first
            right = newValue.second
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

/// One or two fingers on the strip. The first is a drag once it goes sideways or rests a moment; one that goes up or down
/// first scrolls the page (as in `SidewaysDrag`). A second beside it takes hold as it lands, and so do two landing together.
final class StripDrag: UIGestureRecognizer {
    private struct Finger {
        let touch: UITouch
        let id: Int
        let landed: CGPoint
    }

    /// The fingers down, the first to land first.
    private var down: [Finger] = []
    private var landings = 0
    /// From the window's points to the strip's own, once it has begun. The strip does not move sideways under the fingers.
    fileprivate var offset: CGFloat?

    fileprivate func fingers(_ offset: CGFloat) -> [StripFinger] {
        down.map { StripFinger(id: $0.id, landed: $0.landed.x + offset, x: Self.place($0.touch).x + offset) }
    }

    /// Halfway between the fingers, in the window.
    fileprivate var middle: CGFloat { down.map { Self.place($0.touch).x }.reduce(0, +) / CGFloat(max(1, down.count)) }

    /// Where a finger is in the window. Zoomed in, a third of a point on the strip is days on the chart, so not rounded to
    /// the screen's pixels where the iPhone knows better.
    private static func place(_ touch: UITouch) -> CGPoint { touch.preciseLocation(in: nil) }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        // The last fingers can still be here: `reset()` does not always come before the next one lands.
        down.removeAll { $0.touch.phase == .ended || $0.touch.phase == .cancelled }
        for touch in touches {
            guard down.count < 2 else {
                ignore(touch, for: event)
                continue
            }
            landings += 1
            down.append(Finger(touch: touch, id: landings, landed: Self.place(touch)))
        }
        NSObject.cancelPreviousPerformRequests(withTarget: self)
        if down.count == 2 {
            if state == .possible { state = .began } else if state == .began || state == .changed { state = .changed }
        } else {
            perform(#selector(rested), with: nil, afterDelay: 0.2, inModes: [.common])
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let first = down.first, down.contains(where: { touches.contains($0.touch) }) else { return }
        guard state == .possible else {
            if state == .began || state == .changed { state = .changed }
            return
        }
        let now = Self.place(first.touch)
        switch dragWay(dx: now.x - first.landed.x, dy: now.y - first.landed.y, reach: StripPull.reach, slack: 6, ratio: 1.5) {
        case .undecided: break
        case .upright: state = .failed
        case .sideways: state = .began
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { lifted(touches, .ended) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { lifted(touches, .cancelled) }

    private func lifted(_ touches: Set<UITouch>, _ end: UIGestureRecognizer.State) {
        let before = down.count
        down.removeAll { touches.contains($0.touch) }
        guard down.count < before else { return }
        guard state == .began || state == .changed else {
            state = .failed
            return
        }
        // The one still down goes on.
        state = down.isEmpty ? end : .changed
    }

    override func reset() {
        super.reset()
        NSObject.cancelPreviousPerformRequests(withTarget: self)
        down = []
        offset = nil
    }

    @objc private func rested() {
        if state == .possible, !down.isEmpty { state = .began }
    }

    override func location(in view: UIView?) -> CGPoint {
        guard !down.isEmpty else { return super.location(in: view) }
        let places = down.map { $0.touch.preciseLocation(in: view) }, count = CGFloat(places.count)
        return CGPoint(x: places.map(\.x).reduce(0, +) / count, y: places.map(\.y).reduce(0, +) / count)
    }
}

private struct StripTouch: UIGestureRecognizerRepresentable {
    let changed: ([StripFinger]) -> Void
    let ended: () -> Void

    /// The page's scroll and going back wait until the first finger has decided.
    @MainActor final class Rules: NSObject, UIGestureRecognizerDelegate {
        private func oneFinger(_ other: UIGestureRecognizer) -> Bool {
            (other as? UIPanGestureRecognizer).map { $0.minimumNumberOfTouches < 2 } ?? false
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool { oneFinger(other) }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { !oneFinger(other) }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Rules { Rules() }

    func makeUIGestureRecognizer(context: Context) -> StripDrag {
        let drag = StripDrag()
        drag.delegate = context.coordinator
        return drag
    }

    func handleUIGestureRecognizerAction(_ drag: StripDrag, context: Context) {
        switch drag.state {
        case .began, .changed:
            let offset = drag.offset ?? context.converter.localLocation.x - drag.middle
            drag.offset = offset
            changed(drag.fingers(offset))
        case .ended, .cancelled, .failed: ended()
        default: break
        }
    }
}
