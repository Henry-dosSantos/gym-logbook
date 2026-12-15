import DossierCore
import SwiftUI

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
    var id: String { "\(date.logText)-\(mode)" }
}

/// Build a day: its day type, then exercises in order, each with its sets. An added exercise starts with the sets
/// the workout screen would offer, so most days need only a tap or two. Tap a set to change it, move or remove an
/// exercise from its menu. Nothing is written until the button at the bottom.
struct DayEditor: View {
    let target: DayEditorTarget
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var dayName = ""
    @State private var exercises: [PlannedExercise] = []
    @State private var picking = false
    @State private var editingSet: EditorSet?
    @State private var loaded = false

    private struct EditorSet: Identifiable {
        let exercise: Int
        let index: Int
        let set: SetInput
        var id: String { "\(exercise)-\(index)" }
    }

    private var canSave: Bool { exercises.contains { !$0.sets.isEmpty } }

    private var title: String {
        let date = target.date.date().formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        switch target.mode {
        case .plan: return "Plan \(date)"
        case .past: return "Log \(date)"
        case .addTo: return "Add to \(date)"
        }
    }

    private var saveLabel: String {
        switch target.mode {
        case .plan: return "Save plan"
        case .past: return "Save workout"
        case .addTo: return "Add to workout"
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.section) {
                    if !addsToWorkout { dayField }
                    ForEach(Array(exercises.enumerated()), id: \.offset) { i, ex in
                        exerciseCard(i, ex)
                    }
                    Button("Add exercise", systemImage: "plus") { picking = true }
                        .buttonStyle(.glassSquircle)
                }
                .padding(.horizontal, Theme.margin)
                .padding(.top, 8)
                .padding(.bottom, Theme.section)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) {
                // Only once there is something to save: no dimmed button.
                if canSave {
                    Button(saveLabel, action: save)
                        .buttonStyle(.primary)
                        .padding(.horizontal, Theme.margin)
                        .padding(.bottom, 8)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(Theme.spring, value: canSave)
            .background(Theme.background)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                }
            }
            .fullScreenCover(isPresented: $picking) {
                ExercisePicker(onPick: add)
                    .environmentObject(model)
            }
            .sheet(item: $editingSet) { edit in
                SetEditSheet(index: edit.index, original: edit.set,
                             allowsBodyweight: bodyweightPossible(model.doc, model.settings,
                                                                  exercises[edit.exercise].name)) { set in
                    update(edit.exercise, edit.index, set)
                }
                .environmentObject(model)
            }
            .sensoryFeedback(.selection, trigger: exercises.count)
        }
        .presentationDetents([.large])
        .presentationSizing(.form)
        .onAppear {
            guard !loaded else { return }
            loaded = true
            dayName = target.start.dayName
            exercises = target.start.exercises
        }
    }

    private var addsToWorkout: Bool {
        if case .addTo = target.mode { return true }
        return false
    }

    // MARK: Day type

    /// The day type: typed, or one of the usual ones picked from the row under it. Picking one with no exercises
    /// yet fills in that day's usual workout.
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
            if !model.choices.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    GlassEffectContainer(spacing: 8) {
                        HStack(spacing: 8) {
                            ForEach(model.choices, id: \.key) { choice in
                                let on = normalizeDay(dayName).key == choice.key
                                Button(choice.name) { pickDay(choice.name) }
                                    .font(.subheadline.weight(.semibold))
                                    .fontDesign(.rounded)
                                    .foregroundStyle(on ? Theme.onText : Theme.text)
                                    .padding(.horizontal, 16)
                                    .frame(minHeight: Theme.tap)
                                    .glassEffect(.choice(selected: on), in: Capsule())
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
                .scrollClipDisabled()
            }
        }
    }

    private func pickDay(_ name: String) {
        withAnimation(Theme.spring) {
            dayName = name
            if exercises.isEmpty {
                exercises = model.suggestedPlan(name, on: target.date).exercises
            }
        }
    }

    // MARK: Exercises

    private func exerciseCard(_ i: Int, _ ex: PlannedExercise) -> some View {
        VStack(alignment: .leading, spacing: Theme.group) {
            HStack(alignment: .firstTextBaseline) {
                Text(properName(ex.name)).font(.headline)
                Spacer(minLength: 8)
                Menu {
                    if i > 0 {
                        Button("Move up", systemImage: "arrow.up") { move(i, by: -1) }
                    }
                    if i < exercises.count - 1 {
                        Button("Move down", systemImage: "arrow.down") { move(i, by: 1) }
                    }
                    Button("Remove", systemImage: "trash", role: .destructive) {
                        withAnimation(Theme.spring) { _ = exercises.remove(at: i) }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.body.weight(.semibold))
                        .frame(width: Theme.tap, height: Theme.tap)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Options for \(properName(ex.name))")
            }
            if ex.sets.isEmpty {
                Text("No sets yet.").font(.body)
            } else {
                SetRows(sets: ex.sets, units: model.prefs.units) { s in
                    editingSet = EditorSet(exercise: i, index: s, set: ex.sets[s])
                }
            }
            Button("Add set", systemImage: "plus") { addSet(i) }
                .buttonStyle(.glassCapsule)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.tile, in: Theme.squircle)
    }

    private func add(_ name: String) {
        let k = model.key(name)
        guard !exercises.contains(where: { model.key($0.name) == k }) else { return }
        withAnimation(Theme.spring) {
            exercises.append(PlannedExercise(name: name, sets: model.suggestedSets(name)))
        }
    }

    /// Another set like the last one (or the suggested first set when there is none).
    private func addSet(_ i: Int) {
        let next = exercises[i].sets.last ?? model.suggestedSets(exercises[i].name).first
            ?? SetInput(weight: nil, reps: 8)
        withAnimation(Theme.spring) { exercises[i].sets.append(next) }
    }

    private func update(_ i: Int, _ index: Int, _ set: SetInput?) {
        guard exercises.indices.contains(i), exercises[i].sets.indices.contains(index) else { return }
        if let set { exercises[i].sets[index] = set } else { exercises[i].sets.remove(at: index) }
    }

    private func move(_ i: Int, by: Int) {
        let j = i + by
        guard exercises.indices.contains(j) else { return }
        withAnimation(Theme.spring) { exercises.swapAt(i, j) }
    }

    private func save() {
        let kept = exercises.filter { !$0.sets.isEmpty }
        let name = dayName.trimmingCharacters(in: .whitespacesAndNewlines)
        switch target.mode {
        case .plan:
            model.savePlan(PlannedWorkout(date: target.date, dayName: name.isEmpty ? "Workout" : name, exercises: kept))
        case .past:
            model.logPastWorkout(on: target.date, dayName: name, kept)
        case let .addTo(entry):
            model.addToWorkout(entry: entry, kept)
        }
        dismiss()
    }
}
