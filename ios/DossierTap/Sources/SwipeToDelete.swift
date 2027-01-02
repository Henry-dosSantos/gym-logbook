import DossierCore
import SwiftUI
import UIKit.UIGestureRecognizerSubclass

/// A one-finger drag that is only ever sideways: it decides in the first few points, from where the finger landed
/// (`dragWay`), and anything going up or down fails at once, so the scroll view keeps it.
///
/// Not a UIPanGestureRecognizer: that one starts by itself 10 pt from where the finger landed, whichever way it went.
/// A thumb moving fast covers that between two touches, so a slanted scroll was a swipe before its direction had been
/// looked at (Henry, build 26: the plan and the warm-ups kept sliding sideways instead of scrolling).
final class SidewaysDrag: UIGestureRecognizer {
    /// How far across before it is a swipe, how far up or down before it is a scroll, and how much more across than
    /// up or down a swipe must be.
    var reach: CGFloat = 30
    var slack: CGFloat = 3
    var ratio: CGFloat = 2.5
    /// A finger that stays where it landed for this long takes it too, as a sideways one does.
    var rest: TimeInterval?
    /// Going back a page waits too, not only the scroll.
    var beforeAnyPan = false
    var allowsRightward = true
    /// The button under the finger claims it the moment it lands, which used to end the drag before it had moved: every
    /// swipe on a row was a tap. With this the drag stays in, and takes the finger from the button once it is sideways.
    var overTaps = false
    /// What claimed the finger while the drag was still deciding.
    private let claimed = NSHashTable<UIGestureRecognizer>.weakObjects()
    /// The finger's way so far, in the window: the view may move under it.
    private(set) var travel = CGVector.zero
    private var finger: UITouch?
    private var origin = CGPoint.zero
    private var recent: [(time: TimeInterval, x: CGFloat)] = []

    /// Points a second across, over the last moments before now.
    var speed: CGFloat {
        guard let first = recent.first, let last = recent.last, last.time - first.time > 0.004 else { return 0 }
        return (last.x - first.x) / (last.time - first.time)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches {
            // The last finger can still be here: `reset()` does not always come before the next one lands.
            if let finger, finger !== touch, finger.phase != .ended, finger.phase != .cancelled {
                ignore(touch, for: event)
                // Two fingers at once are a pinch.
                if rest != nil, state == .possible { state = .failed }
                continue
            }
            finger = touch
            origin = touch.location(in: nil)
            travel = .zero
            recent = [(touch.timestamp, 0)]
            NSObject.cancelPreviousPerformRequests(withTarget: self)
            if let rest { perform(#selector(rested), with: nil, afterDelay: rest, inModes: [.common]) }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let finger, touches.contains(finger) else { return }
        let point = finger.location(in: nil)
        travel = CGVector(dx: point.x - origin.x, dy: point.y - origin.y)
        recent.append((finger.timestamp, travel.dx))
        recent.removeAll { finger.timestamp - $0.time > 0.08 }
        guard state == .possible else {
            if state == .began || state == .changed { state = .changed }
            return
        }
        switch dragWay(dx: travel.dx, dy: travel.dy, reach: reach, slack: slack, ratio: ratio) {
        case .undecided: break
        case .upright: state = .failed
        case .sideways:
            guard travel.dx < 0 || allowsRightward else { state = .failed; return }
            state = .began
            // Switched off and on: the way to cancel another recognizer's touch.
            for other in claimed.allObjects where other.isEnabled {
                other.isEnabled = false
                other.isEnabled = true
            }
            claimed.removeAllObjects()
        }
    }

    /// Scrolls, holds, pinches and other sideways drags still end this one.
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool {
        let answer = super.canBePrevented(by: other)
        guard overTaps, answer, state == .possible, !(other is UIPanGestureRecognizer), !(other is UILongPressGestureRecognizer),
              !(other is UIPinchGestureRecognizer), !(other is SidewaysDrag) else { return answer }
        claimed.add(other)
        return false
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let finger, touches.contains(finger) else { return }
        // A finger that rested before it lifted is not flicking.
        recent.removeAll { finger.timestamp - $0.time > 0.08 }
        state = state == .began || state == .changed ? .ended : .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let finger, touches.contains(finger) else { return }
        state = state == .began || state == .changed ? .cancelled : .failed
    }

    override func reset() {
        super.reset()
        claimed.removeAllObjects()
        NSObject.cancelPreviousPerformRequests(withTarget: self)
        finger = nil
    }

    @objc private func rested() {
        if state == .possible, finger != nil { state = .began }
    }

    /// The scroll view waits for this drag to decide (a few points), so a vertical one still scrolls.
    @MainActor final class ScrollWaits: NSObject, UIGestureRecognizerDelegate {
        /// When a row's swipe began (see `RowSwipe`).
        var began = Date.distantPast

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            if (gestureRecognizer as? SidewaysDrag)?.beforeAnyPan == true { return Self.oneFinger(other) }
            return (other.view as? UIScrollView)?.panGestureRecognizer === other
        }

        private static func oneFinger(_ other: UIGestureRecognizer) -> Bool {
            (other as? UIPanGestureRecognizer).map { $0.minimumNumberOfTouches < 2 } ?? false
        }

        /// What takes a resting finger (the chart) leaves two of them to the pinch.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            (gestureRecognizer as? SidewaysDrag)?.rest != nil && !Self.oneFinger(other)
        }
    }
}

/// Sliding a finger across something on a page that scrolls (a slider). It starts sideways;
/// from there the finger may go anywhere. A drag that starts up or down scrolls the page.
struct SidewaysScrub: UIGestureRecognizerRepresentable {
    /// Where the finger is in this view, and how far it has gone across.
    let changed: (CGPoint, CGFloat) -> Void
    /// Where the finger lifted, or nil when the system took it away.
    var ended: (CGPoint?) -> Void = { _ in }
    var rest: TimeInterval?
    /// It lies over buttons: a tap stays theirs, a finger that goes sideways is taken from them.
    var overTaps = false

