import DossierCore
import SwiftUI

/// Set, change or remove the goal for one exercise, all in the app's own controls: what counts (an estimated max
/// or the real set on the bar), the weight and reps with − and +, and the date from quick picks or a month grid.
struct GoalSheet: View {
    let key: String
    let name: String
    /// The exercise's sessions (estimated 1RM points), to start the numbers from.
    let points: [ProgressPoint]
    /// The same with the sessions at Max in them, and those without weight: what a goal in reps goes by.
    let charted: [ProgressPoint]
    let bodyweight: [ProgressPoint]
    /// The sessions of an exercise counted by time. With any, its goal is a time.
    let times: [ProgressPoint]

    @EnvironmentObject private var model: AppModel
    private var goals: GoalStore { model.goals }
    @CloseCard private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var weight: Double
    /// The weight as it is typed. Deleting everything goes back to the one it opened with, not to the last digit left.
    @State private var entry: NumberEntry
    @State private var reps: Int
    @State private var date: Date
    @State private var mode: GoalMode
    /// A goal in reps: with the whole stack or without weight. Nil: a weight.
    @State private var repsOf: RepsOf?
    /// The reps of a goal in reps, apart from those a weight is done for.
    @State private var most: Int
    @State private var month: Date
    @State private var confirmRemove = false
    /// The number pad is up for the weight.
    @State private var typing = false
    /// The goal the card opened with.
    @State private var start: KeptGoal

