import DossierCore
import DossierStore
import SwiftUI

/// The few settings there are, each with a line saying what it does, and the log itself: import, export, read.
/// Built from the app's own cards and controls (Controls.swift) rather than a stock Form.
struct SettingsScreen: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var hSize
    @State private var importing = false
    @State private var exportURL: URL?
    @State private var addingDay = false
    @State private var newDay = ""
    @State private var tutorial = false
    /// Units tapped in the picker, waiting for the confirm (switching only relabels the numbers).
    @State private var pendingUnits: String?
    @ObservedObject private var cloud = CloudSync.shared
    /// The spoken cue. `@AppStorage` so it survives apart from the log file. Default on, default phrase.
    @AppStorage(RestSpeech.enabledKey) private var speakWhenRestEnds = true
    @AppStorage(RestSpeech.phraseKey) private var restPhrase = RestSpeech.defaultPhrase
    @FocusState private var phraseFocused: Bool

    private var margin: CGFloat { hSize == .regular ? 32 : Theme.margin }
    private var columnWidth: CGFloat { hSize == .regular ? 640 : .infinity }

    /// The rest lengths offered, in seconds.
    private static let restChoices = [60, 90, 120, 150, 180, 240, 300]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.section) {
                    tutorialRow
                    progressionCard
                    unitsCard
                    appearanceCard
                    sportCard
                    splitCard
                    scheduleCard
                    restCard
                    warmupCard
                    feedbackCard
                    logCard
                    backupCard
                }
                .frame(maxWidth: columnWidth)
                .padding(.horizontal, margin)
                .padding(.vertical, Theme.group)
                .frame(maxWidth: .infinity)
            }
            .background(Theme.background)
            .tint(Theme.text)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
            }
            .sheet(isPresented: $importing) {
                ImportFlow(onCancel: { importing = false }, onImported: { importing = false })
                    .environmentObject(model)
            }
            .fullScreenCover(isPresented: $tutorial) {
                TutorialView(onDone: { tutorial = false })
            }
            .confirmationDialog(pendingUnits.map { "Switch to \($0)?" } ?? "",
                                isPresented: Binding(get: { pendingUnits != nil }, set: { if !$0 { pendingUnits = nil } }),
                                titleVisibility: .visible) {
                Button("Switch label to \(pendingUnits ?? "")") {
                    if let units = pendingUnits { model.setUnits(units) }
                    pendingUnits = nil
                }
                Button("Cancel", role: .cancel) { pendingUnits = nil }
            } message: {
                Text("Your logged numbers stay as they are; only the label changes, so 225 \(model.prefs.units) shows as 225 \(pendingUnits ?? ""). Use this if the numbers were \(pendingUnits ?? "") all along.")
            }
            .onAppear(perform: prepareExport)
            .onChange(of: model.text) { _, _ in prepareExport() }
            .alert("New day", isPresented: $addingDay) {
                TextField("Name", text: $newDay)
                Button("Add") {
                    let day = newDay.trimmingCharacters(in: .whitespaces)
                    if !day.isEmpty {
                        withAnimation(Theme.spring) { model.setCustomSplit(model.prefs.customSplit + [day]) }
                    }
                    newDay = ""
                }
                Button("Cancel", role: .cancel) { newDay = "" }
            }
        }
        .presentationSizing(.form)
    }
}

// MARK: - Cards

