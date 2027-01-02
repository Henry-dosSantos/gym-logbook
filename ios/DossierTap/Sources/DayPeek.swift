import DossierCore
import SwiftUI

// Today's week: a tap on a day brings its whole workout up out of that day, with Today still there around it. Henry,
// 2026-12-23: a tap, not a hold; a tap on the open workout goes to that day in History, where it can be edited; the
// box comes straight up out of the day, no wider than it, until it is clear above the week, and only then widens;
// closing runs the same way back; tapping another day slides the boxes along above the week; nothing ever crosses the
// border of another day, and nothing fades.
//
// The week in the page stays where it is. While a day is open, `DayPeekLayer` draws over the page: a clear backdrop,
// the box, and the week's own tiles once more on top, so the box always comes out from behind its day. The boxes are
// laid out before anyone taps, and Core Animation moves them (PeekStage.swift).

/// Which day is open, and what each tap sets moving.
@MainActor @Observable final class DayPeek {
    /// The page the boxes are placed in. It moves with Today when the tabs slide.
    nonisolated static let space = "today.page"

    /// The week that was tapped, as it stood.
    struct Week {
        let days: [WeekDay]
        let today: String?
        let tight: Bool
        let big: Bool
        /// Today's workout as Today shows it; nil on a rest day, or once a workout is going.
        let plan: PlannedWorkout?
        /// The lowest a box may start: under the workout's name.
        let roof: CGFloat
        /// Room above the days' letters, as in the page (see `WeekCell`).
        let headroom: CGFloat
        var frame: CGRect
        /// Where the page ends above the button pinned under it, when the week can be partly behind that.
        var floor: CGFloat?
        /// The same, only while the week reaches that far down.
        var dissolvesAt: CGFloat? { floor.flatMap { frame.maxY + 4 > $0 ? $0 : nil } }
    }

    private(set) var week: Week?
    /// The day that is open, or about to be.
    private(set) var open: Int? {
        didSet {
            for (index, card) in cards {
                card.isUserInteractionEnabled = open == index
                card.accessibilityElementsHidden = open != index
            }
        }
    }
    /// The day whose tap began this: its tile is still coming up from under the finger.
    private(set) var first: Int?
    /// A box for each day of the week, kept from one tap to the next.
    @ObservationIgnored private var cards: [Int: PeekCard] = [:]
    /// The box that was last brought out.
    @ObservationIgnored private var front: PeekCard?
    @ObservationIgnored private weak var stage: PeekStage?
    @ObservationIgnored var page: CGFloat = 0
    @ObservationIgnored var openHistory: ((DayDate) -> Void)?
    /// The week as a tap would find it now, with the model; nil while Today is out of sight.
    @ObservationIgnored var upcoming: (() -> (Week, AppModel)?)?
    @ObservationIgnored private var wait: Timer?
    /// The days still to be looked at before the next tap.
    @ObservationIgnored private var due: [Int] = []

    // Seconds of each spring. Henry asked twice for quicker: never slower than this.
    private static let rise: CGFloat = 0.25
    private static let sink: CGFloat = 0.2
    private static let slide: CGFloat = 0.23

    // MARK: Ready before the tap

    func take(_ new: PeekStage) {
        clear()
        cards = [:]
        stage = new
        new.changed = { [weak self] in self?.getReady() }
    }

