import UIKit

/// The finish reward's haptics, kept out of AppModel so the model compiles without UIKit. Everything else uses
/// SwiftUI's `sensoryFeedback`.
@MainActor
enum Haptics {
    private static let soft = UIImpactFeedbackGenerator(style: .soft)
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let notification = UINotificationFeedbackGenerator()

    /// Wakes the Taptic Engine so the first tap has no lag.
    static func prepare() {
        soft.prepare()
        light.prepare()
        notification.prepare()
    }

    /// One soft tap; the ring draws with three of these, each stronger.
    static func rise(_ intensity: CGFloat) { soft.impactOccurred(intensity: intensity) }

    /// The checkmark landing.
    static func success() { notification.notificationOccurred(.success) }

    /// A new-best row appearing.
    static func row() { light.impactOccurred() }

    /// One light tap, from the one shared generator (the day-name swipe).
    static func lightTap() {
        light.impactOccurred()
        light.prepare()
    }
}
