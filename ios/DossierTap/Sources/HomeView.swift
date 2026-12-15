import DossierCore
import SwiftUI

/// Before a workout: what the app expects today to be (day, plan, options) and one dominant Start button.
/// After Finish: today's summary and a way back in.
struct HomeView: View {
    @EnvironmentObject private var model: AppModel
    @State private var naming = false
    @State private var newDay = ""
    @State private var namingSession = false
    @State private var sessionName = ""
    @State private var showSettings = false
    /// Train anyway was tapped on a rest day.
    @State private var trainAnyway = false
    @EnvironmentObject private var route: AppRoute
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.verticalSizeClass) private var vSize

    private var screen: ScreenSize { ScreenSize(horizontal: hSize, vertical: vSize) }

    var body: some View {
        content
            // Start the iCloud Drive mirror (once; it does nothing without the iCloud capability).
            .task { await CloudSync.shared.attach(model) }
    }

    /// One screen, no scrolling. Top to bottom: Today, then the day and its Start button (the point of the screen),
    /// the other days, and low down the small things: Recent, Effort and Settings. On a small phone everything
    /// tightens a little; a landscape phone has no room and scrolls.
    @ViewBuilder
    private var content: some View {
        GeometryReader { geo in
            let height = geo.size.height
            let tight = height < 640
            if height < 440 {
                ScrollView { stack(tight: true, minHeight: 0) }
            } else {
                stack(tight: tight, minHeight: height)
            }
        }
        .background(Theme.background)
        // No navigation title: the large "Today" in the content is the only one.
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showSettings) {
            SettingsScreen()
                .environmentObject(model)
        }
        .sensoryFeedback(.impact(weight: .light), trigger: showSettings) { _, new in new }
        .sensoryFeedback(.impact(weight: .light), trigger: model.apartment)
        .animation(Theme.spring, value: model.apartment)
        .alert("New day", isPresented: $naming) {
            TextField("Name", text: $newDay)
            Button("Start") {
                let day = newDay.trimmingCharacters(in: .whitespaces)
                if !day.isEmpty { withAnimation(Theme.spring) { model.start(day) } }
                newDay = ""
            }
            .disabled(newDay.trimmingCharacters(in: .whitespaces).isEmpty)
            Button("Cancel", role: .cancel) { newDay = "" }
        } message: {
            Text("Upper, Arms, Full body\u{2026}")
        }
        .alert("New session", isPresented: $namingSession) {
            TextField("Abs, Arms, Cardio\u{2026}", text: $sessionName)
            Button("Start") {
                let day = sessionName.trimmingCharacters(in: .whitespaces)
                if !day.isEmpty { withAnimation(Theme.spring) { model.startSession(day) } }
                sessionName = ""
            }
            Button("Cancel", role: .cancel) { sessionName = "" }
        } message: {
            Text("A separate workout, same day.")
        }
    }

    // MARK: Homepage

    private var homeHeader: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Today")
                .font(.largeTitle.bold())
                .fontDesign(.rounded)
            Text(model.now.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                .font(.headline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 4)
    }

    private func stack(tight: Bool, minHeight: CGFloat) -> some View {
        let resting = model.todayRest && !model.today.started && !trainAnyway
        return VStack(alignment: .leading, spacing: 0) {
            homeHeader
                .padding(.bottom, tight ? 6 : 12)
            hero(tight: tight, resting: resting)
            if !model.today.started && !resting {
                DaySelector(selectedKey: model.selectedChoice?.key ?? "", naming: $naming, margin: 0)
                    .padding(.top, tight ? 8 : 14)
            }
            Spacer(minLength: tight ? 10 : 16)
            recentRow(tight: tight)
            if !model.today.started && !resting {
                effortRow
                    .padding(.top, tight ? 8 : 14)
            }
            homeLinks
                .padding(.top, tight ? 2 : 6)
        }
        .padding(.horizontal, screen.margin)
        .padding(.top, tight ? 4 : 8)
        .padding(.bottom, tight ? 4 : 8)
        .frame(maxWidth: screen.columns ? 640 : .infinity, alignment: .leading)
        .frame(maxWidth: .infinity, minHeight: minHeight, maxHeight: minHeight == 0 ? nil : minHeight, alignment: .top)
    }

    /// The day and its Start button: the biggest thing on the screen. A rest day says so, with a quiet way to train
    /// anyway.
    @ViewBuilder
    private func hero(tight: Bool, resting: Bool) -> some View {
        let name = model.today.started ? (model.today.day ?? "Workout") : (model.selectedChoice?.name ?? "Workout")
        let count = model.today.started ? model.today.exercises.count : (model.selectedChoice.map { model.plan(for: $0).count } ?? 0)
        let detail: String = {
            if model.workoutFinished { return "Done \u{00B7} \(count == 1 ? "1 exercise" : "\(count) exercises")" }
            if model.today.started { return count == 1 ? "1 exercise logged" : "\(count) exercises logged" }
            return count == 1 ? "1 exercise" : "\(count) exercises"
        }()
        VStack(alignment: .leading, spacing: tight ? 4 : 8) {
            if resting {
                Text("Rest day")
                    .font(.system(size: tight ? 44 : 56, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text(nextTrainingLine)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Button("Train anyway") { withAnimation(Theme.spring) { trainAnyway = true } }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .buttonStyle(.plain)
                    .frame(minHeight: Theme.tap)
                    .padding(.top, tight ? 0 : 6)
            } else {
                Text(name)
                    .font(.system(size: tight ? 44 : 60, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text(detail)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.secondary)
                bottomAction
                    .padding(.top, tight ? 6 : 12)
            }
        }
        .padding(tight ? 16 : 22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.tile, in: Theme.squircleLarge)
    }

    /// "Back at it tomorrow: Pull": the next day on the schedule that is not a rest day.
    private var nextTrainingLine: String {
        let today = model.todayDate
        let upcoming = model.suggestedDayTypes(through: today.adding(days: 8))
        for offset in 1...8 {
            let day = today.adding(days: offset)
            if let name = upcoming[day], !isRestDay(name) {
                let when = offset == 1 ? "tomorrow" : day.date().formatted(.dateTime.weekday(.wide))
                return "Back at it \(when): \(name)"
            }
        }
        return "Take it easy today"
    }

    /// A slim row, low on the screen: the last three workouts, each a tap away from its page in History.
    private func recentRow(tight: Bool) -> some View {
        let days = Array(workoutDays(model.doc, model.settings, model.now).suffix(3).reversed())
        return VStack(alignment: .leading, spacing: 6) {
            Text("Recent")
                .font(.footnote.weight(.bold))
                .textCase(.uppercase)
            if days.isEmpty {
                Text("Nothing logged yet.")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            } else {
                HStack(spacing: 8) {
                    ForEach(days, id: \.entry) { day in
                        // Tap a workout to open it in History: every exercise and set, with fixes and Add exercise.
                        Button {
                            route.historyDay = day.date
                            route.tab = .history
                        } label: {
                            Text("\(day.dayName ?? "Workout") \(monthDay(day))")
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                .padding(.horizontal, 8)
                                .frame(maxWidth: .infinity, minHeight: Theme.tap)
                                .background(Theme.tile, in: Capsule())
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.fluid)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(day.dayName ?? "Workout"), \(monthDay(day)), \(day.exercises.count == 1 ? "1 exercise" : "\(day.exercises.count) exercises")")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityHint("Opens this workout in History")
                    }
                }
            }
        }
    }

    /// Effort: small and low, since it is rarely changed.
    private var effortRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Effort")
                .font(.footnote.weight(.bold))
                .textCase(.uppercase)
            OptionsGroup()
        }
    }

    private func monthDay(_ day: WorkoutDay) -> String {
        "\(day.month)/\(day.day)"
    }

    private var homeLinks: some View {
        Button("Settings") { showSettings = true }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity, minHeight: Theme.tap, alignment: .leading)
    }

    /// The one dominant element: Start (or, after Finish, a quiet Keep going). Unpadded; the caller places it.
    @ViewBuilder
    private var bottomAction: some View {
        VStack(spacing: 4) {
            if model.today.started && !model.workoutFinished {
                // Home in the middle of a workout: straight back to it.
                Button {
                    withAnimation(Theme.spring) { model.atHome = false }
                } label: {
                    Text("Back to workout")
                }
                .buttonStyle(.primary)
            } else if model.today.started {
                Button {
                    withAnimation(Theme.spring) { model.resume() }
                } label: {
                    Label("Keep going", systemImage: "arrow.uturn.backward")
                }
                .buttonStyle(.glassSquircle)
            } else if let selected = model.selectedChoice {
                Button {
                    withAnimation(Theme.spring) { model.start(selected.name) }
                } label: {
                    Text("Start \(selected.name)")
                }
                .buttonStyle(.primary)
            }
            if model.today.started {
                Button("+ session") { namingSession = true }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .buttonStyle(.plain)
                    .frame(minHeight: 44)
                    .accessibilityHint("Starts another workout today")
            }
        }
    }
}