    func makeCoordinator(converter: CoordinateSpaceConverter) -> SidewaysDrag.ScrollWaits { SidewaysDrag.ScrollWaits() }

    func makeUIGestureRecognizer(context: Context) -> SidewaysDrag {
        let drag = SidewaysDrag()
        drag.reach = 8
        drag.slack = 6
        drag.ratio = 1.5
        drag.rest = rest
        drag.overTaps = overTaps
        drag.beforeAnyPan = true
        drag.delegate = context.coordinator
        return drag
    }

    func handleUIGestureRecognizerAction(_ drag: SidewaysDrag, context: Context) {
        switch drag.state {
        case .began, .changed: changed(context.converter.localLocation, drag.travel.dx)
        case .ended: ended(context.converter.localLocation)
        case .cancelled, .failed: ended(nil)
        default: break
        }
    }
}

struct RowSwipe: UIGestureRecognizerRepresentable {
    var enabled = true
    var allowsRightward: Bool
    /// For a short list of names, where nothing is deleted by the swipe itself: it starts sooner, and from a thumb's
    /// slanted way too.
    var easy = false
    let changed: (CGFloat) -> Void
    /// Translation and velocity at release, or nil when the system cancelled the swipe.
    let ended: (CGFloat, CGFloat) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> SidewaysDrag.ScrollWaits { SidewaysDrag.ScrollWaits() }

    /// Well across before a row moves, and more across than a thumb's scroll ever is. A thumb's sideways swipe is an arc
    /// too: held to a straighter line than this it did nothing, and the row took it as a tap.
    func makeUIGestureRecognizer(context: Context) -> SidewaysDrag {
        let drag = SidewaysDrag()
        if easy {
            drag.reach = 16
            drag.slack = 6
            drag.ratio = 1.6
        }
        drag.overTaps = true
        drag.isEnabled = enabled
        drag.allowsRightward = allowsRightward
        drag.delegate = context.coordinator
        return drag
    }

    func updateUIGestureRecognizer(_ drag: SidewaysDrag, context: Context) {
        drag.isEnabled = enabled
        drag.allowsRightward = allowsRightward
    }

