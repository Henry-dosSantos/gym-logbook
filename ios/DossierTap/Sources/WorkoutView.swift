import DossierCore
import SwiftUI

/// The workout: one exercise at a time, the next set already filled in. Most sets are one tap on Log set.
/// Once you have done as many sets as last time, the big button turns into the next exercise.
struct WorkoutView: View {
    @EnvironmentObject private var model: AppModel
    @State private var picking = false
    @State private var wheel: WheelTarget?
    @State private var renaming = false
    @State private var newDay = ""
    @State private var restSheet = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    if model.current != nil {
                        lastTime
                        tiles
                        todaysSets
                    }
                    doneToday
                    if let note = model.note {
                        Text(note)
                            .font(.system(size: 17))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .scrollBounceBehavior(.basedOnSize)

            VStack(spacing: 10) {
                if model.showLightPrompt {
                    lightPrompt
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                actions
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 8)
            .animation(Theme.spring, value: model.showLightPrompt)
        }
        .sheet(isPresented: $picking) {
            ExercisePicker()
                .environmentObject(model)
        }
        .sheet(item: $wheel) { target in
            WheelSheet(target: target)
                .environmentObject(model)
        }
        .sheet(isPresented: $restSheet) {
            RestTimerSheet()
                .environmentObject(model)
        }
        .alert("Rename day", isPresented: $renaming) {
            TextField("Name", text: $newDay)
            Button("Save") {
                let day = newDay.trimmingCharacters(in: .whitespaces)
                if !day.isEmpty { model.rename(day) }
            }
            Button("Cancel", role: .cancel) {}
        }
        .sensoryFeedback(trigger: model.today.setCount) { old, new in
            new > old ? SensoryFeedback.success : SensoryFeedback.impact(weight: .light)
        }
        .sensoryFeedback(.selection, trigger: model.current)
        // A light tick at 3, 2, 1 and a success when the rest is over.
        .sensoryFeedback(.impact(weight: .light), trigger: model.restRemaining) { old, new in
            (1...3).contains(new) && new < old
        }
        .sensoryFeedback(.success, trigger: model.restFinished)
        .sensoryFeedback(.impact(weight: .light), trigger: picking) { _, new in new }
        .sensoryFeedback(.impact(weight: .light), trigger: wheel) { _, new in new != nil }
        // A gentle tap when the "Tough day?" banner springs in.
        .sensoryFeedback(.impact(weight: .light), trigger: model.showLightPrompt) { _, new in new }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Menu {
                    ForEach(Effort.allCases, id: \.self) { effort in
                        Button {
                            withAnimation(Theme.spring) { model.changeEffort(effort) }
                        } label: {
                            if model.todayEffort == effort {
                                Label(effort.title, systemImage: "checkmark")
                            } else {
                                Text(effort.title)
                            }
                        }
                    }
                    Divider()
                    Button {
                        withAnimation(Theme.spring) { model.setApartment(!model.apartment) }
                    } label: {
                        if model.apartment {
                            Label("Apartment", systemImage: "checkmark")
                        } else {
                            Text("Apartment")
                        }
                    }
                    Button("Rename day", systemImage: "pencil") {
                        newDay = model.today.day ?? ""
                        renaming = true
                    }
                } label: {
                    Text(dayLabel)
                        .font(.footnote.weight(.bold))
                        .tracking(1.2)
                        .foregroundStyle(Theme.text)
                        .contentTransition(.interpolate)
                        .animation(Theme.spring, value: dayLabel)
                }
                .accessibilityLabel("Day and effort")

                if model.prefs.restTimer, model.restEnds != nil {
                    restCapsule
                        .transition(.scale(scale: 0.8).combined(with: .opacity))
                } else if let at = model.lastSetAt {
                    Text(at, style: .timer)
                        .font(.footnote.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Theme.text)
                        .transition(.opacity)
                }
            }
            .animation(Theme.spring, value: model.restEnds != nil)

