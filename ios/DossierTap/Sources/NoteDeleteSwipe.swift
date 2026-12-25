import SwiftUI

/// Which card of a list stands open, its buttons showing. Read only by the cards' own swipes, never by the list.
@MainActor @Observable final class OpenCard {
    var key: String?
}

/// The card's own room while it is off its place, everything otherwise. Follows the offset as drawn, so the edge stays until
/// a closing card is back.
private struct AsideClip: Shape {
    var offset: CGFloat
    var animatableData: CGFloat {
        get { offset }
        set { offset = newValue }
    }

    func path(in rect: CGRect) -> Path { Path(offset < -0.5 ? rect : rect.insetBy(dx: -2000, dy: -2000)) }
}

/// Swipe a card left to uncover its buttons, as every other row in the app: a red Delete and, once something is logged,
/// a note beside it. A swipe alone does neither, however far it goes. A tap on the card, a swipe back or another card
/// closes it. Only leftward drags are taken from the tab pager while it is closed, so a swipe right still pages.
struct NoteDeleteSwipe<Content: View>: View {
    let id: String
    let name: String
    let open: OpenCard
    /// False: no swipe, but the same view, so a change never replaces the card by another.
    var enabled = true
    /// Nil: nothing logged to write a note on.
    let onNote: (() -> Void)?
    /// Delete asks first, so the card goes back in place. Otherwise the card leaves with the swipe.
    let asks: () -> Bool
    let onDelete: () -> Void
    @ViewBuilder let content: () -> Content

    @State private var offset: CGFloat = 0
    @State private var width: CGFloat = 320
    /// Where the card sat when this swipe began. Nil: no swipe under way.
    @State private var dragBase: CGFloat?
    @State private var removing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let slot: CGFloat = 72
    private let gap: CGFloat = 8
    private var reveal: CGFloat { (slot + gap) * (onNote == nil ? 1 : 2) }
    private var isOpen: Bool { open.key == id }
    private var settle: Animation? { reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.86) }

    var body: some View {
        ZStack(alignment: .trailing) {
            if offset < 0 {
                buttons
                    // The drag uncovers them; the card coming back covers them again.
                    .transition(.asymmetric(insertion: .identity, removal: Theme.uncover(.trailing)))
            }
            content()
                .overlay {
                    if isOpen {
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture { close() }
                            .accessibilityHidden(true)
                    }
                }
                .offset(x: offset)
        }
        // Only while it is moved aside: the outline that travels from card to card must not be cut.
        .clipShape(AsideClip(offset: offset))
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = max(1, $0) }
        .gesture(RowSwipe(enabled: enabled && !removing, allowsRightward: isOpen || offset < 0, changed: track, ended: release))
        .reservesLeftwardDrag(enabled)
        .background { if isOpen { Color.clear.reservesHorizontalDrag() } }
        .onChange(of: open.key) { _, now in
            if now != id, offset != 0, dragBase == nil, !removing { withAnimation(settle) { offset = 0 } }
        }
        // Its buttons changed under it, or it can't be swiped any more.
        .onChange(of: reveal) { _, _ in if isOpen { close() } }
        .onChange(of: enabled) { _, on in if !on, isOpen { close() } }
        .onDisappear { if isOpen { open.key = nil } }
        .sensoryFeedback(.impact(weight: .light), trigger: isOpen) { _, new in new }
        .sensoryFeedback(.impact(weight: .medium), trigger: removing) { _, new in new }
        .accessibilityActions {
            if enabled, let onNote { Button("Note on \(name)") { onNote() } }
        }
    }

    private var buttons: some View {
        HStack(spacing: gap) {
            if let onNote {
                button("square.and.pencil", ink: Theme.text, fill: Theme.text.opacity(0.17), label: "Note on \(name)") {
                    close()
                    onNote()
                }
                .frame(width: slot)
            }
            button("trash.fill", ink: .white, fill: .red, label: "Delete \(name)", action: delete)
        }
        .frame(width: max(reveal, -offset) - gap)
        // Only the strip the card has left free, so they stand still and are uncovered.
        .mask(alignment: .trailing) { Rectangle().frame(width: max(0, -offset - gap)) }
        .accessibilityHidden(!isOpen)
    }

    private func button(_ symbol: String, ink: Color, fill: Color, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.title3.weight(.semibold))
                .foregroundStyle(ink)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(fill, in: Theme.squircleSmall)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func track(_ dx: CGFloat) {
        if dragBase == nil {
            // A held card that is carried sideways stays a carried card.
            guard !HoldGate.justHeld else { return }
            // Another open card closes. This one is named at release, not in the frame it starts to move.
            if open.key != nil, open.key != id { open.key = nil }
            dragBase = offset <= -reveal + 1 ? -reveal : 0
        }
        // Under the finger as far as the buttons, then it resists; a little give to the right of closed.
        let raw = (dragBase ?? 0) + dx
        offset = raw > 0 ? raw * 0.2 : raw < -reveal ? -reveal - min(40, (-raw - reveal) * 0.25) : raw
    }

    private func release(_ dx: CGFloat, _ velocity: CGFloat) {
        guard let base = dragBase else { return }
        dragBase = nil
        // Pulled most of the way to the first button, or flicked there. Open already: a pull back closes it.
        let opens = base < 0 ? offset < -reveal * 0.75 && velocity < 400
                             : offset < -slot * 0.7 || velocity < -700 && offset < -slot * 0.35
        guard opens else { return close() }
        withAnimation(settle) { offset = -reveal }
        open.key = id
    }

    private func close() {
        withAnimation(settle) { offset = 0 }
        if isOpen { open.key = nil }
    }

    private func delete() {
        guard !removing else { return }
        guard !asks() else {
            close()
            return onDelete()
        }
        removing = true
        open.key = nil
        let time = reduceMotion ? 0 : 0.18
        withAnimation(reduceMotion ? nil : .easeIn(duration: time)) { offset = -width - gap }
        DispatchQueue.main.asyncAfter(deadline: .now() + time) {
            onDelete()
            // It could not be deleted: the card is still there, and comes back.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
                removing = false
                withAnimation(settle) { offset = 0 }
            }
        }
    }
}
