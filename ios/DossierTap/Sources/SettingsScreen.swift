import DossierCore
import DossierStore
import SwiftUI

/// The few settings there are, each with a line saying what it does, and the log itself: import, export, read.
/// Built from the app's own cards and controls (Controls.swift) rather than a stock Form.
struct SettingsScreen: View {
    var isTab = false
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var hSize
    @State private var importing = false
    @State private var search = ""
    @State private var previewLayout = RecapLayout.overview
    @AppStorage(RecapLayout.key) private var recapLayout = RecapLayout.overview
    @State private var exportURL: URL?
    @State private var addingDay = false
    @State private var newDay = ""
    @State private var tutorial = false
    /// Units tapped in the picker, waiting for the confirm (switching only relabels the numbers).
    @ObservedObject private var cloud = CloudSync.shared
    /// The spoken cue. `@AppStorage` so it survives apart from the log file. Default on, default phrase.
    @AppStorage(RestSpeech.enabledKey) private var speakWhenRestEnds = true
    @AppStorage(RestSpeech.phraseKey) private var restPhrase = RestSpeech.defaultPhrase
    @FocusState private var phraseFocused: Bool

    private var margin: CGFloat { hSize == .regular ? 32 : Theme.margin }
    private var columnWidth: CGFloat { hSize == .regular ? 640 : .infinity }

    /// The rest lengths offered, in seconds.
    private static let restChoices = [60, 90, 120, 150, 180, 240, 300]

    // Preparing a share file should not run every time a set changes on another tab.
    private struct ExportKey: Equatable {
        let log: String
        let unit: String
        let stored: String
    }

    private var logExportCard: some View {
        logCard
            .task(id: ExportKey(log: model.text, unit: model.prefs.units, stored: model.prefs.logUnit)) {
                guard !model.sessionActive else { return }
                await prepareExport()
            }
    }

    private var recapCard: some View {
        VStack(spacing: 16) {
            Text(previewLayout.rawValue).font(.title2.bold())
            TabView(selection: $previewLayout) {
                ForEach(RecapLayout.allCases, id: \.self) { layout in
                    recapPreview(layout)
                        .padding(12)
                        .background(Theme.background, in: Theme.squircle)
                        .overlay(Theme.squircle.strokeBorder(Theme.text, lineWidth: 1.5))
                        .padding(6).tag(layout)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))
            .frame(height: 530)
            .reservesHorizontalDrag()
            Button(recapLayout == previewLayout ? "Selected" : "Use \(previewLayout.rawValue)", systemImage: "checkmark") {
                recapLayout = previewLayout
            }
            .buttonStyle(.primary)
            .disabled(recapLayout == previewLayout)
        }
        .onAppear { previewLayout = recapLayout }
    }

