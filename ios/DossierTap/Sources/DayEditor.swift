import DossierCore
import SwiftUI

/// What the day editor is for: filling in a past day that was never logged, or adding exercises to a past workout. A
/// coming day has its own page (`PlanEditor`).
struct DayEditorTarget: Identifiable {
    enum Mode: Equatable {
        case past
        case addTo(entry: Int)
    }

    let mode: Mode
    let date: DayDate
    /// What the editor opens with (the day's usual workout, or nothing).
    let start: PlannedWorkout
    var id: String { "\(date.logText)-\(mode)" }

    /// The past day that was being filled in, and what it opened with.
    struct Kept: Codable, Equatable {
        let date: DayDate
        let start: PlannedWorkout
    }

    /// Still open when iOS closed the app. Any later day it is still there: a workout half typed in is a lot to lose.
    /// Nil once that day has a workout.
    @MainActor static func before(_ model: AppModel) -> DayEditorTarget? {
        struct Open: Decodable { let target: Kept }
        guard let kept = Unsaved.value(.pastDay, as: Open.self)?.target, kept.date < model.todayDate,
              model.historyByDate[kept.date] == nil else { return nil }
        return DayEditorTarget(mode: .past, date: kept.date, start: kept.start)
    }
}

/// Build a day from the predicted sets and edit its exercises before saving.
struct DayEditor: View {
    let target: DayEditorTarget
    @EnvironmentObject private var model: AppModel
    @CloseCard private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dayName: String
    @State private var exercises: [DraftExercise]
    @State private var picking = false
    @State private var editingSet: EditorSet?
    @State private var rangeEdit: RangeEdit?
    @State private var exerciseMenu: ExerciseMenu?
    @State private var menuSources = MenuSources()
    @State private var saveFailed = false
    @State private var bouts: [CardioEntry] = []
    /// A past day's exercises as they were filled in for it, before any change.
    @State private var filled: [PlannedExercise]
    /// A cardio exercise picked from the list: its numbers replace the list on the same card.
    @State private var cardioPick: String?
    @State private var discarding = false
    /// What was taken off last, and the day before and after it, for Undo.
    @State private var gone: Gone?
    /// How tall Save stands under the list.
    @State private var saveRoom: CGFloat = 0

    private struct Gone: Identifiable {
        let id = UUID()
        let title: String
        let before, after: Day
        struct Day: Equatable {
            let exercises: [DraftExercise]
            let bouts: [CardioEntry]
        }
    }

    private struct DraftExercise: Identifiable, Codable, Equatable {
        private(set) var id = UUID()
        let name: String
        var sets: [SetInput]

        init(_ exercise: PlannedExercise) {
            name = exercise.name
            sets = exercise.sets
        }
    }

    /// A past day that isn't saved yet, for when iOS closes the app.
    private struct Kept: Codable {
        let target: DayEditorTarget.Kept
        let dayName: String
        let exercises: [DraftExercise]
        let bouts: [CardioEntry]
        let filled: [PlannedExercise]
    }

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

    /// Everything is there in the first frame, so the page is not laid out again while the card is on its way.
    init(target: DayEditorTarget) {
        self.target = target
        _dayName = State(initialValue: target.start.dayName)
        _exercises = State(initialValue: target.start.exercises.map(DraftExercise.init))
        _filled = State(initialValue: target.start.exercises)
        guard target.mode == .past, let kept = Unsaved.value(.pastDay, as: Kept.self), kept.target.date == target.date else { return }
        _dayName = State(initialValue: kept.dayName)
        _exercises = State(initialValue: kept.exercises)
        _bouts = State(initialValue: kept.bouts)
        _filled = State(initialValue: kept.filled)
    }

    /// A name alone counts too: it was typed.
    private var kept: Kept? {
        guard target.mode == .past, losesWork || !exercises.isEmpty || dayName != target.start.dayName || editingSet != nil || cardioPick != nil
        else { return nil }
        return Kept(target: .init(date: target.date, start: target.start), dayName: dayName, exercises: exercises, bouts: bouts,
                    filled: filled)
    }

