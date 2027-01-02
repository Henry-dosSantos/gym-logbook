import Accessibility
import DossierCore
import SwiftUI

// Edit plan (Henry's pick, 2026-12-23): every set of every exercise in large text. A tap on a set brings up the logging
// screen's big boxes at the bottom while the list stays where it is; a number is held and slid there, or in the list.
// Every change is kept as it is made, so there is no Save and no Discard: Undo takes them back one by one.

struct PlanTarget: Identifiable {
    let date: DayDate
    var dayName: String? = nil
    /// Home can preview a specific selection, including apartment substitutions.
    var preview: PlannedWorkout? = nil
    /// The exercise that was tapped: the editor opens with its first set picked.
    var focus: String? = nil
    /// This time it is open.
    var key = UUID()
    var id: UUID { key }
}

/// Edit plan on Today and on History. It is part of its page, under the tab bar: another tab can be looked at, and it is
/// still open, as it was left, on the way back (Henry, 2026-12-28).
struct PlanOnPage: ViewModifier {
    let tab: AppTab
    @Environment(AppRoute.self) private var route

    func body(content: Content) -> some View {
        if tab == .today || tab == .history {
            // A very large card: the page shows dimmed above it. A drag down on its top edge (or a tap above it) closes it.
            content.pageCard(item: tab == .today ? Bindable(route).todayPlan : Bindable(route).historyPlan, topGap: 14) { target in
                PlanPage(target: target, tab: tab)
            }
        } else {
            content
        }
    }
}

/// The open Edit plan, kept on the iPhone while it is open: see `OpenPlan`.
@MainActor enum PlanDesk {
    private static let store = "openPlan"

    struct Kept: Codable {
        /// The `PlanTarget` it belongs to.
        let key: UUID
        let plan: OpenPlan
    }

    private(set) static var now: Kept?
    private static var asked = false

    static func keep(_ plan: OpenPlan, by key: UUID) {
        guard now?.key != key || now?.plan != plan else { return }
        let kept = Kept(key: key, plan: plan)
        now = kept
        if let data = try? JSONEncoder().encode(kept) { UserDefaults.standard.set(data, forKey: store) }
    }

    static func clear(by key: UUID) {
        guard now?.key == key else { return }
        now = nil
        UserDefaults.standard.removeObject(forKey: store)
    }

    /// The one that was open when the app went away the last time. Once.
    static func last() -> Kept? {
        guard !asked else { return nil }
        asked = true
        guard now == nil, let data = UserDefaults.standard.data(forKey: store) else { return nil }
        now = try? JSONDecoder().decode(Kept.self, from: data)
        if now == nil { UserDefaults.standard.removeObject(forKey: store) }
        return now
    }
}

/// Works out what the editor opens with once. Asked for by the card itself it was worked out again, and the whole page
/// drawn again, in every frame of a pull on the card.
private struct PlanPage: View {
    private final class Once { var start: PlanStart? }

    let target: PlanTarget
    let tab: AppTab
    @PageModel private var model: AppModel
    @State private var once = Once()
    /// Counts how often the plan was changed elsewhere while this one stood behind another tab.
    @State private var turn = 0

    var body: some View {
        if once.start == nil { once.start = start(target) }
        return PlanEditor(start: once.start ?? start(target), key: target.key, tab: tab, anew: {
            once.start = start(PlanTarget(date: target.date))
            turn += 1
        })
        .id(turn)
    }

    private func start(_ target: PlanTarget) -> PlanStart {
        // Open before iOS took it down: as it was then.
        if let kept = PlanDesk.now, kept.key == target.key, kept.plan.plan.date == target.date {
            let plan = kept.plan.plan
            return PlanStart(plan: plan, groups: model.supersets(in: plan), saved: model.plans.plan(on: target.date),
                             focus: kept.plan.exercise.flatMap { plan.exercises.indices.contains($0) ? $0 : nil },
                             set: kept.plan.set, every: kept.plan.set == nil)
        }
        var plan = target.plan(model)
        let saved = model.plans.plan(on: target.date)
        if plan.supersets == nil, let saved, normalizeDay(saved.dayName).key == normalizeDay(plan.dayName).key {
            plan.supersets = saved.supersets
        }
        let focus = target.focus.map(model.key)
        return PlanStart(plan: plan, groups: model.supersets(in: plan), saved: saved,
                         focus: focus.flatMap { key in plan.exercises.firstIndex { model.key($0.name) == key } })
    }

}

private extension PlanTarget {
    @MainActor func plan(_ model: AppModel) -> PlannedWorkout {
        if let preview, preview.date == date { return preview }
        if let name = dayName, !name.isEmpty {
            if let saved = model.savedPlan(on: date), normalizeDay(name).key == normalizeDay(saved.dayName).key { return saved }
            if isRestDay(name) { return PlannedWorkout(date: date, dayName: restDayName, exercises: []) }
            return model.suggestedPlan(name, on: date, effort: model.usualEffort(on: date))
        }
        switch model.dayContents(date) {
        case let .workout(plan, _): return plan
        case .rest: return PlannedWorkout(date: date, dayName: restDayName, exercises: [])
        default: return PlannedWorkout(date: date, dayName: "", exercises: [])
        }
    }
}

/// What the editor opens with.
struct PlanStart {
    let plan: PlannedWorkout
    /// Its supersets, as places in its exercises.
    let groups: [[Int]]
    /// The plan the day had of its own, if any.
    let saved: PlannedWorkout?
    /// The exercise that was tapped, by its place.
    let focus: Int?
    /// Its set in the big boxes, by its place, or all of them.
    var set: Int? = nil
    var every = false
}

// MARK: - The plan on screen

private struct PlanSet: Identifiable, Equatable {
    let id = UUID()
    var value: SetInput
    /// The RPE it is meant to be. Shown with RPE turned on in Settings, and kept without.
    var rpe: Double?
}

private struct PlanRow: Identifiable, Equatable {
    let id = UUID()
    let name: String
    var sets: [PlanSet]
    var note: String?

    init(_ exercise: PlannedExercise) {
        name = exercise.name
        note = exercise.note
        sets = exercise.sets.enumerated().map { PlanSet(value: $1, rpe: exercise.rpe($0)) }
    }

    var planned: PlannedExercise { PlannedExercise(name: name, sets: sets.map(\.value), rpes: sets.map(\.rpe), note: note) }
}

/// Everything the editor changes. One of these is one step of Undo.
private struct PlanDraft: Equatable {
    var dayName: String
    var rows: [PlanRow]
    /// Exercises done together, each group in the plan's order.
    var supersets: [[UUID]]
    /// Rep ranges and units changed here, by exercise key.
    var ranges: [String: ClosedRange<Int>] = [:]
    var units: [String: String] = [:]
    /// Exercises switched here to time (true) or to reps.
    var timed: [String: Bool] = [:]
    /// Picked here for this workout; nil: whatever its day starts at.
    var effort: Effort?
    /// On the whole workout.
    var note: String?
    /// The day has no plan of its own any more: it follows the schedule again.
    var follows = false

    init(_ plan: PlannedWorkout, _ groups: [[Int]]) {
        let rows = plan.exercises.map(PlanRow.init)
        dayName = plan.dayName
        effort = plan.effort
        note = plan.note
        self.rows = rows
        supersets = groups.map { $0.map { rows[$0].id } }
        tidy()
    }

    /// Each superset stands together where its first exercise is, in the plan's order. One exercise alone is none.
    mutating func tidy() {
        let ids = rows.map(\.id)
        supersets = supersets.map { group in ids.filter(group.contains) }.filter { $0.count > 1 }
        var order: [PlanRow] = []
        for row in rows where !order.contains(where: { $0.id == row.id }) {
            let group = supersets.first { $0.contains(row.id) } ?? [row.id]
            order += group.compactMap { id in rows.first { $0.id == id } }
        }
        rows = order
    }

    mutating func edit(_ row: UUID, _ change: (inout PlanRow) -> Void) {
        guard let i = rows.firstIndex(where: { $0.id == row }) else { return }
        change(&rows[i])
    }
}

/// The set in the big boxes, or every set of its exercise.
private struct PlanPick: Equatable {
    let row: UUID
    var set: UUID?
}

/// What the page keeps outside its state: none of it is drawn.
private final class PlanMemo {
    /// The change being made: several in a row on the same number are one step of Undo.
    var run: (tag: String, at: Date)?
    /// A number is held: all of its slide is one step, however long it takes.
    var holding = false
    var slides = 0
    /// The sets being slid, as they were when the hold began.
    var held: [UUID: SetInput] = [:]
    /// Where the finger was when a number of the list was held, how many steps it has gone since, and the last tick felt.
    var slideStart: CGFloat = 0
    var slideStep = 0
    var ticked = Date.distantPast
    /// Writes the plan to disk, a moment after the last change.
    var keeping: Task<Void, Never>?
    var kept = false
    /// The app was left with the editor open, and the changes were saved then; what they replaced.
    var committed = false
    var units: [String: String] = [:]
    var ranges: [String: ClosedRange<Int>] = [:]
    var timed: [String: Bool] = [:]
    /// The page as it was last saved for the rest of the app, and what the day held right after.
    var given: PlanDraft?
    var left: PlannedWorkout?
    /// What was last kept for the next time the app opens.
    var noted: (draft: PlanDraft, pick: PlanPick?)?
    /// The sets a number is being typed for, as they were before, and how many numbers have been typed.
    var untyped: [UUID: SetInput]?
    var typings = 0
    /// Where the list and its sets are: it changes with every frame of a scroll.
    var page: ScrollGeometry?
    var spots: [UUID: CGRect] = [:]
    var proxy: ScrollViewProxy?
    /// Takes the boxes' room away once the list has glided out of it.
    var rooming: Task<Void, Never>?
    /// The day was just cleared, and the page is on its way to its top.
    var clearing = false
    /// The exercises and the effort before the first of several picks of an effort, and the exercises after the last.
    var ease: (rows: [PlanRow], effort: Effort, after: [PlanRow])?
    /// What the page asks of the whole log, looked up once. Asked at every step of a slide, it went through every workout
    /// ever logged each time.
    private var facts: [String: Any] = [:]

    func fact<Fact>(_ name: String, _ find: () -> Fact) -> Fact {
        if let known = facts[name] as? Fact { return known }
        let found = find()
        facts[name] = found
        return found
    }
}

/// The picked set's frame, for the outline that goes from one set to the next.
private struct PickedFrame: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
}

/// A number in the list.
private struct PlanNumber: Equatable {
    let set: UUID
    let weight: Bool
}

// MARK: - The screen

