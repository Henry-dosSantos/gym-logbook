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
    /// Saved after it was moved to another day: where it is now.
    let moved: (WorkoutEditTarget) -> Void
    /// Takes this workout out of the log, given where it is and the date line it has. Run once the card is gone, so it is
    /// seen to go.
    let delete: (WorkoutEditTarget, String) -> Void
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
    /// Where the workout is once it was moved to another day here.
    @State private var place: WorkoutEditTarget?
    /// The day just tapped: the card shows it at once, and the log follows when the card stands still (`settle`).
    @State private var going: DayDate?
    @State private var settling: Task<Void, Never>?
    /// The move to that day while it is worked out beside the main thread.
    @State private var readying: Task<Void, Never>?
    /// Save was tapped before that was done: the card closes as soon as it is.
    @State private var saving = false
    /// What goes by its date outside the log, put back by X with it.
    @State private var marks: AppModel.WorkoutMarks?
    /// The day, the place or the effort is being picked, under its button.
    @State private var choosing: Choosing?

    private enum Choosing { case day, place, effort }

    private var at: WorkoutEditTarget { place ?? target }
    private var day: DayDate { going ?? at.date }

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
        /// `set` is this drop of the set at `index`.
        var drop: Int?
        var id: String { "\(name)-\(warmup ? "w" : "")\(index)\(drop.map { "d\($0)" } ?? "")" }
    }

    /// The workout is on its way out with this card: nothing else is changed any more. The card keeps showing it, and
    /// History takes it out of the log, and off the day, once the card is gone.
    @State private var deleting = false

    private var workout: WorkoutDay? { model.history.first { $0.entry == at.entry } }
    private var bouts: [CardioEntry] { model.cardio(on: at.entry) }
    private func warmups(_ exercise: TodayExercise) -> [SetInput] { model.warmups(entry: at.entry, exercise.name) }
    private func recordIndex(_ exercise: TodayExercise) -> Int? { model.recordIndex(entry: at.entry, exercise.name) }
    private var animation: Animation? { reduceMotion ? nil : Theme.spring }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.group) {
                    header
                    ForEach(workout?.exercises ?? [], id: \.key) { exercise in
                        // Swipe left to delete, or use the minus; the card keeps its own buttons.
                        SwipeToDelete(id: "ex-\(exercise.key)", open: $swipeOpen,
                                      deleteLabel: "Delete \(properName(exercise.name))", onTap: nil, onDelete: {
                            armed = nil
                            withAnimation(animation) { model.removeExercise(entry: at.entry, exercise.name) }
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
                        SwipeToDelete(id: "bout-\(index)", open: $swipeOpen, deleteLabel: "Delete \(bout.name)",
                                      onTap: nil, onDelete: {
                            armed = nil
                            withAnimation(animation) { model.removeCardio(entry: at.entry, bout: index) }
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
                Button("Save changes", systemImage: "checkmark", action: save)
                    .buttonStyle(.primary).felt()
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
                        guard !deleting, !saving else { return }
                        if hasEdits { discarding = true } else { dismiss() }
                    }
                    .accessibilityHint("Discards the changes made here")
                }
            }
            .cardCover(item: $trashAsk) { ask in
                ClosesCard { dismiss in
                    ConfirmCard(title: "Delete \(properName(ask.name))?",
                                message: ask.bout != nil ? "It will be deleted from this workout."
                                    : ask.sets == 1 ? "Its set will be deleted from this workout."
                                    : "Its \(ask.sets) sets will be deleted from this workout.",
                                confirmTitle: "Delete", confirm: {
                        armed = nil
                        dismiss {
                            withAnimation(animation) {
                                if let bout = ask.bout {
                                    model.removeCardio(entry: at.entry, bout: bout)
                                } else {
                                    model.removeExercise(entry: at.entry, ask.name)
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
            .onAppear(perform: begin)
            .task {
                await Unsaved.settled()
                if !Task.isCancelled { openCard() }
            }
            .cardCover(isPresented: $picking, tall: true, pageStays: true) {
                ZStack {
                    if let cardioPick {
                        CardioForm(name: cardioPick, standalone: true, last: model.lastBout(cardioPick), host: .editWorkout) { entry in
                            withAnimation(animation) { model.addToWorkout(entry: at.entry, [], cardio: [entry]) }
                            picking = false
                        }
                        .transition(Theme.over).zIndex(1)
                    } else {
                        ExercisePicker(onPick: add, workout: (workout?.dayName, workout?.exercises.map(\.name) ?? []),
                                       dismissesOnPick: false)
                            .transition(Theme.under)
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
                             isWarmup: edit.warmup, drop: edit.drop,
                             keptAs: KeptSet.Spot(host: .editWorkout, name: edit.name, index: edit.index, warmup: edit.warmup,
                                                  drop: edit.drop, set: edit.set.plain),
                             offersBand: offersBand(model.settings, edit.name), onSwitch: edit.drop != nil ? nil : {
                    withAnimation(animation) {
                        if edit.warmup {
                            model.makeWorkingSet(entry: at.entry, edit.name, warmup: edit.index)
                        } else {
                            model.makeWarmup(entry: at.entry, edit.name, at: edit.index)
                        }
                    }
                }, onDrop: edit.warmup || edit.drop != nil ? nil : {
                    withAnimation(animation) { model.putDrop(entry: at.entry, edit.name, to: edit.index) }
                }) { set in
                    withAnimation(animation) {
                        let revised = model.scale(for: edit.name).edit(set, original: edit.set)
                        if let drop = edit.drop {
                            model.editDrop(entry: at.entry, edit.name, at: edit.index, drop, to: revised)
                        } else if edit.warmup {
                            model.editWarmup(entry: at.entry, edit.name, at: edit.index, to: revised)
                        } else {
                            model.editSet(entry: at.entry, edit.name, at: edit.index, to: revised)
                        }
                    }
                }
                .environmentObject(model)
            }
            .sensoryFeedback(.impact(weight: .light), trigger: armed) { _, new in new != nil }
        }
    }

    /// Remembers the log for X: as it is, or as it was when this opened before iOS closed the app.
    private func begin() {
        guard original == nil else { return }
        if let kept = KeptEdit.before(model), kept.entry == target.entry, let log = Unsaved.value(.editOriginal, as: String.self) {
            (original, opened, marks) = (log, kept.opened, kept.marks)
            if kept.moved { place = target }
            if let name = kept.name { (nameDraft, renaming) = (name, true) }
        } else {
            (original, opened, marks) = (model.text, Date(), model.workoutMarks)
        }
    }

    /// The card that was open over this one, with something typed on it.
    private func openCard() {
        guard editing == nil, !picking else { return }
        if let spot = Unsaved.value(.set, as: KeptSet.self)?.spot, spot.host == .editWorkout {
            guard let exercise = workout?.exercises.first(where: { $0.name == spot.name }) else { return }
            let sets = spot.warmup ? warmups(exercise) : exercise.sets
            guard sets.indices.contains(spot.index) else { return }
            var set = sets[spot.index]
            if let drop = spot.drop {
                guard set.drops.indices.contains(drop) else { return }
                set = set.drops[drop]
            }
            guard set.plain == spot.set else { return }
            editing = LoggedSet(name: exercise.name, index: spot.index, set: set, warmup: spot.warmup, drop: spot.drop)
        } else if let cardio = Unsaved.value(.cardio, as: KeptCardio.self), cardio.host == .editWorkout {
            cardioPick = cardio.name
            picking = true
        }
    }

    /// The app is being left: with a change made or something typed, this opens again after iOS closed the app, X included.
    private func keepOpen() {
        guard !deleting, !model.isStaged, let original, hasEdits || editing != nil || cardioPick != nil else { return letGo() }
        Unsaved.keep(.editOriginal, original)
        Unsaved.keep(.editWorkout, KeptEdit(entry: at.entry, date: at.date, opened: opened, marks: marks, moved: place != nil,
                                            name: renaming ? nameDraft : nil, log: KeptEdit.mark(model.text)))
    }

    private func letGo() {
        Unsaved.drop(.editWorkout)
        Unsaved.drop(.editOriginal)
    }

    private func hideTrash() {
        guard trashShown != nil else { return }
        withAnimation(reduceMotion ? nil : Theme.snappy) { trashShown = nil }
    }

    private var hasEdits: Bool {
        guard let original else { return false }
        // A class's heart rate can come in from the Watch while this is open. That is no change of the user's.
        let changed = model.text != original && CardioEntry.withoutHeartRate(model.text) != CardioEntry.withoutHeartRate(original)
        return changed || day != at.date || (renaming && nameDraft != (workout?.dayName ?? ""))
    }

    /// X: puts the log back as it was when the screen opened, and closes without keeping a half-typed name.
    private func discard() {
        renaming = false
        nameFocused = false
        stay()
        if let original {
            withAnimation(animation) {
                model.revertLog(to: original, since: opened, marks: place == nil ? nil : marks)
                place = nil
            }
        }
        dismiss()
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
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
                                    .buttonStyle(.glassCapsule).felt()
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
            whenAndWhere.padding(.top, 6)
        }
        // Closed with the field still open: keep what was typed.
        .onDisappear {
            if renaming { commitName(nameDraft) }
            if !deleting { settle() }
            if UIApplication.shared.applicationState != .background { letGo() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            if !deleting { settle() }
            keepOpen()
        }
    }

    /// The day, the place and the effort, each a button that unfolds its choices under them.
    @ViewBuilder private var whenAndWhere: some View {
        let latest = workout == nil ? nil : model.latestDay(entry: at.entry)
        let spot = model.place(entry: at.entry)
        let effort = lifts ? model.effort(entry: at.entry) : nil
        VStack(alignment: .leading, spacing: Theme.group) {
            PillFlow(spacing: 8) {
                if latest != nil {
                    choice(.day, dayText) { Image(systemName: "calendar") }
                        .accessibilityHint("Moves this workout to another day")
                } else {
                    // The workout under way is today's.
                    Text(dayText).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.mid)
                        .frame(minHeight: Theme.tap)
                }
                if let spot {
                    choice(.place, spot.title) { Image(systemName: model.symbol(spot)) }
                        .accessibilityHint("Changes where it was done")
                }
                if let effort {
                    choice(.effort, effort.title) { EffortDial(effort: effort, size: 17, line: 1.5) }
                        .accessibilityValue("Effort")
                        .accessibilityHint("Changes how hard it was meant to be")
                }
            }
            if choosing == .day, let latest {
                WeekChoice(day: day, original: target.date, latest: latest, today: model.todayDate,
                           logged: Set(model.history.filter { $0.entry != at.entry }.map(\.date)), pick: move)
                    .transition(Theme.unfold)
            } else if choosing == .place, let spot {
                PillFlow(spacing: 8) {
                    ForEach(model.places.contains(spot) ? model.places : model.places + [spot]) { place in
                        Button {
                            withAnimation(animation) {
                                choosing = nil
                                if place != spot { model.setPlace(entry: at.entry, place) }
                            }
                        } label: {
                            Label(place.title, systemImage: model.symbol(place))
                        }
                        .buttonStyle(ChoiceStyle(on: place == spot))
                        .accessibilityAddTraits(place == spot ? .isSelected : [])
                    }
                }
                .transition(Theme.unfold)
            } else if choosing == .effort, let effort {
                EffortChoices(effort: effort, line: effortLine(effort)) { new in
                    withAnimation(animation) {
                        choosing = nil
                        if new != effort { model.setEffort(entry: at.entry, new) }
                    }
                }
                .transition(Theme.unfold)
            }
        }
    }

    /// A class or a run alone has no effort to pick, unless it was logged with one.
    private var lifts: Bool {
        workout?.exercises.isEmpty == false || (model.effort(entry: at.entry) ?? .full) != .full
    }

    private var dayText: String {
        let style = Date.FormatStyle.dateTime.weekday(.abbreviated).month(.abbreviated).day()
        return day.date().formatted(day.year == model.todayDate.year ? style : style.year())
    }

    private func choice<Icon: View>(_ which: Choosing, _ text: String, @ViewBuilder icon: () -> Icon) -> some View {
        ChoicePill(text: text, open: choosing == which, icon: icon) {
            withAnimation(reduceMotion ? nil : Theme.snappy) { choosing = choosing == which ? nil : which }
        }
    }

    /// The workout under way is told what the effort does to its sets; one that is done, what it does to the next.
    private func effortLine(_ effort: Effort) -> String {
        if model.sessionActive, at.entry == model.currentEntry { return effort.line }
        return effort == .full ? "Your next weights go by this workout." : "Your next weights go by your Normal workouts instead."
    }

    /// Everything in the workout goes to `new` with it. The card moves first: the log and the pages behind it follow once
    /// it stands still, worked out meanwhile beside the main thread. The card stays on the workout.
    private func move(to new: DayDate) {
        guard !deleting, !saving, new != day else { return }
        halt()
        withAnimation(animation) { going = new }
        let ready = new == at.date ? nil : Task { await model.readyMove(entry: at.entry, to: new) }
        readying = ready
        settling = Task {
            async let still: Void? = try? Task.sleep(for: .milliseconds(450))
            await ready?.value
            // Another day may have been tapped since: what is being worked out now is that one's.
            if !Task.isCancelled { readying = nil }
            _ = await still
            guard !Task.isCancelled else { return }
            settle()
        }
    }

    /// Nothing waits to be written any more.
    private func halt() {
        settling?.cancel()
        readying?.cancel()
        readying = nil
    }

    /// Save changes: the log is written, then the card closes. A move still being worked out is waited for, a few
    /// milliseconds, or all of it would be worked out again in the tap. Should the app leave the screen meanwhile, `settle`
    /// writes it there.
    private func save() {
        guard !saving else { return }
        guard !deleting, let readying else { return close() }
        saving = true
        settling?.cancel()
        Task {
            await readying.value
            close()
        }
    }

    private func close() {
        if !deleting { settle() }
        // History turns to the new day under the card.
        if !deleting, at.date != target.date { moved(at) }
        dismiss()
    }

    /// Writes the day tapped last into the log. Also before anything that needs it there: saving, leaving the app.
    private func settle() {
        guard let new = going else { return }
        halt()
        if new != at.date, let entry = model.moveWorkout(entry: at.entry, to: new) {
            place = WorkoutEditTarget(entry: entry, date: new)
        }
        going = nil
    }

    /// The day tapped last is not to be written.
    private func stay() {
        halt()
        going = nil
    }

    /// Writes the new name on this workout only, and puts the field away.
    private func commitName(_ name: String) {
        guard renaming, !deleting else { return }
        withAnimation(reduceMotion ? nil : Theme.snappy) {
            renaming = false
            model.renameWorkout(entry: at.entry, to: name)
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
                removeButton(id, label: "Delete \(properName(exercise.name))") {
                    model.removeExercise(entry: at.entry, exercise.name)
                }
            }
            // Tap a warm-up to fix it, delete it, or make it a regular set (the same card as a set).
            EditPills(warmups: warmups.map(scale.set), sets: exercise.sets.map(scale.set), units: unit,
                      best: recordIndex(exercise), rpes: model.prefs.rpeOn ? exercise.rpes : [],
                      showsOneRM: model.showsOneRM(exercise.name), onTap: { index, warmup in
                editing = LoggedSet(name: exercise.name, index: index,
                                    set: warmup ? warmups[index] : exercise.sets[index], warmup: warmup)
            }, onDrop: { index, drop in
                editing = LoggedSet(name: exercise.name, index: index, set: exercise.sets[index].drops[drop], drop: drop)
            }, onAdd: {
                let next = exercise.sets.last ?? model.suggestedSets(exercise.name, on: at.date).first ?? SetInput(weight: nil, reps: 8)
                withAnimation(animation) {
                    model.addToWorkout(entry: at.entry, [PlannedExercise(name: exercise.name, sets: [next])])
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
            removeButton("bout-\(index)", label: "Delete \(bout.name)") {
                model.removeCardio(entry: at.entry, bout: index)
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
            guard !deleting, !saving else { return }
            // A name still being typed goes with it, or it would land on the next workout.
            deleting = true
            stay()
            // Which workout it is, read now: the log is changed only when the card is gone.
            let date = model.dateLine(entry: at.entry)
            let last = at
            dismiss { [delete] in if let date { delete(last, date) } }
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
            model.addToWorkout(entry: at.entry, [PlannedExercise(name: name, sets: model.suggestedSets(name, on: at.date))])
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
            // The trash stays, and only the words change.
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
    }
}

/// What is picked, on a button that unfolds the choices under it.
struct ChoicePill<Icon: View>: View {
    let text: String
    let open: Bool
    @ViewBuilder let icon: Icon
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 7) {
                icon
                Text(text).monospacedDigit().rolls(text)
                Image(systemName: "chevron.down").font(.caption.weight(.semibold)).rotationEffect(.degrees(open ? 180 : 0))
            }
        }
        .buttonStyle(ChoiceStyle(on: open, opens: true))
        .accessibilityLabel(text)
    }
}

/// Normal, Maintain and Light under their button, in Edit workout and Edit plan, with a line on what the picked one does.
struct EffortChoices: View {
    let effort: Effort
    let line: String
    let pick: (Effort) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            PillFlow(spacing: 8) {
                ForEach(Effort.allCases, id: \.self) { one in
                    Button { pick(one) } label: { Label(one.title, systemImage: one.symbol) }
                        .buttonStyle(ChoiceStyle(on: one == effort))
                        .accessibilityAddTraits(one == effort ? .isSelected : [])
                }
            }
            Text(line).font(.footnote).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// The day, the place and the places to pick from: a glass capsule, solid while it is open or picked.
struct ChoiceStyle: ButtonStyle {
    let on: Bool
    /// It only opens the choices.
    var opens = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .fontDesign(.rounded)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, 14)
            .frame(minHeight: Theme.tap)
            .contentShape(Capsule())
            .picked(on, in: Capsule())
            .modifier(GlassPress(isPressed: configuration.isPressed))
            .sensoryFeedback(.impact(weight: .light), trigger: configuration.isPressed) { old, new in !old && new && !opens }
    }
}

/// A week to pick a day from, one tap each, with the weeks around it an arrow away. Days with a workout are filled, the
/// one it came from keeps a ring, and those it can't go to are dimmed.
private struct WeekChoice: View {
    let day: DayDate
    let original: DayDate
    let latest: DayDate
    let today: DayDate
    let logged: Set<DayDate>
    let pick: (DayDate) -> Void
    /// The first day of the week on screen.
    @State private var start: DayDate
    @State private var way = PageWay()

    private static let calendar = Calendar.log

    init(day: DayDate, original: DayDate, latest: DayDate, today: DayDate, logged: Set<DayDate>,
         pick: @escaping (DayDate) -> Void) {
        self.day = day
        self.original = original
        self.latest = latest
        self.today = today
        self.logged = logged
        self.pick = pick
        _start = State(initialValue: Self.weekStart(day))
    }

    private static func weekStart(_ day: DayDate) -> DayDate {
        day.adding(days: -((day.weekday(calendar) - calendar.firstWeekday + 7) % 7), calendar)
    }

    var body: some View {
        VStack(spacing: 4) {
            HStack {
                arrow("chevron.left", by: -7).accessibilityLabel("Previous week")
                Spacer(minLength: 8)
                Text(title).font(.headline).fontDesign(.rounded).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .rolls(title, alignment: .center)
                Spacer(minLength: 8)
                arrow("chevron.right", by: 7).accessibilityLabel("Next week")
                    .disabled(start.adding(days: 7) > latest)
            }
            .buttonStyle(.press)
            .font(.body.weight(.semibold))
            .foregroundStyle(Theme.text)
            ZStack {
                week
                    .id(start)
                    .transition(Theme.transition(.turn(way)))
            }
            .holdsPages(way, margin: 10)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        // Seven days share the width, as in the month.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .background(Theme.tile, in: Theme.squircle)
        .sensoryFeedback(.selection, trigger: day)
        // X put it back.
        .onChange(of: day) { _, now in
            let first = Self.weekStart(now)
            if first != start { show(first) }
        }
    }

    private var week: some View {
        HStack(spacing: 4) {
            ForEach(0..<7, id: \.self) { i in dayButton(start.adding(days: i, Self.calendar)) }
        }
    }

    private func dayButton(_ date: DayDate) -> some View {
        let on = date == day
        let open = date <= latest
        let name = date.date().formatted(.dateTime.weekday(.wide).month(.wide).day())
        return Button { pick(date) } label: {
            VStack(spacing: 2) {
                Text(Self.calendar.veryShortStandaloneWeekdaySymbols[date.weekday(Self.calendar) - 1])
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Theme.text)
                Text("\(date.day)")
                    .font(.body.weight(date == today ? .bold : .semibold))
                    .monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .frame(width: 34, height: 34)
                    .picked(on, in: Circle(), off: logged.contains(date) ? Theme.text.opacity(0.2) : Color.clear)
                    .overlay {
                        if date == original, !on {
                            Circle().inset(by: -3).strokeBorder(Theme.text, lineWidth: 2).transition(Theme.grow())
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: Theme.tap)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.press)
        .disabled(!open)
        .opacity(open ? 1 : 0.35)
        .accessibilityLabel(logged.contains(date) ? "\(name), has a workout" : name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func arrow(_ symbol: String, by days: Int) -> some View {
        Button { show(start.adding(days: days, Self.calendar)) } label: {
            Image(systemName: symbol).frame(width: Theme.tap, height: Theme.tap).contentShape(Rectangle())
        }
    }

    private func show(_ first: DayDate) {
        way.forward = first > start
        withAnimation(Theme.motion(Theme.snappy)) { start = first }
    }

    /// "Dec 20 to 26", "Dec 27 to Jan 2".
    private var title: String {
        let end = start.adding(days: 6, Self.calendar)
        let from = Format.shortDay(start, now: end.year == today.year ? DayDate(year: start.year, month: 1, day: 1) : today)
        guard start.month == end.month else { return "\(from) to \(Format.shortDay(end, now: today))" }
        let month = start.date().formatted(.dateTime.month(.abbreviated))
        return "\(month) \(start.day) to \(end.day)" + (end.year == today.year ? "" : ", \(end.year)")
    }
}
