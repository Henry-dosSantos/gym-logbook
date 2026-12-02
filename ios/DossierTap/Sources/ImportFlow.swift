import DossierCore
import SwiftUI
import UniformTypeIdentifiers

/// Bring a plain-text log in: paste it or choose a file, see what is in it, then import. One view for the welcome
/// screen and for Settings (as a sheet). Importing over a log that already has workouts asks first.
struct ImportFlow: View {
    @EnvironmentObject private var model: AppModel
    /// Leave without importing (the "Back" on the first step).
    let onCancel: () -> Void
    /// The log was replaced.
    let onImported: () -> Void

    private enum Stage: Equatable {
        case source
        case preview(String, LogSummary)
        case empty
    }

    @State private var stage = Stage.source
    @State private var choosing = false
    @State private var confirming = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.section) {
            switch stage {
            case .source: source
            case let .preview(_, summary): preview(summary)
            case .empty: empty
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.margin)
        .padding(.top, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.background)
        .safeAreaInset(edge: .bottom) { actions }
        .animation(Theme.spring, value: stage)
        .fileImporter(isPresented: $choosing, allowedContentTypes: Self.fileTypes, allowsMultipleSelection: false) { result in
            if case let .success(urls) = result, let url = urls.first { load(url) }
        }
        .confirmationDialog("Replace your log?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Replace log", role: .destructive) { commit() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Export your current log first if you want to keep it.")
        }
    }

    // MARK: Stages

    private var source: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Import your log")
                .font(.largeTitle.bold())
                .fontDesign(.rounded)
            Text("Paste it, or choose a file.")
                .font(.title3.weight(.semibold))
        }
    }

    private func preview(_ s: LogSummary) -> some View {
        VStack(alignment: .leading, spacing: Theme.group) {
            Text(s.workouts == 1 ? "1 workout" : "\(s.workouts) workouts")
                .font(.largeTitle.bold())
                .fontDesign(.rounded)
            VStack(alignment: .leading, spacing: 8) {
                if let first = s.first, let last = s.last {
                    Text("\(Self.day(first)) \u{2013} \(Self.day(last))")
                        .font(.headline)
                }
                Text(s.exercises == 1 ? "1 exercise" : "\(s.exercises) exercises")
                    .font(.headline)
                ForEach(s.top, id: \.self) { name in
                    Text(name)
                        .font(.body.weight(.semibold))
                        .lineLimit(1)
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.tile, in: Theme.squircle)
        }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: Theme.group) {
            Text("No workouts found in that text.")
                .font(.title3.weight(.semibold))
            Text("11/21\nPush\nBench-290-3/270-5/")
                .font(.system(.footnote, design: .monospaced))
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.tile, in: Theme.squircleSmall)
        }
    }

    // MARK: Actions

    @ViewBuilder
    private var actions: some View {
        VStack(spacing: Theme.group) {
            switch stage {
            case .source:
                PasteButton(payloadType: String.self) { strings in
                    let text = normalizeImportedText(strings.joined(separator: "\n"))
                    Task { @MainActor in show(text) }
                }
                .buttonBorderShape(.roundedRectangle(radius: 22))
                .tint(.white)
                .labelStyle(.titleAndIcon)
                .controlSize(.large)
                .frame(maxWidth: .infinity, minHeight: 60)
                Button("Choose a file") { choosing = true }
                    .buttonStyle(GlassSquircleStyle(height: 60, radius: 22))
                back("Back", to: nil)
            case let .preview(text, _):
                Button("Import") {
                    if model.text.isEmpty { commit(text) } else { confirming = true }
                }
                .buttonStyle(PrimaryButtonStyle(height: 60, radius: 22))
                back("Back", to: .source)
            case .empty:
                back("Back", to: .source)
            }
        }
        .padding(.horizontal, Theme.margin)
        .padding(.bottom, 8)
    }

    /// A small glass capsule: one step back, or out of the flow when `step` is nil.
    private func back(_ title: String, to step: Stage?) -> some View {
        Button(title) {
            if let step { withAnimation(Theme.spring) { stage = step } } else { onCancel() }
        }
        .buttonStyle(GlassCapsuleStyle())
    }

    private func show(_ text: String) {
        let summary = summarize(text, Date())
        withAnimation(Theme.spring) {
            stage = summary.workouts == 0 ? .empty : .preview(text, summary)
        }
    }

    private func commit(_ text: String? = nil) {
        guard let text = text ?? previewText else { return }
        model.replaceLog(text)
        onImported()
    }

    private var previewText: String? {
        if case let .preview(text, _) = stage { return text }
        return nil
    }

    private func load(_ url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let data = (try? Data(contentsOf: url)) ?? Data()
        show(cleanImportedText(data) ?? "")
    }

    // MARK: Helpers

    private static let fileTypes: [UTType] = [.plainText, .text] + (UTType(filenameExtension: "md").map { [$0] } ?? [])

    /// "Mar 3, 2025".
    private static func day(_ date: Date) -> String {
        date.formatted(.dateTime.month(.abbreviated).day().year())
    }
}

/// First launch: one big "Get started", and a small way in for someone who already has a Dossier log.
struct WelcomeView: View {
    @EnvironmentObject private var model: AppModel
    @State private var importing = false

    var body: some View {
        welcome
            // A new phone with iCloud set up gets its log back here, before the user does anything.
            .task { await CloudSync.shared.attach(model) }
    }

    @ViewBuilder
    private var welcome: some View {
        ZStack {
            if importing {
                ImportFlow(onCancel: { importing = false }, onImported: {})
                    .transition(.opacity)
            } else {
                welcome
                    .transition(.opacity)
            }
        }
        .animation(Theme.spring, value: importing)
        .background(Theme.background)
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 8) {
            Spacer()
            Text("Dossier")
                .font(.system(.largeTitle, design: .rounded).weight(.bold))
            Text("Log a workout in a few taps.")
                .font(.title3.weight(.semibold))
            Spacer()
        }
        .padding(.horizontal, Theme.margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: Theme.group) {
                Button("Get started") {
                    withAnimation(Theme.spring) { model.completeOnboarding() }
                }
                .buttonStyle(PrimaryButtonStyle(height: 60, radius: 22))
                Button("I have a Dossier log") { importing = true }
                    .buttonStyle(GlassCapsuleStyle())
            }
            .padding(.horizontal, Theme.margin)
            .padding(.bottom, 8)
        }
    }
}
