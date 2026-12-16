import DossierCore
import SwiftUI

/// The calendar: past workouts, today, and the next two years for planning. Days with a workout are filled; a
/// planned day has a ring; a day the log's rhythm suggests has a dashed ring. Every day can be tapped:
///
/// - A past workout: every exercise and set (tap a set to fix it), and Add exercise.
/// - A past day with nothing logged: "Nothing logged." and Add workout, to fill in a day that was missed.
/// - Today with nothing yet: "Nothing yet today.", then today's plan or suggestion.
/// - A coming day: its plan, or the suggested workout (save it as is, or edit it first), or Plan workout.
struct HistoryScreen: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var route: AppRoute
    @ObservedObject private var plans = PlanStore.shared
    @State private var year = 0
    @State private var month = 0
    @State private var selected: DayDate?
    @State private var editing: PastEdit?
    @State private var editor: DayEditorTarget?
    /// The day whose plan card is open.
    @State private var planTarget: PlanTarget?
    /// The rhythm's suggested day types for the next two years, worked out when the log or split changes.
    @State private var suggestions: [DayDate: String] = [:]
    /// A workout whose Delete was tapped, waiting for the confirm.
    @State private var deleting: WorkoutDay?
    /// "entry-key" of the exercises whose warm-ups are expanded.
    @State private var openWarmups: Set<String> = []
    /// One calendar day: 38 pt at the default text size, never under the 44 pt tap height with its padding.
    @ScaledMetric(relativeTo: .body) private var cellSize: CGFloat = 38

    private let calendar = Calendar.current
    /// How far ahead the calendar goes.
    static let monthsAhead = 24

    var body: some View {
        let days = model.history
        var byDate: [DayDate: [WorkoutDay]] = [:]
        for d in days { byDate[d.date, default: []].append(d) }
        let today = model.todayDate
        return NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.section) {
                    VStack(spacing: Theme.group) {
                        monthHeader(days)
                        grid(byDate, today: today)
                        legend(today: today)
                    }
                    .padding(16)
                    .background(Theme.tile, in: Theme.squircle)
                    .simultaneousGesture(swipe)
                    if let selected {
                        detail(selected, workouts: byDate[selected] ?? [], today: today)
                            .id(selected)
                            .transition(.opacity)
                    }
                }
                .padding(.horizontal, Theme.margin)
                .padding(.top, 8)
                .padding(.bottom, Theme.section)
            }
            // No scroll bar: the page is short and the indicator only got in the way of the calendar.
            .scrollIndicators(.hidden)
            .background(Theme.background)
            .navigationTitle("History")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                if !onToday(today) {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Today") { goToday() }
                    }
                }
            }
            .onAppear {
                start(today)
                openRequestedDay()
                refreshSuggestions()
            }
            .onChange(of: route.historyDay) { _, _ in openRequestedDay() }
            .onChange(of: model.text) { _, _ in refreshSuggestions() }
            .onChange(of: model.prefs.split) { _, _ in refreshSuggestions() }
            .onChange(of: model.prefs.customSplit) { _, _ in refreshSuggestions() }
            .onChange(of: model.prefs.schedule) { _, _ in refreshSuggestions() }
            .onChange(of: plans.plans) { _, _ in refreshSuggestions() }
            .cardCover(item: $editing) { edit in
                SetEditSheet(index: edit.index, original: edit.set,
                             allowsBodyweight: bodyweightPossible(model.doc, model.settings, edit.name)) { set in
                    model.editSet(entry: edit.entry, edit.name, at: edit.index, to: set)
                }
                .environmentObject(model)
            }
            .cardCover(item: $editor, tall: true) { target in
                DayEditor(target: target)
                    .environmentObject(model)
            }
            .sensoryFeedback(.selection, trigger: selected)
            .planCard($planTarget)
            // The tab bar hides while the plan card is open, so the card and its dim cover the whole screen.
            .toolbar(planTarget == nil ? .visible : .hidden, for: .tabBar)
            .cardCover(isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
                ConfirmCard(title: deleting.map { "Delete \($0.dayName ?? "this workout")?" } ?? "Delete this workout?",
                            message: "Every set is removed from the log. A backup in Settings can bring it back.",
                            confirmTitle: "Delete workout", confirm: {
                    if let day = deleting {
                        withAnimation(Theme.spring) { model.deleteWorkout(entry: day.entry) }
                    }
                    deleting = nil
                }, cancel: { deleting = nil })
            }
        }
    }

    /// Opens on this month with today selected.
    private func start(_ today: DayDate) {
        guard year == 0 else { return }
        year = today.year
        month = today.month
        selected = today
    }

    /// Home's Recent list asked for a day: show its month with that day selected.
    private func openRequestedDay() {
        guard let day = route.historyDay else { return }
        route.historyDay = nil
        year = day.year
        month = day.month
        selected = day
    }

    private func onToday(_ today: DayDate) -> Bool {
        year == today.year && month == today.month && selected == today
    }

    private func goToday() {
        let today = model.todayDate
        withAnimation(Theme.snappy) {
            year = today.year
            month = today.month
            selected = today
        }
    }

    private func refreshSuggestions() {
        let end = model.todayDate.date(calendar)
        let last = calendar.date(byAdding: .month, value: Self.monthsAhead + 1, to: end) ?? end
        suggestions = model.suggestedDayTypes(through: DayDate(last, calendar: calendar))
    }

    // MARK: Month

    private var monthIndex: Int { year * 12 + (month - 1) }

    /// From the first logged month (or this one) to two years from now.
    private func bounds(_ days: [WorkoutDay]) -> ClosedRange<Int> {
        let now = model.todayDate
        let current = now.year * 12 + (now.month - 1)
        let first = days.first.map { $0.year * 12 + ($0.month - 1) } ?? current
        return min(first, current)...(current + Self.monthsAhead)
    }

    private func monthHeader(_ days: [WorkoutDay]) -> some View {
        let range = bounds(days)
        return HStack {
            Button { move(-1, range) } label: { Image(systemName: "chevron.left") }
                .buttonStyle(GlassCircleStyle())
                .disabled(monthIndex <= range.lowerBound)
                .accessibilityLabel("Previous month")
            Spacer()
            Text(monthTitle)
                .font(.title3.weight(.bold))
                .fontDesign(.rounded)
                .contentTransition(.numericText())
            Spacer()
            Button { move(1, range) } label: { Image(systemName: "chevron.right") }
                .buttonStyle(GlassCircleStyle())
                .disabled(monthIndex >= range.upperBound)
                .accessibilityLabel("Next month")
        }
    }

    private var monthTitle: String {
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: 1)) else { return "" }
        return date.formatted(.dateTime.month(.wide).year())
    }

    private func move(_ by: Int, _ range: ClosedRange<Int>) {
        let index = monthIndex + by
        guard range.contains(index) else { return }
        withAnimation(Theme.snappy) {
            year = index / 12
            month = index % 12 + 1
        }
    }

    /// A sideways swipe on the calendar turns the month. Simultaneous, so it never steals the page's scroll.
    private var swipe: some Gesture {
        DragGesture(minimumDistance: 30)
            .onEnded { v in
                let dx = v.translation.width
                guard abs(dx) > 60, abs(dx) > abs(v.translation.height) * 1.5 else { return }
                move(dx < 0 ? 1 : -1, bounds(model.history))
            }
    }

    // MARK: Grid

    private enum Mark { case empty, done, planned, suggested, rest }

    private func mark(_ d: DayDate, _ byDate: [DayDate: [WorkoutDay]], today: DayDate) -> Mark {
        if byDate[d] != nil { return .done }
        guard d >= today else { return .empty }
        if plans.plan(on: d) != nil { return .planned }
        if let s = suggestions[d] { return isRestDay(s) ? .rest : .suggested }
        return .empty
    }

    private func grid(_ byDate: [DayDate: [WorkoutDay]], today: DayDate) -> some View {
        let first = calendar.date(from: DateComponents(year: year, month: month, day: 1)) ?? model.now
        let count = calendar.range(of: .day, in: .month, for: first)?.count ?? 30
        let lead = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let ordered = Array(symbols[(calendar.firstWeekday - 1)...] + symbols[..<(calendar.firstWeekday - 1)])
        let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)

        // Blank cells before the 1st, then the days: one list, so every cell has its own id.
        let cells: [Int?] = Array(repeating: nil, count: lead) + Array(1...count)

        return VStack(spacing: 6) {
            HStack(spacing: 4) {
                ForEach(Array(ordered.enumerated()), id: \.offset) { _, s in
                    Text(s)
                        .font(.footnote.weight(.bold))
                        .frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(cells.indices, id: \.self) { cell in
                    if let day = cells[cell] {
                        let d = DayDate(year: year, month: month, day: day)
                        cellView(d, mark: mark(d, byDate, today: today), isToday: d == today,
                                 isSelected: d == selected, workouts: byDate[d] ?? [])
                    } else {
                        Color.clear.frame(height: max(Theme.tap, cellSize + 6))
                    }
                }
            }
        }
    }

    private func cellView(_ d: DayDate, mark: Mark, isToday: Bool, isSelected: Bool,
                          workouts: [WorkoutDay]) -> some View {
        Button {
            let wasSelected = selected == d
            withAnimation(Theme.snappy) { selected = d }
            tapped(d, wasSelected: wasSelected, workouts: workouts)
        } label: {
            Text("\(d.day)")
                .font(.body.weight(mark == .empty && !isToday ? .regular : .bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(isSelected ? Theme.onText : (isToday ? Color.white : ((mark == .rest || mark == .empty) ? Color.secondary : Theme.text)))
                .frame(width: cellSize, height: cellSize)
                .background {
                    if isSelected {
                        Circle().fill(Theme.text)
                    } else if isToday {
                        Circle().fill(Theme.accent)
                    } else {
                        switch mark {
                        case .planned, .suggested: Circle().stroke(Color.secondary.opacity(0.6), lineWidth: 1.5)
                        case .done, .rest, .empty: EmptyView()
                        }
                    }
                }
                .overlay {
                    // Today: a ring, whatever else the day shows.
                    if isToday && !isSelected { Circle().stroke(Theme.accent, lineWidth: 1.5).padding(-3) }
                }
                .overlay(alignment: .bottom) {
                    // A logged day: a small check under the number.
                    if mark == .done {
                        Image(systemName: "checkmark")
                            .font(.system(size: 7, weight: .bold))
                            .foregroundStyle(isSelected ? Theme.onText : (isToday ? Color.white : Theme.text))
                            .offset(y: 3)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: max(Theme.tap, cellSize + 6))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(dayLabel(d, mark: mark, isToday: isToday, workouts: workouts))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func dayLabel(_ d: DayDate, mark: Mark, isToday: Bool, workouts: [WorkoutDay]) -> String {
        var parts = [d.date(calendar).formatted(.dateTime.month(.wide).day())]
        if isToday { parts.append("Today") }
        switch mark {
        case .done:
            let w = workouts.last
            let sets = workouts.reduce(0) { $0 + $1.exercises.reduce(0) { $0 + $1.sets.count } }
            parts += [w?.dayName ?? "Workout", Format.setCount(sets)]
        case .planned: parts.append("Planned, \(plans.plan(on: d)?.dayName ?? "workout")")
        case .suggested: parts.append("Suggested, \(suggestions[d] ?? "workout")")
        case .rest: parts.append("Rest day")
        case .empty: if d >= model.todayDate, let s = suggestions[d], isRestDay(s) { parts.append("Rest day") }
        }
        return parts.joined(separator: ", ")
    }

    /// What the rings mean, shown only in a month that has a planned or suggested day.
    @ViewBuilder
    private func legend(today: DayDate) -> some View {
        let inMonth: (DayDate) -> Bool = { $0.year == year && $0.month == month && $0 >= today }
        let hasPlan = plans.plans.keys.contains(where: inMonth)
        let hasSuggestion = suggestions.contains { inMonth($0.key) && !isRestDay($0.value) }
        if hasPlan || hasSuggestion {
            HStack(spacing: 16) {
                key(Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)), "Done")
                if hasPlan { key(Circle().stroke(Color.secondary.opacity(0.6), lineWidth: 1.5), "Planned") }
                if hasSuggestion {
                    key(Circle().stroke(Color.secondary.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3])), "Suggested")
                }
            }
            .font(.footnote.weight(.semibold))
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
        }
    }

    private func key(_ shape: some View, _ label: String) -> some View {
        HStack(spacing: 6) {
            shape.frame(width: 12, height: 12)
            Text(label)
        }
    }

    // MARK: Detail

    @ViewBuilder
    private func detail(_ d: DayDate, workouts: [WorkoutDay], today: DayDate) -> some View {
        let planned = d >= today ? plans.plan(on: d) : nil
        let suggestion = d >= today && planned == nil ? suggestions[d] : nil
        let rawTitle = workouts.last?.dayName ?? planned?.dayName ?? suggestion
        let title = isRestDay(rawTitle) ? "Rest day" : rawTitle
        VStack(alignment: .leading, spacing: Theme.group) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title ?? (d == today ? "Today" : d.date(calendar).formatted(.dateTime.weekday(.wide))))
                        .font(.title2.bold())
                        .fontDesign(.rounded)
                    Text(d.date(calendar).formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                        .font(.subheadline.weight(.semibold))
                }
                Spacer(minLength: 8)
                if workouts.count == 1, let only = workouts.first {
                    deleteButton(only)
                } else if d >= today && workouts.isEmpty {
                    planButton(d, hasPlan: planned != nil)
                }
            }
            if !workouts.isEmpty {
                ForEach(workouts, id: \.entry) { day in
                    // More than one workout on the date: each gets its own name and Delete.
                    if workouts.count > 1 {
                        HStack {
                            Text(day.dayName ?? "Workout").font(.headline)
                            Spacer(minLength: 8)
                            deleteButton(day)
                        }
                    }
                    ForEach(Array(model.cardio(on: day.entry).enumerated()), id: \.offset) { _, bout in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(bout.name).font(.headline)
                            Text(bout.summary)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.mid)
                        }
                        .padding(20)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.tile, in: Theme.squircle)
                    }
                    ForEach(day.exercises, id: \.key) { ex in
                        exerciseCard(ex.name, ex.sets, warmups: model.warmups(entry: day.entry, ex.name),
                                     warmupID: "\(day.entry)-\(ex.key)",
                                     record: model.recordIndex(entry: day.entry, ex.name)) { i in
                            editing = PastEdit(entry: day.entry, name: ex.name, index: i, set: ex.sets[i])
                        }
                    }
                }
                if d < today, let last = workouts.last {
                    Button("Add exercise", systemImage: "plus") {
                        editor = DayEditorTarget(mode: .addTo(entry: last.entry), date: d,
                                                 start: PlannedWorkout(date: d, dayName: last.dayName ?? "", exercises: []))
                    }
                    .buttonStyle(.glassSquircle)
                }
            } else if d < today {
                Text("Nothing logged.")
                    .font(.headline)
                Button("Add workout", systemImage: "plus") {
                    editor = DayEditorTarget(mode: .past, date: d,
                                             start: PlannedWorkout(date: d, dayName: "", exercises: []))
                }
                .buttonStyle(.glassSquircle)
            } else {
                if d == today {
                    Text("Nothing yet today.")
                        .font(.headline)
                }
                upcoming(d, planned: planned, suggestion: suggestion)
            }
        }
    }

    /// Tapping a day only selects it: the info below the calendar shows it. Planning goes through the Plan day button.
    private func tapped(_ d: DayDate, wasSelected: Bool, workouts: [WorkoutDay]) {}

    private func restBlock(_ label: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let label {
                Text(label).font(.footnote.weight(.bold)).textCase(.uppercase)
            }
            Text("Rest day").font(.title3.weight(.semibold)).fontDesign(.rounded)
                    }
    }

    /// A coming day (or today before starting): its plan or the suggestion. Tap the day to change it.
    @ViewBuilder
    private func upcoming(_ d: DayDate, planned: PlannedWorkout?, suggestion: String?) -> some View {
        if let planned {
            if planned.isRest {
                restBlock("Planned")
            } else {
                planHeader("Planned", note: d == model.todayDate ? "Start it from Today." : nil)
                ForEach(Array(planned.exercises.enumerated()), id: \.offset) { _, ex in
                    exerciseCard(ex.name, ex.sets, onTap: nil)
                }
            }
        } else if let suggestion {
            if isRestDay(suggestion) {
                restBlock(nil)
            } else {
                let workout = model.suggestedPlan(suggestion, on: d)
                let basis = model.suggestionLabel(suggestion)
                if !basis.isEmpty {
                    Text(basis)
                        .font(.headline)
                }
                ForEach(Array(workout.exercises.enumerated()), id: \.offset) { _, ex in
                    exerciseCard(ex.name, ex.sets, onTap: nil)
                }
            }
        } else {
            if d != model.todayDate {
                Text("Nothing planned.")
                    .font(.headline)
            }
        }
    }

    /// "Plan day" ("Change plan" once the day has a plan of its own), to the right of the day's title.
    private func planButton(_ d: DayDate, hasPlan: Bool) -> some View {
        Button(hasPlan ? "Change plan" : "Plan day") { planTarget = PlanTarget(date: d) }
            .buttonStyle(GlassCapsuleStyle())
            .frame(minHeight: Theme.tap)
    }

    private func deleteButton(_ day: WorkoutDay) -> some View {
        Button {
            deleting = day
        } label: {
            Image(systemName: "trash")
        }
        .buttonStyle(GlassCircleStyle())
        .accessibilityLabel("Delete \(day.dayName ?? "workout")")
    }

    private func planHeader(_ label: String, note: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.footnote.weight(.bold))
                .textCase(.uppercase)
            if let note {
                Text(note).font(.subheadline)
            }
        }
    }

    /// One exercise and its sets. Its warm-ups, if any, stay hidden behind "N warm-ups" until tapped.
    private func exerciseCard(_ name: String, _ sets: [SetInput], warmups: [SetInput] = [], warmupID: String = "",
                              hint: ProgressionHint? = nil, record: Int? = nil, onTap: ((Int) -> Void)?) -> some View {
        let open = openWarmups.contains(warmupID)
        return VStack(alignment: .leading, spacing: Theme.group) {
            HStack {
                Text(properName(name)).font(.headline)
                Spacer(minLength: 8)
                if !warmups.isEmpty {
                    Button {
                        withAnimation(Theme.snappy) {
                            if open { openWarmups.remove(warmupID) } else { openWarmups.insert(warmupID) }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(warmups.count == 1 ? "1 warm-up" : "\(warmups.count) warm-ups")
                            Image(systemName: "chevron.down")
                                .font(.caption.weight(.bold))
                                .rotationEffect(.degrees(open ? 180 : 0))
                                .accessibilityHidden(true)
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: Theme.tap)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.fluid)
                    .accessibilityValue(open ? "Shown" : "Hidden")
                }
            }
            if let hint {
                // The last performance and a gentle next step, not a target.
                VStack(alignment: .leading, spacing: 2) {
                    Text(hint.lastText).font(.subheadline.weight(.semibold))
                    Text(hint.tryText).font(.footnote).foregroundStyle(.secondary)
                }
            }
            if open {
                SetRows(sets: warmups, units: model.prefs.units)
            }
            SetRows(sets: sets, units: model.prefs.units, onTap: onTap, recordIndex: record)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.tile, in: Theme.squircle)
    }
}

