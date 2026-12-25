import DossierCore
import SwiftUI

// Today's week: a tap on a day brings its whole workout up out of that day, with Today still there around it. Henry,
// 2026-12-23: a tap, not a hold; a tap on the open workout goes to that day in History, where it can be edited; the
// box comes straight up out of the day, no wider than it, until it is clear above the week, and only then widens;
// closing runs the same way back; tapping another day slides the boxes along above the week; nothing ever crosses the
// border of another day, and nothing fades.
//
// The week in the page stays where it is. While a day is open, `DayPeekLayer` draws over the page: a clear backdrop,
// the box, and the week's own tiles once more on top, so the box always comes out from behind its day.

/// Which day is open, and the boxes on their way in or out.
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
        var frame: CGRect
        /// Where the page ends above the button pinned under it, when the week can be partly behind that.
        var floor: CGFloat?
    }

    @MainActor @Observable final class Box: Identifiable {
        let index: Int
        let day: PeekDay
        /// 0 behind its day, 1 all the way out.
        var grown: CGFloat
        /// The rows, a moment behind the box.
        var trail: CGFloat
        /// 0 in its place, -1 and 1 off the screen to either side.
        var shift: CGFloat
        /// Only Reduce Motion changes this.
        var shown: Double = 1
        /// Its content's height; nil until it has been laid out once.
        var height: CGFloat?
        var order: Double = 0
        @ObservationIgnored var started = Date.distantPast
        /// Counts its movements, so only the last one's end takes it away.
        @ObservationIgnored var turn = 0

        init(index: Int, day: PeekDay, aside: CGFloat) {
            self.index = index
            self.day = day
            grown = aside == 0 ? 0 : 1
            trail = aside == 0 ? 0 : 1
            shift = aside
        }
    }

    private(set) var week: Week?
    private(set) var boxes: [Box] = []
    /// The day that is open, or about to be.
    private(set) var open: Int?
    /// The day whose tap began this: its tile is still coming up from under the finger.
    private(set) var first: Int?
    /// The box that was last brought out.
    @ObservationIgnored private var front: Box?
    @ObservationIgnored private var top = 0.0

    private static let rise = Animation.spring(duration: 0.34, bounce: 0.1)
    private static let sink = Animation.spring(duration: 0.3, bounce: 0)
    private static let slide = Animation.spring(duration: 0.3, bounce: 0.04)

    /// A day tapped: opened, closed again, or changed to.
    func tap(_ index: Int, in tapped: Week, _ model: AppModel) {
        guard tapped.days.indices.contains(index) else { return }
        if week == nil {
            week = tapped
            first = index
        }
        if open == index {
            close()
            return
        }
        open = index
        if let box = boxes.first(where: { $0.index == index }) {
            if box.height != nil { bringOut(box) }
            return
        }
        // Beside an open day the next one waits at its side of the screen; otherwise behind its own tile.
        var aside: CGFloat = 0
        if let front, settled(front), !Theme.reduceMotion { aside = index > front.index ? 1 : -1 }
        let box = Box(index: index, day: PeekDay(tapped.days[index], today: tapped.today, plan: tapped.plan,
                                                 model: model), aside: aside)
        if Theme.reduceMotion {
            box.grown = 1
            box.trail = 1
            box.shown = 0
        }
        top += 1
        box.order = top
        boxes.append(box)
    }

    /// A box laid out for the first time starts to move; later its height only follows (another text size). It moves
    /// once the screen has kept up with drawing it: begun in the same step, the first frames of the way went into
    /// laying out and drawing the whole workout, and it jumped over them.
    func measured(_ box: Box, _ height: CGFloat) {
        guard height > 1, box.height != height else { return }
        let new = box.height == nil
        box.height = height
        guard new else { return }
        CalmFrame.run { [weak self] in
            // Brought out, or gone, since.
            guard let self, box.turn == 0, self.boxes.contains(where: { $0 === box }) else { return }
            self.bringOut(box)
        }
    }

    /// Far enough out that it slides aside. Before that it goes back into its day and the next comes out of its own.
    private func settled(_ box: Box) -> Bool { box.started.timeIntervalSinceNow < -0.2 }

    private func bringOut(_ box: Box) {
        // Another day was tapped, or the week was closed, before it had even been drawn.
        guard open == box.index else {
            remove(box)
            return
        }
        let old = front
        guard old !== box else { return }
        front = box
        box.turn += 1
        top += 1
        box.order = top
        box.started = .now
        AccessibilityNotification.ScreenChanged().post()
        if Theme.reduceMotion {
            box.grown = 1
            box.trail = 1
            box.shift = 0
            withAnimation(Theme.fade) { box.shown = 1 }
            if let old { sendBack(old) }
            return
        }
        if let old, box.shift != 0 || box.grown == 1 {
            let side: CGFloat = box.index > old.index ? 1 : -1
            withAnimation(Self.slide) {
                box.shift = 0
                box.grown = 1
                box.trail = 1
            }
            leave(old, Self.slide) { old.shift = -side }
        } else {
            withAnimation(Self.rise) {
                box.grown = 1
                box.shift = 0
            }
            withAnimation(Self.rise.delay(0.03)) { box.trail = 1 }
            if let old { sendBack(old) }
        }
    }

    /// Back into its day.
    private func sendBack(_ box: Box) {
        if Theme.reduceMotion {
            leave(box, Theme.fade) { box.shown = 0 }
        } else {
            withAnimation(Self.sink.delay(0.015)) { box.trail = 0 }
            leave(box, Self.sink) { box.grown = 0 }
        }
    }

    private func leave(_ box: Box, _ animation: Animation, _ change: () -> Void) {
        box.turn += 1
        let turn = box.turn
        withAnimation(animation, completionCriteria: .removed) { change() } completion: { [weak self] in
            guard box.turn == turn else { return }
            self?.remove(box)
        }
    }

    private func remove(_ box: Box) {
        boxes.removeAll { $0 === box }
        if front === box { front = nil }
        if boxes.isEmpty, open == nil {
            week = nil
            first = nil
        }
    }

    func close() {
        guard open != nil else { return }
        open = nil
        if let front {
            self.front = nil
            sendBack(front)
        }
        // One still being laid out has nothing to close.
        for box in boxes where box.height == nil { remove(box) }
    }

    /// Gone at once: Today is out of sight, or the page under it has changed.
    func clear() {
        guard week != nil else { return }
        open = nil
        front = nil
        first = nil
        boxes = []
        week = nil
    }

    /// The week in the page moved: the box goes with it. While it closes, a scroll that has begun ends it.
    func moved(to frame: CGRect, floor: CGFloat?) {
        guard week != nil, week?.frame != frame else { return }
        if open == nil {
            clear()
        } else {
            week?.frame = frame
            week?.floor = floor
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
                title = "Rest day"
            } else {
                read(plan ?? model.suggestedPlan(today, on: date), model)
            }
        } else {
            switch model.dayContents(date) {
            case let .logged(workouts): read(workouts, model)
            case let .workout(workout, planned: _): read(workout, model)
            case .rest: title = "Rest day"
            case .missed:
                // A day without a workout between two others was a rest day.
                if model.history.contains(where: { $0.date < day.date }) || model.plans.plan(on: date)?.isRest == true {
                    title = "Rest day"
                } else {
                    title = "No workout logged"
                }
            case .nothing: title = "Nothing planned"
            }
        }
    }

    @MainActor private mutating func read(_ workouts: [WorkoutDay], _ model: AppModel) {
        let going = workouts.contains { $0.entry == model.currentEntry } && !model.workoutFinished
        status = going ? "In progress" : "Completed"
        done = true
        title = workouts.first?.dayName ?? "Workout"
        for (place, workout) in workouts.enumerated() {
            let from = rows.count
            for exercise in workout.exercises {
                var row = Row(logged: exercise, entry: workout.entry, id: rows.count, model)
                if let note = exercise.note { row.texts.append(note) }
                for index in exercise.sets.indices {
                    if let note = exercise.setNote(index) { row.texts.append("Set \(index + 1): \(note)") }
                }
                rows.append(row)
            }
            for bout in model.cardio(on: workout.entry) {
                rows.append(Row(id: rows.count, name: bout.name, texts: [bout.summary]))
            }
            if let note = Self.note(workout.entry, model) {
                rows.append(Row(id: rows.count, name: "Note", texts: [note]))
            }
            if place > 0, rows.count > from { rows[from].heading = workout.dayName ?? "Workout" }
        }
    }

    @MainActor private mutating func read(_ workout: PlannedWorkout, _ model: AppModel) {
        title = workout.dayName.isEmpty ? "Workout" : workout.dayName
        rows = workout.exercises.enumerated().map { Row(planned: $1, id: $0, model) }
        if rows.isEmpty {
            text = isClassDay(workout.dayName) ? "Log it when class ends: which one, when, how long."
                : isCardioDay(workout.dayName) ? "Choose the activity and duration when you train." : "No exercises yet."
        }
    }

    /// The workout's own note ("Note: ..." in the log).
    @MainActor private static func note(_ entry: Int, _ model: AppModel) -> String? {
        guard model.doc.entries.indices.contains(entry) else { return nil }
        let lines = model.doc.entries[entry].lines.filter { $0.kind == .note }
            .map { $0.text.trimmingCharacters(in: .whitespaces) }
        guard let line = lines.last(where: { $0.lowercased().hasPrefix("note:") }) else { return nil }
        let text = line.dropFirst("note:".count).trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? nil : text
    }
}