extension Effort {
    var title: String {
        switch self {
        case .full: return "Full"
        case .maintain: return "Maintain"
        case .light: return "Light"
        }
    }
}

// MARK: - Day selector

/// The predicted day first (selected), the other days after it, then "+". Selecting only selects.
private struct DaySelector: View {
    @EnvironmentObject private var model: AppModel
    let selectedKey: String
    @Binding var naming: Bool
    var margin: CGFloat = Theme.margin

    var body: some View {
        ScrollView(.horizontal) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(model.choices, id: \.key) { choice in
                        Button(choice.name) {
                            withAnimation(Theme.spring) { model.selectDay(choice.key) }
                        }
                        .buttonStyle(DayChipStyle(selected: choice.key == selectedKey))
                        .accessibilityAddTraits(choice.key == selectedKey ? .isSelected : [])
                    }
                    Button {
                        naming = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .buttonStyle(GlassCapsuleStyle())
                    .accessibilityLabel("New day")
                }
            }
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .contentMargins(.horizontal, margin, for: .scrollContent)
        .sensoryFeedback(.selection, trigger: selectedKey)
    }
}

/// A day capsule: interactive glass; the selected one is tinted solid with a black label.
private struct DayChipStyle: ButtonStyle {
    let selected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .fontDesign(.rounded)
            .foregroundStyle(selected ? Theme.onText : Theme.text)
            .lineLimit(1)
            .padding(.horizontal, 18)
            .frame(minHeight: Theme.tap)
            .contentShape(Capsule())
            .glassEffect(.choice(selected: selected), in: Capsule())
    }
}

