import DossierCore
import SwiftUI

/// The workout: one exercise at a time, the next set already filled in. Most sets are one tap on Log set.
/// Once you have done as many sets as last time, the big button turns into the next exercise.
struct WorkoutView: View {
    @EnvironmentObject private var model: AppModel
    /// Finish was tapped: the root shows the summary (this view goes away once the workout is finished).
    let onFinish: () -> Void

    @State private var picking = false
    @State private var wheel: WheelTarget?
    @State private var renaming = false
    @State private var newDay = ""
    @State private var restSheet = false
    @State private var noteSheet = false

    var body: some View {
        content
            // Start the iCloud Drive mirror (once; it does nothing without the iCloud capability).
            .task { await CloudSync.shared.attach(model) }
    }

    @ViewBuilder
    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.section) {
                header
                if model.current != nil {
                    lastTime
                    tiles
                    todaysSets
                }
                doneToday
                if let note = model.note {
                    Text(note)
                        .font(.body)
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.tile, in: Theme.squircleSmall)
                }
            }
            .padding(.horizontal, Theme.margin)
            .padding(.top, 8)
            .padding(.bottom, Theme.section)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: Theme.group) {
                if model.showLightPrompt {
                    lightPrompt
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                actions
            }
            .padding(.horizontal, Theme.margin)
            .padding(.bottom, 8)
            .animation(Theme.spring, value: model.showLightPrompt)
        }
        .navigationTitle(titleText)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarTitleMenu { dayMenu }
        .toolbar {
            if model.prefs.restTimer, model.restEnds != nil {
                ToolbarItem(placement: .topBarLeading) { restCapsule }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Note", systemImage: "note.text") { noteSheet = true }
                    .symbolVariant(model.note == nil ? .none : .fill)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Finish") {
                    model.finish()
                    onFinish()
                }
                .fontWeight(.semibold)
            }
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
        .sheet(isPresented: $noteSheet) {
            NoteSheet()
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
        .sensoryFeedback(.impact(weight: .light), trigger: noteSheet) { _, new in new }
        // A gentle tap when the "Tough day?" banner springs in.
        .sensoryFeedback(.impact(weight: .light), trigger: model.showLightPrompt) { _, new in new }
    }

    // MARK: Navigation

    /// "Push", "Push \u{00B7} Light", "Push \u{00B7} Light \u{00B7} Apartment": parts that are the default are left out.
    private var titleText: String {
        var parts = [model.today.day ?? "Workout"]
        if model.todayEffort != .full { parts.append(model.todayEffort.title) }
        if model.apartment { parts.append("Apartment") }
        return parts.joined(separator: " \u{00B7} ")
    }

    /// Tap the title: effort, Apartment, rename.
    @ViewBuilder
    private var dayMenu: some View {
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
    }

    /// A small ring and the seconds left; tap for the big timer. The toolbar gives it its glass.
    private var restCapsule: some View {
        Button {
            restSheet = true
        } label: {
            HStack(spacing: 8) {
                RestRing(size: 16, lineWidth: 2.5, track: Theme.text.opacity(0.3))
                Text(RestFormat.clock(model.restRemaining))
                    .font(.subheadline.weight(.semibold))
                    .fontDesign(.rounded)
                    .monospacedDigit()
                    .contentTransition(.numericText(countsDown: true))
            }
            .foregroundStyle(Theme.text)
        }
        .accessibilityLabel("Rest timer")
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                picking = true
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(model.current ?? "Choose exercise")
                        .font(.largeTitle.bold())
                        .fontDesign(.rounded)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                        .minimumScaleFactor(0.6)
                    Image(systemName: "chevron.down")
                        .font(.headline)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.fluid)
            .id(model.current)
            .transition(.push(from: .trailing))
            .accessibilityHint("Choose another exercise")

            if model.current != nil {
                Text(setLine)
                    .font(.headline)
                    .contentTransition(.numericText(value: Double(model.currentSets.count)))
                    .animation(Theme.spring, value: model.currentSets.count)
                if let cue = model.cueText {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "quote.opening")
                        Text(cue)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .id(cue)
                    .transition(.opacity.combined(with: .move(edge: .trailing)))
                    .padding(.top, 4)
                }
            }
        }
        .animation(Theme.spring, value: model.cueText)
    }

    /// "Set 2 of 3", or "3 sets done" once there are as many as last time.
    private var setLine: String {
        if model.currentDone { return "\(Format.setCount(model.currentSets.count)) done" }
        return "Set \(model.currentSets.count + 1) of \(model.target)"
    }

    /// Offered after a set falls well short on a full day: switch the rest of the day to Light.
    private var lightPrompt: some View {
        HStack(spacing: Theme.group) {
            Text("Tough day?")
                .font(.headline)
                .padding(.leading, 8)
            Spacer(minLength: 8)
            Button("Go light") {
                withAnimation(Theme.spring) { model.acceptLight() }
            }
            .buttonStyle(.glassCapsule)
            Button {
                withAnimation(Theme.spring) { model.dismissLightPrompt() }
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(GlassCircleStyle())
            .accessibilityLabel("Dismiss")
        }
        .padding(8)
        .background(Theme.tile, in: Theme.squircle)
    }

    /// What the same set was last time, the number to lift against.
    @ViewBuilder
    private var lastTime: some View {
        if let last = model.last {
            let setNumber = model.currentSets.count + 1
            let text = setNumber <= last.sets.count
                ? Format.set(last.sets[setNumber - 1], units: model.prefs.units)
                : Format.setCount(last.sets.count)
            HStack(spacing: 8) {
                Image(systemName: "clock.arrow.circlepath")
                    .accessibilityHidden(true)
                Text("Last time \(text)")
                    .monospacedDigit()
            }
            .font(.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity, alignment: .leading)
            .animation(Theme.spring, value: setNumber)
        }
    }

    // MARK: Numbers

    private var tiles: some View {
        HStack(spacing: Theme.group) {
            ValueTile(
                label: model.draft.pair ? "\(model.prefs.units) each" : model.prefs.units,
                value: Format.weight(model.draft.weight),
                numeric: model.draft.weight?.value ?? 0,
                labelAction: { withAnimation(Theme.snappy) { model.togglePair() } },
                tap: { wheel = .weight },
                minus: { withAnimation(Theme.snappy) { model.weightDown() } },
                plus: { withAnimation(Theme.snappy) { model.weightUp() } },
                noun: "weight",
                spoken: spokenWeight
            )
            ValueTile(
                label: "reps",
                value: "\(model.draft.reps)",
                numeric: Double(model.draft.reps),
                labelAction: nil,
                tap: { wheel = .reps },
                minus: { withAnimation(Theme.snappy) { model.repsDown() } },
                plus: { withAnimation(Theme.snappy) { model.repsUp() } },
                noun: "reps",
                spoken: model.draft.reps == 1 ? "1 rep" : "\(model.draft.reps) reps"
            )
        }
        .sensoryFeedback(.selection, trigger: model.draft)
    }

    /// "135 lb", "60 lb each", "Max", "Bodyweight": the weight tile's value for VoiceOver.
    private var spokenWeight: String {
        switch model.draft.weight {
        case nil: return "Bodyweight"
        case .max: return "Max"
        case let .number(n): return "\(jsNumber(n)) \(model.prefs.units)\(model.draft.pair ? " each" : "")"
        }
    }

    // MARK: Sets so far

    @ViewBuilder
    private var todaysSets: some View {
        let sets = model.currentSets
        if !sets.isEmpty {
            VStack(alignment: .leading, spacing: Theme.group) {
                HStack {
                    Text("Sets").font(.headline)
                    Spacer()
                    Button {
                        withAnimation(Theme.spring) { model.undo() }
                    } label: {
                        Image(systemName: "arrow.uturn.backward")
                    }
                    .buttonStyle(GlassCircleStyle())
                    .accessibilityLabel("Undo last set")
                }
                SetRows(sets: sets, units: model.prefs.units)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.tile, in: Theme.squircle)
        }
    }

    /// The other exercises done today; tap one to go back to it.
    @ViewBuilder
    private var doneToday: some View {
        let others = model.today.exercises.filter { $0.name != model.current }
        if !others.isEmpty {
            VStack(alignment: .leading, spacing: Theme.group) {
                Text("Today")
                    .font(.headline)
                ForEach(others, id: \.key) { ex in
                    Button {
                        withAnimation(Theme.spring) { model.select(ex.name) }
                    } label: {
                        HStack(alignment: .firstTextBaseline) {
                            Text(ex.name).font(.body.weight(.semibold))
                            Spacer()
                            Text(Format.setCount(ex.sets.count))
                                .font(.body)
                                .monospacedDigit()
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 16)
                        .frame(minHeight: 54)
                        .background(Theme.tile, in: Theme.squircleSmall)
                        .contentShape(Theme.squircleSmall)
                    }
                    .buttonStyle(.fluid)
                }
            }
        }
    }

    // MARK: Actions

    /// Log set and Next swap places once the exercise has as many sets as last time. One dominant button; the
    /// small glass capsule under it is the alternative.
    @ViewBuilder
    private var actions: some View {
        let nextName = model.next.first
        GlassEffectContainer(spacing: Theme.group) {
            VStack(spacing: Theme.group) {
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
                    .buttonStyle(PrimaryButtonStyle(height: 60, radius: 22))
                } else if model.currentDone, let nextName {
                    Button {
                        withAnimation(Theme.spring) { model.goNext() }
                    } label: {
                        Text("Next: \(nextName)")
                    }
                    .buttonStyle(PrimaryButtonStyle(height: 60, radius: 22))
                    .transition(.blurReplace)

                    Button("One more set") {
                        withAnimation(Theme.spring) { model.logDraft() }
                    }
                    .buttonStyle(.glassCapsule)
                } else {
                    Button {
                        withAnimation(Theme.spring) { model.logDraft() }
                    } label: {
                        Text("Log set")
                    }
                    .buttonStyle(PrimaryButtonStyle(height: 60, radius: 22))
                    .transition(.blurReplace)

                    if let nextName {
                        Button {
                            withAnimation(Theme.spring) { model.goNext() }
                        } label: {
                            Text("Skip to \(nextName)")
                        }
                        .buttonStyle(.glassCapsule)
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
    /// "weight" or "reps", for the stepper labels: "Increase weight".
    var noun = "value"
    /// The value as VoiceOver says it ("135 lb"); the plain value when nil.
    var spoken: String?

    /// The giant number scales with Dynamic Type.
    @ScaledMetric(relativeTo: .largeTitle) private var numberSize: CGFloat = 60
    @ScaledMetric(relativeTo: .largeTitle) private var numberHeight: CGFloat = 76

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
            .frame(minHeight: Theme.tap)
            .padding(.top, 4)

            Button(action: tap) {
                Text(value)
                    .font(Theme.number(numberSize))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: numeric))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .frame(maxWidth: .infinity, minHeight: numberHeight)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.fluid)
            // Swipe up and down to change it; double tap opens the wheel.
            .accessibilityLabel(noun.capitalized)
            .accessibilityValue(spoken ?? value)
            .accessibilityHint("Opens a wheel to pick the value")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: plus()
                case .decrement: minus()
                @unknown default: break
                }
            }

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
        .accessibilityLabel("\(symbol == "plus" ? "Increase" : "Decrease") \(noun)")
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
                        .font(.title2.bold())
                        .fontDesign(.rounded)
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
                .font(.body)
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