extension PeekDay.Row {
    /// An exercise as it was done: its warm-ups, then its sets. Also a day's rows in History.
    @MainActor init(logged exercise: TodayExercise, entry: Int, id: Int, _ model: AppModel) {
        self.init(id: id, name: properName(exercise.name))
        let scale = model.scale(for: exercise.name), unit = model.unit(exercise.name)
        let warmups = model.warmups(entry: entry, exercise.name)
        lines = warmups.map {
            PeekDay.Line(short: Format.short(scale.set($0)), long: Format.set(scale.set($0), units: unit), number: nil)
        }
        lines += exercise.sets.enumerated().map { index, set in
            let rpe = model.prefs.rpeOn ? exercise.rpe(index).map { " " + AdvancedFormat.rpe($0) } ?? "" : ""
            return PeekDay.Line(short: Format.short(scale.set(set)) + rpe,
                                long: Format.set(scale.set(set), units: unit) + rpe, number: index + 1)
        }
        count = exercise.sets.isEmpty ? "Warm-up"
            : Format.setCount(exercise.sets.count) + (Self.weighed(warmups + exercise.sets) ? " · \(unit)" : "")
    }

    /// An exercise still to come.
    @MainActor init(planned exercise: PlannedExercise, id: Int, _ model: AppModel) {
        self.init(id: id, name: properName(exercise.name))
        let scale = model.scale(for: exercise.name), unit = model.unit(exercise.name)
        lines = exercise.sets.enumerated().map { number, set in
            PeekDay.Line(short: Format.short(scale.set(set)), long: Format.set(scale.set(set), units: unit), number: number + 1)
        }
        count = exercise.sets.isEmpty ? "No sets yet"
            : Format.setCount(exercise.sets.count) + (Self.weighed(exercise.sets) ? " · \(unit)" : "")
    }