/// A set in a past workout, tapped to fix.
private struct PastEdit: Identifiable {
    let entry: Int
    let name: String
    let index: Int
    let set: SetInput
    var id: String { "\(entry)-\(name)-\(index)" }
}

// MARK: - Plan card

/// A day whose plan card is open.
struct PlanTarget: Identifiable {
    let date: DayDate
    /// The day type on screen when the card opens, if a swipe has not been saved yet.
    var dayName: String? = nil
    var id: String { date.logText }
}

extension View {
    /// The plan card over this screen: the app's own card, sliding up over a dimmed background.
    func planCard(_ target: Binding<PlanTarget?>) -> some View {
        modifier(PlanCardPresenter(target: target))
    }
}

private struct PlanCardPresenter: ViewModifier {
    @Binding var target: PlanTarget?
    @EnvironmentObject private var model: AppModel

    func body(content: Content) -> some View {
        // A full-screen cover sits above the tab bar, so the bar is neither seen nor tapped while the card is open.
        content.fullScreenCover(item: $target) { target in
            CardStage(onDismiss: close) {
                PlanDayCard(date: target.date, preferName: target.dayName, close: close)
                    .environmentObject(model)
            }
        }
    }

    private func close() {
        withAnimation(Theme.spring) { target = nil }
    }
}

