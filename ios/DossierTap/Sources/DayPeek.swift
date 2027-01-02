import DossierCore
import SwiftUI

/// Weekday inspection is transient. Only the presentation changes; today's plan,
/// current session and primary action always belong to the original date.
@MainActor @Observable final class DayPeek {
    nonisolated static let space = "today.page"

    struct Week {
        let days: [WeekDay]
        let today: String?
        let tight: Bool
        let big: Bool
        let plan: PlannedWorkout?
        let headroom: CGFloat
        let frame: CGRect
        let floor: CGFloat?
        /// May include the previous/next week controls above the tiles.
        let top: CGFloat
        var dissolvesAt: CGFloat? { floor.flatMap { frame.maxY + 4 > $0 ? $0 : nil } }
    }

    private(set) var week: Week?
    private(set) var open: Int?
    /// The day whose tap began this: its tile is still coming up from under the finger.
    private(set) var first: Int?
    /// A card for each day of the week, kept from one tap to the next.
    @ObservationIgnored private var cards: [Int: PeekCard] = [:]
    @ObservationIgnored private weak var stage: PeekStage?
    @ObservationIgnored private var slot: WeekdaySlot?
    @ObservationIgnored var openHistory: ((DayDate) -> Void)?
    /// Current week and model while Today is visible.
    @ObservationIgnored var upcoming: (() -> (Week, AppModel)?)?
    @ObservationIgnored private var wait: Timer?
    /// The days left to prepare before the next tap.
    @ObservationIgnored private var due: [Int] = []

    /// The main card may move in a scroll view without changing the week.
    func place(in slot: WeekdaySlot?) {
        guard slot != self.slot else { return }
        self.slot = slot
        if week != nil {
            clear()
        } else {
            getReady()
        }
    }

    // MARK: Ready before the tap

    func take(_ new: PeekStage) {
        clear()
        cards = [:]
        stage = new
        new.changed = { [weak self] in self?.getReady() }
    }

    /// Something changed that a card may show. All of them are looked at again once nobody touches the screen, one at a
    /// time: laying one out takes longer than a frame. Also with a day open: those not ready yet were laid out at the tap.
    func getReady() {
        due = []
        look(in: 0.4) { peek in
            guard let (week, _) = peek.upcoming?() else { return }
            let today = week.days.firstIndex { $0.isToday } ?? 0
            peek.due = week.days.indices.sorted { abs($0 - today) < abs($1 - today) }
            peek.next()
        }
    }

    private func next() {
        guard !due.isEmpty else { return }
        look(in: 0.05) { peek in
            guard let (week, model) = peek.upcoming?(), !peek.due.isEmpty else { return }
            let index = peek.due.removeFirst()
            if week.days.indices.contains(index) { _ = peek.card(index, in: week, model) }
            peek.next()
        }
    }

    private func look(in time: TimeInterval, _ work: @escaping @MainActor (DayPeek) -> Void) {
        wait?.invalidate()
        guard stage?.window != nil else { return }
        // In the default mode only: never under a finger that scrolls, nor while a list still runs on.
        wait = Timer.scheduledTimer(withTimeInterval: time, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                // Out of sight: Today says so when it is back.
                guard let self, self.stage?.window != nil, self.upcoming?() != nil else { return }
                let calm = LaunchGate.isCalm
                    && ProcessInfo.processInfo.systemUptime - FullRate.lastTouch > 0.6
                if calm { work(self) } else { self.look(in: 0.4, work) }
            }
        }
    }

    private func card(_ index: Int, in week: Week, _ model: AppModel) -> PeekCard? {
        guard let stage, let area = slot?.visible(above: week.top) else { return nil }
        let day = PeekDay(week.days[index], today: week.today, plan: week.plan, model: model)
        let card = cards[index] ?? PeekCard()
        if cards[index] == nil {
            cards[index] = card
            stage.add(card)
        }
        card.fill(PeekCard.Look(day: day, byRow: model.prefs.finishedLayout == FinishedLayout.rows,
                                size: area.size, type: stage.type)) { [weak self] in
            self?.openHistory?(day.date)
        }
        return card
    }

    // MARK: Taps

    func tap(_ index: Int, in tapped: Week, _ model: AppModel) {
        let current = week ?? tapped
        guard current.days.indices.contains(index) else { return }
        if open == index {
            close()
            return
        }
        // When almost the entire plan has been scrolled away, go directly to the full day.
        guard let stage, let area = slot?.visible(above: current.top),
              let card = card(index, in: current, model) else {
            openHistory?(current.days[index].date)
            return
        }
        wait?.invalidate()
        if week == nil {
            week = current
            first = index
        }
        let direction: CGFloat = index > (open ?? index) ? 1 : -1
        open = index
        stage.show(card, in: area, fraction: (CGFloat(index) + 0.5) / CGFloat(current.days.count),
                   direction: direction)
        AccessibilityNotification.ScreenChanged().post()
        getReady()
    }

    func close() {
        guard open != nil else { return }
        open = nil
        guard let stage else { clear(); return }
        stage.close { [weak self] in
            self?.week = nil
            self?.first = nil
            self?.getReady()
        }
    }

    func clear() {
        guard week != nil else { return }
        stage?.clear()
        open = nil
        week = nil
        first = nil
        getReady()
    }
}