    /// The card that was open over this one, with something typed on it.
    private func openCard() {
        guard editingSet == nil, !picking, target.mode == .past else { return }
        if let spot = Unsaved.value(.set, as: KeptSet.self)?.spot, spot.host == .pastDay {
            guard let exercise = exercises.first(where: { $0.name == spot.name }), exercise.sets.indices.contains(spot.index),
                  exercise.sets[spot.index].plain == spot.set else { return }
            editingSet = EditorSet(exerciseID: exercise.id, name: exercise.name, index: spot.index, set: exercise.sets[spot.index])
        } else if let cardio = Unsaved.value(.cardio, as: KeptCardio.self), cardio.host == .pastDay {
            cardioPick = cardio.name
            picking = true
        }
    }

    private var addsToWorkout: Bool {
        if case .addTo = target.mode { return true }
        return false
    }
    private var resting: Bool { !addsToWorkout && isRestDay(dayName) }
    private var canSave: Bool {
        if resting { return exercises.isEmpty && bouts.isEmpty }
        return !bouts.isEmpty || exercises.contains { !$0.sets.isEmpty }
    }

    private var title: String {
        let date = target.date.date().formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        return addsToWorkout ? "Add to \(date)" : "Log \(date)"
    }

    private var saveLabel: String {
        saveFailed ? "Try again" : addsToWorkout ? "Add to workout" : resting ? "Save rest day" : "Save workout"
    }

