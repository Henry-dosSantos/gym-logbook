import DossierCore
import SwiftUI
import UIKit

/// Hold a plus or minus button to keep adjusting, faster the longer it is held.
///
/// A tap stays the button's own action: exactly one step. A still hold of `repeatHoldDelay` (0.4 s) starts the
/// repeat with one step at once, then `repeatInterval` steps that speed up from about 8 to 25 a second. Because the
/// hold cancels the button's touch when it begins, releasing never adds a second step. Moving before the hold
/// completes fails it, so a drag that starts on a button still scrolls. Repeating stops on release, on cancel
/// (a sheet closing, the view going away) and when the app leaves the foreground. One timer per held button, and
/// it only exists while a finger is down.
///
/// Replaces `.buttonRepeatBehavior(.enabled)`: that repeats at a fixed rate, with no acceleration, and is
/// inconsistent on buttons with custom styles. Don't use both on one button.
struct HoldRepeat: UIGestureRecognizerRepresentable {
    let action: () -> Void
    var haptic: Bool

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var action: () -> Void = {}
        var haptic = true
        private var timer: Timer?
        private var step = 0
        private var lastTick = Date.distantPast
        private weak var lockedScroll: UIScrollView?
        private var wasScrollEnabled = true
        private let feedback = UISelectionFeedbackGenerator()
        private var resign: NSObjectProtocol?
        private var holding = false

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

        func start(from view: UIView?) {
            stop()
            // While repeating, the finger may drift: the screen must not scroll underneath it.
            var candidate = view
            while let current = candidate, !(current is UIScrollView) { candidate = current.superview }
            if let scroll = candidate as? UIScrollView {
                lockedScroll = scroll
                wasScrollEnabled = scroll.isScrollEnabled
                scroll.isScrollEnabled = false
            }
            resign = NotificationCenter.default.addObserver(forName: UIApplication.willResignActiveNotification,
                                                            object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.stop() }
            }
            PageGesture.hold()
            holding = true
            feedback.prepare()
            step = 0
            fire()
        }

        private func fire() {
            action()
            if haptic, Date().timeIntervalSince(lastTick) > 0.06 {
                feedback.selectionChanged()
                lastTick = Date()
            }
            let wait = repeatInterval(step: step)
            step += 1
            let next = Timer(timeInterval: wait, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.fire() }
            }
            // Common mode: keeps firing while UIKit is tracking touches.
            RunLoop.main.add(next, forMode: .common)
            timer = next
        }

        func stop() {
            if holding { PageGesture.release() }
            holding = false
            timer?.invalidate()
            timer = nil
            if let resign { NotificationCenter.default.removeObserver(resign) }
            resign = nil
            lockedScroll?.isScrollEnabled = wasScrollEnabled
            lockedScroll = nil
        }

        deinit {
            if holding { DispatchQueue.main.async { PageGesture.release() } }
            timer?.invalidate()
            if let resign { NotificationCenter.default.removeObserver(resign) }
            if let scroll = lockedScroll {
                let enabled = wasScrollEnabled
                DispatchQueue.main.async { scroll.isScrollEnabled = enabled }
            }
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let hold = UILongPressGestureRecognizer()
        hold.minimumPressDuration = repeatHoldDelay
        hold.allowableMovement = 10
        // Cancels the button's own touch, so the release after a hold is not one more tap.
        hold.cancelsTouchesInView = true
        hold.delegate = context.coordinator
        return hold
    }

    func updateUIGestureRecognizer(_ hold: UILongPressGestureRecognizer, context: Context) {
        context.coordinator.action = action
        context.coordinator.haptic = haptic
    }

    func handleUIGestureRecognizerAction(_ hold: UILongPressGestureRecognizer, context: Context) {
        context.coordinator.action = action
        context.coordinator.haptic = haptic
        switch hold.state {
        case .began: context.coordinator.start(from: hold.view)
        case .ended, .cancelled, .failed: context.coordinator.stop()
        default: break
        }
    }
}

extension View {
    /// Hold to repeat `action` with acceleration (see `HoldRepeat`). Put it on the plus or minus button whose tap
    /// performs the same single step. `haptic: false` where the value change already ticks.
    func holdToRepeat(haptic: Bool = true, _ action: @escaping () -> Void) -> some View {
        gesture(HoldRepeat(action: action, haptic: haptic))
    }
}
