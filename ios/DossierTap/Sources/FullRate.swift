import UIKit
import UIKit.UIGestureRecognizerSubclass

// On an iPhone with a 120 Hz screen SwiftUI's own animations ran at 60: opening Filters took 3 to 5 ms a frame and still
// showed a new one only every 16.7 ms, while the same page moved at up to 120 under a finger (recorded on an iPhone 16
// Pro, builds 35 and 36). The system picks the rate, and nothing in SwiftUI can ask for another. So the app asks, from
// the moment a finger comes down until what it set off has come to rest, and at no other time: it costs battery.
// Low Power Mode, Limit Frame Rate and a hot phone still hold it at 60.

/// Watches every touch in a window. It never takes one: taps, holds and scrolls go on as without it.
@MainActor final class FullRate: UIGestureRecognizer, UIGestureRecognizerDelegate {
    /// The longest movement a tap sets off, with what the tap itself takes.
    private static let rest: TimeInterval = 1

    /// When a finger last came down or was lifted, in system uptime.
    private(set) static var lastTouch: TimeInterval = 0

    private var link: UIUpdateLink?
    private var off: DispatchWorkItem?

    static func install(in window: UIWindow) {
        guard window.gestureRecognizers?.contains(where: { $0 is FullRate }) != true else { return }
        let watcher = FullRate(target: nil, action: nil)
        watcher.cancelsTouchesInView = false
        watcher.delaysTouchesBegan = false
        watcher.delaysTouchesEnded = false
        watcher.delegate = watcher
        window.addGestureRecognizer(watcher)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        Self.lastTouch = ProcessInfo.processInfo.systemUptime
        off?.cancel()
        off = nil
        if link == nil, let scene = view?.window?.windowScene ?? (view as? UIWindow)?.windowScene {
            let link = UIUpdateLink(windowScene: scene) { _, _ in }
            link.requiresContinuousUpdates = true
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
            self.link = link
        }
        link?.isEnabled = true
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { lifted(event) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { lifted(event) }

    private func lifted(_ event: UIEvent) {
        let down = event.touches(for: self)?.contains { $0.phase != .ended && $0.phase != .cancelled } ?? false
        if !down { state = .failed }
    }

    override func reset() {
        super.reset()
        Self.lastTouch = ProcessInfo.processInfo.systemUptime
        off?.cancel()
        let off = DispatchWorkItem { [weak self] in self?.link?.isEnabled = false }
        self.off = off
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.rest, execute: off)
    }

    override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}