    /// Show each layout's distinguishing content above the fold, even on a long or cardio-only day.
    private func recapPreview(_ layout: RecapLayout) -> some View {
        let live = model.workoutFinished
        let lifts = live ? model.orderedToday : []
        let cardio = live ? model.currentEntry.map { model.cardio(on: $0) } ?? [] : []
        let week = model.weekStrip()
        let title = live ? model.today.day ?? "Workout" : "Push"
        let sample = [("Bench Press", 135.0), ("Incline DB Press", 50.0)]
        let rows: [(String, String, String)] = live
            ? lifts.map { lift in
                (lift.name, Format.setCount(lift.sets.count),
                 lift.sets.prefix(2).map { Format.set(model.scale(for: lift.name).set($0), units: model.unit(lift.name)) }.joined(separator: "\n"))
            } + cardio.map { ($0.name, "\(jsNumber($0.minutes)) min", $0.summary) }
            : sample.map { name, weight in
                (name, "2 sets", [8, 7].map { Format.set(model.scale(for: name).set(SetInput(weight: .number(weight), reps: $0)), units: model.unit(name)) }.joined(separator: "\n"))
            }
        let weekRow = HStack(spacing: 4) {
            ForEach(Array(week.enumerated()), id: \.offset) { i, day in
                VStack(spacing: 4) {
                    Text(day.date.date().formatted(.dateTime.weekday(.narrow)))
                    Text("\(day.date.day)").font(.subheadline.bold())
                    Text(live ? previewDay(day) : ["✓","✓","✓","✓","Pull","Legs","Rest"][i])
                }
                .font(.caption2).minimumScaleFactor(0.65).lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 54)
                .foregroundStyle(day.isToday ? Theme.onText : Theme.text)
                .background(day.isToday ? Theme.text : Theme.tile, in: RoundedRectangle(cornerRadius: 12))
                .overlay { if day.isToday { RoundedRectangle(cornerRadius: 12).stroke(Theme.accent, lineWidth: 2) } }
            }
        }
        return VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.largeTitle.bold()).fontDesign(.rounded).lineLimit(1).minimumScaleFactor(0.7)
            VStack(alignment: .leading, spacing: 7) {
                HStack { Text("Completed").bold(); Spacer(); Image(systemName: "chevron.right") }
                ForEach(Array(rows.prefix(2).enumerated()), id: \.offset) { _, row in
                    Divider()
                    HStack { Text(row.0).lineLimit(1); Spacer(); Text(row.1) }
                    if layout == .sets { Text(row.2).font(.caption.monospacedDigit()).lineLimit(2) }
                }
                if rows.count > 2 { Text("+ \(rows.count - 2) more").font(.caption) }
            }.font(.subheadline).padding(13).background(Theme.tile, in: Theme.squircleSmall)
            weekRow
            Spacer(minLength: 0)
            Label("Continue workout", systemImage: "play.fill").frame(maxWidth: .infinity, minHeight: 32).background(Theme.tile, in: Capsule())
            HStack {
                Label("New workout", systemImage: "plus").frame(maxWidth: .infinity, minHeight: 32).background(Theme.tile, in: Capsule())
                Label("Log cardio", systemImage: "waveform.path.ecg").frame(maxWidth: .infinity, minHeight: 32).background(Theme.tile, in: Capsule())
            }
            Text("View summary").foregroundStyle(Theme.onText).frame(maxWidth: .infinity, minHeight: 40).background(Theme.text, in: Capsule())
        }
        .font(.footnote.weight(.semibold))
        .dynamicTypeSize(...DynamicTypeSize.large)
        .padding(.horizontal, 8).padding(.bottom, 40)
        .allowsHitTesting(false)
    }

    private func previewDay(_ day: WeekDay) -> String {
        switch day.state {
        case .done: return "✓"
        case let .planned(name): return name
        case .rest: return "Rest"
        case .none: return "–"
        }
    }

    private func matches(_ keywords: String) -> Bool {
        search.split(separator: " ").allSatisfy { keywords.localizedCaseInsensitiveContains(String($0)) }
    }

    @ViewBuilder private var settingsIndex: some View {
        HStack {
            Image(systemName: "magnifyingglass")
            TextField("Search settings", text: $search).autocorrectionDisabled()
            if !search.isEmpty {
                Button("Clear", systemImage: "xmark.circle.fill") { search = "" }.labelStyle(.iconOnly)
            }
        }
        .padding(.horizontal, 16).frame(minHeight: 48).background(Theme.tile, in: Capsule())
        let schedule = matches("training schedule other training sport BJJ split days repeat rotation weekly")
        let progression = matches("training progression weight reps")
        let live = matches("live activity activities lock screen lockscreen dynamic island timer workout")
        let timer = matches("training rest timer notifications voice speak")
        let warmups = matches("training warm-up rest timer warm-ups warmups")
        let recap = matches("display after a workout summary overview set details")
        let appearance = matches("display appearance light dark system")
        let units = matches("display powerlifter? units lb kg weight pounds kilograms cardio speed mph km/h pace")
        let ordering = matches("training workout order exercises by completion")
        let log = matches("workout data your log import export AI view")
        let backups = matches("workout data backups iCloud earlier versions restore")
        if schedule || recap {
            SettingsCard(title: "Workout setup") {
                if schedule { destination("Schedule", "calendar") { splitCard; scheduleCard; sportCard } }
                if recap { destination("After a workout", "rectangle.grid.1x2", recapLayout.rawValue) { recapCard } }
            }
        }
        if units { unitsCard }
        if ordering { orderCard }
        if appearance { appearanceCard }
        if warmups { warmupCard }
        if live { liveCard }
        if timer { restCard }
        if progression { progressionCard }
        if log { logExportCard }
        if backups { backupCard }
        if matches("how dossier works tutorial") { tutorialRow }
        if matches("feedback shake reports") { feedbackCard }
        if !(schedule || progression || live || timer || warmups || recap || appearance || units || ordering || log || backups || matches("how dossier works tutorial") || matches("feedback shake reports")) {
            Text("No matching settings").foregroundStyle(Theme.mid)
        }
    }

    private func destination<Details: View>(_ name: String, _ icon: String, _ value: String? = nil,
                                            @ViewBuilder details: @escaping () -> Details) -> some View {
        NavigationLink {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.section) { details() }
                    .frame(maxWidth: columnWidth)
                    .padding(.horizontal, margin)
                    .padding(.vertical, Theme.group)
            }
            .returnToTop(on: .settings)
            .navigationTitle(name)
            .navigationBarTitleDisplayMode(.inline)
        } label: {
            HStack(spacing: 10) {
                Label(name, systemImage: icon).font(.body.weight(.medium))
                Spacer(minLength: 0)
                if let value { Text(value).font(.subheadline).foregroundStyle(Theme.mid) }
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
            }
            .frame(minHeight: Theme.tap)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Theme.section) {
                    if isTab {
                        settingsIndex
                    } else {
                        tutorialRow
                        progressionCard
                        unitsCard
                        orderCard
                        appearanceCard
                        recapCard
                        sportCard
                        splitCard
                        scheduleCard
                        liveCard
                        restCard
                        warmupCard
                        logExportCard
                        backupCard
                        feedbackCard
                    }
                }
                .frame(maxWidth: columnWidth)
                .padding(.horizontal, margin)
                .padding(.vertical, Theme.group)
                .frame(maxWidth: .infinity)
            }
            .returnToTop(on: .settings)
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.background)
            .tint(Theme.text)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(isTab ? .large : .inline)
            .toolbar {
                if !isTab {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", systemImage: "xmark") { dismiss() }
                    }
                }
            }
            .cardCover(isPresented: $importing, tall: true) {
                ImportFlow(onCancel: { importing = false }, onImported: { importing = false })
                    .environmentObject(model)
            }
            .cardCover(isPresented: $tutorial, tall: true) {
                TutorialView(onDone: { tutorial = false })
            }
            .cardCover(isPresented: $addingDay) {
                PromptCard(title: "New day", placeholder: "Name", text: $newDay, actionTitle: "Add", action: {
                    let day = newDay.trimmingCharacters(in: .whitespaces)
                    if !day.isEmpty {
                        withAnimation(Theme.spring) { model.setCustomSplit(model.prefs.customSplit + [day]) }
                    }
                    newDay = ""
                    addingDay = false
                }, cancel: { newDay = ""; addingDay = false })
            }
        }
        .presentationSizing(.form)
    }
}