// MARK: - Plan

/// "Reads your mind": the day and where, how many exercises, and the first set of each, as the app predicts them.
private struct PlanCard: View {
    @EnvironmentObject private var model: AppModel
    let day: DayChoice
    let items: [PlanItem]
    let units: String

    private let shown = AppModel.planShown
    /// One plan row, 44 pt at the default text size.
    @ScaledMetric(relativeTo: .body) private var rowHeight: CGFloat = 44
    /// "N more" was tapped: the whole plan in a sheet.
    @State private var showAll = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.group) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(day.name)
                        .font(.title2.bold())
                        .fontDesign(.rounded)
                        .lineLimit(1)
                    if !items.isEmpty {
                        Text(items.count == 1 ? "1 exercise" : "\(items.count) exercises")
                            .font(.headline)
                    }
                }
                Spacer(minLength: 8)
                placeButton
            }
            if items.isEmpty {
                Text("Pick exercises as you go")
                    .font(.body.weight(.semibold))
                Spacer(minLength: 0)
            } else {
                // As many rows as the card has height for (about 44 pt each), the rest counted on the last line.
                GeometryReader { geo in
                    let fit = max(1, Int(geo.size.height / rowHeight))
                    let count = items.count
                    let rows = count <= fit && count <= shown ? count : max(1, min(shown, fit - 1))
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(items.prefix(rows)) { item in
                            planRow(item)
                                .frame(height: rowHeight)
                                .transition(.opacity)
                        }
                        if count > rows {
                            Button {
                                showAll = true
                            } label: {
                                HStack(spacing: 6) {
                                    Text("\(count - rows) more")
                                    Image(systemName: "chevron.right")
                                        .font(.footnote.weight(.bold))
                                        .accessibilityHidden(true)
                                }
                                .font(.body.weight(.semibold))
                                .frame(height: rowHeight, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.fluid)
                            .accessibilityHint("Shows the whole plan")
                        }
                    }
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                }
                .frame(maxHeight: .infinity)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.tile, in: Theme.squircle)
        .animation(Theme.spring, value: items.map(\.name))
        .sheet(isPresented: $showAll) {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(items) { item in
                            planRow(item)
                                .frame(minHeight: rowHeight)
                                .simultaneousGesture(TapGesture().onEnded { showAll = false })
                        }
                    }
                    .padding(.horizontal, Theme.margin)
                }
                .navigationTitle(day.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", systemImage: "xmark") { showAll = false }
                    }
                }
            }
            .presentationDetents([.medium, .large])
        }
    }

    /// A row is a button: tap it to start the day on that exercise instead of the first one.
    private func planRow(_ item: PlanItem) -> some View {
        Button {
            withAnimation(Theme.spring) { model.start(day.name, first: item.name) }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: Theme.group) {
                Text(item.name)
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 8)
                if let set = item.set, let weight = Format.weight(set, units: units) {
                    Text(weight)
                        .font(.body)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .layoutPriority(1)
                }
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.fluid)
        // "Rows, 185 lb".
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(planLabel(item))
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Starts \(day.name) with this exercise")
    }

    private func planLabel(_ item: PlanItem) -> String {
        guard let set = item.set, let weight = Format.weight(set, units: units) else { return item.name }
        return "\(item.name), \(weight)"
    }

    /// Where you train today: it changes the plan, so it lives here. Tap to switch.
    private var placeButton: some View {
        Button {
            withAnimation(Theme.spring) { model.setApartment(!model.apartment) }
        } label: {
            if model.apartment {
                Label("Apartment", systemImage: "house.fill")
            } else {
                Label("Gym", systemImage: "dumbbell.fill")
            }
        }
        .buttonStyle(GlassCapsuleStyle())
        .accessibilityLabel(model.apartment ? "Place: Apartment" : "Place: Gym")
        .accessibilityHint("Switches between the gym and the apartment gym")
    }
}

