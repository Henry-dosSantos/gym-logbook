import SwiftUI
import UIKit.UIGestureRecognizerSubclass

/// A sideways pan that decides in the first few points, from where it started: clearly sideways (and, when the row
/// is closed, leftward) begins; anything with real up-or-down motion fails at once so the scroll view keeps it. The scroll
/// view waits only for that decision, the same way the tab pager does.
final class RowSwipePan: UIPanGestureRecognizer {
    /// Rightward drags are only wanted while the Delete button is showing.
    var allowsRightward = false
    private var origin = CGPoint.zero

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        let first = numberOfTouches == 0 ? touches.first : nil
        if let first { origin = first.location(in: nil) }
        super.touchesBegan(touches, with: event)
        // A finger that lands while the list is still moving is catching the scroll (or starting the next flick),
        // never a swipe on the row under it.
        if let first, Self.scrollMoving(under: first) { state = .failed }
    }

    /// Whether a scroll view holding the touched view is still gliding or being dragged.
    private static func scrollMoving(under touch: UITouch) -> Bool {
        var view = touch.view
        while let current = view {
            if let scroll = current as? UIScrollView, scroll.isDecelerating || scroll.isDragging { return true }
            view = current.superview
        }
        return false
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesMoved(touches, with: event)
        guard state == .possible, let touch = touches.first else { return }
        let point = touch.location(in: nil)
        let dx = point.x - origin.x
        let adx = abs(dx)
        let dy = abs(point.y - origin.y)
        // Going up or down: the scroll view's, at once (a thumb scroll often drifts a few points sideways first,
        // which used to slide the row instead of scrolling the list).
        // Any real vertical part (a quarter of the sideways travel or more) counts as a scroll.
        if dy >= 3 && dy >= adx * 0.25 { state = .failed; return }
        // Sideways only once it is unmistakable: 30 pt across and at least 5 times as far across as down.
        // Thumb scrolls up the list still slid the cards open at 20 pt and 3 times.
        guard adx >= 30 else {
            if max(adx, dy) >= 40 { state = .failed }
            return
        }
        let sideways = adx > dy * 5
        state = sideways && (dx < 0 || allowsRightward) ? .began : .failed
    }
}

struct RowSwipe: UIGestureRecognizerRepresentable {
    var enabled = true
    var allowsRightward: Bool
    let changed: (CGFloat) -> Void
    /// Translation and velocity at release, or nil when the system cancelled the swipe.
    let ended: (CGFloat, CGFloat) -> Void

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            // The scroll view waits for this pan to decide (a few points), so a vertical drag still scrolls.
            (other.view as? UIScrollView)?.panGestureRecognizer === other
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> RowSwipePan {
        let pan = RowSwipePan()
        pan.maximumNumberOfTouches = 1
        pan.isEnabled = enabled
        pan.allowsRightward = allowsRightward
        pan.delegate = context.coordinator
        return pan
    }

    func updateUIGestureRecognizer(_ pan: RowSwipePan, context: Context) {
        pan.isEnabled = enabled
        pan.allowsRightward = allowsRightward
    }

    /// How far a row moves for a finger that has gone `dx` sideways. The swipe is only recognized 30 pt in, and the
    /// row used to jump those 30 pt in one frame. It starts from rest instead, goes twice as fast as the finger for
    /// the next 30 pt, and from there it is under the finger.
    static func follow(_ dx: CGFloat) -> CGFloat {
        let far = abs(dx)
        guard far < 60 else { return dx }
        return (dx < 0 ? -1 : 1) * max(0, far - 30) * 2
    }