struct PlanEditor: View {
    let start: PlanStart
    /// The `PlanTarget` it was opened for, and its tab.
    let key: UUID
    let tab: AppTab
    /// Opens the day again as it is now, in place of this.
    let anew: () -> Void
    @PageModel private var model: AppModel
    @Environment(AppRoute.self) private var route
    @CloseCard private var dismiss
    @Environment(\.cardFoot) private var foot
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.verticalSizeClass) private var vSize

    @State private var draft: PlanDraft
    /// As it opened.
    @State private var base: PlanDraft
    @State private var saved: PlannedWorkout?
    /// What Undo goes back through.
    @State private var steps: [PlanDraft] = []
    @State private var memo = PlanMemo()
    @State private var pick: PlanPick?
    /// Workouts tried for this day and left again: picking one brings back its own changes.
    @State private var others: [String: PlanDraft] = [:]
    @State private var saveFailed = false
    @State private var discarding = false
    @State private var choosingDay = false
    /// The efforts are out under their button.
    @State private var choosingEffort = false
    /// The name on its way as it is swiped.
    @State private var nameSlide = NameSlide()
    @State private var customDay = ""
    @State private var picking = false
    @State private var typing: Typing?
    /// The note being written.
    @State private var noting: Noting?
    @State private var rangeFor: RangeEdit?
    @State private var swipeOpen: UUID?
    /// The exercise whose dots were tapped.
    @State private var optionsFor: PlanRow?
    @State private var menuSources = MenuSources()
    /// The number of the list a finger holds.
    @State private var sliding: PlanNumber?

    /// The tab bar's room, or the home indicator's strip; the boxes' height, and the room kept for them at the end of the
    /// list.
    private var strip: CGFloat { floats ? 0 : foot ?? 0 }
    /// Open, an iPhone Duo shows the card in the middle, clear of the screen's edges (`CardStage`).
    private var floats: Bool { hSize == .regular && vSize == .regular }
    @State private var dockHeight: CGFloat = 0
    @State private var room: CGFloat = 0
    /// A short phone (iPhone SE): lower boxes, so a few sets stay in view above them.
    @State private var lowPage = false
    @State private var opened = Date()

    // Moving an exercise, as in the workout's own list (`WorkoutList`).
    @State private var frames: [UUID: CGRect] = [:]
    @State private var lifted: UUID?
    @State private var destination = 0
    @State private var holdStart: CGFloat = 0
    @State private var translation: CGFloat = 0
    /// The exercise the lifted one is over: letting go there makes them a superset.
    @State private var joinTarget: UUID?
    /// The supersets as drawn from the moment the exercise is let go, and the rows' heights with them.
    @State private var landing: (groups: [[UUID]], heights: [UUID: CGFloat])?
    @State private var drop: (() -> Void)?
    /// Counts saved drops: each one is drawn with no animation.
    @State private var landed = 0

    @ScaledMetric(relativeTo: .title3) private var repsWidth: CGFloat = 112
    /// "12 @8.5" in the reps' place, for an exercise with an RPE to aim at.
    @ScaledMetric(relativeTo: .title3) private var ratedWidth: CGFloat = 156

    private struct Typing: Identifiable {
        let pick: PlanPick
        let weight: Bool
        var id: String { "\(pick.row)-\(weight)" }
    }

    /// A note on an exercise, or on the whole workout.
    private struct Noting: Identifiable {
        var row: UUID?
        let id = UUID()
    }

    private struct RangeEdit: Identifiable {
        let name: String
        var id: String { name }
    }

    /// Everything is there in the first frame: filled in as the card came up, the page was laid out again in every frame
    /// of its slide.
    init(start: PlanStart, key: UUID, tab: AppTab, anew: @escaping () -> Void) {
        self.start = start
        self.key = key
        self.tab = tab
        self.anew = anew
        let draft = PlanDraft(start.plan, start.groups)
        _draft = State(initialValue: draft)
        _base = State(initialValue: draft)
        _saved = State(initialValue: start.saved)
        if let focus = start.focus {
            let name = start.plan.exercises[focus].name
            _pick = State(initialValue: draft.rows.first { $0.name == name }.flatMap { row in
                if start.every { return PlanPick(row: row.id) }
                let set = start.set.flatMap { row.sets.indices.contains($0) ? row.sets[$0] : nil } ?? row.sets.first
                return set.map { PlanPick(row: row.id, set: $0.id) }
            })
        }
    }

    private var date: DayDate { start.plan.date }
    private var resting: Bool { isRestDay(draft.dayName) }
    private var glide: Animation { reduceMotion ? Theme.fade : .smooth(duration: 0.34) }
    private var settle: Animation? { reduceMotion ? nil : .smooth(duration: 0.28) }
    private let pillFill = Theme.well

    var body: some View {
        VStack(spacing: 0) {
            header.readableColumn()
            list
        }
        .overlay(alignment: .bottom) {
            if floats {
                // Up from behind the card's own lower edge, not from the screen's: they ran on below the card.
                dock.frame(maxHeight: .infinity, alignment: .bottom)
                    .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            } else {
                dock
            }
        }
        // The page and the boxes run on under the home indicator, and a number pad on a card over them moves nothing.
        .ignoresSafeArea(.all, edges: .bottom)
        .onGeometryChange(for: Bool.self) { $0.size.height < 620 } action: { lowPage = $0 }
        .background(Theme.background)
        .movesForKeypad()
        .cardCloseGuard({
            guard !hasEdits || keep() else { discarding = true; return false }
            return true
        }, change: leaving)
        .onChange(of: draft) { keepSoon() }
        .onChange(of: pick) { keepSoon() }
        // Left for good from here, nothing is lost.
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in stepAside() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            // Once a new day has been picked up.
            DispatchQueue.main.async { comeBack() }
        }
        // Also back from another tab.
        .onAppear {
            route.savesPlan[tab] = { stepAside() }
            if !comeBack() { keepSoon() }
        }
        // Its day is over.
        .onChange(of: model.todayDate) { _, today in
            guard date < today else { return }
            typing = nil
            noting = nil
            finish()
        }
        .cardCover(isPresented: $discarding) {
            ConfirmCard(title: "Couldn’t save the plan",
                        message: "Your changes are still here. Closing leaves them out.",
                        confirmTitle: "Close anyway", cancelTitle: "Keep editing",
                        confirm: { discarding = false; dismiss() }, cancel: { discarding = false })
        }
        .cardCover(isPresented: $choosingDay, pageStays: true) { ClosesCard { dayPicker($0) } }
        .cardCover(isPresented: $picking, tall: true, pageStays: true) { ClosesCard { exercisePicker($0) } }
        .cardCover(item: $rangeFor, pageStays: true) { edit in
            RepRangeSheet(name: edit.name, range: range(edit.name)) { range in
                if range != self.range(edit.name) { change { $0.ranges[model.key(edit.name)] = range } }
            }
        }
        .cardCover(item: $typing, pageStays: true) { typing in
            if typing.weight, showsBand(typing.pick) { bandCard(typing) } else { numberCard(typing) }
        }
        .cardCover(item: $noting, pageStays: true) { noting in
            let row = draft.rows.first { $0.id == noting.row }
            PlanNoteCard(title: row.map { properName($0.name) } ?? shownName, initial: note(noting)) { put($0, noting) }
        }
        .optionsMenu(item: $optionsFor, sources: menuSources) { options($0) }
    }

    // MARK: Header

    private var header: some View {
        ZStack {
            Text(base.dayName.isEmpty && base.rows.isEmpty ? "Plan workout" : "Edit plan")
                .font(.headline)
                .fontDesign(.rounded)
                .accessibilityAddTraits(.isHeader)
            HStack {
                if !steps.isEmpty {
                    Button("Undo", systemImage: "arrow.uturn.backward", action: undo)
                        .buttonStyle(.glassCapsule).felt()
                        .transition(Theme.grow(.leading))
                }
                Spacer(minLength: 0)
                Button("Done", action: finish)
                    .font(.subheadline.weight(.bold))
                    .buttonStyle(PrimaryButtonStyle(height: Theme.tap, fullWidth: false, radius: Theme.tap / 2))
            }
            // Its own time: a number changes faster than the button can be seen to grow.
            .animation(glide, value: steps.isEmpty)
        }
        // The title and its two buttons share one line.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    // MARK: List

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    title
                        .padding(.horizontal, 6)
                        .padding(.bottom, 6)
                        .id(Self.top)
                    if !resting {
                        let ids = draft.rows.map(\.id)
                        VStack(spacing: 10) {
                            ForEach(draft.rows) { row in exercise(row, ids) }
                        }
                        .transaction(value: landed) { $0.animation = nil }
                        .animation(reduceMotion ? nil : Theme.snappy, value: lifted)
                        .transition(Theme.unfold)
                        if draft.rows.isEmpty, !isActivityDay(draft.dayName) {
                            Text("No exercises yet. Left empty, this day keeps its usual ones.")
                                .font(.body)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 6)
                                .transition(Theme.unfold)
                        }
                        Button("Add exercise", systemImage: "plus") { picking = true }
                            .buttonStyle(.glassSquircle)
                            .padding(.top, 2)
                            .transition(Theme.unfold)
                    }
                    GoingAwayButton(date: date, leave: { leave(for: $0) })
                    if !resting, !model.isSample, !draft.dayName.isEmpty || !draft.rows.isEmpty {
                        TapTwiceButton(words: "Clear day", again: "Tap again to clear", other: draft, delete: clearDay)
                            .padding(.top, Theme.section - 10)
                            .transition(Theme.unfold)
                    }
                    Color.clear.frame(height: 0).id(Self.end).accessibilityHidden(true)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, max(strip + Theme.section, room))
                .frame(maxWidth: .infinity)
                .readableColumn()
                .coordinateSpace(name: "planRows")
                .overlayPreferenceValue(PickedFrame.self) { spot in outline(spot) }
            }
            .softEdges()
            .onAppear { memo.proxy = proxy }
            .onScrollGeometryChange(for: ScrollGeometry.self) { $0 } action: { _, now in memo.page = now }
            .onScrollPhaseChange { _, phase in if phase == .interacting, swipeOpen != nil { swipeOpen = nil } }
            .onChange(of: pick) { _, now in
                guard lifted == nil else { return }
                makeRoom()
                if now != nil { revealSoon() }
            }
            .onChange(of: dockHeight) {
                makeRoom()
                revealSoon()
            }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: lifted) { _, new in new != nil }
        .sensoryFeedback(.selection, trigger: destination)
        .sensoryFeedback(.selection, trigger: joinTarget) { _, new in new != nil }
    }

    /// Room for the boxes at the end of the list. Not while an exercise is carried: the page would move under it.
    private func makeRoom() {
        guard lifted == nil, !memo.clearing else { return }
        let next = pick == nil ? 0 : dockHeight + 16
        guard next != room else { return }
        let least = strip + Theme.section
        let lost = max(least, room) - max(least, next)
        if lost > 0, let page = memo.page, let proxy = memo.proxy {
            // Scrolled down into the room that goes, the list would jump up by it in one frame. It glides back to its
            // end first, and the room goes when nobody sees it.
            let height = page.containerSize.height
            if height > 0, page.contentOffset.y > max(0, page.contentSize.height - lost - height) + 1 {
                withAnimation(glide) {
                    proxy.scrollTo(Self.end, anchor: UnitPoint(x: 0.5, y: 1 - max(least, next) / height))
                }
                memo.rooming?.cancel()
                memo.rooming = Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(400))
                    if !Task.isCancelled { makeRoom() }
                }
                return
            }
        }
        // More room is under the page's end, where it is not seen. Growing over many frames, it came too late for the
        // list to glide a low set up into it.
        withAnimation(justOpened || lost <= 0 ? nil : glide) { room = next }
    }

    /// Once the room is there.
    private func revealSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { reveal() }
    }

    /// Once more when a new set or exercise stands: the list is told where it is only as it comes in.
    private func revealNew(_ row: UUID) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            if pick?.row == row, sliding == nil { reveal() }
        }
    }

    private static let top = "planTop"
    private static let end = "planEnd"

    private var justOpened: Bool { Date().timeIntervalSince(opened) < 0.25 }

    /// Glides the list only as far as it takes to see the picked set over the boxes, with the one after it (or all of
    /// them, when all are picked), and not at all when they are in view.
    private func reveal() {
        guard let pick, let proxy = memo.proxy, lifted == nil, dockHeight > 0, let page = memo.page,
              let sets = draft.rows.first(where: { $0.id == pick.row })?.sets,
              let first = pick.set.map({ id in sets.firstIndex { $0.id == id } }) ?? 0, sets.indices.contains(first),
              let frame = memo.spots[sets[first].id] else { return }
        let last = pick.set == nil ? sets.count - 1 : min(first + 1, sets.count - 1)
        let end = memo.spots[sets[last].id]?.maxY ?? frame.maxY
        let height = page.containerSize.height, highest: CGFloat = 32
        let lowest = max(highest, height - dockHeight - (end - frame.minY) - 14)
        let top = frame.minY - page.contentOffset.y
        var place = min(max(highest, top), lowest)
        guard height > frame.height, abs(place - top) > 1 else { return }
        // A short phone has to move for most sets: then the exercise comes up whole under the bar, not the day's name cut
        // in half by it.
        if lowPage, let card = frames[pick.row] {
            let whole = frame.minY - card.minY + 14
            if (highest...lowest).contains(whole) { place = whole }
        }
        withAnimation(justOpened ? nil : glide) {
            proxy.scrollTo(sets[first].id, anchor: UnitPoint(x: 0.5, y: place / (height - frame.height)))
        }
    }

    private func outline(_ spot: Anchor<CGRect>?) -> some View {
        GeometryReader { geo in
            if let spot {
                let frame = geo[spot].insetBy(dx: -5, dy: -4)
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .strokeBorder(Theme.text, lineWidth: 2)
                    .frame(width: frame.width, height: frame.height)
                    .offset(x: frame.minX, y: frame.minY)
                    // Out of the set's own middle: the anchor counts from where it stood before the offset.
                    .transition(Theme.grow(UnitPoint(x: frame.midX / max(1, frame.width),
                                                     y: frame.midY / max(1, frame.height))))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var shownName: String { shown(resting ? restDayName : draft.dayName) }
    private var shownNames: [String] { swipeNames.map(shown) }

    private func shown(_ name: String) -> String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "Workout" : isRestDay(name) ? "Rest day" : name
    }

    /// One line, as on Today.
    private func nameLine(_ name: String) -> some View {
        HStack(spacing: 8) {
            Text(name)
                .font(.largeTitle.bold()).fontDesign(.rounded)
                .lineLimit(1)
                .minimumScaleFactor(0.35)
                .rolls(name)
            Image(systemName: "chevron.down").font(.headline)
        }
        .foregroundStyle(Theme.text)
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(date.date().formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                .font(.subheadline.weight(.semibold))
            Button {
                customDay = ""
                choosingDay = true
            } label: {
                nameLine(shownName).hidden()
                    .frame(maxWidth: .infinity, minHeight: Theme.tap, alignment: .leading)
                    // 22: the page's margin beside the name.
                    .overlay {
                        SwipedNames(slide: nameSlide, title: shownName, names: { shownNames }, lead: 22, trail: 22) { nameLine($0) }
                    }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.press)
            .accessibilityLabel(shownName)
            .accessibilityHint("Choose workout or name this day")
            // A sideways swipe anywhere on the name's line steps through the workouts, as on Today.
            .swipesNames(nameSlide, title: shownName, names: { shownNames }, enabled: lifted == nil && sliding == nil) { i in
                let names = swipeNames
                // Several quick swipes are one step of Undo.
                if names.indices.contains(i) { pickDay(names[i], "day") }
            }
            if let line = underTitle {
                Text(line)
                    .rolls(line)
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(Theme.unfold)
            }
            if hasEffort {
                VStack(alignment: .leading, spacing: 0) {
                    ChoicePill(text: effort.title, open: choosingEffort) {
                        Image(systemName: effort.symbol)
                    } toggle: {
                        withAnimation(reduceMotion ? nil : Theme.snappy) { choosingEffort.toggle() }
                    }
                    .accessibilityValue("Effort")
                    .accessibilityHint("Changes how hard this workout is meant to be")
                    EffortChoices(effort: effort, line: \.line, pick: pickEffort)
                        .padding(.top, Theme.group)
                        .unfolds(choosingEffort)
                }
                .padding(.top, 4)
                .transition(Theme.unfold)
            }
            if hasNote {
                Group {
                    if let note = draft.note {
                        noteButton(note, on: "this workout") { noting = Noting() }
                    } else {
                        Button { noting = Noting() } label: { Label { Text("Add note") } icon: { NoteIcon(written: false) } }
                            .buttonStyle(.glassCapsule).felt()
                            .accessibilityLabel("Add a note to this workout")
                    }
                }
                .padding(.top, 4)
                .transition(Theme.unfold)
            }
            if saveFailed {
                Text("Couldn’t save the plan. Your changes are still here.")
                    .font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(Theme.unfold)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Rest, a class, cardio and a workout with no exercises yet have no effort to pick.
    private var hasEffort: Bool { !resting && !draft.rows.isEmpty && !isActivityDay(draft.dayName) }
    /// Nothing to keep in mind on a rest day, or where no workout is picked yet.
    private var hasNote: Bool { !resting && !(draft.dayName.isEmpty && draft.rows.isEmpty) }
    private var effort: Effort { draft.effort ?? model.usualEffort(on: date) }

    /// Another effort: the suggested sets become the ones for it, and those typed by hand stay. Going back and forth counts
    /// from before the first pick, so the first one brings the sets back as they were.
    private func pickEffort(_ new: Effort) {
        let old = effort
        if new != old {
            var from = (rows: draft.rows, effort: old)
            if let ease = memo.ease, ease.after == draft.rows { from = (ease.rows, ease.effort) }
            let rows = new == from.effort ? from.rows : eased(from.rows, of: draft.dayName, from: from.effort, to: new)
            let usual = model.usualEffort(on: date)
            change("effort", glide) {
                $0.rows = rows
                $0.effort = new == usual ? nil : new
            }
            memo.ease = (from.rows, from.effort, rows)
        }
        withAnimation(glide) {
            choosingEffort = false
            settlePick()
        }
    }

    private func eased(_ rows: [PlanRow], of dayName: String, from old: Effort, to new: Effort) -> [PlanRow] {
        let sets = model.sets(of: rows.map(\.planned), on: date, dayName: dayName, from: old, to: new)
        return zip(rows, sets).map { row, sets in
            var row = row
            row.sets = sets.enumerated().map { i, set in
                guard row.sets.indices.contains(i) else { return PlanSet(value: set, rpe: row.sets.last?.rpe) }
                var own = row.sets[i]
                own.value = set
                return own
            }
            return row
        }
    }

    /// "Last done Dec 14", or what a class or cardio day asks for.
    private var underTitle: String? {
        let name = draft.dayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !resting else { return nil }
        if isActivityDay(name), draft.rows.isEmpty {
            return isClassDay(name) ? ClassHeartWords.plan
                                    : "Choose the activity and duration when you train."
        }
        let basis = memo.fact("basis " + name) { model.suggestionLabel(name) }
        return basis.isEmpty ? nil : basis
    }

    // MARK: Exercise

    /// The room a superset's title takes above its first exercise.
    private static let titleRoom: CGFloat = 44
    /// How far a superset's exercises sit in from the edge.
    private static let indent: CGFloat = 14

    private func exercise(_ row: PlanRow, _ ids: [UUID]) -> some View {
        let groups = landing?.groups ?? draft.supersets
        let group = groups.first { $0.contains(row.id) }
        let joined = group != nil
        let raised = lifted == row.id && drop == nil
        // Pulled out while lifted: it already looks like a single exercise. Only drawn so: the layout keeps its room, or
        // every row would move under the finger and the drop would land elsewhere.
        let pulled = joined && lifted == row.id && drop == nil && leaves(row.id, ids, groups)
        return SwipeToDelete(id: row.id, open: $swipeOpen, deleteLabel: "Remove exercise", onTap: nil,
                             onDelete: { remove(row.id) }) {
            card(row, ids)
        }
        .overlay {
            // Always there, a line that gains and loses its width: taken away as the exercise is let go, it stayed behind
            // where the card had been.
            Theme.squircle.strokeBorder(Theme.text, lineWidth: joinTarget == row.id ? 2.5 : 0).allowsHitTesting(false)
        }
        .offset(x: pulled ? -Self.indent : 0)
        .padding(.leading, joined ? Self.indent : 0)
        .overlay(alignment: .topLeading) {
            // A bar down the left, through the gap to the next one, so they read as one.
            if joined, let group {
                Capsule()
                    .fill(Theme.text)
                    .frame(width: 4)
                    .padding(.bottom, group.last == row.id ? 0 : -10)
                    .grown(!pulled, .top)
                    .transition(Theme.unfold)
                    .accessibilityHidden(true)
            }
        }
        .padding(.top, group?.first == row.id ? Self.titleRoom : 0)
        .overlay(alignment: .top) {
            if let group, group.first == row.id {
                HStack {
                    Text("SUPERSET")
                        .font(.caption.weight(.bold))
                    Spacer()
                    Button("Split") { split(group) }
                        .buttonStyle(.glassCapsule).felt()
                        .accessibilityLabel("Split superset")
                }
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .frame(height: Self.titleRoom)
                .padding(.bottom, 4)
                .grown(!pulled, .leading)
                .transition(Theme.unfold)
            }
        }
        .contentShape(Rectangle())
        // Around the swipe, not in it: a hold on the name or on a number kept the whole card from being swiped.
        .gesture(HoldToDrag(scrollsOver: sliding == nil ? span : nil, coordinateSpace: .named("planRows"),
                            began: { beginHold(row, ids, at: $0) },
                            changed: { moveHold(row.id, ids, to: $0) },
                            ended: { endHold(row.id, ids, cancelled: $0) }))
        // Over the finger: the exercise underneath, outline and all, can be hidden by the lifted one.
        .overlay(alignment: .topLeading) {
            ZStack(alignment: .bottomLeading) {
                if raised, let onto = joinTarget, let other = draft.rows.first(where: { $0.id == onto }) {
                    Text("Superset with \(properName(other.name))")
                        .font(.subheadline.weight(.semibold))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(Theme.onText)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Theme.text, in: Theme.squircleSmall)
                        .transition(Theme.grow(.bottomLeading))
                }
            }
            // Stands on the card's top edge, however many lines it takes.
            .frame(height: 0, alignment: .bottomLeading)
            .offset(y: -8)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        // A superset's title and bar come in where the exercise is on its way, not where it will land.
        .geometryGroup()
        .offset(y: offset(row.id, ids))
        .scaleEffect(raised ? 1.02 : 1)
        .shadow(color: .black.opacity(raised ? 0.35 : 0), radius: 14, y: 6)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("planRows")) } action: { frames[row.id] = $0 }
        .transition(Theme.unfold)
        // Outermost, or the row goes under the ones it passes.
        .zIndex(lifted == row.id ? 2 : 0)
    }

    /// What dragging and swiping an exercise do, behind its dots.
    private func options(_ row: PlanRow) -> OptionsMenu {
        let rows = draft.rows, group = draft.supersets.first { $0.contains(row.id) }
        var options: [MenuOption] = []
        if let at = rows.firstIndex(where: { $0.id == row.id }) {
            if group != nil {
                options.append(MenuOption(title: "Remove from superset", systemImage: "minus.circle") { leave(row.id) })
            } else if at + 1 < rows.count {
                let below = rows[at + 1]
                options.append(MenuOption(title: "Superset with \(properName(below.name))", systemImage: "link") {
                    joinBelow(row.id, below.id)
                })
            }
            if place(row.id, up: true) != nil { options.append(MenuOption(title: "Move up", systemImage: "arrow.up") { shift(row.id, by: -1) }) }
            if place(row.id, up: false) != nil {
                options.append(MenuOption(title: "Move down", systemImage: "arrow.down") { shift(row.id, by: 1) })
            }
        }
        options.append(MenuOption(title: "Remove exercise", systemImage: "minus.circle", destructive: true) { remove(row.id) })
        return OptionsMenu(title: properName(row.name), options: options)
    }

    private func card(_ row: PlanRow, _ ids: [UUID]) -> some View {
        let open = pick?.row == row.id
        let name = properName(row.name)
        // Nothing to open, and no sets to add: its time is logged on its own card.
        let cardio = cardioSpec(row.name) != nil
        return VStack(spacing: 6) {
            Button {
                guard !HoldGate.justHeld else { return }
                swipeOpen = nil
                withAnimation(glide) { pick = open ? nil : row.sets.first.map { PlanPick(row: row.id, set: $0.id) } }
            } label: {
                HStack(spacing: 8) {
                    Text(name)
                        .font(.title3.weight(.semibold))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.semibold))
                        .rotationEffect(.degrees(open ? 180 : 0))
                        .opacity(cardio ? 0 : 1)
                        .accessibilityHidden(true)
                }
                .padding(.leading, 6)
                // Beside the dots, which stand over the card's corner.
                .padding(.trailing, 38 + 40)
                // Only felt by a name on two or three lines, which stood against the card's edge.
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: Theme.tap)
                .contentShape(Rectangle())
            }
            // No press: a hold, to move the exercise, must not look like a tap.
            .buttonStyle(StillButtonStyle())
            .accessibilityLabel(name)
            .accessibilityValue(cardio ? "Cardio" : open ? "Open" : "Closed")
            .accessibilityHint(cardio ? "Hold to move it." : "Shows its first set in the large boxes. Hold to move it.")
            .accessibilityIdentifier("planRow." + model.key(row.name))
            .accessibilityAction(named: "Move up") { shift(row.id, by: -1) }
            .accessibilityAction(named: "Move down") { shift(row.id, by: 1) }
            .accessibilityAction(named: "Superset with the one below") {
                if let i = ids.firstIndex(of: row.id), i + 1 < ids.count { joinBelow(row.id, ids[i + 1]) }
            }
            .accessibilityAction(named: "Remove exercise") { remove(row.id) }
            .overlay(alignment: .topTrailing) {
                HStack(spacing: -4) {
                    Button {
                        guard !HoldGate.justHeld else { return }
                        swipeOpen = nil
                        noting = Noting(row: row.id)
                    } label: {
                        NoteIcon(written: row.note != nil)
                            .font(.body.weight(.semibold))
                            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                            .frame(width: Theme.tap, height: Theme.tap)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.press)
                    .accessibilityLabel(row.note == nil ? "Add a note to \(name)" : "Edit the note on \(name)")
                    DotsButton(label: "Options for \(name)") {
                        swipeOpen = nil
                        optionsFor = row
                    }
                    .menuSource(row.id, in: menuSources)
                }
                .padding(.trailing, -6)
            }
            if let note = row.note {
                noteButton(note, on: name) { noting = Noting(row: row.id) }
                    .padding(.horizontal, 6)
                    .transition(Theme.unfold)
            }
            VStack(spacing: 6) {
                ForEach(Array(row.sets.enumerated()), id: \.element.id) { index, set in
                    setRow(row, index, set).transition(Theme.unfold)
                }
            }
            .transformAnchorPreference(key: PickedFrame.self, value: .bounds) { spot, all in
                if open, pick?.set == nil { spot = all }
            }
            if row.sets.isEmpty, !cardio {
                Button("Add set", systemImage: "plus") { addSet(row.id) }.buttonStyle(.glassSquircle)
                    .transition(Theme.unfold)
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 4)
        .padding(.bottom, 10)
        .foregroundStyle(Theme.text)
        .background(Theme.tile, in: Theme.squircle)
        .unfolds(in: Theme.squircle)
    }

    /// A note as it was written; a tap changes it.
    private func noteButton(_ note: String, on what: String, _ open: @escaping () -> Void) -> some View {
        Button {
            guard !HoldGate.justHeld else { return }
            swipeOpen = nil
            open()
        } label: {
            PlanNoteLine(text: note)
                .frame(maxWidth: .infinity, minHeight: Theme.tap, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.press)
        .accessibilityLabel("Note on \(what): \(note)")
        .accessibilityHint("Edit the note")
    }

    private func note(_ noting: Noting) -> String? {
        noting.row == nil ? draft.note : draft.rows.first { $0.id == noting.row }?.note
    }

    /// Puts a note in the plan letter by letter, as a typed number is: whatever becomes of the card, or of the app, it is
    /// there. All of one card's typing is one step of Undo, and its X leaves none.
    private func put(_ text: String?, _ noting: Noting) {
        let new = planNote(text)
        memo.holding = true
        defer { memo.holding = false }
        change("note-\(noting.id)", glide) { draft in
            if let row = noting.row { draft.edit(row) { $0.note = new } } else { draft.note = new }
        }
    }

    private func setRow(_ row: PlanRow, _ index: Int, _ set: PlanSet) -> some View {
        let picked = pick?.row == row.id && (pick?.set == nil || pick?.set == set.id)
        let one = PlanPick(row: row.id, set: set.id)
        return HStack(spacing: 8) {
            Button { choose(one) } label: {
                Text("\(index + 1)")
                    .font(.subheadline.weight(.bold))
                    .monospacedDigit()
                    .contentTransition(.digits("\(index + 1)"))
                    .frame(width: 30, height: 30)
                    .picked(picked, in: Circle(), off: pillFill)
                    .frame(width: 36, height: Theme.tap)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.press)
            .accessibilityHidden(true)
            number(weightText(set.value, row.name), numeric: scale(row.name).weight(set.value.weight)?.value ?? 0,
                   label: "Set \(index + 1) weight", one, weight: true)
            number((set.value.failure ? "Failure" : set.value.repsPhrase) + rated(set), numeric: set.value.measure?.value ?? set.value.count,
                   label: "Set \(index + 1) \(set.value.measure?.noun ?? "reps")", one, weight: false)
                .frame(width: repsRoom(row))
        }
        .anchorPreference(key: PickedFrame.self, value: .bounds) { pick == one ? $0 : nil }
        .background {
            Color.clear
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("planRows")) } action: { memo.spots[set.id] = $0 }
        }
        // Three columns on one line: larger than this the numbers would shrink again to fit.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    /// " @8": the RPE a set is meant to be, only with RPE turned on in Settings.
    private func rated(_ set: PlanSet) -> String {
        model.prefs.rpeOn ? set.rpe.map { " " + AdvancedFormat.rpe($0) } ?? "" : ""
    }

    /// The reps stand in one column in an exercise: wider in one that has an RPE to aim at.
    private func repsRoom(_ row: PlanRow) -> CGFloat {
        model.prefs.rpeOn && row.sets.contains { $0.rpe != nil } ? ratedWidth : repsWidth
    }

    /// A number in the list: a tap brings its set into the boxes, a hold slides it right there.
    private func number(_ text: String, numeric: Double, label: String, _ one: PlanPick, weight: Bool) -> some View {
        let held = sliding == PlanNumber(set: one.set ?? UUID(), weight: weight)
        return Button { choose(one) } label: {
            Text(text)
                .font(.title3.weight(.semibold))
                .monospacedDigit()
                .contentTransition(.numericText(value: numeric))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: Theme.tap)
                .background(pillFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.press)
        // As the big numbers look while they are held (`DragAdjust`).
        .scaleEffect(held && !reduceMotion ? 1.05 : 1)
        .background {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Theme.text.opacity(held ? 0.12 : 0))
                .padding(-4)
        }
        .animation(reduceMotion ? nil : Theme.pop, value: held)
        .accessibilityLabel(label)
        .accessibilityValue(text)
        .accessibilityHint("Shows this set in the large boxes. Hold and slide to change it.")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: step(one, weight: weight, up: true)
            case .decrement: step(one, weight: weight, up: false)
            @unknown default: break
            }
        }
    }

    private func choose(_ one: PlanPick) {
        guard !HoldGate.justHeld else { return }
        withAnimation(glide) {
            swipeOpen = nil
            pick = pick == one ? nil : one
        }
    }

    // MARK: The boxes

    @ViewBuilder private var dock: some View {
        ZStack(alignment: .bottom) {
            if let pick, let row = draft.rows.first(where: { $0.id == pick.row }), !row.sets.isEmpty {
                boxes(pick, row)
                    .transition(Theme.rise)
            }
        }
        .frame(maxWidth: .infinity, alignment: .bottom)
    }

    private func boxes(_ pick: PlanPick, _ row: PlanRow) -> some View {
        let index = row.sets.firstIndex { $0.id == pick.set }
        let sets = index.map { [row.sets[$0].value] } ?? row.sets.map(\.value)
        let every = pick.set == nil
        let pair = sets.first?.pair ?? false
        let range = range(row.name)
        let weight = boxWeight(sets, row.name), reps = boxReps(sets)
        let time = sets.first?.measure
        let banded = showsBand(pick)
        // Different bands read "Mixed", as different weights that have no numbers do.
        var band: Band?
        if case let .band(one)? = sets.first?.weight, sets.allSatisfy({ $0.weight == .band(one) }) { band = one }
        let label = every ? "All sets" : "Set \((index ?? 0) + 1)"
        return VStack(spacing: lowPage ? 8 : 10) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(properName(row.name))
                        .rolls(row.id)
                        .font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(label).contentTransition(.digits(label)).rolls(every).font(.subheadline)
                }
                Spacer(minLength: 0)
                Button("Close", systemImage: "chevron.down") { withAnimation(glide) { self.pick = nil } }
                    .labelStyle(.iconOnly)
                    .buttonStyle(GlassCircleStyle())
                    .accessibilityLabel("Close the boxes")
            }
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            HStack(spacing: Theme.group) {
                ValueTile(
                    label: banded ? "Band" : pair ? "\(unit(row.name)) each" : unit(row.name), value: weight.text, numeric: weight.numeric,
                    labelAction: nil,
                    tap: { type(pick, weight: true) },
                    minus: { step(pick, weight: true, up: false) },
                    plus: { step(pick, weight: true, up: true) },
                    noun: banded ? "band" : "weight", spoken: weight.spoken,
                    tapHint: banded ? "Choose the band’s color and thickness" : "Type the weight, or change its unit",
                    dragBegin: { hold(pick, weight: true) },
                    dragApply: { slide(pick, weight: true, steps: $0) },
                    platesAction: loadsPlates(row.name) && !pair && !banded ? { type(pick, weight: true) } : nil,
                    band: band
                )
                ValueTile(
                    label: time.map { reps.same ? $0.face.unit : $0.unit } ?? "reps", value: reps.text, numeric: reps.numeric,
                    // A time has no range to work through.
                    labelAction: time == nil ? { rangeFor = RangeEdit(name: row.name) } : nil,
                    tap: { type(pick, weight: false) },
                    minus: { step(pick, weight: false, up: false) },
                    plus: { step(pick, weight: false, up: true) },
                    noun: time?.noun ?? "reps", spoken: reps.spoken,
                    tapHint: time == nil ? "Type the reps, choose Failure, or count time" : "Type the \(time?.noun ?? "time"), or count reps",
                    switchTitle: "Range \(range.lowerBound)\u{2013}\(range.upperBound)",
                    labelHint: "Changes the rep range",
                    labelFill: Theme.text.opacity(0.1),
                    dragBegin: { hold(pick, weight: false) },
                    dragApply: { slide(pick, weight: false, steps: $0) }
                )
            }
            .fixedSize(horizontal: false, vertical: true)
            // Lower boxes on a short phone, as on the logging screen.
            .environment(\.loggingHeight, lowPage ? 465 : 495)
            if model.prefs.rpeOn {
                RPEStrip(selection: Binding(get: { rpe(pick) }, set: { aim(at: $0, pick) }))
                    .dynamicTypeSize(...DynamicTypeSize.xLarge)
            }
            ViewThatFits(in: .horizontal) {
                boxButtons(pick, row, index, short: false)
                boxButtons(pick, row, index, short: true)
            }
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
        }
        .padding(.horizontal, 16)
        .padding(.top, lowPage ? 8 : 14)
        // Clear of the tab bar, which stands over the page.
        .padding(.bottom, max(strip, 4) + 8)
        .readableColumn()
        .background {
            let shape = UnevenRoundedRectangle(topLeadingRadius: Theme.radiusLarge, topTrailingRadius: Theme.radiusLarge,
                                               style: .continuous)
            shape.fill(Theme.background)
                .overlay { shape.strokeBorder(Theme.edge, lineWidth: 1) }
                // Its lower edge is never seen, also as it comes up.
                .padding(.bottom, -60)
                .padding(.horizontal, -1)
        }
        // A touch between the boxes is not one for the list under them.
        .contentShape(Rectangle())
        .onTapGesture {}
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { dockHeight = $0 }
        .accessibilityElement(children: .contain)
    }

    private func boxButtons(_ pick: PlanPick, _ row: PlanRow, _ index: Int?, short: Bool) -> some View {
        let every = pick.set == nil
        let last = every || row.sets.count == 1
        return HStack(spacing: 8) {
            if row.sets.count > 1 {
                Button {
                    withAnimation(glide) { self.pick?.set = every ? row.sets.first?.id : nil }
                } label: {
                    Text("All sets")
                        .font(.subheadline.weight(.semibold))
                        .fontDesign(.rounded)
                        .padding(.horizontal, 16)
                        .frame(maxWidth: .infinity, minHeight: Theme.tap)
                        .contentShape(Capsule())
                        .picked(every, in: Capsule())
                }
                .buttonStyle(.glassPress)
                .accessibilityAddTraits(every ? .isSelected : [])
                .fixedSize(horizontal: !short, vertical: false)
                .transition(Theme.grow(.leading))
            }
            Button { addSet(row.id) } label: { Text("Add set") }
                .buttonStyle(GlassCapsuleStyle(fullWidth: true)).felt()
                .fixedSize(horizontal: !short, vertical: false)
            Button {
                if last { remove(row.id) } else if let id = pick.set { removeSet(row.id, id) }
            } label: {
                Text(short ? "Remove" : last ? "Remove exercise" : "Remove set \((index ?? 0) + 1)")
                    .contentTransition(.digits("\((index ?? 0) + 1)"))
                    .rolls(last, alignment: .center)
            }
            .buttonStyle(GlassCapsuleStyle(fullWidth: true)).felt()
            .accessibilityLabel(last ? "Remove exercise" : "Remove set \((index ?? 0) + 1)")
        }
    }

    // MARK: What the numbers say

    private func unit(_ name: String) -> String { draft.units[model.key(name)] ?? model.unit(name) }
    private func scale(_ name: String) -> WeightScale { WeightScale(from: model.prefs.logUnit, to: unit(name)) }
    private func range(_ name: String) -> ClosedRange<Int> { draft.ranges[model.key(name)] ?? model.repRange(name) }
    private func allowsBodyweight(_ name: String) -> Bool {
        memo.fact("bodyweight " + name) { bodyweightPossible(model.doc, model.settings, name) }
    }

    private func weightText(_ set: SetInput, _ name: String) -> String {
        Format.weight(scale(name).set(set), units: unit(name)) ?? (allowsBodyweight(name) ? "Bodyweight" : "\u{2013}")
    }

    /// One weight, or the lightest and the heaviest of several.
    private func boxWeight(_ sets: [SetInput], _ name: String) -> (text: String, numeric: Double, spoken: String) {
        let shown = sets.map { scale(name).weight($0.weight) }
        func short(_ weight: Weight?) -> String {
            weight == nil && !allowsBodyweight(name) ? "\u{2013}" : Format.weight(weight)
        }
        let numbers = shown.compactMap { $0?.value }
        if Set(shown).count > 1 {
            guard numbers.count == shown.count, let low = numbers.min(), let high = numbers.max() else {
                return ("Mixed", numbers.first ?? 0, "Different weights")
            }
            return ("\(jsNumber(low))\u{2013}\(jsNumber(high))", low, "\(jsNumber(low)) to \(jsNumber(high)) \(unit(name))")
        }
        guard let first = sets.first else { return ("\u{2013}", 0, "No weight yet") }
        return (short(shown[0]), numbers.first ?? 0,
                first.weight == nil && !allowsBodyweight(name) ? "No weight yet" : weightText(first, name))
    }

    /// `same`: every set has this number.
    private func boxReps(_ sets: [SetInput]) -> (text: String, numeric: Double, spoken: String, same: Bool) {
        guard let first = sets.first else { return ("\u{2013}", 0, "", true) }
        let times = sets.compactMap(\.measure)
        if let time = times.first {
            guard times.count == sets.count, Set(times.map(\.unit)).count == 1 else { return ("Mixed", 0, "Different sets", false) }
            let low = times.map(\.value).min() ?? 0, high = times.map(\.value).max() ?? 0
            guard low != high else { return (time.face.value, low, time.phrase, true) }
            return ("\(jsNumber(low))\u{2013}\(jsNumber(high))", low, "\(jsNumber(low)) to \(jsNumber(high)) \(time.unit)", false)
        }
        if sets.contains(where: { $0.failure }) {
            return sets.allSatisfy(\.failure) ? ("Fail", 0, "To failure", true) : ("Mixed", 0, "Different reps", false)
        }
        let counts = sets.map(\.count)
        if let low = counts.min(), let high = counts.max(), low != high {
            return ("\(jsNumber(low))\u{2013}\(jsNumber(high))", low, "\(jsNumber(low)) to \(jsNumber(high)) reps", false)
        }
        return (first.countText, first.count, first.repsPhrase, true)
    }

    // MARK: Changing numbers

    /// Makes one change. Changes with the same `tag`, one right after the other, are one step of Undo; so is all of a
    /// slide. Back where it started, there is no step left to undo.
    private func change(_ tag: String? = nil, _ animation: Animation? = Theme.snappy, _ edit: (inout PlanDraft) -> Void) {
        var next = draft
        edit(&next)
        guard next != draft else { return }
        if next.follows == draft.follows { next.follows = false }
        let now = Date()
        let same = tag != nil && memo.run?.tag == tag && !steps.isEmpty
            && (memo.holding || now.timeIntervalSince(memo.run?.at ?? .distantPast) < 0.9)
        if let tag { memo.run = (tag, now) } else { memo.run = nil }
        withAnimation(animation) {
            if !same { steps = Array(steps.suffix(99)) + [draft] }
            draft = next
            if steps.last == next {
                steps.removeLast()
                memo.run = nil
            }
        }
    }

    private func undo() {
        guard let last = steps.last else { return }
        memo.run = nil
        withAnimation(glide) {
            steps.removeLast()
            draft = last
            swipeOpen = nil
            settlePick()
        }
        Haptics.lightTap()
    }

    /// The boxes stay on a set that is still there.
    private func settlePick() {
        guard let now = pick else { return }
        guard let row = draft.rows.first(where: { $0.id == now.row }), !row.sets.isEmpty, !resting else { return pick = nil }
        if let set = now.set, !row.sets.contains(where: { $0.id == set }) { pick?.set = row.sets.last?.id }
    }

    /// Changes the numbers of the picked set, or of every one.
    private func set(_ pick: PlanPick, _ tag: String?, _ edit: (inout SetInput, UUID) -> Void) {
        change(tag, Theme.quick) { draft in
            draft.edit(pick.row) { row in
                for i in row.sets.indices where pick.set == nil || row.sets[i].id == pick.set {
                    edit(&row.sets[i].value, row.sets[i].id)
                }
            }
        }
    }

    private func name(_ pick: PlanPick) -> String { draft.rows.first { $0.id == pick.row }?.name ?? "" }
    private func increment(_ name: String) -> Double { unit(name) == "kg" ? 2.5 : 5 }

    /// The minus and plus buttons: the next 5 lb (2.5 kg), or the next whole rep.
    private func step(_ pick: PlanPick, weight: Bool, up: Bool) {
        let before = draft, name = name(pick), scale = scale(name), size = increment(name)
        set(pick, "\(weight)-\(pick.row)-\(pick.set?.uuidString ?? "all")") { set, _ in
            guard weight else {
                if let measure = set.measure {
                    set.measure = measure.stepped(up: up)
                } else if set.failure {
                    set.failure = false
                    set.count = max(set.count, 1)
                } else {
                    set.count = up ? min(set.count.rounded(.down) + 1, max(mostReps, set.count)) : max(set.count.rounded(.up) - 1, 1)
                }
                return
            }
            switch scale.weight(set.weight) {
            case let .band(band)?: set.weight = .band(band.stepped(up ? 1 : -1))
            case nil where usesBand(model.settings, name):
                if up { set.weight = Band(color: nil, thickness: .medium).map(Weight.band) }
            case nil: if up { set.weight = scale.input(.number(size)) }
            case .max: if !up { set.weight = .number(heaviest(model.doc, model.settings, name) ?? 100) }
            case let .number(w)?:
                let next = steppedValue(w, up: up, step: size, converted: unit(name) != model.prefs.logUnit)
                set.weight = next > 0 ? scale.input(.number(min(next, 2000)))
                    : allowsBodyweight(name) ? nil : scale.input(.number(size))
            }
        }
        if draft != before { Haptics.tick() }
    }

    /// A number is held. False when there is nothing to slide (Max).
    private func hold(_ pick: PlanPick, weight: Bool) -> Bool {
        guard lifted == nil, let row = draft.rows.first(where: { $0.id == pick.row }) else { return false }
        let held = row.sets.filter { pick.set == nil || $0.id == pick.set }
        guard !weight || held.contains(where: { $0.value.weight != .max }) else { return false }
        memo.held = Dictionary(held.map { ($0.id, $0.value) }, uniquingKeysWith: { a, _ in a })
        memo.slides += 1
        return true
    }

    /// A card held: one of its numbers slides, anywhere else the exercise is lifted.
    private func beginHold(_ row: PlanRow, _ ids: [UUID], at point: CGPoint) {
        guard swipeOpen != row.id else { return }
        guard let set = row.sets.first(where: { memo.spots[$0.id]?.insetBy(dx: 0, dy: -3).contains(point) == true }),
              let frame = memo.spots[set.id], point.x > frame.minX + 40
        else { return beginMove(row.id, ids, at: point.y) }
        let weight = point.x < frame.maxX - repsRoom(row) - 4
        guard sliding == nil, hold(PlanPick(row: row.id, set: set.id), weight: weight) else { return }
        HoldGate.began()
        swipeOpen = nil
        memo.slideStart = point.y
        memo.slideStep = 0
        sliding = PlanNumber(set: set.id, weight: weight)
        Haptics.hold()
    }

    private func moveHold(_ row: UUID, _ ids: [UUID], to point: CGPoint) {
        guard let sliding else { return move(row, ids, to: point.y) }
        let next = dragStep(travel: Double(memo.slideStart - point.y), current: memo.slideStep, pointsPerStep: 14)
        guard next != memo.slideStep else { return }
        memo.slideStep = next
        slide(PlanPick(row: row, set: sliding.set), weight: sliding.weight, steps: next)
        if Date().timeIntervalSince(memo.ticked) > 0.05 {
            Haptics.tick()
            memo.ticked = Date()
        }
    }

    private func endHold(_ row: UUID, _ ids: [UUID], cancelled: Bool) {
        guard let held = sliding else { return endMove(row, ids, cancelled: cancelled) }
        if cancelled, memo.slideStep != 0 { slide(PlanPick(row: row, set: held.set), weight: held.weight, steps: 0) }
        sliding = nil
        HoldGate.ended()
    }

    /// Every held set `steps` steps from where it was when the hold began.
    private func slide(_ pick: PlanPick, weight: Bool, steps: Int) {
        let name = name(pick), scale = scale(name), size = increment(name)
        memo.holding = true
        defer { memo.holding = false }
        set(pick, "slide-\(memo.slides)") { set, id in
            guard let from = memo.held[id] else { return }
            guard steps != 0 else { set = from; return }
            guard weight else {
                if let measure = from.measure { set.measure = measure.stepped(by: steps); return }
                set.failure = false
                set.count = dragAdjustedValue(start: max(from.count, 1), steps: steps, increment: 0.5, lower: 1, upper: max(mostReps, from.count))
                return
            }
            guard from.weight != .max else { return }
            if case let .band(band)? = from.weight {
                set.weight = .band(band.stepped(steps))
                return
            }
            // No band picked yet: nothing to slide.
            if from.weight == nil, usesBand(model.settings, name) { return }
            let value = dragAdjustedValue(start: scale.weight(from.weight)?.value ?? 0, steps: steps, increment: size,
                                          lower: allowsBodyweight(name) ? 0 : size, upper: 2000)
            set.weight = value > 0 ? scale.input(.number((value * 100).rounded() / 100), original: from.weight) : nil
        }
    }

    /// The RPE the picked sets are meant to be; nil when they differ.
    private func rpe(_ pick: PlanPick) -> Double? {
        let sets = draft.rows.first { $0.id == pick.row }?.sets.filter { pick.set == nil || $0.id == pick.set } ?? []
        return Set(sets.map(\.rpe)).count == 1 ? sets[0].rpe : nil
    }

    private func aim(at rpe: Double?, _ pick: PlanPick) {
        change("rpe-\(pick.row)-\(pick.set?.uuidString ?? "all")", Theme.quick) { draft in
            draft.edit(pick.row) { row in
                for i in row.sets.indices where pick.set == nil || row.sets[i].id == pick.set { row.sets[i].rpe = rpe }
            }
        }
    }

    private func supportsEach(_ name: String) -> Bool {
        memo.fact("each " + name) { DossierCore.supportsEach(name, doc: model.doc, model.settings) }
    }

    private func switchUnit(_ name: String) {
        change(nil, Theme.quick) { $0.units[model.key(name)] = unit(name) == "lb" ? "kg" : "lb" }
    }

    private func togglePair(_ row: UUID, to pair: Bool) {
        change(nil, Theme.quick) { draft in
            draft.edit(row) { row in for i in row.sets.indices { row.sets[i].value.pair = pair } }
        }
    }

    private func picked(_ pick: PlanPick) -> [SetInput] {
        let sets = draft.rows.first { $0.id == pick.row }?.sets ?? []
        let one = sets.filter { $0.id == pick.set }
        return (one.isEmpty ? sets : one).map(\.value)
    }

    /// The picked sets are done with a band: their first one has one, or none yet on an exercise that takes one.
    private func showsBand(_ pick: PlanPick) -> Bool {
        switch picked(pick).first?.weight {
        case .band?: return true
        case nil: return usesBand(model.settings, name(pick))
        case .number?, .max?: return false
        }
    }

    private func bandCard(_ typing: Typing) -> some View {
        let name = name(typing.pick), row = draft.rows.first { $0.id == typing.pick.row }
        let index = row?.sets.firstIndex { $0.id == typing.pick.set }
        var band: Band?
        if case let .band(one)? = picked(typing.pick).first?.weight { band = one }
        return BandCard(band: band, subtitle: "\(properName(name)), \(index.map { "Set \($0 + 1)" } ?? "All sets")",
                        useWeight: { useBand(false, typing.pick) }) { band in
            set(typing.pick, nil) { set, _ in
                set.weight = .band(band)
                set.pair = false
            }
        }
    }

    /// With a band or by weight, for the exercise from now on and for all its sets in this plan.
    private func useBand(_ on: Bool, _ pick: PlanPick) {
        let name = name(pick)
        model.setUsesBand(name, on)
        set(PlanPick(row: pick.row, set: nil), nil) { set, _ in set = bandFitted(set, model.doc, model.settings, name) }
    }

    /// By time or by reps, for all the exercise's sets in this plan, and from now on once the plan is saved.
    private func useTime(_ on: Bool, _ pick: PlanPick) {
        let name = name(pick), settings = settingTime(model.settings, name, on)
        // What the X goes back to is counted the new way too.
        memo.untyped = nil
        change(nil, Theme.snappy) { draft in
            draft.timed[model.key(name)] = on
            draft.edit(pick.row) { row in
                for i in row.sets.indices { row.sets[i].value = timeFitted(row.sets[i].value, model.doc, settings, name) }
            }
        }
    }

    private func numberCard(_ typing: Typing) -> some View {
        let name = name(typing.pick), row = draft.rows.first { $0.id == typing.pick.row }
        let index = row?.sets.firstIndex { $0.id == typing.pick.set }
        let first = scale(name).set((index.flatMap { row?.sets[$0] } ?? row?.sets.first)?.value ?? SetInput(weight: nil, reps: 8))
        return PlanNumberCard(weight: typing.weight, set: first, name: name, unit: unit(name),
                              which: index.map { "Set \($0 + 1)" } ?? "All sets",
                              allowsBodyweight: allowsBodyweight(name), pair: supportsEach(name) ? first.pair : nil,
                              switchUnit: { switchUnit(name) },
                              switchPair: { togglePair(typing.pick.row, to: !first.pair) },
                              useBand: offersBand(model.settings, name) ? { useBand(true, typing.pick) } : nil,
                              useTime: { useTime($0, typing.pick) }) { put($0, typing) }
    }

    /// Opens the number pad on the picked sets.
    private func type(_ pick: PlanPick, weight: Bool) {
        memo.untyped = nil
        memo.typings += 1
        typing = Typing(pick: pick, weight: weight)
    }

    /// Puts a number in the plan key by key, as it is typed: whatever becomes of the card, or of the app, it is there. Nil,
    /// for an emptied field and the card's X, puts back what the sets had. All of one card's typing is one step of Undo.
    private func put(_ new: PlanNumberCard.Change?, _ typing: Typing) {
        let sets = draft.rows.first { $0.id == typing.pick.row }?.sets.filter { typing.pick.set == nil || $0.id == typing.pick.set } ?? []
        if memo.untyped == nil {
            guard new != nil else { return }
            memo.untyped = Dictionary(sets.map { ($0.id, $0.value) }, uniquingKeysWith: { a, _ in a })
        }
        let before = memo.untyped ?? [:], scale = scale(name(typing.pick))
        memo.holding = true
        defer { memo.holding = false }
        set(typing.pick, "typed-\(memo.typings)") { set, id in
            switch new {
            case let .weight(weight)?: set.weight = scale.input(weight, original: before[id]?.weight)
            case let .reps(count)?: set.failure = false; set.count = count
            case let .measure(measure)?: set = SetInput(weight: set.weight, pair: set.pair, measure: measure)
            case .failure?: set = SetInput(weight: set.weight, pair: set.pair, count: 0, failure: true)
            case nil:
                guard var was = before[id] else { return }
                if typing.weight {
                    set.weight = was.weight
                } else {
                    was.weight = set.weight
                    was.pair = set.pair
                    set = was
                }
            }
        }
    }

    // MARK: Sets and exercises

    /// Another set like the last one (or the suggested first set when there is none), and the boxes go to it.
    private func addSet(_ id: UUID) {
        guard let row = draft.rows.first(where: { $0.id == id }) else { return }
        let new = PlanSet(value: row.sets.last?.value ?? model.suggestedSets(row.name, on: date, effort: effort).first ?? SetInput(weight: nil, reps: 8),
                          rpe: row.sets.last?.rpe)
        change(nil, glide) { draft in
            draft.edit(id) { $0.sets.append(new) }
        }
        // With all the sets picked, the new one is one of them.
        if pick?.row != id || pick?.set != nil { withAnimation(glide) { pick = PlanPick(row: id, set: new.id) } }
        revealNew(id)
    }

    private func removeSet(_ row: UUID, _ id: UUID) {
        guard let sets = draft.rows.first(where: { $0.id == row })?.sets, let i = sets.firstIndex(where: { $0.id == id })
        else { return }
        let next = i + 1 < sets.count ? sets[i + 1].id : sets[max(0, i - 1)].id
        withAnimation(glide) { pick = PlanPick(row: row, set: next) }
        change(nil, glide) { $0.edit(row) { $0.sets.remove(at: i) } }
    }

    private func remove(_ id: UUID) {
        if pick?.row == id { withAnimation(glide) { pick = nil } }
        change(nil, glide) { draft in
            draft.rows.removeAll { $0.id == id }
            draft.tidy()
        }
    }

    private func add(_ name: String) {
        guard cardioSpec(name) == nil else { return }
        let key = model.key(name)
        guard !draft.rows.contains(where: { model.key($0.name) == key }) else { return }
        let row = PlanRow(PlannedExercise(name: name, sets: model.suggestedSets(name, on: date, effort: effort)))
        change(nil, glide) { draft in
            if resting || draft.dayName.isEmpty { draft.dayName = "Workout" }
            draft.rows.append(row)
        }
        withAnimation(glide) { pick = row.sets.first.map { PlanPick(row: row.id, set: $0.id) } }
        revealNew(row.id)
    }

    private func split(_ group: [UUID]) {
        change(nil, glide) { $0.supersets.removeAll { $0 == group } }
    }

    private func join(_ id: UUID, onto target: UUID) {
        change(nil, glide) { draft in
            let ids = draft.rows.map(\.id)
            draft.supersets = supersets(draft.supersets, moving: id, onto: target, leaving: false, order: ids)
            draft.tidy()
        }
    }

    /// A superset of an exercise and the one under it, in the order they stand. One that is in a superset already takes
    /// this one in at its end.
    private func joinBelow(_ id: UUID, _ below: UUID) {
        change(nil, glide) { draft in
            if let i = draft.supersets.firstIndex(where: { $0.contains(below) }) {
                draft.supersets[i].append(id)
                // After the last of them: `tidy` puts them where their first one is.
                if let from = draft.rows.firstIndex(where: { $0.id == id }),
                   let last = draft.rows.lastIndex(where: { draft.supersets[i].contains($0.id) && $0.id != id }) {
                    draft.rows.insert(draft.rows.remove(at: from), at: last)
                }
            } else {
                draft.supersets.append([id, below])
            }
            draft.tidy()
        }
    }

    /// Out of its superset, right after it: from the middle of three, the other two close up.
    private func leave(_ id: UUID) {
        change(nil, glide) { draft in
            draft.supersets = draft.supersets.map { $0.filter { $0 != id } }
            draft.tidy()
        }
    }

    private func place(_ id: UUID, up: Bool) -> Int? {
        shiftedPlace(of: id, in: draft.rows.map(\.id), groups: draft.supersets, up: up)
    }

    private func shift(_ id: UUID, by step: Int) {
        change(nil, glide) { draft in
            guard let i = draft.rows.firstIndex(where: { $0.id == id }), let place = place(id, up: step < 0) else { return }
            draft.rows.insert(draft.rows.remove(at: i), at: place)
            draft.tidy()
        }
    }

    /// What a card brings in is put on the page once the card is gone (`CloseCard`).
    private func exercisePicker(_ close: CloseCard.Action) -> some View {
        VStack(alignment: .leading, spacing: Theme.group) {
            CardBar(title: "Add exercise", close: { close() })
            ScrollView {
                ExercisePicker(onPick: { name in close { add(name) } }, inline: true, day: draft.dayName,
                               excludedKeys: Set(draft.rows.map { model.key($0.name) }))
            }
        }
        .padding(20).background(Theme.background, in: Theme.squircle)
    }

    // MARK: Moving an exercise

    private func offset(_ id: UUID, _ ids: [UUID]) -> CGFloat {
        guard let lifted, let from = ids.firstIndex(of: lifted), let i = ids.firstIndex(of: id),
              let height = landing?.heights[lifted] ?? frames[lifted]?.height else { return 0 }
        if lifted == id { return translation }
        if i > from && i <= destination { return -height - 10 }
        if i < from && i >= destination { return height + 10 }
        return 0
    }

    /// From the first exercise to the last: how far carrying one scrolls the page.
    private var span: ClosedRange<CGFloat>? {
        let shown = draft.rows.compactMap { frames[$0.id] }
        guard let top = shown.map(\.minY).min(), let bottom = shown.map(\.maxY).max() else { return nil }
        return top...bottom
    }

    /// The order with `id` moved to where it would land now.
    private func order(_ id: UUID, _ ids: [UUID], at place: Int) -> [UUID] {
        var out = ids.filter { $0 != id }
        out.insert(id, at: max(0, min(place, out.count)))
        return out
    }

    /// Lifted, `id` would land away from every other exercise of its superset: letting go takes it out.
    private func leaves(_ id: UUID, _ ids: [UUID], _ groups: [[UUID]]) -> Bool {
        guard joinTarget == nil, let group = groups.first(where: { $0.contains(id) }) else { return false }
        let order = order(id, ids, at: destination)
        guard let i = order.firstIndex(of: id) else { return false }
        return ![i - 1, i + 1].contains { order.indices.contains($0) && group.contains(order[$0]) }
    }

    /// The exercise under the lifted one's middle, when it is well inside it (the middle half): a drop there joins them.
    private func under(_ id: UUID, _ ids: [UUID], center: CGFloat) -> UUID? {
        let own = draft.supersets.first { $0.contains(id) } ?? []
        return ids.first { other in
            guard other != id, !own.contains(other), let frame = frames[other] else { return false }
            let top = frame.minY + offset(other, ids)
            return center > top + frame.height * 0.25 && center < top + frame.height * 0.75
        }
    }

    private func beginMove(_ id: UUID, _ ids: [UUID], at y: CGFloat) {
        guard lifted == nil, let from = ids.firstIndex(of: id) else { return }
        HoldGate.began()
        swipeOpen = nil
        destination = from
        holdStart = y
        translation = 0
        landing = nil
        lifted = id
        // The boxes go down out of the way; the room for them stays until the exercise is let go.
        withAnimation(glide) { pick = nil }
    }

    private func move(_ id: UUID, _ ids: [UUID], to y: CGFloat) {
        guard lifted == id, drop == nil, let from = ids.firstIndex(of: id), let frame = frames[id] else { return }
        translation = y - holdStart
        // Over the middle of another: it is outlined, and the others hold still until the exercise moves on.
        let target = under(id, ids, center: frame.midY + translation)
        if target != joinTarget { withAnimation(settle) { joinTarget = target } }
        guard target == nil else { return }
        let mids = ids.map { Double(frames[$0]?.midY ?? .infinity) }
        guard mids.allSatisfy(\.isFinite) else { return }
        let next = reorderDestination(mids: mids, from: from, current: destination, center: Double(frame.midY + translation))
        if next != destination { withAnimation(reduceMotion ? nil : Theme.snappy) { destination = next } }
    }

    /// The finger is up: see `ReorderDrop`.
    private func endMove(_ id: UUID, _ ids: [UUID], cancelled: Bool) {
        HoldGate.ended()
        guard lifted == id, drop == nil, let from = ids.firstIndex(of: id) else { return }
        let groups = draft.supersets
        let leaving = !cancelled && leaves(id, ids, groups)
        let hover = order(id, ids, at: destination)
        // Let go between two exercises of another superset: it joins that one.
        var onto = cancelled ? nil : joinTarget
        if !cancelled, onto == nil, let i = hover.firstIndex(of: id), i > 0, i + 1 < hover.count,
           let group = groups.first(where: { $0.contains(hover[i - 1]) && $0.contains(hover[i + 1]) }), !group.contains(id) {
            onto = hover[i - 1]
        }
        let place = cancelled ? from : onto.map { joinPlace(id, onto: $0, ids, groups) } ?? destination
        let final = order(id, ids, at: place)
        // A superset made or split opens or closes its title, its bar and its indent as the exercise glides, not after.
        let after = cancelled ? groups : supersets(groups, moving: id, onto: onto, leaving: leaving, order: final)
        let heights = Dictionary(ids.map { ($0, (frames[$0]?.height ?? 0) + titleRoom($0, after) - titleRoom($0, groups)) },
                                 uniquingKeysWith: { a, _ in a })
        let save: () -> Void = {
            // Everything is where the glide left it, unless a name wrapped onto another line in the narrower card.
            let steady = ids.allSatisfy { abs((frames[$0]?.height ?? 0) - (heights[$0] ?? 0)) < 1 }
            withAnimation(steady ? nil : settle) {
                if steady { landed += 1 }
                lifted = nil
                translation = 0
                landing = nil
            }
            change(nil, steady ? nil : settle) { draft in
                draft.rows = final.compactMap { id in draft.rows.first { $0.id == id } }
                draft.supersets = after
            }
            makeRoom()
        }
        withAnimation(ReorderDrop.glide) {
            drop = save
            joinTarget = nil
            destination = place
            landing = (after, heights)
            translation = ReorderDrop.pull(from: from, to: place, heights: ids.map { heights[$0] ?? 0 }, spacing: 10)
        } completion: {
            saveDrop()
        }
    }

    private func saveDrop() {
        guard let save = drop else { return }
        drop = nil
        save()
    }

    private func titleRoom(_ id: UUID, _ groups: [[UUID]]) -> CGFloat {
        groups.contains { $0.first == id } ? Self.titleRoom : 0
    }

    /// The supersets once `id` has joined `onto`'s, left its own, or only moved: each in the plan's order.
    private func supersets(_ groups: [[UUID]], moving id: UUID, onto: UUID?, leaving: Bool, order: [UUID]) -> [[UUID]] {
        var out = groups
        if onto != nil || leaving { out = out.map { $0.filter { $0 != id } }.filter { $0.count > 1 } }
        if let onto {
            if let i = out.firstIndex(where: { $0.contains(onto) }) { out[i].append(id) } else { out.append([onto, id]) }
        }
        return out.map { group in order.filter(group.contains) }
    }

    /// Where `id` goes when it joins `target`: right after the last exercise of that superset.
    private func joinPlace(_ id: UUID, onto target: UUID, _ ids: [UUID], _ groups: [[UUID]]) -> Int {
        let rest = ids.filter { $0 != id }
        let group = groups.first { $0.contains(target) } ?? [target]
        return (group.compactMap { rest.firstIndex(of: $0) }.max() ?? rest.count - 1) + 1
    }

    // MARK: Which workout

    /// The user's own list of workouts, with Push, Pull, Legs unless taken off it, and rest.
    private var dayTypes: [String] {
        var names: [String] = []
        let usual = ["Push", "Pull", "Legs"].filter { !model.isDayRemoved($0) }
        for name in model.workoutNames + usual + [restDayName] where !names.contains(where: { key(ofDay: $0) == key(ofDay: name) }) {
            names.append(name)
        }
        return names
    }

    private func dayPicker(_ close: CloseCard.Action) -> some View {
        VStack(alignment: .leading, spacing: Theme.group) {
            CardBar(title: "Workout", close: { close() })
            HStack {
                TextField("Custom workout name", text: $customDay)
                    .namesTyping()
                    .onSubmit { nameDay(close) }
                    .tapsAnywhere(height: 48)
                    .padding(.horizontal, 14)
                    .background(Theme.tile, in: Theme.squircleSmall)
                let empty = model.typedDay(customDay).isEmpty
                Button("Done") { nameDay(close) }.buttonStyle(.glassCapsule).felt()
                    .disabled(empty)
                    .opacity(empty ? 0.4 : 1)
                    .animation(Theme.quick, value: empty)
            }
            ScrollView {
                VStack(spacing: 0) {
                    // Typing narrows the list to the names that hold it, so an existing one is a tap away.
                    let typed = customDay.lowercased().filter { !$0.isWhitespace }
                    ForEach(dayTypes.filter {
                        typed.isEmpty || $0.lowercased().filter { !$0.isWhitespace }.contains(typed)
                    }, id: \.self) { name in
                        Button {
                            close { pickDay(name) }
                        } label: {
                            HStack {
                                Text(name).font(.headline)
                                Spacer()
                                if normalizeDay(draft.dayName).key == normalizeDay(name).key {
                                    Image(systemName: "checkmark").font(.body.weight(.semibold))
                                }
                            }
                            .frame(minHeight: 48).contentShape(Rectangle())
                        }
                        .buttonStyle(.row(in: Theme.squircleSmall, out: 12))
                    }
                }
                // Room for a pressed row's gray, which the scroll view cut off.
                .padding(.horizontal, 12)
            }
            .padding(.horizontal, -12)
            .frame(maxHeight: 320)
            // Takes the day's own plan back out.
            if (saved != nil || !steps.isEmpty) && !draft.follows {
                Button("Reset this day", systemImage: "arrow.counterclockwise") {
                    close { followSchedule() }
                }
                .buttonStyle(.glassCapsule).felt()
                .frame(maxWidth: .infinity, alignment: .trailing)
                .accessibilityHint("Puts back the workout your schedule has for this day")
            }
        }
        .padding(20)
        .padding(.top, 4)
        .cardSurface()
    }

    private func key(ofDay name: String) -> String { normalizeDay(name).key ?? name.lowercased() }

    /// A name typed by hand: one of the usual workouts brings its exercises, a new one keeps those that are here.
    private func nameDay(_ close: CloseCard.Action) {
        let name = model.typedDay(customDay)
        guard !name.isEmpty else { return }
        close {
            let known = dayTypes.contains { key(ofDay: $0) == key(ofDay: name) } || others[key(ofDay: name)] != nil
                || model.isDayName(name)
            if known || resting || draft.rows.isEmpty { pickDay(name) } else { change(nil, glide) { $0.dayName = name } }
        }
    }

    /// What a swipe on the name goes through: Today's names in Today's order, then rest. A name of this day's own (typed,
    /// or since taken off the list) stands before rest, so a swipe away from it can come back.
    private var swipeNames: [String] {
        var names = model.workoutNames
        for name in ([base.dayName, draft.dayName] + others.values.map(\.dayName)).sorted()
        where !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isRestDay(name)
            && !names.contains(where: { key(ofDay: $0) == key(ofDay: name) }) {
            names.append(name)
        }
        return names + [restDayName]
    }

    private func pickDay(_ name: String, _ tag: String? = nil) {
        let old = draft.dayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard key(ofDay: old) != key(ofDay: name) else { return }
        others[key(ofDay: old)] = draft
        let picked = draft.effort, now = effort
        // One already tried here comes back with its own changes, at the effort picked since.
        if var other = others[key(ofDay: name)] {
            if !isRestDay(name), !isActivityDay(name) {
                let was = other.effort ?? model.usualEffort(on: date)
                if was != now { other.rows = eased(other.rows, of: other.dayName, from: was, to: now) }
            }
            other.effort = picked
            return show(other, tag)
        }
        var other = fresh(isRestDay(name) ? PlannedWorkout(date: date, dayName: restDayName, exercises: [])
                                          : model.suggestedPlan(name, on: date, effort: now))
        other.effort = picked
        show(other, tag)
    }

    /// The day becomes Rest, in one step of Undo. The button is at the page's end: the page would drop by all that goes in
    /// one frame, so it keeps its length until it has glided to its top.
    private func clearDay() {
        memo.rooming?.cancel()
        if let page = memo.page, page.contentOffset.y > 1 {
            memo.clearing = true
            room = max(room, page.contentOffset.y + page.containerSize.height)
        }
        pickDay(restDayName)
        guard memo.clearing else { return }
        withAnimation(glide) { memo.proxy?.scrollTo(Self.top, anchor: .top) }
        memo.rooming = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(500))
            memo.clearing = false
            makeRoom()
        }
    }

    private func followSchedule() {
        var next = fresh(model.scheduledPlan(on: date) ?? PlannedWorkout(date: date, dayName: "", exercises: []))
        next.follows = true
        others = [:]
        show(next)
    }

    private func fresh(_ plan: PlannedWorkout) -> PlanDraft { PlanDraft(plan, model.supersets(in: plan)) }

    /// Another workout takes the page over. Units and rep ranges belong to the exercises, whatever the workout.
    private func show(_ other: PlanDraft, _ tag: String? = nil) {
        change(tag, glide) { draft in
            let ranges = draft.ranges, units = draft.units, timed = draft.timed
            draft = other
            draft.ranges.merge(ranges) { _, new in new }
            draft.units.merge(units) { _, new in new }
            draft.timed.merge(timed) { _, new in new }
        }
        withAnimation(glide) {
            pick = nil
            choosingEffort = false
        }
    }

    // MARK: Keeping it

    private func names(_ draft: PlanDraft) -> [[String]] {
        draft.supersets.map { $0.compactMap { id in draft.rows.first { $0.id == id }?.name } }
    }

    /// The plan as it is on screen. An exercise with no sets is left out, but not a walk or a ride of a repeated workout,
    /// which never has any.
    private var planned: PlannedWorkout {
        let name = draft.dayName.trimmingCharacters(in: .whitespacesAndNewlines)
        var plan = PlannedWorkout(date: date, dayName: resting ? restDayName : name.isEmpty ? "Workout" : name,
                                  exercises: resting ? [] : draft.rows.filter { !$0.sets.isEmpty || cardioSpec($0.name) != nil }.map(\.planned), chosen: true)
        // Pairs that are only the ones from last time stay last time's: a plan of its own is saved for a change to them.
        let usual = model.supersets(in: plan).map { $0.map { plan.exercises[$0].name } }
        let own = names(draft)
        if start.plan.supersets != nil || Set(usual) != Set(own) { plan.supersets = own }
        // Still there for once, while it is the same workout.
        if let carried = start.plan.carried ?? start.saved?.carried, key(ofDay: name) == key(ofDay: start.plan.dayName) {
            let kept = carried.filter { plan.exercise($0.name, model.settings.aliases) != nil }
            plan.carried = kept.isEmpty ? nil : kept
        }
        if hasEffort { plan.effort = draft.effort }
        // A coach's workout stays on its date, and what wasn't changed stays as the coach gave it.
        plan.assigned = plan.stillAssigned(from: start.plan.assigned == nil ? start.saved : start.plan, model.settings.aliases)
        if hasNote { plan.note = draft.note }
        return plan
    }

    /// Whether the day's plan differs from what the editor opened with. A change that was undone is none.
    private var planEdited: Bool {
        if draft.follows { return saved != nil }
        return key(ofDay: draft.dayName) != key(ofDay: base.dayName) || draft.rows.map(\.planned) != base.rows.map(\.planned)
            || names(draft) != names(base) || draft.effort != base.effort || draft.note != base.note
    }

    private func unitBefore(_ key: String) -> String { memo.units[key] ?? model.unit(key) }
    private func rangeBefore(_ key: String) -> ClosedRange<Int> { memo.ranges[key] ?? model.repRange(key) }

    private func timedBefore(_ key: String) -> Bool { memo.timed[key] ?? model.usesTime(key) }

    private var hasEdits: Bool {
        planEdited || draft.units.contains { $0.value != unitBefore($0.key) }
            || draft.ranges.contains { $0.value != rangeBefore($0.key) }
            || draft.timed.contains { $0.value != timedBefore($0.key) }
    }

    private func keepSoon() {
        memo.keeping?.cancel()
        memo.keeping = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            keep()
            note()
        }
    }

    /// Keeps the page as it stands, for the next time the app opens if iOS closes it.
    private func note() {
        guard !model.isSample, (tab == .today ? route.todayPlan : route.historyPlan)?.key == key else { return }
        if let noted = memo.noted, noted.draft == draft, noted.pick == pick, PlanDesk.now?.key == key { return }
        memo.noted = (draft, pick)
        let plan = planned
        let row = draft.rows.first { $0.id == pick?.row }
        PlanDesk.keep(OpenPlan(used: model.todayDate, plan: plan,
                               exercise: row.flatMap { row in plan.exercises.firstIndex { $0.name == row.name } },
                               set: row?.sets.firstIndex { $0.id == pick?.set }), by: key)
    }

    /// Another app or another tab comes to the front: everything changed here is saved, as Done would, and the page stays
    /// open.
    private func stepAside() {
        saveDrop()
        if draft != memo.given ?? base {
            commitment()()
            memo.committed = true
        }
        if draft != memo.given {
            memo.given = draft
            memo.left = PlanTarget(date: date).plan(model)
        }
        note()
    }

    /// Back on screen. True when the day's plan was changed somewhere else meanwhile: it opens anew.
    @discardableResult private func comeBack() -> Bool {
        guard let left = memo.left, draft == memo.given, typing == nil, noting == nil, !picking, !choosingDay, rangeFor == nil else { return false }
        let now = PlanTarget(date: date).plan(model)
        guard now.dayName != left.dayName || now.exercises != left.exercises || now.supersets != left.supersets
            || now.effort != left.effort || now.note != left.note else { return false }
        anew()
        return true
    }

    /// Writes the plan to disk as it is now, with nothing changed behind the card. False when it can't be.
    @discardableResult private func keep() -> Bool {
        guard planEdited || memo.kept else { return true }
        let plan = planEdited && !draft.follows ? planned : nil, gone = planEdited && draft.follows
        do {
            try model.plans.keep { plans in
                if let plan { plans[date] = plan } else if gone { plans[date] = nil } else { plans[date] = saved }
            }
            memo.kept = true
            if saveFailed { withAnimation(glide) { saveFailed = false } }
            return true
        } catch {
            if !saveFailed { withAnimation(glide) { saveFailed = true } }
            AccessibilityNotification.Announcement("Couldn’t save the plan. Your changes are still here.").post()
            return false
        }
    }

    /// Saves everything for the rest of the app, worked out now and run when it can be seen.
    private func commitment() -> () -> Void {
        memo.keeping?.cancel()
        let plan = planEdited ? planned : nil, gone = planEdited && draft.follows
        let back = !planEdited && memo.committed
        for key in draft.units.keys where memo.units[key] == nil { memo.units[key] = model.unit(key) }
        for key in draft.ranges.keys where memo.ranges[key] == nil { memo.ranges[key] = model.repRange(key) }
        for key in draft.timed.keys where memo.timed[key] == nil { memo.timed[key] = model.usesTime(key) }
        let units = memo.units.merging(draft.units) { _, new in new }.filter { model.unit($0.key) != $0.value }
        let ranges = memo.ranges.merging(draft.ranges) { _, new in new }.filter { model.repRange($0.key) != $0.value }
        let timed = memo.timed.merging(draft.timed) { _, new in new }.filter { model.usesTime($0.key) != $0.value }
        let app = model, before = saved, day = date
        return {
            do {
                if gone { try app.removePlan(on: day) } else if let plan { try app.savePlan(plan) }
                else if back { try app.putBackPlan(before, on: day) }
            } catch { StorageProblem.saveFailed("plans", error) }
            if !units.isEmpty { app.saveUnits(units) }
            for (key, on) in timed { app.setUsesTime(key, on) }
            for (key, range) in ranges { app.setRepRange(key, range, keeping: plan == nil ? nil : day) }
        }
    }

    /// What closing the card changes on the page behind it.
    private func leaving() -> (() -> Void)? {
        saveDrop()
        // Saved as another tab or another app came to the front, and not changed since.
        if draft == memo.given {
            memo.keeping?.cancel()
            return nil
        }
        guard hasEdits || memo.committed else {
            memo.keeping?.cancel()
            // Changes that were kept and then undone.
            if memo.kept { keep() }
            return nil
        }
        return commitment()
    }

    /// Closes the editor for a trip: what was changed here is saved first, and waits or stands aside with the rest.
    private func leave(for trip: @escaping () -> Void) {
        saveDrop()
        guard !hasEdits || keep() else { return }
        let change = leaving()
        dismiss {
            change?()
            trip()
        }
    }

    private func finish() {
        saveDrop()
        guard !hasEdits || keep() else { return }
        if let change = leaving() { dismiss(then: change) } else { dismiss() }
    }
}