            Button {
                picking = true
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(model.current ?? "Choose exercise")
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                        .minimumScaleFactor(0.6)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Theme.text)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .id(model.current)
            .transition(.push(from: .trailing))
            .accessibilityHint("Choose another exercise")
        }
        .padding(.top, 4)
    }

    /// "PUSH", "PUSH · LIGHT", "PUSH · LIGHT · APT": parts that are the default are left out.
    private var dayLabel: String {
        var parts = [(model.today.day ?? "Workout").uppercased()]
        if model.todayEffort != .full { parts.append(model.todayEffort.title.uppercased()) }
        if model.apartment { parts.append("APT") }
        return parts.joined(separator: " · ")
    }

    /// A small ring and the seconds left; tap for the big timer.
    private var restCapsule: some View {
        Button {
            restSheet = true
        } label: {
            HStack(spacing: 8) {
                RestRing(size: 16, lineWidth: 2.5, track: Theme.text.opacity(0.3))
                Text(RestFormat.clock(model.restRemaining))
                    .font(Theme.number(17))
                    .monospacedDigit()
                    .contentTransition(.numericText(countsDown: true))
            }
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .glassEffect(.regular.interactive(), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Rest timer")
    }

    /// Offered after a set falls well short on a full day: switch the rest of the day to Light.
    private var lightPrompt: some View {
        HStack(spacing: 12) {
            Text("Tough day?")
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .padding(.leading, 10)
            Spacer(minLength: 8)
            Button("Go light") {
                withAnimation(Theme.spring) { model.acceptLight() }
            }
            .buttonStyle(PrimaryButtonStyle(height: 44, fullWidth: false, fontSize: 16))
            Button {
                withAnimation(Theme.spring) { model.dismissLightPrompt() }
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(GlassCircleStyle(size: 44))
            .accessibilityLabel("Dismiss")
        }
        .padding(8)
        .glassEffect(.regular, in: Theme.squircle)
    }

    /// "Set 2" over what the same set was last time, the number to lift against.
    @ViewBuilder
    private var lastTime: some View {
        let setNumber = model.currentSets.count + 1
        VStack(alignment: .leading, spacing: 2) {
            Text("Set \(setNumber)")
                .contentTransition(.numericText(value: Double(setNumber)))
            if let last = model.last {
                if setNumber <= last.sets.count {
                    Text("Last time: \(Format.set(last.sets[setNumber - 1], units: model.prefs.units))")
                } else {
                    Text("Last time: \(Format.setCount(last.sets.count))")
                }
            }
        }
        .font(.system(size: 17, weight: .semibold, design: .rounded).monospacedDigit())
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(Theme.spring, value: setNumber)
    }

    // MARK: Numbers

    private var tiles: some View {
        HStack(spacing: 12) {
            ValueTile(
                label: model.draft.pair ? "\(model.prefs.units) each" : model.prefs.units,
                value: Format.weight(model.draft.weight),
                numeric: model.draft.weight?.value ?? 0,
                labelAction: { withAnimation(Theme.snappy) { model.togglePair() } },
                tap: { wheel = .weight },
                minus: { withAnimation(Theme.snappy) { model.weightDown() } },
                plus: { withAnimation(Theme.snappy) { model.weightUp() } }
            )
            ValueTile(
                label: "reps",
                value: "\(model.draft.reps)",
                numeric: Double(model.draft.reps),
                labelAction: nil,
                tap: { wheel = .reps },
                minus: { withAnimation(Theme.snappy) { model.repsDown() } },
                plus: { withAnimation(Theme.snappy) { model.repsUp() } }
            )
        }
        .sensoryFeedback(.selection, trigger: model.draft)
    }

    // MARK: Sets so far

    @ViewBuilder
    private var todaysSets: some View {
        let sets = model.currentSets
        if !sets.isEmpty {
            HStack(spacing: 8) {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(Array(sets.enumerated()), id: \.offset) { i, set in
                            Text(Format.set(set, units: model.prefs.units))
                                .font(.subheadline.weight(.semibold).monospacedDigit())
                                .padding(.horizontal, 14)
                                .frame(height: 40)
                                .background(Theme.tile, in: Capsule())
                                .transition(.scale(scale: 0.5).combined(with: .opacity))
                                .accessibilityLabel("Set \(i + 1), \(Format.set(set, units: model.prefs.units))")
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .defaultScrollAnchor(.trailing)

                Button {
                    withAnimation(Theme.spring) { model.undo() }
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                }
                .buttonStyle(GlassCircleStyle(size: 40))
                .accessibilityLabel("Undo last set")
            }
        }
    }

    /// The other exercises done today; tap one to go back to it.
    @ViewBuilder
    private var doneToday: some View {
        let others = model.today.exercises.filter { $0.name != model.current }
        if !others.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Today")
                    .font(.footnote.weight(.bold))
                    .padding(.top, 8)
                ForEach(others, id: \.key) { ex in
                    Button {
                        withAnimation(Theme.spring) { model.select(ex.name) }
                    } label: {
                        HStack(alignment: .firstTextBaseline) {
                            Text(ex.name).font(.body.weight(.semibold))
                            Spacer()
                            Text(Format.setCount(ex.sets.count))
                                .font(.subheadline.monospacedDigit())
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 18)
                        .frame(minHeight: 54)
                        .background(Theme.tile, in: Theme.squircleSmall)
                        .contentShape(Theme.squircleSmall)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: Actions

    /// Log set and Next swap places once the exercise has as many sets as last time.
    @ViewBuilder
    private var actions: some View {
        let nextName = model.next.first
        GlassEffectContainer(spacing: 10) {
            VStack(spacing: 10) {
                if model.current == nil {
                    Button {
                        if nextName != nil {
                            withAnimation(Theme.spring) { model.goNext() }
                        } else {
                            picking = true
                        }
                    } label: {
                        Text(nextName.map { "Start \($0)" } ?? "Choose exercise")
                    }
                    .buttonStyle(.primary)
                } else if model.currentDone, let nextName {
                    Button {
                        withAnimation(Theme.spring) { model.goNext() }
                    } label: {
                        HStack(spacing: 10) {
                            Text("Next \(nextName)")
                            Image(systemName: "arrow.right")
                        }
                    }
                    .buttonStyle(.primary)
                    .transition(.blurReplace)

                    Button("One more set") {
                        withAnimation(Theme.spring) { model.logDraft() }
                    }
                    .buttonStyle(.glassSquircle)
                } else {
                    Button {
                        withAnimation(Theme.spring) { model.logDraft() }
                    } label: {
                        Text("Log set")
                    }
                    .buttonStyle(.primary)
                    // A brief settle after each logged set: dips to 0.97, springs back to 1.
                    .phaseAnimator([false, true], trigger: model.today.setCount) { content, dipped in
                        content.scaleEffect(dipped ? 0.97 : 1)
                    } animation: { dipped in
                        dipped ? .easeOut(duration: 0.08) : .spring(duration: 0.35, bounce: 0.5)
                    }
                    .transition(.blurReplace)

                    if let nextName {
                        Button {
                            withAnimation(Theme.spring) { model.goNext() }
                        } label: {
                            Text("Skip to \(nextName)")
                        }
                        .buttonStyle(.glassSquircle)
                    }
                }
            }
        }
        .animation(Theme.spring, value: model.currentDone)
    }
}

// MARK: - Number tile

/// A number with a minus and a plus under it. Holding a button repeats it; tapping the number opens a wheel.
struct ValueTile: View {
    let label: String
    let value: String
    let numeric: Double
    let labelAction: (() -> Void)?
    let tap: () -> Void
    let minus: () -> Void
    let plus: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            Group {
                if let labelAction {
                    Button(action: labelAction) {
                        Text(label)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Switches between one weight and a pair of dumbbells")
                } else {
                    Text(label)
                }
            }
            .font(.footnote.weight(.bold))
            .textCase(.uppercase)
            .foregroundStyle(Theme.text)
            .padding(.top, 14)

            Button(action: tap) {
                Text(value)
                    .font(Theme.number(60))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: numeric))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .frame(maxWidth: .infinity, minHeight: 76)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(label) \(value)")
            .accessibilityHint("Opens a wheel to pick the value")

            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    step("minus", minus)
                    step("plus", plus)
                }
            }
            .padding([.horizontal, .bottom], 10)
        }
        .frame(maxWidth: .infinity)
        .background(Theme.tile, in: Theme.squircleLarge)
    }

    private func step(_ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
        }
        // No press haptic: the draft's selection tick already fires once per value, and holding repeats it.
        .buttonStyle(GlassSquircleStyle(height: 58, radius: Theme.radiusSmall + 6, haptic: nil))
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(symbol == "plus" ? "More" : "Less")
    }
}

// MARK: - Wheel

enum WheelTarget: String, Identifiable {
    case weight, reps
    var id: String { rawValue }
}

/// A wheel for jumping straight to a number, like the Health app's.
struct WheelSheet: View {
    let target: WheelTarget
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var value: Double = 0

    private var values: [Double] {
        switch target {
        case .reps: return (1...100).map(Double.init)
        case .weight:
            let step = model.step > 0 ? model.step : 5
            let count = Int((1000 / step).rounded(.down))
            return [0] + (1...max(1, count)).map { Double($0) * step }
        }
    }

    var body: some View {
        NavigationStack {
            Picker(target == .weight ? "Weight" : "Reps", selection: $value) {
                ForEach(values, id: \.self) { v in
                    Text(target == .weight && v == 0 ? "Bodyweight" : jsNumber(v))
                        .font(Theme.number(28))
                        .tag(v)
                }
            }
            .pickerStyle(.wheel)
            .navigationTitle(target == .weight ? "Weight" : "Reps")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") {
                        save()
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.height(320)])
        .onAppear { value = nearest(start) }
    }

    private var start: Double {
        switch target {
        case .reps: return Double(model.draft.reps)
        case .weight: return model.draft.weight?.value ?? (model.draft.weight == .max ? 1000 : 0)
        }
    }

    private func nearest(_ x: Double) -> Double {
        values.min(by: { abs($0 - x) < abs($1 - x) }) ?? 0
    }

    private func save() {
        withAnimation(Theme.snappy) {
            switch target {
            case .reps: model.draft.reps = Int(value)
            case .weight: model.draft.weight = value == 0 ? nil : .number(value)
            }
        }
    }
}

// MARK: - Note

/// One note for the workout, kept in the log as a "Note: ..." line.
struct NoteSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            TextEditor(text: $text)
                .font(.system(size: 17))
                .focused($focused)
                .scrollContentBackground(.hidden)
                .padding(12)
                .background(Theme.tile, in: Theme.squircle)
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
                .navigationTitle("Note")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done", systemImage: "checkmark") {
                            withAnimation(Theme.spring) { model.saveNote(text) }
                            dismiss()
                        }
                    }
                }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .onAppear {
            text = model.note ?? ""
            focused = true
        }
    }
}