// MARK: - Cards

extension SettingsScreen {
    /// The readable Markdown export, written to a temporary file for the share sheet.
    fileprivate func prepareExport() async {
        let source = model.text, settings = model.settings, now = model.now, units = model.prefs.units
        let stored = model.prefs.logUnit
        let text = await Task.detached(priority: .utility) {
            readableExport(parseDoc(source), settings, now, units: units, from: stored)
        }.value
        guard !Task.isCancelled else { return }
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
        let rule = globalRule(model.settings, units: model.prefs.logUnit)
        let increment = model.scale.shown(rule.increment)
        let units = model.prefs.units
        SettingsCard(title: "Progression",
                     explain: "One more rep, up to the top of the range. After two sessions in a row at the top, add \(jsNumber(increment)) \(units) and aim for one rep under it.") {
            StepperRow(title: "Reps to move up", value: jsNumber(rule.target),
                       canDecrease: rule.target > 1, canIncrease: rule.target < 30,
                       decrease: { setRule(.target, rule.target - 1) },
                       increase: { setRule(.target, rule.target + 1) })
            Divider()
            // The same step as the workout's − and +: 5 lb or 2.5 kg.
            StepperRow(title: "Weight to add", value: "\(jsNumber(increment)) \(units)",
                       canDecrease: increment > model.step, canIncrease: increment < 50,
                       decrease: { setRule(.increment, model.scale.stored(max(model.step, increment - model.step))) },
                       increase: { setRule(.increment, model.scale.stored(min(50, increment + model.step))) })
        }
    }

