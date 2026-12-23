import DossierCore
import SwiftUI

/// First launch: a few short pages, each with the suggested choice already picked and Continue in the same place at
/// the bottom, so someone in a hurry can tap Continue straight through to their first workout. Every choice is
/// applied as it is made (the look changes live) and every one can be changed later in Settings.
struct SetupFlow: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum Step: Int, CaseIterable {
        case welcome, history, units, split, rest, tracking, look, tour
    }

    enum HistoryChoice: Hashable { case ai, file, fresh }

    @State private var step = Step.welcome
    /// Which way the last move went, so the pages slide the right way.
    @State private var way = PageWay()
    @State private var history = HistoryChoice.fresh
    /// The import screens, over the setup pages, while an import is under way.
    @State private var importing: ImportFlow.Start?
    @State private var units = "lb"
    /// The log came from an import (or back from iCloud) that didn't say its unit: the units page asks which one it is in, and nothing
    /// is converted.
    @State private var importUnitUnknown = false
    /// Whether there was a log when the choices were last suggested; nil before the first time.
    @State private var suggestedWithLog: Bool?
    @State private var split = SplitPreset.pushPullLegs
    /// Rest in seconds; 0 is the timer off.
    @State private var rest = 90
    @State private var extras = false
    @State private var appearance = "dark"
    @State private var colors = false
    @State private var tour = true
    /// Opened again from Settings: every page starts on what is set now, so Continue all the way changes nothing.
    @State private var rerun = false

    private var margin: CGFloat { hSize == .regular ? 32 : 20 }
    private var columnWidth: CGFloat { hSize == .regular ? 820 : .infinity }
    @Environment(\.dynamicTypeSize) private var typeSize
    private var motion: Animation? { reduceMotion ? nil : Theme.spring }
    private var hasLog: Bool { !model.text.isEmpty }
    private var unitUnknown: Bool { importUnitUnknown || model.restoredUnitUnknown }

    var body: some View {
        ZStack {
            if let importing {
                ImportFlow(onCancel: { withAnimation(motion) { self.importing = nil } },
                           onImported: { unknown in
                               if unknown { importUnitUnknown = true }
                               withAnimation(motion) { self.importing = nil }
                               go(to: .units)
                           },
                           start: importing)
                    .transition(Theme.transition(.move(edge: .trailing).combined(with: .opacity)))
            } else {
                pages
                    .transition(Theme.transition(.move(edge: .leading).combined(with: .opacity)))
            }
        }
        .background(Theme.background)
        .animation(motion, value: importing)
        // A new phone with iCloud set up gets its log back here, before the user does anything.
        .task { await CloudSync.shared.attach(model) }
        .onAppear {
            rerun = model.prefs.onboarded
            suggest()
        }
        // The settings came back with the log, on whichever page this is: every page now starts on them.
        .onChange(of: model.setupRestores) {
            rerun = true
            importUnitUnknown = false
            suggest()
        }
    }

    // MARK: Pages

    private var pages: some View {
        VStack(spacing: 0) {
            topBar
            GeometryReader { room in
                let pair = room.size.width >= 740 && !typeSize.isAccessibilitySize
                ScrollView {
                    page(step, paired: pair)
                        .frame(maxWidth: columnWidth, alignment: .leading)
                        .padding(.horizontal, margin)
                        .padding(.vertical, Theme.section)
                        .frame(maxWidth: .infinity, minHeight: pair ? room.size.height : nil)
                }
                .scrollBounceBehavior(.basedOnSize)
                .softEdges()
                // The whole scroll view changes, so every page comes in at its top. Sharing one, a page left
                // scrolled down handed its position to the next, which came in partway and then slid.
                .turnsPage(way.turned(to: step.rawValue), way)
            }
            .holdsPages(way)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .bottom) {
            // Always here, always the same size: tapping it again and again walks the whole setup.
            Button(step == .tour ? "Start" : "Continue", action: next)
                .buttonStyle(.primary)
                .frame(maxWidth: columnWidth)
                .padding(.horizontal, margin)
                .padding(.top, 12)
                .padding(.bottom, 8)
                .frame(maxWidth: .infinity)
                .background(Theme.background.ignoresSafeArea(edges: .bottom))
                .contentTransition(.opacity)
        }
        .sensoryFeedback(.selection, trigger: step)
    }

    private var topBar: some View {
        HStack {
            if step != .welcome {
                Button("Back") { back() }
                    .buttonStyle(GlassCapsuleStyle())
                    .transition(Theme.transition(.scale.combined(with: .opacity)))
            }
            Spacer()
            HStack(spacing: 6) {
                ForEach(Step.allCases, id: \.self) { s in
                    Capsule()
                        .fill(Theme.text.opacity(s == step ? 1 : 0.3))
                        .frame(width: s == step ? 18 : 6, height: 6)
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Step \(step.rawValue + 1) of \(Step.allCases.count)")
        }
        .frame(minHeight: Theme.tap)
        .padding(.horizontal, margin)
        .padding(.top, 8)
        .animation(motion, value: step)
    }

    @ViewBuilder
    private func page(_ step: Step, paired: Bool) -> some View {
        switch step {
        case .welcome:
            let layout = paired ? AnyLayout(HStackLayout(spacing: 40)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            layout {
                DossierPlate(size: paired ? 168 : 80)
                    .padding(.bottom, Theme.group)
                    // The half plate's straight edge stands over the text's, not in the middle of its own square.
                    .padding(.leading, paired ? 0 : -80 * DossierPlate.hub.x)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 8) {
                    Text("Dossier")
                        .font(.system(.largeTitle, design: .rounded).weight(.bold))
                    Text("Log a workout in a few taps.")
                        .font(.title3.weight(.semibold))
                    Text("Setup takes under a minute. The suggested choice on each page is already picked, so you can tap Continue all the way through. Everything can be changed later in Settings.")
                        .font(.body)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, Theme.group)
                }
            }
            .padding(.top, paired ? 0 : 40)
        case .history:
            SetupPage(paired: paired, title: "Bring your workouts in",
                      line: "Dossier learns your split, exercises and weights from your history, so your next workout comes planned and filled in.") {
                SetupChoices(options: [
                    SetupOption(.ai, "Import with AI", symbol: "sparkles",
                                detail: "From any app, notes or spreadsheet. A chatbot converts it and asks you before changing anything."),
                    SetupOption(.file, "Import a file", symbol: "doc",
                                detail: "A CSV from Strong or Hevy, an Excel file, or a Dossier backup."),
                    SetupOption(.fresh, hasLog ? "Keep what's here" : "Start fresh", symbol: "plus",
                                detail: hasLog ? "Your log already has \(model.doc.entries.count) workouts." : "No history yet. Dossier learns as you go."),
                ], suggested: .fresh, selection: $history)
            }
        case .units:
            SetupPage(paired: paired, title: "Pounds or kilograms?", line: unitUnknown
                ? "Pick the one your imported weights are in. You can still pick a unit for any one exercise later."
                : "You can still pick a unit for any one exercise later.") {
                SetupChoices(options: [
                    SetupOption("lb", "Pounds", symbol: "scalemass", detail: "lb"),
                    SetupOption("kg", "Kilograms", symbol: "scalemass", detail: "kg"),
                ], suggested: suggestedUnits, selection: $units)
                PowerlifterOption()
                    .padding(.top, Theme.group)
            }
        case .split:
            SetupPage(paired: paired, title: "How do you train?",
                      line: "The order your workouts come in. Dossier plans the next one from it.") {
                SetupChoices(options: splitOptions, suggested: suggestedSplit, selection: $split)
                Text("Your own list of days is in Settings, under Schedule.")
                    .font(.subheadline)
                    .padding(.top, 4)
            }
        case .rest:
            SetupPage(paired: paired, title: "Rest between sets",
                      line: "Log each set as soon as you finish it: the timer starts then, and buzzes when it's time, even with the screen off.") {
                SetupChoices(options: [
                    SetupOption(60, "1:00", symbol: "timer"),
                    SetupOption(90, "1:30", symbol: "timer"),
                    SetupOption(120, "2:00", symbol: "timer"),
                    SetupOption(180, "3:00", symbol: "timer", detail: "Heavy compound lifts"),
                    SetupOption(0, "No timer", symbol: "timer.slash"),
                ] + customRest, suggested: 90, selection: $rest)
            }
        case .tracking:
            SetupPage(paired: paired, title: "What to track",
                      line: "Weight and reps are all you need to see progress.") {
                SetupChoices(options: [
                    SetupOption(false, "Weight and reps", symbol: "dumbbell",
                                detail: "Simple and fast. Most sets are one tap."),
                    SetupOption(true, "Add RPE and 1RM", symbol: "gauge.with.needle",
                                detail: "Rate how hard each set felt, and see your estimated one-rep max."),
                ], suggested: false, selection: $extras)
            }
        case .look:
            SetupPage(paired: paired, title: "How it looks", line: "This changes as you pick.") {
                SetupChoices(options: [
                    SetupOption("dark", "Dark", symbol: "moon.fill"),
                    SetupOption("light", "Light", symbol: "sun.max.fill"),
                    SetupOption("system", "Match my \(Device.name)", symbol: "circle.lefthalf.filled"),
                ], suggested: "dark", selection: Binding(get: { appearance }, set: { new in
                    // Picked at once under the picture: animated there, the ticks showed a colour of neither look.
                    var still = Transaction()
                    still.disablesAnimations = true
                    AppearanceFade.run {
                        withTransaction(still) {
                            appearance = new
                            model.setAppearance(new)
                        }
                    }
                }))
                Text("Home's week")
                    .font(.headline)
                    .padding(.top, Theme.section)
                SetupChoices(options: [
                    SetupOption(true, "Colored", symbol: "paintpalette",
                                detail: "Each workout gets its own color: Push, Pull, Legs and so on."),
                    SetupOption(false, "Plain", symbol: "circle.dashed",
                                detail: "Done days are solid, planned days dashed."),
                ], suggested: true, selection: Binding(get: { colors }, set: { new in
                    withAnimation(motion) { colors = new }
                    model.setWeekColors(new)
                }))
                .rowPreview { value in WeekPreview(colored: value, picked: value == colors) }
                if colors {
                    Text("Colors")
                        .font(.headline)
                        .padding(.top, Theme.section)
                    WorkoutColorPicker()
                        .transition(.opacity)
                }
            }
        case .tour:
            SetupPage(paired: paired, title: "You're set", line: "One more choice, then straight to your first workout.") {
                SetupChoices(options: [
                    SetupOption(true, "Show me around", symbol: "hand.tap",
                                detail: "Try a workout, your history and a chart on a sample log. About two minutes."),
                    SetupOption(false, "Skip the tour", symbol: "forward",
                                detail: "It's in Settings any time, under How Dossier works."),
                ], suggested: true, selection: $tour)
            }
        }
    }

    // MARK: Choices

    private var suggestedUnits: String {
        if hasLog && !unitUnknown { return model.prefs.units }
        return Locale.current.measurementSystem == .us ? "lb" : "kg"
    }

    /// A rest length set in Settings that is not one of the four choices, so it is kept on Continue.
    private var customRest: [SetupOption<Int>] {
        let seconds = model.prefs.restSeconds
        guard model.prefs.restTimer, ![60, 90, 120, 180].contains(seconds) else { return [] }
        return [SetupOption(seconds, String(format: "%d:%02d", seconds / 60, seconds % 60), symbol: "timer",
                            detail: "Your current rest")]
    }

    /// With a log, its own rotation; without one, push/pull/legs.
    private var suggestedSplit: SplitPreset { hasLog ? .auto : .pushPullLegs }

    private var splitOptions: [SetupOption<SplitPreset>] {
        var out: [SetupOption<SplitPreset>] = []
        if hasLog {
            out.append(SetupOption(.auto, SplitPreset.auto.title, symbol: "sparkles",
                                   detail: "Follow the order in the log you imported."))
        }
        out += [
            SetupOption(.beginner, SplitPreset.beginner.title, symbol: "leaf",
                        detail: "Push, Pull, Legs: 4 exercises, 3 sets each, with tips on lifting basics."),
            SetupOption(.pushPullLegs, SplitPreset.pushPullLegs.title, symbol: "arrow.triangle.2.circlepath",
                        detail: "Chest, shoulders, triceps; back, biceps; legs."),
            SetupOption(.upperLower, SplitPreset.upperLower.title, symbol: "arrow.up.arrow.down"),
            SetupOption(.upperLowerAB, SplitPreset.upperLowerAB.title, symbol: "arrow.up.arrow.down",
                        detail: "Two versions of each, for more variety."),
            SetupOption(.fullBody, SplitPreset.fullBody.title, symbol: "figure.strengthtraining.traditional"),
        ]
        if model.prefs.split == .custom {
            out.append(SetupOption(.custom, "Your own days", symbol: "list.bullet",
                                   detail: model.prefs.customSplit.joined(separator: ", ")))
        }
        if !hasLog {
            out.append(SetupOption(.auto, "Not sure yet", symbol: "questionmark",
                                   detail: "Pick a workout each day. Dossier learns your order as you go."))
        }
        return out
    }

    /// Puts the suggested choice on every page that has not been answered yet. Runs again after an import, which
    /// changes what is suggested (the log's own units and rotation).
    private func suggest() {
        suggestedWithLog = hasLog
        units = rerun && !unitUnknown ? model.prefs.units : suggestedUnits
        split = rerun ? model.prefs.split : suggestedSplit
        rest = model.prefs.restTimer ? model.prefs.restSeconds : 0
        extras = model.prefs.showRPE || model.prefs.showOneRM
        appearance = model.prefs.appearance
        // Colored is suggested; a rerun from Settings starts on what is set now.
        colors = rerun ? model.prefs.weekColors : true
        history = .fresh
        tour = !model.prefs.tutorialSeen
    }

    // MARK: Moving

    private func next() {
        Haptics.lightTap()
        switch step {
        case .welcome: go(to: .history)
        case .history:
            switch history {
            case .ai: withAnimation(motion) { importing = .ai }
            case .file: withAnimation(motion) { importing = .file }
            case .fresh: go(to: .units)
            }
        case .units:
            if unitUnknown {
                // Kept for Back: the unit can still be corrected without converting anything.
                importUnitUnknown = true
                model.useImportedUnit(units)
            } else {
                model.setUnits(units)
            }
            go(to: .split)
        case .split:
            model.setSplit(split)
            go(to: .rest)
        case .rest:
            model.setRestTimer(rest > 0)
            if rest > 0 { model.setRestSeconds(rest) }
            go(to: .tracking)
        case .tracking:
            // Only a changed answer is applied, so one of the two turned on by itself in Settings stays that way.
            if extras != (model.prefs.showRPE || model.prefs.showOneRM) {
                model.setShowRPE(extras)
                model.setShowOneRM(extras)
            }
            go(to: .look)
        case .look:
            // The suggested pick counts even when it was never tapped.
            if colors != model.prefs.weekColors { model.setWeekColors(colors) }
            go(to: .tour)
        case .tour:
            Haptics.success()
            LaunchGate.hold()
            AppearanceFade.toNewScreen { model.finishSetup(tour: tour) } then: { LaunchGate.open() }
        }
    }

    private func back() {
        guard let previous = Step(rawValue: step.rawValue - 1) else { return }
        withAnimation(motion) { step = previous }
    }

    private func go(to new: Step) {
        // An import changes what is suggested next; the pages after it start from the new suggestions. Going back
        // and on again without one keeps what was picked.
        if suggestedWithLog != hasLog { suggest() }
        withAnimation(motion) { step = new }
    }
}

