import UIKit

/// The finish reward's haptics, kept out of AppModel so the model compiles without UIKit. Everything else uses
/// SwiftUI's `sensoryFeedback`.
@MainActor
enum Haptics {
    private static let soft = UIImpactFeedbackGenerator(style: .soft)
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let solid = UIImpactFeedbackGenerator(style: .heavy)
    private static let crisp = UIImpactFeedbackGenerator(style: .rigid)
    private static let selection = UISelectionFeedbackGenerator()
    private static let notification = UINotificationFeedbackGenerator()
    private static var pattern: Task<Void, Never>?

    /// Wakes the Taptic Engine so the first tap has no lag.
    static func prepare() {
        soft.prepare()
        light.prepare()
        notification.prepare()
    }

    // The three moments of a workout each feel their own way, so they are told apart without looking.

    /// A set logged: one solid tap, like a plate set down.
    static func setLogged() { play([(0, solid, 1)]) }

    /// A set that beat every earlier one: the solid tap, then a quick rise.
    static func personalBest() { play([(0, solid, 1), (170, crisp, 0.5), (90, crisp, 0.75), (90, crisp, 1)]) }

    /// The rest ran out: three even beats.
    static func restOver() { play([(0, solid, 0.8), (190, solid, 0.8), (190, solid, 0.8)]) }

    /// Wakes the Taptic Engine for the next of those.
    static func prepareWorkout() {
        solid.prepare()
        crisp.prepare()
    }

    /// Each tap waits its milliseconds after the one before. A new pattern takes over from one still playing.
    private static func play(_ taps: [(wait: Int, UIImpactFeedbackGenerator, CGFloat)]) {
        pattern?.cancel()
        pattern = Task {
            for (wait, generator, strength) in taps {
                if wait > 0 { try? await Task.sleep(for: .milliseconds(wait)) }
                if Task.isCancelled { return }
                generator.impactOccurred(intensity: strength)
            }
            prepareWorkout()
        }
    }

    /// One soft tap; the ring draws with three of these, each stronger.
    static func rise(_ intensity: CGFloat) { soft.impactOccurred(intensity: intensity) }

    /// The checkmark landing.
    static func success() { notification.notificationOccurred(.success) }

    /// A new-best row appearing.
    static func row() { light.impactOccurred() }

    /// One light tap, from the one shared generator: a hold that takes, a choice.
    static func lightTap() {
        light.impactOccurred()
        light.prepare()
    }

    /// One step of a number under the finger. A generator made for each of them was still waking up as its tick was due, so
    /// the first ones came late or not at all.
    static func tick() {
        selection.selectionChanged()
        selection.prepare()
    }

    /// A number is held: the taps of the hold and the first step are on time.
    static func hold() {
        lightTap()
        selection.prepare()
    }
}
