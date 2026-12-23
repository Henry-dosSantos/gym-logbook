import Accessibility
import Combine
import DossierCore
import SwiftUI

struct PlanTarget: Identifiable {
    let date: DayDate
    var dayName: String? = nil
    /// Home can preview a specific selection, including apartment substitutions.
    var preview: PlannedWorkout? = nil
    /// The exercise that was tapped: the editor opens with it expanded and scrolled into view.
    var focus: String? = nil
    var id: DayDate { date }
}

private struct PlanEditorPresentation: ViewModifier {
    @Binding var target: PlanTarget?
    @EnvironmentObject private var model: AppModel

    func body(content: Content) -> some View {
        // A very large card: the page shows dimmed above it. A drag down on its top edge (or a tap above it) closes
        // it; with unsaved edits the editor asks Discard changes? first (`cardCloseGuard`).
        content.cardCover(item: $target, tall: true, topGap: 14) { target in
            DayEditor(target: editorTarget(target)).environmentObject(model)
        }
    }

    private func editorTarget(_ target: PlanTarget) -> DayEditorTarget {
        let start = start(target), focus = target.focus.map(model.key)
        return DayEditorTarget(mode: .plan, date: target.date, start: start,
                               focus: focus.flatMap { key in start.exercises.firstIndex { model.key($0.name) == key } })
    }

    private func start(_ target: PlanTarget) -> PlannedWorkout {
        if let preview = target.preview, preview.date == target.date { return preview }
        if let name = target.dayName, !name.isEmpty {
            if let saved = model.savedPlan(on: target.date),
               normalizeDay(name).key == normalizeDay(saved.dayName).key {
                return saved
            }
            if isRestDay(name) {
                return PlannedWorkout(date: target.date, dayName: restDayName, exercises: [])
            }
            return model.suggestedPlan(name, on: target.date)
        }
        switch model.dayContents(target.date) {
        case let .workout(plan, _): return plan
        case .rest: return PlannedWorkout(date: target.date, dayName: restDayName, exercises: [])
        default: return PlannedWorkout(date: target.date, dayName: "", exercises: [])
        }
    }
}

extension View {
    func planEditor(_ target: Binding<PlanTarget?>) -> some View {
        modifier(PlanEditorPresentation(target: target))
    }
}

/// What the day editor is for: planning a coming day, filling in a past day that was never logged, or adding
/// exercises to a past workout.
struct DayEditorTarget: Identifiable {
    enum Mode: Equatable {
        case plan
        case past
        case addTo(entry: Int)
    }

    let mode: Mode
    let date: DayDate
    /// What the editor opens with (a saved plan, a suggestion, or nothing).
    let start: PlannedWorkout
    /// The exercise to open expanded, by its place in `start`.
    var focus: Int? = nil
    var id: String { "\(date.logText)-\(mode)" }
}

/// Build a day from the predicted sets and edit its exercises before saving.
struct DayEditor: View {
    let target: DayEditorTarget
    @EnvironmentObject private var model: AppModel
    @CloseCard private var dismiss
    @State private var dayName = ""
    @State private var exercises: [DraftExercise] = []
    @State private var picking = false
    @State private var widePlan = false
    @State private var editingSet: EditorSet?
    @State private var rangeEdit: RangeEdit?
    @State private var exerciseMenu: ExerciseMenu?
    @State private var menuSources = MenuSources()
    @State private var removing = false
    @State private var removeFailed = false
    @State private var saveFailed = false
    @State private var drafts: [String: PlanDraft] = [:]
    @State private var previousDay: String?

    private struct PlanDraft {
        let expanded: UUID?
        let rows: [DraftExercise]
        let removed: (row: DraftExercise, index: Int)?
        let ranges: [String: ClosedRange<Int>]
    }

    @State private var expanded: UUID?
    @State private var choosingDay = false
    @State private var bouts: [CardioEntry] = []
    /// A past day's exercises as they were filled in for it, before any change.
    @State private var filled: [PlannedExercise] = []
    /// A cardio exercise picked from the list: its numbers replace the list on the same card.
    @State private var cardioPick: String?
    @State private var customDay = ""
    @State private var discarding = false
    @FocusState private var focused: PlanField?
    @State private var units: [String: String] = [:]

