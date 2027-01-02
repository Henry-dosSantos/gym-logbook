import DossierCore
import SwiftUI

/// Month and selected day's workout, paired when there is room.
struct HistoryScreen: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @PageModel private var model: AppModel
    @Environment(AppRoute.self) private var route
    private var plans: PlanStore { model.plans }
    @State private var year = 0
    @State private var month = 0
    @State private var selected: DayDate?
    /// The day under a finger that slides over the month. The workout under the month waits until it lifts.
    @State private var finger = DayUnderFinger()
    /// The month on screen as a page of the calendar: a later one comes in from the right, an earlier one
    /// from the left.
    @State private var page = 0
    @State private var way = PageWay()
    /// The day under the calendar, beside the one it takes over from.
    @State private var strip = DayStrip()
    /// The month title was tapped: years and months show in place of the days, to jump far back fast.
    @State private var jumping = false
    @State private var jumpYear = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scrollPosition = ScrollPosition(idType: DayDate.self)
    @State private var editing: PastEdit?
    @State private var editor: DayEditorTarget?
    /// The upcoming day whose workout-name list is open under its title.
    @State private var switchingName: DayDate?
    @State private var spots = SwitcherSpots()
    /// The places of the workouts deleted here, in order (`steady`).
    @State private var deleted: [Int] = []
    /// Room under the page while the workout list opens or closes. Opening: the page can scroll at once, not only when
    /// the list has unfolded. Closing: the shorter page can't drop in one frame.
    @State private var switcherRoom: CGFloat = 0
    /// Compute only through the displayed month.
    @State private var suggestions: [DayDate: String] = [:]
    @State private var expandedExercise: String?
    @State private var editingWorkout: WorkoutEditTarget?
    /// The workout to do again, asked about first where that writes over today's own plan.
    @State private var repeating: WorkoutEditTarget?
    @State private var undo = DeletedWorkoutState()
    /// One calendar day: scale the text within the available column width.
    @ScaledMetric(relativeTo: .body) private var cellSize: CGFloat = 32
    /// A day's number, as `.body` and, on a wide screen, `.title3` draw it.
    @ScaledMetric(relativeTo: .body) private var dayNumber: CGFloat = 17
    @ScaledMetric(relativeTo: .title3) private var wideDayNumber: CGFloat = 20
    @State private var search = HistorySearchState()
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.verticalSizeClass) private var vSize

    private let calendar = Calendar.log
    /// The ring keeps its speed when the finger changes direction (a spring retargets, a curve restarts).
    static let ring = Animation.interactiveSpring(response: 0.3, dampingFraction: 0.84)
    static let scrub = Animation.smooth(duration: 0.24)
    /// How far ahead the calendar goes.
    static let monthsAhead = 24

    // Give the phone's offscreen layout the actual calendar and selected day.
    // Otherwise the first drag lays out a placeholder month and then replaces it.
    init(initialModel: AppModel? = nil) {
        guard let model = initialModel else { return }
        let today = model.todayDate
        _year = State(initialValue: today.year)
        _month = State(initialValue: today.month)
        _selected = State(initialValue: today)
        _strip = State(initialValue: DayStrip(today))
        let through = DayDate(year: today.year, month: today.month, day: 1).adding(days: 38, calendar)
        _suggestions = State(initialValue: model.suggestedDayTypes(through: through))
    }

    var body: some View {
        let days = model.history
        let byDate = model.historyByDate
        let today = model.todayDate
        return NavigationStack {
            page(days: days, byDate: byDate, today: today)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { spots.clear = $0 }
            .staysPutBehindCards()
            .onReceive(NotificationCenter.default.publisher(for: .repeatTab)) { event in
                if event.object as? String == AppTab.history.rawValue {
                    withAnimation(reduceMotion ? nil : .smooth(duration: 0.32)) { scrollPosition.scrollTo(edge: .top) }
                }
            }
            .contentMargins(.bottom, Theme.section, for: .scrollContent)
            .scrollIndicators(.hidden)
            .background(Theme.background)
            .overlay(alignment: .bottom) { DeletedWorkoutBar(state: undo, margin: screen.margin, undo: undoDelete) }
            // See SettingsScreen: a large title keeps its room even in a hidden bar.
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
            .onAppear {
                start(today)
                openRequestedDay()
            }
            .onChange(of: monthIndex) { _, _ in
                finger.lifted()
                refreshSuggestions()
            }
            .onChange(of: route.historyDay) { _, _ in openRequestedDay() }
            .onChange(of: model.text) { _, _ in refreshSuggestions() }
            .onChange(of: model.prefs.split) { _, _ in refreshSuggestions() }
            .onChange(of: model.prefs.customSplit) { _, _ in refreshSuggestions() }
            .onChange(of: model.prefs.schedule) { _, _ in refreshSuggestions() }
            .onChange(of: model.prefs.dayList) { _, _ in refreshSuggestions() }
            .onChange(of: plans.plans) { _, _ in refreshSuggestions() }
            .onChange(of: selected) { _, day in
                if let day { strip.slide(to: day, spots) }
                Walkthrough.shared.note(.pickedDay)
                if day != route.historyDay && route.historyExercise == nil { expandedExercise = nil }
            }
            .onChange(of: today) { old, new in
                if selected == old { goToday() }
                refreshSuggestions()
            }
        }
        .cardCover(item: $editing) { edit in
            SetEditSheet(index: edit.index, original: model.scale(for: edit.name).set(edit.set),
                         allowsBodyweight: bodyweightPossible(model.doc, model.settings, edit.name), displayUnit: model.unit(edit.name),
                         allowsMax: offersMax(edit.name), offersBand: offersBand(model.settings, edit.name)) { set in
                withAnimation(Theme.spring) {
                    model.editSet(entry: edit.entry, edit.name, at: edit.index, to: model.scale(for: edit.name).edit(set, original: edit.set))
                    model.endIfNothingLeft()
                }
            }
            .environmentObject(model)
        }
        .cardCover(item: $editor, tall: true) { target in
            DayEditor(target: target)
                .environmentObject(model)
        }
        // The app's own card, not a system cover: it slides up and slides away however it is closed. Only its
        // own buttons close it, so its Discard changes? question can't be skipped.
        .cardCover(item: $editingWorkout, tall: true, dragToClose: false) { target in
            WorkoutEditor(target: target, moved: { openFound($0.date, $0.entry) }, delete: { deleteWorkout($0, dateLine: $1) })
                .environmentObject(model)
        }
        .cardCover(item: $repeating) { past in
            ClosesCard { dismiss in
                ConfirmCard(title: "Replace today’s plan?", message: "You planned today by hand. These exercises take its place.",
                            confirmTitle: "Replace", confirm: { dismiss { repeatWorkout(past.entry) } }, cancel: { dismiss() })
            }
        }
        .comesBack(on: .history, comeBack)
        // Once it closes: until then exercises can still be added, or X puts back what was taken out.
        .onChange(of: editingWorkout == nil) { _, closed in if closed { model.endIfNothingLeft() } }
    }

    private var screen: ScreenSize { ScreenSize(horizontal: hSize, vertical: vSize) }

    /// The workout that was being changed, or the past day being filled in, when iOS closed the app.
    private func comeBack() {
        guard editor == nil, editingWorkout == nil, route.historyPlan == nil else { return }
        if let kept = KeptEdit.before(model) {
            openFound(kept.date, kept.entry)
            editingWorkout = WorkoutEditTarget(entry: kept.entry, date: kept.date)
        } else if let target = DayEditorTarget.before(model) {
            route.historyDay = target.date
            editor = target
        }
    }

    /// Portrait: the month and the day under it, one scroll. Wide or short (a turned iPhone, an iPad): the month
    /// on the left, the day beside it, each scrolling on its own.
    @ViewBuilder
    private func page(days: [WorkoutDay], byDate: [DayDate: [WorkoutDay]], today: DayDate) -> some View {
        GeometryReader { page in
            if screen.pairs(in: page) || screen.short {
                PairedPanes(share: 0.47) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: Theme.group) {
                            PageBar(title: "History", compact: false)
                            // On a table the month has only the half above the crease: slightly shorter weeks fit it.
                            let above = Fold.of(page).above
                            monthCard(days, byDate: byDate, today: today, available: above ?? page.size.height,
                                      leastRow: above == nil ? Theme.tap : 40)
                                .modifier(MakesRoomForSearch(state: search))
                        }
                    }
                    .softEdges()
                    .scrollBounceBehavior(.basedOnSize)
                    .returnToTop(on: .history)
                    .overlay {
                        HistorySearch(state: search, margin: 0, top: 0, stays: true, pick: openFound)
                    }
                    .paneInset()
                } secondary: {
                    ScrollView {
                        selectedDay(byDate, today: today)
                            .padding(.bottom, switcherRoom)
                            .scrollTargetLayout()
                    }
                    .softEdges()
                    .scrollPosition($scrollPosition)
                    .modifier(ScrollWatch(spots: spots))
                    .onChange(of: selected) { _, _ in
                        withAnimation(reduceMotion ? nil : Theme.snappy) { scrollPosition.scrollTo(edge: .top) }
                    }
                    .paneInset()
                }
                .padding(.horizontal, 10)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        monthCard(days, byDate: byDate, today: today)
                        selectedDay(byDate, today: today)
                    }
                    .padding(.bottom, switcherRoom)
                    .scrollTargetLayout()
                    .padding(.horizontal, screen.margin)
                    .modifier(MakesRoomForSearch(state: search))
                }
                .scrollPosition($scrollPosition)
                .modifier(ScrollWatch(spots: spots))
                .pageBar { compact in
                    PageBar(title: "History", compact: compact) { HistorySearchGlass(state: search) }
                        .padding(.horizontal, screen.margin)
                        .padding(.top, Theme.group)
                        .onChange(of: compact, initial: true) { _, down in search.compact = down }
                }
                .overlay {
                    HistorySearch(state: search, margin: screen.margin, top: Theme.group, pick: openFound)
                }
            }
        }
    }

    private func monthCard(_ days: [WorkoutDay], byDate: [DayDate: [WorkoutDay]], today: DayDate,
                           available: CGFloat = 0, leastRow: CGFloat = Theme.tap) -> some View {
        VStack(spacing: 4) {
            monthHeader(days)
            ZStack(alignment: .top) {
                if jumping {
                    jumpPanel(days)
                        .transition(Theme.change)
                } else {
                    grid(byDate, today: today, available: available, leastRow: leastRow)
                        .transition(Theme.change)
                }
            }
            // The months take the days' place. Out to the tile's edge.
            .padding(.horizontal, 10)
            .clipped()
            .padding(.horizontal, -10)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        // Seven days share the width: larger than this the dates turned into dots.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .background(Theme.tile, in: Theme.squircle)
    }

    /// The small Edit plan button on an upcoming day's title row, so the plan
    /// opens without scrolling to the button under its exercises.
    private func planShortcut(_ day: DayDate) -> some View {
        Button { route.historyPlan = PlanTarget(date: day) } label: {
            Label("Edit plan", systemImage: "pencil")
                .font(.footnote.weight(.semibold))
                .fontDesign(.rounded)
                .foregroundStyle(Theme.text)
                .padding(.horizontal, 10)
                .frame(height: 32)
                .glassEffect(.regular, in: Capsule())
                .padding(.vertical, 8)
                .contentShape(Rectangle())
        }
        .buttonStyle(.glassPress)
        .padding(.vertical, -8)
    }

    private func selectedDay(_ byDate: [DayDate: [WorkoutDay]], today: DayDate) -> some View {
        // A later day comes in from the right, an earlier one from the left.
        DayPages(strip: strip, selected: selected, margin: screen.margin) { day in
            dayList(day, workouts: byDate[day] ?? [], today: today).id(day)
        }
    }

    /// Opens on this month with today selected.
    private func start(_ today: DayDate) {
        guard year == 0 else { return }
        year = today.year
        month = today.month
        strip.stand(on: today)
        selected = today
    }

    /// A day found by the search: the month turns to it, and the workout stands under the title.
    private func openFound(_ day: DayDate, _ entry: Int) {
        route.historyExercise = nil
        route.historyEntry = entry
        route.historyDay = day
    }

    /// A tap on Home should reveal the workout even if History was scrolled elsewhere.
    private func openRequestedDay() {
        guard let day = route.historyDay else { return }
        route.historyDay = nil
        year = day.year
        month = day.month
        // First: picked before it stands there, it would be slid to.
        strip.stand(on: day)
        selected = day
        let exercise = route.historyExercise
        let entry = route.historyEntry
        route.historyEntry = nil
        Task { @MainActor in
            await Task.yield()
            guard selected == day else {
                route.historyStands?()
                return
            }
            expandedExercise = exercise
            route.historyExercise = nil
            if let entry {
                scrollPosition.scrollTo(id: "session-\(steady(entry))", anchor: .top)
            } else {
                scrollPosition.scrollTo(id: day, anchor: .top)
            }
            // Two frames later the scroll is on screen.
            try? await Task.sleep(for: .milliseconds(34))
            route.historyStands?()
        }
    }

    private func onToday(_ today: DayDate) -> Bool {
        year == today.year && month == today.month && selected == today
    }

    private func goToday() {
        let today = model.todayDate
        let shown = selected ?? DayDate(year: year, month: month, day: 1)
        let turns = today.year != year || today.month != month
        way.forward = today > shown
        withAnimation(Theme.snappy) {
            if turns { page += 1 }
            year = today.year
            month = today.month
            selected = today
        }
    }

    private func refreshSuggestions() {
        guard month > 0 else { return }
        let through = DayDate(year: year, month: month, day: 1).adding(days: 38, calendar)
        suggestions = through < model.todayDate ? [:] : model.suggestedDayTypes(through: through)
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
            Button { move(-1, range) } label: {
                Image(systemName: "chevron.left").frame(width: Theme.tap, height: Theme.tap).contentShape(Rectangle())
            }
            .disabled(!canMove(-1, range))
            .accessibilityLabel(jumping ? "Previous year" : "Previous month")
            Spacer()
            Button {
                withAnimation(Theme.snappy) {
                    jumpYear = year
                    jumping.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Text(jumping ? String(jumpYear) : monthTitle).font(.headline).fontDesign(.rounded)
                        .monospacedDigit()
                        .rolls(jumping ? String(jumpYear) : monthTitle)
                    Image(systemName: "chevron.down").font(.caption.weight(.semibold))
                        .rotationEffect(.degrees(jumping ? 180 : 0))
                }
                .frame(minHeight: Theme.tap)
                .contentShape(Rectangle())
            }
            .accessibilityHint(jumping ? "Back to the days" : "Choose a year and month")
            .accessibilityIdentifier("history.month")
            Spacer()
            Button { move(1, range) } label: {
                Image(systemName: "chevron.right").frame(width: Theme.tap, height: Theme.tap).contentShape(Rectangle())
            }
            .disabled(!canMove(1, range))
            .accessibilityLabel(jumping ? "Next year" : "Next month")
        }
        .buttonStyle(.press)
        .font(.body.weight(.semibold))
        .foregroundStyle(Theme.text)
    }

    private var monthTitle: String {
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: 1)) else { return "" }
        return date.formatted(.dateTime.month(.wide).year())
    }

    private func canMove(_ by: Int, _ range: ClosedRange<Int>) -> Bool {
        if jumping { return (range.lowerBound / 12...range.upperBound / 12).contains(jumpYear + by) }
        return range.contains(monthIndex + by)
    }

    private func move(_ by: Int, _ range: ClosedRange<Int>) {
        if jumping {
            guard canMove(by, range) else { return }
            withAnimation(Theme.snappy) { jumpYear += by }
            return
        }
        let index = monthIndex + by
        guard range.contains(index) else { return }
        way.forward = by > 0
        withAnimation(Theme.snappy) {
            page += 1
            year = index / 12
            month = index % 12 + 1
            let today = model.todayDate
            selected = year == today.year && month == today.month
                ? today : DayDate(year: year, month: month, day: 1)
        }
    }

    // MARK: Jump

    /// Years along the top (from the first logged one), months under them, each with how many workouts it had: the more,
    /// the brighter. Shaded against the fullest month of the whole log, so the years compare too.
    private func jumpPanel(_ days: [WorkoutDay]) -> some View {
        let range = bounds(days)
        let years = Array(range.lowerBound / 12...range.upperBound / 12)
        let counts = workoutsPerMonth(days)
        let most = max(counts.values.max() ?? 1, 1)
        let total = (0..<12).reduce(0) { $0 + (counts[jumpYear * 12 + $1] ?? 0) }
        let loggedYears = Set(days.map(\.year))
        let names = calendar.shortStandaloneMonthSymbols
        let now = model.todayDate
        let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 4)
        return VStack(spacing: 10) {
            ScrollViewReader { reader in
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        ForEach(years, id: \.self) { y in
                            let chosen = y == jumpYear
                            Button {
                                withAnimation(Theme.snappy) { jumpYear = y }
                            } label: {
                                Text(String(y))
                                    .font(.headline).fontDesign(.rounded).monospacedDigit()
                                    .padding(.horizontal, 14)
                                    .frame(minHeight: Theme.tap)
                                    .picked(chosen, in: Capsule(), off: .clear,
                                            offInk: loggedYears.contains(y) ? Theme.text : Theme.mid)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.press)
                            .id(y)
                            .accessibilityAddTraits(chosen ? .isSelected : [])
                        }
                    }
                    .padding(.horizontal, 4)
                }
                .scrollIndicators(.hidden)
                .reservesHorizontalDrag()
                .onAppear { reader.scrollTo(jumpYear, anchor: .center) }
                .onChange(of: jumpYear) { _, y in
                    withAnimation(reduceMotion ? nil : Theme.snappy) { reader.scrollTo(y, anchor: .center) }
                }
            }
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(0..<12, id: \.self) { m in
                    let index = jumpYear * 12 + m
                    let shown = index == monthIndex
                    let isNow = jumpYear == now.year && m + 1 == now.month
                    let count = counts[index] ?? 0
                    let cell = RoundedRectangle(cornerRadius: 14, style: .continuous)
                    Button { jump(to: index, days) } label: {
                        VStack(spacing: 0) {
                            Text(names[m])
                                .font(.subheadline.weight(isNow ? .bold : .medium))
                            Text(count == 0 ? "\u{2013}" : String(count))
                                .font(.headline).monospacedDigit()
                                .contentTransition(.numericText(value: Double(count)))
                        }
                        .fontDesign(.rounded)
                        .foregroundStyle(count > 0 || isNow ? Theme.text : Theme.mid)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(Theme.text.opacity(Self.shade(count, of: most)), in: cell)
                        .overlay {
                            if shown {
                                cell.strokeBorder(Theme.text, lineWidth: 2.5).transition(Theme.grow())
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.press)
                    .disabled(!range.contains(index))
                    .opacity(range.contains(index) ? 1 : 0.35)
                    .accessibilityLabel("\(names[m]) \(String(jumpYear)), \(Self.workouts(count))")
                    .accessibilityAddTraits(shown ? .isSelected : [])
                }
            }
            Text("\(Self.workouts(total)) in \(String(jumpYear))")
                .font(.subheadline.weight(.medium)).monospacedDigit()
                .foregroundStyle(Theme.mid)
                .rolls(jumpYear, alignment: .center)
                .padding(.bottom, 4)
        }
        .padding(.top, 2)
        .sensoryFeedback(.selection, trigger: jumpYear)
    }

    /// Squared, so 24 workouts and 15 read as different at a glance; in proportion most months looked the same.
    private static func shade(_ count: Int, of most: Int) -> Double {
        let part = Double(count) / Double(most)
        return count == 0 ? 0 : 0.05 + 0.27 * part * part
    }

    private static func workouts(_ count: Int) -> String { count == 1 ? "1 workout" : "\(count) workouts" }

    /// Shows that month's days with its first workout selected (today, for this month; else the 1st).
    private func jump(to index: Int, _ days: [WorkoutDay]) {
        let y = index / 12
        let m = index % 12 + 1
        let today = model.todayDate
        withAnimation(reduceMotion ? nil : Theme.snappy) {
            year = y
            month = m
            selected = y == today.year && m == today.month ? today
                : days.first { $0.year == y && $0.month == m }?.date ?? DayDate(year: y, month: m, day: 1)
            jumping = false
        }
    }

    // MARK: Grid

    private typealias Mark = DayCell.Mark

    private func mark(_ d: DayDate, _ byDate: [DayDate: [WorkoutDay]], today: DayDate) -> Mark {
        if byDate[d] != nil { return .done }
        if plans.plan(on: d)?.isRest == true { return .rest }
        guard d >= today else { return model.wasRestDay(d) ? .rest : .empty }
        if plans.plan(on: d) != nil { return .coming }
        if let s = suggestions[d] { return isRestDay(s) ? .rest : .coming }
        return .empty
    }

    private func grid(_ byDate: [DayDate: [WorkoutDay]], today: DayDate, available: CGFloat,
                      leastRow: CGFloat) -> some View {
        let first = calendar.date(from: DateComponents(year: year, month: month, day: 1)) ?? model.now
        let count = calendar.range(of: .day, in: .month, for: first)?.count ?? 30
        let lead = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let ordered = Array(symbols[(calendar.firstWeekday - 1)...] + symbols[..<(calendar.firstWeekday - 1)])
        let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)

        // Once for the month, not for each of its days.
        let colors = model.dayColorsShown

        let cells: [DayDate?] = Array(repeating: nil, count: lead) + (1...count).map { DayDate(year: year, month: month, day: $0) }

        // Today lives inside the calendar, in the cells the month leaves empty: after the last day when two or more
        // are free, else before the first day. A full grid gets it on a line under the days.
        let rows = (cells.count + 6) / 7
        // Keep six-week months on screen with room for both headers.
        let dayHeight = !screen.wide ? Theme.tap : available > 0 ? min(74, max(leastRow, (available - 210) / CGFloat(rows))) : 54
        let away = !onToday(today)
        // At accessibility text sizes the capsule is wider than two cells and would cover a date: it gets its own line.
        let spot: Alignment? = typeSize.isAccessibilitySize ? nil
            : rows * 7 - cells.count >= 2 ? .bottomTrailing
            : lead >= 2 ? .topLeading : nil

        return VStack(spacing: 2) {
            HStack(spacing: 4) {
                ForEach(Array(ordered.enumerated()), id: \.offset) { _, s in
                    Text(s)
                        .font(.footnote.weight(.bold))
                        .frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
            GeometryReader { proxy in
                let stride = (proxy.size.width + 4) / 7
                // The height itself is still on its way when a month has more or fewer weeks than the last.
                let rowHeight = dayHeight
                let show = { (date: DayDate) -> Void in
                    guard selected != date else { return }
                    withAnimation(reduceMotion ? nil : Self.scrub) { selected = date }
                }
                let pick = { (point: CGPoint) in
                    guard stride > 0, rowHeight > 0 else { return }
                    let x = min(6, max(0, Int((point.x + 2) / stride)))
                    let y = max(0, Int(point.y / rowHeight))
                    let i = 7 * y + x
                    guard cells.indices.contains(i), let date = cells[i] else { return }
                    finger.over(date)
                }
                // The ring goes with its month. It glides only from day to day within one.
                ZStack(alignment: .topLeading) {
                    LazyVGrid(columns: columns, spacing: 0) {
                        ForEach(cells.indices.map { GridDay(index: $0, day: cells[$0]) }) { cell in
                            Group {
                                if let d = cell.day {
                                    dayCell(d, mark: mark(d, byDate, today: today), isToday: d == today,
                                            workouts: byDate[d] ?? [], colors: colors, dayHeight: dayHeight)
                                        .equatable()
                                        .accessibilityAddTraits(d == selected ? .isSelected : [])
                                } else {
                                    Color.clear.frame(height: dayHeight)
                                }
                            }
                            .transition(Theme.grow())
                        }
                    }
                    .contentShape(Rectangle())
                    // A finger that moves right away scrolls the page. Held still for a moment, it slides over the days
                    // instead. The days used to take every drag: with the page at rest, a scroll that began on the
                    // calendar did nothing.
                    .gesture(HoldToDrag(coordinateSpace: .local, began: { pick($0) }, changed: { pick($0) }, ended: { _ in
                        if let day = finger.lifted() { show(day) }
                    }))
                    DayRing(finger: finger, selected: selected, cells: cells, stride: stride, rowHeight: rowHeight,
                            size: min(cellSize, 36) + 7)
                    // Over the ring, which goes around today when it is the day picked.
                    if let i = cells.firstIndex(of: today), let done = byDate[today]?.last {
                        let color = colors?.color(done.dayName ?? "") ?? .plainDay
                        // Off the number, inside the row, and inside the calendar's edge on a Saturday on a small iPhone.
                        let edge = min(cellSize, 36) / 2
                        DayCheck(color: color, ink: color.inkOnTop, behind: Theme.tile, size: 16)
                            .position(x: (CGFloat(i % 7) + 0.5) * stride - 2 + edge + 1,
                                      y: (CGFloat(i / 7) + 0.5) * rowHeight + min(edge - 3, rowHeight / 2 - 9))
                            .allowsHitTesting(false)
                            .transition(Theme.grow())
                    }
                }
                .turnsPage(page, way)
            }
            .frame(height: CGFloat(rows) * dayHeight)
            .holdsPages(way, margin: 10)
            .modifier(DayFelt(finger: finger, selected: selected))
            .overlay(alignment: .bottomTrailing) { todayInGrid(away && spot == .bottomTrailing, dayHeight) }
            .overlay(alignment: .topLeading) { todayInGrid(away && spot == .topLeading, dayHeight) }
            .reservesHorizontalDrag()
            if away, spot == nil {
                HStack {
                    Spacer()
                    todayButton
                }
                .padding(.horizontal, 2)
                .transition(Theme.grow(.trailing))
            }
        }
        .coachMark(.days)
    }

    /// Each corner has its own: moved from one to the other, it flew across the days.
    @ViewBuilder private func todayInGrid(_ shows: Bool, _ dayHeight: CGFloat) -> some View {
        if shows {
            todayButton
                .frame(height: dayHeight)
                .padding(.horizontal, 2)
                .transition(Theme.grow())
        }
    }

    private var todayButton: some View {
        Button("Today") { goToday() }
            .buttonStyle(GlassCapsuleStyle(height: Theme.tap))
    }

    private func dayCell(_ d: DayDate, mark: Mark, isToday: Bool, workouts: [WorkoutDay], colors: DayColors?,
                         dayHeight: CGFloat) -> DayCell {
        let name = mark == .done ? workouts.last?.dayName : mark == .coming ? comingName(d) : nil
        return DayCell(day: d, mark: mark, isToday: isToday, color: colors?.color(name ?? ""),
                       says: dayLabel(d, mark: mark, isToday: isToday, workouts: workouts),
                       number: screen.wide ? wideDayNumber : dayNumber, size: min(cellSize, 36), height: dayHeight) {
            withAnimation(Theme.snappy) { selected = d }
        }
    }

    /// A coming day's workout: the one saved for it, else the next in order. Only its name: `savedPlan` works out every
    /// set of it.
    private func comingName(_ d: DayDate) -> String? { plans.plan(on: d)?.dayName ?? suggestions[d] }

    private func restWord(_ d: DayDate) -> String { plans.plan(on: d)?.isAway == true ? "Away" : "Rest day" }

    /// What VoiceOver says after the date.
    private func dayLabel(_ d: DayDate, mark: Mark, isToday: Bool, workouts: [WorkoutDay]) -> String {
        var parts: [String] = []
        if isToday { parts.append("Today") }
        switch mark {
        case .done:
            let w = workouts.last

            let cardio = workouts.reduce(0) { $0 + model.cardio(on: $1.entry).count }
            parts.append(w?.dayName ?? "Workout")

            if cardio > 0 { parts.append(cardio == 1 ? "1 cardio entry" : "\(cardio) cardio entries") }
        case .coming: parts.append("Planned, \(comingName(d) ?? "workout")")
        case .rest: parts.append(restWord(d))
        case .empty: if d >= model.todayDate, let s = suggestions[d], isRestDay(s) { parts.append("Rest day") }
        }
        return parts.joined(separator: ", ")
    }

    // MARK: Selected day

    private func dayList(_ day: DayDate, workouts: [WorkoutDay], today: DayDate) -> some View {
        let date = day.date(calendar).formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
        return VStack(alignment: .leading, spacing: Theme.near) {
            // Over the words of the card under it, not over its edge.
            Text(day == today ? "Today · \(date)" : date)
                .font(screen.wide ? .title3.bold() : .headline)
                .frame(minHeight: screen.wide ? 44 : nil)
                .padding(.horizontal, Theme.inset)
                .accessibilityAddTraits(.isHeader)
            if !workouts.isEmpty {
                ForEach(workouts.map { LoggedDay(id: "session-\(steady($0.entry))", workout: $0) }) { logged in
                    loggedWorkout(logged.workout, on: day)
                        .padding(.bottom, workouts.count > 1 ? Theme.block - Theme.near : 0)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { spots.workouts[logged.id] = $0 }
                        .id(logged.id)
                        .transition(Theme.unfold)
                }
                if !model.isSample {
                    clearDay(day, of: workouts.map(\.entry))
                        .padding(.top, Theme.section - Theme.near)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { spots.clearDay = $0 }
                        .transition(Theme.unfold)
                }
            } else {
                // One piece, that comes up under the workout as that one closes.
                VStack(alignment: .leading, spacing: 8) { notLogged(day, today: today) }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .transition(Theme.follow(spots.closing))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, Theme.section - Theme.block)
    }

    /// Under the date of a day with no workout in the log.
    @ViewBuilder private func notLogged(_ day: DayDate, today: DayDate) -> some View {
        if day < today {
            let rest = plans.plan(on: day)?.isRest == true
            Text(rest || model.wasRestDay(day) ? restWord(day) : "No workout logged").foregroundStyle(Theme.mid)
                .padding(.horizontal, Theme.inset).padding(.bottom, Theme.near)
            // A rest day can still get a walk or a workout: the editor renames the day when something is added.
            Button("Log workout", systemImage: "plus") {
                editor = DayEditorTarget(mode: .past, date: day,
                    start: PlannedWorkout(date: day, dayName: rest ? restDayName : "", exercises: []))
            }
            .buttonStyle(.second)
        } else {
            upcoming(day)
        }
    }

    /// A name for the workout at `entry` that stays its own when one before it is deleted: every later one moves up a
    /// place in the log, and the next workout of the day was taken for the one deleted.
    private func steady(_ entry: Int) -> Int {
        deleted.reversed().reduce(entry) { place, gone in place >= gone ? place + 1 : place }
    }

    /// At the end of a day with a workout, logged or coming. `what` it holds: once that changes, the first tap is forgotten.
    private func clearDay<What: Equatable>(_ day: DayDate, of what: What) -> some View {
        TapTwiceButton(words: "Clear day", again: "Tap again to clear", other: what) {
            let logged = model.historyByDate[day] ?? []
            var closing = spots.clearDay + Theme.near
            for workout in logged { closing += (spots.workouts["session-\(steady(workout.entry))"] ?? 0) + Theme.near }
            takeAway(closing: closing) {
                let gone = model.clearDayForUndo(day)
                return (gone, gone?.entries)
            }
        }
    }

    /// Edit workout has closed on its Delete: the workout closes up toward the date, what the day holds now comes up
    /// under it, the day in the month loses its mark, and the page glides to its top, all as one movement.
    private func deleteWorkout(_ target: WorkoutEditTarget, dateLine: String) {
        let id = "session-\(steady(target.entry))"
        // Clear day goes with the last one.
        takeAway(closing: (spots.workouts[id] ?? 0) + spots.clearDay + 2 * Theme.near) {
            let before = model.text
            let gone = model.deleteWorkoutForUndo(entry: target.entry, dateLine: dateLine)
            // One emptied first is gone too, with nothing to undo.
            return (gone, model.text == before ? nil : [target.entry])
        }
    }

    /// `closing`: how tall what goes is, down to where the day's next words stand. `delete` gives what Undo needs, and the
    /// places in the log that went, nil when nothing changed.
    private func takeAway(closing: CGFloat, _ delete: () -> (gone: DeletedWorkout?, entries: [Int]?)) {
        spots.closing = closing
        spots.home = nil
        spots.turn += 1
        let turn = spots.turn
        // The page gets shorter at once, and one scrolled down would drop by that in one frame.
        if spots.y > 0 { switcherRoom = spots.y + spots.clear.height }
        // No spring: it runs the height of a workout, and would swing past the date.
        let motion = Theme.motion(.smooth(duration: 0.4))
        withAnimation(motion) {
            let done = delete()
            guard let entries = done.entries else { return }
            switchingName = nil
            deleted += entries
            undo.deleted = done.gone
            // With it, not after: what is next on this day would come in late.
            refreshSuggestions()
        }
        withAnimation(reduceMotion ? nil : motion) { scrollPosition.scrollTo(edge: .top) }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(700))
            if spots.turn == turn { switcherRoom = 0 }
        }
    }

    /// The deleted workout comes back as it was, on its day.
    private func undoDelete(_ gone: DeletedWorkout) {
        withAnimation(reduceMotion ? nil : Theme.snappy) {
            undo.deleted = nil
            guard model.canUndoDelete(gone) else { return }
            if deleted.suffix(gone.entries.count).elementsEqual(gone.entries) { deleted.removeLast(gone.entries.count) }
            model.undoDeleteWorkout(gone)
            let day = gone.date
            if year != day.year || month != day.month {
                way.forward = (day.year, day.month) > (year, month)
                page += 1
                year = day.year
                month = day.month
            }
            jumping = false
            selected = day
            refreshSuggestions()
        }
    }

    /// Today is set up as this workout, and comes on screen. Nothing is logged until Start and Log set.
    private func repeatWorkout(_ entry: Int) {
        guard model.repeatWorkout(entry: entry) else { return }
        route.tab = .today
    }

    private func title(_ name: String, status: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(name).font(.title2.bold()).fontDesign(.rounded).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            Text(status).font(.subheadline.weight(.medium)).foregroundStyle(Theme.mid)
        }
        .padding(.vertical, 8)
        .frame(minHeight: Theme.row)
    }

    /// A day's workout on a tile, as on Today. `rows`: something stands under its title.
    private func dayCard<Content: View>(rows: Bool, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) { content() }
            // The last exercise ends as far from the edge as its words stand from the side.
            .padding(.horizontal, Theme.inset).padding(.bottom, rows ? 5 : 0)
            .frame(maxWidth: .infinity, alignment: .leading)
            .lightsRows(in: Theme.squircle)
            .background(Theme.tile, in: Theme.squircle)
            .contentShape(Theme.squircle)
    }

    private func upcoming(_ day: DayDate) -> some View {
        let saved = model.savedPlan(on: day)
        let name = saved?.dayName ?? suggestions[day]
        let rest = isRestDay(name)
        let workout = saved ?? name.flatMap { rest ? nil : model.suggestedPlan($0, on: day) }
        return VStack(alignment: .leading, spacing: 0) {
            if let name {
                dayCard(rows: workout?.exercises.isEmpty == false && !rest) {
                    // The name switches the workout; the exercises below and Edit plan open the editor.
                    HStack(alignment: .lastTextBaseline, spacing: 8) {
                        Button {
                            if switchingName == day { closeSwitcher { switchingName = nil } }
                            else { openSwitcher(day) }
                        } label: {
                            let title = rest ? restWord(day) : name
                            Text(title).font(.title2.bold()).fontDesign(.rounded)
                                .rolls(title)
                                .accessibilityAddTraits(.isHeader)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.press)
                        .accessibilityHint("Shows the other workouts")
                        if !screen.wide || (workout?.exercises.count ?? 0) > 4 || typeSize.isAccessibilitySize {
                            planShortcut(day)
                                .fixedSize()
                                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        }
                    }
                    .padding(.vertical, 8)
                    .frame(minHeight: Theme.row)
                    .coachMark(.comingDay)
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { spots.titles[day] = $0 }
                    if switchingName == day {
                        nameSwitcher(day, current: rest ? restDayName : name)
                            .transition(Theme.unfold)
                            // Over the exercises under it: those of the workout just picked showed through it as it closed.
                            .zIndex(1)
                    }
                    if let trip = model.trip(on: day) {
                        Text(AwayText.back(trip) + ".").font(.body).fixedSize(horizontal: false, vertical: true)
                            .padding(.bottom, Theme.block)
                            .transition(Theme.unfold)
                    }
                    if let workout, !rest {
                        // Another workout's exercises take over from the last one's.
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(numbered(workout.exercises, by: { $0.name })) { row in
                                let exercise = row.value
                                // Tap an exercise to edit it directly: the editor opens with it expanded.
                                Button { route.historyPlan = PlanTarget(date: day, focus: exercise.name) } label: {
                                    exerciseRow(PeekDay.Row(planned: exercise, id: 0, model), done: false)
                                }
                                .buttonStyle(.row)
                                .transition(Theme.unfold)
                                .accessibilityHint("Edit \(properName(exercise.name)) in the plan")
                            }
                        }
                        .id(name)
                        .transition(Theme.change)
                    }
                }
            } else {
                Text("No workout planned").foregroundStyle(Theme.mid).padding(.horizontal, Theme.inset)
            }
            Button(name == nil ? "Plan day" : "Edit plan") { route.historyPlan = PlanTarget(date: day) }
                .buttonStyle(.second)
                .padding(.top, Theme.block)
            if let name, !rest, !model.isSample, day > model.todayDate || !model.today.started {
                clearDay(day, of: name)
                    .padding(.top, Theme.section)
                    .transition(Theme.unfold)
            }
        }
    }

    /// The list of workouts opens whole: the page moves up just enough to clear the tab bar, as the list unfolds.
    private func openSwitcher(_ day: DayDate) {
        let start = max(0, spots.y)
        spots.home = start
        let shift = spots.shift(for: Self.switcherHeight(switcherNames.count), on: day)
        guard shift > 0 else {
            withAnimation(Theme.spring) { switchingName = day }
            return
        }
        spots.turn += 1
        let turn = spots.turn
        // A page that all fits the screen can't scroll, and drops a scroll asked for while the list unfolds: on a tall
        // phone it stayed where it was. So the room comes first, two frames ahead, and list and page move together.
        switcherRoom = Self.switcherHeight(switcherNames.count) + spots.clear.height
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(34))
            guard spots.turn == turn else { return }
            withAnimation(Theme.spring) { switchingName = day }
            withAnimation(reduceMotion ? nil : Theme.spring) { scrollPosition.scrollTo(y: start + shift) }
            try? await Task.sleep(for: .milliseconds(700))
            if spots.turn == turn { switcherRoom = 0 }
        }
    }

    /// Closes the list, and the page glides back to where it was opened from.
    private func closeSwitcher(_ change: () -> Void) {
        guard let home = spots.home, spots.y > home + 1 else {
            spots.home = nil
            withAnimation(Theme.spring) { change() }
            return
        }
        spots.home = nil
        spots.turn += 1
        let turn = spots.turn
        let room = spots.y + spots.clear.height
        switcherRoom = room
        withAnimation(Theme.spring) { change() }
        withAnimation(reduceMotion ? nil : Theme.spring) { scrollPosition.scrollTo(y: home) }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(40))
            // The workout picked can be shorter than the page was: then to its end.
            let end = max(0, spots.end - room)
            if switchingName == nil, end < home {
                withAnimation(reduceMotion ? nil : Theme.spring) { scrollPosition.scrollTo(y: end) }
            }
            try? await Task.sleep(for: .milliseconds(700))
            if spots.turn == turn { switcherRoom = 0 }
        }
    }

    private static let switcherRow: CGFloat = 48
    private static let switcherInset: CGFloat = 6

    /// The list's height with the space under it, known before it is laid out.
    private static func switcherHeight(_ rows: Int) -> CGFloat {
        CGFloat(rows) * switcherRow + 2 * switcherInset + Theme.group
    }

    private var switcherNames: [String] { model.workoutNames + [restDayName] }

    /// The workouts this day can be, one tap each. Picking one plans it with that workout's suggested exercises.
    private func nameSwitcher(_ day: DayDate, current: String) -> some View {
        VStack(spacing: 0) {
            ForEach(switcherNames, id: \.self) { name in
                let on = normalizeDay(name).key == normalizeDay(current).key
                Button { switchPlan(day, to: name, from: current) } label: {
                    HStack(spacing: 8) {
                        Text(isRestDay(name) ? "Rest" : name).font(.body.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.6)
                        Spacer(minLength: 8)
                        if on { Image(systemName: "checkmark").font(.subheadline.weight(.semibold)) }
                        else if isRestDay(name) { Image(systemName: "bed.double").font(.subheadline.weight(.semibold)) }
                    }
                    .padding(.horizontal, 18)
                    .frame(height: Self.switcherRow)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.row(felt: true))
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.vertical, Self.switcherInset)
        .lightsRows(in: Theme.squircleSmall)
        .background(Theme.well, in: Theme.squircleSmall)
        .overlay(Theme.squircleSmall.strokeBorder(Theme.edge, lineWidth: 1))
        .padding(.bottom, Theme.group)
    }

    private func switchPlan(_ day: DayDate, to name: String, from current: String) {
        closeSwitcher {
            switchingName = nil
            guard normalizeDay(name).key != normalizeDay(current).key else {
                // The suggestion, tapped to keep it.
                guard plans.plan(on: day) == nil else { return }
                let plan = isRestDay(name) ? PlannedWorkout(date: day, dayName: restDayName, exercises: [])
                    : model.suggestedPlan(name, on: day)
                do { try model.savePlan(plan) } catch { StorageProblem.saveFailed("plans", error) }
                return
            }
            if day == model.todayDate { model.selectDay(nil) }
            model.pickWorkout(name, on: day)
        }
    }

    private func loggedWorkout(_ workout: WorkoutDay, on day: DayDate) -> some View {
        let active = workout.entry == model.currentEntry && !model.workoutFinished
        return VStack(alignment: .leading, spacing: 0) {
            dayCard(rows: true) {
                title(workout.dayName ?? "Workout", status: active ? "In progress" : "Completed")
                ForEach(workout.exercises, id: \.key) { exercise in
                    // The row already lists the sets: a tap goes straight to editing the workout.
                    Button {
                        editingWorkout = WorkoutEditTarget(entry: workout.entry, date: day)
                    } label: {
                        exerciseRow(PeekDay.Row(logged: exercise, entry: workout.entry, id: 0, model), done: true)
                    }
                    .buttonStyle(.row)
                    .accessibilityHint("Edit this workout")
                }
                ForEach(Array(model.cardio(on: workout.entry).enumerated()), id: \.offset) { _, bout in
                    cardioRow(bout.name, detail: bout.summary, zones: bout.heartRateZones ?? [])
                }
                ForEach(Array(model.notDone(on: workout.entry).enumerated()), id: \.offset) { _, missed in
                    exerciseRow(PeekDay.Row(notDone: missed, id: 0), done: true)
                }
                if let note = PeekDay.note(workout.entry, model) {
                    exerciseRow(PeekDay.Row(id: 0, name: "Note", texts: [note]), done: true)
                        .accessibilityElement(children: .combine)
                }
            }
            workoutActions(workout, on: day, picture: active || model.isSample ? nil : model.picture(of: workout))
                .padding(.top, Theme.block)
        }
    }

    /// Edit workout (adding, removing and deleting all live in there), Do it again and Share. Where the words don't fit,
    /// Edit is said shorter; the largest text takes two rows.
    private func workoutActions(_ workout: WorkoutDay, on day: DayDate, picture: WorkoutPicture?) -> some View {
        let past = WorkoutEditTarget(entry: workout.entry, date: day)
        // While today has a workout already there is nothing to set up.
        let repeats = model.canRepeat && !model.isSample
        let edit = { (words: String) in
            Button { editingWorkout = past } label: { Label(words, systemImage: "pencil").fixedSize() }
                .buttonStyle(.second)
                .accessibilityLabel("Edit workout")
        }
        let again = Button {
            if model.repeatReplacesPlan(entry: past.entry) { repeating = past } else { repeatWorkout(past.entry) }
        } label: {
            Label("Do it again", systemImage: "repeat").fixedSize()
        }
        .buttonStyle(.second).felt()
        .accessibilityHint("Plans today with these exercises at today’s weights")
        // Offered its room first: shared evenly, its words ran out of their half on a narrow phone.
        .layoutPriority(1)
        let share = picture.map { picture in
            ShareLink(item: picture, preview: SharePreview("\(picture.title), \(picture.date)", image: picture)) {
                Image(systemName: "square.and.arrow.up").dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            }
            .buttonStyle(GlassSquircleStyle(height: Theme.secondHeight, radius: Theme.radiusSecond, inset: 0))
            .frame(width: Theme.secondHeight)
            .accessibilityLabel("Share workout")
        }
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                edit("Edit workout")
                if repeats { again }
                share
            }
            HStack(spacing: 8) {
                edit("Edit")
                if repeats { again }
                share
            }
            VStack(spacing: 8) {
                if repeats { again }
                HStack(spacing: 8) {
                    edit("Edit")
                    share
                }
            }
        }
        // Larger than this the words were wider than the screen.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .coachMark(.editDay, radius: Theme.radiusSecond)
    }

    /// An exercise as on Today: its name, how many sets, and the sets under it as pills or a line each
    /// (Settings > Today's workout).
    private func exerciseRow(_ row: PeekDay.Row, done: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Divider()
            PeekRow(row: row, byRow: model.prefs.finishedLayout == FinishedLayout.rows, done: done, roomy: true)
        }
        .frame(maxWidth: .infinity, minHeight: Theme.tap, alignment: .leading)
        // Always as tall as its text: a day with two workouts squeezed the longer one's rows together.
        .fixedSize(horizontal: false, vertical: true)
        .contentShape(Rectangle())
    }

    /// Cardio has no sets: what was done stands beside the name, or under it.
    private func cardioRow(_ name: String, detail: String, zones: [HeartZone]) -> some View {
        VStack(spacing: 0) {
            Divider()
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(name).font(.body.weight(.medium)).fixedSize()
                    Spacer(minLength: 0)
                    Text(detail).lineSpacing(3).multilineTextAlignment(.trailing).fixedSize()
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text(name).font(.body.weight(.medium))
                    Text(detail)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.subheadline)
            .monospacedDigit()
            .multilineTextAlignment(.leading)
            .padding(.vertical, 12)
            .frame(minHeight: Theme.tap)
            if !zones.isEmpty { HeartZoneBars(zones: zones).padding(.bottom, 14) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

/// The workout just deleted, read only by its bar: the page isn't drawn again as the bar comes and goes.
@MainActor @Observable private final class DeletedWorkoutState {
    var deleted: DeletedWorkout?
}

/// "Pull deleted" or "Pull cleared" with Undo above the tabs for 10 seconds, or until the log changes in another way.
private struct DeletedWorkoutBar: View {
    let state: DeletedWorkoutState
    let margin: CGFloat
    let undo: (DeletedWorkout) -> Void
    @PageModel private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var shown: DeletedWorkout? { state.deleted.flatMap { model.canUndoDelete($0) ? $0 : nil } }

    var body: some View {
        ZStack(alignment: .bottom) {
            if let gone = shown {
                UndoBar(text: "\(gone.name) \(gone.cleared ? "cleared" : "deleted")", icon: "trash",
                        label: "Undo \(gone.cleared ? "clear" : "delete") \(gone.name)", id: gone.id,
                        seconds: 10, margin: margin) {
                    undo(gone)
                } dismiss: { id in
                    if state.deleted?.id == id { state.deleted = nil }
                }
                // Out of the tab bar under it.
                .transition(Theme.grow(.bottom))
            }
        }
        .frame(maxWidth: 640)
        .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: shown?.id)
    }
}

/// A workout under its date, by a name that stays its own (`steady`).
private struct LoggedDay: Identifiable {
    let id: String
    let workout: WorkoutDay
}

/// The day under a finger that slides over the month. Read only by the ring, so that a day crossed moves the ring and
/// nothing else. The workout under the month stays as it is until the finger lifts, however long it rests on a day
/// (Henry, 2027-01-02).
@MainActor @Observable private final class DayUnderFinger {
    private(set) var day: DayDate?

    func over(_ date: DayDate) { if day != date { day = date } }

    /// The day it was on.
    @discardableResult func lifted() -> DayDate? {
        defer { if day != nil { day = nil } }
        return day
    }
}

/// The days under the calendar on one strip (`PageStrip`), moved by one number. As two transitions, each day had a clock of
/// its own: a long workout set off two frames after the one it followed, and half a screen of nothing lay between them
/// (Henry's recording of 2027-01-02).
@MainActor @Observable private final class DayStrip {
    private(set) var pages = PageStrip<DayDate>()
    /// The place the strip is at, or on its way to.
    private(set) var at = 0.0
    /// The least height of it all. A page scrolled down would drop when a long day is gone and a short one stays.
    private(set) var least: CGFloat = 0
    /// Where it is drawn right now, when that was, and how fast it moves, in places a second.
    @ObservationIgnored private var drawn = (at: 0.0, time: 0.0, speed: 0.0)
    /// From one page to the next.
    private(set) var width: CGFloat = 480
    @ObservationIgnored private var top: CGFloat = 0
    @ObservationIgnored private var turn = 0

    init(_ day: DayDate? = nil) {
        if let day { pages.replace(with: day) }
    }

    /// The day is there at once: the first one, or one opened from another screen.
    func stand(on day: DayDate) {
        guard pages.current?.key != day || pages.pages.count > 1 else { return }
        turn += 1
        still {
            least = 0
            pages.replace(with: day, elsewhere: true)
        }
        halt(at: Double(pages.place))
    }

    func slide(to day: DayDate, _ spots: SwitcherSpots) {
        guard let last = pages.current?.key else { return stand(on: day) }
        guard last != day else { return }
        turn += 1
        let turn = turn
        let room = spots.y > 0 ? max(0, spots.clear.maxY - top) : 0
        if Theme.reduceMotion {
            least = room
            withAnimation(Theme.fade) { pages.replace(with: day) }
            return
        }
        // The new day is laid out first, out of sight. The strip sets off once that is done, or its first frames are lost.
        // One on its way waits where it is for that, then goes on at the speed it had: left running, it came out of the
        // wait somewhere else, past the days that were still there.
        let speed = CACurrentMediaTime() - drawn.time < 0.05 ? drawn.speed : 0
        let from = drawn.at
        if at != from { halt(at: from) }
        still {
            least = room
            _ = pages.turn(to: day, forward: day > last, drawn: from)
        }
        Task { @MainActor in
            guard self.turn == turn else { return }
            let way = Double(pages.place) - from
            // No bounce: past its place, the next day would show an empty edge.
            let pace = Animation.interpolatingSpring(duration: 0.32, bounce: 0, initialVelocity: abs(way) > 0.01 ? speed / way : 0)
            withAnimation(pace, completionCriteria: .logicallyComplete) {
                at = Double(pages.place)
            } completion: {
                guard self.turn == turn else { return }
                self.still {
                    self.pages.settle()
                    if spots.y <= 0 { self.least = 0 }
                }
            }
        }
    }

    func measured(_ frame: CGRect) {
        top = frame.minY
        if width != frame.width { width = frame.width }
    }

    func draws(at place: Double) {
        let now = CACurrentMediaTime(), past = now - drawn.time
        // Drawn twice for one frame, it has no speed of its own.
        if past > 0.006 { drawn.speed = past < 0.1 ? (place - drawn.at) / past : 0 } else if place == drawn.at { return }
        drawn.at = place
        if past > 0.006 { drawn.time = now }
    }

    /// Stands at this place. Set with no animation at all, one under way ran on from there.
    private func halt(at place: Double) {
        withAnimation(.linear(duration: 0)) { at = place }
        drawn = (place, 0, 0)
    }

    private func still(_ change: () -> Void) {
        var now = Transaction(animation: nil)
        now.disablesAnimations = true
        withTransaction(now, change)
    }
}

private struct DayPages<Day: View>: View {
    let strip: DayStrip
    let selected: DayDate?
    let margin: CGFloat
    @ViewBuilder let day: (DayDate) -> Day
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .top) {
            ForEach(strip.pages.pages) { page in
                let live = page.key == selected
                DayPage(day: page.key, live: live, content: day)
                    .equatable()
                    .allowsHitTesting(live)
                    .accessibilityHidden(!live)
                    .offset(x: CGFloat(page.place) * strip.width)
                    .transition(reduceMotion ? Theme.settle : .identity)
            }
        }
        .frame(maxWidth: .infinity, minHeight: strip.least, alignment: .top)
        .modifier(StripMoves(strip: strip))
        .padding(.horizontal, margin)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { strip.measured($0) }
        .clipped()
        .padding(.horizontal, -margin)
    }
}