// MARK: - Pieces

/// A setup page: a large title, one line about it, then its choices.
private struct SetupPage<Content: View>: View {
    let paired: Bool
    let title: String
    let line: String
    @ViewBuilder let content: Content

    var body: some View {
        let layout = paired ? AnyLayout(HStackLayout(alignment: .top, spacing: 32))
                            : AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.group))
        layout {
            VStack(alignment: .leading, spacing: Theme.group) {
                Text(title)
                    .font(.largeTitle.bold())
                    .fontDesign(.rounded)
                Text(line)
                    .font(.body.weight(.semibold))
                    .padding(.bottom, 8)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: paired ? 320 : .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: Theme.group) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// One choice: a title, an optional line under it and an icon.
struct SetupOption<Value: Hashable>: Identifiable {
    let value: Value
    let title: String
    var symbol: String?
    var detail: String?

    init(_ value: Value, _ title: String, symbol: String? = nil, detail: String? = nil) {
        self.value = value
        self.title = title
        self.symbol = symbol
        self.detail = detail
    }

    var id: Value { value }
}

/// A list of big choices, one picked. The suggested one has an orange edge and says Suggested, picked or not, so it
/// is easy to go back to.
struct SetupChoices<Value: Hashable>: View {
    let options: [SetupOption<Value>]
    let suggested: Value?
    @Binding var selection: Value
    var accessoryView: ((Value) -> AnyView)?

    init(options: [SetupOption<Value>], suggested: Value?, selection: Binding<Value>) {
        self.options = options
        self.suggested = suggested
        _selection = selection
    }

    /// Something drawn inside each row under its text, such as a small preview.
    func rowPreview<V: View>(@ViewBuilder _ make: @escaping (Value) -> V) -> SetupChoices {
        var copy = self
        copy.accessoryView = { AnyView(make($0)) }
        return copy
    }

    var body: some View {
        VStack(spacing: 10) {
            ForEach(options) { option in
                SetupChoiceRow(title: option.title,
                               detail: option.detail,
                               symbol: option.symbol,
                               selected: option.value == selection,
                               suggested: option.value == suggested,
                               accessory: accessoryView?(option.value)) {
                    withAnimation(Theme.quick) { selection = option.value }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: selection)
    }
}

/// One big choice. Picked: solid in the text colour with a check. Suggested: an orange edge and an orange tag.
struct SetupChoiceRow: View {
    let title: String
    var detail: String?
    var symbol: String?
    let selected: Bool
    let suggested: Bool
    var accessory: AnyView?
    let action: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 14) {
                // At the largest text sizes the words need the picture's room.
                if let symbol, !typeSize.isAccessibilitySize {
                    Image(systemName: symbol)
                        .font(.title3.weight(.semibold))
                        .frame(width: 28)
                }
                VStack(alignment: .leading, spacing: 4) {
                    // The tag goes under a name it does not fit beside (long names, large text sizes).
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) {
                            Text(title).font(.headline).lineLimit(1)
                            if suggested { SuggestedTag() }
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(title).font(.headline).multilineTextAlignment(.leading)
                            if suggested { SuggestedTag() }
                        }
                    }
                    if let detail {
                        Text(detail)
                            .font(.subheadline.weight(.medium))
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let accessory { accessory.padding(.top, 4) }
                }
                Spacer(minLength: 8)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .contentTransition(.symbolEffect(.replace))
            }
            .foregroundStyle(selected ? Theme.onText : Theme.text)
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            .background(selected ? Theme.text : Theme.tile, in: Theme.squircle)
            .overlay {
                if suggested {
                    Theme.squircle.strokeBorder(Theme.accent, lineWidth: 3)
                }
            }
            .contentShape(Theme.squircle)
        }
        .buttonStyle(.fluid)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityHint(suggested ? "Suggested" : "")
    }
}