    private func unit(_ name: String) -> String { units[model.key(name)] ?? model.unit(name) }
    private func scale(_ name: String) -> WeightScale { WeightScale(from: model.prefs.logUnit, to: unit(name)) }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var removed: (row: DraftExercise, index: Int)?
    /// Reordering from the handle: the row held, where it would land, and how far the finger has moved.
    @State private var lifted: UUID?
    @State private var dropIndex = 0
    @State private var dragStart: CGFloat = 0
    @State private var dragTranslation: CGFloat = 0
    /// Saves the new order, once the row let go has glided to its place (`ReorderDrop`).
    @State private var drop: (() -> Void)?
    /// Counts saved drops: each one is drawn with no animation.
    @State private var landed = 0
    @State private var rowFrames: [UUID: CGRect] = [:]
    /// A short phone (iPhone SE): over the keypad, the big Done stood on the set being typed.
    @State private var lowPage = false
    /// How high the keypad stands while one of this page's own numbers is typed: the room for it at the end of the list.
    /// The page moves for it by itself: with room made for it by the system, or by insets of our own, the system took the
    /// list to the number in one frame, also when the keypad would not have covered it.
    @State private var padRoom: CGFloat = 0
    @State private var spots = PlanSpots()
    @State private var facts = LogFacts()
    /// The height of the bar with the big button.
    @State private var barHeight: CGFloat = 0
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.verticalSizeClass) private var vSize
    /// The plan row whose Remove is showing (one at a time).
    @State private var swipeOpen: UUID?
    /// The row held to show its trash button, and the row whose trash was tapped (asked about first).
    @State private var trashShown: UUID?
    @State private var trashAsk: DraftExercise?
    @State private var repRanges: [String: ClosedRange<Int>] = [:]

    private struct DraftExercise: Identifiable {
        let id = UUID()
        let name: String
        var sets: [SetInput] {
            didSet {
                guard sets.count != oldValue.count else { return }
                if sets.count > oldValue.count {
                    setIDs += (oldValue.count..<sets.count).map { _ in UUID() }
                } else {
                    let gone = zip(oldValue, sets).prefix { $0 == $1 }.count
                    setIDs.removeSubrange(gone..<(gone + oldValue.count - sets.count))
                }
            }
        }
        /// One for each set, kept with it: a removed set's own row leaves, and the ones after it slide up.
        private(set) var setIDs: [UUID]

        init(_ exercise: PlannedExercise) {
            name = exercise.name
            sets = exercise.sets
            setIDs = exercise.sets.map { _ in UUID() }
        }
    }

    /// The exercise's options card (`menu` set) or its rep range card. Different ids, so going from the options to
    /// the rep range swaps the card in place.
    private struct RangeEdit: Identifiable {
        let name: String
        var id: String { "range-" + name }
    }

    /// The exercise whose options are open.
    private struct ExerciseMenu: Identifiable {
        let id: UUID
        let name: String
    }

    private struct EditorSet: Identifiable {
        let exerciseID: UUID
        let name: String
        let index: Int
        let set: SetInput
        var id: String { "\(exerciseID)-\(index)" }
    }

    /// Everything is there in the first frame. Filled in as the card appeared, the exercises came in, the first one
    /// opened and Save faded up while the card was still on its way: the page was laid out again in every frame of the
    /// slide.
    init(target: DayEditorTarget) {
        self.target = target
        let rows = target.start.exercises.map(DraftExercise.init)
        _dayName = State(initialValue: target.start.dayName)
        _exercises = State(initialValue: rows)
        _filled = State(initialValue: target.start.exercises)
        guard target.mode == .plan, !rows.isEmpty else { return }
        _expanded = State(initialValue: rows[target.focus ?? 0].id)
    }

    private var planning: Bool { target.mode == .plan }
    private var resting: Bool { !addsToWorkout && isRestDay(dayName) }
    private var canSave: Bool {
        if resting { return planning || (exercises.isEmpty && bouts.isEmpty) }
        return (planning && isActivityDay(dayName)) || !bouts.isEmpty || exercises.contains { !$0.sets.isEmpty }
    }
    private var hasPlan: Bool { planning && model.plans.plan(on: target.date) != nil }

    private var title: String {
        let date = target.date.date().formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        switch target.mode {
        case .plan: return hasPlan ? "Edit plan" : "Plan workout"
        case .past: return "Log \(date)"
        case .addTo: return "Add to \(date)"
        }
    }

    private var saveLabel: String {
        switch target.mode {
        case .plan: return hasPlan ? "Save changes" : resting ? "Done" : "Save plan"
        case .past: return resting ? "Save rest day" : "Save workout"
        case .addTo: return "Add to workout"
        }
    }

    var body: some View {
        editor.cardCloseGuard {
            guard losesWork else { return true }
            Keypad.away { discarding = true }
            return false
        }
        .movesForKeypad(movesForPad)
    }

    /// Only the plan has numbers typed on the page. Floating on an open Duo, the card itself stays above the keypad.
    private var movesForPad: Bool { planning && !(hSize == .regular && vSize == .regular) }

    /// The keypad coming up is this page's own, and not one of a card over it.
    private var ownsPad: Bool {
        movesForPad && !picking && !choosingDay && editingSet == nil && rangeEdit == nil
    }

    private var editor: some View {
        NavigationStack {
            Group {
                if planning {
                    planList
                } else {
                    workoutForm
                }
            }
            .readableColumn()
            .onGeometryChange(for: Bool.self) { page in
                page.size.height + page.safeAreaInsets.top + page.safeAreaInsets.bottom < 700
            } action: { lowPage = $0 }
            // Where the page moves for the keypad itself, Done or the set's checkmark puts it away: pulled down by the
            // finger it left Done standing over nothing, and the list jumped.
            .scrollDismissesKeyboard(movesForPad ? .never : .interactively)
            // The keypad covers it.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                saveActions.readableColumn()
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { barHeight = $0 }
            }
            .overlay {
                // A short phone has no room for a button over the keypad: the checkmark beside the set does the same.
                if movesForPad && !lowPage {
                    KeypadDone(on: ownsPad, atRest: saveButton, done: finishTyping)
                        .ignoresSafeArea(edges: .bottom)
                        .allowsHitTesting(typing)
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { spots.strip = $0 }
            .ignoresSafeArea(movesForPad ? .keyboard : [], edges: .bottom)
            .onReceive(Keypad.changes) { height in
                let room = ownsPad ? height : 0
                guard room != padRoom else { return }
                // On the next turn: the list is laid out again for it, and Done must be on its way by then.
                DispatchQueue.main.async {
                    if room > 0 { padRoom = room; return }
                    // Taken back slowly: at the end of the list, the page comes down with the keypad.
                    withAnimation(reduceMotion ? nil : Keypad.motion) { padRoom = 0 }
                }
            }
            .animation(Theme.spring, value: canSave)
            .background(Theme.background)
            .pageTitle(title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") {
                        guard losesWork else { return dismiss() }
                        Keypad.away { discarding = true }
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    if let field = focused, let row = exercises.first(where: { $0.id == field.row }),
                       row.sets.indices.contains(field.index) {
                        if field.weight {
                            Button("Max") { changeSet(field) { $0.weight = .max }; focused = nil }
                            if bodyweightPossible(model.doc, model.settings, row.name) {
                                Button("BW") { changeSet(field) { $0.weight = nil }; focused = nil }
                            }
                        }
                        Spacer()
                        if field.weight || field.index + 1 < row.sets.count {
                            Button("Next") {
                                focused = PlanField(row: field.row, index: field.index + (field.weight ? 0 : 1),
                                                    weight: !field.weight)
                            }
                        }
                        // A short phone has no big Done over the keypad, and the checkmark scrolls away with its set.
                        if lowPage { Button("Done", action: finishTyping) }
                    }
                }
                if hasPlan {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Remove plan", systemImage: "trash") {
                            removeFailed = false
                            Keypad.away { removing = true }
                        }
                    }
                }
            }
            .cardCover(isPresented: $discarding) {
                ConfirmCard(title: "Discard changes?", confirmTitle: "Discard changes",
                            confirm: { discarding = false; dismiss() }, cancel: { discarding = false })
            }
            .cardCover(isPresented: $choosingDay, pageStays: true) { dayPicker }

            .cardCover(isPresented: $picking, tall: true, pageStays: true) {
                if planning {
                    VStack(alignment: .leading, spacing: Theme.group) {
                        HStack {
                            Text("Add exercise").font(.title2.bold())
                            Spacer()
                            Button("Close", systemImage: "xmark") { picking = false }
                                .labelStyle(.iconOnly).frame(width: Theme.tap, height: Theme.tap)
                        }
                        ScrollView {
                            ExercisePicker(onPick: add, inline: true,
                                           excludedKeys: Set(exercises.map { model.key($0.name) }))
                        }
                    }
                    .padding(20).background(Theme.background, in: Theme.squircle)
                } else {
                    ZStack {
                        if let cardioPick {
                            CardioForm(name: cardioPick, standalone: true) { entry in
                                withAnimation(Theme.spring) {
                                    bouts.append(entry)
                                    if dayName.isEmpty || resting { dayName = "Cardio" }
                                }
                                picking = false
                            }
                            .transition(Theme.slide(.trailing))
                        } else {
                            ExercisePicker(onPick: add, dismissesOnPick: false)
                                .transition(Theme.slide(.leading))
                        }
                    }
                    .animation(reduceMotion ? nil : Theme.snappy, value: cardioPick)
                    .environmentObject(model)
                }
            }
            .onChange(of: picking) { _, open in if !open { cardioPick = nil } }
            .cardCover(item: $editingSet, pageStays: true) { edit in
                SetEditSheet(index: edit.index, original: model.scale(for: edit.name).set(edit.set),
                             allowsBodyweight: bodyweightPossible(model.doc, model.settings, edit.name), displayUnit: model.unit(edit.name),
                             allowsMax: offersMax(edit.name)) { set in
                    update(edit, model.scale(for: edit.name).edit(set, original: edit.set))
                }
                .environmentObject(model)
            }
            .sensoryFeedback(.selection, trigger: exercises.count)
            .cardCover(item: $rangeEdit, pageStays: true) { edit in
                RepRangeSheet(name: edit.name, range: range(for: edit.name)) { range in
                    if planning {
                        repRanges[model.key(edit.name)] = range
                    } else {
                        model.setRepRange(edit.name, range)
                    }
                }
            }
            .optionsMenu(item: $exerciseMenu, sources: menuSources) { exerciseOptions($0.id, name: $0.name) }
            .cardCover(isPresented: $removing) {
                ConfirmCard(title: removeFailed ? "Couldn’t remove this plan" : "Remove this plan?",
                            confirmTitle: removeFailed ? "Try again" : "Remove plan", confirm: {
                    do {
                        try model.removePlan(on: target.date)
                        removing = false
                        dismiss()
                    } catch {
                        removeFailed = true
                    }
                }, cancel: { removing = false })
            }
        }
    }

    private var workoutForm: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.section) {
                if !addsToWorkout { dayField }
                if resting && (!exercises.isEmpty || !bouts.isEmpty) {
                    Text("Remove the entries below to save a rest day.")
                        .transition(Theme.unfold)
                }
                ForEach(numbered(bouts, by: { "\($0)" })) { item in
                    let index = item.index
                    let bout = item.value
                    HStack {
                        VStack(alignment: .leading) {
                            Text(bout.name).font(.headline)
                            Text(bout.summary).font(.subheadline)
                        }
                        Spacer()
                        Button("Remove \(bout.name)", systemImage: "minus.circle") {
                            withAnimation(Theme.spring) { _ = bouts.remove(at: index) }
                        }
                        .labelStyle(.iconOnly).font(.title3).frame(minWidth: Theme.tap, minHeight: Theme.tap)
                    }
                    .padding(16)
                    .background(Theme.tile, in: Theme.squircle)
                    .transition(Theme.unfold)
                }
                // A class day logs the class (type, time, level) on the same card as cardio.
                if let activity = classActivity(dayName), !resting, bouts.isEmpty {
                    Button("Log \(activity.title) class", systemImage: "figure.pilates") {
                        cardioPick = activity.title
                        picking = true
                    }
                    .buttonStyle(.glassSquircle)
                    .transition(Theme.unfold)
                }
                ForEach(Array(exercises.enumerated()), id: \.element.id) { index, exercise in
                    exerciseCard(index, exercise)
                        .transition(Theme.unfold)
                }
                Button("Add exercise", systemImage: "plus") { picking = true }
                    .buttonStyle(.glassSquircle)
            }
            .padding(.horizontal, Theme.margin)
            .padding(.top, 8)
            .padding(.bottom, Theme.section)
        }
    }

    /// Whether Save would change anything. Compares what is on screen with what the editor opened with, so an
    /// edit that was undone (a unit flipped back, a rep range set back, a day picked and then picked back) is
    /// not a change. Drafts kept for other day names are not saved, so they don't count.
    private var hasEdits: Bool {
        let name = dayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let start = target.start.dayName.trimmingCharacters(in: .whitespacesAndNewlines)
        if name != start && (normalizeDay(name).key ?? name.lowercased()) != (normalizeDay(start).key ?? start.lowercased()) {
            return true
        }
        if rows != target.start.exercises { return true }
        for row in exercises {
            let key = model.key(row.name)
            if let unit = units[key], unit != model.unit(row.name) { return true }
            if let range = repRanges[key], range != model.repRange(row.name) { return true }
        }
        return false
    }

    private var rows: [PlannedExercise] { exercises.map { PlannedExercise(name: $0.name, sets: $0.sets) } }

    /// Whether closing would lose something: a plan's edits, or a past day's own exercises and cardio. A day only
    /// picked, with its usual exercises filled in, is not work.
    private var losesWork: Bool {
        planning ? hasEdits : !bouts.isEmpty || (!exercises.isEmpty && rows != filled)
    }

    @Environment(\.dynamicTypeSize) private var typeSize

    private var planList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // Keep the reorderable rows in one coordinate space.
                VStack(spacing: 10) {
                    planHeader
                        .padding(.horizontal, Theme.margin - 16)
                        .padding(.top, 8)
                        .padding(.bottom, 4)
                    VStack(spacing: 10) {
                        if !resting {
                            let ids = exercises.map(\.id)
                            ForEach(exercises) { exercise in
                                // Swipe left to remove; the row keeps its own buttons and fields.
                                SwipeToDelete(id: exercise.id, open: $swipeOpen, deleteLabel: "Remove exercise",
                                              onTap: nil, onDelete: { remove(exercise.id) }) {
                                    planRow(exercise, ids)
                                }
                                .holdForTrash(id: exercise.id, shown: $trashShown, label: "Delete \(properName(exercise.name))",
                                              allowed: lifted == nil) {
                                    Keypad.away { trashAsk = exercise }
                                }
                                .offset(y: dragOffset(exercise.id, ids))
                                .scaleEffect(lifted == exercise.id && drop == nil ? 1.02 : 1)
                                .shadow(color: .black.opacity(lifted == exercise.id && drop == nil ? 0.25 : 0), radius: 12, y: 4)
                                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("planRows")) } action: {
                                    rowFrames[exercise.id] = $0
                                }
                                .id(exercise.id)
                                .transition(Theme.unfold)
                                // Outermost, or the row goes under the ones it passes.
                                .zIndex(lifted == exercise.id ? 1 : 0)
                            }
                        }
                    }
                    .transaction(value: landed) { $0.animation = nil }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, Theme.section + covered(by: padRoom))
                .coordinateSpace(name: "planRows")
                .animation(reduceMotion ? nil : Theme.snappy, value: exercises.map(\.id))
                // A tap anywhere else puts a held row's trash away.
                .simultaneousGesture(TapGesture().onEnded { if !HoldGate.justHeld { hideTrash() } }, isEnabled: trashShown != nil)
            }
            .onAppear {
                guard let focus = target.focus, focus > 0, let expanded else { return }
                // The tapped exercise is in view before the card starts up: right under the bar if the page has to move
                // for it, and the page stays at its top otherwise. Moved only as far as it took, it left the date half
                // behind the bar's buttons on a small phone.
                DispatchQueue.main.async {
                    let end = rowFrames[expanded]?.maxY ?? .infinity
                    guard end > (spots.page?.containerSize.height ?? 0) else { return }
                    proxy.scrollTo(expanded, anchor: .top)
                }
            }
            .onScrollPhaseChange { _, phase in if phase != .idle { hideTrash() } }
            .onChange(of: lifted) { _, now in if now != nil { hideTrash() } }
            .cardCover(item: $trashAsk) { row in
                ClosesCard { dismiss in
                    ConfirmCard(title: "Delete \(properName(row.name))?",
                                message: row.sets.count == 1 ? "Its set comes off this day."
                                    : row.sets.isEmpty ? nil : "Its \(row.sets.count) sets come off this day.",
                                confirmTitle: "Delete", confirm: { dismiss { remove(row.id) } }, cancel: { dismiss() })
                }
            }
            .onScrollGeometryChange(for: ScrollGeometry.self) { $0 } action: { _, now in spots.page = now }
            .onChange(of: expanded) { _, id in
                guard let id, lifted == nil else { return }
                withAnimation(reduceMotion ? nil : Theme.snappy) { proxy.scrollTo(id) }
            }
            .onChange(of: typed) { _, set in
                guard let set else { return }
                // On the next turn, when the room is there.
                DispatchQueue.main.async { reveal(set, proxy) }
            }
        }
        .onGeometryChange(for: Bool.self) { geo in
            geo.size.width >= 600 && !typeSize.isAccessibilitySize && !resting && !exercises.isEmpty
        } action: { widePlan = $0 }
        .sensoryFeedback(.impact(weight: .medium), trigger: lifted) { _, new in new != nil }
        .sensoryFeedback(.selection, trigger: dropIndex)
    }

    /// How much of the list a keypad this high covers, with the Done on it: the bar under the list already takes some.
    private func covered(by pad: CGFloat) -> CGFloat {
        max(0, pad - spots.strip - (lowPage ? barHeight : max(0, barHeight - Theme.actionHeight - 8)))
    }

    /// Glides the list only as far as it takes to see the set over the keypad, and not at all when it is in view.
    private func reveal(_ set: TypedSet, _ proxy: ScrollViewProxy) {
        guard let page = spots.page, let frame = spots.sets[set] else { return }
        let clear = page.containerSize.height - covered(by: padRoom) - frame.height
        let top = frame.minY - page.contentOffset.y - page.contentInsets.top
        let place = min(max(0, top), clear)
        guard clear > 0, abs(place - top) > 1 else { return }
        withAnimation(reduceMotion ? nil : Keypad.motion) {
            proxy.scrollTo(set, anchor: UnitPoint(x: 0.5, y: place / (page.containerSize.height - frame.height)))
        }
    }

    // MARK: Reorder from the handle

    /// Where the lifted row sits, and how far the others step aside to make room.
    private func dragOffset(_ id: UUID, _ ids: [UUID]) -> CGFloat {
        guard let lifted, let from = ids.firstIndex(of: lifted), let i = ids.firstIndex(of: id),
              let height = rowFrames[lifted]?.height else { return 0 }
        if lifted == id { return dragTranslation }
        if i > from && i <= dropIndex { return -height - 10 }
        if i < from && i >= dropIndex { return height + 10 }
        return 0
    }

    /// From the first row to the last: how far carrying one scrolls the page.
    private var rowSpan: ClosedRange<CGFloat>? {
        let shown = exercises.compactMap { rowFrames[$0.id] }
        guard let top = shown.map(\.minY).min(), let bottom = shown.map(\.maxY).max() else { return nil }
        return top...bottom
    }

    /// The handle owns the touch from the moment it lands: no hold, and the card itself never starts a drag.
    private func beginDrag(_ id: UUID, _ ids: [UUID], at y: CGFloat) {
        guard lifted == nil, let from = ids.firstIndex(of: id) else { return }
        focused = nil
        swipeOpen = nil
        withAnimation(reduceMotion ? nil : Theme.quick) { lifted = id }
        dropIndex = from
        dragStart = y
        dragTranslation = 0
    }

    private func moveDrag(_ id: UUID, _ ids: [UUID], to y: CGFloat) {
        guard lifted == id, drop == nil, let from = ids.firstIndex(of: id), let frame = rowFrames[id] else { return }
        dragTranslation = y - dragStart
        let mids = ids.map { Double(rowFrames[$0]?.midY ?? .infinity) }
        guard mids.allSatisfy(\.isFinite) else { return }
        let next = reorderDestination(mids: mids, from: from, current: dropIndex, center: Double(frame.midY + dragTranslation))
        if next != dropIndex {
            withAnimation(reduceMotion ? nil : Theme.snappy) { dropIndex = next }
        }
    }

    private func endDrag(_ id: UUID, _ ids: [UUID], cancelled: Bool) {
        guard lifted == id, drop == nil, let from = ids.firstIndex(of: id) else { return }
        let place = cancelled ? from : dropIndex
        withAnimation(ReorderDrop.glide) {
            drop = {
                if place != from, let i = exercises.firstIndex(where: { $0.id == id }) {
                    let row = exercises.remove(at: i)
                    exercises.insert(row, at: min(place, exercises.count))
                }
                lifted = nil
                dragTranslation = 0
                landed += 1
            }
            dropIndex = place
            dragTranslation = ReorderDrop.pull(from: from, to: place, heights: ids.map { rowFrames[$0]?.height ?? 0 }, spacing: 10)
        } completion: {
            saveDrop()
        }
    }

    private func saveDrop() {
        guard let save = drop else { return }
        save()
        drop = nil
    }

    private var planHeader: some View {
        // On a wide card the search is beside the name, in the room a phone doesn't have.
        let layout = widePlan ? AnyLayout(HStackLayout(alignment: .bottom, spacing: 24))
                              : AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
        return layout {
            planTitle
            if !resting {
                Button { Keypad.away { picking = true } } label: {
                    HStack {
                        Image(systemName: "magnifyingglass")
                        Text("Search exercises")
                        Spacer()
                        Image(systemName: "plus").fontWeight(.semibold)
                    }
                    .padding(.horizontal, 16)
                    .frame(minHeight: 50)
                    .background(Theme.tile, in: Capsule())
                }
                .buttonStyle(.press)
                .accessibilityLabel("Search exercises")
                .padding(.top, 4)
                .frame(maxWidth: widePlan ? 320 : .infinity)
                .transition(Theme.unfold)
            }
        }
    }

    private var planTitle: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(target.date.date().formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                .font(.subheadline.weight(.semibold))
            HStack {
                Button {
                    customDay = ""
                    Keypad.away { choosingDay = true }
                } label: {
                    HStack(spacing: 8) {
                        Text(resting ? "Rest day" : dayName.isEmpty ? "Workout" : dayName)
                            .font(.largeTitle.bold()).fontDesign(.rounded)
                            .rolls(resting ? "Rest day" : dayName)
                        Image(systemName: "chevron.down").font(.headline)
                    }
                    .frame(minHeight: Theme.tap)
                }
                .buttonStyle(.press)
                .accessibilityHint("Choose workout or name this day")
                Spacer()

            }
            if resting {
                if let previousDay {
                    Text("Your \(previousDay) edits are kept until you save.")
                        .transition(Theme.unfold)
                    Button("Restore \(previousDay)", systemImage: "arrow.uturn.backward") {
                        pickDay(previousDay)
                    }
                    .buttonStyle(.glassCapsule)
                    .transition(Theme.grow(.leading))
                }
            } else {
                if isActivityDay(dayName), exercises.isEmpty {
                    Text(isClassDay(dayName) ? "Log it when class ends: which one, when, how long." : "Choose the activity and duration when you train.").font(.subheadline)
                        .transition(Theme.sweep)
                } else if let basis = basisText {
                    Text(basis).rolls(basis).font(.subheadline).transition(Theme.sweep)
                }
            }
        }
    }

    private var saveActions: some View {
        VStack(spacing: 0) {
            if let removed, !resting {
                HStack {
                    Text("\(properName(removed.row.name)) removed")
                        .font(.subheadline)
                    Spacer()
                    Button("Undo") { undoRemoval() }
                        .font(.subheadline.weight(.semibold))
                        .frame(minHeight: Theme.tap)
                }
                .accessibilityElement(children: .contain)
                .transition(Theme.uncover(.bottom))
            }
            if saveFailed {
                Text("Couldn’t save the plan. Your edits are still here.")
                    .font(.subheadline.weight(.semibold))
                    .padding(.vertical, 8)
                    .transition(Theme.uncover(.bottom))
            }
            // Typing a weight or reps: Done keeps the number and stays here. Save plan comes back after. One button for
            // both; on a phone the keypad covers this one, and Done rides on it (`KeypadDone`).
            let done = typing && !movesForPad
            if done || canSave {
                Button { if done { finishTyping() } else { save() } } label: {
                    Label {
                        Text(done ? "Done" : saveButton).rolls(done ? "Done" : saveButton)
                    } icon: {
                        Image(systemName: "checkmark")
                    }
                }
                .buttonStyle(.primary)
                .padding(.bottom, 8)
                .transition(Theme.rise)
            }
        }
        .padding(.horizontal, Theme.margin)
        .background { Theme.background.ignoresSafeArea(edges: .bottom) }
        // With nothing pinned there is nothing to end at.
        .fadesListAbove(canSave || saveFailed || typing || (removed != nil && !resting))
        // It keeps its place under the keypad: taken out as the keypad came up, the page jumped.
        .offset(y: typing && lowPage ? 240 : 0)
        .allowsHitTesting(!(typing && movesForPad))
        .accessibilityHidden(typing && movesForPad)
        .animation(reduceMotion ? nil : Theme.quick, value: focused == nil)
    }

    private var saveButton: String { saveFailed ? "Try again" : saveLabel }

    /// A plan's weight or reps is being typed.
    private var typing: Bool { planning && focused != nil }

    /// The set being typed, once the keypad's room is known.
    private var typed: TypedSet? { padRoom > 0 ? focused.map { TypedSet(row: $0.row, index: $0.index) } : nil }

    /// Closes the keypad and keeps what was typed (valid input is already in the draft). Stays on the screen.
    private func finishTyping() {
        focused = nil
        Haptics.row()
    }

    private var addsToWorkout: Bool {
        if case .addTo = target.mode { return true }
        return false
    }

    // MARK: Day type

    /// The day type: typed, or one of the usual ones picked from the row under it. Picking one fills
    /// in that day's usual workout, unless the exercises were already changed.
    private var dayField: some View {
        VStack(alignment: .leading, spacing: Theme.group) {
            Text("Day")
                .font(.footnote.weight(.bold))
                .textCase(.uppercase)
            TextField("Push, Legs, Upper A...", text: $dayName)
                .font(.title3.weight(.semibold))
                .fontDesign(.rounded)
                .textInputAutocapitalization(.words)
                .padding(.horizontal, 16)
                .frame(minHeight: 52)
                .background(Theme.tile, in: Theme.squircleSmall)
            let types = dayTypes
            if !types.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    GlassEffectContainer(spacing: 8) {
                        HStack(spacing: 8) {
                            ForEach(types, id: \.self) { name in
                                let on = normalizeDay(dayName).key == normalizeDay(name).key
                                Button { pickDay(name) } label: {
                                    Text(name)
                                        .font(.subheadline.weight(.semibold))
                                        .fontDesign(.rounded)
                                        .padding(.horizontal, 16)
                                        .frame(minHeight: Theme.tap)
                                        .contentShape(Capsule())
                                        .picked(on, in: Capsule())
                                }
                                .buttonStyle(.glassPress)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
                .scrollClipDisabled()
            }
        }
    }

    private var dayPicker: some View {
        let names = ["Push", "Pull", "Legs", "Cardio", restDayName]
        let extra = dayTypes.filter { name in
            !names.contains { normalizeDay($0).key == normalizeDay(name).key }
        }
        return VStack(alignment: .leading, spacing: Theme.group) {
            Text("Workout").font(.title2.bold())
            HStack {
                TextField("Custom workout name", text: $customDay)
                    .textInputAutocapitalization(.words)
                    .padding(.horizontal, 14).frame(minHeight: 48)
                    .background(Theme.tile, in: Theme.squircleSmall)
                    .submitLabel(.done)
                    .onSubmit(commitName)
                Button("Done", action: commitName).buttonStyle(.glassCapsule)
            }
            ScrollView {
                VStack(spacing: 0) {
                    // Typing narrows the list to the names that hold it, so an existing one is a tap away.
                    let typed = customDay.lowercased().filter { !$0.isWhitespace }
                    ForEach((names + extra).filter {
                        typed.isEmpty || $0.lowercased().filter { !$0.isWhitespace }.contains(typed)
                    }, id: \.self) { name in
                        Button {
                            pickDay(name)
                            choosingDay = false
                        } label: {
                            HStack {
                                Text(name).font(.headline)
                                Spacer()
                                if normalizeDay(dayName).key == normalizeDay(name).key {
                                    Image(systemName: "checkmark")
                                }
                            }
                            .frame(minHeight: 48).contentShape(Rectangle())
                        }
                        .buttonStyle(.press)
                    }
                }
            }
            .frame(maxHeight: 320)
            Button("Cancel") { choosingDay = false }.buttonStyle(.glassCapsule)
        }
        .padding(20)
        .padding(.top, 4)
        .cardSurface()
    }

    private func commitName() {
        let rest = isRestDay(customDay)
        applyName()
        if planning && rest { save() }
    }

    private func applyName() {
        let name = customDay.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        if resting || isRestDay(name) || exercises.isEmpty || drafts[normalizeDay(name).key ?? name.lowercased()] != nil {
            pickDay(name)
        } else {
            withAnimation(Theme.spring) { dayName = name }
        }
        choosingDay = false
    }

    private var dayTypes: [String] {
        // The user's own list has only what is on it, the built-in names included.
        let usuals = model.workoutNames + ["Push", "Pull", "Legs"].filter { !model.isDayRemoved($0) }
        var names: [String] = [restDayName] + Array(usuals.filter { isCardioDay($0) }.prefix(1))
        for usual in usuals where !names.contains(where: { normalizeDay($0).key == normalizeDay(usual).key }) {
            names.append(usual)
        }
        return names
    }

    /// "Push day, based on Dec 14": the session the suggested exercises come from; just "Push day" with none.
    private var basisText: String? {
        let name = dayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard planning, !name.isEmpty, !isRestDay(name) else { return nil }
        let basis = facts.basis(name) { model.suggestionLabel(name) }
        return basis.isEmpty ? nil : basis
    }

    private func pickDay(_ name: String) {
        withAnimation(Theme.spring) {
            if planning {
                let old = dayName.trimmingCharacters(in: .whitespacesAndNewlines)
                let oldKey = normalizeDay(old).key ?? old.lowercased()
                let key = normalizeDay(name).key ?? name.lowercased()
                guard oldKey != key else { return }
                if !resting || !exercises.isEmpty {
                    let label = old.isEmpty || resting ? "Workout" : old
                    drafts[normalizeDay(label).key ?? label.lowercased()] = PlanDraft(
                        expanded: expanded, rows: exercises, removed: removed, ranges: repRanges)
                    previousDay = label
                }
                dayName = name
                let draft = drafts[key]
                exercises = draft?.rows ?? (isRestDay(name) ? [] :
                    model.suggestedPlan(name, on: target.date).exercises.map(DraftExercise.init))
                removed = draft?.removed
                repRanges = draft?.ranges ?? [:]
                expanded = draft == nil ? exercises.first?.id : draft?.expanded
                saveFailed = false
            } else {
                let same = normalizeDay(dayName).key == normalizeDay(name).key
                dayName = name
                // The usual exercises follow the day until one is changed.
                if exercises.isEmpty || (!same && rows == filled) {
                    filled = isRestDay(name) || isActivityDay(name) ? []
                        : model.suggestedPlan(name, on: target.date).exercises
                    exercises = filled.map(DraftExercise.init)
                }
            }
        }
    }

    // MARK: Exercises

    private func planRow(_ exercise: DraftExercise, _ ids: [UUID]) -> some View {
        let open = expanded == exercise.id
        let name = properName(exercise.name)
        return VStack(spacing: 0) {
            HStack(spacing: 4) {
                // The handle drags after a very short touch-down (0.15 s): a finger already moving up or down on it
                // scrolls the list instead. The card around it only scrolls and opens.
                Image(systemName: "line.3.horizontal").font(.title3)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .frame(width: Theme.tap, height: Theme.tap).contentShape(Rectangle())
                    .gesture(HoldToDrag(minimumDuration: 0.15, scrollsOver: rowSpan, coordinateSpace: .named("planRows"),
                                        began: { beginDrag(exercise.id, ids, at: $0.y) },
                                        changed: { moveDrag(exercise.id, ids, to: $0.y) },
                                        ended: { endDrag(exercise.id, ids, cancelled: $0) }))
                    .accessibilityElement()
                    .accessibilityLabel("Move \(name)")
                    .accessibilityAction(named: "Move up") {
                        if let i = exercises.firstIndex(where: { $0.id == exercise.id }) { move(i, by: -1) }
                    }
                    .accessibilityAction(named: "Move down") {
                        if let i = exercises.firstIndex(where: { $0.id == exercise.id }) { move(i, by: 1) }
                    }
                Button {
                    // Letting go of a held row: its trash stays.
                    guard !HoldGate.justHeld else { return }
                    withAnimation(reduceMotion ? nil : Theme.snappy) { expanded = open ? nil : exercise.id }
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(name).font(.headline)
                            if !open {
                                Text(planSummary(exercise)).font(.subheadline).monospacedDigit()
                                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                                    .transition(Theme.unfold)
                            }
                        }
                        Spacer(minLength: 0)
                        Image(systemName: open ? "chevron.up" : "chevron.down")
                            .font(.subheadline.weight(.semibold)).accessibilityHidden(true)
                    }
                    .padding(.trailing, 12)
                    .padding(.vertical, 10)
                    .frame(minHeight: open ? 52 : 64)
                    .contentShape(Rectangle())
                }
                .accessibilityValue(open ? "Expanded" : "Collapsed")
            }
            .buttonStyle(.press)
            if open {
                inlineSets(exercise)
                    .padding(.horizontal, 8).padding(.bottom, 10)
                    .transition(Theme.unfold)
            }
        }
        .padding(.horizontal, 4)
        .background(Theme.tile, in: Theme.squircleSmall)
        .unfolds(in: Theme.squircleSmall)
    }

    private func planSummary(_ exercise: DraftExercise) -> String {
        guard !exercise.sets.isEmpty else { return "No sets yet" }
        let scale = scale(exercise.name)
        let missingWeight = exercise.sets.contains { $0.weight == nil } &&
            !facts.bodyweight(exercise.name) { bodyweightPossible(model.doc, model.settings, exercise.name) }
        return exercise.sets.map { set in
            let line = Format.set(scale.set(set), units: unit(exercise.name))
            return missingWeight && set.weight == nil ? "Weight unset · \(line)" : line
        }.joined(separator: "\n")
    }

    private func inlineSets(_ row: DraftExercise) -> some View {
        let reps = range(for: row.name)
        let allowsBW = facts.bodyweight(row.name) { bodyweightPossible(model.doc, model.settings, row.name) }
        let scale = scale(row.name)
        let paired = !row.sets.isEmpty && row.sets.allSatisfy(\.pair)
        return VStack(spacing: 6) {
            HStack(spacing: 6) {
                Text("Set").frame(width: 38)
                Button {
                    focused = nil // Valid edits already updated the stored value. Drop incomplete buffers.
                    withAnimation(Theme.quick) { units[model.key(row.name)] = unit(row.name) == "lb" ? "kg" : "lb" }
                } label: {
                    Label(unit(row.name) + (paired ? " each" : ""), systemImage: "arrow.left.arrow.right")
                        .frame(maxWidth: .infinity, minHeight: Theme.tap)
                }
                .buttonStyle(.borderless)
                .accessibilityHint("Switch pounds and kilograms for this exercise")
                Text("Reps").frame(maxWidth: .infinity)
                Color.clear.frame(width: Theme.tap, height: 1)
            }
            .font(.subheadline.weight(.medium))
            ForEach(Array(row.setIDs.enumerated()), id: \.element) { index, _ in
                let set = row.sets[index]
                let weightField = PlanField(row: row.id, index: index, weight: true)
                let repsField = PlanField(row: row.id, index: index, weight: false)
                let weight = set.weight == nil && !allowsBW ? "–" : Format.weight(scale.weight(set.weight))
                HStack(spacing: 6) {
                    Text("\(index + 1)").contentTransition(.numericText()).frame(width: 38)
                    PlanNumberField(value: weight, field: weightField, focus: $focused, keep: {
                        let opened = set.weight
                        return { changeSet(weightField) { $0.weight = opened } }
                    }) { text in
                        guard let w = NumberField.typedWeight(text), w != nil || allowsBW else { return false }
                        changeSet(weightField) { $0.weight = scale.input(w, original: $0.weight) }
                        return true
                    }
                    PlanNumberField(value: set.countText, field: repsField, focus: $focused, keep: {
                        let opened = set.count
                        return { changeSet(repsField) { $0.count = opened } }
                    }) { text in
                        guard let reps = NumberField.typedReps(text) else { return false }
                        changeSet(repsField) { $0.count = reps }
                        return true
                    }
                    if focused?.row == row.id && focused?.index == index {
                        // Editing this set: a checkmark where the remove button was keeps the number.
                        Button(action: finishTyping) {
                            Image(systemName: "checkmark.circle.fill").font(.title3)
                                .frame(width: Theme.tap, height: Theme.tap).contentShape(Rectangle())
                        }
                        .buttonStyle(.press)
                        .accessibilityLabel("Set \(index + 1) done")
                        .transition(Theme.grow())
                    } else {
                        Button {
                            focused = nil
                            if row.sets.count == 1 {
                                remove(row.id)
                            } else {
                                update(EditorSet(exerciseID: row.id, name: row.name, index: index, set: set), nil)
                            }
                        } label: {
                            Image(systemName: "minus.circle").font(.title3)
                                .frame(width: Theme.tap, height: Theme.tap).contentShape(Rectangle())
                        }
                        .buttonStyle(.press)
                        .accessibilityLabel(row.sets.count == 1 ? "Remove exercise" : "Remove set \(index + 1)")
                        .transition(Theme.grow())
                    }
                }
                .animation(reduceMotion ? nil : Theme.quick, value: focused)
                // A little more than the set, so it doesn't stop right on the keypad.
                .background {
                    let place = TypedSet(row: row.id, index: index)
                    Color.clear
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("planRows")) } action: { spots.sets[place] = $0 }
                        .id(place)
                        .padding(.vertical, -10)
                }
            }
            HStack {
                Button("Add set", systemImage: "plus") { addSet(row.id) }
                Spacer()
                Button("Rep range \(reps.lowerBound)–\(reps.upperBound)") {
                    Keypad.away { rangeEdit = RangeEdit(name: row.name) }
                }
            }
            .font(.subheadline.weight(.semibold))
            .buttonStyle(.glassCapsule)
        }
        // A table of numbers in columns: larger than this "Set" broke into letters and the buttons were cut short.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func changeSet(_ field: PlanField, _ mutate: (inout SetInput) -> Void) {
        guard let i = exercises.firstIndex(where: { $0.id == field.row }),
              exercises[i].sets.indices.contains(field.index) else { return }
        mutate(&exercises[i].sets[field.index])
    }

    /// An exercise's options (what the system menu held): rep range, move up or down, remove.
    private func exerciseOptions(_ row: UUID, name: String) -> OptionsMenu {
        let i = exercises.firstIndex { $0.id == row }
        let range = model.repRange(name)
        var options = [MenuOption(title: "Rep range \(range.lowerBound)\u{2013}\(range.upperBound)",
                                  systemImage: "arrow.up.and.down") {
            rangeEdit = RangeEdit(name: name)
        }]
        if let i, i > 0 {
            options.append(.init(title: "Move up", systemImage: "arrow.up") { move(i, by: -1) })
        }
        if let i, i < exercises.count - 1 {
            options.append(.init(title: "Move down", systemImage: "arrow.down") { move(i, by: 1) })
        }
        options.append(.init(title: "Remove", systemImage: "trash", destructive: true) { remove(row) })
        return OptionsMenu(title: properName(name), options: options)
    }

    private func exerciseCard(_ i: Int, _ ex: DraftExercise) -> some View {
        VStack(alignment: .leading, spacing: Theme.group) {
            HStack(alignment: .firstTextBaseline) {
                Text(properName(ex.name)).font(.headline)
                Spacer(minLength: 8)
                Button {
                    exerciseMenu = ExerciseMenu(id: ex.id, name: ex.name)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.body.weight(.semibold))
                        .frame(width: Theme.tap, height: Theme.tap)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.press)
                .menuSource(ex.id, in: menuSources)
                .accessibilityLabel("Options for \(properName(ex.name))")
            }
            if let hint = model.progressionHint(ex.name) {
                // What the last session reached, and a small nudge (not a target).
                VStack(alignment: .leading, spacing: 2) {
                    Text(hint.lastText).font(.subheadline.weight(.semibold))
                    Text(hint.tryText).font(.footnote).foregroundStyle(Theme.mid)
                }
            }
            exerciseSets(ex)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.tile, in: Theme.squircle)
    }

    @ViewBuilder
    private func exerciseSets(_ exercise: DraftExercise) -> some View {
        if exercise.sets.isEmpty {
            Text("No sets yet.").font(.body)
        } else {
            SetRows(sets: exercise.sets.map(model.scale(for: exercise.name).set), units: model.unit(exercise.name)) { index in
                editingSet = EditorSet(exerciseID: exercise.id, name: exercise.name,
                                       index: index, set: exercise.sets[index])
            }
        }
        Button("Add set", systemImage: "plus") { addSet(exercise.id) }
            .buttonStyle(.glassCapsule)
    }

    private func range(for name: String) -> ClosedRange<Int> {
        repRanges[model.key(name)] ?? model.repRange(name)
    }

    private func add(_ name: String) {
        if cardioSpec(name) != nil {
            guard !planning else { return }
            cardioPick = name
            return
        }
        let k = model.key(name)
        guard !exercises.contains(where: { model.key($0.name) == k }) else { return }
        withAnimation(Theme.spring) {
            if resting { dayName = "Workout" }
            let row = DraftExercise(PlannedExercise(name: name, sets: model.suggestedSets(name)))
            exercises.append(row)
            if !planning { picking = false }
            if planning {
                picking = false
                expanded = row.id
                if let removed, model.key(removed.row.name) == k { self.removed = nil }
            }
        }
    }

    /// Another set like the last one (or the suggested first set when there is none).
    private func addSet(_ id: UUID) {
        guard let i = exercises.firstIndex(where: { $0.id == id }) else { return }
        let next = exercises[i].sets.last ?? model.suggestedSets(exercises[i].name).first
            ?? SetInput(weight: nil, reps: 8)
        withAnimation(Theme.spring) { exercises[i].sets.append(next) }
    }

    private func update(_ edit: EditorSet, _ set: SetInput?) {
        guard let i = exercises.firstIndex(where: { $0.id == edit.exerciseID }),
              exercises[i].sets.indices.contains(edit.index) else { return }
        if let set {
            exercises[i].sets[edit.index] = set
        } else {
            withAnimation(Theme.spring) { _ = exercises[i].sets.remove(at: edit.index) }
        }
    }

    private func hideTrash() {
        guard trashShown != nil else { return }
        withAnimation(reduceMotion ? nil : Theme.snappy) { trashShown = nil }
    }

    private func remove(_ id: UUID) {
        guard let index = exercises.firstIndex(where: { $0.id == id }) else { return }
        focused = nil
        withAnimation(Theme.spring) {
            let exercise = exercises.remove(at: index)
            if planning { removed = (exercise, index) }
            if expanded == id { expanded = nil }
        }
    }

    private func undoRemoval() {
        guard let removed else { return }
        let key = model.key(removed.row.name)
        withAnimation(Theme.spring) {
            if !exercises.contains(where: { model.key($0.name) == key }) {
                exercises.insert(removed.row, at: min(removed.index, exercises.count))
            }
            self.removed = nil
        }
    }

    private func move(_ i: Int, by: Int) {
        let j = i + by
        guard exercises.indices.contains(j) else { return }
        withAnimation(Theme.spring) { exercises.swapAt(i, j) }
    }

    private func save() {
        saveDrop()
        let kept = exercises.filter { !$0.sets.isEmpty }.map { PlannedExercise(name: $0.name, sets: $0.sets) }
        let name = dayName.trimmingCharacters(in: .whitespacesAndNewlines)
        switch target.mode {
        case .plan:
            let plan = PlannedWorkout(date: target.date,
                                      dayName: resting ? restDayName : (name.isEmpty ? "Workout" : name),
                                      exercises: resting ? [] : kept)
            do {
                try model.savePlan(plan)
                model.saveUnits(units.filter { pair in plan.exercises.contains { model.key($0.name) == pair.key } })
            } catch {
                withAnimation(Theme.spring) { saveFailed = true }
                AccessibilityNotification.Announcement("Couldn’t save the plan. Your edits are still here.").post()
                return
            }
            for exercise in plan.exercises {
                if let range = repRanges[model.key(exercise.name)] {
                    model.setRepRange(exercise.name, range)
                }
            }
        case .past:
            if resting {
                do {
                    try model.savePlan(PlannedWorkout(date: target.date, dayName: restDayName, exercises: []))
                } catch { withAnimation(Theme.spring) { saveFailed = true }; return }
            } else {
                model.logPastWorkout(on: target.date, dayName: name, kept, cardio: bouts)
            }
        case let .addTo(entry):
            model.addToWorkout(entry: entry, kept, cardio: bouts)
        }
        dismiss()
    }
}

