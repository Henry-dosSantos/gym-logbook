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
    /// Carrying a row to the top or bottom edge of the page scrolls it, while the finger is on this stretch of the
    /// list (up and down, in `coordinateSpace`). Nil: the page stays still.
    var scrollsOver: ClosedRange<CGFloat>?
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
        /// Scrolls the page under a row carried to its edge.
        private var edges: EdgeScroll?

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

        /// A page under the finger has it: a slow swipe would otherwise take hold of something on the page too.
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool { !PageGesture.tracking }

        func lock(_ hold: UIGestureRecognizer) {
            PageGesture.hold()
            HoldGate.began()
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

        /// The page starts to follow a carried row (see `scrollsOver`).
        func follow(_ hold: UIGestureRecognizer, from point: CGPoint) {
            guard let window = hold.view?.window, let page = locked.first(where: EdgeScroll.fits) else { return }
            edges = EdgeScroll(page, finger: hold.location(in: window).y, point: point)
        }

        /// Where the finger is in the list now, the page's own scrolling included; `point` when the page stays still.
        func carry(_ hold: UIGestureRecognizer, to point: CGPoint, over range: ClosedRange<CGFloat>?,
                   moved: @escaping (CGPoint) -> Void) -> CGPoint {
            guard let edges, let range, let window = hold.view?.window else { return point }
            return edges.carry(to: hold.location(in: window).y, over: range, moved: moved)
        }

        func unlock() {
            edges?.stop()
            edges = nil
            if held {
                PageGesture.release()
                HoldGate.ended()
            }
            held = false
            for scroll in locked { ScrollLock.unlock(scroll) }
            locked.removeAll()
        }

        deinit {
            let locked = self.locked
            let wasHeld = held
            let edges = self.edges
            DispatchQueue.main.async {
                edges?.stop()
                for scroll in locked { ScrollLock.unlock(scroll) }
                if wasHeld {
                    PageGesture.release()
                    HoldGate.ended()
                }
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
            if scrollsOver != nil { context.coordinator.follow(hold, from: point) }
            began(point)
        case .changed:
            changed(context.coordinator.carry(hold, to: point, over: scrollsOver, moved: changed))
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

/// Scrolls a page while a row is carried near its top or bottom edge, faster the nearer it gets, and keeps the row under
/// the finger meanwhile: every step moves the page and the row in the same frame. Scrolled with an animation instead, the
/// row went off with the page and was put back at the finger's next move, so it shook.
@MainActor private final class EdgeScroll: NSObject {
    private weak var page: UIScrollView?
    private let startFinger: CGFloat
    private let startPoint: CGPoint
    private let startOffset: CGFloat
    private var finger: CGFloat
    private var range: ClosedRange<CGFloat> = 0...0
    private var moved: ((CGPoint) -> Void)?
    private var link: CADisplayLink?
    /// Points a second with the finger at the very edge.
    private let topSpeed: CGFloat = 620

    /// A page with something to scroll to, not a row of chips or a small box in it.
    static func fits(_ page: UIScrollView) -> Bool {
        page.bounds.height > 200 && limits(page).upperBound > limits(page).lowerBound
    }

    private static func limits(_ page: UIScrollView) -> ClosedRange<CGFloat> {
        let inset = page.adjustedContentInset
        return -inset.top...max(-inset.top, page.contentSize.height + inset.bottom - page.bounds.height)
    }

    /// `finger`: down the window; `point`: the same spot in the list.
    init(_ page: UIScrollView, finger: CGFloat, point: CGPoint) {
        self.page = page
        self.finger = finger
        startFinger = finger
        startPoint = point
        startOffset = page.contentOffset.y
    }

    private var point: CGPoint {
        let scrolled = (page?.contentOffset.y ?? startOffset) - startOffset
        return CGPoint(x: startPoint.x, y: startPoint.y + finger - startFinger + scrolled)
    }

    func carry(to finger: CGFloat, over range: ClosedRange<CGFloat>, moved: @escaping (CGPoint) -> Void) -> CGPoint {
        self.finger = finger
        self.range = range
        self.moved = moved
        if speed == 0 { stop() } else if link == nil {
            let link = CADisplayLink(target: self, selector: #selector(step(_:)))
            // As a finger's own scroll: at 60 the page went in steps beside the row it carries.
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
            link.add(to: .main, forMode: .common)
            self.link = link
        }
        return point
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    /// Down is above 0. Only toward an edge the row was carried to: a row picked up beside one stays where it is.
    private var speed: CGFloat {
        guard let page else { return 0 }
        let frame = page.convert(page.bounds, to: nil), inset = page.adjustedContentInset
        let top = frame.minY + inset.top, bottom = frame.maxY - inset.bottom
        let zone = min(90, (bottom - top) * 0.2)
        guard zone > 0 else { return 0 }
        if finger > startFinger + 8, point.y < range.upperBound {
            let near = min(1, max(0, (finger - bottom + zone) / zone))
            return near * near * topSpeed
        }
        if finger < startFinger - 8, point.y > range.lowerBound {
            let near = min(1, max(0, (top + zone - finger) / zone))
            return -near * near * topSpeed
        }
        return 0
    }

    @objc private func step(_ link: CADisplayLink) {
        guard let page else { return stop() }
        let limits = Self.limits(page), now = page.contentOffset.y
        let time = min(link.targetTimestamp - link.timestamp, 1 / 30)
        // Slower over the last stretch, of the page or of the list, so the page comes to rest instead of stopping dead.
        let left = speed > 0 ? min(limits.upperBound - now, range.upperBound - point.y)
                             : min(now - limits.lowerBound, point.y - range.lowerBound)
        let pace = min(abs(speed), max(24, left * 9)) * (speed < 0 ? -1 : 1)
        let next = min(limits.upperBound, max(limits.lowerBound, now + pace * time))
        guard next != now else { return stop() }
        page.contentOffset.y = next
        moved?(point)
    }
}

/// A reorder ends in two steps. First the row glides to the place it lands in and the others close up around it
/// (`glide`, by `pull`), then the new order is saved with every row already there, drawn with no animation. Saved
/// straight away, the row's pull went to nothing in one frame while its place moved over many: it jumped back to where
/// the drag began and slid down from there.
enum ReorderDrop {
    /// It ends on time: a spring is still a point or two away when it says it is done. And it starts from rest, like the
    /// row under the finger: laying out the page takes the first frames, and on a curve that starts at full speed the
    /// row was already half way in the first one drawn.
    static var glide: Animation? { Theme.reduceMotion ? nil : .timingCurve(0.42, 0, 0.3, 1, duration: 0.32) }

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
                           began: { _ in Haptics.lightTap(); open() },
                           changed: { _ in }, ended: { _ in }))
    }
}

/// A SwiftUI button under a hold still gets its tap when the finger lifts (the UIKit hold doesn't stop it), so a
/// tap action that a hold can sit on checks `justHeld` first and does nothing for that lift. `HoldToDrag` says when.
@MainActor
enum HoldGate {
    /// A finger is holding something now.
    private(set) static var holding = false
    private static var lastEnded = Date.distantPast

    static var justHeld: Bool { holding || Date().timeIntervalSince(lastEnded) < 0.4 }

    static func began() { holding = true }

    static func ended() {
        holding = false
        lastEnded = Date()
    }
}
