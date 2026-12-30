import DeclaredAgeRange
import SwiftUI

/// Texas (SB 2420), California (AB 1043) and similar laws want an app to ask the system for the user's age range when
/// it opens. Asked on each launch, only where iOS says a law applies to this person; everywhere else nothing shows.
/// Dossier is the same at every age, so the answer changes nothing and is never kept or sent.
///
/// Needs the Declared Age Range capability, which Apple gives to paid developer teams only (see the entitlements in
/// project.yml). Without it iOS refuses the question and the app carries on.
struct AgeCheck: ViewModifier {
    /// The app is on screen.
    let ready: Bool
    /// Once per launch: the walkthrough swaps the app for its sample and back, which would ask twice more.
    @MainActor private static var asked = false
    @Environment(\.requestAgeRange) private var requestAgeRange

    func body(content: Content) -> some View {
        content.task(id: ready) {
            guard ready, !Self.asked, #available(iOS 26.2, *) else { return }
            Self.asked = true
            guard (try? await AgeRangeService.shared.isEligibleForAgeFeatures) == true, !Task.isCancelled else {
                // The walkthrough came up meanwhile: asked once the app is back.
                if Task.isCancelled { Self.asked = false }
                return
            }
            _ = try? await requestAgeRange(ageGates: 13, 16, 18)
        }
    }
}