private struct PlanField: Hashable {
    let row: UUID
    let index: Int
    let weight: Bool
}

/// The system keypad's comings and goings, for a page that moves for it by itself.
private extension Keypad {
    /// Measured on film, up and down.
    static let motion = Animation.smooth(duration: 0.26)

    /// Its height as it starts to come up, 0 as it starts to leave.
    static let changes: AnyPublisher<CGFloat, Never> = {
        let center = NotificationCenter.default
        return center.publisher(for: UIResponder.keyboardWillShowNotification)
            .map { note -> CGFloat in (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect ?? .zero).height }
            .merge(with: center.publisher(for: UIResponder.keyboardWillHideNotification).map { _ -> CGFloat in 0 })
            .eraseToAnyPublisher()
    }()
}

/// Done over the keypad while a number is typed. It is the page's big button to the eye: from the same place it rides up
/// on the keypad, its word changing, and back down onto it.
///
/// UIKit moves it, by the keypad's own curve and on the system's clock. Moved by SwiftUI, it waited while the page was
/// laid out for the typing: the keypad passed over it on the way up, and left it standing over nothing on the way down.
private struct KeypadDone: UIViewRepresentable {
    /// A keypad coming up is this page's own.
    let on: Bool
    /// The big button's word under it.
    let atRest: String
    let done: () -> Void