/// Plan a coming day: the date, the day types (the suggestion pre-selected) as chips, that type's exercises with
/// their targets, and one big Plan button. Rest is a chip too.
struct PlanDayCard: View {
    let date: DayDate
    var preferName: String? = nil
    let close: () -> Void
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var plans = PlanStore.shared
    /// The chosen day type ("" when nothing is suggested yet).
    @State private var chosen = ""
    @State private var loaded = false
    @State private var drag: CGFloat = 0
    /// The exercises as edited in the card, for the chosen day type.
    @State private var items: [PlannedExercise] = []
    /// The row open for editing; one at a time.
    @State private var openRow: Int?
    /// The exercise picker is showing over the card.
    @State private var picking = false

    private var types: [String] {
        var names = model.choices.map(\.name)
        for usual in ["Push", "Pull", "Legs"] where !names.contains(where: { normalizeDay($0).key == normalizeDay(usual).key }) {
            names.append(usual)
        }
        return names + [restDayName]
    }

    private var resting: Bool { isRestDay(chosen) }

    private var workout: PlannedWorkout? {
        guard !chosen.isEmpty, !resting else { return nil }
        if let plan = plans.plan(on: date), !plan.isRest, normalizeDay(plan.dayName).key == normalizeDay(chosen).key { return plan }
        return model.suggestedPlan(chosen, on: date)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let preferName, !preferName.isEmpty, preferName != "Nothing" {
            chosen = preferName
        } else {
            switch model.dayContents(date) {
            case let .workout(plan, _): chosen = plan.dayName
            case .rest: chosen = restDayName
            default: chosen = ""
            }
        }
        reloadItems()
    }

