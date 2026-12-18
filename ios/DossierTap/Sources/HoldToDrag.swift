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
    var minimumDuration: TimeInterval = 0.38
    var allowableMovement: CGFloat = 9
    let coordinateSpace: Space
    let began: (CGPoint) -> Void
    let changed: (CGPoint) -> Void
    /// `true` when the system cancelled the hold (a call, the view went away) rather than the finger lifting.
    let ended: (_ cancelled: Bool) -> Void

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        weak var lockedScroll: UIScrollView?
        var wasScrollEnabled = true
        /// Holds the tab pager off while this card owns the touch.
        private var held = false

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            // Let the scroll view's pan (and the tab pager) track alongside until the hold completes.
            true
        }

        func lock(from view: UIView?) {
            PageGesture.hold()
            held = true
            var candidate = view
            while let current = candidate, !(current is UIScrollView) { candidate = current.superview }
            guard let scroll = candidate as? UIScrollView else { return }
            lockedScroll = scroll
            wasScrollEnabled = scroll.isScrollEnabled
            scroll.isScrollEnabled = false
        }

        func unlock() {
            if held { PageGesture.release() }
            held = false
            lockedScroll?.isScrollEnabled = wasScrollEnabled
            lockedScroll = nil
        }

        deinit {
            let scroll = lockedScroll
            let enabled = wasScrollEnabled
            let wasHeld = held
            DispatchQueue.main.async {
                scroll?.isScrollEnabled = enabled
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
            context.coordinator.lock(from: hold.view)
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