/// A day on the strip. One that leaves keeps the look it had: drawn again, it took time from the slide.
private struct DayPage<Content: View>: View, Equatable {
    let day: DayDate
    let live: Bool
    let content: (DayDate) -> Content

    nonisolated static func == (a: DayPage, b: DayPage) -> Bool { a.day == b.day && !b.live }

    var body: some View { content(day) }
}

/// Alone in reading where the strip is going, so that the days on it are not drawn again when it sets off.
private struct StripMoves: ViewModifier {
    let strip: DayStrip
    func body(content: Content) -> some View { content.modifier(StripStep(at: strip.at, strip: strip)) }
}

private struct StripStep: ViewModifier, Animatable {
    var at: Double
    let strip: DayStrip
    var animatableData: Double {
        get { at }
        set { at = newValue }
    }

    func body(content: Content) -> some View {
        let _ = { strip.draws(at: at) }()
        content.offset(x: -CGFloat(at) * strip.width)
    }
}

/// The ring around the day picked. It glides from day to day within a month, and goes with its month.
private struct DayRing: View {
    let finger: DayUnderFinger
    let selected: DayDate?
    let cells: [DayDate?]
    let stride: CGFloat
    let rowHeight: CGFloat
    let size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let day = finger.day ?? selected, let i = cells.firstIndex(of: day) {
            Circle().strokeBorder(Theme.text, lineWidth: 2.5)
                .frame(width: min(stride - 1, size), height: min(rowHeight, size))
                .position(x: (CGFloat(i % 7) + 0.5) * stride - 2, y: (CGFloat(i / 7) + 0.5) * rowHeight)
                .animation(reduceMotion ? nil : HistoryScreen.ring, value: i)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

/// A tick for every day crossed or picked.
private struct DayFelt: ViewModifier {
    let finger: DayUnderFinger
    let selected: DayDate?

    func body(content: Content) -> some View {
        content.sensoryFeedback(.selection, trigger: finger.day ?? selected)
    }
}

/// A day in the month. Drawn again only when it looks different, not for every other day picked.
private struct DayCell: View, Equatable {
    enum Mark { case empty, done, coming, rest }

    let day: DayDate
    let mark: Mark
    let isToday: Bool
    /// Its workout's color; nil with the Plain setting.
    let color: Color?
    /// For VoiceOver, after the date.
    let says: String
    /// How large its number is.
    let number: CGFloat
    /// Its circle, and its row.
    let size: CGFloat
    let height: CGFloat
    /// Left out of `==`: it does the same for the same day.
    let pick: () -> Void

    nonisolated static func == (a: DayCell, b: DayCell) -> Bool {
        a.day == b.day && a.mark == b.mark && a.isToday == b.isToday && a.color == b.color && a.says == b.says
            && a.number == b.number && a.size == b.size && a.height == b.height
    }

    var body: some View {
        let fill = color ?? .plainDay
        let line = color?.readable(on: Theme.tile) ?? Theme.mid
        // Today with a workout wears its color as a ring, and its own circle draws in to make room.
        let ringed = isToday && (mark == .done || mark == .coming)
        let date = day.date(.log).formatted(.dateTime.month(.wide).day())
        Button(action: pick) {
            Text("\(day.day)")
                // Smaller inside the ring by its font, so the two digits keep the gap that goes with their size.
                .font(.system(size: number * (ringed ? 0.91 : 1), weight: isToday ? .bold : .semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(isToday ? Theme.onText : mark == .done ? fill.inkOnTop : Theme.text)
                .frame(maxWidth: ringed ? size - 11 : size)
                .frame(height: size)
                .background {
                    // Today stays today; its check once logged is drawn over the ring (`grid`).
                    if isToday {
                        ZStack {
                            if ringed {
                                Circle().strokeBorder(mark == .done ? fill : line, lineWidth: 3.5)
                                    .transition(Theme.grow())
                            }
                            Circle().fill(Theme.text).padding(ringed ? 4.5 : 0)
                        }
                        .frame(width: size, height: size)
                    } else if mark == .done || mark == .coming {
                        // A little smaller than the ring, which stays clear around it.
                        DayMark(shape: Circle(), done: mark == .done, fill: fill,
                                line: line, behind: Theme.tile)
                            .frame(width: size - 2, height: size - 2)
                            .transition(Theme.grow())
                    }
                }
                .frame(maxWidth: .infinity, minHeight: height)
                .contentShape(Rectangle())
        }
        .buttonStyle(.press)
        .accessibilityLabel(says.isEmpty ? date : "\(date), \(says)")
    }
}

/// One place in the month: a day, or an empty place before the 1st.
private struct GridDay: Identifiable {
    let index: Int
    let day: DayDate?
    var id: String { day.map { "\($0.year)-\($0.month)-\($0.day)" } ?? "blank-\(index)" }
}

/// A set in a past workout, tapped to fix.
private struct PastEdit: Identifiable {
    let entry: Int
    let name: String
    let index: Int
    let set: SetInput
    var id: String { "\(entry)-\(name)-\(index)" }
}

/// Where the workout list opens and the part of the screen clear of the bars, kept outside the view's state: they
/// change with every frame of a scroll.
private final class SwitcherSpots {
    /// The page as laid out. It runs on under the tab bar.
    var clear: CGRect = .zero
    /// The bottom of each day's title, which the list opens under.
    var titles: [DayDate: CGFloat] = [:]

    /// How tall each workout on the page is, and the one being deleted with the gap under it.
    var workouts: [String: CGFloat] = [:]
    var closing: CGFloat = 0
    /// Clear day under a day's workouts, with the gap over it.
    var clearDay: CGFloat = 0

    /// How far the page is scrolled, and how far it can be.
    var y: CGFloat = 0
    var end: CGFloat = 0
    /// Where the page was when the list opened.
    var home: CGFloat?
    /// Counts the list's openings and closings, so that one's late steps never touch the next one's.
    var turn = 0

    /// How far the page has to move up for a list this tall to stand clear of the tab bar.
    @MainActor func shift(for height: CGFloat, on day: DayDate) -> CGFloat {
        guard let top = titles[day] else { return 0 }
        let over = top + height - min(clear.maxY, TabBarEdge.top ?? clear.maxY)
        // Too many workouts for the room under the page's bar: from the first one down.
        return max(0, min(over, top - clear.minY - 64))
    }
}

/// Where the tab bar stands, for what has to stay clear of it.
enum TabBarEdge {
    /// The top edge of the tab bar along the bottom of the screen; nil where the tabs stand at the side.
    @MainActor static var top: CGFloat? {
        let windows = UIApplication.shared.connectedScenes.flatMap { ($0 as? UIWindowScene)?.windows ?? [] }
        for window in windows {
            guard let root = window.rootViewController, let bar = tabs(in: root)?.tabBar, bar.window != nil else { continue }
            let top = bar.convert(bar.bounds, to: nil).minY
            if top > window.bounds.midY { return top }
        }
        return nil
    }

    @MainActor private static func tabs(in controller: UIViewController) -> UITabBarController? {
        if let found = controller as? UITabBarController { return found }
        for child in controller.children { if let found = tabs(in: child) { return found } }
        return nil
    }
}

/// Notes how far a page is scrolled without redrawing it.
private struct ScrollWatch: ViewModifier {
    let spots: SwitcherSpots

    func body(content: Content) -> some View {
        content.onScrollGeometryChange(for: CGPoint.self) {
            CGPoint(x: $0.contentOffset.y + $0.contentInsets.top,
                    y: $0.contentSize.height + $0.contentInsets.top + $0.contentInsets.bottom - $0.bounds.height)
        } action: { _, now in
            spots.y = now.x
            spots.end = now.y
        }
    }
}
