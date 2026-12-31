import SwiftUI

/// The system's spinner for a wait nobody can time. It comes up only once the wait has gone on for a moment: most are over
/// before that, and a spinner that comes and goes at once is a flicker that says nothing.
struct Waiting: View {
    @State private var shown = false

    var body: some View {
        ZStack {
            if shown { ProgressView().transition(Theme.grow()) }
        }
        .task {
            do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
            withAnimation(Theme.reduceMotion ? nil : Theme.snappy) { shown = true }
        }
    }
}
