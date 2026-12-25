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
/// exception: it asks on the spot (the button turns red), then closes, and the workout leaves its day in History.
struct WorkoutEditor: View {
    let target: WorkoutEditTarget
    /// Takes this workout out of the log, given the date line it had. Run once the card is gone, so it is seen to go.
    let delete: (String) -> Void
    @EnvironmentObject private var model: AppModel
    @CloseCard private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var picking = false
    @State private var cardioPick: String?
    @State private var editing: LoggedSet?
    /// The delete waiting for its second tap: "ex-<key>" or "bout-<n>". The whole workout's is its button's own.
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

    /// The workout is on its way out with this card: nothing else is changed any more. The card keeps showing it, and
    /// History takes it out of the log, and off the day, once the card is gone.
    @State private var deleting = false

    private var workout: WorkoutDay? { model.history.first { $0.entry == target.entry } }
    private var bouts: [CardioEntry] { model.cardio(on: target.entry) }
    private func warmups(_ exercise: TodayExercise) -> [SetInput] { model.warmups(entry: target.entry, exercise.name) }
    private func recordIndex(_ exercise: TodayExercise) -> Int? { model.recordIndex(entry: target.entry, exercise.name) }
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
                        .transition(Theme.unfold)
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
                        .transition(Theme.unfold)
                    }
                    if workout == nil {
                        Text("Nothing logged on this day now.").font(.body).foregroundStyle(Theme.mid)
                            .transition(Theme.unfold)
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
                        guard !deleting else { return }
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
                        CardioForm(name: cardioPick, standalone: true, last: model.lastBout(cardioPick)) { entry in
                            withAnimation(animation) { model.addToWorkout(entry: target.entry, [], cardio: [entry]) }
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
            .onChange(of: picking) { _, open in if !open { cardioPick = nil } }
            .cardCover(item: $editing, pageStays: true) { edit in
                SetEditSheet(index: edit.index, original: model.scale(for: edit.name).set(edit.set),
                             allowsBodyweight: bodyweightPossible(model.doc, model.settings, edit.name),
                             displayUnit: model.unit(edit.name), allowsMax: offersMax(edit.name),
                             isWarmup: edit.warmup, offersBand: offersBand(model.settings, edit.name), onSwitch: {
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
                    .textInputAutocapitalization(.words)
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
                    .transition(Theme.unfold)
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
        guard renaming, !deleting else { return }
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
        let side = EditPills.unit((warmups + exercise.sets).map(scale.set), units: unit)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                // Under one line the minus makes this room; two lines reached the pills.
                Text(properName(exercise.name)).font(.headline).fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 8)
                Spacer(minLength: 8)
                if let side {
                    Text(side).font(.subheadline.weight(.medium)).foregroundStyle(Theme.mid).fixedSize()
                        .rolls(side, alignment: .trailing)
                        .transition(Theme.grow(.trailing))
                        .accessibilityHidden(true)
                }
                removeButton(id, label: "Remove \(properName(exercise.name))") {
                    model.removeExercise(entry: target.entry, exercise.name)
                }
            }
            // Tap a warm-up to fix it, delete it, or make it a regular set (the same card as a set).
            EditPills(warmups: warmups.map(scale.set), sets: exercise.sets.map(scale.set), units: unit,
                      best: recordIndex(exercise), rpes: model.prefs.rpeOn ? exercise.rpes : [],
                      showsOneRM: model.showsOneRM(exercise.name), onTap: { index, warmup in
                editing = LoggedSet(name: exercise.name, index: index,
                                    set: warmup ? warmups[index] : exercise.sets[index], warmup: warmup)
            }, onAdd: {
                let next = exercise.sets.last ?? model.suggestedSets(exercise.name).first ?? SetInput(weight: nil, reps: 8)
                withAnimation(animation) {
                    model.addToWorkout(entry: target.entry, [PlannedExercise(name: exercise.name, sets: [next])])
                }
            })
            // As far from the card's edge as on the other side: the padding under it leaves room for the minus only.
            .padding(.trailing, 8)
        }
        // The minus and the pills bring some of their own room.
        .padding(EdgeInsets(top: 8, leading: 16, bottom: 11, trailing: 8))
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
                        .transition(Theme.grow())
                } else {
                    Image(systemName: "minus.circle").font(.title3)
                        .transition(Theme.grow())
                }
            }
            .frame(minWidth: Theme.tap, minHeight: Theme.tap)
            .contentShape(Rectangle())
        }
        .buttonStyle(.press)
        .accessibilityLabel(on ? "Confirm delete" : label)
    }

    private var deleteWorkout: some View {
        DeleteWorkoutButton(disarmed: armed != nil, arm: { if armed != nil { armed = nil } }) {
            guard !deleting else { return }
            // A name still being typed goes with it, or it would land on the next workout.
            deleting = true
            // Which workout it is, read now: the log is changed only when the card is gone.
            let date = model.dateLine(entry: target.entry)
            dismiss { [delete] in if let date { delete(date) } }
        }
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

/// Asks on the spot: the first tap turns it red, the second deletes. It keeps its own state, so the tap draws only the
/// button again and not every exercise over it.
private struct DeleteWorkoutButton: View {
    /// Another delete on the page waits for its second tap: only one at a time.
    let disarmed: Bool
    let arm: () -> Void
    let delete: () -> Void
    @State private var on = false

    var body: some View {
        Button {
            if on {
                delete()
            } else {
                arm()
                on = true
            }
        } label: {
            // The trash stays, and only the words roll.
            HStack(spacing: 8) {
                Image(systemName: "trash")
                Text(on ? "Tap again to delete" : "Delete workout").rolls(on)
            }
            .font(.body.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 52)
            .picked(on, in: Theme.squircleSmall, off: Color.red.opacity(0.12), offInk: .red, fill: .red, ink: .white)
            .contentShape(Theme.squircleSmall)
            // In here: the button is coming back from its press, and its loose spring took the words and the red past
            // their place and back.
            .animation(Theme.snappy, value: on)
        }
        .buttonStyle(.fluid)
        .onChange(of: disarmed) { _, other in if other { on = false } }
        .sensoryFeedback(.impact(weight: .light), trigger: on) { _, now in now }
    }
}