// MARK: - Notes

/// A plan's note, on the workout or on an exercise, wherever a plan is shown.
struct PlanNoteLine: View {
    let text: String

    var body: some View {
        Text("\(Text(Image(systemName: "note.text")).fontWeight(.semibold).foregroundStyle(Theme.finished))  \(text)")
            .font(.subheadline)
            .foregroundStyle(Theme.text)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel("Note: \(text)")
    }
}

/// Writes one of the plan's notes. What is typed is in the plan at once; X puts back what was there.
private struct PlanNoteCard: View {
    /// The workout or the exercise.
    let title: String
    let put: (String?) -> Void
    /// As it opened: the plan's own changes with every letter.
    @State private var initial: String
    @State private var text: String
    @CloseCard private var dismiss
    @FocusState private var focused: Bool

    init(title: String, initial: String?, put: @escaping (String?) -> Void) {
        self.title = title
        self.put = put
        _initial = State(initialValue: initial ?? "")
        _text = State(initialValue: initial ?? "")
    }

    var body: some View {
        SheetCard(title: "Note", onCancel: cancel, onConfirm: { dismiss() }) {
            Text(title)
                .font(.title3.bold())
                .fontDesign(.rounded)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            TextField("Note", text: $text, axis: .vertical)
                .font(.body)
                .lineLimit(3...8)
                .focused($focused)
                .noteTyping($text) { dismiss() }
                .padding(16)
                .tapsInto($focused)
                .background(Theme.tile, in: Theme.squircle)
        }
        .onChange(of: text) { _, new in put(new) }
        .opensKeypad($focused)
        .ridesKeyboard()
    }