    func handleUIGestureRecognizerAction(_ pan: RowSwipePan, context: Context) {
        let dx = pan.translation(in: nil).x
        switch pan.state {
        case .began, .changed: changed(Self.follow(dx))
        case .ended: ended(dx, pan.velocity(in: nil).x)
        case .cancelled, .failed: ended(0, 0)
        default: break
        }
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
    private var settle: Animation? { reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.86) }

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
                .buttonStyle(.plain)
                .accessibilityLabel(deleteLabel)
                .transition(.opacity)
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
                    .buttonStyle(.plain)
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
            if now != id, offset != 0, !removing { withAnimation(settle) { offset = 0 } }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: removing) { _, new in new }
        .accessibilityAction(named: deleteLabel) { delete() }
    }

    private func track(_ dx: CGFloat) {
        guard !removing else { return }
        if open != id { open = id }
        let base = dragBase ?? (offset <= -reveal + 1 ? -reveal : 0)
        dragBase = base
        // Follows the finger to the button, then resists; rubber-bands to the right of closed.
        let raw = base + dx
        if raw > 0 {
            offset = raw * 0.2
        } else if raw < -reveal {
            offset = -reveal - min(40, (-raw - reveal) * 0.25)
        } else {
            offset = raw
        }
    }

    private func release(_ dx: CGFloat, _ velocity: CGFloat) {
        dragBase = nil
        guard !removing else { return }
        // Opens only when pulled most of the way to the button, or flicked there deliberately.
        if offset < -reveal * 0.7 || (velocity < -700 && offset < -reveal * 0.4) {
            withAnimation(settle) { offset = -reveal }
            open = id
        } else {
            close()
        }
    }

    private func close() {
        withAnimation(settle) { offset = 0 }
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
    let perform: () -> Void
}

/// Swipe left to reveal a few actions (the workout name list's Rename, Merge and Remove). Tap one to do it; swipe
/// back or tap another row to close. The row's own button keeps working. One row open at a time (`open`).
struct NameSwipeRow<ID: Hashable, Content: View>: View {
    let id: ID
    @Binding var open: ID?
    let actions: [NameSwipeAction]
    @ViewBuilder let content: () -> Content

    @State private var offset: CGFloat = 0
    @State private var dragBase: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let slot: CGFloat = 54
    private var reveal: CGFloat { slot * CGFloat(actions.count) }
    private var settle: Animation? { reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.86) }

    var body: some View {
        ZStack(alignment: .trailing) {
            if offset < 0 {
                HStack(spacing: 0) {
                    ForEach(actions.indices, id: \.self) { i in
                        let action = actions[i]
                        // Black-and-white glass circles, the app's own control look (no system tints).
                        Button {
                            close()
                            action.perform()
                        } label: {
                            Image(systemName: action.symbol)
                        }
                        .buttonStyle(GlassCircleStyle())
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityLabel(action.label)
                    }
                }
                .frame(width: max(reveal, -offset))
                // Uncovered by the row as it slides aside.
                .transition(.identity)
            }
            content()
                .background(offset < 0 ? Color(uiColor: .tertiarySystemBackground) : Color.clear)
                .offset(x: offset)
        }
        .clipped()
        .gesture(RowSwipe(allowsRightward: open == id || offset < 0, changed: track, ended: release))
        .reservesHorizontalDrag()
        .onChange(of: open) { _, now in
            if now != id, offset != 0 { withAnimation(settle) { offset = 0 } }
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
        if open != id { open = id }
        let base = dragBase ?? (offset <= -reveal + 1 ? -reveal : 0)
        dragBase = base
        let raw = base + dx
        offset = raw > 0 ? raw * 0.2 : max(raw, -reveal - 40)
    }

    private func release(_ dx: CGFloat, _ velocity: CGFloat) {
        dragBase = nil
        guard !actions.isEmpty else { return }
        if offset < -reveal * 0.4 || velocity < -400 {
            withAnimation(settle) { offset = -reveal }
            open = id
        } else {
            close()
        }
    }

    private func close() {
        withAnimation(settle) { offset = 0 }
        if open == id { open = nil }
    }
}

/// Hold a card still to pop a small red trash button out of its corner; tap the trash to ask, then delete.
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
                    .transition(Theme.transition(.scale(scale: 0.2, anchor: .bottomLeading).combined(with: .opacity)))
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
    /// Hold to show a trash button on this card; `request` runs when it is tapped (ask before deleting there).
    func holdForTrash<ID: Hashable>(id: ID, shown: Binding<ID?>, label: String, allowed: Bool = true,
                                    request: @escaping () -> Void) -> some View {
        modifier(HoldForTrash(id: id, shown: shown, label: label, allowed: allowed, request: request))
    }
}
