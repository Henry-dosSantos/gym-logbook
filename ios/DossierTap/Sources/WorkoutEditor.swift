import DossierCore
import SwiftUI

/// A logged workout to edit from History.
struct WorkoutEditTarget: Identifiable {
    let entry: Int
    let date: DayDate
    var id: Int { entry }
}

/// The whole logged workout on one screen: warm-ups and sets of every exercise, cardio, and the ways to change it.
/// Tap a set to fix it, add an exercise or a set, remove an exercise or a bout (minus, or swipe the card left), or
/// delete the workout. Changes show in the log as they're made, but only "Save changes" keeps them: X puts the log
/// back as it was when the screen opened (after asking, if anything changed). Deleting the whole workout is the
/// exception: it asks on the spot (the button turns red), then saves and closes.
struct WorkoutEditor: View {
    let target: WorkoutEditTarget
    @EnvironmentObject private var model: AppModel
    @CloseCard private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var picking = false
    @State private var cardioPick: String?
    @State private var editing: LoggedSet?
    /// The delete waiting for its second tap: "ex-<key>", "bout-<n>" or "workout".
    @State private var armed: String?
    /// The name is being changed: a field in its place, with the other workout names one tap away.
    @State private var renaming = false
    @State private var nameDraft = ""
    @FocusState private var nameFocused: Bool
    /// The log as it was when the screen opened, put back by X.
    @State private var original: String?
    @State private var opened = Date()
    @State private var discarding = false
    /// The card swiped open to show Delete: "ex-<key>" or "bout-<n>".
    @State private var swipeOpen: String?
    /// The card held to show its trash button: "ex-<key>" or "bout-<n>".
    @State private var trashShown: String?
    /// The exercise or bout whose trash was tapped: asked about before it goes.
    @State private var trashAsk: TrashAsk?

    private struct TrashAsk: Identifiable {
        let name: String
        /// Nil for an exercise; the bout's position for cardio.
        let bout: Int?
        let sets: Int
        var id: String { bout.map { "bout-\($0)" } ?? "ex-\(name)" }
    }

    private struct LoggedSet: Identifiable {
        let name: String
        let index: Int
        let set: SetInput
        var warmup = false
        var id: String { "\(name)-\(warmup ? "w" : "")\(index)" }
    }

    /// What was here when the workout was deleted: the closing card keeps showing it, where the log's next workout
    /// has moved up to this one's place.
    private struct Deleted {
        let workout: WorkoutDay?
        let bouts: [CardioEntry]
        let warmups: [String: [SetInput]]
        let records: [String: Int]
    }
    @State private var deleted: Deleted?