    private func setRule(_ field: RuleField, _ value: Double) {
        withAnimation(Theme.quick) {
            model.updateSettings(setGlobal(model.settings, field, value, units: model.prefs.logUnit))
        }
    }

    fileprivate var unitsCard: some View {
        SettingsCard(title: "Units",
                     explain: "Convert all weights, including plans, history and goals. Your original numbers stay saved.") {
            ChoiceBar(options: [("lb", "lb"), ("kg", "kg")],
                      selection: Binding(get: { model.prefs.units }, set: { model.setUnits($0) }))
            Text("Cardio speed").font(.subheadline.weight(.semibold)).padding(.top, 4)
            ChoiceBar(options: [("mph · min/mi", "mph"), ("km/h · min/km", "km/h")],
                      selection: Binding(get: { model.speedUnit }, set: { model.setSpeedUnit($0) }))
            PowerlifterOption()
        }
    }

    private var orderCard: some View {
        SettingsCard(title: "Workout order", explain: "You can always hold and drag an exercise to move it.") {
            Toggle("Order exercises by completion", isOn: Binding(
                get: { model.prefs.automaticOrder }, set: model.setAutomaticOrder))
                .toggleStyle(.dossier)
        }
    }

    fileprivate var appearanceCard: some View {
        SettingsCard(title: "Appearance",
                     explain: "Dark is the usual look. System follows your phone.") {
            ChoiceBar(options: [("Dark", "dark"), ("Light", "light"), ("System", "system")],
                      selection: Binding(get: { model.prefs.appearance }, set: { model.setAppearance($0) }))
        }
    }