    func makeUIView(context: Context) -> KeypadRider { KeypadRider() }

    func updateUIView(_ rider: KeypadRider, context: Context) {
        rider.on = on
        rider.face.done = done
        if rider.face.atRest != atRest { rider.face.atRest = atRest }
    }
}

private final class KeypadRider: UIView {
    /// What the button shows and does.
    final class Face: ObservableObject {
        @Published var typing = false
        @Published var atRest = ""
        var done: () -> Void = {}
    }

    private struct Bar: View {
        @ObservedObject var face: Face

        var body: some View {
            Button { face.done() } label: {
                Label {
                    Text(face.typing ? "Done" : face.atRest).rolls(face.typing ? "Done" : face.atRest)
                } icon: {
                    Image(systemName: "checkmark")
                }
            }
            .buttonStyle(.primary)
            .animation(Theme.quick, value: face.typing)
            .padding(.horizontal, Theme.margin)
            .padding(.bottom, 8)
            .readableColumn()
            .fadesListAbove()
        }
    }

    var on = false
    let face = Face()
    /// The button on the page's colour, which goes on down behind the keypad.
    private let bar = UIView()
    private lazy var button = UIHostingConfiguration { Bar(face: self.face) }.margins(.all, 0).makeContentView()
    /// How far the keypad has lifted the bar, once it stands.
    private var lift: CGFloat = 0

