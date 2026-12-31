import SwiftUI

/// "I need your feedback" (Henry's words), once, after the first workout of one's own: by then there is something to say.
/// A shake on it opens the report (`RootView`).
struct FeedbackCard: View {
    let shakeIsOn: Bool
    @CloseCard private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: Theme.section) {
            // At the largest text sizes the words scroll; the button always shows.
            ViewThatFits(in: .vertical) {
                words
                ScrollView { words }.scrollBounceBehavior(.basedOnSize).softEdges()
            }
            Button("Got it") { dismiss() }
                .buttonStyle(.primary)
                .accessibilityIdentifier("feedback.done")
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: "iphone.radiowaves.left.and.right")
                .font(.system(size: 52, weight: .semibold))
                .foregroundStyle(Theme.accentInk)
                // It shakes, like the phone should.
                .symbolEffect(.wiggle, options: .repeat(.periodic(delay: 1.2)), isActive: !reduceMotion)
                .accessibilityHidden(true)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 16)
            Text("I need your feedback")
                .font(.title.bold())
                .fontDesign(.rounded)
                .accessibilityAddTraits(.isHeader)
            Text("Don’t like something? Need another button or a new feature? Does an animation look terrible? Whatever it is, \(shakeIsOn ? "" : "turn on Shake to report in Settings, under Feedback, then ")shake your \(Device.name) right on that screen and tell me.\n\nThe report shows me the screen and what you were doing. You see all of it before you send it.")
                .font(.body)
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Brings the card up once, after the first workout of one's own, when its summary has gone.
struct AsksFeedback: ViewModifier {
    let due: Bool
    @Binding var up: Bool
    @EnvironmentObject private var model: AppModel

    /// Any card is up, or still sliding away.
    @MainActor static var cardIsUp: Bool { ScreenPicture.window?.rootViewController?.presentedViewController != nil }

    func body(content: Content) -> some View {
        content
            .task(id: due) {
                guard due else { up = false; return }
                await LaunchGate.opened()
                repeat { try? await Task.sleep(for: .milliseconds(600)) } while Self.cardIsUp && !Task.isCancelled
                if !Task.isCancelled { up = true }
            }
            .cardCover(isPresented: Binding(get: { up }, set: { if !$0 { close() } })) {
                FeedbackCard(shakeIsOn: model.prefs.shakeToReport)
            }
    }

    private func close() {
        up = false
        model.setFeedbackDue(false)
    }
}