    /// The numbers are there before the card first draws: set as it rose, they rolled up from 0.
    init(key: String, name: String, points: [ProgressPoint], charted: [ProgressPoint], reps counted: [RepsPoint], times: [ProgressPoint], model: AppModel) {
        self.key = key
        self.name = name
        self.points = points
        self.charted = charted
        let bodyweight = counted.map(\.charted)
        self.bodyweight = bodyweight
        self.times = times
        let calendar = Calendar.log
        let tomorrow = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: Date()) ?? Date())
        let scale = model.scale(for: key)
        let weight: Double, reps: Int, date: Date
        // One from before the exercise was switched between time and reps is no start for this one.
        let saved = model.openGoal(key)
        // A new goal is for what was done last: the whole stack, a weight, or neither.
        let kind: RepsOf? = saved != nil ? saved?.repsOf
            : !times.isEmpty ? .time : charted.last?.isMax == true ? .max : points.isEmpty && charted.isEmpty && !bodyweight.isEmpty ? .bodyweight : nil
        _repsOf = State(initialValue: kind)
        let most: Int, mode: GoalMode
        if let saved, saved.repsOf != nil {
            most = saved.reps
        } else if kind == .time {
            most = Goal.firstTime(after: times.last?.best.seconds)
        } else {
            // Half as many again, 2 to 5 more.
            let done = kind == .bodyweight ? bodyweight.last?.best.reps : charted.last(where: \.isMax)?.best.reps
            most = done.map { min(Goal.mostReps, $0 + min(5, max(2, $0 / 2))) } ?? 10
        }
        if let goal = saved, goal.repsOf == nil {
            weight = scale.shown(goal.weight)
            reps = goal.reps
            mode = goal.mode
        } else {
            let latest = points.last
            let shown = scale.shown(latest?.best.weight?.value ?? 0)
            let step = Self.step(model.unit(key))
            weight = isAssisted(key) ? Self.down(shown, step) : Self.up(shown, step)
            reps = latest?.best.reps ?? 5
            mode = .estimated
        }
        if let goal = saved {
            // Overdue: four more weeks, like the button beside this card's; tomorrow asked for all of it in a day.
            let today = calendar.startOfDay(for: Date())
            date = goal.date < today ? calendar.date(byAdding: .weekOfYear, value: 4, to: today) ?? tomorrow : max(goal.date, tomorrow)
        } else {
            date = calendar.date(byAdding: .weekOfYear, value: 12, to: tomorrow) ?? tomorrow
        }
        _weight = State(initialValue: weight)
        _entry = State(initialValue: NumberEntry(jsNumber(weight)))
        _reps = State(initialValue: min(30, max(1, reps)))
        _most = State(initialValue: most)
        _mode = State(initialValue: mode)
        _date = State(initialValue: date)
        _month = State(initialValue: date)
        let start = KeptGoal(key: key, name: name, weight: weight, reps: min(30, max(1, reps)), most: most,
                             repsOf: kind, mode: mode, date: date)
        _start = State(initialValue: start)
        // Being set when iOS closed the app.
        guard let kept = Unsaved.value(.goal, as: KeptGoal.self), kept.key == key else { return }
        _weight = State(initialValue: kept.weight)
        _entry = State(initialValue: NumberEntry(jsNumber(kept.weight)))
        _reps = State(initialValue: kept.reps)
        _most = State(initialValue: kept.most)
        _repsOf = State(initialValue: kept.repsOf)
        _mode = State(initialValue: kept.mode)
        _date = State(initialValue: max(kept.date, tomorrow))
        _month = State(initialValue: max(kept.date, tomorrow))
    }

    private var kept: KeptGoal? {
        let now = KeptGoal(key: key, name: name, weight: weight, reps: reps, most: most, repsOf: repsOf, mode: mode, date: date)
        return now == start ? nil : now
    }

    /// 5 lb or 2.5 kg, the same step as the workout's − and +.
    private static func step(_ units: String) -> Double { units == "kg" ? 2.5 : 5 }
    private var step: Double { Self.step(units) }
    private var units: String { model.unit(key) }
    /// The weight is help: less is the goal, down to none, and there is nothing to estimate.
    private var assisted: Bool { isAssisted(key) && times.isEmpty }
    private var existing: Goal? { model.openGoal(key) }
    /// The kind of goal in reps this exercise can have beside a weight, or instead of one. Not for help, where a goal is less of it.
    private var countable: RepsOf? {
        if !times.isEmpty { return .time }
        if let repsOf = existing?.repsOf { return repsOf }
        if assisted { return nil }
        return charted.contains(where: \.isMax) ? .max : points.isEmpty && !bodyweight.isEmpty ? .bodyweight : nil
    }
    private var canSave: Bool { repsOf != nil || weight > 0 || assisted }
    private var calendar: Calendar { .log }
    private var tomorrow: Date {
        calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: Date()) ?? Date())
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollViewReader { page in
                ScrollView {
                    VStack(alignment: .leading, spacing: Theme.section) {
                        if let countable { kindSwitch(countable) }
                        if repsOf == nil {
                            Group {
                                if assisted { assistedExplanation } else { modeSwitch }
                            }
                            .transition(Theme.unfold)
                        }
                        numbers
                        if canSave { climb.transition(Theme.unfold) }
                        dates
                        if existing != nil {
                            removeButton
                        }
                    }
                    .animation(reduceMotion ? nil : Theme.snappy, value: canSave)
                    .padding(.horizontal, Theme.margin)
                    .padding(.bottom, Theme.margin)
                }
                .onScrollPhaseChange { _, phase in if phase == .interacting { showPad(false) } }
                // On a small phone the pad could cover the weight it types: into sight once the pad has its room.
                .onChange(of: typing) { _, now in
                    if now { DispatchQueue.main.async { withAnimation(CardMotion.pad) { page.scrollTo("weight") } } }
                }
            }
            if typing {
                NumberPad(entry: $entry, confirm: .init(action: { showPad(false) }), atEdge: true)
                    .transition(Theme.rise)
            }
        }
        .background(Theme.background)
        .keepsUnsaved(.goal, kept)
        .presentationDetents([.large])
        .presentationSizing(.form)
    }

    // MARK: Header

    private var header: some View {
        CardBar(title: "Goal", closeLabel: "Cancel", close: { dismiss() }, confirmEnabled: canSave, confirm: save)
        .padding(.horizontal, Theme.margin)
        .padding(.top, 16)
        .padding(.bottom, 12)
    }

    // MARK: Weight or reps

    /// "Weight" or "Reps at Max"; only the words for an exercise that has no weight to raise.
    private func kindSwitch(_ kind: RepsOf) -> some View {
        VStack(alignment: .leading, spacing: Theme.group) {
            if !points.isEmpty, kind != .time {
                GlassEffectContainer(spacing: 8) {
                    HStack(spacing: 8) {
                        choice("Weight", repsOf == nil) { repsOf = nil }
                        choice(kind == .max ? "Reps at Max" : "Reps", repsOf != nil) { showPad(false); repsOf = kind }
                    }
                }
            }
            if repsOf != nil {
                Text(kind == .time ? "Reached when one set lasts \(time.phrase)."
                     : "Reached when you do \(Format.reps(most))\(kind == .max ? " with the whole stack" : "").")
                    .contentTransition(.digits("\(most)"))
                    .animation(Theme.quick, value: most)
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(Theme.unfold)
            }
        }
        .sensoryFeedback(.selection, trigger: repsOf)
    }

    // MARK: Mode

    private var modeSwitch: some View {
        VStack(alignment: .leading, spacing: Theme.group) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    choice("Estimated", mode == .estimated) { mode = .estimated }
                    choice("Actual lift", mode == .actual) { mode = .actual }
                }
            }
            Text(modeExplanation)
                .contentTransition(.digits(modeExplanation))
                .rolls(mode, past: Theme.lines)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
                .animation(Theme.snappy, value: mode)
        }
        .sensoryFeedback(.selection, trigger: mode)
    }

    private var assistedExplanation: some View {
        Text(weight > 0 ? "Reached when you do \(Format.set(SetInput(weight: nil, reps: reps), units: units)) with \(Format.weight(.number(weight))) \(units) of help or less."
             : "Reached when you do \(goalSet) with no help.")
            .contentTransition(.digits(goalSet))
            .rolls(weight > 0, past: Theme.lines)
            .animation(Theme.quick, value: goalSet)
            .font(.subheadline)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var goalSet: String {
        Format.set(SetInput(weight: assisted && weight <= 0 ? nil : .number(weight), reps: reps), units: units)
    }

    private var modeExplanation: String {
        let set = goalSet
        switch mode {
        case .estimated:
            return "Reached when any set you log works out to \(set) or better on paper."
        case .actual:
            return "Reached only when you actually lift \(set). No estimates."
        }
    }

    private func choice(_ title: String, _ selected: Bool, _ pick: @escaping () -> Void) -> some View {
        Button {
            withAnimation(reduceMotion ? nil : Theme.snappy) { pick() }
        } label: {
            Text(title)
                .font(.headline)
                .fontDesign(.rounded)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, minHeight: Theme.tap)
                .contentShape(Capsule())
                .picked(selected, in: Capsule())
        }
        .buttonStyle(.press)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Weight and reps

    private var numbers: some View {
        HStack(spacing: Theme.group) {
            if repsOf == nil { weightTile.id("weight").transition(Theme.grow(.leading)) }
            VStack(spacing: 8) {
                Text(timed ? time.face.value : "\(shownReps)")
                    .font(Theme.number(44))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(shownReps)))
                    .animation(Theme.quick, value: shownReps)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel(timed ? time.phrase : Format.reps(shownReps))
                Text(timed ? time.face.unit : "\(shownReps == 1 ? "rep" : "reps")\(repsOf == .max ? " at Max" : "")")
                    .font(.subheadline.weight(.semibold))
                    .rolls(timed ? time.face.unit : repsOf?.rawValue, alignment: .center)
                    .animation(Theme.quick, value: time.face.unit)
                stepper(minus: { stepReps(-1) }, plus: { stepReps(1) }, label: timed ? "time" : "reps")
            }
            .padding(16)
            .frame(maxWidth: .infinity)
            .background(Theme.tile, in: Theme.squircle)
        }
    }

    private var weightTile: some View {
        VStack(spacing: 8) {
            NumberField(label: "Weight in \(units)", entry: entry, active: typing, size: 44, alignment: .center)
                .contentShape(Rectangle())
                .onTapGesture { showPad(true) }
                .onChange(of: entry.text) { _, new in
                    if let w = Double(new.isEmpty ? entry.start : new), w.isFinite, w >= 0 { weight = min(w, 2000) }
                }
            Text(units).font(.subheadline.weight(.semibold))
            stepper(minus: { setWeight(Self.down(weight, step)) }, plus: { setWeight(Self.up(weight, step)) },
                    label: "weight")
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(Theme.tile, in: Theme.squircle)
    }

    /// The one number both kinds of goal have, each with its own.
    private var shownReps: Int { repsOf == nil ? reps : most }

    private var timed: Bool { repsOf == .time }
    private var time: SetMeasure { .seconds(Double(most)) }

    private func stepReps(_ by: Int) {
        if timed { return most = Int(time.stepped(up: by > 0).value) }
        if repsOf == nil { reps = min(30, max(1, reps + by)) } else { most = min(Goal.mostReps, max(1, most + by)) }
    }

    private func stepper(minus: @escaping () -> Void, plus: @escaping () -> Void, label: String) -> some View {
        HStack(spacing: 8) {
            Button(action: { showPad(false); minus() }) { Image(systemName: "minus") }
                .holdToRepeat { showPad(false); minus() }
                .buttonStyle(GlassSquircleStyle(height: 52, radius: Theme.radiusSmall + 2))
                .accessibilityLabel("Less \(label)")
            Button(action: { showPad(false); plus() }) { Image(systemName: "plus") }
                .holdToRepeat { showPad(false); plus() }
                .buttonStyle(GlassSquircleStyle(height: 52, radius: Theme.radiusSmall + 2))
                .accessibilityLabel("More \(label)")
        }
    }

    /// Down to the previous multiple of the step (or one step), like the workout's −.
    private static func down(_ w: Double, _ step: Double) -> Double {
        let r = (w / step).rounded(.down) * step
        return max(0, r < w ? r : w - step)
    }

    private static func up(_ w: Double, _ step: Double) -> Double {
        let r = (w / step).rounded(.up) * step
        return min(2000, r > w ? r : w + step)
    }

    private func setWeight(_ w: Double) {
        weight = w
        entry = NumberEntry(jsNumber(w))
    }

    private func showPad(_ on: Bool) {
        guard typing != on else { return }
        // Opened, or emptied and left: the weight as it stands, for the next key to replace.
        entry = NumberEntry(jsNumber(weight))
        withAnimation(CardMotion.pad) { typing = on }
    }

    /// The way from the last sessions to the goal being set.
    private var climb: some View {
        let scale = model.scale(for: key)
        let goal = current
        let sessions = goal.repsOf == nil ? points : goal.repsOf == .time ? times : goal.repsOf == .max ? charted : bodyweight
        let path = GoalPath(goal, sessions, now: Date())
        let latest = pacePoints(sessions, goal).last?.best
        let asked = goal.repsOf != nil ? goal.set(assisted: false)
            : SetInput(weight: assisted && weight <= 0 ? nil : .number(weight), reps: reps)
        return GoalClimb(path: path, now: latest.map { Format.short(scale.set($0)) }, goal: Format.short(asked),
                         scale: scale, units: units, assisted: assisted, reps: goal.reps, counts: goal.repsOf)
    }

    // MARK: Date

    private var quickDates: [(String, Date)] {
        let today = calendar.startOfDay(for: Date())
        func add(_ c: Calendar.Component, _ n: Int) -> Date { calendar.date(byAdding: c, value: n, to: today) ?? today }
        var out = [("4 weeks", add(.weekOfYear, 4)), ("8 weeks", add(.weekOfYear, 8)), ("12 weeks", add(.weekOfYear, 12)),
                   ("6 months", add(.month, 6))]
        let year = calendar.component(.year, from: today)
        // Only while it is further off than the shortest pick: in December it was a goal for a few days from now.
        if let end = calendar.date(from: DateComponents(year: year, month: 12, day: 31)), end > out[0].1 {
            out.append(("End of year", end))
        }
        return out.sorted { $0.1 < $1.1 }
    }

    private var dates: some View {
        VStack(alignment: .leading, spacing: Theme.group) {
            Text("By \(date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().year()))")
                .font(.title3.bold())
                .rolls(date)
                .animation(Theme.quick, value: date)
            // Wraps on a small iPhone or with large text, so no date is cut off at the edge.
            GlassEffectContainer(spacing: 8) {
                PillFlow(spacing: 8) {
                    ForEach(Array(quickDates.enumerated()), id: \.offset) { _, quick in
                        let selected = calendar.isDate(quick.1, inSameDayAs: date)
                        Button {
                            pick(quick.1)
                        } label: {
                            Text(quick.0)
                                .font(.subheadline.weight(.semibold))
                                .fontDesign(.rounded)
                                .padding(.horizontal, 14)
                                .frame(minHeight: Theme.tap)
                                .contentShape(Capsule())
                                .picked(selected, in: Capsule())
                        }
                        .buttonStyle(.glassPress)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }
            MonthGrid(month: $month, selected: date, earliest: tomorrow, onPick: pick)
                .padding(16)
                .background(Theme.tile, in: Theme.squircle)
        }
        .sensoryFeedback(.selection, trigger: date)
    }

    private func pick(_ day: Date) {
        showPad(false)
        withAnimation(reduceMotion ? nil : Theme.snappy) {
            date = max(day, tomorrow)
            month = date
        }
    }

    // MARK: Goal and remove

    private var current: Goal {
        if let repsOf { return Goal(reps: most, of: repsOf, date: date) }
        return Goal(weight: model.scale(for: key).stored(weight, original: existing?.weight), reps: reps, date: date, mode: assisted ? .actual : mode)
    }

    private var removeButton: some View {
        Button {
            if confirmRemove {
                dismiss { withAnimation(Theme.spring) { model.goals.remove(for: key) } }
            } else {
                withAnimation(Theme.snappy) { confirmRemove = true }
            }
        } label: {
            Text(confirmRemove ? "Tap again to remove" : "Remove goal").rolls(confirmRemove, alignment: .center)
                .animation(Theme.snappy, value: confirmRemove)
        }
        .buttonStyle(.glassSquircle)
    }

    // MARK: Save

    private func save() {
        guard canSave else { return }
        dismiss { [current] in withAnimation(Theme.spring) { model.goals.set(current, for: key) } }
    }
}

/// A month of days in the app's style: arrows to change month, days before `earliest` dimmed out of reach, the
/// picked day filled in the text colour.
struct MonthGrid: View {
    @Binding var month: Date
    let selected: Date
    let earliest: Date
    let onPick: (Date) -> Void

    @State private var way = PageWay()
    @Namespace private var marks

    private var calendar: Calendar { .log }

    private var monthStart: Date {
        calendar.date(from: calendar.dateComponents([.year, .month], from: month)) ?? month
    }

    /// Nil for the blanks before the first day.
    private var cells: [Date?] {
        let start = monthStart
        let days = calendar.range(of: .day, in: .month, for: start)?.count ?? 30
        let lead = (calendar.component(.weekday, from: start) - calendar.firstWeekday + 7) % 7
        return Array(repeating: nil, count: lead)
            + (0..<days).map { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    private var canGoBack: Bool {
        guard let earliestMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: earliest)) else {
            return false
        }
        return monthStart > earliestMonth
    }

    var body: some View {
        VStack(spacing: Theme.group) {
            HStack {
                Text(monthStart.formatted(.dateTime.month(.wide).year()))
                    .font(.headline)
                    .rolls(monthStart)
                Spacer()
                Button { shift(-1) } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(GlassCircleStyle())
                    .disabled(!canGoBack)
                    .opacity(canGoBack ? 1 : 0.3)
                    .accessibilityLabel("Previous month")
                Button { shift(1) } label: { Image(systemName: "chevron.right") }
                    .buttonStyle(GlassCircleStyle())
                    .accessibilityLabel("Next month")
            }
            let symbols = weekdaySymbols
            let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)
            VStack(spacing: 6) {
                LazyVGrid(columns: columns) {
                    ForEach(Array(symbols.enumerated()), id: \.offset) { _, s in
                        Text(s).font(.caption.weight(.bold))
                    }
                }
                let rows = CGFloat((cells.count + 6) / 7)
                ZStack(alignment: .top) {
                    LazyVGrid(columns: columns, spacing: 6) {
                        ForEach(Array(cells.enumerated()), id: \.offset) { _, day in
                            if let day {
                                dayCell(day)
                            } else {
                                Color.clear.frame(height: Theme.tap)
                            }
                        }
                    }
                    .turnsPage(way.turned(to: calendar.dateComponents([.month], from: .distantPast, to: monthStart).month ?? 0), way)
                }
                .frame(height: rows * Theme.tap + (rows - 1) * 6, alignment: .top)
                .holdsPages(way, margin: 16)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private var weekdaySymbols: [String] {
        let s = calendar.veryShortStandaloneWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return Array(s[first...] + s[..<first])
    }

    private func dayCell(_ day: Date) -> some View {
        let isSelected = calendar.isDate(day, inSameDayAs: selected)
        let open = day >= earliest
        return Button { onPick(day) } label: {
            Text("\(calendar.component(.day, from: day))")
                .font(.body.weight(isSelected ? .bold : .semibold))
                .fontDesign(.rounded)
                .monospacedDigit()
                .foregroundStyle(isSelected ? Theme.onText : Theme.text)
                .frame(maxWidth: .infinity, minHeight: Theme.tap)
                .background {
                    if isSelected {
                        Circle().fill(Theme.text)
                            .matchedGeometryEffect(id: "day", in: marks)
                            .transition(Theme.transition(.identity))
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.press)
        .disabled(!open)
        .opacity(open ? 1 : 0.3)
        .accessibilityLabel(day.formatted(.dateTime.weekday(.wide).month(.wide).day()))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func shift(_ months: Int) {
        withAnimation(Theme.snappy) {
            month = calendar.date(byAdding: .month, value: months, to: monthStart) ?? month
        }
    }
}
