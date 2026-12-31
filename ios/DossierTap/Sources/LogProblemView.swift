import DossierStore
import SwiftUI

/// Shown over the whole app when the log file is there but did not load. Nothing is written to the log while this
/// is up, so the file cannot be saved over. It goes away when the file loads ("Try again", or coming back to the
/// app) or when the user sets the file aside, which keeps it untouched in the Files app.
struct LogProblemView: View {
    @EnvironmentObject private var model: AppModel
    let problem: LogFile.Problem
    /// "Start a new log" asks once more before setting an unreadable file aside.
    @State private var confirming = false

    private var title: String {
        problem == .damaged ? "Part of your log can’t be read" : "Your log couldn’t be opened"
    }

    private var message: String {
        switch problem {
        case .damaged:
            return "Your workouts are safe: the file hasn’t been changed. Keep it as a copy, and carry on with everything that can still be read."
        case .unreadable:
            return confirming
                ? "Your log file will be kept, unchanged, in the Files app under On My \(Device.name), Dossier, as “Dossier log set aside”. The app will start with an empty log."
                : "Your workouts are safe: the file is still on this \(Device.name), unchanged. Nothing is written until it opens. If trying again doesn’t help, restart your \(Device.name)."
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.group) {
            Spacer()
            Image(systemName: "exclamationmark.triangle")
                .font(.largeTitle.weight(.semibold))
                .accessibilityHidden(true)
            Text(title)
                .font(.largeTitle.weight(.bold))
                .fontDesign(.rounded)
            Text(message)
                .font(.body)
            if let note = model.logProblemNote {
                Text(note)
                    .font(.body.weight(.semibold))
                    .transition(Theme.unfold)
            }
            Spacer()
            // Another choice takes over from the last one in place.
            Group {
                if problem == .damaged {
                    Button("Try again") { model.retryLog() }
                        .buttonStyle(GlassSquircleStyle()).felt()
                    Button("Keep a copy and continue") { model.setLogAside() }
                        .buttonStyle(PrimaryButtonStyle()).felt()
                } else if confirming {
                    Button("Go back") { confirming = false }
                        .buttonStyle(GlassSquircleStyle())
                    Button("Keep the file and start empty") { model.setLogAside() }
                        .buttonStyle(PrimaryButtonStyle()).felt()
                } else {
                    Button("Start a new log") { confirming = true }
                        .buttonStyle(GlassSquircleStyle())
                    Button("Try again") { model.retryLog() }
                        .buttonStyle(PrimaryButtonStyle()).felt()
                }
            }
            .transition(Theme.grow())
        }
        .foregroundStyle(Theme.text)
        .padding(Theme.margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Theme.background.ignoresSafeArea())
        .animation(Theme.spring, value: confirming)
        .animation(Theme.spring, value: model.logProblemNote)
        .onAppear { AccessibilityNotification.Announcement("\(title). \(message)").post() }
    }
}
