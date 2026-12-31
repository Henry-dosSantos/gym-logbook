import DossierCore
import SwiftUI

/// First launch: three short pages, each with the suggested choice already picked and the main button in the same place
/// at the bottom, so someone in a hurry can tap straight through. Only what Dossier can't guess is asked: a log to bring,
/// how they train, and whether the unit is right. The look, the rest timer, RPE, 1RM and the week's colors start on what
/// is suggested and are in Settings.
struct SetupFlow: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var cloud = CloudSync.shared
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum Step: Int, CaseIterable {
        case welcome, split, ready
    }

    enum HistoryChoice: Hashable { case ai, file, fresh }

    /// What Today goes round: the days of a split, or the classes picked above it.
    enum Training: Hashable { case split(SplitPreset), classes }

    @State private var step = Step.welcome
    /// Which way the last move went, so the pages slide the right way.
    @State private var way = PageWay()
    @State private var history = HistoryChoice.fresh
    /// The import screens, over the setup pages, while an import is under way.
    @State private var importing: ImportFlow.Start?
    @State private var units = "lb"
    /// The log came from an import (or back from iCloud) that didn't say its unit: the page with the units asks which one
    /// it is in, and nothing is converted.
    @State private var importUnitUnknown = false
    /// Whether there was a log when the choices were last suggested; nil before the first time.
    @State private var suggestedWithLog: Bool?
    @State private var classes: Set<CardioActivity> = []
    @State private var training = Training.split(.pushPullLegs)
    /// Opened again from Settings: every page starts on what is set now, so Continue all the way changes nothing.
    @State private var rerun = false

    private var margin: CGFloat { hSize == .regular ? 32 : Theme.margin }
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
                               go(to: .split)
                           },
                           start: importing)
                    .transition(Theme.over).zIndex(1)
            } else {
                pages
                    .transition(Theme.under)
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
                let short = room.size.height < 540
                ScrollView {
                    page(step, paired: pair, short: short)
                        .frame(maxWidth: columnWidth, alignment: .leading)
                        .padding(.horizontal, margin)
                        .padding(.top, short ? Theme.group : Theme.section)
                        // Clear of the soft edge: with less, the last choice stood half faded at the end of the page.
                        .padding(.bottom, Theme.section)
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
            Button(action: next) {
                Text(goOn).rolls(goOn, alignment: .center)
            }
                .buttonStyle(.primary)
                .frame(maxWidth: columnWidth)
                .padding(.horizontal, margin)
                .padding(.top, 12)
                .padding(.bottom, 8)
                .frame(maxWidth: .infinity)
                .background(Theme.background.ignoresSafeArea(edges: .bottom))
        }
    }

    private var topBar: some View {
        HStack {
            if step != .welcome {
                Button("Back") { back() }
                    .buttonStyle(GlassCapsuleStyle())
                    .transition(Theme.grow(.leading))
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

    /// `short`: a small iPhone, where the picked choice of the first page has to show without scrolling.
    @ViewBuilder
    private func page(_ step: Step, paired: Bool, short: Bool) -> some View {
        switch step {
        case .welcome:
            let layout = paired ? AnyLayout(HStackLayout(spacing: 40))
                                : AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.section))
            layout {
                VStack(alignment: .leading, spacing: 8) {
                    // The logo over the name; beside it on a small iPhone.
                    let plate: CGFloat = short ? 48 : 80
                    let name = short ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                    name {
                        DossierPlate(size: plate)
                            // The half plate's straight edge stands over the text's, not in the middle of its own square.
                            .padding(.leading, -plate * DossierPlate.hub.x)
                            .accessibilityHidden(true)
                        Text("Dossier")
                            .font(.system(.largeTitle, design: .rounded).weight(.bold))
                    }
                    Text("Log a workout in a few taps.")
                        .font(.title3.weight(.semibold))
                    let arriving = cloud.arriving && !hasLog
                    let line = arriving ? "Your workouts are coming from iCloud. Keep going: they show up by themselves."
                        : hasLog ? "Your workouts are here already. You can still bring in more."
                        : "Trained before? Bring your workouts with you."
                    HStack(spacing: 12) {
                        if arriving { ProgressView().transition(Theme.grow(.leading)) }
                        Text(line)
                            .font(.body)
                            .fixedSize(horizontal: false, vertical: true)
                            .rolls(line)
                    }
                    .animation(motion, value: line)
                    .padding(.top, 4)
                }
                .frame(maxWidth: paired ? 320 : .infinity, alignment: .leading)
                SetupChoices(options: [
                    SetupOption(.ai, "Import with AI", symbol: "sparkles",
                                detail: "From any app or notes, with a chatbot."),
                    SetupOption(.file, "Import a file", symbol: "doc",
                                detail: "From Strong, Hevy, Excel or a Dossier backup."),
                    SetupOption(.fresh, hasLog ? "Keep what’s here" : "Start fresh", symbol: "plus",
                                detail: hasLog ? "Your log already has \(model.doc.entries.count.formatted()) workouts." : "Dossier learns as you go."),
                ], suggested: .fresh, selection: $history)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        case .split:
            SetupPage(paired: paired, title: "How do you train?",
                      line: "Dossier plans your next workout from this.") {
                Text("Do you take classes?")
                    .font(.headline)
                classTiles
                Text("Your lifting days")
                    .font(.headline)
                    .padding(.top, Theme.group)
                SetupChoices(options: trainingOptions, suggested: .split(suggestedSplit), selection: $training)
                if !classes.isEmpty, training != .classes {
                    let swipe = "To get to \(classNames(" or ")) on Today, swipe the workout name."
                    Text(swipe)
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                        .rolls(swipe)
                        .padding(.top, 4)
                        .transition(Theme.unfold)
                }
                Text("Make your own list any time in Settings, under Schedule.")
                    .font(.subheadline)
                    .padding(.top, 4)
            }
        case .ready:
            SetupPage(paired: paired, title: "You’re set", line: "You can change anything later in Settings.") {
                Text(unitUnknown ? "Which unit are your imported weights in?" : "Your weights are in")
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                unitTiles
                if offersTutorial {
                    Text("Try it first?")
                        .font(.headline)
                        .padding(.top, Theme.group)
                    Text("The tutorial is one practice workout, about a minute. It runs on samples and never touches your log.")
                        .font(.body)
                        .fixedSize(horizontal: false, vertical: true)
                    // In the page, so the button under it never moves.
                    Button("Skip the tutorial") { finish(tour: false) }
                        .buttonStyle(GlassCapsuleStyle(height: 48, fullWidth: true))
                        .padding(.top, 4)
                }
            }
        }
    }

    // MARK: Choices

    /// The classes side by side, any of them; one under the other at accessibility text sizes.
    private var classTiles: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10))
                                                  : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            ForEach(CardioActivity.allCases.filter(\.isClass), id: \.self) { activity in
                tile(model.className(activity), symbol: CardioSymbol.symbol(activity.title),
                     picked: classes.contains(activity)) {
                    withAnimation(Theme.spring) { toggle(activity) }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: classes)
    }

    private func toggle(_ activity: CardioActivity) {
        if classes.remove(activity) == nil { classes.insert(activity) }
        // "Mostly classes" goes with the last class.
        if classes.isEmpty, training == .classes { training = .split(suggestedSplit) }
    }

    /// The picked classes by name: "Core class or Pilates".
    private func classNames(_ between: String) -> String {
        CardioActivity.allCases.filter(classes.contains).map(model.className).joined(separator: between)
    }

    /// Pounds and kilograms side by side; one under the other at accessibility text sizes.
    private var unitTiles: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10))
                                                  : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            unitTile("lb", "Pounds")
            unitTile("kg", "Kilograms")
        }
        .sensoryFeedback(.selection, trigger: units)
    }

    private func unitTile(_ value: String, _ title: String) -> some View {
        tile(title, symbol: "scalemass", picked: units == value, suggested: value == suggestedUnits) {
            withAnimation(Theme.quick) { units = value }
        }
    }

    private func tile(_ title: String, symbol: String, picked: Bool, suggested: Bool = false,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.title3.weight(.semibold))
                Text(title)
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .picked(picked, in: Theme.squircle, off: Theme.tile)
            .overlay {
                if suggested { Theme.squircle.strokeBorder(Theme.accent, lineWidth: 3) }
            }
            .contentShape(Theme.squircle)
        }
        .buttonStyle(.press)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(picked ? [.isButton, .isSelected] : .isButton)
        .accessibilityHint(suggested ? "Suggested" : "")
    }

    /// Whoever has been through the tutorial (setup run again, or settings back from iCloud) isn't offered it again.
    private var offersTutorial: Bool { !model.prefs.tutorialSeen }

    private var goOn: String { step != .ready ? "Continue" : offersTutorial ? "Start the tutorial" : "Done" }

    private var suggestedUnits: String {
        if hasLog && !unitUnknown { return model.prefs.units }
        return Locale.current.measurementSystem == .us ? "lb" : "kg"
    }

    /// With a log, its own rotation; without one, push/pull/legs.
    private var suggestedSplit: SplitPreset { hasLog ? .auto : .pushPullLegs }

    private var trainingOptions: [SetupOption<Training>] {
        var out = splitOptions.map {
            SetupOption(Training.split($0.value), $0.title, symbol: $0.symbol, detail: $0.detail)
        }
        // Right under the classes it is about.
        if !classes.isEmpty {
            let opens = classes.count > 1 ? "Today takes turns between \(classNames(" and "))." : "Today opens on \(classNames(""))."
            out.insert(SetupOption(.classes, "Mostly classes", symbol: "figure.mind.and.body",
                                   detail: "\(opens) You can still lift any day."), at: 0)
        }
        return out
    }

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
        if model.prefs.split == .custom, !model.mostlyClasses {
            out.append(SetupOption(.custom, "Your own days", symbol: "list.bullet",
                                   detail: model.prefs.customSplit.joined(separator: ", ")))
        }
        if !hasLog {
            out.append(SetupOption(.auto, "Not sure yet", symbol: "questionmark",
                                   detail: "Choose a workout each day. Dossier learns your order as you go."))
        }
        return out
    }

    /// Puts the suggested choice on every page that has not been answered yet. Runs again after an import, which
    /// changes what is suggested (the log's own units and rotation).
    private func suggest() {
        suggestedWithLog = hasLog
        units = rerun && !unitUnknown ? model.prefs.units : suggestedUnits
        classes = model.classesTaken
        training = !rerun ? .split(suggestedSplit) : model.mostlyClasses && !classes.isEmpty ? .classes : .split(model.prefs.split)
        history = .fresh
    }

    // MARK: Moving

    private func next() {
        Haptics.lightTap()
        switch step {
        case .welcome:
            switch history {
            case .ai: withAnimation(motion) { importing = .ai }
            case .file: withAnimation(motion) { importing = .file }
            case .fresh: go(to: .split)
            }
        case .split:
            model.setClasses(classes)
            switch training {
            case .split(let split): model.setSplit(split)
            case .classes: model.setMostlyClasses(classes)
            }
            go(to: .ready)
        case .ready: finish(tour: offersTutorial)
        }
    }

    private func finish(tour: Bool) {
        if unitUnknown {
            // The page keeps its question while it slides off.
            importUnitUnknown = true
            model.useImportedUnit(units)
        } else {
            model.setUnits(units)
        }
        Haptics.success()
        // A new user's week starts colored; run again, or with settings that came back, it stays as it is.
        if !rerun {
            model.setWeekColors(true)
            model.setFeedbackDue(true)
        }
        // This page said what the tutorial's first card says.
        Walkthrough.shared.invited = tour
        LaunchGate.hold()
        AppearanceFade.toNewScreen { model.finishSetup(tour: tour) } then: { LaunchGate.open() }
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

    var body: some View {
        VStack(spacing: 10) {
            ForEach(options) { option in
                SetupChoiceRow(title: option.title,
                               detail: option.detail,
                               symbol: option.symbol,
                               selected: option.value == selection,
                               suggested: option.value == suggested) {
                    withAnimation(Theme.quick) { selection = option.value }
                }
                .transition(Theme.unfold)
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
                            .rolls(detail)
                    }
                }
                Spacer(minLength: 8)
                ZStack {
                    Image(systemName: "circle")
                    Image(systemName: "checkmark.circle.fill").grown(selected)
                }
                .font(.title2)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
            // Out of the circle that is ticked, across the card.
            .picked(selected, in: Theme.squircle, off: Theme.tile)
            .overlay {
                if suggested {
                    Theme.squircle.strokeBorder(Theme.accent, lineWidth: 3)
                }
            }
            .contentShape(Theme.squircle)
        }
        .buttonStyle(.press)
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
            .foregroundStyle(Theme.onAccent)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Theme.accent, in: Capsule())
            .fixedSize()
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// The three solid bands of design/app-icon/AppIcon-4B.svg in its 1024-unit coordinate space.
/// Flat stroke ends leave a straight spine. The two 16-unit gaps and the 44-unit bore are clear.
struct DossierPlate: View {
    let size: CGFloat
    static let hub = UnitPoint(x: 352.0 / 1024, y: 0.5)
    static let lines: [ClosedRange<CGFloat>] = [44...110, 126...254, 270...340]

    var body: some View {
        Path { path in
            for radii in Self.lines {
                path.addBand(around: CGPoint(x: size * Self.hub.x, y: size * Self.hub.y),
                             (radii.lowerBound * size / 1024)...(radii.upperBound * size / 1024))
            }
        }
        .frame(width: size, height: size)
    }
}

private extension Path {
    /// A piece of a ring, the right half of it unless told otherwise. Its ends are straight.
    mutating func addBand(around hub: CGPoint, _ radii: ClosedRange<CGFloat>, _ angles: ClosedRange<Double> = -90...90) {
        let start = Angle.degrees(angles.lowerBound), end = Angle.degrees(angles.upperBound)
        move(to: CGPoint(x: hub.x + radii.upperBound * cos(start.radians), y: hub.y + radii.upperBound * sin(start.radians)))
        addArc(center: hub, radius: radii.upperBound, startAngle: start, endAngle: end, clockwise: false)
        if radii.lowerBound > 0 {
            addArc(center: hub, radius: radii.lowerBound, startAngle: end, endAngle: start, clockwise: true)
        } else {
            addLine(to: hub)
        }
        closeSubpath()
    }
}