// MARK: - What a day holds

/// One day's workout, worded once when the day is tapped.
struct PeekDay: Equatable {
    struct Line: Equatable {
        /// "185 × 8", for a pill.
        let short: String
        /// "185 lb for 8 reps", for a line of its own.
        let long: String
        /// Nil for a warm-up.
        let number: Int?
        /// "↓ 185 lb for 7 reps", each on a line under the set.
        var drops: [String] = []
    }

    struct Row: Equatable, Identifiable {
        let id: Int
        var name = ""
        var count: String?
        var lines: [Line] = []
        var texts: [String] = []
        /// The first row of a second workout on the same day: its name.
        var heading: String?
    }

    let date: DayDate
    var title = ""
    enum Status: String {
        case completed = "Completed"
        case inProgress = "In progress"
    }
    var status: Status?
    /// Logged lines use the filled style even while the session is in progress.
    var done: Bool { status != nil }
    var rows: [Row] = []
    /// Said instead of exercises.
    var text: String?

    @MainActor init(_ day: WeekDay, today: String?, plan: PlannedWorkout?, model: AppModel) {
        date = day.date
        let logged = model.historyByDate[day.date] ?? []
        if !logged.isEmpty {
            read(logged, model)
        } else if day.isToday, let today {
            // What Today shows, also when another workout was picked there.
            if isRestDay(today) {
                rest(model)
            } else {
                read(plan ?? model.suggestedPlan(today, on: date), model)
            }
        } else {
            switch model.dayContents(date) {
            case let .logged(workouts): read(workouts, model)
            case let .workout(workout, planned: _): read(workout, model)
            case .rest: rest(model)
            case .missed:
                if model.trip(on: date) != nil {
                    rest(model)
                } else if model.wasRestDay(date) {
                    title = "Rest day"
                } else {
                    title = "No workout logged"
                }
            case .nothing: title = "Nothing planned"
            }
        }
    }

    /// A rest day, or a day of a trip.
    @MainActor private mutating func rest(_ model: AppModel) {
        guard let trip = model.trip(on: date) else { return title = "Rest day" }
        title = "Away"
        if trip.upperBound >= model.todayDate { text = AwayText.back(trip) + "." }
    }

    @MainActor private mutating func read(_ workouts: [WorkoutDay], _ model: AppModel) {
        let going = workouts.contains { $0.entry == model.currentEntry } && !model.workoutFinished
        status = going ? .inProgress : .completed
        title = workouts.first?.dayName ?? "Workout"
        for (place, workout) in workouts.enumerated() {
            let from = rows.count
            for exercise in workout.exercises {
                rows.append(Row(logged: exercise, entry: workout.entry, id: rows.count, model))
            }
            for bout in model.cardio(on: workout.entry) {
                rows.append(Row(id: rows.count, name: bout.name, texts: [bout.summary]))
            }
            for missed in model.notDone(on: workout.entry) { rows.append(Row(notDone: missed, id: rows.count)) }
            if let note = Self.note(workout.entry, model) {
                rows.append(Row(id: rows.count, name: "Note", texts: [note]))
            }
            if place > 0, rows.count > from { rows[from].heading = workout.dayName ?? "Workout" }
        }
    }