    /// A weight in it that needs its unit said.
    private static func weighed(_ sets: [SetInput]) -> Bool {
        sets.contains { if case .number = $0.weight { return true } else { return false } }
    }
}

// MARK: - The week in the page

/// This week as seven tiles. A tap on one shows its workout.
struct WeekStrip: View {
    let days: [WeekDay]
    let today: String?
    let tight: Bool
    let big: Bool
    let plan: PlannedWorkout?
    let roof: CGFloat
    @EnvironmentObject private var model: AppModel
    @Environment(AppRoute.self) private var route
    @Environment(DayPeek.self) private var peek
    @State private var place = Place()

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
        WeekTiles(days: days, today: today, tight: tight, big: big, rising: nil) { index in
            guard !days.isEmpty, place.frame.width > 0 else { return }
            // Scrolled up until hardly anything is left above the week (the largest text sizes): straight to History.
            guard place.frame.minY > 190 else {
                route.openDay(days[index].date)
                return
            }
            peek.tap(index, in: DayPeek.Week(days: days, today: today, tight: tight, big: big, plan: plan, roof: roof,
                                             frame: place.frame, floor: place.floor), model)
        }
        .onGeometryChange(for: Spot.self) { geo in
            let frame = geo.frame(in: .named(DayPeek.space))
            return Spot(frame: frame, floor: geo.bounds(of: .scrollView).map { frame.minY + $0.maxY })
        } action: { spot in
            place.frame = spot.frame
            place.floor = spot.floor
            peek.moved(to: spot.frame, floor: spot.floor)
        }
    }
}