extension SettingsScreen {
    /// The readable Markdown export, written to a temporary file for the share sheet.
    fileprivate func prepareExport() {
        let text = readableExport(model.doc, model.settings, model.now, units: model.prefs.units)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Dossier log.md")
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            exportURL = url
        } catch {
            exportURL = nil
        }
    }

    fileprivate var tutorialRow: some View {
        Button { tutorial = true } label: {
            SettingsRowLabel(title: "How Dossier works", systemImage: "play.circle",
                             detail: "Walk through one workout, start to finish.")
                .padding(16)
                .background(Theme.tile, in: Theme.squircle)
        }
        .buttonStyle(FluidButtonStyle())
    }

    @ViewBuilder
    fileprivate var progressionCard: some View {
        let rule = globalRule(model.settings, units: model.prefs.units)
        let units = model.prefs.units
        SettingsCard(title: "Progression",
                     explain: "When you hit \(jsNumber(rule.target)) reps on a set, Dossier adds \(jsNumber(rule.increment)) \(units) to that set next time. Below that, it keeps the weight and asks for another rep. This is the default for every exercise.") {
            StepperRow(title: "Reps to move up", value: jsNumber(rule.target),
                       canDecrease: rule.target > 1, canIncrease: rule.target < 30,
                       decrease: { setRule(.target, rule.target - 1) },
                       increase: { setRule(.target, rule.target + 1) })
            Divider()
            // The same step as the workout's − and +: 5 lb or 2.5 kg.
            StepperRow(title: "Weight to add", value: "\(jsNumber(rule.increment)) \(units)",
                       canDecrease: rule.increment > model.step, canIncrease: rule.increment < 50,
                       decrease: { setRule(.increment, max(model.step, rule.increment - model.step)) },
                       increase: { setRule(.increment, min(50, rule.increment + model.step)) })
        }
    }

    private func setRule(_ field: RuleField, _ value: Double) {
        withAnimation(Theme.quick) {
            model.updateSettings(setGlobal(model.settings, field, value, units: model.prefs.units))
        }
    }

    fileprivate var unitsCard: some View {
        SettingsCard(title: "Units",
                     explain: "The label on every weight, and the size of the − / + step (5 lb or 2.5 kg). Numbers you already logged stay as they are.") {
            ChoiceBar(options: [("lb", "lb"), ("kg", "kg")],
                      selection: Binding(get: { model.prefs.units }, set: { if $0 != model.prefs.units { pendingUnits = $0 } }))
        }
    }

    fileprivate var appearanceCard: some View {
        SettingsCard(title: "Appearance",
                     explain: "Dark is how Dossier is meant to look. System follows your phone.") {
            ChoiceBar(options: [("Dark", "dark"), ("Light", "light"), ("System", "system")],
                      selection: Binding(get: { model.prefs.appearance }, set: { model.setAppearance($0) }))
        }
    }

    @ViewBuilder
    fileprivate var sportCard: some View {
        let days = Set(model.prefs.sportDays)
        SettingsCard(title: "Other training",
                     explain: "For a sport you train alongside lifting, like BJJ or running. On the days you pick, Dossier starts the workout easier so the two don't wear each other down. Maintain keeps last time's weights without adding any. Light drops them. Your next normal day isn't held back either way, and you can still change it on Home.") {
            TextField("Sport", text: Binding(
                get: { model.prefs.sportName },
                set: { model.setSportName($0) }
            ), prompt: Text("Sport, e.g. BJJ, soccer, running"))
            .font(.body.weight(.semibold))
            .textInputAutocapitalization(.words)
            .frame(minHeight: Theme.tap)

            Text("Days").font(.subheadline.weight(.semibold))
            // Seven glass circles in a row: one container, so they render as one layer.
            GlassEffectContainer(spacing: 6) {
                HStack(spacing: 6) {
                    // In the locale's week order (Monday first where that is the custom).
                    ForEach(0..<7, id: \.self) { i in
                        let weekday = (i + Calendar.current.firstWeekday - 1) % 7 + 1
                        let on = days.contains(weekday)
                        Button {
                            var next = days
                            if on { next.remove(weekday) } else { next.insert(weekday) }
                            withAnimation(Theme.spring) { model.setSportDays(Array(next)) }
                        } label: {
                            Text(Calendar.current.veryShortStandaloneWeekdaySymbols[weekday - 1])
                        }
                        .buttonStyle(DayToggleStyle(selected: on))
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel(Calendar.current.weekdaySymbols[weekday - 1])
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }

            Text("On those days").font(.subheadline.weight(.semibold))
            ChoiceBar(options: [("Maintain", Effort.maintain), ("Light", Effort.light)],
                      selection: Binding(get: { model.prefs.sportEffort }, set: { model.setSportEffort($0) }))
        }
    }

    /// Rotation (a rest day after every N workout days) or Weekly (a day type or Rest for each weekday).
    @ViewBuilder
    fileprivate var scheduleCard: some View {
        let schedule = model.schedule
        SettingsCard(title: "Schedule",
                     explain: (schedule.guessed ? "Set from your history; change anytime. " : "")
                        + "Rotation rests after a number of workout days in a row. Weekly gives each weekday its own day or Rest. A day you plan yourself always wins.") {
            ChoiceBar(options: [("Rotation", Schedule.Mode.rotation), ("Weekly", Schedule.Mode.weekly)],
                      selection: Binding(
                        get: { schedule.mode },
                        set: { mode in
                            var next = schedule
                            next.mode = mode
                            // First time on Weekly: start from what each weekday usually was lately.
                            if mode == .weekly, next.weekly.allSatisfy({ isRestDay($0) }) {
                                next.weekly = weeklyGuess(model.doc, model.now)
                            }
                            withAnimation(Theme.spring) { model.setSchedule(next) }
                        }))
            if schedule.mode == .rotation {
                Stepper(value: Binding(
                    get: { schedule.restEvery },
                    set: { n in
                        var next = schedule
                        next.restEvery = n
                        model.setSchedule(next)
                    }), in: 1...7) {
                    Text("Rest after every \(schedule.restEvery) workout \(schedule.restEvery == 1 ? "day" : "days")")
                        .font(.body.weight(.semibold))
                }
            } else {
                let weekdays = Calendar.current.weekdaySymbols
                ForEach(0..<7, id: \.self) { i in
                    HStack {
                        Text(weekdays[i]).font(.body.weight(.semibold))
                        Spacer(minLength: 8)
                        Menu {
                            ForEach(scheduleDayOptions(including: schedule.weekly[i]), id: \.self) { name in
                                Button(name) {
                                    var next = schedule
                                    next.weekly[i] = name
                                    model.setSchedule(next)
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Text(schedule.weekly[i])
                                Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.bold))
                            }
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Theme.text)
                            .frame(minHeight: Theme.tap)
                            .contentShape(Rectangle())
                        }
                    }
                }
            }
        }
    }

    /// The day types a weekday can be set to: the ones in use, Push, Pull and Legs, then Rest.
    private func scheduleDayOptions(including current: String) -> [String] {
        var names: [String] = []
        for name in model.choices.map(\.name) + ["Push", "Pull", "Legs", current] where !isRestDay(name) {
            if !names.contains(where: { normalizeDay($0).key == normalizeDay(name).key }) { names.append(name) }
        }
        return names + [restDayName]
    }

    @ViewBuilder
    fileprivate var splitCard: some View {
        SettingsCard(title: "Split",
                     explain: "How Dossier picks which day comes next. Learn from my log works your rotation out from what you've done, and is the right pick for most people. Choose a preset, or Custom to list your own days in order.") {
            VStack(spacing: 0) {
                ForEach(SplitPreset.allCases, id: \.self) { preset in
                    let on = model.prefs.split == preset
                    Button {
                        withAnimation(Theme.spring) { model.setSplit(preset) }
                    } label: {
                        HStack {
                            Text(preset.title).font(.body.weight(.semibold))
                            Spacer()
                            if on { Image(systemName: "checkmark").font(.body.weight(.bold)) }
                        }
                        .foregroundStyle(Theme.text)
                        .frame(minHeight: Theme.tap)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .sensoryFeedback(.selection, trigger: model.prefs.split)

            if model.prefs.split == .custom {
                Divider()
                customDays
            }
        }
    }

    @ViewBuilder
    private var customDays: some View {
        let days = model.prefs.customSplit
        ForEach(Array(days.enumerated()), id: \.offset) { i, day in
            HStack(spacing: 8) {
                Text("\(i + 1)").font(.body.weight(.bold)).fontDesign(.rounded).monospacedDigit().frame(width: 24)
                Text(day).font(.body.weight(.semibold)).frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    var next = days
                    next.swapAt(i, i - 1)
                    withAnimation(Theme.spring) { model.setCustomSplit(next) }
                } label: { Image(systemName: "arrow.up") }
                .buttonStyle(GlassCircleStyle(size: 36))
                .disabled(i == 0)
                .accessibilityLabel("Move \(day) up")
                Button {
                    var next = days
                    next.remove(at: i)
                    withAnimation(Theme.spring) { model.setCustomSplit(next) }
                } label: { Image(systemName: "trash") }
                .buttonStyle(GlassCircleStyle(size: 36))
                .accessibilityLabel("Remove \(day)")
            }
        }
        Button {
            addingDay = true
        } label: {
            Label("Add day", systemImage: "plus")
        }
        .buttonStyle(GlassCapsuleStyle())
    }

    @ViewBuilder
    fileprivate var restCard: some View {
        let seconds = model.prefs.restSeconds
        let choices = Self.restChoices
        let index = choices.firstIndex(of: seconds) ?? choices.firstIndex(where: { $0 >= seconds }) ?? choices.count - 1
        SettingsCard(title: "Rest timer",
                     explain: "Counts down after you tap Log set. The Lock Screen and Dynamic Island show the same countdown. When it ends, Dossier says the phrase and the phone buzzes. Off, nothing times you.") {
            Toggle("Rest timer", isOn: Binding(
                get: { model.prefs.restTimer },
                set: { on in
                    if on { RestNotifications.requestPermission() }
                    withAnimation(Theme.spring) { model.setRestTimer(on) }
                }
            ))
            .toggleStyle(.dossier)
            if model.prefs.restTimer {
                Toggle("Notify when rest ends", isOn: Binding(
                    get: { model.prefs.restNotify },
                    set: { on in
                        if on { RestNotifications.requestPermission() }
                        model.setRestNotify(on)
                    }
                ))
                .toggleStyle(.dossier)
                Toggle("Speak when rest ends", isOn: Binding(
                    get: { speakWhenRestEnds },
                    set: { on in
                        speakWhenRestEnds = on
                        if on, model.restEnds != nil {
                            RestSpeaker.shared.beginRest()
                        } else if !on {
                            RestSpeaker.shared.cancel()
                        }
                    }
                ))
                .toggleStyle(.dossier)
                if speakWhenRestEnds {
                    TextField(RestSpeech.defaultPhrase, text: $restPhrase)
                        .font(.body.weight(.semibold))
                        .textInputAutocapitalization(.sentences)
                        .submitLabel(.done)
                        .focused($phraseFocused)
                        .onSubmit(commitPhrase)
                        .onChange(of: phraseFocused) { _, focused in
                            if !focused { commitPhrase() }
                        }
                        .frame(minHeight: Theme.tap)
                    Button("Test") {
                        commitPhrase()
                        RestSpeaker.shared.test()
                    }
                    .buttonStyle(GlassCapsuleStyle())
                    .accessibilityHint("Speaks the phrase")
                }
                Divider()
                StepperRow(title: "Rest between sets", value: RestFormat.clock(seconds),
                           canDecrease: index > 0, canIncrease: index < choices.count - 1,
                           decrease: { model.setRestSeconds(choices[max(0, index - 1)]) },
                           increase: { model.setRestSeconds(choices[min(choices.count - 1, index + 1)]) })
            }
        }
    }

    /// An empty phrase is put back to the default, so the cue always has something to say.
    private func commitPhrase() {
        let trimmed = restPhrase.trimmingCharacters(in: .whitespacesAndNewlines)
        restPhrase = trimmed.isEmpty ? RestSpeech.defaultPhrase : trimmed
    }

    fileprivate var warmupCard: some View {
        SettingsCard(title: "Warm-ups",
                     explain: "A warm-up is saved but does not count, and it does not start the rest timer. Hide it once it is done, or leave it on the exercise.") {
            Toggle("Hide warm-ups after completing", isOn: Binding(
                get: { model.prefs.hideWarmups },
                set: { model.setHideWarmups($0) }
            ))
            .toggleStyle(.dossier)
        }
    }

    fileprivate var feedbackCard: some View {
        SettingsCard(title: "Feedback",
                     explain: "Shake the phone to capture this screen and write a note. A report stays on this phone unless you tap Submit.") {
            Toggle("Shake to report", isOn: Binding(
                get: { model.prefs.shakeToReport },
                set: { model.setShakeToReport($0) }
            ))
            .toggleStyle(.dossier)
            Divider()
            NavigationLink {
                FeedbackList()
                    .environmentObject(model)
            } label: {
                SettingsRowLabel(title: "Feedback reports", systemImage: "bubble.left",
                                 detail: "Copies of reports you sent. Open one to read it, share it, or delete it.")
            }
            .buttonStyle(.plain)
        }
    }

    /// Four ways in and out of the log. Copy log and Copy for AI are gone: the share sheet behind each Export already
    /// has Copy.
    fileprivate var logCard: some View {
        SettingsCard(title: "Your log",
                     explain: "Everything you log is kept as plain text on this phone. Nothing is uploaded.") {
            Button { importing = true } label: {
                SettingsRowLabel(title: "Import", systemImage: "square.and.arrow.down",
                                 detail: "A Dossier log, a Strong or Hevy CSV, or a log an AI converted. Paste and file replace this log after asking. Ask an AI adds only new dates.")
            }
            .buttonStyle(.plain)
            Divider()
            ShareLink(item: model.text, preview: SharePreview("Dossier log")) {
                SettingsRowLabel(title: "Export", systemImage: "square.and.arrow.up",
                                 detail: "Your whole log as text, to keep or move to another phone.")
            }
            .buttonStyle(.plain)
            if let exportURL {
                Divider()
                ShareLink(item: exportURL) {
                    SettingsRowLabel(title: "Export for AI", systemImage: "sparkles",
                                     detail: "A readable summary of your training to give an AI or a coach.")
                }
                .buttonStyle(.plain)
            }
            Divider()
            NavigationLink {
                LogText(text: model.text)
            } label: {
                SettingsRowLabel(title: "View log", systemImage: "text.alignleft",
                                 detail: "The plain text behind every tap.")
            }
            .buttonStyle(.plain)
        }
    }

    fileprivate var backupCard: some View {
        SettingsCard(title: "Backups",
                     explain: "Dossier saves a copy of your log at the start of each day you train, and before every import or restore. If something goes wrong, roll back to one. Your log and its backups also show in the Files app, under On My iPhone.") {
            // Only when it is on: the iCloud capability needs a paid developer account, so a Personal Team
            // build never has it, and an "Off" row would only raise the question.
            if cloud.status == .on {
                HStack {
                    Label("iCloud Drive", systemImage: "icloud").font(.body.weight(.semibold))
                    Spacer()
                    Text("On").font(.body.weight(.semibold))
                }
                .frame(minHeight: Theme.tap)
                Divider()
            }
            NavigationLink {
                SnapshotList()
            } label: {
                SettingsRowLabel(title: "Earlier versions", systemImage: "clock.arrow.circlepath",
                                 detail: "Put back the log as it was on an earlier day.")
            }
            .buttonStyle(.plain)
        }
    }
}

/// A round weekday toggle: interactive glass when off, tinted solid in the text colour with a black letter when on.
private struct DayToggleStyle: ButtonStyle {
    let selected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.bold())
            .fontDesign(.rounded)
            .foregroundStyle(selected ? Theme.onText : Theme.text)
            // 44 pt tall to tap; as wide as seven fit across the row (up to 44), the glass a circle inside.
            .frame(minWidth: 32, maxWidth: Theme.tap, minHeight: Theme.tap)
            .contentShape(Rectangle())
            .glassEffect(.choice(selected: selected), in: Circle())
    }
}