    init() {
        super.init(frame: .zero)
        bar.backgroundColor = UIColor(Theme.background)
        bar.alpha = 0
        bar.addSubview(button)
        addSubview(bar)
        for name in [UIResponder.keyboardWillShowNotification, UIResponder.keyboardWillHideNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(keypad(_:)), name: name, object: nil)
        }
    }

    required init?(coder: NSCoder) { return nil }

    /// The bottom of the page's big button and the space under it: just above the home indicator.
    private var foot: CGFloat { bounds.maxY - (window?.safeAreaInsets.bottom ?? 0) }

    override func layoutSubviews() {
        super.layoutSubviews()
        let fit = CGSize(width: bounds.width, height: UIView.layoutFittingCompressedSize.height)
        let height = button.systemLayoutSizeFitting(fit, withHorizontalFittingPriority: .required,
                                                    verticalFittingPriority: .fittingSizeLevel).height
        // By bounds and center: a view that is moved has no frame to set.
        bar.bounds = CGRect(x: 0, y: 0, width: bounds.width, height: height + 600)
        bar.center = CGPoint(x: bounds.midX, y: foot - height + bar.bounds.height / 2)
        button.frame = CGRect(x: 0, y: 0, width: bounds.width, height: height)
    }

    /// Only the button and what is under it take a touch; the list around them keeps its own.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }

    @objc private func keypad(_ note: Notification) {
        guard let window else { return }
        let info = note.userInfo
        let frame = info?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect ?? .zero
        let shows = note.name == UIResponder.keyboardWillShowNotification && frame.height > 0 && on
        let next = shows ? max(0, foot - convert(frame, from: window.screen.coordinateSpace).minY) : 0
        guard next != lift else { return }
        lift = next
        face.typing = shows
        // The keypad's own curve has a number of its own, which only fits in as an option.
        let curve = UIView.AnimationOptions(rawValue: (info?[UIResponder.keyboardAnimationCurveUserInfoKey] as? UInt ?? 7) << 16)
        // The same button in the same place: nothing shows but the word.
        if shows { UIView.performWithoutAnimation { bar.alpha = 1 } }
        UIView.animate(withDuration: info?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double ?? 0.25, delay: 0,
                       options: [curve, .beginFromCurrentState, .allowUserInteraction]) {
            self.bar.transform = CGAffineTransform(translationX: 0, y: -next)
        } completion: { _ in
            if self.lift == 0 { self.bar.alpha = 0 }
        }
        // Now, before the page is laid out for the typing: the keypad doesn't wait for that either.
        CATransaction.flush()
    }
}