/// "Suggested", in black on orange, beside a choice's title.
struct SuggestedTag: View {
    var body: some View {
        Text("Suggested")
            .font(.caption.bold())
            .foregroundStyle(.black)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Theme.accent, in: Capsule())
            .fixedSize()
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// A week of day chips as Home draws them, plain or colored, inside the Look choices.
private struct WeekPreview: View {
    @EnvironmentObject private var model: AppModel
    let colored: Bool
    /// On the picked row, which is solid in the text colour: plain days drawn in that colour were lost on it.
    let picked: Bool

    /// The user's own first three workouts, so the preview matches the split just picked.
    private var days: [String] {
        let own = Array(model.colorDays.prefix(3))
        return own.isEmpty ? ["Push", "Pull", "Legs"] : own
    }

    var body: some View {
        let scheme = model.dayColorScheme
        HStack(spacing: 6) {
            ForEach(days, id: \.self) { name in
                Text(name)
                    .font(.caption2.bold())
                    .padding(.horizontal, 8)
                    .frame(height: 22)
                    .foregroundStyle(colored ? .black : picked ? Theme.text : Theme.onText)
                    .background(colored ? scheme.color(name) : picked ? Theme.onText : Theme.text, in: Capsule())
            }
            Text(days[0])
                .font(.caption2.bold())
                .padding(.horizontal, 8)
                .frame(height: 22)
                .overlay { Capsule().strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [3, 2])) }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .dynamicTypeSize(...DynamicTypeSize.large)
        .accessibilityHidden(true)
    }
}
