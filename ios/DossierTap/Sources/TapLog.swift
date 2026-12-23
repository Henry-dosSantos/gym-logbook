import UIKit
import os

// TEMPORARY, removed before a merge: when touches reach the app and when the menus answer them.
enum TapLog {
    private static let log = Logger(subsystem: "tapqa", category: "tapqa")
    static func note(_ words: String) {
        log.notice("TAPQA \(String(format: "%.3f", ProcessInfo.processInfo.systemUptime), privacy: .public) \(words, privacy: .public)")
    }

    static func start() {
        guard let old = class_getInstanceMethod(UIApplication.self, #selector(UIApplication.sendEvent(_:))),
              let new = class_getInstanceMethod(UIApplication.self, #selector(UIApplication.tapqaSendEvent(_:))) else { return }
        method_exchangeImplementations(old, new)
    }
}

extension UIApplication {
    @objc dynamic func tapqaSendEvent(_ event: UIEvent) {
        for touch in event.allTouches ?? [] where touch.phase == .began || touch.phase == .ended || touch.phase == .cancelled {
            let at = touch.location(in: nil)
            TapLog.note("touch \(touch.phase == .began ? "down" : touch.phase == .ended ? "up" : "cancelled") made \(String(format: "%.3f", touch.timestamp)) at \(Int(at.x)),\(Int(at.y)) of \(event.allTouches?.count ?? 0) on \(touch.view.map { String(describing: type(of: $0)) } ?? "none")")
        }
        tapqaSendEvent(event)
    }
}