/// The tiles themselves: in the page, and once more over an open box.
private struct WeekTiles: View {
    let days: [WeekDay]
    let today: String?
    let tight: Bool
    let big: Bool
    /// The day whose tap brought this copy up: it goes on from where the finger left the one under it.
    let rising: Int?
    let tap: (Int) -> Void
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: WeekTiles.gap(big)) {
            ForEach(Array(days.enumerated()), id: \.element.date) { index, day in
                Button { tap(index) } label: {
                    WeekCell(day: day, todayName: today, tight: tight, colors: model.dayColorsShown, big: big)
                }
                .buttonStyle(.fluid)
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
            .scaleEffect(on && !up && !Theme.reduceMotion ? 0.965 : 1)
            .onAppear {
                guard on else { return }
                withAnimation(.spring(response: 0.38, dampingFraction: 0.5)) { up = true }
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
    @EnvironmentObject private var model: AppModel
    @Environment(AppRoute.self) private var route

    var body: some View {
        GeometryReader { page in
            // An iPhone Duo's strip with the clock and the tabs: a box slides on under it, or it was cut off beside it.
            let beside = page.safeAreaInsets.trailing
            if let week = peek.week {
                ZStack(alignment: .topLeading) {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { peek.close() }
                        .simultaneousGesture(DragGesture(minimumDistance: 14).onChanged { drag in
                            // Someone scrolling Today is done with the day; a sideways swipe still changes tabs.
                            if abs(drag.translation.height) > abs(drag.translation.width) { peek.close() }
                        })
                        .allowsHitTesting(peek.open != nil)
                        .accessibilityHidden(true)
                    ForEach(peek.boxes) { box in
                        PeekBox(peek: peek, box: box, week: week, page: page.size.width + beside) {
                            route.openDay(box.day.date)
                        }
                        .zIndex(box.order)
                    }
                    WeekTiles(days: week.days, today: week.today, tight: week.tight, big: week.big, rising: peek.first) {
                        peek.tap($0, in: week, model)
                    }
                    .frame(width: week.frame.width, height: week.frame.height)
                    .offset(x: week.frame.minX, y: week.frame.minY)
                    .zIndex(.greatestFiniteMagnitude)
                }
                .frame(width: page.size.width, height: page.size.height, alignment: .topLeading)
                .modifier(PeekFloor(floor: week.floor, week: week.frame.maxY, beside: beside))
                .accessibilityElement(children: .contain)
                .accessibilityAddTraits(.isModal)
                .accessibilityAction(.escape) { peek.close() }
            }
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
    let week: CGFloat
    /// The strip at the side that a box slides on under.
    let beside: CGFloat

    func body(content: Content) -> some View {
        if let floor, week + 4 > floor {
            content.mask {
                VStack(spacing: 0) {
                    Rectangle().padding(.top, -300)
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 14)
                }
                .frame(height: max(14, floor))
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(.trailing, -beside)
            }
        } else {
            // Nothing to dissolve: cut at the page's sides only. A mask has the whole screen drawn twice, every frame.
            content
                .padding(.vertical, 300).padding(.trailing, beside)
                .clipped()
                .padding(.trailing, -beside).padding(.vertical, -300)
        }
    }
}

private struct PeekBox: View {
    let peek: DayPeek
    let box: DayPeek.Box
    let week: DayPeek.Week
    /// How wide the screen is, from the page's left edge.
    let page: CGFloat
    let openHistory: () -> Void
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let fit = PeekFit(week: week, index: box.index, height: box.height ?? 100, page: page)
        PeekPage(day: box.day, box: box, byRow: model.prefs.finishedLayout == FinishedLayout.rows,
                 tint: box.day.status == nil ? nil : model.dayColorsShown?.color(box.day.title),
                 under: fit.room(under: week.roof), room: fit.room()) { peek.measured(box, $0) } open: { openHistory() }
            .equatable()
            .frame(width: fit.width)
            .modifier(PeekPiece(grown: box.grown, shift: box.shift, fit: fit))
            .opacity(box.shown)
            .allowsHitTesting(peek.open == box.index)
            .accessibilityHidden(peek.open != box.index)
    }
}

/// A spring ends once it is within a set distance of its goal. Counted from 0 to 1 that was a whole point on screen,
/// and the box jumped it at the very end. In finer steps it is less than a pixel.
private let fine: CGFloat = 1000

/// Draws the box at one moment of its way: the outline, and the workout in it at the size it has come to.
private struct PeekPiece: ViewModifier, Animatable {
    var grown: CGFloat
    var shift: CGFloat
    let fit: PeekFit
    private static let edge = Color(light: 0xB9B9C0, dark: 0x4A4A4E)

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(grown * fine, shift * fine) }
        set {
            grown = newValue.first / fine
            shift = newValue.second / fine
        }
    }

    func body(content: Content) -> some View {
        let now = fit.at(grown, shift)
        let outline = now.outline
        ZStack(alignment: .topLeading) {
            outline.fill(Color(uiColor: .tertiarySystemBackground)).allowsHitTesting(false)
            content
                .scaleEffect((now.right - now.left) / fit.width, anchor: .topLeading)
                .offset(x: now.left, y: now.top)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .clipShape(outline)
            outline.stroke(Self.edge, lineWidth: min(1, max(0, grown * 6))).allowsHitTesting(false)
        }
    }
}