// MARK: - Last session

/// Two columns only: what the selected day was last time (its date, each exercise with its first set), filling the
/// height between the effort picker and Start. "First time doing Pull." when it was never done.
private struct LastSessionCard: View {
    let day: DayChoice
    let summary: LastSessionSummary?
    let units: String

    /// One row, 44 pt at the default text size.
    @ScaledMetric(relativeTo: .body) private var rowHeight: CGFloat = 44

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.group) {
            if let summary {
                HStack(alignment: .firstTextBaseline) {
                    Text("Last \(day.name)")
                        .font(.title3.bold())
                        .fontDesign(.rounded)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text(Format.date(summary.date))
                        .font(.headline)
                        .lineLimit(1)
                }
                GeometryReader { geo in
                    let fit = max(1, Int(geo.size.height / rowHeight))
                    let count = summary.items.count
                    let rows = count <= fit ? count : max(1, fit - 1)
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(summary.items.prefix(rows).enumerated()), id: \.offset) { _, item in
                            HStack(alignment: .firstTextBaseline, spacing: Theme.group) {
                                Text(item.name)
                                    .font(.body.weight(.semibold))
                                    .lineLimit(1)
                                Spacer(minLength: 8)
                                if let set = item.first {
                                    Text(Format.set(set, units: units))
                                        .font(.body)
                                        .monospacedDigit()
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.7)
                                        .layoutPriority(1)
                                }
                            }
                            .frame(height: rowHeight)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(label(item))
                        }
                        if count > rows {
                            Text("\(count - rows) more")
                                .font(.body.weight(.semibold))
                                .frame(height: rowHeight, alignment: .leading)
                        }
                    }
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                }
                .frame(maxHeight: .infinity)
            } else {
                Text("First time doing \(day.name).")
                    .font(.body.weight(.semibold))
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.tile, in: Theme.squircle)
    }

    private func label(_ item: LastSessionSummary.Item) -> String {
        guard let set = item.first else { return item.name }
        return "\(item.name), \(Format.set(set, units: units))"
    }
}