    @MainActor private mutating func read(_ workout: PlannedWorkout, _ model: AppModel) {
        title = workout.dayName.isEmpty ? "Workout" : workout.dayName
        rows = workout.exercises.enumerated().map { Row(planned: $1, id: $0, model) }
        if let note = workout.note { rows.append(Row(id: rows.count, name: "Note", texts: [note])) }
        if workout.exercises.isEmpty {
            text = isClassDay(workout.dayName) ? ClassHeartWords.plan
                : isCardioDay(workout.dayName) ? "Choose the activity and duration when you train." : "No exercises yet."
        }
    }

    /// The workout's own note ("Note: ..." in the log).
    @MainActor static func note(_ entry: Int, _ model: AppModel) -> String? {
        guard model.doc.entries.indices.contains(entry) else { return nil }
        let lines = model.doc.entries[entry].lines.filter { $0.kind == .note }
            .map { $0.text.trimmingCharacters(in: .whitespaces) }
        guard let line = lines.last(where: { $0.lowercased().hasPrefix("note:") }) else { return nil }
        let text = line.dropFirst("note:".count).trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? nil : text
    }
}

extension PeekDay.Row {
    /// An exercise as it was done: its warm-ups, then its sets, then what was written on it and on its sets. Also a
    /// day's rows in History.
    @MainActor init(logged exercise: TodayExercise, entry: Int, id: Int, _ model: AppModel) {
        self.init(id: id, name: properName(exercise.name))
        let scale = model.scale(for: exercise.name), unit = model.unit(exercise.name)
        let warmups = model.warmups(entry: entry, exercise.name)
        lines = warmups.map {
            PeekDay.Line(short: Format.short(scale.set($0)), long: Format.set(scale.set($0), units: unit), number: nil)
        }
        lines += exercise.sets.enumerated().map { index, set in
            let rpe = model.prefs.rpeOn ? exercise.rpe(index).map { " " + AdvancedFormat.rpe($0) } ?? "" : ""
            return PeekDay.Line(short: Format.short(scale.set(set), after: rpe),
                                long: Format.set(scale.set(set.plain), units: unit) + rpe, number: index + 1,
                                drops: set.drops.map { Format.dropLine(scale.set($0), units: unit) })
        }
        count = exercise.sets.isEmpty ? "Warm-up"
            : Format.setCount(exercise.sets.count) + (Self.weighed(warmups + exercise.sets) ? " · \(unit)" : "")
        if let note = exercise.note { texts.append(note) }
        for index in exercise.sets.indices {
            if let note = exercise.setNote(index) { texts.append("Set \(index + 1): \(note)") }
        }
    }

    /// One that couldn't be done, and why.
    init(notDone missed: NotDone, id: Int) {
        self.init(id: id, name: properName(missed.name))
        count = "Not done"
        if !missed.reason.isEmpty { texts = [missed.reason] }
    }

    /// An exercise still to come.
    @MainActor init(planned exercise: PlannedExercise, id: Int, _ model: AppModel) {
        self.init(id: id, name: properName(exercise.name))
        let scale = model.scale(for: exercise.name), unit = model.unit(exercise.name)
        lines = exercise.sets.enumerated().map { number, set in
            let rpe = model.prefs.rpeOn ? exercise.rpe(number).map { " " + AdvancedFormat.rpe($0) } ?? "" : ""
            return PeekDay.Line(short: Format.short(scale.set(set), after: rpe),
                                long: Format.set(scale.set(set), units: unit) + rpe, number: number + 1)
        }
        count = exercise.sets.isEmpty ? (cardioSpec(exercise.name) == nil ? "No sets yet" : "Cardio")
            : Format.setCount(exercise.sets.count) + (Self.weighed(exercise.sets) ? " · \(unit)" : "")
        if let note = exercise.note { texts = [note] }
    }