/// A set's place in the list, to scroll to.
private struct TypedSet: Hashable {
    let row: UUID
    let index: Int
}

/// Where the list and its sets are, kept outside the view's state: it changes with every frame of a scroll.
private final class PlanSpots {
    var page: ScrollGeometry?
    var sets: [TypedSet: CGRect] = [:]
    /// The home indicator's strip. It changes in every frame of the card's way up: as state it drew the page again each
    /// time.
    var strip: CGFloat = 0
}

/// What the page reads from the whole log, looked up once a card. Asked again each time the page was drawn, it went
/// through every workout ever logged while the card moved.
private final class LogFacts {
    private var bases: [String: String] = [:]
    private var bodyweights: [String: Bool] = [:]

    func basis(_ day: String, _ find: () -> String) -> String {
        if let known = bases[day] { return known }
        let found = find()
        bases[day] = found
        return found
    }

    func bodyweight(_ exercise: String, _ find: () -> Bool) -> Bool {
        if let known = bodyweights[exercise] { return known }
        let found = find()
        bodyweights[exercise] = found
        return found
    }
}

/// Keep a trailing decimal or an empty keypad buffer only while editing. Valid input updates the
/// draft immediately, including when Save or another row is tapped with the keyboard still up.
private struct PlanNumberField: View {
    let value: String
    let field: PlanField
    let focus: FocusState<PlanField?>.Binding
    /// Takes note of the number now, and gives back what puts it back.
    let keep: () -> () -> Void
    let apply: (String) -> Bool
    /// Deleting everything goes back to the number the field was opened with, not to the last digit left.
    @State private var putBack: (() -> Void)?
    @State private var buffer: String?
    @State private var selection: TextSelection?