// MARK: - Options

/// Effort as the app's own choice bar, straight under the plan card: a box around one control only adds clutter.
private struct OptionsGroup: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.group) {
            // Only when the app chose the mode for you (a long break, a sport day): that is why it differs.
            if let reason = model.effortReason {
                Text(reason)
                    .font(.subheadline.weight(.semibold))
                    .transition(.opacity)
            }
            ChoiceBar(options: Effort.allCases.map { ($0.title, $0) }, selection: Binding(
                get: { model.effort },
                set: { new in withAnimation(Theme.spring) { model.chooseEffort(new) } }
            ))
            .frame(minHeight: Theme.tap)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(Theme.spring, value: model.effortReason)
    }
}

// MARK: - Finished

/// Shown after Finish: what today added up to. One card, or on a wide screen two: the summary and the exercises.
private struct FinishedCard: View {
    enum Part { case all, summary, list }

    @EnvironmentObject private var model: AppModel
    let part: Part
    /// The card is at least this tall, so it fills the screen.
    let minHeight: CGFloat
    /// The exercise held down: its row shows a trash button instead of the set count.
    @State private var revealed: String?
    /// The exercise whose trash button was tapped, waiting for "Yes".
    @State private var deleting: ExerciseRef?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.group) {
            if part != .list { summary }
            if part != .summary { exercises }
            if part != .list, let note = model.note {
                Text(note)
                    .font(.body)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .topLeading)
        .background(Theme.tile, in: Theme.squircle)
        // One element: "Push, done. 5 exercises, 17 sets. Bench 4 sets. ..." The list card keeps its rows.
        .accessibilityElement(children: part == .list ? .contain : .ignore)
        .accessibilityLabel(part == .list ? "" : summaryLabel)
        // The card is one element when it holds the list, so deleting is offered as its actions.
        .accessibilityActions {
            if part == .all {
                ForEach(model.orderedToday, id: \.key) { ex in
                    Button("Delete \(ex.name)") { deleting = ExerciseRef(name: ex.name, sets: ex.sets.count) }
                }
            }
        }
        .sheet(item: $deleting) { ref in
            DeleteExerciseSheet(name: ref.name, sets: ref.sets) {
                withAnimation(Theme.spring) {
                    model.deleteExercise(ref.name)
                    revealed = nil
                }
            }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: revealed) { _, new in new != nil }
    }

    @ViewBuilder
    private var summary: some View {
        HStack(spacing: Theme.group) {
            // Matches the finish reward: a small green disc with a white check. Only once it is finished.
            if model.workoutFinished {
                Circle()
                    .fill(Theme.reward)
                    .frame(width: 28, height: 28)
                    .overlay {
                        Image(systemName: "checkmark")
                            .font(.footnote.weight(.heavy))
                            .foregroundStyle(.white)
                    }
                    .accessibilityHidden(true)
            }
            Text(model.today.day ?? "Workout")
                .font(.title2.bold())
                .fontDesign(.rounded)
        }
        Text("\(countText(model.today.exercises.count, "exercise")) \u{00B7} \(countText(model.today.setCount, "set"))")
            .font(.headline)
    }

    @ViewBuilder
    private var exercises: some View {
        // Hold a row to show its trash button; tap the row again (or another) to hide it.
        ForEach(model.orderedToday, id: \.key) { ex in
            HStack(alignment: .center) {
                Text(ex.name).font(.body.weight(.semibold))
                Spacer(minLength: 8)
                if revealed == ex.key {
                    Button {
                        deleting = ExerciseRef(name: ex.name, sets: ex.sets.count)
                    } label: {
                        Image(systemName: "trash")
                            .foregroundStyle(.red)
                    }
                    .buttonStyle(GlassCircleStyle())
                    .accessibilityLabel("Delete \(ex.name)")
                    .transition(.scale.combined(with: .opacity))
                } else {
                    Text(Format.setCount(ex.sets.count))
                        .font(.body)
                        .monospacedDigit()
                        .lineLimit(1)
                        .transition(.opacity)
                }
            }
            .frame(minHeight: Theme.tap)
            .contentShape(Rectangle())
            .onTapGesture {
                if revealed != nil { withAnimation(Theme.spring) { revealed = nil } }
            }
            .onLongPressGesture(minimumDuration: 0.4) {
                withAnimation(Theme.spring) { revealed = ex.key }
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var summaryLabel: String {
        var parts = ["\(model.today.day ?? "Workout"), \(model.workoutFinished ? "done" : "in progress")",
                     "\(countText(model.today.exercises.count, "exercise")), \(countText(model.today.setCount, "set"))"]
        if part == .all {
            parts += model.orderedToday.map { "\($0.name), \(Format.setCount($0.sets.count))" }
        }
        if let note = model.note { parts.append("Note: \(note)") }
        return parts.joined(separator: ". ")
    }

    private func countText(_ n: Int, _ word: String) -> String { n == 1 ? "1 \(word)" : "\(n) \(word)s" }
}

struct Stat: View {
    let value: String
    let label: String
    /// The number behind `value`, so digits roll in the right direction.
    var number: Double?

    private var transition: ContentTransition {
        number.map { ContentTransition.numericText(value: $0) } ?? .numericText()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value)
                .font(.largeTitle.bold())
                .fontDesign(.rounded)
                .monospacedDigit()
                .contentTransition(transition)
            Text(label)
                .font(.footnote.weight(.semibold))
        }
    }
}

