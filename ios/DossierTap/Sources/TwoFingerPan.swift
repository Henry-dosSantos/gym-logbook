import SwiftUI
import UIKit

/// Two fingers dragging sideways: reports how far the point between them has moved, in points. One finger is left
/// alone (it stays the chart's dot drag). Runs alongside the pinch, so one two-finger motion can zoom and move.
///
/// While it runs the page under it can't scroll and the tab pager can't begin, so a two-finger slide moves only the
/// chart. Both come back when the fingers lift or the system cancels the touch.
struct TwoFingerPan: UIGestureRecognizerRepresentable {
    /// Where the point between the fingers is now (x, in the view's own space) and how far it has moved sideways
    /// since they came down (positive: to the right).
    let changed: (CGFloat, CGFloat) -> Void
    /// The fingers lifted, or the system cancelled the touch.
    let ended: () -> Void

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        private weak var lockedScroll: UIScrollView?
        private var wasScrollEnabled = true
        private var holding = false

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

        func begin(from view: UIView?) {
            finish()
            var candidate = view
            while let current = candidate, !(current is UIScrollView) { candidate = current.superview }
            if let scroll = candidate as? UIScrollView {
                lockedScroll = scroll
                wasScrollEnabled = scroll.isScrollEnabled
                scroll.isScrollEnabled = false
            }
            PageGesture.hold()
            holding = true
        }

        func finish() {
            if holding { PageGesture.release() }
            holding = false
            lockedScroll?.isScrollEnabled = wasScrollEnabled
            lockedScroll = nil
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.minimumNumberOfTouches = 2
        pan.maximumNumberOfTouches = 2
        pan.cancelsTouchesInView = false
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        switch pan.state {
        case .began, .changed:
            if pan.state == .began { context.coordinator.begin(from: pan.view) }
            changed(context.converter.location(in: .local).x, pan.translation(in: pan.view).x)
        case .ended, .cancelled, .failed:
            context.coordinator.finish()
            ended()
        default: break
        }
    }
}