    /// A weight in it that needs its unit said.
    private static func weighed(_ sets: [SetInput]) -> Bool {
        sets.contains { if case .number = $0.weight { return true } else { return false } }
    }
}

// MARK: - The week in the page

/// The week as seven tiles. A tap on one shows its workout, a sideways swipe turns to another week.
struct WeekStrip: View {
    /// This week. The others come from the model.
    let days: [WeekDay]
    let today: String?
    let tight: Bool
    let big: Bool
    let plan: PlannedWorkout?
    var perch: AnyView? = nil
    var headroom: CGFloat = 0
    @PageModel private var model: AppModel
    @Environment(AppRoute.self) private var route
    @Environment(DayPeek.self) private var peek
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.verticalSizeClass) private var vSize
    @State private var place = Place()
    @State private var slide = WeekSlide()

    /// Where the week is on the page. A class: scrolling must not redraw the week.
    private final class Place {
        var top: CGFloat = 0
        var frame = CGRect.zero
        var floor: CGFloat?
    }

    private struct Spot: Equatable {
        var frame: CGRect
        var floor: CGFloat?
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            WeekWords(slide: slide, days: days(of:), today: model.todayDate) { getReady() }
            perch
            tiles
        }
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(DayPeek.space)).minY } action: { top in
            place.top = top
        }
        .onAppear { getReady() }
        .onChange(of: Shown(days: days, today: today, plan: plan, tight: tight, big: big,
                        headroom: headroom)) { _, _ in getReady() }
        .onReceive(model.objectWillChange) { _ in peek.getReady() }
        .onChange(of: route.tab) { _, tab in
            if tab == .today { return peek.getReady() }
            // This week again by the time Today comes back, changed once it is out of sight.
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(0.7))
                if route.tab != .today { slide.reset() }
            }
        }
        .onChange(of: model.todayDate) { _, _ in slide.reset() }
    }

    private func days(of week: Int) -> [WeekDay] { week == 0 ? days : model.weekStrip(week) }

    /// The days of the week showing. Not read while the strip is drawn: it would be drawn again at every week swiped past.
    private var shown: [WeekDay] { days(of: slide.week) }

    private var tiles: some View {
        let screen = ScreenSize(horizontal: hSize, vertical: vSize)
        // To the edge of the screen on a phone; beside another column only as far as that one lets it (`paneInset`).
        return WeekPages(slide: slide, weeks: model.weeksToShow, edge: screen.columns ? 8 : screen.margin) { page in
            WeekTiles(days: days(of: page), today: today, tight: tight, big: big, headroom: headroom,
                      rising: nil) { index in
                let shown = self.shown
                guard shown.indices.contains(index), place.frame.width > 0 else { return }
                peek.tap(index, in: week, model)
            }
        }
        .onGeometryChange(for: Spot.self) { geo in
            let frame = geo.frame(in: .named(DayPeek.space))
            return Spot(frame: frame, floor: geo.bounds(of: .scrollView).map { frame.minY + $0.maxY })
        } action: { spot in
            place.frame = spot.frame
            place.floor = spot.floor
            if let week = peek.week, week.frame != spot.frame { peek.clear() }
            if peek.week == nil { peek.getReady() }
        }
    }

    private var week: DayPeek.Week {
        DayPeek.Week(days: shown, today: today, tight: tight, big: big, plan: plan,
                     headroom: headroom, frame: place.frame, floor: place.floor, top: place.top)
    }

    /// Has the days laid out before one is tapped, as this strip now shows them.
    private func getReady() {
        let days = shown
        peek.upcoming = { [route, model, place, days, today, tight, big, plan, headroom] in
            guard route.tab == .today, !days.isEmpty, place.frame.width > 0 else { return nil }
            return (DayPeek.Week(days: days, today: today, tight: tight, big: big, plan: plan,
                                 headroom: headroom, frame: place.frame, floor: place.floor, top: place.top), model)
        }
        peek.getReady()
    }

    private struct Shown: Equatable {
        let days: [WeekDay]
        let today: String?
        let plan: PlannedWorkout?
        let tight, big: Bool
        let headroom: CGFloat
    }
}

