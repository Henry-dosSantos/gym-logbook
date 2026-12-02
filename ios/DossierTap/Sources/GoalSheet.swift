import DossierCore
import SwiftUI

/// Set, change or remove the goal for one exercise: a weight and reps on two wheels, and a date.
struct GoalSheet: View {
    let key: String
    let name: String
    /// The latest session's point, to start the wheels from.
    let latest: ProgressPoint?

    @EnvironmentObject private var model: AppModel
    @ObservedObject private var goals = GoalStore.shared
    @Environment(\.dismiss) private var dismiss

    @State private var weightIndex = 0
    @State private var reps = 5
    @State private var date = Date()
    @State private var loaded = false

    private var step: Double { max(0.5, weightStep(model.doc, model.settings, name)) }
    private var maxIndex: Int { Int((1000 / step).rounded(.down)) }
    private var weight: Double { Double(weightIndex) * step }
    private var existing: Goal? { goals.goals[key] }
    private var tomorrow: Date {
        Calendar.current.startOfDay(for: Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date())
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    HStack(spacing: 0) {
                        Picker("Weight", selection: $weightIndex) {
                            ForEach(0...maxIndex, id: \.self) { i in
                                Text(jsNumber(Double(i) * step)).tag(i)
                            }
                        }
                        .pickerStyle(.wheel)
                        Picker("Reps", selection: $reps) {
                            ForEach(1...20, id: \.self) { Text("\($0)").tag($0) }
                        }
                        .pickerStyle(.wheel)
                    }
                    .frame(height: 150)

                    Text(summary)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentTransition(.numericText())

                    DatePicker("Date", selection: $date, in: tomorrow..., displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .labelsHidden()
                        .tint(Theme.text)

                    if existing != nil {
                        Button("Remove goal", role: .destructive) {
                            GoalStore.shared.remove(for: key)
                            dismiss()
                        }
                        .buttonStyle(.glassSquircle)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
            }
            .background(Theme.background)
            .navigationTitle("Goal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", systemImage: "checkmark") { save() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear(perform: load)
    }

    private var current: Goal { Goal(weight: weight, reps: reps, date: date) }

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
        let steps = step
        if let goal = existing {
            weightIndex = min(maxIndex, max(0, Int((goal.weight / steps).rounded())))
            reps = min(20, max(1, goal.reps))
            date = max(goal.date, tomorrow)
        } else {
            let w = latest?.best.weight?.value ?? 0
            weightIndex = min(maxIndex, Int((w / steps).rounded(.down)) + 1)
            reps = min(20, max(1, latest?.best.reps ?? 5))
            date = Calendar.current.date(byAdding: .weekOfYear, value: 12, to: tomorrow) ?? tomorrow
        }
    }

    private func save() {
        GoalStore.shared.set(current, for: key)
        Haptics.success()
        dismiss()
    }
}
