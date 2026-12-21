import SwiftUI
import UIKit

/// Hold still, then drag: a UIKit long press that never competes with scrolling.
///
/// Before the hold completes, any movement past `allowableMovement` fails it, so a drag that starts on a card
/// scrolls immediately (the scroll view's pan runs alongside it). Once the hold completes, the enclosing scroll view
/// stops scrolling until release, the touch is cancelled for the views underneath (no tap after a reorder), and
/// every move reports a location in `coordinateSpace`. Only the card being held is locked; scrolling is never
/// disabled just because a row can be reordered.
struct HoldToDrag<Space: CoordinateSpaceProtocol>: UIGestureRecognizerRepresentable {
    var minimumDuration: TimeInterval = 0.25
    var allowableMovement: CGFloat = 9
    let coordinateSpace: Space
    let began: (CGPoint) -> Void
    let changed: (CGPoint) -> Void
    /// `true` when the system cancelled the hold (a call, the view went away) rather than the finger lifting.
    let ended: (_ cancelled: Bool) -> Void

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        /// Every scroll view under the finger, with whether it could scroll before the hold took over.
        private var locked: [(scroll: UIScrollView, enabled: Bool)] = []
        /// Scroll views whose pans are tracking this same touch (seen through simultaneous recognition).
        private let tracking = NSHashTable<UIScrollView>.weakObjects()
        /// Holds the tab pager off while this card owns the touch.
        private var held = false

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            // Let the scroll view's pan (and the tab pager) track alongside until the hold completes. Remember the
            // scroll view so the hold can stop it: SwiftUI may attach this recognizer outside the scroll view.
            if let scroll = other.view as? UIScrollView, scroll.panGestureRecognizer === other { tracking.add(scroll) }
            return true
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            tracking.removeAllObjects()
            return true
        }

        func lock(_ hold: UIGestureRecognizer) {
            PageGesture.hold()
            held = true
            var scrolls = tracking.allObjects
            // Also every scroll view above the view under the finger, and above the recognizer's own view.
            if let window = hold.view?.window {
                var view = window.hitTest(hold.location(in: window), with: nil)
                while let current = view {
                    if let scroll = current as? UIScrollView { scrolls.append(scroll) }
                    view = current.superview
                }
            }
            var view = hold.view
            while let current = view {
                if let scroll = current as? UIScrollView { scrolls.append(scroll) }
                view = current.superview
            }
            for scroll in scrolls where !locked.contains(where: { $0.scroll === scroll }) {
                locked.append((scroll, scroll.isScrollEnabled))
                // Turning scrolling off cancels a pan that already began, so the page stops under the thumb.
                scroll.isScrollEnabled = false
            }
        }

        func unlock() {
            if held { PageGesture.release() }
            held = false
            for (scroll, enabled) in locked { scroll.isScrollEnabled = enabled }
            locked.removeAll()
        }

        deinit {
            let locked = self.locked
            let wasHeld = held
            DispatchQueue.main.async {
                for (scroll, enabled) in locked { scroll.isScrollEnabled = enabled }
                if wasHeld { PageGesture.release() }
            }
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let hold = UILongPressGestureRecognizer()
        hold.minimumPressDuration = minimumDuration
        hold.allowableMovement = allowableMovement
        hold.cancelsTouchesInView = true
        hold.delegate = context.coordinator
        return hold
    }

    func updateUIGestureRecognizer(_ hold: UILongPressGestureRecognizer, context: Context) {
        hold.minimumPressDuration = minimumDuration
        hold.allowableMovement = allowableMovement
    }

    func handleUIGestureRecognizerAction(_ hold: UILongPressGestureRecognizer, context: Context) {
        let point = context.converter.location(in: coordinateSpace)
        switch hold.state {
        case .began:
            context.coordinator.lock(hold)
            began(point)
        case .changed:
            changed(point)
        case .ended:
            context.coordinator.unlock()
            ended(false)
        case .cancelled, .failed:
            context.coordinator.unlock()
            ended(true)
        default:
            break
        }
    }
}

extension View {
    /// Hold still to open this view's options in the app's own card (in place of a system context menu). The
    /// touch is cancelled for the view underneath, so letting go doesn't also tap it.
    func holdForOptions(_ open: @escaping () -> Void) -> some View {
        gesture(HoldToDrag(minimumDuration: 0.4, coordinateSpace: .local,
                           began: { _ in HoldGate.began(); Haptics.lightTap(); open() },
                           changed: { _ in }, ended: { _ in HoldGate.ended() }))
    }
}

/// A SwiftUI button under a hold still gets its tap when the finger lifts (the UIKit hold doesn't stop it), so a
/// tap action that a hold can sit on checks `justHeld` first and does nothing for that lift.
@MainActor
enum HoldGate {
    private static var holding = false
    private static var lastEnded = Date.distantPast

    static var justHeld: Bool { holding || Date().timeIntervalSince(lastEnded) < 0.4 }

    static func began() { holding = true }

    static func ended() {
        holding = false
        lastEnded = Date()
    }
}