    /// How far a row moves for a finger that has gone `dx` sideways. The swipe is only recognized `reach` (30 pt)
    /// in, and the row used to jump those 30 pt in one frame. It starts from rest instead, goes twice as fast as the
    /// finger for the next 30 pt, and from there it is under the finger.
    static func follow(_ dx: CGFloat, reach: CGFloat = 30) -> CGFloat {
        let far = abs(dx)
        guard far < 2 * reach else { return dx }
        return (dx < 0 ? -1 : 1) * max(0, far - reach) * 2
    }

    func handleUIGestureRecognizerAction(_ drag: SidewaysDrag, context: Context) {
        let dx = drag.travel.dx
        switch drag.state {
        case .began, .changed:
            if drag.state == .began { context.coordinator.began = Date() }
            // The row glides to the finger, closer and closer behind, then stays under it: what a swipe puts behind the
            // row can take a frame or two to draw the first time, and the row went the whole way of those in one.
            let left = 1 - Date().timeIntervalSince(context.coordinator.began) / 0.25
            withAnimation(left > 0 && !UIAccessibility.isReduceMotionEnabled
                          ? .interactiveSpring(response: 0.01 + 0.14 * left, dampingFraction: 1) : nil) {
                changed(Self.follow(dx, reach: drag.reach))
            }
        case .ended: ended(dx, drag.speed)
        case .cancelled, .failed: ended(0, 0)
        default: break
        }
    }
}

/// What a drag past its end gives: less and less the further it is pulled, up to `room` points, as a page pulled past its
/// top does. In place of a fixed part of the way, which either ran on or came to a dead stop.
func rubber(_ over: CGFloat, room: CGFloat) -> CGFloat {
    guard over != 0, room > 0 else { return 0 }
    return over / (1 / 0.55 + abs(over) / room)
}

extension Animation {
    /// What a finger has let go of on its way to its place, `left` to go at `speed`, both in the same unit and direction
    /// (`letGoCurve`). By a curve that always began alike, a slow swipe shot off and a quick one was held back.
    static func letGo(left: CGFloat, speed: CGFloat) -> Animation {
        let curve = letGoCurve(rate: abs(left) < 0.001 ? 0 : Double(speed / left))
        return .timingCurve(0.2, 0.2 * curve.slope, 0.25, 1, duration: curve.seconds)
    }
}

/// How a row with buttons behind it moves, the same in every list.
enum RowPull {
    /// Where the row stands for a finger that has taken it to `raw`: under it as far as the buttons, then giving a little,
    /// as it does to the right of closed.
    static func place(_ raw: CGFloat, reveal: CGFloat) -> CGFloat {
        raw > 0 ? rubber(raw, room: 60) : raw < -reveal ? -reveal + rubber(raw + reveal, room: 60) : raw
    }

    /// Let go at `from`, on its way to `to`: it goes on at the finger's own `speed` (points a second). From rest, a
    /// flicked row stopped for a moment under the finger and then set out again. Held to what barely passes the end.
    static func settle(from: CGFloat = 0, to: CGFloat = 0, speed: CGFloat = 0) -> Animation? {
        guard !Theme.reduceMotion else { return nil }
        let way = to - from
        let start = abs(way) < 1 ? 0 : min(24, max(-8, speed / way))
        return .interpolatingSpring(duration: 0.32, bounce: 0.14, initialVelocity: start)
    }
}

/// Swipe left to reveal a red Delete, then tap it to delete. A swipe alone never deletes: the row stops a little
/// past the button however far it is pulled (a full swipe used to delete, which a slanted scroll could do by
/// accident). Tap the row to act on it, tap it while Delete shows to close. One row open at a time (`open` is shared by the list). The row reserves its sideways
/// drags from the tab pager, so revealing Delete never changes tabs; vertical drags still scroll.
struct SwipeToDelete<ID: Hashable, Content: View>: View {
    let id: ID
    @Binding var open: ID?
    let deleteLabel: String
    /// Nil: the row has its own buttons and fields, so it is not wrapped in one (a swipe right closes Delete).
    let onTap: (() -> Void)?
    let onDelete: () -> Void
    @ViewBuilder let content: () -> Content

    @State private var offset: CGFloat = 0
    @State private var width: CGFloat = 320
    @State private var removing = false
    /// Where the row sat when this swipe began (0 closed, -reveal open).
    @State private var dragBase: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let reveal: CGFloat = 88
    private var isOpen: Bool { open == id }

