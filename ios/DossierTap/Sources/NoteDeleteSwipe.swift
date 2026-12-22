import SwiftUI

/// Swipe a row left to act on it: let go after a short swipe to write a note, after a long one to delete.
/// What a release would do shows behind the row (a note, then a red delete), and a tap of haptics marks each stop.
/// Only leftward drags are taken from the tab pager, so a swipe right on the row still pages.
struct NoteDeleteSwipe<Content: View>: View {
    let noteLabel: String
    let deleteLabel: String
    /// False for a row with nothing logged yet: no swipe, but the same view, so the first set changes the row in place
    /// instead of cross-fading it with another.
    var enabled = true
    let onNote: () -> Void
    let onDelete: () -> Void
    @ViewBuilder let content: () -> Content

    @State private var offset: CGFloat = 0
    @State private var width: CGFloat = 320
    /// 0 nothing, 1 a release writes a note, 2 a release deletes.
    @State private var stage = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let noteStop: CGFloat = 70
    /// Far: most of the row, so a scroll that slips sideways can't reach it.
    private var deleteStop: CGFloat { max(220, width * 0.65) }
    private var settle: Animation? { reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.86) }

    var body: some View {
        ZStack(alignment: .trailing) {
            if offset < 0 { backing }
            content().offset(x: offset)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = max(1, $0) }
        .gesture(RowSwipe(enabled: enabled, allowsRightward: false, changed: track, ended: release))
        .reservesLeftwardDrag(enabled)
        .sensoryFeedback(trigger: stage) { old, new in feedback(from: old, to: new) }
        .accessibilityActions {
            if enabled {
                Button(noteLabel) { onNote() }
                Button(deleteLabel) { onDelete() }
            }
        }
    }

    /// What a release would do, behind the row: a note, then a red delete.
    private var backing: some View {
        let deleting = stage == 2
        let fill: Color = deleting ? .red : Theme.text.opacity(0.17)
        let ink: Color = deleting ? .white : Theme.text
        let reveal: CGFloat = max(0, -offset - 8)
        let fade: Double = Double(min(1, -offset / noteStop))
        return Image(systemName: deleting ? "trash.fill" : "square.and.pencil")
            .font(.title3.weight(.semibold))
            .foregroundStyle(ink)
            .scaleEffect(stage == 0 ? 0.8 : 1)
            .frame(width: reveal)
            .frame(maxHeight: .infinity)
            .background(fill, in: Theme.squircleSmall)
            .clipShape(Theme.squircleSmall)
            .opacity(fade)
            .animation(reduceMotion ? nil : Theme.snappy, value: stage)
            .accessibilityHidden(true)
    }

    /// A light tap reaching the note stop, a firmer one reaching delete.
    private func feedback(from old: Int, to new: Int) -> SensoryFeedback? {
        if new == 2 { return .impact(weight: .medium) }
        if new == 1 && old == 0 { return .impact(weight: .light) }
        return nil
    }

    private func track(_ dx: CGFloat) {
        // Follows the finger left; rubber-bands right of rest.
        offset = dx < 0 ? dx : dx * 0.2
        let pulled = -offset
        stage = pulled >= deleteStop ? 2 : pulled >= noteStop ? 1 : 0
    }

    private func release(_ dx: CGFloat, _ velocity: CGFloat) {
        // A quick flick that has not reached the first stop still counts as the short swipe.
        let action = stage == 0 && dx < -40 && velocity < -900 ? 1 : stage
        withAnimation(settle) { offset = 0 }
        stage = 0
        switch action {
        case 2: onDelete()
        case 1: onNote()
        default: break
        }
    }
}