/// Where a box is on its way. One number brings it out: a card as wide as its day comes straight up out of the tile
/// until it is clear above the week, and only then widens, keeping its shape. Below that line it is never wider than
/// its own day, so it cannot cross another day's border.
struct PeekFit {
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
        radius = week.big ? Theme.radiusButton : Theme.radiusSmall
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

private extension PeekFit.Moment {
    /// The card and the part round its day, as one line.
    var outline: Path {
        let before = max(0, from - left), after = max(0, right - to)
        let y1 = max(line, top), stem = max(0, foot - y1), tall = max(0, y1 - top)
        func fillet(_ side: CGFloat) -> CGFloat { min(PeekFit.gap - 2, side / 2, stem / 2) }
        let f0 = fillet(before), f1 = fillet(after)
        let keep = radius * max(0, 1 - stem / 20)
        func corner(_ side: CGFloat, _ fillet: CGFloat) -> CGFloat {
            min(tall / 2, max(min(radius, max(0, side - fillet)), keep))
        }
        let c0 = corner(before, f0), c1 = corner(after, f1)
        let limit = before < 0.5 && after < 0.5 ? foot - top : tall - max(c0, c1)
        let r = max(0, min(radius, (right - left) / 2, limit))
        let base = max(0, min(tileRadius, (to - from) / 2, stem - max(f0, f1) + max(0, tileRadius - min(before, after))))

        var path = Path()
        func go(_ x: CGFloat, _ y: CGFloat) { path.addLine(to: CGPoint(x: x, y: y)) }
        func turn(_ x: CGFloat, _ y: CGFloat, by cx: CGFloat, _ cy: CGFloat) {
            path.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: cx, y: cy))
        }
        path.move(to: CGPoint(x: left + r, y: top))
        go(right - r, top)
        turn(right, top + r, by: right, top)
        if stem > 0.01 {
            if after >= 0.5 {
                go(right, y1 - c1)
                turn(right - c1, y1, by: right, y1)
                go(to + f1, y1)
                turn(to, y1 + f1, by: to, y1)
            }
            go(to, foot - base)
            turn(to - base, foot, by: to, foot)
            go(from + base, foot)
            turn(from, foot - base, by: from, foot)
            if before >= 0.5 {
                go(from, y1 + f0)
                turn(from - f0, y1, by: from, y1)
                go(left + c0, y1)
                turn(left, y1 - c0, by: left, y1)
            }
        } else {
            go(right, y1 - c1)
            turn(right - c1, y1, by: right, y1)
            go(left + c0, y1)
            turn(left, y1 - c0, by: left, y1)
        }
        go(left, top + r)
        turn(left + r, top, by: left, top)
        path.closeSubpath()
        return path
    }
}

