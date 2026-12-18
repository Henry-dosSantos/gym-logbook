import DossierCore
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Bring a history in: a Dossier log, or a CSV from Strong, Hevy or similar, pasted or chosen as a file. See what is
/// in it, then import. One view for the welcome screen and for Settings (as a sheet). Importing over a log that
/// already has workouts asks first.
struct ImportFlow: View {
    @EnvironmentObject private var model: AppModel
    /// Leave without importing (the "Back" on the first step).
    let onCancel: () -> Void
    /// The log was replaced.
    let onImported: () -> Void
    /// Open on the AI prompt, for the empty welcome screen.
    var opensAI = false

    /// What a CSV import adds to the preview.
    private struct CSVInfo: Equatable {
        let source: String
        let skipped: Int
        let units: String

        var line: String {
            switch source {
            case "Strong": return "From Strong"
            case "Hevy": return "From Hevy"
            default: return "From a CSV file"
            }
        }
    }

    private enum Stage: Equatable {
        case source
        case ask
        /// A text box to paste (or type, or fix up) a log by hand.
        case write
        case preview(String, LogSummary, CSVInfo?, [ImportIssue])
        case empty
    }

    @State private var stage = Stage.source
    @State private var choosing = false
    @State private var confirmFile = false
    @State private var confirming = false
    @State private var importFailed = false
    @State private var aiText = ""
    @State private var pastedText = ""
    @FocusState private var writing: Bool
    @State private var copied = false
    @State private var mergeOnImport = false
    /// The action buttons morph between stages: Choose a file becomes Import, Back stays Back.
    @Namespace private var glass
    @Environment(\.horizontalSizeClass) private var hSize

    private var margin: CGFloat { hSize == .regular ? 32 : 20 }
    /// A focused single-task screen: on a wide window the column stays 640 pt, centred (as in Apple's setup screens).
    private var columnWidth: CGFloat { hSize == .regular ? 640 : .infinity }