    private var workout: WorkoutDay? {
        if let deleted { return deleted.workout }
        return model.history.first { $0.entry == target.entry }
    }
    private var bouts: [CardioEntry] { deleted?.bouts ?? model.cardio(on: target.entry) }
    private func warmups(_ exercise: TodayExercise) -> [SetInput] {
        if let deleted { return deleted.warmups[exercise.key] ?? [] }
        return model.warmups(entry: target.entry, exercise.name)
    }
    private func recordIndex(_ exercise: TodayExercise) -> Int? {
        if let deleted { return deleted.records[exercise.key] }
        return model.recordIndex(entry: target.entry, exercise.name)
    }
    private var animation: Animation? { reduceMotion ? nil : Theme.spring }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.group) {
                    header
                    ForEach(workout?.exercises ?? [], id: \.key) { exercise in
                        // Swipe left to remove, or use the minus; the card keeps its own buttons.
                        SwipeToDelete(id: "ex-\(exercise.key)", open: $swipeOpen,
                                      deleteLabel: "Remove \(properName(exercise.name))", onTap: nil, onDelete: {
                            armed = nil
                            withAnimation(animation) { model.removeExercise(entry: target.entry, exercise.name) }
                        }) {
                            exerciseCard(exercise)
                        }
                        .holdForTrash(id: "ex-\(exercise.key)", shown: $trashShown,
                                      label: "Delete \(properName(exercise.name))") {
                            trashAsk = TrashAsk(name: exercise.name, bout: nil, sets: exercise.sets.count)
                        }
                        .transition(Theme.transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top))))
                    }
                    ForEach(numbered(bouts, by: { "\($0)" })) { row in
                        let index = row.index
                        let bout = row.value
                        SwipeToDelete(id: "bout-\(index)", open: $swipeOpen, deleteLabel: "Remove \(bout.name)",
                                      onTap: nil, onDelete: {
                            armed = nil
                            withAnimation(animation) { model.removeCardio(entry: target.entry, bout: index) }
                        }) {
                            boutCard(index, bout)
                        }
                        .holdForTrash(id: "bout-\(index)", shown: $trashShown, label: "Delete \(bout.name)") {
                            trashAsk = TrashAsk(name: bout.name, bout: index, sets: 0)
                        }
                        .transition(Theme.transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top))))
                    }
                    if workout == nil {
                        Text("Nothing logged on this day now.").font(.body).foregroundStyle(Theme.mid)
                    }
                    Button("Add exercise", systemImage: "plus") { picking = true }
                        .buttonStyle(.glassSquircle)
                    deleteWorkout.padding(.top, Theme.section)
                }
                .padding(.horizontal, Theme.margin)
                .padding(.top, 8)
                .padding(.bottom, Theme.section)
                .readableColumn()
                .animation(animation, value: model.text)
                .animation(reduceMotion ? nil : Theme.snappy, value: armed)
                // A tap anywhere else puts a held card's trash away.
                .simultaneousGesture(TapGesture().onEnded { if !HoldGate.justHeld { hideTrash() } }, isEnabled: trashShown != nil)
            }
            .onScrollPhaseChange { _, phase in if phase != .idle { hideTrash() } }
            .scrollIndicators(.hidden)
            .background(Theme.background)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Button("Save changes", systemImage: "checkmark") { dismiss() }
                    .buttonStyle(.primary)
                    .padding(.horizontal, Theme.margin)
                    .readableColumn()
                    .padding(.bottom, 8)
                    .background(Theme.background)
                    .fadesListAbove()
            }
            .pageTitle("Edit workout")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") {
                        if hasEdits { discarding = true } else { dismiss() }
                    }
                    .accessibilityHint("Discards the changes made here")
                }
            }
            .cardCover(item: $trashAsk) { ask in
                ClosesCard { dismiss in
                    ConfirmCard(title: "Delete \(properName(ask.name))?",
                                message: ask.bout != nil ? "This bout comes out of this workout."
                                    : ask.sets == 1 ? "Its set comes out of this workout."
                                    : "Its \(ask.sets) sets come out of this workout.",
                                confirmTitle: "Delete", confirm: {
                        armed = nil
                        dismiss {
                            withAnimation(animation) {
                                if let bout = ask.bout {
                                    model.removeCardio(entry: target.entry, bout: bout)
                                } else {
                                    model.removeExercise(entry: target.entry, ask.name)
                                }
                            }
                        }
                    }, cancel: { dismiss() })
                }
            }
            .cardCover(isPresented: $discarding) {
                ConfirmCard(title: "Discard changes?", confirmTitle: "Discard changes",
                            confirm: { discarding = false; discard() }, cancel: { discarding = false })
            }
            .onAppear { if original == nil { (original, opened) = (model.text, Date()) } }
            .cardCover(isPresented: $picking, tall: true, pageStays: true) {
                ZStack {
                    if let cardioPick {
                        CardioForm(name: cardioPick, standalone: true) { entry in
                            withAnimation(animation) { model.addToWorkout(entry: target.entry, [], cardio: [entry]) }
                            picking = false
                        }
                        .transition(Theme.transition(.move(edge: .trailing).combined(with: .opacity)))
                    } else {
                        ExercisePicker(onPick: add, dismissesOnPick: false)
                            .transition(Theme.transition(.move(edge: .leading).combined(with: .opacity)))
                    }
                }
                .animation(reduceMotion ? nil : Theme.snappy, value: cardioPick)
                .environmentObject(model)
            }
            .onChange(of: picking) { _, open in if !open { cardioPick = nil } }
            .cardCover(item: $editing, pageStays: true) { edit in
                SetEditSheet(index: edit.index, original: model.scale(for: edit.name).set(edit.set),
                             allowsBodyweight: bodyweightPossible(model.doc, model.settings, edit.name),
                             displayUnit: model.unit(edit.name), allowsMax: offersMax(edit.name),
                             isWarmup: edit.warmup, onSwitch: {
                    withAnimation(animation) {
                        if edit.warmup {
                            model.makeWorkingSet(entry: target.entry, edit.name, warmup: edit.index)
                        } else {
                            model.makeWarmup(entry: target.entry, edit.name, at: edit.index)
                        }
                    }
                }) { set in
                    withAnimation(animation) {
                        let revised = model.scale(for: edit.name).edit(set, original: edit.set)
                        if edit.warmup {
                            model.editWarmup(entry: target.entry, edit.name, at: edit.index, to: revised)
                        } else {
                            model.editSet(entry: target.entry, edit.name, at: edit.index, to: revised)
                        }
                    }
                }
                .environmentObject(model)
            }
            .sensoryFeedback(.impact(weight: .light), trigger: armed) { _, new in new != nil }
        }
    }

    private func hideTrash() {
        guard trashShown != nil else { return }
        withAnimation(reduceMotion ? nil : Theme.snappy) { trashShown = nil }
    }

    private var hasEdits: Bool {
        guard let original else { return false }
        return model.text != original || (renaming && nameDraft != (workout?.dayName ?? ""))
    }

    /// X: puts the log back as it was when the screen opened, and closes without keeping a half-typed name.
    private func discard() {
        renaming = false
        nameFocused = false
        if let original { withAnimation(animation) { model.revertLog(to: original, since: opened) } }
        dismiss()
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(target.date.date().formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.mid)
            if renaming {
                TextField("Workout name", text: $nameDraft)
                    .font(.largeTitle.bold()).fontDesign(.rounded)
                    .focused($nameFocused)
                    .submitLabel(.done)
                    .onSubmit { commitName(nameDraft) }
                let others = model.choices.map(\.name).filter { normalizeDay($0).key != normalizeDay(nameDraft).key }
                if !others.isEmpty {
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            ForEach(others, id: \.self) { name in
                                Button(name) { commitName(name) }
                                    .buttonStyle(.glassCapsule)
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                    .transition(Theme.transition(.opacity.combined(with: .move(edge: .top))))
                }
            } else {
                // Tap the name to change just this workout's name.
                Button {
                    nameDraft = workout?.dayName ?? ""
                    withAnimation(reduceMotion ? nil : Theme.snappy) { renaming = true }
                    nameFocused = true
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(workout?.dayName ?? "Workout")
                            .font(.largeTitle.bold()).fontDesign(.rounded)
                            .multilineTextAlignment(.leading)
                        Image(systemName: "pencil").font(.title3.weight(.semibold))
                    }
                    .foregroundStyle(Theme.text)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.press)
                .disabled(workout?.dayName == nil)
                .accessibilityAddTraits(.isHeader)
                .accessibilityHint("Changes the name of this workout only")
            }
        }
        // Closed with the field still open: keep what was typed.
        .onDisappear { if renaming { commitName(nameDraft) } }
    }

    /// Writes the new name on this workout only, and puts the field away.
    private func commitName(_ name: String) {
        guard renaming else { return }
        withAnimation(reduceMotion ? nil : Theme.snappy) {
            renaming = false
            model.renameWorkout(entry: target.entry, to: name)
        }
        nameFocused = false
    }

    private func exerciseCard(_ exercise: TodayExercise) -> some View {
        let id = "ex-\(exercise.key)"
        let scale = model.scale(for: exercise.name)
        let unit = model.unit(exercise.name)
        let warmups = self.warmups(exercise)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(properName(exercise.name)).font(.headline)
                Spacer(minLength: 8)
                removeButton(id, label: "Remove \(properName(exercise.name))") {
                    model.removeExercise(entry: target.entry, exercise.name)
                }
            }
            // Tap a warm-up to fix it, delete it, or make it a regular set (the same card as a set).
            ForEach(warmups.indices, id: \.self) { i in
                Button {
                    editing = LoggedSet(name: exercise.name, index: i, set: warmups[i], warmup: true)
                } label: {
                    HStack {
                        Text("Warm-up").font(.footnote.weight(.bold)).textCase(.uppercase)
                        Spacer()
                        Text(Format.set(scale.set(warmups[i]), units: unit)).monospacedDigit()
                    }
                    .font(.subheadline)
                    .foregroundStyle(Theme.mid)
                    .frame(minHeight: Theme.tap)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.fluid)
                .accessibilityHint("Edit this warm-up or make it a regular set")
            }
            if exercise.sets.isEmpty {
                Text("No working sets").font(.subheadline)
            } else {
                SetRows(sets: exercise.sets.map(scale.set), units: unit, onTap: { index in
                    editing = LoggedSet(name: exercise.name, index: index, set: exercise.sets[index])
                }, recordIndex: recordIndex(exercise),
                   rpes: model.prefs.rpeOn ? exercise.rpes : [], showsOneRM: model.showsOneRM(exercise.name))
            }
            Button("Add set", systemImage: "plus") {
                let next = exercise.sets.last ?? model.suggestedSets(exercise.name).first ?? SetInput(weight: nil, reps: 8)
                withAnimation(animation) {
                    model.addToWorkout(entry: target.entry, [PlannedExercise(name: exercise.name, sets: [next])])
                }
            }
            .font(.subheadline.weight(.semibold))
            .buttonStyle(.glassCapsule)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.tile, in: Theme.squircle)
    }

    private func boutCard(_ index: Int, _ bout: CardioEntry) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(bout.name).font(.headline)
                Text(bout.summary).font(.subheadline).monospacedDigit()
            }
            Spacer(minLength: 8)
            removeButton("bout-\(index)", label: "Remove \(bout.name)") {
                model.removeCardio(entry: target.entry, bout: index)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.tile, in: Theme.squircle)
    }

    /// A minus that turns into a red Delete on the first tap; the second tap removes. Tapping elsewhere disarms.
    private func removeButton(_ id: String, label: String, remove: @escaping () -> Void) -> some View {
        let on = armed == id
        return Button {
            if on {
                armed = nil
                withAnimation(animation) { remove() }
            } else {
                armed = id
            }
        } label: {
            Group {
                if on {
                    Text("Delete").font(.subheadline.weight(.bold)).foregroundStyle(.white)
                        .padding(.horizontal, 14).frame(minHeight: Theme.tap)
                        .background(Color.red, in: Capsule())
                        .transition(Theme.transition(.scale(scale: 0.8).combined(with: .opacity)))
                } else {
                    Image(systemName: "minus.circle").font(.title3)
                        .transition(Theme.transition(.scale(scale: 0.8).combined(with: .opacity)))
                }
            }
            .frame(minWidth: Theme.tap, minHeight: Theme.tap)
            .contentShape(Rectangle())
        }
        .buttonStyle(.press)
        .accessibilityLabel(on ? "Confirm delete" : label)
    }

    private var deleteWorkout: some View {
        let on = armed == "workout"
        return Button {
            if on {
                armed = nil
                // A name still being typed goes with it, or it would land on the next workout.
                renaming = false
                nameFocused = false
                let exercises = workout?.exercises ?? []
                deleted = Deleted(workout: workout, bouts: bouts,
                                  warmups: Dictionary(exercises.map { ($0.key, warmups($0)) }) { a, _ in a },
                                  records: Dictionary(exercises.compactMap { e in recordIndex(e).map { (e.key, $0) } }) { a, _ in a })
                withAnimation(animation) { model.deleteWorkout(entry: target.entry) }
                dismiss()
            } else {
                armed = "workout"
            }
        } label: {
            Label(on ? "Tap again to delete this workout" : "Delete workout", systemImage: "trash")
                .font(.body.weight(.semibold))
                .foregroundStyle(on ? Color.white : Color.red)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(on ? Color.red : Color.red.opacity(0.12), in: Theme.squircleSmall)
                .contentShape(Theme.squircleSmall)
        }
        .buttonStyle(.fluid)
        .disabled(workout == nil && bouts.isEmpty)
    }

    private func add(_ name: String) {
        if cardioSpec(name) != nil {
            cardioPick = name
            return
        }
        picking = false
        withAnimation(animation) {
            model.addToWorkout(entry: target.entry, [PlannedExercise(name: name, sets: model.suggestedSets(name))])
        }
    }
}
