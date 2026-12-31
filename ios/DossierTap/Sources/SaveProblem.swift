import SwiftUI

/// The log is not in its file: what is wrong in plain words, a copy to keep and another try. On the Workout tab it
/// stands under the sets, on Today at the top; on the other tabs a short message opens it. The app also tries again by itself.
struct SaveProblemCard: View {
    @EnvironmentObject private var model: AppModel
    /// Tried by hand, and still not saved.
    @State private var tried = false
    @Environment(\.dynamicTypeSize) private var typeSize

    static func title(_ why: AppModel.SaveBlock) -> String {
        why == .full ? "Not saved: \(Device.name) storage is full" : "Not saved yet"
    }

    private var advice: String {
        switch (model.saveBlocked, tried) {
        case (.other, false): return "Everything you logged is still here. Keep Dossier open while it tries again."
        case (.other, true): return "Still not saved. Share a copy to be safe, and keep Dossier open."
        case (_, false): return "Everything you logged is still here. Keep Dossier open and delete something large, like a video. It saves by itself."
        case (_, true): return "Still full. Share a copy to be safe, then delete something large, like a video."
        }
    }

    var body: some View {
        let buttons = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Theme.group))
                                                   : AnyLayout(HStackLayout(spacing: Theme.group))
        VStack(alignment: .leading, spacing: Theme.group) {
            VStack(alignment: .leading, spacing: 4) {
                Text(Self.title(model.saveBlocked ?? .full))
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                Text(advice)
                    .font(.subheadline)
                    .foregroundStyle(Theme.mid)
                    .fixedSize(horizontal: false, vertical: true)
                    .rolls(advice)
            }
            buttons {
                ShareLink(item: model.persistedText, preview: SharePreview("Dossier log")) { Text("Share a copy") }
                    .buttonStyle(GlassCapsuleStyle(fullWidth: true))
                Button("Try again") {
                    guard !model.saveNow() else { return }
                    withAnimation(Theme.spring) { tried = true }
                    AccessibilityNotification.Announcement(advice).post()
                }
                .buttonStyle(PrimaryButtonStyle(height: Theme.tap, radius: Theme.tap / 2)).felt()
            }
        }
        .foregroundStyle(Theme.text)
    }
}

/// A short message over the top of any page: what went wrong, and under it what to do. A tap puts it away.
struct ProblemNote: View {
    let problem: Problem
    let close: () -> Void

    var body: some View {
        Button(action: close) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: "exclamationmark.circle.fill").accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(problem.title).fontWeight(.semibold)
                    if !problem.advice.isEmpty { Text(problem.advice).foregroundStyle(Theme.mid) }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            }
            .font(.subheadline)
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Theme.squircleSmall)
            .glassEffect(.regular, in: Theme.squircleSmall)
        }
        .buttonStyle(.press)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .frame(maxWidth: 480)
        .padding(.horizontal, Theme.margin)
        .accessibilityHint("Closes this message")
    }
}

/// The same, on a card over any other tab. It closes once the log is saved.
struct SaveProblemSheet: View {
    @EnvironmentObject private var model: AppModel
    @CloseCard private var dismiss

    var body: some View {
        SaveProblemCard()
            .padding(20)
            .padding(.top, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardSurface()
            .onChange(of: model.saveBlocked == nil) { _, saved in if saved { dismiss() } }
    }
}
