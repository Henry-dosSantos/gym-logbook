import DossierCore
import SwiftUI
import UIKit

/// Press and hold a number, then drag up to raise it and down to lower it. Release to finish.
///
/// Gesture ownership (see `HoldToDrag`): a tap keeps the view's own action (keypad or wheel), a drag that moves
/// before the 0.25 s hold scrolls or pages tabs as usual, and a completed hold locks the scroll view and the tab
/// pager to this card until release. Steps come from `dragStep` (14 pt each, 6 pt dead zone, 3 pt hysteresis) and
/// are always counted from where the hold began, so the caller can compute the value from its starting value:
/// reversing is exact and returning to the start returns the starting value. A system cancel puts the start back.
///
/// Feedback: a light impact when the hold activates, a selection tick per step (rate-limited, optional where the
/// value already ticks), and a subtle highlight plus a slight lift (none with Reduce Motion).
struct DragAdjust: ViewModifier {
    var enabled = true
    var haptic = true
    var pointsPerStep: Double = 14
    /// Capture the starting value; return false when the value can't be dragged right now (e.g. Max).
    let begin: () -> Bool
    /// Show the value `steps` increments from the start (negative = down). Step 0 is the start itself.
    let apply: (Int) -> Void

    @State private var originY: CGFloat?
    @State private var step = 0
    @State private var active = false
    @State private var lastTick = Date.distantPast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// When the last hold ended. SwiftUI buttons don't always honour UIKit's touch cancel, so a number's tap action
    /// checks `justHeld` and does nothing for the lift that ends a hold: holding and dragging sets the number
    /// without opening the keypad, and only a plain tap opens it.
    @MainActor static var lastHoldEnded = Date.distantPast
    @MainActor static var holding = false
    @MainActor static var justHeld: Bool { holding || Date().timeIntervalSince(lastHoldEnded) < 0.4 }

    func body(content: Content) -> some View {
        content
            .scaleEffect(active && !reduceMotion ? 1.05 : 1)
            .background {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Theme.text.opacity(active ? 0.08 : 0))
                    .padding(-4)
            }
            .animation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.8), value: active)
            .gesture(HoldToDrag(coordinateSpace: .global, began: started, changed: moved, ended: finished))
    }

    private func started(_ point: CGPoint) {
        guard enabled, begin() else { return }
        originY = point.y
        step = 0
        active = true
        Self.holding = true
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func moved(_ point: CGPoint) {
        guard let originY else { return }
        let travel = Double(originY - point.y)
        let next = dragStep(travel: travel, current: step, pointsPerStep: pointsPerStep)
        guard next != step else { return }
        step = next
        apply(next)
        if haptic, Date().timeIntervalSince(lastTick) > 0.05 {
            UISelectionFeedbackGenerator().selectionChanged()
            lastTick = Date()
        }
    }

    private func finished(_ cancelled: Bool) {
        guard originY != nil else { return }
        if cancelled && step != 0 { apply(0) }
        originY = nil
        step = 0
        active = false
        Self.holding = false
        Self.lastHoldEnded = Date()
    }
}

extension View {
    /// Hold, then drag vertically to adjust a number (see `DragAdjust`).
    func dragAdjust(enabled: Bool = true, haptic: Bool = true, begin: @escaping () -> Bool,
                    apply: @escaping (Int) -> Void) -> some View {
        modifier(DragAdjust(enabled: enabled, haptic: haptic, begin: begin, apply: apply))
    }
}