// MARK: - The workout in the box

/// Compared, so that a box that starts to move or to close never has its workout laid out again (`ViewThatFits` tries
/// up to four sizes of all of it).
private struct PeekPage: View, Equatable {
    let day: PeekDay
    let box: DayPeek.Box
    /// Settings > Finished workout: a line per set, or the sets of an exercise in one line of pills.
    let byRow: Bool
    let tint: Color?
    /// How tall it may be with the workout's name on Today still showing, and how tall at most.
    let under: CGFloat
    let room: CGFloat
    let measured: (CGFloat) -> Void
    let open: () -> Void

    /// `day` is the box's own and never changes.
    nonisolated static func == (old: Self, new: Self) -> Bool {
        old.box === new.box && old.byRow == new.byRow && old.tint == new.tint && old.under == new.under && old.room == new.room
    }

    var body: some View {
        // Roomy, then closer together, then over the name on Today, then scrolling: always the whole workout.
        ViewThatFits(in: .vertical) {
            Within(most: under) { VStack(alignment: .leading, spacing: 0) { header(true); rows(true).padding(.bottom, 6) } }
            Within(most: under) { close }
            close
            VStack(alignment: .leading, spacing: 0) {
                header(false)
                // The line under the date stays while the workout goes up behind it.
                Divider().padding(.horizontal, 18)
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
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measured($0) }
        .frame(height: max(60, room), alignment: .top)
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
                    .padding(.horizontal, 11).padding(.vertical, 4)
                    .background(fill, in: Capsule())
                    .fixedSize()
            }
        }
        .padding(.horizontal, 18)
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
                .modifier(Trailing(box: box, place: 0))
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
                .modifier(Trailing(box: box, place: row.id))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18)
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

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(row.name).font(roomy ? .body.weight(.semibold) : .subheadline.weight(.semibold))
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
                    }
                }
                .padding(.top, 6)
            } else if !row.lines.isEmpty {
                PillFlow(spacing: roomy ? 7 : 5) {
                    ForEach(Array(row.lines.enumerated()), id: \.offset) { _, line in
                        Text(line.number == nil ? "W " + line.short : line.short)
                            .font((roomy ? Font.subheadline : .footnote).weight(.medium).monospacedDigit())
                            .foregroundStyle(line.number == nil ? Theme.mid : Theme.text)
                            .lineLimit(1).minimumScaleFactor(0.8)
                            .padding(.horizontal, roomy ? 11 : 8).padding(.vertical, roomy ? 4 : 2)
                            .background { if done { Capsule().fill(Theme.text.opacity(0.1)) } }
                            .overlay { if !done { PlannedEdge() } }
                    }
                }
                .padding(.top, roomy ? 8 : 5)
            }
            ForEach(Array(row.texts.enumerated()), id: \.offset) { _, text in
                Text(text).font((roomy ? Font.subheadline : .footnote).monospacedDigit())
                    .foregroundStyle(row.lines.isEmpty ? Theme.text : Theme.mid)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, roomy ? 6 : 4)
            }
        }
        .padding(.top, roomy ? 10 : 6).padding(.bottom, roomy ? 12 : 8)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(([row.name] + row.lines.map { ($0.number == nil ? "warm-up " : "") + $0.long } + row.texts)
            .joined(separator: ", "))
    }
}

/// The rows come a moment after the box and spread out as they arrive.
private struct Trailing: ViewModifier {
    let box: DayPeek.Box
    let place: Int

    func body(content: Content) -> some View {
        content.modifier(TrailStep(grown: box.grown, trail: box.trail, place: CGFloat(min(place, 8) + 1)))
    }
}

private struct TrailStep: ViewModifier, Animatable {
    var grown: CGFloat
    var trail: CGFloat
    let place: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(grown * fine, trail * fine) }
        set {
            grown = newValue.first / fine
            trail = newValue.second / fine
        }
    }

    func body(content: Content) -> some View { content.offset(y: (trail - grown) * 9 * place) }
}
