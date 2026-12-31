import DossierCore
import SwiftUI
import UIKit

// The iPhone's own accessibility settings, for what the system's views don't do by themselves:
//   - Increase Contrast: `Color(light:dark:lightStrong:darkStrong:)` and `Theme.line`, never a fixed pale color.
//   - Differentiate Without Color: what only a color says gets a shape too (`SetPill`, the easier days on a chart).
//   - VoiceOver: `Spoken.say` for what changes away from the button that was tapped, `Spoken.stays` for what leaves by itself.
//   - Larger Text: a button in a bar that can't grow shows itself large when it is held (`largeWhenHeld`).

enum Spoken {
    /// Said over what VoiceOver reads of the button that was tapped, not cut off by it.
    @MainActor static func say(_ words: String) {
        guard UIAccessibility.isVoiceOverRunning else { return }
        var text = AttributedString(words)
        text.accessibilitySpeechAnnouncementPriority = .high
        AccessibilityNotification.Announcement(text).post()
    }

    /// How long an Undo that leaves by itself stays. Getting to it takes longer by VoiceOver or a switch: at least a minute
    /// (Apple: "Minimize use of time-boxed interface elements").
    @MainActor static func stays(_ seconds: Double) -> Double {
        UIAccessibility.isVoiceOverRunning || UIAccessibility.isSwitchControlRunning ? max(60, seconds) : seconds
    }
}

extension View {
    /// Held at the largest text sizes, its icon and name stand large in the middle of the screen, as a tab's do.
    func largeWhenHeld(_ name: String, _ symbol: String) -> some View {
        accessibilityShowsLargeContentViewer { Label(name, systemImage: symbol) }
    }
}

extension AppModel {
    /// What Log set just did, on `name`: "Set 2 logged, 205 lb for 5 reps. Next, Row. Rest, 2 minutes."
    func sayLogged(_ name: String, _ set: SetInput, as what: String? = nil) {
        guard !isSample else { return }
        let count = today.exercises.first { $0.key == key(name) }?.sets.count ?? 0
        var words = "\(what ?? "Set \(count)") logged, \(Format.set(scale(for: name).set(set.plain), units: unit(name)))."
        if let current, key(current) != key(name) { words += " Next, \(properName(current))." }
        if restEnds != nil { words += " Rest, \(RestFormat.spoken(restRemaining))." }
        Spoken.say(words)
    }
}
