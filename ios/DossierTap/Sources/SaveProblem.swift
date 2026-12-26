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
        case (.other, false): return "Keep Dossier open. It keeps trying to save."
        case (.other, true): return "Still not saved. Share a copy to be safe."
        case (_, false): return "Keep Dossier open. It saves once there is room."
        case (_, true): return "Still full. Delete something large, like a video."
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
                    .rolls(advice, past: Theme.lines)
            }
            buttons {
                ShareLink(item: model.persistedText, preview: SharePreview("Dossier log")) { Text("Share a copy") }
                    .buttonStyle(GlassCapsuleStyle(fullWidth: true))
                Button("Try again") {
                    guard !model.saveNow() else { return }
                    withAnimation(Theme.spring) { tried = true }
                    AccessibilityNotification.Announcement(advice).post()
                }
                .buttonStyle(PrimaryButtonStyle(height: Theme.tap, radius: Theme.tap / 2))
            }
        }
        .foregroundStyle(Theme.text)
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
