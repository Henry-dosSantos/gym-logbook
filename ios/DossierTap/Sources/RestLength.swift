import DossierCore
import SwiftUI

// The rest of one exercise: the card a held exercise opens in the workout, and Settings > Rest timer > Rest for each
// exercise. An exercise without its own goes by the rest in Settings, longer for a main lift (`ExerciseRest.usual`).

/// "Rest" from the menu of an exercise in the workout. Saved by Done; a rest already running stays as it is.
struct RestLengthCard: View {
    @CloseCard private var dismiss
    let name: String
    let usual: Int
    let onSave: (Int) -> Void
    @State private var seconds: Int

    init(name: String, seconds: Int, usual: Int, onSave: @escaping (Int) -> Void) {
        self.name = name
        self.usual = usual
        self.onSave = onSave
        _seconds = State(initialValue: seconds)
    }

    var body: some View {
        SheetCard(title: "Rest", onCancel: { dismiss() }, onConfirm: {
            dismiss { [seconds] in onSave(seconds) }
        }) {
            VStack(alignment: .leading, spacing: Theme.group) {
                Text(properName(name))
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                RestLengthStepper(seconds: $seconds, usual: usual)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// − and + in quarter minutes, and the way back to the usual rest.
private struct RestLengthStepper: View {
    @Binding var seconds: Int
    let usual: Int

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.group) {
            StepperRow(title: "After each set", value: RestFormat.clock(seconds),
                       canDecrease: { seconds > ExerciseRest.range.lowerBound },
                       canIncrease: { seconds < ExerciseRest.range.upperBound },
                       decrease: { seconds = ExerciseRest.stepped(seconds, up: false) },
                       increase: { seconds = ExerciseRest.stepped(seconds, up: true) })
            if seconds != usual {
                Button("Use the usual \(RestFormat.clock(usual))") { seconds = usual }
                    .buttonStyle(GlassCapsuleStyle(fullWidth: true)).felt()
                    .accessibilityLabel("Use the usual \(RestFormat.spoken(usual))")
                    .transition(Theme.unfold)
            }
        }
        .animation(Theme.quick, value: seconds)
    }
}

/// Settings > Rest timer > Rest for each exercise: every lift in the log with its rest. Tap one to change it in place.
struct RestLengthList: View {
    @EnvironmentObject private var model: AppModel
    @State private var open: String?
    @State private var search = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let names = model.allNames.filter {
            cardioSpec($0) == nil && (search.isEmpty || $0.localizedCaseInsensitiveContains(search))
        }
        VStack(alignment: .leading, spacing: Theme.group) {
            Text("Main lifts start at \(RestFormat.clock(model.prefs.restSeconds + ExerciseRest.mainExtra)), smaller lifts at \(RestFormat.clock(model.prefs.restSeconds)).")
                .font(.subheadline)
                .monospacedDigit()
            HStack {
                Image(systemName: "magnifyingglass").fontWeight(.semibold)
                TextField("Search exercises", text: $search).autocorrectionDisabled()
                if !search.isEmpty {
                    ClearButton(text: $search)
                }
            }
            .padding(.horizontal, Theme.inset).frame(minHeight: Theme.tap).background(Theme.tile, in: Capsule())
            LazyVStack(spacing: 8) {
                ForEach(names, id: \.self) { row($0) }
            }
            .clipped()
            if names.isEmpty {
                Group {
                    if search.isEmpty {
                        NothingHere(symbol: "dumbbell", title: "No exercises yet", words: "Log one and it shows up here.")
                    } else {
                        NothingHere.search(search)
                    }
                }
                .slidesOver(gap: Theme.group)
            }
        }
        .animation(reduceMotion ? nil : Theme.snappy, value: search)
    }

    private func row(_ name: String) -> some View {
        let isOpen = open == model.key(name)
        return VStack(spacing: 0) {
            Button {
                withAnimation(reduceMotion ? nil : Theme.snappy) { open = isOpen ? nil : model.key(name) }
            } label: {
                HStack {
                    Text(name).font(.body.weight(.medium)).multilineTextAlignment(.leading)
                    Spacer(minLength: 8)
                    Text(RestFormat.clock(model.workingRest(name)))
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .contentTransition(.digits(RestFormat.clock(model.workingRest(name))))
                }
                .padding(.vertical, 8)
                .frame(minHeight: Theme.row)
                .contentShape(Rectangle())
            }
            .buttonStyle(.row)
            .accessibilityHint(isOpen ? "Hide" : "Change the rest")
            if isOpen {
                // Saved once the number stands still: a hold on + saved the settings at every step.
                SettledValue(value: model.workingRest(name),
                             save: { seconds in withAnimation(Theme.quick) { model.setRest(name, seconds) } }) { seconds in
                    RestLengthStepper(seconds: seconds, usual: model.usualRest(name))
                }
                .padding(.bottom, 12)
                .transition(Theme.unfold)
            }
        }
        .padding(.horizontal, Theme.inset)
        .lightsRows(in: Theme.squircle)
        .background(Theme.tile, in: Theme.squircle)
        .unfolds(in: Theme.squircle)
        .slidesOver(gap: 8)
    }
}