enum Format {
    /// "11/28" -> "Nov 28".
    static func date(_ md: String) -> String {
        let parts = md.split(separator: "/").compactMap { Int($0) }
        guard parts.count == 2, (1...12).contains(parts[0]) else { return md }
        return Calendar.current.shortMonthSymbols[parts[0] - 1] + " \(parts[1])"
    }

    static func weight(_ w: Weight?) -> String {
        switch w {
        case nil: return "BW"
        case .max: return "Max"
        case let .number(n): return jsNumber(n)
        }
    }

    /// "290 lb for 4 reps", "60 lb each for 10 reps", "Max for 6 reps", "10 reps", "315 lb for 1 rep".
    static func set(_ s: SetInput, units: String = "lb") -> String {
        let reps = s.reps == 1 ? "1 rep" : "\(s.reps) reps"
        switch s.weight {
        case nil: return reps
        case .max: return "Max for \(reps)"
        case let .number(n): return "\(jsNumber(n)) \(units)\(s.pair ? " each" : "") for \(reps)"
        }
    }

    /// Only the weight a set starts at, for Home: "185 lb", "35 lb each" for a pair, "Max"; nil for bodyweight.
    static func weight(_ s: SetInput, units: String = "lb") -> String? {
        switch s.weight {
        case nil: return nil
        case .max: return "Max"
        case let .number(n): return "\(jsNumber(n)) \(units)\(s.pair ? " each" : "")"
        }
    }

    private static let monthNames = ["January", "February", "March", "April", "May", "June", "July", "August",
                                     "September", "October", "November", "December"]

    /// "Dec 2" -> "December 2", for VoiceOver. Anything else comes back as it was.
    static func spokenDate(_ short: String) -> String {
        let parts = short.split(separator: " ", maxSplits: 1).map(String.init)
        guard parts.count == 2,
              let month = monthNames.first(where: { $0.lowercased().hasPrefix(parts[0].lowercased()) && parts[0].count == 3 })
        else { return short }
        return "\(month) \(parts[1])"
    }

    /// "↑ 18 since Sep" -> "up 18 since Sep", for VoiceOver.
    static func spokenChange(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{2191} ", with: "up ").replacingOccurrences(of: "\u{2193} ", with: "down ")
    }

    /// "3 sets".
    static func setCount(_ n: Int) -> String { n == 1 ? "1 set" : "\(n) sets" }
}