    @ViewBuilder
    fileprivate var sportCard: some View {
        let days = Set(model.prefs.sportDays)
        SettingsCard(title: "Other training",
                     explain: "On these days the workout starts easier, so the two don't wear each other down.") {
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
        ForEach(model.prefs.additionalTraining) { entry in
            let binding = Binding<ExtraTraining>(get: {
                model.prefs.additionalTraining.first { $0.id == entry.id } ?? entry
            }, set: { value in
                model.setExtraTraining(model.prefs.additionalTraining.map { $0.id == value.id ? value : $0 })
            })
            SettingsCard(title: "Other training") {
                TextField("Activity, e.g. Swimming", text: binding.name).frame(minHeight: Theme.tap)
                HStack(spacing: 6) {
                    ForEach(0..<7, id: \.self) { i in
                        let day = (i + Calendar.current.firstWeekday - 1) % 7 + 1
                        let selected = entry.days.contains(day)
                        Button {
                            binding.days.wrappedValue = selected ? entry.days.filter { $0 != day } : entry.days + [day]
                        } label: { Text(Calendar.current.veryShortStandaloneWeekdaySymbols[day - 1]) }
                        .buttonStyle(DayToggleStyle(selected: selected))
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel(Calendar.current.weekdaySymbols[day - 1])
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                ChoiceBar(options: [("Maintain", Effort.maintain), ("Light", Effort.light)], selection: binding.effort)
                Button("Remove activity", systemImage: "trash", role: .destructive) {
                    model.setExtraTraining(model.prefs.additionalTraining.filter { $0.id != entry.id })
                }.frame(minHeight: Theme.tap)
            }
        }
        Button("Add training session", systemImage: "plus") {
            model.setExtraTraining(model.prefs.additionalTraining + [ExtraTraining()])
        }.buttonStyle(.glassSquircle)
    }

    /// Rotation (a rest day after every N workout days) or Weekly (a day type or Rest for each weekday).
    @ViewBuilder
    fileprivate var scheduleCard: some View {
        let schedule = model.schedule
        SettingsCard(title: "Schedule",
                     explain: (schedule.guessed ? "Guessed from your history. " : "") + "A day you plan yourself always wins.") {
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
        for name in model.choices.map(\.name) + ["Push", "Pull", "Legs", "Cardio", current] where !isRestDay(name) {
            if !names.contains(where: { normalizeDay($0).key == normalizeDay(name).key }) { names.append(name) }
        }
        return names + [restDayName]
    }

    @ViewBuilder
    fileprivate var splitCard: some View {
        SettingsCard(title: "How your days repeat",
                     explain: "Learn from the log, pick a common pattern, or list your own days.") {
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
                .buttonStyle(GlassCircleStyle(size: Theme.tap))
                .disabled(i == 0)
                .accessibilityLabel("Move \(day) up")
                Button {
                    var next = days
                    next.remove(at: i)
                    withAnimation(Theme.spring) { model.setCustomSplit(next) }
                } label: { Image(systemName: "trash") }
                .buttonStyle(GlassCircleStyle(size: Theme.tap))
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

    private var liveCard: some View {
        SettingsCard(title: "Live Activity") {
            visibility("Lock Screen", \.lockScreen)
            visibility("Dynamic Island", \.island)
            Text("Workout shows details even between timers. Timer only shows them during rest. iOS may still show the app icon or name on the other display. Set both to Off to stop the Live Activity.")
                .font(.footnote)
        }
    }

    private func visibility(_ title: String, _ key: WritableKeyPath<Prefs, WorkoutVisibility>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.body.weight(.semibold))
            ChoiceBar(options: [("Workout", WorkoutVisibility.workout), ("Timer only", .timer), ("Off", .off)],
                      selection: Binding(get: { model.prefs[keyPath: key] },
                                         set: { model.setVisibility(key, $0) }))
        }
    }

    @ViewBuilder
    fileprivate var restCard: some View {
        let seconds = model.prefs.restSeconds
        let choices = Self.restChoices
        let index = choices.firstIndex(of: seconds) ?? choices.firstIndex(where: { $0 >= seconds }) ?? choices.count - 1
        SettingsCard(title: "Rest timer",
                     explain: "Counts down after each working set.") {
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
                     explain: "Uses the rest timer when enabled. Working sets keep their own duration.") {
            WarmupDuration(seconds: Binding(get: { model.prefs.warmupSeconds }, set: model.setWarmupSeconds))
        }
    }

    fileprivate var feedbackCard: some View {
        SettingsCard(title: "Feedback",
                     explain: "Shake the phone to write a note. It stays here until you submit.") {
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
                     explain: "Your original log is stored on this phone.") {
            Button { importing = true } label: {
                SettingsRowLabel(title: "Import", systemImage: "square.and.arrow.down",
                                 detail: "Review a file or pasted log before replacing your data.")
            }
            .buttonStyle(.plain)
            Divider()
            ShareLink(item: model.text, preview: SharePreview("Dossier log")) {
                SettingsRowLabel(title: "Export", systemImage: "square.and.arrow.up",
                                 detail: "Save a plain text copy.")
            }
            .buttonStyle(.plain)
            if let exportURL {
                Divider()
                ShareLink(item: exportURL) {
                    SettingsRowLabel(title: "Export for AI", systemImage: "sparkles",
                                     detail: "Share a readable training summary.")
                }
                .buttonStyle(.plain)
            }
            Divider()
            NavigationLink {
                LogText(text: model.text)
            } label: {
                SettingsRowLabel(title: "View log", systemImage: "text.alignleft")
            }
            .buttonStyle(.plain)
        }
    }

    fileprivate var backupCard: some View {
        SettingsCard(title: "Backups",
                     explain: "A copy before each training day, import, and restore.") {
            VStack(alignment: .leading, spacing: 8) {
                Label("On this iPhone", systemImage: "iphone").font(.headline)
                Text("A local copy is saved before the first change each day.").font(.subheadline)
                Divider()
                Label("iCloud Drive", systemImage: "icloud").font(.headline)
                switch cloud.status {
                case .starting: Text("Checking availability…")
                case .on: Text("Sync is on. One log is updated when it changes. Daily copies stay on this device.")
                case .unavailable: Text("Off. Dossier Tap is not saving daily copies to iCloud Drive.")
                }
            }.font(.subheadline)
            Divider()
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
    @State private var restoreFailed = false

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
        .cardCover(isPresented: Binding(get: { picked != nil }, set: { if !$0 { picked = nil } })) {
            ConfirmCard(title: restoreFailed ? "Restore paused" : "Put this version back?",
                        message: restoreFailed
                            ? "Couldn’t read, back up or save the log. Your current workouts are unchanged."
                            : "Your current log is saved as a backup first, so you can undo this.",
                        confirmTitle: restoreFailed ? "Try again" : "Restore", confirm: {
                guard let picked else { return }
                do {
                    try model.restore(picked)
                    self.picked = nil
                    restored.toggle()
                } catch {
                    restoreFailed = true
                }
            }, cancel: { picked = nil })
        }
        .onChange(of: picked) { _, _ in restoreFailed = false }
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

struct WarmupDuration: View {
    @Binding var seconds: Int
    var invalid: Binding<Bool> = .constant(false)
    @State private var editing: String?
    @State private var selection: TextSelection?
    @FocusState private var focused: Bool

    var body: some View {
        VStack {
            ViewThatFits(in: .horizontal) {
                HStack {
                    label.fixedSize()
                    Spacer()
                    controls
                }
                VStack { label; controls }
            }
            if let editing, WarmupRest.parse(editing) == nil {
                Text("Enter seconds, 1:15, or 0 for Off.").font(.subheadline)
            }
        }
    }

    private var label: some View {
        Label("Warm-up rest", systemImage: "clock").font(.subheadline.weight(.semibold))
    }

    private var controls: some View {
        HStack(spacing: 0) {
            step(-15)
            TextField("Off", text: Binding(get: {
                editing ?? (seconds == 0 ? "Off" : RestFormat.clock(seconds))
            }, set: {
                editing = $0
                invalid.wrappedValue = WarmupRest.parse($0) == nil
                if let value = WarmupRest.parse($0) { seconds = value }
            }), selection: $selection)
            .keyboardType(.numbersAndPunctuation)
            .multilineTextAlignment(.center)
            .font(.headline.monospacedDigit()).fontDesign(.rounded)
            .frame(width: 66, height: 44)
            .focused($focused)
            .onSubmit { focused = false }
            .onChange(of: focused) { _, active in
                if active {
                    let text = editing ?? (seconds == 0 ? "Off" : RestFormat.clock(seconds))
                    selection = TextSelection(range: text.startIndex..<text.endIndex)
                } else if !invalid.wrappedValue {
                    editing = nil
                }
            }
            .accessibilityLabel("Warm-up rest, enter seconds or minutes and seconds")
            step(15)
        }
        .background(Color.warmWell, in: RoundedRectangle(cornerRadius: 18))
        .contextMenu { Button("Off") { editing = nil; invalid.wrappedValue = false; seconds = 0 } }
    }

    private func change(by amount: Int) {
        editing = nil
        invalid.wrappedValue = false
        focused = false
        seconds = min(5999, max(0, seconds + amount))
    }

    private func step(_ amount: Int) -> some View {
        Button { change(by: amount) } label: {
            Image(systemName: amount < 0 ? "minus" : "plus").frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .holdToRepeat { change(by: amount) }
        .accessibilityLabel(amount < 0 ? "Decrease rest by 15 seconds" : "Increase rest by 15 seconds")
    }
}

struct PowerlifterOption: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        Toggle("Powerlifter?", isOn: Binding(get: { model.prefs.powerlifter }, set: model.setPowerlifter))
            .toggleStyle(.dossier)
        Text("Compound barbell lifts default to kg. Other exercises use your general unit unless you choose one for that exercise.")
            .font(.subheadline)
    }
}
