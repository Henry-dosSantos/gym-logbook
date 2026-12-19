import SwiftUI

// The app's own controls, used instead of the stock switch, segmented picker and stepper so every screen looks like
// Dossier rather than a Settings clone. All of them are black and white glass, like the rest of the app.

// MARK: - Switch

/// A switch in the app's style. On: a solid white track with a black knob, so it never reads as "all white" the way
/// the stock switch does when tinted the text colour. Off: a dark track with a grey knob.
struct DossierToggleStyle: ToggleStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        Button {
            withAnimation(reduceMotion ? nil : Theme.snappy) { configuration.isOn.toggle() }
        } label: {
            HStack(spacing: Theme.group) {
                configuration.label
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Capsule()
                    .fill(configuration.isOn ? Theme.text : Color(uiColor: .tertiarySystemFill))
                    .frame(width: 52, height: 32)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle()
                            .fill(configuration.isOn ? Theme.onText : Color(uiColor: .systemGray))
                            .padding(3)
                    }
            }
            .frame(minHeight: Theme.tap)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: configuration.isOn)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
        }
    }
}

extension ToggleStyle where Self == DossierToggleStyle {
    static var dossier: DossierToggleStyle { DossierToggleStyle() }
}

// MARK: - Choice bar

/// A row of glass capsules, one selected: the app's segmented control.
struct ChoiceBar<Value: Hashable>: View {
    /// Each choice's label and value.
    let options: [(String, Value)]
    @Binding var selection: Value
    /// An icon before each label, or nil for text only.
    var symbol: ((Value) -> String)? = nil

    var body: some View {
        GlassEffectContainer(spacing: 6) {
            HStack(spacing: 6) {
                ForEach(options.indices, id: \.self) { i in
                    let (label, value) = options[i]
                    let on = value == selection
                    Button {
                        withAnimation(Theme.snappy) { selection = value }
                    } label: {
                        HStack(spacing: 5) {
                            if let symbol { Image(systemName: symbol(value)).imageScale(.small) }
                            Text(label)
                        }
                            .font(.subheadline.weight(.semibold))
                            .fontDesign(.rounded)
                            .foregroundStyle(on ? Theme.onText : Theme.text)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .contentShape(Capsule())
                            .glassEffect(.choice(selected: on), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
        .sensoryFeedback(.selection, trigger: selection)
    }
}

// MARK: - Stepper

/// The − / + of every stepper: the same big glass squircle as the weight and reps tiles' buttons, so each one
/// has a visible edge and an easy target (64 by 52).
struct StepButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        GlassSquircleStyle(height: 52, radius: Theme.radiusSmall + 2).makeBody(configuration: configuration)
            .font(.title3.weight(.semibold))
            .frame(width: 64)
    }
}

/// A label, its value, and big − / + glass buttons: the app's stepper.
struct StepperRow: View {
    let title: String
    let value: String
    let canDecrease: Bool
    let canIncrease: Bool
    let decrease: () -> Void
    let increase: () -> Void
    /// Steps taken by the current hold-and-drag, so the value follows the finger back to where it started.
    @State private var applied = 0

    private func follow(_ steps: Int) {
        while applied < steps, canIncrease { increase(); applied += 1; if !canIncrease { break } }
        while applied > steps, canDecrease { decrease(); applied -= 1; if !canDecrease { break } }
    }

    var body: some View {
        HStack(spacing: Theme.group) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.semibold))
                Text(value)
                    .font(.title3.bold())
                    .fontDesign(.rounded)
                    .contentTransition(.numericText())
                    .monospacedDigit()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            // Hold the value, then drag up or down to step through it.
            .dragAdjust(begin: { applied = 0; return true }, apply: follow)
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Button(action: decrease) { Image(systemName: "minus") }
                        .buttonStyle(StepButtonStyle())
                        .disabled(!canDecrease)
                        .holdToRepeat { if canDecrease { decrease() } }
                        .accessibilityLabel("Less")
                    Button(action: increase) { Image(systemName: "plus") }
                        .buttonStyle(StepButtonStyle())
                        .disabled(!canIncrease)
                        .holdToRepeat { if canIncrease { increase() } }
                        .accessibilityLabel("More")
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(value)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: if canIncrease { increase() }
            case .decrement: if canDecrease { decrease() }
            @unknown default: break
            }
        }
    }
}

// MARK: - Settings card

/// One settings group: a title, its controls on a tile, and a plain-words line under it saying what it does.
struct SettingsCard<Content: View>: View {
    let title: String
    var explain: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.headline)
                .padding(.horizontal, 4)
            VStack(alignment: .leading, spacing: Theme.group) {
                content
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.tile, in: Theme.squircle)
            if let explain {
                Text(explain)
                    .font(.footnote)
                    .foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
        }
    }
}

/// A tappable row inside a settings card: icon, title and an optional one-line detail. No chevron: rows are
/// taken to be tappable.
struct SettingsRowLabel: View {
    let title: String
    let systemImage: String
    var detail: String?

    var body: some View {
        HStack(spacing: Theme.group) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.semibold))
                if let detail {
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(Theme.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(Theme.text)
        .frame(minHeight: Theme.tap)
        .contentShape(Rectangle())
    }
}