    var body: some View {
        NavigationStack {
            workoutForm
                .readableColumn()
                .scrollDismissesKeyboard(.interactively)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    saveActions.readableColumn()
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { saveRoom = $0 }
                }
                .overlay(alignment: .bottom) { undoBar }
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
                }
                .cardCover(isPresented: $discarding) {
                    ConfirmCard(title: "Discard changes?", confirmTitle: "Discard changes",
                                confirm: { discarding = false; dismiss() }, cancel: { discarding = false })
                }
                .cardCover(isPresented: $picking, tall: true, pageStays: true) { picker }
                .onChange(of: picking) { _, open in if !open { cardioPick = nil } }
                .cardCover(item: $editingSet, pageStays: true) { edit in
                    SetEditSheet(index: edit.index, original: model.scale(for: edit.name).set(edit.set),
                                 allowsBodyweight: bodyweightPossible(model.doc, model.settings, edit.name), displayUnit: model.unit(edit.name),
                                 allowsMax: offersMax(edit.name),
                                 keptAs: target.mode != .past ? nil
                                     : KeptSet.Spot(host: .pastDay, name: edit.name, index: edit.index, set: edit.set.plain),
                                 offersBand: offersBand(model.settings, edit.name)) { set in
                        update(edit, model.scale(for: edit.name).edit(set, original: edit.set))
                    }
                    .environmentObject(model)
                }
                .sensoryFeedback(.selection, trigger: exercises.count)
                .cardCover(item: $rangeEdit, pageStays: true) { edit in
                    RepRangeSheet(name: edit.name, range: model.repRange(edit.name)) { range in
                        model.setRepRange(edit.name, range)
                    }
                }
                .optionsMenu(item: $exerciseMenu, sources: menuSources) { exerciseOptions($0.id, name: $0.name) }
        }
        .cardCloseGuard {
            guard losesWork else { return true }
            Keypad.away { discarding = true }
            return false
        }
        .keepsUnsaved(.pastDay, kept)
        .task {
            await Unsaved.settled()
            if !Task.isCancelled { openCard() }
        }
    }

    private var picker: some View {
        ZStack {
            if let cardioPick {
                CardioForm(name: cardioPick, standalone: true, last: model.lastBout(cardioPick), host: .pastDay) { entry in
                    withAnimation(Theme.spring) {
                        bouts.append(entry)
                        if dayName.isEmpty || resting { dayName = "Cardio" }
                    }
                    picking = false
                }
                .transition(Theme.over).zIndex(1)
            } else {
                ExercisePicker(onPick: add, workout: (dayName, exercises.map(\.name)), dismissesOnPick: false)
                    .transition(Theme.under)
            }
        }
        .animation(reduceMotion ? nil : Theme.snappy, value: cardioPick)
        .environmentObject(model)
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
                        Button {
                            takeOff("\(bout.name) removed") { bouts.remove(at: index) }
                        } label: {
                            Image(systemName: "minus.circle").font(.title3)
                                .frame(minWidth: Theme.tap, minHeight: Theme.tap)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.press)
                        .accessibilityLabel("Remove \(bout.name)")
                    }
                    .padding(16)
                    .background(Theme.tile, in: Theme.squircle)
                    .transition(Theme.unfold)
                }
                // A class day logs the class (type, time, level) on the same card as cardio.
                if let activity = classActivity(dayName), !resting, bouts.isEmpty {
                    Button("Log \(activity.title) class", systemImage: CardioSymbol.symbol(activity.title)) {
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

    private var rows: [PlannedExercise] { exercises.map { PlannedExercise(name: $0.name, sets: $0.sets) } }

    /// Whether closing would lose something: the day's own exercises and cardio. A day only picked, with its usual
    /// exercises filled in, is not work.
    private var losesWork: Bool { !bouts.isEmpty || (!exercises.isEmpty && rows != filled) }

    private var saveActions: some View {
        VStack(spacing: 0) {
            if saveFailed {
                Text("Couldn’t save the plan. Your edits are still here.")
                    .font(.subheadline.weight(.semibold))
                    .padding(.vertical, 8)
                    .transition(Theme.unfold)
            }
            if canSave {
                Button(action: save) {
                    Label { Text(saveLabel).rolls(saveLabel) } icon: { Image(systemName: "checkmark") }
                }
                .buttonStyle(.primary).felt()
                .padding(.bottom, 8)
                .transition(Theme.rise)
            }
        }
        .padding(.horizontal, Theme.margin)
        .background { Theme.background.ignoresSafeArea(edges: .bottom) }
        // With nothing pinned there is nothing to end at.
        .fadesListAbove(canSave || saveFailed)
    }

    // MARK: Day type

    /// The day type: typed, or one of the usual ones picked from the row under it. Picking one fills
    /// in that day's usual workout, unless the exercises were already changed.
    private var dayField: some View {
        VStack(alignment: .leading, spacing: Theme.group) {
            Text("Day")
                .font(.footnote.weight(.bold))
                .textCase(.uppercase)
            TextField("Push, Legs, Upper A…", text: $dayName)
                .font(.title3.weight(.semibold))
                .fontDesign(.rounded)
                .namesTyping()
                .tapsAnywhere(height: 52)
                .padding(.horizontal, 16)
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
                                        .foregroundStyle(on ? Theme.onText : Theme.text)
                                        .padding(.horizontal, 16)
                                        .frame(minHeight: Theme.tap)
                                        .contentShape(Capsule())
                                        .glassEffect(.choice(selected: on), in: Capsule())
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

    private var dayTypes: [String] {
        // The user's own list has only what is on it, the built-in names included.
        let usuals = model.workoutNames + ["Push", "Pull", "Legs"].filter { !model.isDayRemoved($0) }
        var names: [String] = [restDayName] + Array(usuals.filter { isCardioDay($0) }.prefix(1))
        for usual in usuals where !names.contains(where: { normalizeDay($0).key == normalizeDay(usual).key }) {
            names.append(usual)
        }
        return names
    }

    private func pickDay(_ name: String) {
        withAnimation(Theme.spring) {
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

    // MARK: Exercises

    /// An exercise's options (what the system menu held): rep range, move up or down, remove.
    private func exerciseOptions(_ row: UUID, name: String) -> OptionsMenu {
        let i = exercises.firstIndex { $0.id == row }
        let range = model.repRange(name)
        var options: [MenuOption] = []
        // A time has no range to work through.
        if !model.usesTime(name) {
            options.append(.init(title: "Rep range \(range.lowerBound)\u{2013}\(range.upperBound)", systemImage: "arrow.up.and.down.text.horizontal") {
                rangeEdit = RangeEdit(name: name)
            })
        }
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
                Text(properName(ex.name)).font(.headline).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if let side = EditPills.unit(ex.sets.map(model.scale(for: ex.name).set), units: model.unit(ex.name)) {
                    Text(side).font(.subheadline.weight(.medium)).foregroundStyle(Theme.mid).fixedSize()
                        .rolls(side, alignment: .trailing)
                        .transition(Theme.grow(.trailing))
                        .accessibilityHidden(true)
                }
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

    private func exerciseSets(_ exercise: DraftExercise) -> some View {
        EditPills(sets: exercise.sets.map(model.scale(for: exercise.name).set), units: model.unit(exercise.name),
                  onTap: { index, _ in
            editingSet = EditorSet(exerciseID: exercise.id, name: exercise.name,
                                   index: index, set: exercise.sets[index])
        }, onAdd: { addSet(exercise.id) })
    }

    private func add(_ name: String) {
        if cardioSpec(name) != nil {
            cardioPick = name
            return
        }
        let k = model.key(name)
        guard !exercises.contains(where: { model.key($0.name) == k }) else { return }
        withAnimation(Theme.spring) {
            if resting { dayName = "Workout" }
            exercises.append(DraftExercise(PlannedExercise(name: name, sets: model.suggestedSets(name, on: target.date))))
            picking = false
        }
    }

    /// Another set like the last one (or the suggested first set when there is none).
    private func addSet(_ id: UUID) {
        guard let i = exercises.firstIndex(where: { $0.id == id }) else { return }
        let next = exercises[i].sets.last ?? model.suggestedSets(exercises[i].name, on: target.date).first
            ?? SetInput(weight: nil, reps: 8)
        withAnimation(Theme.spring) { exercises[i].sets.append(next) }
    }

    private func update(_ edit: EditorSet, _ set: SetInput?) {
        guard let i = exercises.firstIndex(where: { $0.id == edit.exerciseID }),
              exercises[i].sets.indices.contains(edit.index) else { return }
        if let set {
            exercises[i].sets[edit.index] = set
        } else {
            takeOff(Deletion.set(edit.index)) { exercises[i].sets.remove(at: edit.index) }
        }
    }

    private func remove(_ id: UUID) {
        guard let name = exercises.first(where: { $0.id == id })?.name else { return }
        takeOff("\(properName(name)) removed") { exercises.removeAll { $0.id == id } }
    }

    private var day: Gone.Day { .init(exercises: exercises, bouts: bouts) }

    private func takeOff(_ title: String, _ change: () -> Void) {
        let before = day
        withAnimation(Theme.motion(Theme.spring)) {
            change()
            gone = Gone(title: title, before: before, after: day)
        }
    }

    private var undoBar: some View {
        ZStack(alignment: .bottom) {
            // Until anything else is changed.
            if let gone, gone.after == day {
                UndoBar(text: gone.title, icon: "trash", label: "Undo, \(gone.title)", id: gone.id, seconds: 10, margin: Theme.margin) {
                    withAnimation(Theme.motion(Theme.spring)) {
                        exercises = gone.before.exercises
                        bouts = gone.before.bouts
                        self.gone = nil
                    }
                } dismiss: { id in
                    if self.gone?.id == id { withAnimation(Theme.motion(Theme.snappy)) { self.gone = nil } }
                }
                .transition(Theme.grow(.bottom))
            }
        }
        .readableColumn()
        .padding(.bottom, saveRoom)
    }

    private func move(_ i: Int, by: Int) {
        let j = i + by
        guard exercises.indices.contains(j) else { return }
        withAnimation(Theme.spring) { exercises.swapAt(i, j) }
    }

    private func save() {
        let kept = rows.filter { !$0.sets.isEmpty }
        switch target.mode {
        case .past:
            if resting {
                do {
                    try model.savePlan(PlannedWorkout(date: target.date, dayName: restDayName, exercises: []))
                } catch { withAnimation(Theme.spring) { saveFailed = true }; return }
            } else {
                let name = model.typedDay(dayName, renaming: target.start.dayName)
                model.logPastWorkout(on: target.date, dayName: name.isEmpty ? "Workout" : name, kept, cardio: bouts)
            }
        case let .addTo(entry):
            model.addToWorkout(entry: entry, kept, cardio: bouts)
        }
        dismiss()
    }
}

/// Two steppers: the low and the high end of the rep range an exercise is worked in.
struct RepRangeSheet: View {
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
                StepperRow(title: "From", value: Format.reps(low), canDecrease: { low > 1 }, canIncrease: { low < 30 },
                           decrease: { low -= 1 },
                           increase: { low += 1; high = max(low, high) })
                StepperRow(title: "To", value: Format.reps(high), canDecrease: { high > 1 }, canIncrease: { high < 40 },
                           decrease: { high -= 1; low = min(low, high) },
                           increase: { high += 1 })
            }
            .animation(Theme.snappy, value: low)
            .animation(Theme.snappy, value: high)
        }
    }
}