/// The tiles themselves: in the page, and once more over the open card.
private struct WeekTiles: View {
    let days: [WeekDay]
    let today: String?
    let tight: Bool
    let big: Bool
    let headroom: CGFloat
    /// The day whose tap brought this copy up: it goes on from where the finger left the one under it.
    let rising: Int?
    var selection: Int? = nil
    let tap: (Int) -> Void
    @PageModel private var model: AppModel

    var body: some View {
        // Once for the week, not for each of its days.
        let colors = model.dayColorsShown
        HStack(spacing: WeekTiles.gap(big)) {
            ForEach(Array(days.enumerated()), id: \.element.date) { index, day in
                Button { tap(index) } label: {
                    WeekCell(day: day, todayName: today, tight: tight, colors: colors, big: big,
                             headroom: headroom, inspecting: selection.map { $0 == index })
                }
                .buttonStyle(.press)
                .modifier(Released(on: rising == index))
            }
        }
        .overlay {
            if let selection, days.indices.contains(selection) {
                GeometryReader { geo in
                    let gap = Self.gap(big)
                    let width = max(0, (geo.size.width + gap) / CGFloat(days.count) - gap)
                    let today = days[selection].isToday
                    let shape = RoundedRectangle(cornerRadius: big ? Theme.radiusMedium : Theme.radiusSmall,
                                                 style: .continuous)
                    shape.fill(Theme.line(today ? 0 : 0.045, strong: today ? 0 : 0.10))
                        .overlay {
                            shape.strokeBorder(today ? Theme.onText : Theme.ink, lineWidth: 1.33)
                                .padding(today ? 2 : 0)
                        }
                        .frame(width: width, height: geo.size.height)
                        .offset(x: CGFloat(selection) * (width + gap))
                        .animation(Theme.motion(.smooth(duration: 0.235), instant: true), value: selection)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
    }

    nonisolated static func gap(_ big: Bool) -> CGFloat { big ? 8 : 4 }
}

/// The rest of a press that began on another copy of the button (see `FluidButtonStyle`).
private struct Released: ViewModifier {
    let on: Bool
    @State private var up = false

    func body(content: Content) -> some View {
        content
            // A day in the strip is about 48 points across, not measured yet as this copy comes up.
            .scaleEffect(on && !up && !Theme.reduceMotion ? 1 - PressScale.depth(48) : 1)
            .onAppear {
                guard on else { return }
                withAnimation(PressScale.back) { up = true }
            }
    }
}

// MARK: - Over the page

extension View {
    /// On Today's page: the open day over it, everything else out of VoiceOver's way meanwhile.
    @MainActor func showsDayPeek(_ peek: DayPeek) -> some View {
        modifier(BehindPeek(peek: peek))
            .receivesWeekdaySlot(peek)
            .overlay { DayPeekLayer(peek: peek) }
            .environment(peek)
            .coordinateSpace(.named(DayPeek.space))
    }
}

private struct BehindPeek: ViewModifier {
    let peek: DayPeek
    func body(content: Content) -> some View { content.accessibilityHidden(peek.open != nil) }
}

private struct DayPeekLayer: View {
    let peek: DayPeek
    @PageModel private var model: AppModel
    @Environment(AppRoute.self) private var route

    var body: some View {
        GeometryReader { page in
            let week = peek.week
            ZStack(alignment: .topLeading) {
                if week != nil {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { peek.close() }
                        .simultaneousGesture(DragGesture(minimumDistance: 14).onChanged { drag in
                            // Someone scrolling Today is done with the day; a sideways swipe still changes tabs.
                            if abs(drag.translation.height) > abs(drag.translation.width) { peek.close() }
                        })
                        .allowsHitTesting(peek.open != nil)
                        .accessibilityHidden(true)
                        .transition(.identity)
                }
                // Hosts are kept warm under the card. The backdrop never intercepts a scroll inside it.
                PeekStageView(peek: peek) { route.openDay($0) }
                    .frame(width: page.size.width, height: page.size.height)
                    .allowsHitTesting(peek.open != nil)
                    .zIndex(1)
                if let week {
                    WeekTiles(days: week.days, today: week.today, tight: week.tight, big: week.big,
                              headroom: week.headroom, rising: peek.first, selection: peek.open) {
                        peek.tap($0, in: week, model)
                    }
                    .frame(width: week.frame.width, height: week.frame.height)
                    .offset(x: week.frame.minX, y: week.frame.minY)
                    .frame(width: page.size.width, height: page.size.height, alignment: .topLeading)
                    .modifier(PeekFloor(floor: week.dissolvesAt))
                    .transition(.identity)
                    .zIndex(2)
                }
            }
            .frame(width: page.size.width, height: page.size.height, alignment: .topLeading)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(week == nil ? [] : .isModal)
            .accessibilityAction(.escape) { peek.close() }
            .accessibilityHidden(week == nil)
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { old, new in
            // Turned, or opened out: the week is somewhere else.
            if old != .zero, old != new { peek.clear() }
        }
        .onChange(of: route.tab) { _, tab in
            // The selected workout leaves with Today and is gone by the time Today comes back.
            guard tab != .today else { return }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(0.7))
                if route.tab != .today { peek.clear() }
            }
        }
        .onChange(of: model.todayDate) { _, _ in peek.clear() }
        .onChange(of: model.workoutFinished) { _, _ in peek.clear() }
        .onChange(of: model.sessionActive) { _, _ in peek.clear() }
    }
}

/// Where a long page ends above its pinned button, the tiles over it dissolve like the page's own (`fadesOutAtBottom`).
private struct PeekFloor: ViewModifier {
    let floor: CGFloat?

    func body(content: Content) -> some View {
        if let floor {
            content.mask {
                VStack(spacing: 0) {
                    Rectangle().padding(.top, -300)
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 14)
                }
                .frame(height: max(14, floor))
                .frame(maxHeight: .infinity, alignment: .top)
            }
        } else {
            content
        }
    }
}

// MARK: - The selected workout

struct PeekPage: View {
    let day: PeekDay
    /// Preserve the preferred row or inline set layout.
    let byRow: Bool
    let open: () -> Void