    var body: some View {
        ZStack(alignment: .trailing) {
            if offset < 0 {
                Button(role: .destructive) { delete() } label: {
                    Image(systemName: "trash.fill")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: max(reveal, -offset), alignment: .center)
                        .frame(maxHeight: .infinity)
                        .background(Color.red, in: RoundedRectangle(cornerRadius: Theme.radiusSmall, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.press)
                .accessibilityLabel(deleteLabel)
                // The drag uncovers it; the row coming back covers it again.
                .transition(.asymmetric(insertion: .identity, removal: Theme.uncover(.trailing)))
            }
            Group {
                if let onTap {
                    Button {
                        if isOpen || offset != 0 { close() } else { onTap() }
                    } label: {
                        content()
                            .background(Theme.tile)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.row(in: Rectangle()))
                } else {
                    content()
                }
            }
            .offset(x: offset)
        }
        .clipped()
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = max(1, $0) }
        .gesture(RowSwipe(allowsRightward: isOpen || offset < 0, changed: track, ended: release))
        .reservesHorizontalDrag()
        .onChange(of: open) { _, now in
            if now != id, offset != 0, dragBase == nil, !removing { withAnimation(RowPull.settle()) { offset = 0 } }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: removing) { _, new in new }
        .accessibilityAction(named: deleteLabel) { delete() }
    }

    private func track(_ dx: CGFloat) {
        guard !removing else { return }
        // Another open row closes. This one is named at release: naming it here drew the whole list again just as the
        // row started to follow the finger, and it jumped.
        if open != nil, open != id { open = nil }
        let base = dragBase ?? (offset <= -reveal + 1 ? -reveal : 0)
        dragBase = base
        offset = RowPull.place(base + dx, reveal: reveal)
    }

    private func release(_ dx: CGFloat, _ velocity: CGFloat) {
        dragBase = nil
        guard !removing else { return }
        // Opens only when pulled most of the way to the button, or flicked there deliberately. Flicked back, it closes from
        // wherever it is.
        if (offset < -reveal * 0.7 && velocity < 300) || (velocity < -700 && offset < -reveal * 0.4) {
            withAnimation(RowPull.settle(from: offset, to: -reveal, speed: velocity)) { offset = -reveal }
            open = id
        } else {
            close(velocity)
        }
    }

    private func close(_ speed: CGFloat = 0) {
        withAnimation(RowPull.settle(from: offset, speed: speed)) { offset = 0 }
        if open == id { open = nil }
    }

    private func delete() {
        removing = true
        withAnimation(reduceMotion ? nil : .easeIn(duration: 0.18)) { offset = -width }
        DispatchQueue.main.asyncAfter(deadline: .now() + (reduceMotion ? 0 : 0.18)) {
            if open == id { open = nil }
            onDelete()
            offset = 0
            removing = false
        }
    }
}

/// One of the buttons behind a name (see `NameSwipeRow`).
struct NameSwipeAction {
    let label: String
    let symbol: String
    var deletes = false
    let perform: () -> Void
}

/// Swipe left to reveal a few actions (the workout name list's Rename, Merge and Delete). Tap one to do it; swipe
/// back or tap another row to close. The row's own button keeps working. One row open at a time (`open`).
struct NameSwipeRow<ID: Hashable, Content: View>: View {
    let id: ID
    @Binding var open: ID?
    let actions: [NameSwipeAction]
    /// The swipe has taken the finger.
    var began: () -> Void = {}
    @ViewBuilder let content: () -> Content

    @State private var offset: CGFloat = 0
    @State private var dragBase: CGFloat?
    /// The buttons are there from the first swipe on.
    @State private var swiped = false

    private let slot: CGFloat = 54
    private var reveal: CGFloat { slot * CGFloat(actions.count) }