private struct LogText: View {
    let text: String

    var body: some View {
        ScrollView {
            Text(text.isEmpty ? "Nothing logged yet." : text)
                .font(.system(.footnote, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
        }
        .defaultScrollAnchor(.bottom)
        .navigationTitle("Log")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Every snapshot of the log, newest first; tapping one offers to put it back.
private struct SnapshotList: View {
    @EnvironmentObject private var model: AppModel
    @State private var picked: Snapshot?
    @State private var restored = false

    var body: some View {
        let snapshots = model.snapshots
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if snapshots.isEmpty {
                    Text("The first copy is saved the first time the log changes on a new day.")
                        .font(.body)
                }
                ForEach(Array(snapshots.enumerated()), id: \.element.url) { i, snapshot in
                    if i > 0 { Divider() }
                    Button {
                        picked = snapshot
                    } label: {
                        HStack {
                            Text(title(snapshot)).font(.body.weight(.semibold))
                            Spacer()
                            Text(detail(snapshot)).font(.body)
                        }
                        .foregroundStyle(Theme.text)
                        .frame(minHeight: Theme.tap)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.tile, in: Theme.squircle)
            .padding(Theme.margin)
        }
        .background(Theme.background)
        .navigationTitle("Earlier versions")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            "Put this version back?",
            isPresented: Binding(get: { picked != nil }, set: { if !$0 { picked = nil } }),
            titleVisibility: .visible
        ) {
            Button("Restore", role: .destructive) {
                if let picked { model.restore(picked) }
                picked = nil
                restored = true
            }
            Button("Cancel", role: .cancel) { picked = nil }
        } message: {
            Text("Your current log is saved as a version first, so you can undo this.")
        }
        .sensoryFeedback(.success, trigger: restored)
    }

    private func title(_ s: Snapshot) -> String {
        s.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().year())
    }

    private func detail(_ s: Snapshot) -> String {
        switch s.kind {
        case .daily: return "Start of day"
        case .before:
            switch s.reason {
            case "import": return "Before import"
            case "restore": return "Before restore"
            case "icloud": return "Before iCloud copy"
            case "icloud conflict": return "iCloud conflict"
            default: return "Before change"
            }
        }
    }
}