    /// Something changed that a box may show. All of them are looked at again once nobody touches the screen, one at a
    /// time: laying one out takes longer than a frame.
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
                let calm = LaunchGate.isCalm && self.week == nil
                    && ProcessInfo.processInfo.systemUptime - FullRate.lastTouch > 0.6
                if calm { work(self) } else { self.look(in: 0.4, work) }
            }
        }
    }

    /// The day's box, laid out as it has to look now. Costs next to nothing if it already does.
    private func card(_ index: Int, in week: Week, _ model: AppModel) -> PeekCard? {
        guard let stage else { return nil }
        let day = PeekDay(week.days[index], today: week.today, plan: week.plan, model: model)
        let empty = PeekFit(week: week, index: index, height: 1, page: page)
        let card = cards[index] ?? PeekCard()
        if cards[index] == nil {
            cards[index] = card
            stage.add(card)
        }
        card.fill(PeekCard.Look(day: day, byRow: model.prefs.finishedLayout == FinishedLayout.rows,
                                tint: day.status == nil ? nil : model.dayColorsShown?.color(day.title),
                                under: empty.room(under: week.roof), room: empty.room(), width: empty.width,
                                type: stage.type)) { [weak self] in self?.openHistory?(day.date) }
        card.place(PeekFit(week: week, index: index, height: card.height, page: page))
        return card
    }

    // MARK: Taps

    /// A day tapped: opened, closed again, or changed to.
    func tap(_ index: Int, in tapped: Week, _ model: AppModel) {
        guard tapped.days.indices.contains(index) else { return }
        if open == index {
            close()
            return
        }
        wait?.invalidate()
        guard let card = self.card(index, in: week ?? tapped, model) else { return }
        if week == nil {
            week = tapped
            first = index
        }
        open = index
        bringOut(card, index)
        // What this tap put off.
        if !due.isEmpty { next() }
    }

    private func bringOut(_ card: PeekCard, _ index: Int) {
        let old = front
        front = card
        stage?.front(card)
        AccessibilityNotification.ScreenChanged().post()
        if Theme.reduceMotion {
            if !card.isOut {
                card.start(grown: 1, shift: 0)
                card.alpha = 0
            }
            card.show(true)
            if let old { sendBack(old) }
            return
        }
        // Beside an open day the next one slides in, and all of them move as one strip, never over each other.
        // Before the first is well out of its day it goes back in, and the next comes out of its own.
        let onStrip = card.isOut && card.goal == 1 && card.now.shift != 0
        if let old, old.now.grown > 0.5, !card.isOut || onStrip {
            let strip = cards.values.filter { $0 !== card && $0.isOut && $0.goal == 1 }.map { ($0, $0.now) }
            if !card.isOut {
                let after = index > (cards.first { $0.value === old }?.key ?? index)
                let places = strip.map { $0.1.shift }
                card.start(grown: 1, shift: after ? (places.max() ?? 0) + 1 : (places.min() ?? 0) - 1, speed: old.now.speed)
            }
            let way = -card.now.shift
            card.move(Self.slide, grown: 1, shift: 0) {}
            for (other, now) in strip {
                other.move(Self.slide, grown: 1, shift: now.shift + way) { [weak self] in self?.gone(other) }
            }
        } else {
            if !card.isOut { card.start(grown: 0, shift: 0) }
            card.move(Self.rise, bounce: 0.08, grown: 1, shift: 0) {}
            if let old { sendBack(old) }
        }
    }

    /// Back into its day.
    private func sendBack(_ card: PeekCard) {
        if Theme.reduceMotion {
            card.show(false) { [weak self] in self?.gone(card) }
        } else {
            card.move(Self.sink, grown: 0, shift: 0) { [weak self] in self?.gone(card) }
        }
    }

    private func gone(_ card: PeekCard) {
        guard card !== front else { return }
        card.park()
        if open == nil, !cards.values.contains(where: \.isOut) {
            week = nil
            first = nil
            // Whatever changed meanwhile, and the days not yet laid out.
            getReady()
        }
    }

    func close() {
        guard open != nil else { return }
        open = nil
        if let front {
            self.front = nil
            sendBack(front)
        }
    }

    /// Gone at once: Today is out of sight, or the page under it has changed.
    func clear() {
        guard week != nil else { return }
        open = nil
        front = nil
        first = nil
        cards.values.forEach { $0.park() }
        week = nil
        getReady()
    }

    /// The week in the page moved: the box goes with it. While it closes, a scroll that has begun ends it.
    func moved(to frame: CGRect, floor: CGFloat?) {
        guard var week, week.frame != frame else { return }
        if open == nil {
            clear()
        } else {
            week.frame = frame
            week.floor = floor
            self.week = week
            for (index, card) in cards where card.isOut {
                card.place(PeekFit(week: week, index: index, height: card.height, page: page))
            }
        }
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
    /// "Completed" or "In progress"; nil on any other day: a coming day is simply the plan.
    var status: String?
    var done = false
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
        status = going ? "In progress" : "Completed"
        done = true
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
    let roof: CGFloat
    var perch: AnyView? = nil
    var headroom: CGFloat = 0
    @PageModel private var model: AppModel
    @Environment(AppRoute.self) private var route
    @Environment(DayPeek.self) private var peek
    @State private var place = Place()
    @State private var slide = WeekSlide()

    /// Where the week is on the page. A class: scrolling must not redraw the week.
    private final class Place {
        var frame = CGRect.zero
        var floor: CGFloat?
    }

    private struct Spot: Equatable {
        var frame: CGRect
        var floor: CGFloat?
    }

    var body: some View {
        let shown = self.shown
        VStack(alignment: .leading, spacing: 0) {
            if slide.week != 0 {
                WeekBar(slide: slide, days: shown, today: model.todayDate)
                    .padding(.bottom, 10)
                    .transition(Theme.unfold)
            }
            perch
            tiles
        }
        .onAppear { getReady() }
        .onChange(of: Shown(days: shown, today: today, plan: plan, tight: tight, big: big, roof: roof,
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

    /// The days of the week showing.
    private var shown: [WeekDay] { slide.week == 0 ? days : model.weekStrip(slide.week) }

    private var tiles: some View {
        WeekPages(slide: slide) { page in
            WeekTiles(days: page == 0 ? days : model.weekStrip(page), today: today, tight: tight, big: big, headroom: headroom,
                      rising: nil) { index in
                let shown = self.shown
                guard shown.indices.contains(index), place.frame.width > 0 else { return }
                // Scrolled up until hardly anything is left above the week (the largest text sizes): straight to History.
                guard place.frame.minY > 190 else {
                    route.openDay(shown[index].date)
                    return
                }
                peek.tap(index, in: week, model)
            }
        }
        .swipesWeeks(slide) { model.weeksToShow }
        .onGeometryChange(for: Spot.self) { geo in
            let frame = geo.frame(in: .named(DayPeek.space))
            return Spot(frame: frame, floor: geo.bounds(of: .scrollView).map { frame.minY + $0.maxY })
        } action: { spot in
            place.frame = spot.frame
            place.floor = spot.floor
            peek.moved(to: spot.frame, floor: spot.floor)
            // How much room a box has goes by where the week stands.
            if peek.week == nil { peek.getReady() }
        }
    }

    private var week: DayPeek.Week {
        DayPeek.Week(days: shown, today: today, tight: tight, big: big, plan: plan, roof: roof,
                     headroom: headroom, frame: place.frame, floor: place.floor)
    }

    /// Has the days laid out before one is tapped, as this strip now shows them.
    private func getReady() {
        let days = shown
        peek.upcoming = { [route, model, place, days, today, tight, big, plan, roof, headroom] in
            guard route.tab == .today, !days.isEmpty, place.frame.width > 0, place.frame.minY > 190 else { return nil }
            return (DayPeek.Week(days: days, today: today, tight: tight, big: big, plan: plan, roof: roof,
                                 headroom: headroom, frame: place.frame, floor: place.floor), model)
        }
        peek.getReady()
    }

    private struct Shown: Equatable {
        let days: [WeekDay]
        let today: String?
        let plan: PlannedWorkout?
        let tight, big: Bool
        let roof, headroom: CGFloat
    }
}

/// The tiles themselves: in the page, and once more over an open box.
private struct WeekTiles: View {
    let days: [WeekDay]
    let today: String?
    let tight: Bool
    let big: Bool
    let headroom: CGFloat
    /// The day whose tap brought this copy up: it goes on from where the finger left the one under it.
    let rising: Int?
    let tap: (Int) -> Void
    @PageModel private var model: AppModel

    var body: some View {
        // Once for the week, not for each of its days.
        let colors = model.dayColorsShown
        HStack(spacing: WeekTiles.gap(big)) {
            ForEach(Array(days.enumerated()), id: \.element.date) { index, day in
                Button { tap(index) } label: {
                    WeekCell(day: day, todayName: today, tight: tight, colors: colors, big: big,
                             headroom: headroom)
                }
                .buttonStyle(.press)
                .modifier(Released(on: rising == index))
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
    func showsDayPeek(_ peek: DayPeek) -> some View {
        modifier(BehindPeek(peek: peek))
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
            // An iPhone Duo's strip with the clock and the tabs: a box slides on under it, or it was cut off beside it.
            let beside = page.safeAreaInsets.trailing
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
                // Always there, so the boxes are ready before a tap.
                PeekStageView(peek: peek, page: page.size.width + beside, floor: week.flatMap(\.dissolvesAt)) { route.openDay($0) }
                    .frame(width: page.size.width + beside, height: page.size.height + 2 * PeekStage.over)
                    .offset(y: -PeekStage.over)
                    .allowsHitTesting(peek.open != nil)
                    .zIndex(1)
                if let week {
                    WeekTiles(days: week.days, today: week.today, tight: week.tight, big: week.big,
                              headroom: week.headroom, rising: peek.first) {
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
            // The box leaves with Today and is gone by the time Today comes back.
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

/// Where a box is on its way. One number brings it out: a card as wide as its day comes straight up out of the tile
/// until it is clear above the week, and only then widens, keeping its shape. Below that line it is never wider than
/// its own day, so it cannot cross another day's border.
struct PeekFit: Equatable {
    /// Clear space between the box and the week.
    static let gap: CGFloat = 12
    /// How far the box's line stands around its tile, clear of the tiles beside it: they are 4 pt apart.
    private static let ring: CGFloat = 0.5
    /// How much of the movement is the way straight up. More of it makes the box slow to leave its day.
    private static let straight: CGFloat = 0.34

    let week: CGRect
    let tile: ClosedRange<CGFloat>
    let radius: CGFloat
    let left: CGFloat
    let width: CGFloat
    let height: CGFloat
    /// From its place to out of sight, the same for both boxes, so they keep their distance.
    let travel: CGFloat

    init(week: DayPeek.Week, index: Int, height: CGFloat, page: CGFloat) {
        let frame = week.frame, space = WeekTiles.gap(week.big), count = CGFloat(max(1, week.days.count))
        let one = (frame.width - space * (count - 1)) / count
        let from = frame.minX + CGFloat(index) * (one + space)
        self.week = frame
        tile = from...(from + max(1, one))
        radius = week.big ? Theme.radiusMedium : Theme.radiusSmall
        // As wide as the week: above the first or the last day its side runs straight down into the day.
        left = frame.minX - Self.ring
        width = frame.width + 2 * Self.ring
        self.height = max(1, height)
        travel = max(left + width, page - left) + 2
    }

    /// The most a box may be tall: up to under the workout's name, and over it where a small screen leaves little.
    /// With no `roof`, up to the top of the page.
    func room(under roof: CGFloat = 0) -> CGFloat {
        let bottom = week.minY - Self.gap
        return bottom - max(8, min(roof, bottom - 300))
    }

    struct Moment {
        var left, right, top, line: CGFloat
        /// The part that holds the day: always inside its own column.
        var from, to, foot: CGFloat
        var radius, tileRadius: CGFloat
    }

    func at(_ grown: CGFloat, _ shift: CGFloat) -> Moment {
        func mix(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }
        func unit(_ t: CGFloat) -> CGFloat { min(1, max(0, t)) }
        // In its day it is a little narrower than the tile in front of it, so none of it shows past the round corners.
        let ring = mix(-3, Self.ring, unit(grown * 6))
        let a = tile.lowerBound - ring, b = tile.upperBound + ring
        let small = (tile.upperBound - tile.lowerBound + 2 * Self.ring) / width
        // The top edge's whole way, and the part of it before the box may widen. One curve through both, so it never
        // changes speed with a jerk.
        let way = Self.gap + height, first = (Self.gap + height * small) / way
        let bend = max(1, log(first) / log(Self.straight))
        let risen = grown > 1 ? way * (1 + (grown - 1) * bend) : way * pow(max(0, grown), bend)
        let size = min(1.02, max(small, (risen - Self.gap) / height))
        let wide = (size - small) / (1 - small)
        let aside = shift * travel
        let x0 = mix(a, left, wide) + aside, x1 = mix(b, left + width, wide) + aside
        let line = week.minY - Self.gap
        // Sliding, the day is let go before the box has moved off it, and taken hold of once the box is over it.
        let hold = unit(1.2 * (1 - abs(aside) / 56))
        let from = min(max(a, x0), x1), to = min(max(b, x0), x1)
        return Moment(left: x0, right: x1, top: week.minY - risen, line: line, from: from, to: to,
                      foot: to - from < 1 ? line : mix(line, week.maxY + ring, hold),
                      radius: mix(radius, Theme.radius, unit(wide)), tileRadius: radius + ring)
    }
}

extension PeekFit.Moment {
    /// The card and the part round its day, as one line. Always the same number of pieces, some of them without any
    /// length: Core Animation can only move one path into another that is built the same.
    var outline: CGPath {
        let before = max(0, from - left), after = max(0, right - to)
        let y1 = max(line, top), stem = max(0, foot - y1), tall = max(0, y1 - top)
        func fillet(_ side: CGFloat) -> CGFloat { min(PeekFit.gap - 2, side / 2, stem / 2) }
        let sided0 = before >= 0.5, sided1 = after >= 0.5, stands = stem > 0.01
        let f0 = sided0 && stands ? fillet(before) : 0, f1 = sided1 && stands ? fillet(after) : 0
        let keep = radius * max(0, 1 - stem / 20)
        func corner(_ side: CGFloat, _ fillet: CGFloat) -> CGFloat {
            min(tall / 2, max(min(radius, max(0, side - fillet)), keep))
        }
        let c0 = sided0 || !stands ? corner(before, f0) : 0, c1 = sided1 || !stands ? corner(after, f1) : 0
        let limit = before < 0.5 && after < 0.5 ? foot - top : tall - max(c0, c1)
        let r = max(0, min(radius, (right - left) / 2, limit))
        let base = stands
            ? max(0, min(tileRadius, (to - from) / 2, stem - max(f0, f1) + max(0, tileRadius - min(before, after)))) : 0
        // Without a day to hold, the lower edge runs straight from corner to corner.
        let a = stands ? from : min(max(from, left + c0), right - c1), b = stands ? to : max(a, min(to, right - c1))
        let end = stands ? foot : y1

        // A side as wide as its day has no corner here: its points wait on the straight line.
        let low0 = stands && !sided0 ? max(y1, top + r) : y1, low1 = stands && !sided1 ? max(y1, top + r) : y1

        let path = CGMutablePath()
        func go(_ x: CGFloat, _ y: CGFloat) { path.addLine(to: CGPoint(x: x, y: y)) }
        func turn(_ x: CGFloat, _ y: CGFloat, by cx: CGFloat, _ cy: CGFloat) {
            path.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: cx, y: cy))
        }
        path.move(to: CGPoint(x: left + r, y: top))
        go(right - r, top)
        turn(right, top + r, by: right, top)
        go(right, low1 - c1)
        turn(right - c1, low1, by: right, low1)
        go(b + f1, low1)
        turn(b, low1 + f1, by: b, low1)
        go(b, end - base)
        turn(b - base, end, by: b, end)
        go(a + base, end)
        turn(a, end - base, by: a, end)
        go(a, low0 + f0)
        turn(a - f0, low0, by: a, low0)
        go(left + c0, low0)
        turn(left, low0 - c0, by: left, low0)
        go(left, top + r)
        turn(left + r, top, by: left, top)
        path.closeSubpath()
        return path
    }
}

// MARK: - The workout in the box

struct PeekPage: View {
    let day: PeekDay
    /// Settings > Finished workout: a line per set, or the sets of an exercise in one line of pills.
    let byRow: Bool
    let tint: Color?
    /// How tall it may be with the workout's name on Today still showing. Taller only where that is too little.
    let under: CGFloat
    let open: () -> Void

    var body: some View {
        // Roomy, then closer together, then over the name on Today, then scrolling: always the whole workout.
        ViewThatFits(in: .vertical) {
            Within(most: under) { VStack(alignment: .leading, spacing: 0) { header(true); rows(true).padding(.bottom, 6) } }
            Within(most: under) { close }
            close
            VStack(alignment: .leading, spacing: 0) {
                header(false)
                // The line under the date stays while the workout goes up behind it.
                Divider().padding(.horizontal, Theme.inset)
                ScrollView {
                    rows(false, line: false).padding(.bottom, 22)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.hidden)
                .fadesOutAtBottom(22)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .foregroundStyle(Theme.text)
        .contentShape(Rectangle())
        .onTapGesture { open() }
    }

    private var close: some View {
        VStack(alignment: .leading, spacing: 0) { header(false); rows(false).padding(.bottom, 4) }
    }

    private func header(_ roomy: Bool) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(day.title).font(.title2.bold()).fontDesign(.rounded)
                Text(day.date.date().formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                    .font(.subheadline.weight(.medium)).foregroundStyle(Theme.mid)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let status = day.status {
                // Filled like the done day in the week (`DayMark`).
                let fill = tint ?? .plainDay
                Text(status)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(fill.inkOnTop)
                    .padding(.horizontal, 12).padding(.vertical, 4)
                    .background(fill, in: Capsule())
                    .fixedSize()
            }
        }
        .padding(.horizontal, Theme.inset)
        .padding(.top, roomy ? 13 : 10).padding(.bottom, roomy ? 11 : 8)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits([.isHeader, .isButton])
        .accessibilityHint("Opens this day in History")
        .accessibilityAction { open() }
    }

    /// `line`: with the line over the first exercise.
    private func rows(_ roomy: Bool, line: Bool = true) -> some View {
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
                    if line || row.id != day.rows.first?.id { Divider() }
                    PeekRow(row: row, byRow: byRow, done: day.done, roomy: roomy)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Theme.inset)
    }
}

/// Never chosen by `ViewThatFits` when it is taller than `most`.
private struct Within: Layout {
    let most: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = subviews.first?.sizeThatFits(proposal) ?? .zero
        return size.height > most ? CGSize(width: size.width, height: 100_000) : size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: proposal)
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

    /// The sets, or what stands in their place ("Not done").
    private var spokenLines: [String] {
        if row.lines.isEmpty { return row.count.map { [$0] } ?? [] }
        return row.lines.map { ([($0.number == nil ? "warm-up " : "") + $0.long]
            + $0.drops.map { $0.replacingOccurrences(of: "\u{2193}", with: "then") }).joined(separator: ", ") }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(row.name).font(roomy ? .body.weight(.medium) : .subheadline.weight(.medium))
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
                .padding(.top, roomy ? 7 : 5)
            }
            ForEach(Array(row.texts.enumerated()), id: \.offset) { _, text in
                Text(text).font((roomy ? Font.subheadline : .footnote).monospacedDigit())
                    .foregroundStyle(row.lines.isEmpty ? Theme.text : Theme.mid)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, roomy ? 6 : 4)
            }
        }
        .padding(.top, roomy ? 10 : 6).padding(.bottom, roomy ? 15 : 9)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(([row.name] + spokenLines + row.texts)
            .joined(separator: ", "))
    }
}
