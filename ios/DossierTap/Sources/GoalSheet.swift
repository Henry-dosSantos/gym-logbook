import DossierCore
import SwiftUI

/// Set, change or remove the goal for one exercise: a weight and reps typed on the number pad, and a date.
struct GoalSheet: View {
    let key: String
    let name: String
    /// The latest session's point, to start the wheels from.
    let latest: ProgressPoint?

    @EnvironmentObject private var model: AppModel
    @ObservedObject private var goals = GoalStore.shared
    @Environment(\.dismiss) private var dismiss

    @State private var weightText = ""
    @State private var repsText = ""
    /// Where the fields start (worked out once on appear).
    @State private var startWeight = 0.0
    @State private var startReps = 5
    @State private var date = Date()
    @State private var loaded = false
    @State private var confirmingRemove = false
    @FocusState private var field: Field?

    private enum Field { case weight, reps }

    /// 5 lb or 2.5 kg, the same step as the workout's − and +.
    private var step: Double { model.step }
    /// What is typed, or where it started when the field is empty or unusable.
    private var weight: Double {
        if case let .some(.some(.number(w))) = NumberField.typedWeight(weightText), w > 0 { return w }
        return startWeight
    }
    private var reps: Int { NumberField.typedReps(repsText).map { min($0, 20) } ?? startReps }
    private var existing: Goal? { goals.goals[key] }
    private var tomorrow: Date {
        Calendar.current.startOfDay(for: Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date())
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    HStack(spacing: Theme.group) {
                        box(model.prefs.units, focus: .weight) {
                            NumberField(label: "Goal weight", text: $weightText, start: jsNumber(startWeight),
                                        onSubmit: { field = .reps })
                                .focused($field, equals: .weight)
                        }
                        box("reps", focus: .reps) {
                            NumberField(label: "Goal reps", text: $repsText, start: "\(startReps)", decimal: false,
                                        onSubmit: { field = nil })
                                .focused($field, equals: .reps)
                        }
                    }

                    Text(summary)
                        .font(.headline)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentTransition(.numericText())

                    DatePicker("Date", selection: $date, in: tomorrow..., displayedComponents: .date)
                        .datePickerStyle(.graphical)

                    if existing != nil {
                        Button("Remove goal", role: .destructive) {
                            confirmingRemove = true
                        }
                        .buttonStyle(.glass)
                        .confirmationDialog("Remove this goal?", isPresented: $confirmingRemove,
                                            titleVisibility: .visible) {
                            Button("Remove goal", role: .destructive) {
                                GoalStore.shared.remove(for: key)
                                dismiss()
                            }
                            Button("Cancel", role: .cancel) {}
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
            }
            .navigationTitle("Goal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", systemImage: "checkmark") { save() }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button(field == .weight ? "Next" : "Done") {
                        field = field == .weight ? .reps : nil
                    }
                    .font(.headline)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationSizing(.form)
        .onAppear(perform: load)
    }

    private var current: Goal { Goal(weight: weight, reps: reps, date: date) }

    /// A tile with a small label over the number; tapping anywhere in it focuses the number.
    private func box(_ label: String, focus: Field, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(label)
                .font(.footnote.weight(.bold))
                .textCase(.uppercase)
                .accessibilityHidden(true)
            content()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .background(Theme.tile, in: Theme.squircleSmall)
        .contentShape(Theme.squircleSmall)
        .onTapGesture { field = focus }
    }

    /// "315 lb for 3 reps by May 1 ≈ 333 lb est. 1RM".
    private var summary: String {
        let units = model.prefs.units
        let set = Format.set(SetInput(weight: .number(weight), reps: reps), units: units)
        let day = date.formatted(.dateTime.month(.abbreviated).day())
        return "\(set) by \(day) ≈ \(jsNumber(current.oneRm.rounded())) \(units) est. 1RM"
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let goal = existing {
            startWeight = goal.weight
            startReps = min(20, max(1, goal.reps))
            date = max(goal.date, tomorrow)
        } else {
            // One step above the latest best set, on the step grid.
            let w = latest?.best.weight?.value ?? 0
            startWeight = ((w / step).rounded(.down) + 1) * step
            startReps = min(20, max(1, latest?.best.reps ?? 5))
            date = Calendar.current.date(byAdding: .weekOfYear, value: 12, to: tomorrow) ?? tomorrow
        }
    }

    private func save() {
        GoalStore.shared.set(current, for: key)
        Haptics.success()
        dismiss()
    }
}
