import DossierCore
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Bring a history in: any log converted by a chatbot (the suggested way), or a file (a CSV from Strong or Hevy, an
/// Excel file, a Dossier backup). See what is in it, then import. One view for setup and for Settings (as a sheet).
/// An import adds to the log that is there, and asks first; it never replaces it. Workouts from a coach, a website or other
/// apps come in the same way, those still to do as plans for their days (`IncomingPreview`).
struct ImportFlow: View {
    @EnvironmentObject private var model: AppModel
    /// Leave without importing (the "Back" on the first step).
    let onCancel: () -> Void
    /// The log was imported. True when it started from this import and nothing said whether its weights are in
    /// pounds or kilograms (a CSV says).
    let onImported: (_ unitUnknown: Bool) -> Void
    /// Where it opens: the choice of AI or file (Settings), or straight into one of them (setup already asked).
    var start: Start = .choose

    enum Start: Hashable { case choose, ai, file, coach }

    /// What a CSV import adds to the preview.
    private struct CSVInfo: Equatable {
        let source: String
        let skipped: Int
        let noReps: Int
        /// The unit its distances were read in when the file doesn't say, spelled out ("miles").
        let assumedDistance: String?
        let units: String
        let unitKnown: Bool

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
        /// A file that takes a while to read, by its name.
        case opening(String)
        case preview(String, LogSummary, CSVInfo?, [ImportFix])
        /// Workouts for given days, done or still to do.
        case incoming([IncomingWorkout])
        case empty
    }

    @State private var stage = Stage.source
    @State private var choosing = false
    @State private var confirming = false
    @State private var importFailed = false
    @State private var aiText = ""
    /// What Clear took away. Undo stands in its place while the box is empty.
    @State private var clearedText: String?
    /// The pick on the first step: AI is suggested and picked to begin with.
    @State private var choice = Start.ai
    @State private var copied = false
    /// The text came from a chatbot rather than a file.
    @State private var fromAI = false
    /// Its workouts are for given days, and some may be still to do.
    @State private var forDays = false
    @State private var dayChoices: [Int: IncomingChoice] = [:]
    @State private var incoming: IncomingResult?
    /// The unit the weights are in, when the file doesn't say and this screen asks.
    @State private var unit = "lb"
    /// The CSV as it came in, converted again when the unit is picked.
    @State private var csvText: String?
    /// How much of it the log doesn't have yet; nil into an empty log, where all of it is new.
    @State private var counts: ImportCounts?
    /// The import review: per flagged line, the text the user is approving (the proposed fix or their own edit),
    /// whether it is approved, and what is still wrong with it. Only approved lines change.
    @State private var drafts: [Int: String] = [:]
    @State private var approved: Set<Int> = []
    @State private var checks: [Int: [String]] = [:]
    /// The summary of the text as it would be imported, approved fixes included.
    @State private var fixedSummary: LogSummary?
    @FocusState private var editingLine: Int?
    /// Typing in the chatbot's box. See `keyboardAway`.
    @FocusState private var pasting: Bool
    /// The keyboard is on its way out and the page turns next.
    @State private var leaving = false
    /// Why the chosen file gave nothing to import, when it is a file Dossier can't read (an old .xls).
    @State private var emptyReason: (title: String, words: String)?
    /// The file being read, away from the screen.
    @State private var reader: Task<Void, Never>?
    @State private var way = PageWay()
    @Environment(\.horizontalSizeClass) private var hSize

    private var margin: CGFloat { hSize == .regular ? 32 : Theme.margin }
    /// A focused single-task screen: on a wide window the column stays 640 pt, centred (as in Apple's setup screens).
    private var columnWidth: CGFloat { hSize == .regular ? 640 : .infinity }

    /// The step's place in the flow, for the way its page turns.
    private var place: Int {
        switch stage {
        case .source: 0
        case .ask, .opening: 1
        case .preview, .incoming, .empty: 2
        }
    }

    var body: some View {
        // Centred in the height that is left above the buttons.
        ZStack(alignment: .leading) {
            Group {
                switch stage {
                case .source:
                    ViewThatFits(in: .vertical) {
                        source.fixedSize(horizontal: false, vertical: true)
                        ScrollView { source }
                    }
                case .ask: ask
                case let .opening(name): opening(name)
                case let .preview(_, summary, csv, fixes): preview(fixedSummary ?? summary, csv, fixes)
                case let .incoming(workouts):
                    if let incoming { IncomingPreview(workouts: workouts, choices: $dayChoices, result: incoming) }
                case .empty: empty
                }
            }
            // Each step comes in from the side as the last one leaves: faded in place, their text was drawn over
            // each other.
            .turnsPage(way.turned(to: place), way)
        }
        .frame(maxWidth: columnWidth, alignment: .leading)
        .padding(.horizontal, margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .holdsPages(way)
        .background(Theme.background)
        .safeAreaInset(edge: .bottom) { actions }
        .overlay {
            if isOpening {
                // Keep the light at the edges while the page slides in. Fade out
                // before the sheet's grabber and the phone's rounded corners.
                FileEdgeGlow()
                    .mask(LinearGradient(colors: [.clear, .white, .white, .white, .clear],
                                         startPoint: .top, endPoint: .bottom))
                    .ignoresSafeArea(.container)
                    .allowsHitTesting(false)
            }
        }
        .animation(Theme.spring, value: stage)
        .animation(Theme.spring, value: aiText.isEmpty)
        .animation(Theme.quick, value: editingLine == nil)
        .onAppear {
            guard stage == .source else { return }
            switch start {
            case .ai:
                fromAI = true
                // The card opens on this step; it isn't a step taken, so it doesn't fade in over the first page.
                var still = Transaction()
                still.disablesAnimations = true
                withTransaction(still) { stage = .ask }
            case .file: choosing = true
            case .choose, .coach: break
            }
        }
        .onChange(of: dayChoices) { _, choices in
            guard case let .incoming(workouts) = stage else { return }
            withAnimation(Theme.spring) { incoming = model.incoming(workouts, choices) }
        }
        // Opened straight into the file picker and it was closed without a file: back out to where it came from.
        .onChange(of: choosing) { _, open in
            guard !open, start == .file, reader == nil else { return }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(300))
                if stage == .source, reader == nil { onCancel() }
            }
        }
        .fileImporter(isPresented: $choosing, allowedContentTypes: Self.fileTypes, allowsMultipleSelection: false) { result in
            if case let .success(urls) = result, let url = urls.first { load(url) }
        }
        // One card for the question and for a failed import: a second cover can't open while the first is still
        // sliding away, so a failure turns the same card into "Import paused".
        // By item, so the card shown stays put while it slides away (its state is already cleared by then).
        .cardCover(item: Binding<ImportCard?>(get: { importFailed ? .failed : (confirming ? .confirm : nil) },
                                              set: { if $0 == nil { confirming = false; importFailed = false } })) { card in
            if card == .failed {
                ConfirmCard(title: "Import paused",
                            message: "Couldn’t back up or save the log. Your current workouts are unchanged.",
                            confirmTitle: "Try again",
                            cancelTitle: "Keep current log",
                            confirm: { commit() },
                            cancel: { importFailed = false })
            } else {
                ConfirmCard(title: "Add these workouts?",
                            message: "Workouts already in your log stay as they are. A backup is saved first.",
                            confirmTitle: "Import",
                            confirm: { commit() },
                            cancel: { confirming = false })
            }
        }
    }

    // MARK: Stages

    private var source: some View {
        VStack(alignment: .leading, spacing: Theme.group) {
            Text("Import your log")
                .font(.largeTitle.bold())
                .fontDesign(.rounded)
            Text("Dossier keeps everything it can read and learns your split, exercises and weights from it. Nothing is changed without your OK.")
                .font(.body.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 8)
            SetupChoices(options: [
                SetupOption(.ai, "Import with AI", symbol: "sparkles",
                            detail: "From any app, notes or spreadsheet. A chatbot converts it and asks you before changing anything."),
                SetupOption(.file, "Import a file", symbol: "doc",
                            detail: "A CSV from Strong or Hevy, an Excel file, or a Dossier backup."),
                SetupOption(.coach, "Workouts from a coach", symbol: "calendar.badge.plus",
                            detail: "Or from a website or pictures of other apps. A chatbot turns them into plans for their days."),
            ], suggested: .ai, selection: $choice)
        }
    }

    private func preview(_ s: LogSummary, _ csv: CSVInfo?, _ fixes: [ImportFix]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.group) {
                if let csv {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(csv.line)
                            .font(.headline)
                        if csv.skipped > 0 {
                            Text(csv.skipped == 1
                                 ? "1 row left out: its date couldn’t be read."
                                 : "\(csv.skipped) rows left out: their dates couldn’t be read.")
                                .font(.subheadline.weight(.semibold))
                        }
                        if csv.noReps > 0 {
                            Text(csv.noReps == 1
                                 ? "1 row left out: it has no reps, time or distance."
                                 : "\(csv.noReps) rows left out: they have no reps, time or distance.")
                                .font(.subheadline.weight(.semibold))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if let distance = csv.assumedDistance {
                            Text("Distances have no unit in the file, so they were read as \(distance).")
                                // The unit picked below changes the word at once: "miles" was drawn over "kilometers".
                                .contentTransition(.identity)
                                .font(.subheadline.weight(.semibold))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                if asksUnit(csv) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 12) {
                            Text("Are its weights in pounds or kilograms?")
                                .font(.headline)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            // The file is read again in the other unit.
                            if reader != nil { Waiting() }
                        }
                        ChoiceBar(options: [("lb", "lb"), ("kg", "kg")], selection: Binding(get: { unit }, set: { pickUnit($0) }))
                            .environment(\.choicesFade, true)
                    }
                }
                Text(s.workouts == 1 ? "1 workout" : "\(s.workouts) workouts")
                    .font(.largeTitle.bold())
                    .fontDesign(.rounded)
                    .contentTransition(.digits("\(s.workouts)"))
                VStack(alignment: .leading, spacing: 4) {
                    Text((s.exercises == 1 ? "1 exercise" : "\(s.exercises) exercises") + (s.first.map { " since \(Self.day($0))" } ?? ""))
                        .font(.body)
                        .foregroundStyle(Theme.mid)
                        .fixedSize(horizontal: false, vertical: true)
                    if let counts {
                        let known = counts.sessions - counts.newSessions
                        Text("\(counts.newSessions.formatted()) new" + (known > 0 ? ", \(known.formatted()) already in your log" : ""))
                            .contentTransition(.digits("\(counts.newSessions)"))
                            .font(.subheadline.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if !s.years.isEmpty { YearsChart(years: s.years) }

                if fixes.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(Theme.finished).accessibilityHidden(true)
                        Text((csv?.skipped ?? 0) + (csv?.noReps ?? 0) > 0 ? "Everything else was read" : "Everything was read")
                            .font(.subheadline.weight(.semibold))
                    }
                } else {
                    reviewList(fixes)
                }
            }
            .padding(.vertical, Theme.section)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    /// The import review: every line Dossier could not fully read, with the fix it proposes. Each line can be edited
    /// right here and is re-checked as it is typed. Only approved lines change; the rest are imported exactly as
    /// written (and stay out of stats until fixed). The file as written is kept as a backup when anything changes.
    private func reviewList(_ fixes: [ImportFix]) -> some View {
        let open = fixes.filter { !$0.informational }
        let ready = open.filter { $0.suggestion != nil && !approved.contains($0.line) }
        return VStack(alignment: .leading, spacing: 8) {
            Text(open.count == 1 ? "1 line needs a look" : "\(open.count) lines need a look")
                .font(.headline)
                .contentTransition(.digits("\(open.count)"))
            Text("Nothing changes unless you approve it. Lines you leave are imported exactly as written, but won’t count toward stats until you fix them.")
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            if !ready.isEmpty {
                Button(ready.count == 1 ? "Approve 1 fix" : "Approve \(ready.count) fixes", systemImage: "checkmark") {
                    withAnimation(Theme.spring) {
                        for fix in ready {
                            drafts[fix.line] = fix.suggestion
                            approved.insert(fix.line)
                        }
                    }
                    Haptics.success()
                    refreshSummary()
                }
                .buttonStyle(GlassCapsuleStyle())
                .padding(.top, 4)
                .transition(Theme.grow(.leading))
            }
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(fixes) { fix in
                    fixRow(fix)
                }
            }
            .padding(.top, 4)
        }
    }

    private func fixRow(_ fix: ImportFix) -> some View {
        let isApproved = approved.contains(fix.line)
        let draft = drafts[fix.line] ?? fix.suggestion ?? fix.original
        let remaining = checks[fix.line]
        return VStack(alignment: .leading, spacing: 8) {
            Text("Line \(fix.line): \(fix.problems.joined(separator: ", "))")
                .font(.footnote.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
            Text(fix.original)
                .font(.system(.footnote, design: .monospaced))
                .strikethrough(isApproved && draft != fix.original)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel("As written: \(fix.original)")
            if fix.informational {
                if let note = fix.note {
                    Label(note, systemImage: "info.circle")
                        .font(.footnote)
                }
            } else {
                TextField("Line \(fix.line)", text: Binding(
                    get: { drafts[fix.line] ?? fix.suggestion ?? fix.original },
                    set: { edit(fix, $0) }
                ), axis: .vertical)
                .font(.system(.footnote, design: .monospaced).weight(.semibold))
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.done)
                .focused($editingLine, equals: fix.line)
                .padding(10)
                .background(Theme.background, in: Theme.squircleSmall)
                .accessibilityLabel("Fixed line \(fix.line)")
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if let remaining {
                        Image(systemName: remaining.isEmpty ? "checkmark.circle.fill" : "exclamationmark.triangle")
                        Text(remaining.isEmpty ? "Reads fine" : remaining.joined(separator: ", "))
                    } else if let note = fix.note {
                        Image(systemName: fix.suggestion == nil ? "pencil" : "wand.and.stars")
                        Text(note)
                    }
                }
                .font(.footnote)
                .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    // Nothing to approve until the line differs from what was written.
                    if draft != fix.original {
                        Button(isApproved ? "Approved" : "Approve", systemImage: "checkmark") {
                            withAnimation(Theme.quick) {
                                if drafts[fix.line] == nil { drafts[fix.line] = draft }
                                approved.insert(fix.line)
                            }
                            Haptics.success()
                            refreshSummary()
                        }
                        .buttonStyle(ReviewChoiceStyle(selected: isApproved))
                        .transition(Theme.grow(.leading))
                    }
                    Button("Keep as written") {
                        withAnimation(Theme.quick) {
                            approved.remove(fix.line)
                            drafts[fix.line] = nil
                        }
                        recheck(fix, fix.suggestion ?? fix.original)
                        refreshSummary()
                    }
                    .buttonStyle(ReviewChoiceStyle(selected: !isApproved))
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.tile, in: Theme.squircleSmall)
        .onAppear { if checks[fix.line] == nil, !fix.informational, fix.suggestion != nil { recheck(fix, draft) } }
    }

    /// A typed edit: one line (Return finishes), approved as typed, re-checked straight away.
    private func edit(_ fix: ImportFix, _ value: String) {
        var value = value
        if value.contains(where: \.isNewline) {
            editingLine = nil
            value = value.filter { !$0.isNewline }
        }
        drafts[fix.line] = value
        withAnimation(Theme.quick) {
            if value == fix.original { approved.remove(fix.line) } else { approved.insert(fix.line) }
        }
        recheck(fix, value)
        refreshSummary()
    }

    /// What is still wrong with `line` in place, read against the log with the other approved fixes in it.
    private func recheck(_ fix: ImportFix, _ line: String) {
        guard let text = importText else { return }
        var others = approvedEdits
        others[fix.line] = nil
        let problems = reviewProblems(applyLineEdits(text, others), line: fix.line, replacement: line)
        withAnimation(Theme.quick) { checks[fix.line] = problems }
    }

    /// The lines the user approved, with their new text.
    private var approvedEdits: [Int: String] {
        var out: [Int: String] = [:]
        for n in approved { if let draft = drafts[n] { out[n] = draft } }
        return out
    }

    private func refreshSummary() {
        guard let text = importText else { return }
        let edits = approvedEdits
        let edited = applyLineEdits(text, edits)
        let summary = edits.isEmpty ? nil : summarize(edited, Date())
        let fresh = added(edited)
        withAnimation(Theme.quick) {
            fixedSummary = summary
            counts = fresh
        }
    }

    private func added(_ text: String) -> ImportCounts? {
        model.text.isEmpty ? nil : importCounts(model.text, text, Date())
    }

    private func resetReview() {
        drafts = [:]
        approved = []
        checks = [:]
        fixedSummary = nil
        editingLine = nil
    }

    private var ask: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.group) {
                Text(forDays ? "Workouts from a coach" : "Import with AI")
                    .font(.largeTitle.bold())
                    .fontDesign(.rounded)
                    .fixedSize(horizontal: false, vertical: true)
                if forDays { coachSteps } else { VStack(alignment: .leading, spacing: 10) {
                    aiStep(1, "Copy the prompt below.")
                    aiStep(2, "Paste it into ChatGPT, Claude or any chatbot, then paste or attach your log after it.")
                    aiStep(3, "It lists anything that looks wrong and what it would change. Reply \u{201C}Approve all\u{201D}, or tell it what to change.")
                    aiStep(4, "Copy the log it sends back and paste it here.")
                } }
                Button {
                    UIPasteboard.general.string = forDays ? model.coachPrompt : aiImportPrompt
                    withAnimation(Theme.quick) { copied = true }
                    Haptics.success()
                } label: {
                    Label(copied ? "Copied" : "Copy prompt", systemImage: copied ? "checkmark" : "doc.on.doc")
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.glassSquircle)
                .padding(.top, 4)
                TextEditor(text: $aiText)
                    .focused($pasting)
                    .font(.system(.footnote, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .padding(8)
                    .frame(minHeight: 160)
                    .background(Theme.tile, in: Theme.squircleSmall)
                    .accessibilityLabel("The chatbot’s log")
                if !aiText.isEmpty || clearedText != nil {
                    let empty = aiText.isEmpty
                    Button(empty ? "Undo" : "Clear", systemImage: empty ? "arrow.uturn.backward" : "xmark.circle") {
                        (aiText, clearedText) = empty ? (clearedText ?? "", nil) : ("", aiText)
                    }
                        .buttonStyle(GlassCapsuleStyle()).felt()
                        .transition(Theme.grow(.leading))
                }
            }
            .padding(.vertical, Theme.section)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private var coachSteps: some View {
        VStack(alignment: .leading, spacing: 10) {
            aiStep(1, "Copy the prompt below. It includes your exercise names, so the workouts match your log.")
            aiStep(2, "Paste it into ChatGPT, Claude or any chatbot, and attach the pictures or paste the workouts after it.")
            aiStep(3, "It may ask for missing dates. Answer, then copy the workouts it sends back.")
            aiStep(4, "Paste them here. You see what goes on each day before anything is added.")
        }
    }

    private func aiStep(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(n)")
                .font(.subheadline.bold())
                .monospacedDigit()
                .foregroundStyle(Theme.onText)
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
                .frame(width: 24, height: 24)
                .background(Theme.text, in: Circle())
            Text(text)
                .font(.body.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Years of workouts in an Excel file take seconds, and a file that is only in iCloud has to come down first.
    private func opening(_ name: String) -> some View {
        VStack(spacing: 6) {
            ProgressView().controlSize(.large).padding(.bottom, 10)
            Text("Opening your file")
                .font(.title3.weight(.semibold))
                .fontDesign(.rounded)
            Text(name)
                .font(.subheadline)
                .foregroundStyle(Theme.mid)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var empty: some View {
        NothingHere(symbol: "doc.text.magnifyingglass", title: emptyReason?.title ?? "No workouts found",
                    words: emptyReason?.words ?? (forDays ? "Paste the workouts the chatbot sent back, not its questions." : fromAI
                        ? "Paste the log the chatbot sent back after you approved its changes, not its list of suggestions."
                        : "Try Import with AI instead. It reads logs in any layout."))
    }

    // MARK: Actions

    /// What the solid button does now. One button whatever it says: only its words change.
    private var mainAction: (words: String, press: () -> Void)? {
        switch stage {
        case .source:
            return ("Continue", {
                guard reader == nil else { return }
                if choice != .file {
                    forDays = choice == .coach
                    copied = false
                    fromAI = true
                    withAnimation(Theme.spring) { stage = .ask }
                } else {
                    choosing = true
                }
            })
        case .ask:
            return asksForPaste ? nil : ("Review", {
                keyboardAway {
                    fromAI = true
                    unit = model.prefs.units
                    // Workouts still to do are never logged, whichever prompt they came from.
                    if forDays || holdsPlans(aiText) { return showIncoming() }
                    show(Self.read(normalizeImportedText(aiText), into))
                }
            })
        case .preview:
            if editingLine != nil { return ("Done", { editingLine = nil }) }
            return ("Import", {
                guard reader == nil else { return }
                if model.text.isEmpty { commit() } else { confirming = true }
            })
        case .incoming:
            let n = incoming?.effects.values.filter(\.adds).count ?? 0
            return n == 0 ? nil : (n == 1 ? "Add 1 workout" : "Add \(n) workouts", { commit() })
        case .opening, .empty:
            return nil
        }
    }

    /// Nothing to read yet: the button fills the box with the chatbot's answer.
    private var asksForPaste: Bool {
        if case .ask = stage { return aiText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return false
    }

    private var backTarget: Stage? {
        switch stage {
        case .source: return nil
        case .ask, .opening: return start == .choose ? .source : nil
        case .preview, .incoming, .empty: return backStep
        }
    }

    // No glass container: in one, the buttons blurred and faded in whatever their transition said.
    private var actions: some View {
        VStack(spacing: Theme.group) {
            ZStack {
                if let main = mainAction {
                    Button(action: main.press) { Text(main.words).rolls(main.words, alignment: .center) }
                        .buttonStyle(.primary)
                        .transition(Theme.grow())
                } else if asksForPaste {
                    PasteButton(payloadType: String.self) { strings in
                        let text = strings.joined(separator: "\n")
                        Task { @MainActor in aiText = text }
                    }
                    .buttonBorderShape(.roundedRectangle(radius: Theme.radiusButton))
                    // Follows the appearance: white in Dark Mode, black in Light (white on white was invisible).
                    .tint(Theme.text)
                    .labelStyle(.titleAndIcon)
                    .controlSize(.large)
                    .frame(maxWidth: .infinity, minHeight: Theme.actionHeight)
                    .transition(Theme.grow())
                }
            }
            if editingLine == nil {
                // One Back through every step. In the preview it goes to the AI step when that's where it came from,
                // with the text still there to fix.
                back(isOpening ? "Cancel" : "Back", to: backTarget)
                    .transition(Theme.grow(.bottom))
            }
        }
        .animation(Theme.snappy, value: asksForPaste)
        .frame(maxWidth: columnWidth)
        .padding(.horizontal, margin)
        .padding(.top, 12)
        .padding(.bottom, 8)
        // Solid behind the buttons, so a long review list never shows through or under them.
        .frame(maxWidth: .infinity)
        .background(Theme.background.ignoresSafeArea(edges: .bottom))
        .fadesListAbove()
    }

    private var isOpening: Bool {
        if case .opening = stage { return true }
        return false
    }

    /// Where Back goes from the preview: the AI step, or the first step (out of the flow when it skipped that).
    private var backStep: Stage? {
        if fromAI { return .ask }
        return start == .choose ? .source : nil
    }

    /// The keyboard slides away first, then the page turns. Taken off the screen along with its box it was gone from one
    /// frame to the next, and leaving during the turn it made the old page jump.
    private func keyboardAway(then turn: @escaping () -> Void) {
        guard !leaving else { return }
        guard pasting else { return turn() }
        leaving = true
        pasting = false
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(250))
            leaving = false
            turn()
        }
    }

    /// A small glass capsule: one step back, or out of the flow when `step` is nil.
    private func back(_ title: String, to step: Stage?) -> some View {
        Button(title) {
            keyboardAway {
                reader?.cancel()
                reader = nil
                if let step { withAnimation(Theme.spring) { stage = step } } else { onCancel() }
            }
        }
        .buttonStyle(GlassCapsuleStyle())
    }

    /// What a text or a file turned out to hold.
    private enum Found: Sendable {
        case log(String, LogSummary, CSVInfo?, [ImportFix], ImportCounts?, csv: String?)
        case unreadable(String, String)
    }

    /// What reading needs to know of the log that is there.
    private struct Into: Sendable {
        let log: String
        let logUnit: String
        let unit: String
    }

    private var into: Into { Into(log: model.text, logUnit: model.prefs.logUnit, unit: unit) }

    /// A CSV (its first line is a header with an exercise column) is converted to a log first; anything else is
    /// taken as a Dossier log.
    private nonisolated static func read(_ text: String, _ into: Into) -> Found {
        func counts(_ log: String) -> ImportCounts? { into.log.isEmpty ? nil : importCounts(into.log, log, Date()) }
        if let csv = convertCSV(text, units: into.unit, storeIn: into.log.isEmpty ? nil : into.logUnit) {
            let distance = csv.assumedDistanceUnit.map { ["mi": "miles", "km": "kilometers"][$0] ?? "meters" }
            return .log(csv.log, summarize(csv.log, Date()),
                        CSVInfo(source: csv.source, skipped: csv.skippedRows, noReps: csv.noRepsRows,
                                assumedDistance: distance, units: csv.units, unitKnown: csv.unitKnown),
                        importReview(csv.log), counts(csv.log), csv: text)
        }
        return .log(text, summarize(text, Date()), nil, importReview(text), counts(text), csv: nil)
    }

    private func showIncoming() {
        let workouts = readIncoming(aiText, model.now)
        dayChoices = [:]
        incoming = model.incoming(workouts, [:])
        emptyReason = nil
        withAnimation(Theme.spring) { stage = workouts.isEmpty ? .empty : .incoming(workouts) }
    }

    private func show(_ found: Found) {
        resetReview()
        emptyReason = nil
        switch found {
        case let .log(log, summary, csv, fixes, fresh, text):
            csvText = text
            counts = fresh
            withAnimation(Theme.spring) { stage = summary.workouts == 0 ? .empty : .preview(log, summary, csv, fixes) }
        case let .unreadable(title, words):
            withAnimation(Theme.spring) {
                emptyReason = (title, words)
                stage = .empty
            }
        }
    }

    /// Reads away from the screen, which stood still meanwhile. With a `name`, a page says so once it takes a moment.
    private func read(named name: String?, _ find: @escaping @Sendable () -> Found) {
        reader?.cancel()
        let task = Task { @MainActor in
            let found = await Task.detached(priority: .userInitiated) { find() }.value
            // Not gone again as soon as it is there.
            if isOpening { try? await Task.sleep(for: .milliseconds(500)) }
            guard !Task.isCancelled else { return }
            reader = nil
            show(found)
        }
        reader = task
        guard let name else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(500))
            if reader == task { withAnimation(Theme.spring) { stage = .opening(name) } }
        }
    }

    /// Whether to ask here which unit the weights are in: the file doesn't say, and either there is no log yet to take
    /// it from or the weights have to be converted to the log's own. Setup asks on its next page about a new log.
    private func asksUnit(_ csv: CSVInfo?) -> Bool {
        if model.text.isEmpty { return start == .choose && csv?.unitKnown != true }
        return csv?.unitKnown == false
    }

    private func pickUnit(_ picked: String) {
        guard picked != unit else { return }
        unit = picked
        if let csvText { read(named: nil) { [into] in Self.read(csvText, into) } }
    }

    /// Imports the text with the approved fixes in it. When any line changed, the text as it came in is kept too.
    private func commit() {
        if case let .incoming(workouts) = stage {
            do { try model.addIncoming(workouts, dayChoices) } catch {
                importFailed = true
                return
            }
            importFailed = false
            return onImported(false)
        }
        guard let original = importText else { return }
        let edits = approvedEdits
        let text = applyLineEdits(original, edits)
        var unitUnknown = false
        do {
            let empty = model.text.isEmpty
            // A file into an empty log is kept exactly as it is; a chatbot's answer is put in date order.
            try model.importLog(text, merge: fromAI || !empty, original: edits.isEmpty ? nil : original)
            if empty, case let .preview(_, _, csv, _) = stage {
                if start == .choose {
                    // Asked on the preview when the file didn't say.
                    model.useImportedUnit(csv?.units ?? unit)
                } else {
                    if let csv { model.useImportedUnit(csv.units) }
                    unitUnknown = csv?.unitKnown != true
                }
            }
        } catch {
            importFailed = true
            confirming = false
            return
        }
        confirming = false
        importFailed = false
        onImported(unitUnknown)
    }

    /// The text being reviewed, as it came in (a CSV or Excel table already turned into a log).
    private var importText: String? {
        if case let .preview(text, _, _, _) = stage { return text }
        return nil
    }

    private func load(_ url: URL) {
        fromAI = false
        unit = model.prefs.units
        read(named: url.lastPathComponent) { [into] in Self.read(url, into) }
    }

    private nonisolated static func read(_ url: URL, _ into: Into) -> Found {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        // Coordinated: a file that is only in iCloud, Drive or Dropbox is downloaded first.
        var file: Data?
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: nil) { file = try? Data(contentsOf: $0) }
        guard let data = file else {
            return .unreadable("This file couldn\u{2019}t be opened", "If it is in iCloud or another app, check your connection, then choose it again.")
        }
        // Excel: an .xlsx is a zip. A table with an exercise column reads like a CSV, anything else as a log.
        if looksLikeZip(data) {
            switch readXlsx(data) {
            case let .csv(text)?, let .log(text)?: return read(text, into)
            case nil: return .unreadable("This file can\u{2019}t be read", "Open it in Excel or Numbers, save it as .xlsx or CSV, then import that. Or try Import with AI.")
            }
        }
        // The old Excel format (.xls).
        if data.starts(with: [0xD0, 0xCF, 0x11, 0xE0]) {
            return .unreadable("This is an older Excel file (.xls)", "In Excel, save it as .xlsx or CSV, then import that.")
        }
        return read(cleanImportedText(data) ?? "", into)
    }

    // MARK: Helpers

    private static let fileTypes: [UTType] = [.plainText, .text, .commaSeparatedText, .spreadsheet]
        + ["md", "xlsx", "xls"].compactMap { UTType(filenameExtension: $0) }

    /// "Mar 3, 2025".
    private static func day(_ date: Date) -> String {
        // Wraps between two dates, never inside one.
        date.formatted(.dateTime.month(.wide).day().year()).replacingOccurrences(of: " ", with: "\u{A0}")
    }
}

/// The workouts of a log by month, a row for each year: enough to know the log again, and a wrong date stands out.
struct YearsChart: View {
    let years: [WorkoutYear]
    @ScaledMetric(relativeTo: .subheadline) private var labelWidth: CGFloat = 40
    @ScaledMetric(relativeTo: .subheadline) private var totalWidth: CGFloat = 34
    private static let letters = ["J", "F", "M", "A", "M", "J", "J", "A", "S", "O", "N", "D"]

    var body: some View {
        let most = CGFloat(max(1, years.flatMap(\.months).max() ?? 1))
        // Many years stay on one screen.
        let height: CGFloat = years.count > 6 ? 26 : years.count > 4 ? 36 : 44
        VStack(spacing: 14) {
            ForEach(years) { year in
                row {
                    Text(verbatim: "\(year.year)").font(.subheadline.bold()).fontDesign(.rounded)
                } bars: { month in
                    let count = year.months[month]
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(count == 0 ? Theme.text.opacity(0.22) : Theme.text)
                        .frame(height: count == 0 ? 3 : max(6, height * CGFloat(count) / most))
                } total: {
                    Text("\(year.total)").font(.subheadline.monospacedDigit()).foregroundStyle(Theme.mid)
                }
                .frame(height: height, alignment: .bottom)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: "\(year.year), \(year.total == 1 ? "1 workout" : "\(year.total) workouts")"))
            }
            row { Color.clear.frame(height: 1) } bars: { month in
                Text(Self.letters[month]).font(.caption2.weight(.semibold)).foregroundStyle(Theme.mid)
            } total: { Color.clear.frame(height: 1) }
            .padding(.top, -8)
            .accessibilityHidden(true)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .padding(18)
        .frame(maxWidth: .infinity)
        .background(Theme.tile, in: Theme.squircle)
    }

    private func row(@ViewBuilder label: () -> some View, @ViewBuilder bars: @escaping (Int) -> some View,
                     @ViewBuilder total: () -> some View) -> some View {
        HStack(alignment: .bottom, spacing: 12) {
            label().frame(width: labelWidth, alignment: .leading)
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(0..<12, id: \.self) { month in bars(month).frame(maxWidth: .infinity) }
            }
            total().frame(width: totalWidth, alignment: .trailing)
        }
    }
}

/// Approve / Keep as written in the import review: solid when chosen, a quiet capsule when not.
private struct ReviewChoiceStyle: ButtonStyle {
    var selected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .labelStyle(.titleAndIcon)
            .padding(.horizontal, 14)
            .frame(minHeight: Theme.tap)
            .picked(selected, in: Capsule(), off: Theme.background)
            .contentShape(Capsule())
            .modifier(GlassPress(isPressed: configuration.isPressed))
    }
}

/// The import's one card: the question, or the same card turned into "Import paused".
private enum ImportCard: String, Identifiable {
    case confirm, failed
    var id: String { rawValue }
}