    var body: some View {
        let active = focus.wrappedValue == field
        let font = Font.body.weight(.semibold)
        TextField("", text: Binding(get: { active ? buffer ?? value : value }, set: { text in
            let number = text.replacingOccurrences(of: ",", with: ".")
            if text.isEmpty { putBack?() }
            if text.isEmpty || apply(text) || (field.weight && ["0", ".", "0."].contains(number)) {
                buffer = text
            }
        }), selection: $selection)
        .focused(focus, equals: field)
        .keyboardType(field.weight ? .decimalPad : .numberPad)
        .submitLabel(.done)
        .onSubmit { focus.wrappedValue = nil }
        .font(font).monospacedDigit()
        .multilineTextAlignment(.center)
        .modifier(RollingDigits(text: active ? buffer ?? value : value, font: font, alignment: .center, placeholder: value))
        .frame(maxWidth: .infinity, minHeight: Theme.tap)
        .background(Color(uiColor: .tertiarySystemBackground), in: RoundedRectangle(cornerRadius: Theme.radiusSmall, style: .continuous))
        .overlay { if active { RoundedRectangle(cornerRadius: Theme.radiusSmall, style: .continuous).stroke(Theme.text, lineWidth: 1.5) } }
        .onChange(of: active) { _, editing in
            buffer = nil
            putBack = editing ? keep() : nil
            selection = editing ? TextSelection(range: value.startIndex..<value.endIndex) : nil
        }
        .accessibilityLabel("Set \(field.index + 1) \(field.weight ? "weight" : "reps")")
    }
}