    private func cancel() {
        put(initial)
        dismiss()
    }
}

// MARK: - Typing a number

/// The number pad for one of the boxes: the logging screen's own weight and reps cards, for a set of the plan.
private struct PlanNumberCard: View {
    enum Change {
        case weight(Weight?)
        case reps(Double)
        case measure(SetMeasure)
        case failure
    }

    let weight: Bool
    /// The set as shown, in `unit`.
    let set: SetInput
    let name: String
    let unit: String
    /// "Set 1", "All sets".
    let which: String
    let allowsBodyweight: Bool
    /// Nil when the exercise is never done with one in each hand.
    let pair: Bool?
    let switchUnit: () -> Void
    let switchPair: () -> Void
    /// Turns the weight into a band; nil for an exercise that is never done with one.
    let useBand: (() -> Void)?
    /// Counts the exercise by time (true) or by reps.
    let useTime: (Bool) -> Void
    /// Puts the number in the plan as it is typed; nil puts back what was there.
    let save: (Change?) -> Void
    @CloseCard private var dismiss
    @EnvironmentObject private var model: AppModel
    @Environment(\.cardShort) private var short
    @Environment(\.cardScreen) private var screen
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Nil until something is typed: the set as it is, in whichever unit it is shown.
    @State private var edited: NumberEntry?
    /// The number the card opened with.
    @State private var opened: String?
    @State private var bar = LoadedBar()

