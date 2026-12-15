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
            .sheet(item: $editing) { edit in
                SetEditSheet(index: edit.index, original: edit.set,
                             allowsBodyweight: bodyweightPossible(model.doc, model.settings, edit.name)) { set in
                    model.editSet(entry: edit.entry, edit.name, at: edit.index, to: set)
                }
                .environmentObject(model)
            }
            .sheet(item: $editor) { target in
                DayEditor(target: target)
                    .environmentObject(model)
            }
            .sensoryFeedback(.selection, trigger: selected)
            .confirmationDialog(deleting.map { "Delete \($0.dayName ?? "this workout")?" } ?? "",
                                isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                                titleVisibility: .visible) {
                Button("Delete workout", role: .destructive) {
                    if let day = deleting {
                        withAnimation(Theme.spring) { model.deleteWorkout(entry: day.entry) }
                    }
                    deleting = nil
                }
                Button("Cancel", role: .cancel) { deleting = nil }
            } message: {
                Text("Every set of it is removed from the log. A snapshot in Settings can bring it back.")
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

    private enum Mark { case empty, done, planned, suggested }

    private func mark(_ d: DayDate, _ byDate: [DayDate: [WorkoutDay]], today: DayDate) -> Mark {
        if byDate[d] != nil { return .done }
        guard d >= today else { return .empty }
        if plans.plan(on: d) != nil { return .planned }
        if let s = suggestions[d], !isRestDay(s) { return .suggested }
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
                .foregroundStyle(mark == .done ? Theme.onText : Theme.text)
                .frame(width: cellSize, height: cellSize)
                .background {
                    switch mark {
                    case .done: Circle().fill(Theme.text)
                    case .planned: Circle().stroke(Theme.text, lineWidth: 2)
                    case .suggested: Circle().stroke(Theme.text, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                    case .empty: EmptyView()
                    }
                }
                .overlay {
                    if isSelected { Circle().stroke(Theme.text, lineWidth: 2).padding(-4) }
                }
                .overlay(alignment: .bottom) {
                    // Today: a dot under the number, whatever else the day shows.
                    if isToday { Circle().fill(Theme.text).frame(width: 5, height: 5).offset(y: 8) }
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
                key(Circle().fill(Theme.text), "Done")
                if hasPlan { key(Circle().stroke(Theme.text, lineWidth: 2), "Planned") }
                if hasSuggestion {
                    key(Circle().stroke(Theme.text, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3])), "Suggested")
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
                    ForEach(day.exercises, id: \.key) { ex in
                        exerciseCard(ex.name, ex.sets, warmups: model.warmups(entry: day.entry, ex.name),
                                     warmupID: "\(day.entry)-\(ex.key)") { i in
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

    /// Tapping a day: a coming day (or today, unlogged) opens the plan sheet; a past day shows its workout, and
    /// tapping it again opens the editor (add to the workout, or fill in a missed day).
    private func tapped(_ d: DayDate, wasSelected: Bool, workouts: [WorkoutDay]) {
        let today = model.todayDate
        if d >= today && workouts.isEmpty {
            openPlan(d)
        } else if d < today && wasSelected {
            if let last = workouts.last {
                editor = DayEditorTarget(mode: .addTo(entry: last.entry), date: d,
                                         start: PlannedWorkout(date: d, dayName: last.dayName ?? "", exercises: []))
            } else {
                editor = DayEditorTarget(mode: .past, date: d, start: PlannedWorkout(date: d, dayName: "", exercises: []))
            }
        }
    }

    /// The plan sheet for a day: its plan, else the suggestion, else empty.
    private func openPlan(_ d: DayDate) {
        let start: PlannedWorkout
        if let planned = plans.plan(on: d) {
            start = planned
        } else if let suggestion = suggestions[d] {
            start = isRestDay(suggestion)
                ? PlannedWorkout(date: d, dayName: restDayName, exercises: [])
                : model.suggestedPlan(suggestion, on: d)
        } else {
            start = PlannedWorkout(date: d, dayName: "", exercises: [])
        }
        editor = DayEditorTarget(mode: .plan, date: d, start: start)
    }

    private func restBlock(_ label: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let label {
                Text(label).font(.footnote.weight(.bold)).textCase(.uppercase)
            }
            Text("Rest day").font(.title3.weight(.semibold)).fontDesign(.rounded)
            Text("Tap the day to change it.").font(.subheadline).foregroundStyle(.secondary)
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
                    exerciseCard(ex.name, ex.sets, hint: model.progressionHint(ex.name), onTap: nil)
                }
            }
        } else if let suggestion {
            if isRestDay(suggestion) {
                restBlock(nil)
            } else {
                let workout = model.suggestedPlan(suggestion, on: d)
                // The exercises are the last session of that day type, as it was done.
                Text(model.suggestionLabel(suggestion))
                    .font(.headline)
                ForEach(Array(workout.exercises.enumerated()), id: \.offset) { _, ex in
                    exerciseCard(ex.name, ex.sets, hint: model.progressionHint(ex.name), onTap: nil)
                }
                Text("Tap the day to change it.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        } else {
            if d != model.todayDate {
                Text("Nothing planned.")
                    .font(.headline)
            }
            Text("Tap the day to plan it.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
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
                              hint: ProgressionHint? = nil, onTap: ((Int) -> Void)?) -> some View {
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
            SetRows(sets: sets, units: model.prefs.units, onTap: onTap)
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