    /// The exercises of the chosen day type: the day's own plan when it is that type, else the suggestion.
    private func reloadItems() {
        openRow = nil
        items = workout?.exercises ?? []
    }


    private func changeSetWeight(_ i: Int, _ j: Int, by direction: Double) {
        guard items.indices.contains(i), items[i].sets.indices.contains(j) else { return }
        let current: Double = { if case let .number(w)? = items[i].sets[j].weight { return w } else { return 0 } }()
        let next = max(0, current + direction * model.step)
        items[i].sets[j].weight = next > 0 ? .number(next) : nil
    }

    private func changeSetReps(_ i: Int, _ j: Int, by direction: Int) {
        guard items.indices.contains(i), items[i].sets.indices.contains(j) else { return }
        items[i].sets[j].reps = max(1, items[i].sets[j].reps + direction)
    }

    private func addSet(_ i: Int) {
        guard items.indices.contains(i), items[i].sets.count < 10 else { return }
        let last = items[i].sets.last ?? SetInput(weight: nil, reps: 8)
        withAnimation(Theme.snappy) { items[i].sets.append(last) }
    }

    private func removeSet(_ i: Int, _ j: Int) {
        guard items.indices.contains(i), items[i].sets.indices.contains(j) else { return }
        withAnimation(Theme.snappy) {
            items[i].sets.remove(at: j)
            if items[i].sets.isEmpty {
                items.remove(at: i)
                openRow = nil
            }
        }
    }