    private var start: String {
        weight ? NumberField.weightText(set.weight) : set.failure ? "" : set.measure?.face.value ?? set.countText
    }
    private var entry: Binding<NumberEntry> {
        Binding(get: { edited ?? NumberEntry(start) }, set: { edited = $0 })
    }

    private var showsMax: Bool { weight && (set.weight == .max || offersMax(name)) }

    private var usable: Bool {
        weight ? NumberField.takes(weight: entry.wrappedValue, bodyweight: allowsBodyweight)
            : NumberField.takes(count: entry.wrappedValue, set.measure)
    }

    /// The weight as typed so far, for the bar loader; what the set had until a key is pressed.
    private var typed: Double? {
        let text = entry.wrappedValue.text
        if let w = NumberField.typedWeight(text) { return w?.value }
        return text.isEmpty ? nil : set.weight?.value
    }

    private var loading: BarLoading? {
        guard weight, loadsPlates(name), !set.pair else { return nil }
        return BarLoading(bar: bar, model: model, name: name, weightUnit: unit, weight: { typed },
                          change: { entry.wrappedValue.put(jsNumber($0)) })
    }

    /// The largest drawing of the plates that leaves the card and its pad on the screen.
    private var platesFit: BarLoader.Fit {
        if short { return .row }
        // A long exercise name takes a second line.
        return .most(beside: 181 + 52 + (useBand != nil ? 56 : 0), screen: screen, large: typeSize > .xLarge)
    }