    var body: some View {
        // Centred in the height that is left above the buttons.
        VStack(alignment: .leading, spacing: Theme.section) {
            switch stage {
            case .source: source
            case .ask: ask
            case .write: write
            case let .preview(_, summary, csv, issues): preview(summary, csv, issues)
            case .empty: empty
            }
        }
        .frame(maxWidth: columnWidth, alignment: .leading)
        .padding(.horizontal, margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .background(Theme.background)
        .safeAreaInset(edge: .bottom) { actions }
        .animation(Theme.spring, value: stage)
        .onAppear { if opensAI, stage == .source { stage = .ask } }
        .cardCover(isPresented: $confirmFile) {
            ConfirmCard(title: "Choose a file on this iPhone?",
                        message: "iOS opens its own file picker. A Dossier log or a CSV both work.",
                        confirmTitle: "Choose a file",
                        confirm: { confirmFile = false; choosing = true },
                        cancel: { confirmFile = false })
        }
        .fileImporter(isPresented: $choosing, allowedContentTypes: Self.fileTypes, allowsMultipleSelection: false) { result in
            if case let .success(urls) = result, let url = urls.first { load(url) }
        }
        .alert("Import paused", isPresented: $importFailed) {
            Button("Try again") { commit() }
            Button("Keep current log", role: .cancel) {}
        } message: {
            Text("Couldn’t back up or save the log. Your current workouts are unchanged.")
        }
        .cardCover(isPresented: $confirming) {
            ConfirmCard(title: mergeOnImport ? "Add these sessions?" : "Replace your log?",
                        message: mergeOnImport
                            ? "Sessions already in your log stay as they are. A backup is saved first."
                            : "Your current log is saved as a backup first.",
                        confirmTitle: mergeOnImport ? "Import" : "Replace log",
                        confirm: { commit() },
                        cancel: { confirming = false })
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
            Text("A Dossier log, a CSV from Strong or Hevy, or a log an AI converted for you.")
                .font(.body.weight(.semibold))
            Text("Dossier keeps everything it can read and learns your split, exercises and weights from it. If it can't make sense of something, it tells you before importing instead of guessing.")
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
        }
    }

    private func preview(_ s: LogSummary, _ csv: CSVInfo?, _ issues: [ImportIssue]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.group) {
                if let csv {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(csv.line)
                            .font(.headline)
                        if csv.skipped > 0 {
                            Text(csv.skipped == 1
                                 ? "1 row left out: its date couldn't be read."
                                 : "\(csv.skipped) rows left out: their dates couldn't be read.")
                                .font(.subheadline.weight(.semibold))
                        }
                    }
                }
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
                    if mergeOnImport, case let .preview(text, _, _, _) = stage {
                        let counts = importCounts(model.text, text, Date())
                        Text(counts.newSessions == 1 ? "1 new session" : "\(counts.newSessions) new sessions")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    ForEach(s.top, id: \.self) { name in
                        Text(name)
                            .font(.body.weight(.semibold))
                            .lineLimit(1)
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.tile, in: Theme.squircle)

                if issues.isEmpty {
                    Label("Everything was read.", systemImage: "checkmark")
                        .font(.subheadline.weight(.semibold))
                } else {
                    issueList(issues)
                }
            }
            .padding(.vertical, Theme.section)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    /// The lines Dossier could not fully read. They are imported as written (nothing is thrown away), they just do
    /// not count toward stats until fixed.
    private func issueList(_ issues: [ImportIssue]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(issues.count == 1 ? "1 line needs a look" : "\(issues.count) lines need a look")
                .font(.headline)
            Text("They're kept in your log exactly as written, but won't count toward stats or suggestions until you fix them.")
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 10) {
                ForEach(issues.prefix(Self.issuesShown), id: \.line) { issue in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Line \(issue.line): \(issue.problems.joined(separator: ", "))")
                            .font(.footnote.weight(.semibold))
                        Text(issue.text)
                            .font(.system(.footnote, design: .monospaced))
                            .lineLimit(1)
                    }
                }
                if issues.count > Self.issuesShown {
                    Text("and \(issues.count - Self.issuesShown) more")
                        .font(.footnote.weight(.semibold))
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.tile, in: Theme.squircleSmall)
        }
    }

    private static let issuesShown = 8

    private var ask: some View {
        VStack(alignment: .leading, spacing: Theme.group) {
            Text("Ask an AI")
                .font(.largeTitle.bold())
                .fontDesign(.rounded)
            Text("Copy the prompt into any chatbot with your log. Paste only its answer here.")
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
            Button(copied ? "Copied" : "Copy prompt") {
                UIPasteboard.general.string = aiImportPrompt
                copied = true
                Haptics.success()
            }
            .buttonStyle(.glassSquircle)
            TextEditor(text: $aiText)
                .font(.system(.footnote, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(8)
                .frame(minHeight: 160)
                .background(Theme.tile, in: Theme.squircleSmall)
                .accessibilityLabel("Converted log")
        }
    }

    /// Paste with a long press (or the keyboard's paste), edit if needed, then Review. The same reader as files:
    /// a Dossier log or a Strong/Hevy CSV.
    private var write: some View {
        VStack(alignment: .leading, spacing: Theme.group) {
            Text("Paste your log")
                .font(.largeTitle.bold())
                .fontDesign(.rounded)
            Text("Touch and hold in the box, then Paste. A Dossier log or a CSV from Strong or Hevy both work.")
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
            ZStack(alignment: .topLeading) {
                TextEditor(text: $pastedText)
                    .font(.system(.footnote, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .focused($writing)
                    .padding(8)
                    .accessibilityLabel("Log to import")
                if pastedText.isEmpty {
                    // An example of the format, in full colour (no faint placeholder text).
                    Text("11/21\nPush\nBench-290-3/270-5/")
                        .font(.system(.footnote, design: .monospaced))
                        .padding(.horizontal, 13)
                        .padding(.vertical, 16)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .frame(minHeight: 200, maxHeight: .infinity)
            .background(Theme.tile, in: Theme.squircleSmall)
            if !pastedText.isEmpty {
                Button("Clear", systemImage: "xmark.circle") { pastedText = "" }
                    .buttonStyle(GlassCapsuleStyle())
            }
        }
        .onAppear { writing = true }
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
        GlassEffectContainer(spacing: Theme.group) {
            VStack(spacing: Theme.group) {
                switch stage {
                case .source:
                    PasteButton(payloadType: String.self) { strings in
                        let text = normalizeImportedText(strings.joined(separator: "\n"))
                        Task { @MainActor in show(text) }
                    }
                    .buttonBorderShape(.roundedRectangle(radius: Theme.radiusButton))
                    // Follows the appearance: white in Dark Mode, black in Light (white on white was invisible).
                    .tint(Theme.text)
                    .labelStyle(.titleAndIcon)
                    .controlSize(.large)
                    .frame(maxWidth: .infinity, minHeight: Theme.actionHeight)
                    Button("Paste into a text box", systemImage: "doc.on.clipboard") {
                        withAnimation(Theme.spring) { stage = .write }
                    }
                    .buttonStyle(.glassSquircle)
                    Button("Ask an AI") {
                        mergeOnImport = true
                        withAnimation(Theme.spring) { stage = .ask }
                    }
                    .buttonStyle(.glassSquircle)
                    Button("Choose a file") { confirmFile = true }
                        .buttonStyle(.glassSquircle)
                        .glassEffectID("main", in: glass)
                    back("Back", to: nil)
                case .write:
                    Button("Review") {
                        writing = false
                        show(normalizeImportedText(pastedText))
                    }
                    .buttonStyle(.primary)
                    .glassEffectID("main", in: glass)
                    .disabled(pastedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    back("Back", to: .source)
                case .ask:
                    Button("Review") { show(aiText, merge: true) }
                        .buttonStyle(.primary)
                        .disabled(aiText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    back("Back", to: .source)
                case let .preview(text, _, _, _):
                    Button("Import") {
                        if model.text.isEmpty { commit(text) } else { confirming = true }
                    }
                    .buttonStyle(.primary)
                    .glassEffectID("main", in: glass)
                    // Back to the text box when that's where it came from, with the text still there to fix.
                    back("Back", to: pastedText.isEmpty ? .source : .write)
                case .empty:
                    back("Back", to: pastedText.isEmpty ? .source : .write)
                }
            }
        }
        .frame(maxWidth: columnWidth)
        .padding(.horizontal, margin)
        .padding(.bottom, 8)
    }

    /// A small glass capsule: one step back, or out of the flow when `step` is nil.
    private func back(_ title: String, to step: Stage?) -> some View {
        Button(title) {
            if let step { withAnimation(Theme.spring) { stage = step } } else { onCancel() }
        }
        .buttonStyle(GlassCapsuleStyle())
        .glassEffectID("back", in: glass)
    }

    /// A CSV (its first line is a header with an exercise column) is converted to a log first; anything else is
    /// taken as a Dossier log.
    private func show(_ text: String, merge: Bool = false) {
        mergeOnImport = merge
        if let csv = convertCSV(text, units: model.prefs.units, storeIn: model.text.isEmpty ? nil : model.prefs.logUnit) {
            let summary = summarize(csv.log, Date())
            withAnimation(Theme.spring) {
                stage = csv.workouts == 0
                    ? .empty
                    : .preview(csv.log, summary, CSVInfo(source: csv.source, skipped: csv.skippedRows, units: csv.units),
                               importIssues(csv.log))
            }
            return
        }
        let summary = summarize(text, Date())
        withAnimation(Theme.spring) {
            stage = summary.workouts == 0 ? .empty : .preview(text, summary, nil, importIssues(text))
        }
    }

    private func commit(_ text: String? = nil) {
        guard let text = text ?? previewText else { return }
        do {
            let empty = model.text.isEmpty
            try model.importLog(text, merge: mergeOnImport)
            if empty, case let .preview(_, _, csv, _) = stage, let csv { model.useImportedUnit(csv.units) }
        } catch {
            importFailed = true
            confirming = false
            return
        }
        confirming = false
        onImported()
    }

    private var previewText: String? {
        if case let .preview(text, _, _, _) = stage { return text }
        return nil
    }

    private func load(_ url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let data = (try? Data(contentsOf: url)) ?? Data()
        show(cleanImportedText(data) ?? "")
    }

    // MARK: Helpers

    private static let fileTypes: [UTType] = [.plainText, .text, .commaSeparatedText] + (UTType(filenameExtension: "md").map { [$0] } ?? [])

    /// "Mar 3, 2025".
    private static func day(_ date: Date) -> String {
        date.formatted(.dateTime.month(.abbreviated).day().year())
    }
}

/// First launch: one big "Get started", and a small way in for someone who already has a Dossier log.
/// The two choices that change what you see from the first set: units and how your days cycle.
private struct WelcomeSetup: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.group) {
            HStack {
                Text("Units").font(.headline)
                Spacer(minLength: 8)
                Picker("Units", selection: Binding(get: { model.prefs.units }, set: { model.setUnits($0) })) {
                    Text("lb").tag("lb")
                    Text("kg").tag("kg")
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 160)
            }
            .frame(minHeight: Theme.tap)
            PowerlifterOption()
            HStack {
                Text("Split").font(.headline)
                Spacer(minLength: 8)
                Picker("Split", selection: Binding(get: { model.prefs.split }, set: { model.setSplit($0) })) {
                    ForEach(SplitPreset.allCases, id: \.self) { preset in
                        Text(preset.title).tag(preset)
                    }
                }
                .pickerStyle(.menu)
            }
            .frame(minHeight: Theme.tap)
        }
        .padding(16)
        .background(Theme.tile, in: Theme.squircle)
    }
}

struct WelcomeView: View {
    @EnvironmentObject private var model: AppModel
    @State private var importing = false
    @State private var opensAI = false
    @Environment(\.horizontalSizeClass) private var hSize

    private var margin: CGFloat { hSize == .regular ? 32 : 20 }
    private var columnWidth: CGFloat { hSize == .regular ? 640 : .infinity }

    var body: some View {
        ZStack {
            if importing {
                ImportFlow(onCancel: { importing = false; opensAI = false },
                           onImported: { importing = false; opensAI = false },
                           opensAI: opensAI)
                    .transition(.opacity)
            } else {
                welcome
                    .transition(.opacity)
            }
        }
        .animation(Theme.spring, value: importing)
        .background(Theme.background)
        // A new phone with iCloud set up gets its log back here, before the user does anything.
        .task { await CloudSync.shared.attach(model) }
    }

    private var setup: some View { WelcomeSetup() }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 8) {
            Spacer()
            Text("Dossier")
                .font(.system(.largeTitle, design: .rounded).weight(.bold))
            Text("Log a workout in a few taps.")
                .font(.title3.weight(.semibold))
            Text("Import your history and Dossier learns your split, your exercises and the weights you use. Every workout after that comes planned and filled in, so most sets are a single tap.")
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, Theme.group)
            Text("No history? Start fresh and it learns as you go.")
                .font(.body)
                .padding(.top, 4)
            Spacer()
            setup
            Spacer()
        }
        .frame(maxWidth: columnWidth, alignment: .leading)
        .padding(.horizontal, margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .safeAreaInset(edge: .bottom) {
            GlassEffectContainer(spacing: Theme.group) {
                VStack(spacing: Theme.group) {
                    Button("Get started") {
                        withAnimation(Theme.spring) { model.completeOnboarding() }
                    }
                    .buttonStyle(.primary)
                    Button("Import") { opensAI = false; importing = true }
                        .buttonStyle(GlassCapsuleStyle())
                }
            }
            .frame(maxWidth: columnWidth)
            .padding(.horizontal, margin)
            .padding(.bottom, 8)
        }
    }
}
