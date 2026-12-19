import SwiftUI

/// Swipe a row left to act on it: let go after a short swipe to write a note, after a long one to delete.
/// What a release would do shows behind the row (a note, then a red delete), and a tap of haptics marks each stop.
/// Only leftward drags are taken from the tab pager, so a swipe right on the row still pages.
struct NoteDeleteSwipe<Content: View>: View {
    let noteLabel: String
    let deleteLabel: String
    let onNote: () -> Void
    let onDelete: () -> Void
    @ViewBuilder let content: () -> Content

    @State private var offset: CGFloat = 0
    @State private var width: CGFloat = 320
    /// 0 nothing, 1 a release writes a note, 2 a release deletes.
    @State private var stage = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let noteStop: CGFloat = 70
    private var deleteStop: CGFloat { max(160, width * 0.5) }
    private var settle: Animation? { reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.86) }

    var body: some View {
        ZStack(alignment: .trailing) {
            if offset < 0 {
                let deleting = stage == 2
                Image(systemName: deleting ? "trash.fill" : "square.and.pencil")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(deleting ? Color.white : Theme.text)
                    .scaleEffect(stage == 0 ? 0.8 : 1)
                    .frame(width: max(0, -offset - 8))
                    .frame(maxHeight: .infinity)
                    .background(deleting ? Color.red : Theme.text.opacity(0.17), in: Theme.squircleSmall)
                    .clipShape(Theme.squircleSmall)
                    .opacity(Double(min(1, -offset / noteStop)))
                    .animation(reduceMotion ? nil : Theme.snappy, value: stage)
                    .accessibilityHidden(true)
            }
            content().offset(x: offset)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = max(1, $0) }
        .gesture(RowSwipe(allowsRightward: false, changed: track, ended: release))
        .reservesLeftwardDrag()
        .sensoryFeedback(trigger: stage) { old, new in
            new == 2 ? .impact(weight: .medium) : new == 1 && old == 0 ? .impact(weight: .light) : nil
        }
        .accessibilityAction(named: noteLabel) { onNote() }
        .accessibilityAction(named: deleteLabel) { onDelete() }
    }

    private func track(_ dx: CGFloat) {
        // Follows the finger left; rubber-bands right of rest.
        offset = dx < 0 ? dx : dx * 0.2
        let pulled = -offset
        stage = pulled >= deleteStop ? 2 : pulled >= noteStop ? 1 : 0
    }

    private func release(_ dx: CGFloat, _ velocity: CGFloat) {
        // A quick flick that has not reached the first stop still counts as the short swipe.
        let action = stage == 0 && dx < -30 && velocity < -700 ? 1 : stage
        withAnimation(settle) { offset = 0 }
        stage = 0
        switch action {
        case 2: onDelete()
        case 1: onNote()
        default: break
        }
    }
}