    var body: some View {
        let loading = loading
        SheetCard(title: weight ? "Weight" : set.measure?.noun.capitalized ?? "Reps", padUp: true, onCancel: cancel, onConfirm: confirm) {
            Text("\(properName(name)), \(which)")
                .font(.subheadline.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                NumberField(label: weight ? "Weight" : set.measure?.noun.capitalized ?? "Reps", entry: entry.wrappedValue, active: !bar.typing, size: 56)
                if weight {
                    WeightSwitches(unit: unit, pair: pair, switchUnit: {
                        // The weight as it was turns into the other unit; a number typed here stays as typed.
                        if entry.wrappedValue.text == opened { edited = nil }
                        switchUnit()
                    }, switchPair: switchPair)
                } else {
                    if let measure = set.measure {
                        let unit = measure.unit(typed: entry.wrappedValue.text)
                        Text(unit)
                            .font(.title3.weight(.semibold))
                            .rolls(unit)
                            .fixedSize()
                            .transition(Theme.grow(.trailing))
                    }
                    // A carry's distance stays one.
                    if set.measure == nil || set.seconds != nil {
                        CountSwitch(timed: set.measure != nil) {
                            withAnimation(Theme.snappy) {
                                // A number typed for the one is not one for the other.
                                edited = nil
                                useTime(set.measure == nil)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .background(Theme.tile, in: Theme.squircleSmall)
            .contentShape(Theme.squircleSmall)
            .onTapGesture {
                bar.typeWeight()
                entry.wrappedValue.select()
            }
            if let loading { BarLoader(loading: loading, fit: platesFit) }
            if weight, let useBand {
                BandButton(title: "Use band", selected: false, hint: "Logs this exercise with a band") {
                    save(nil)
                    dismiss { useBand() }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !weight, set.measure == nil {
                FailureButton(selected: set.failure) { save(set.failure ? .reps(1) : .failure); dismiss() }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .transition(Theme.unfold)
            }
        } pad: {
            NumberPad(entry: entry, mark: weight ? .point : set.measure?.mark,
                      max: showsMax ? NumberPad.MaxKey(selected: set.weight == .max) { save(.weight(.max)); dismiss() } : nil,
                      plates: loading, confirm: .init(title: "Done", ok: usable, action: confirm))
        }
        .onAppear { if opened == nil { opened = start } }
        .onChange(of: edited) { put() }
        // Typed in the one unit, it is meant in the other now.
        .onChange(of: unit) { if edited == nil { opened = start } else { put() } }
    }

    /// What is typed so far goes in the plan. An empty field, or nothing usable in it, is what was there.
    private func put() {
        guard let edited else { return }
        let text = edited.text
        // Tapped, with nothing typed in it yet: the sets may differ, and only the first one's number shows.
        if edited.fresh, text == edited.start {
            save(nil)
        } else if weight {
            // 0 means bodyweight, only for an exercise that can be done that way.
            let new = NumberField.typedWeight(text)
            if let new, new != nil || allowsBodyweight { save(.weight(new)) } else { save(nil) }
        } else if let measure = set.measure {
            save(measure.typed(text).map(Change.measure))
        } else {
            save(NumberField.typedReps(text).map(Change.reps))
        }
    }

    private func confirm() {
        put()
        dismiss()
    }

    private func cancel() {
        save(nil)
        dismiss()
    }
}
