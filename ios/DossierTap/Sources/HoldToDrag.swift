import SwiftUI
import UIKit

/// Hold still, then drag: a UIKit long press that never competes with scrolling.
///
/// Before the hold completes, any movement past `allowableMovement` fails it, so a drag that starts on a card
/// scrolls immediately (the scroll view's pan runs alongside it). Once the hold completes, the enclosing scroll view
/// stops scrolling until release, the touch is cancelled for the views underneath (no tap after a reorder), and
/// every move reports a location in `coordinateSpace`. Only the card being held is locked; scrolling is never
/// disabled just because a row can be reordered.
/// Turns a scroll view's scrolling off while any hold needs it still, and back on only when the last one lets go.
/// Each holder saving and restoring `isScrollEnabled` itself broke when two holds overlapped (a row's hold while a
/// number's hold was still ending, or a card moved into a superset mid-hold): the second saved "off", restored it
/// last, and the page stayed stuck.
@MainActor
enum ScrollLock {
    private static var holds: [ObjectIdentifier: (count: Int, enabled: Bool)] = [:]

    static func lock(_ scroll: UIScrollView) {
        let key = ObjectIdentifier(scroll)
        if let held = holds[key] {
            holds[key] = (held.count + 1, held.enabled)
        } else {
            holds[key] = (1, scroll.isScrollEnabled)
            // Turning scrolling off cancels a pan that already began, so the page stops under the thumb.
            scroll.isScrollEnabled = false
        }
    }

    static func unlock(_ scroll: UIScrollView) {
        let key = ObjectIdentifier(scroll)
        guard let held = holds[key] else { return }
        if held.count > 1 {
            holds[key] = (held.count - 1, held.enabled)
        } else {
            holds[key] = nil
            scroll.isScrollEnabled = held.enabled
        }
    }
}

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
        private var locked: [UIScrollView] = []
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
            for scroll in scrolls where !locked.contains(where: { $0 === scroll }) {
                locked.append(scroll)
                ScrollLock.lock(scroll)
            }
        }

        func unlock() {
            if held { PageGesture.release() }
            held = false
            for scroll in locked { ScrollLock.unlock(scroll) }
            locked.removeAll()
        }

        deinit {
            let locked = self.locked
            let wasHeld = held
            DispatchQueue.main.async {
                for scroll in locked { ScrollLock.unlock(scroll) }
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

/// A reorder ends in two steps. First the row glides to the place it lands in and the others close up around it
/// (`glide`, by `pull`), then the new order is saved with every row already there, drawn with no animation. Saved
/// straight away, the row's pull went to nothing in one frame while its place moved over many: it jumped back to where
/// the drag began and slid down from there.
enum ReorderDrop {
    /// It ends on time: a spring is still a point or two away when it says it is done.
    static var glide: Animation? { Theme.reduceMotion ? nil : Theme.ease(0.3) }

    /// How far a row moves to go from one place to another: past every row in between.
    static func pull(from: Int, to place: Int, heights: [CGFloat], spacing: CGFloat) -> CGFloat {
        let passed = place > from ? heights[min(from + 1, heights.count)..<min(place + 1, heights.count)]
                                  : heights[max(0, min(place, from))..<from]
        let distance = passed.reduce(0) { $0 + $1 + spacing }
        return place > from ? distance : -distance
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