    var body: some View {
        ZStack(alignment: .trailing) {
            if swiped {
                HStack(spacing: 0) {
                    ForEach(actions.indices, id: \.self) { i in
                        let action = actions[i]
                        // Glass circles, the app's own control look: black and white, and red for Delete.
                        Button {
                            close()
                            action.perform()
                        } label: {
                            Image(systemName: action.symbol)
                        }
                        .buttonStyle(GlassCircleStyle(deletes: action.deletes))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityLabel(action.label)
                    }
                }
                .frame(width: max(reveal, -offset))
                // Only the strip the name has left free: the name is clear, and the buttons showed through it as a swipe
                // began and as it closed.
                .mask(alignment: .trailing) { Rectangle().frame(width: max(0, -offset)) }
                .allowsHitTesting(offset < 0)
                .accessibilityHidden(offset == 0)
                .transition(.identity)
            }
            content()
                .offset(x: offset)
        }
        .clipped()
        .gesture(RowSwipe(allowsRightward: open == id || offset < 0, easy: true, changed: track, ended: release))
        .reservesHorizontalDrag()
        .onChange(of: open) { _, now in
            if now != id, offset != 0, dragBase == nil { withAnimation(RowPull.settle()) { offset = 0 } }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: open == id) { _, new in new }
        .accessibilityActions {
            ForEach(actions.indices, id: \.self) { i in
                Button(actions[i].label) { actions[i].perform() }
            }
        }
    }

    private func track(_ dx: CGFloat) {
        guard !actions.isEmpty else { return }
        if dragBase == nil { began() }
        if open != nil, open != id { open = nil }
        if !swiped { swiped = true }
        let base = dragBase ?? (offset <= -reveal + 1 ? -reveal : 0)
        dragBase = base
        offset = RowPull.place(base + dx, reveal: reveal)
    }

    private func release(_ dx: CGFloat, _ velocity: CGFloat) {
        dragBase = nil
        guard !actions.isEmpty else { return }
        if (offset < -reveal * 0.4 && velocity < 300) || velocity < -400 {
            withAnimation(RowPull.settle(from: offset, to: -reveal, speed: velocity)) { offset = -reveal }
            open = id
        } else {
            close(velocity)
        }
    }

    private func close(_ speed: CGFloat = 0) {
        withAnimation(RowPull.settle(from: offset, speed: speed)) { offset = 0 }
        if open == id { open = nil }
    }
}

/// Hold a card still to pop a small red trash button out of its corner; tap the trash to delete.
/// A drag that starts on the card still scrolls (the hold fails as soon as the finger moves). One card at a time
/// (`shown` is shared by the list); the owner hides it again on scroll or a tap elsewhere.
private struct HoldForTrash<ID: Hashable>: ViewModifier {
    let id: ID
    @Binding var shown: ID?
    let label: String
    /// False while something else owns the hold (a row being dragged to reorder).
    var allowed = true
    let request: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isShown: Bool { shown == id }

    func body(content: Content) -> some View {
        content
            .scaleEffect(isShown ? 0.97 : 1)
            .overlay(alignment: .topTrailing) {
                if isShown {
                    Button {
                        withAnimation(reduceMotion ? nil : Theme.snappy) { shown = nil }
                        request()
                    } label: {
                        Image(systemName: "trash.fill")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 38, height: 38)
                            .background(Color.red, in: Circle())
                            .overlay { Circle().strokeBorder(Theme.background, lineWidth: 2.5) }
                            .shadow(color: .black.opacity(0.35), radius: 6, y: 2)
                            .frame(width: Theme.tap, height: Theme.tap)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.press)
                    .offset(x: 8, y: -16)
                    .transition(Theme.grow(.bottomLeading))
                    .accessibilityLabel(label)
                }
            }
            .zIndex(isShown ? 2 : 0)
            .gesture(HoldToDrag(minimumDuration: 0.4, coordinateSpace: .local, began: { _ in
                guard allowed else { return }
                withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.62)) { shown = id }
            }, changed: { _ in }, ended: { _ in }))
            .sensoryFeedback(.impact(weight: .medium), trigger: isShown) { _, new in new }
            .accessibilityAction(named: label) { request() }
    }
}

extension View {
    /// Hold to show a trash button on this card; `request` runs when it is tapped (deletes, with Undo).
    func holdForTrash<ID: Hashable>(id: ID, shown: Binding<ID?>, label: String, allowed: Bool = true,
                                    request: @escaping () -> Void) -> some View {
        modifier(HoldForTrash(id: id, shown: shown, label: label, allowed: allowed, request: request))
    }
}