/// Two steppers: the low and the high end of the rep range an exercise is worked in.
private struct RepRangeSheet: View {
    @CloseCard private var dismiss
    let name: String
    let onSave: (ClosedRange<Int>) -> Void
    @State private var low: Int
    @State private var high: Int
    @State private var saved = false

    init(name: String, range: ClosedRange<Int>, onSave: @escaping (ClosedRange<Int>) -> Void) {
        self.name = name
        self.onSave = onSave
        _low = State(initialValue: range.lowerBound)
        _high = State(initialValue: range.upperBound)
    }

    /// The app's own short card with its big − / + rows (was a system sheet with stock steppers).
    var body: some View {
        SheetCard(title: "Rep range", onCancel: { dismiss() }, onConfirm: {
            guard !saved else { return }
            saved = true
            onSave(low...max(low, high))
            dismiss()
        }) {
            VStack(alignment: .leading, spacing: Theme.group) {
                VStack(alignment: .leading, spacing: 4) {
                    // Under the card's title: beside Done a long name was cut off.
                    Text(properName(name))
                        .font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Reach the top of this range to \(isAssisted(name) ? "lower the suggested help" : "increase the suggested weight").")
                        .font(.subheadline)
                        .foregroundStyle(Theme.mid)
                        .fixedSize(horizontal: false, vertical: true)
                }
                StepperRow(title: "From", value: "\(low) reps", canDecrease: low > 1, canIncrease: low < 30,
                           decrease: { low -= 1 },
                           increase: { low += 1; high = max(low, high) })
                StepperRow(title: "To", value: "\(high) reps", canDecrease: high > 1, canIncrease: high < 40,
                           decrease: { high -= 1; low = min(low, high) },
                           increase: { high += 1 })
            }
            .animation(Theme.snappy, value: low)
            .animation(Theme.snappy, value: high)
        }
    }
}