    var body: some View {
        Group {
            if day.rows.isEmpty && day.text == nil {
                // A rest day's words stand where a workout's name does (Henry, 2027-01-02), not halfway down the card.
                header.frame(maxHeight: .infinity, alignment: .top)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        header
                        rows
                    }
                    .padding(.bottom, 5)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.hidden)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(Theme.text)
        .contentShape(Rectangle())
        .onTapGesture { open() }
    }

    private var header: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                title.fixedSize()
                Spacer(minLength: 0)
                status.fixedSize()
            }
            VStack(alignment: .leading, spacing: 6) {
                title
                status
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Theme.inset)
        .padding(.vertical, 11)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits([.isHeader, .isButton])
        .accessibilityIdentifier("today.week.detail")
        .accessibilityHint("Opens this day in History")
        .accessibilityAction { open() }
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(day.title).font(.title2.bold()).fontDesign(.rounded)
            Text(day.date.date().formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                .font(.subheadline.weight(.medium)).foregroundStyle(Theme.mid)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var status: some View {
        if let status = day.status {
            if status == .completed {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill").font(.body).accessibilityHidden(true)
                    Text(status.rawValue).font(.subheadline.weight(.semibold))
                }
                .foregroundStyle(Theme.finished)
            } else {
                Text(status.rawValue).font(.subheadline.weight(.semibold))
            }
        }
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let text = day.text {
                VStack(alignment: .leading, spacing: 0) {
                    Divider()
                    Text(text).font(.callout).padding(.top, 12).padding(.bottom, 10)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            ForEach(day.rows) { row in
                VStack(alignment: .leading, spacing: 0) {
                    if let heading = row.heading {
                        Text(heading).font(.title3.bold()).fontDesign(.rounded)
                            .padding(.top, 10).padding(.bottom, 6)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Divider()
                    PeekRow(row: row, byRow: byRow, done: day.done, roomy: false, lifted: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Theme.inset)
    }
}

/// The edge of a set that is still to come: an outline, where a done one is filled (as `SetPill` on Today).
private struct PlannedEdge: View {
    var body: some View { Capsule().strokeBorder(Theme.mid, lineWidth: 1) }
}

/// One exercise with its sets: in an open day on Today, and in a day's workout in History.
struct PeekRow: View {
    let row: PeekDay.Row
    let byRow: Bool
    let done: Bool
    let roomy: Bool
    /// The weekday card uses text with hairline separators. History keeps its own set pills.
    var lifted = false

    /// The sets, or what stands in their place ("Not done").
    private var spokenLines: [String] {
        if row.lines.isEmpty { return row.count.map { [$0] } ?? [] }
        return row.lines.map { ([($0.number == nil ? "warm-up " : "") + $0.long]
            + $0.drops.map { $0.replacingOccurrences(of: "\u{2193}", with: "then") }).joined(separator: ", ") }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(row.name)
                    .font((lifted ? Font.callout : roomy ? .body : .subheadline).weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if let count = row.count {
                    Text(count).font(roomy ? .subheadline : .footnote).foregroundStyle(Theme.mid).fixedSize()
                }
            }
            if byRow, !row.lines.isEmpty {
                VStack(alignment: .leading, spacing: roomy ? 5 : 2) {
                    ForEach(Array(row.lines.enumerated()), id: \.offset) { _, line in
                        HStack(spacing: 10) {
                            Text(line.number.map(String.init) ?? "W").font(.caption2.bold())
                                .frame(width: 22, height: 22)
                                .background { if done { Circle().fill(Theme.text.opacity(0.12)) } }
                                .overlay { if !done { PlannedEdge() } }
                            Text(line.long).font((roomy ? Font.subheadline : .footnote).monospacedDigit())
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .foregroundStyle(line.number == nil ? Theme.mid : Theme.text)
                        ForEach(Array(line.drops.enumerated()), id: \.offset) { _, drop in
                            Text(drop).font((roomy ? Font.subheadline : .footnote).monospacedDigit())
                                .foregroundStyle(Theme.mid)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.leading, 32)
                        }
                    }
                }
                .padding(.top, 6)
            } else if !row.lines.isEmpty {
                if lifted {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) {
                            ForEach(Array(row.lines.enumerated()), id: \.offset) { index, line in
                                if index > 0 {
                                    Rectangle().fill(Theme.line(0.28, strong: 0.6))
                                        .frame(width: 0.67, height: 12)
                                        .accessibilityHidden(true)
                                }
                                Text(line.number == nil ? "W " + line.short : line.short)
                                    .font(.subheadline.monospacedDigit())
                                    .foregroundStyle(line.number == nil ? Theme.mid : Theme.line(0.82, strong: 1))
                            }
                        }
                        .fixedSize()
                        // Many sets, large type or long drop sets wrap as whole units.
                        pills
                    }
                    .padding(.top, 4)
                } else {
                    pills.padding(.top, roomy ? 7 : 5)
                }
            }
            ForEach(Array(row.texts.enumerated()), id: \.offset) { _, text in
                Text(text).font((roomy ? Font.subheadline : .footnote).monospacedDigit())
                    .foregroundStyle(row.lines.isEmpty ? Theme.text : Theme.mid)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, roomy ? 6 : 4)
            }
        }
        .padding(.top, lifted ? 8 : roomy ? 10 : 6)
        .padding(.bottom, lifted ? 8 : roomy ? 15 : 9)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(([row.name] + spokenLines + row.texts)
            .joined(separator: ", "))
    }

    private var pills: some View {
        PillFlow(spacing: roomy ? 8 : 5) {
            ForEach(Array(row.lines.enumerated()), id: \.offset) { _, line in
                Text(line.number == nil ? "W " + line.short : line.short)
                    .font((roomy ? Font.subheadline : .footnote).weight(.medium).monospacedDigit())
                    .foregroundStyle(line.number == nil ? Theme.mid : Theme.text)
                    .lineLimit(line.drops.isEmpty ? 1 : nil).minimumScaleFactor(0.8)
                    .padding(.horizontal, roomy ? 12 : 8).padding(.vertical, roomy ? 4 : 2)
                    .background { if done { Capsule().fill(Theme.text.opacity(0.1)) } }
                    .overlay { if !done { PlannedEdge() } }
            }
        }
    }
}