    private func addExercise(_ name: String) {
        items.append(PlannedExercise(name: name, sets: model.suggestedSets(name)))
        withAnimation(Theme.snappy) { picking = false }
    }

    /// A 44 pt minus or plus button.
    private func stepButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .frame(width: Theme.tap, height: Theme.tap)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    /// One planned set: its number, weight - value +, reps - value +, and a small remove.
    private func setLine(_ i: Int, _ j: Int) -> some View {
        let set = items[i].sets[j]
        let weight = Format.weight(set, units: model.prefs.units) ?? "BW"
        return HStack(spacing: 0) {
            Text("\(j + 1)")
                .font(.system(size: 13, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(Theme.text)
                .frame(width: 24, height: 24)
                .background(Theme.text.opacity(0.12), in: Circle())
            stepButton("minus", label: "Less weight, set \(j + 1)") { changeSetWeight(i, j, by: -1) }
            Text(weight)
                .font(.system(size: 16, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(minWidth: 58)
            stepButton("plus", label: "More weight, set \(j + 1)") { changeSetWeight(i, j, by: 1) }
            Spacer(minLength: 4)
            stepButton("minus", label: "Less reps, set \(j + 1)") { changeSetReps(i, j, by: -1) }
            Text("\(set.reps)")
                .font(.system(size: 16, weight: .semibold))
                .monospacedDigit()
                .frame(minWidth: 26)
            stepButton("plus", label: "More reps, set \(j + 1)") { changeSetReps(i, j, by: 1) }
            Button { removeSet(i, j) } label: {
                Image(systemName: "minus.circle")
                    .font(.system(size: 17))
                    .foregroundStyle(.secondary)
                    .frame(width: Theme.tap, height: Theme.tap)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove set \(j + 1)")
        }
        .frame(minHeight: Theme.tap)
    }

    private func editor(_ i: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(items[i].sets.indices, id: \.self) { j in setLine(i, j) }
            HStack {
                Button { addSet(i) } label: {
                    Text("+ Add set")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(minHeight: Theme.tap)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Spacer(minLength: 8)
                Button("Remove exercise") {
                    withAnimation(Theme.snappy) {
                        items.remove(at: i)
                        openRow = nil
                    }
                }
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.secondary)
                .buttonStyle(.plain)
                .frame(minHeight: Theme.tap)
            }
        }
        .padding(.bottom, 4)
    }

    private func exerciseRow(_ i: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(Theme.snappy) { openRow = openRow == i ? nil : i }
            } label: {
                HStack(alignment: .firstTextBaseline) {
                    Text(items[i].name)
                        .font(.body.weight(.semibold))
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Image(systemName: openRow == i ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Theme.mid)
                    Text(target(items[i].sets))
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(openRow == i ? "Closes editing" : "Edits weight, reps and sets")
            if openRow == i { editor(i) }
        }
    }

    private var addRow: some View {
        Button {
            // On a rest day, adding an exercise turns it into a workout.
            if resting { chosen = "Workout" }
            withAnimation(Theme.snappy) { picking = true }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "plus").font(.system(size: 13, weight: .bold))
                Text("Add exercise")
            }
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Your exercises, in the card itself: tap one to add it to the day.
    private var pickerList: some View {
        let have = Set(items.map { model.key($0.name) })
        var names: [String] = []
        for n in model.next + model.allNames where !have.contains(model.key(n)) && !names.contains(where: { model.key($0) == model.key(n) }) {
            names.append(n)
        }
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Add exercise")
                    .font(.system(size: 17, weight: .semibold))
                Spacer(minLength: 8)
                Button("Done") { withAnimation(Theme.snappy) { picking = false } }
                    .font(.system(size: 15, weight: .semibold))
                    .buttonStyle(.plain)
                    .frame(minHeight: Theme.tap)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(names, id: \.self) { name in
                        Button { addExercise(name) } label: {
                            Text(name)
                                .font(.system(size: 17))
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
        .frame(height: 300)
    }

    private func planStart() -> PlannedWorkout {
        if resting { return PlannedWorkout(date: date, dayName: restDayName, exercises: []) }
        return PlannedWorkout(date: date, dayName: chosen, exercises: items.filter { !$0.sets.isEmpty })
    }

    private func save() {
        guard !chosen.isEmpty else { return }
        model.savePlan(planStart())
        Haptics.lightTap()
        close()
    }

    /// The collapsed row's summary: "185-210 lb . 3 sets", or "210 lb x 2 . 2 sets" when all sets match.
    private func target(_ sets: [SetInput]) -> String {
        plannedSetsSummary(sets, units: model.prefs.units)
    }

    private var subtitle: String {
        if resting { return "Rest day" }
        guard !chosen.isEmpty else { return "Pick a day type" }
        if let plan = plans.plan(on: date), !plan.isRest, normalizeDay(plan.dayName).key == normalizeDay(chosen).key { return "Planned" }
        let basis = model.suggestionLabel(chosen)
        return basis.isEmpty ? "Suggested" : basis
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(date.date().formatted(.dateTime.weekday(.wide).month(.wide).day()))
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.text)
                    Text(resting ? "Rest" : (chosen.isEmpty ? "Plan" : chosen))
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text(subtitle)
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Button { close() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: Theme.tap, height: Theme.tap)
                        .background(Theme.tile, in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }
            ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(types, id: \.self) { name in
                        let on = !chosen.isEmpty && normalizeDay(chosen).key == normalizeDay(name).key
                        Button(name) {
                            withAnimation(Theme.snappy) { chosen = name }
                            reloadItems()
                        }
                            .font(.system(size: 15, weight: .semibold))
                            .fontDesign(.rounded)
                            .foregroundStyle(on ? Theme.onText : Theme.text)
                            .padding(.horizontal, 16)
                            .frame(minHeight: Theme.tap)
                            .glassEffect(.choice(selected: on), in: Capsule())
                    }
                }
                .padding(.vertical, 2)
            }
            // The cut-off chip fades out at the trailing edge, so the row reads as scrollable.
            .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.88), .init(color: .clear, location: 1)], startPoint: .leading, endPoint: .trailing))
            .onAppear {
                guard !chosen.isEmpty, let match = types.first(where: { normalizeDay($0).key == normalizeDay(chosen).key }) else { return }
                DispatchQueue.main.async { proxy.scrollTo(match, anchor: .center) }
            }
            }
            .padding(.top, 16)
            Group {
                if resting {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Rest day.")
                            .font(.system(size: 17, weight: .semibold))
                        addRow
                    }
                    .padding(.top, 8)
                } else if picking {
                    pickerList
                } else if !items.isEmpty || !chosen.isEmpty {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(items.indices, id: \.self) { i in exerciseRow(i) }
                            addRow
                        }
                    }
                    .scrollIndicators(.hidden)
                    .frame(height: min(CGFloat(items.count) * 44 + 44 + (openRow == nil ? 0 : 190), 340))
                } else {
                    Text(chosen.isEmpty ? "Pick a day type above." : "No exercises yet.")
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                        .padding(.top, 8)
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .padding(.top, 12)
            .padding(.bottom, 8)
            if plans.plan(on: date) != nil {
                Button("Remove plan") {
                    model.removePlan(on: date)
                    close()
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.mid)
                .frame(maxWidth: .infinity, minHeight: Theme.tap)
            }
            Button(action: save) {
                Text(plans.plan(on: date) != nil ? "Save" : (resting ? "Plan rest day" : "Plan"))
                    .font(.system(size: 17, weight: .semibold))
                    .fontDesign(.rounded)
                    .foregroundStyle(Theme.onText)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(Theme.text, in: RoundedRectangle(cornerRadius: Theme.radiusButton, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(chosen.isEmpty)
            .opacity(chosen.isEmpty ? 0.4 : 1)
            .padding(.top, 4)
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: 36, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 36, style: .continuous).strokeBorder(Color.secondary.opacity(0.25), lineWidth: 1) }
        .padding(.horizontal, 8)
        .padding(.bottom, 8)
        .offset(y: max(0, drag))
        .gesture(
            DragGesture()
                .onChanged { v in drag = v.translation.height }
                .onEnded { v in
                    if v.translation.height > 90 { close() }
                    withAnimation(Theme.snappy) { drag = 0 }
                }
        )
        .onAppear(perform: load)
    }
}
