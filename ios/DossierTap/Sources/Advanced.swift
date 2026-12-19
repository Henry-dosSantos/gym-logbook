import DossierCore
import SwiftUI

// Advanced lifter mode (Settings > Advanced lifter): the RPE row under the weight and reps, and how RPE and the
// estimated 1RM read beside a set. Off, none of this shows anywhere.

/// RPE 6 to 10 in halves, in one row. Tap one to pick it, tap it again to clear. Nothing picked logs no RPE.
struct RPEStrip: View {
    @Binding var selection: Double?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .subheadline) private var height: CGFloat = 40

    var body: some View {
        HStack(spacing: 4) {
            Text("RPE")
                .font(.footnote.weight(.bold))
                .fixedSize()
                .padding(.trailing, 4)
                .accessibilityHidden(true)
            ForEach(RPE.scale, id: \.self) { value in
                let on = selection == value
                Button {
                    withAnimation(reduceMotion ? nil : Theme.quick) { selection = on ? nil : value }
                } label: {
                    Text(RPE.label(value))
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(on ? Theme.onText : Theme.text)
                        .frame(maxWidth: .infinity, minHeight: height)
                        .background(on ? Theme.text : Theme.tile, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.fluid)
                .accessibilityLabel("RPE \(RPE.label(value))")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .sensoryFeedback(.selection, trigger: selection)
    }
}

enum AdvancedFormat {
    /// "@8.5".
    static func rpe(_ rpe: Double) -> String { "@" + RPE.label(rpe) }

    /// "1RM 318", rounded to a whole number in the unit shown; "1RM 300" for a single (the weight itself). Nil
    /// where no estimate is shown (bodyweight, Max, more than 12 reps).
    static func oneRM(_ set: SetInput) -> String? {
        shownOneRM(set).map { "1RM \(jsNumber($0.rounded()))" }
    }
}

// MARK: - Rep range

/// The rep range an exercise is worked in (stored in its settings, the same one the plan editor sets), as two
/// steppers that save as they change. Used inline on the workout screen and in Settings > Rep ranges.
struct RepRangeSteppers: View {
    @EnvironmentObject private var model: AppModel
    let name: String

    var body: some View {
        let range = model.repRange(name)
        VStack(spacing: 0) {
            StepperRow(title: "From", value: "\(range.lowerBound) reps",
                       canDecrease: range.lowerBound > 1, canIncrease: range.lowerBound < 30,
                       decrease: { set(range.lowerBound - 1, range.upperBound) },
                       increase: { set(range.lowerBound + 1, max(range.upperBound, range.lowerBound + 1)) })
            Divider()
            StepperRow(title: "To", value: "\(range.upperBound) reps",
                       canDecrease: range.upperBound > 1, canIncrease: range.upperBound < 40,
                       decrease: { set(min(range.lowerBound, range.upperBound - 1), range.upperBound - 1) },
                       increase: { set(range.lowerBound, range.upperBound + 1) })
        }
        .monospacedDigit()
    }

    private func set(_ low: Int, _ high: Int) {
        withAnimation(Theme.quick) { model.setRepRange(name, max(1, low)...max(1, low, high)) }
    }
}

/// Settings > Rep ranges: every exercise in the log with its range. Tap one to open its steppers in place.
struct RepRangeList: View {
    @EnvironmentObject private var model: AppModel
    @State private var open: String?
    @State private var search = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let names = model.allNames.filter { search.isEmpty || $0.localizedCaseInsensitiveContains(search) }
        VStack(alignment: .leading, spacing: Theme.group) {
            Text("Reach the top of the range to move the suggested weight up.")
                .font(.subheadline)
            HStack {
                Image(systemName: "magnifyingglass")
                TextField("Search exercises", text: $search).autocorrectionDisabled()
            }
            .padding(.horizontal, 16).frame(minHeight: 48).background(Theme.tile, in: Capsule())
            LazyVStack(spacing: 8) {
                ForEach(names, id: \.self) { name in
                    let isOpen = open == model.key(name)
                    let range = model.repRange(name)
                    VStack(spacing: 0) {
                        Button {
                            withAnimation(reduceMotion ? nil : Theme.snappy) { open = isOpen ? nil : model.key(name) }
                        } label: {
                            HStack {
                                Text(name).font(.body.weight(.medium)).multilineTextAlignment(.leading)
                                Spacer(minLength: 8)
                                Text("\(range.lowerBound)\u{2013}\(range.upperBound) reps")
                                    .font(.subheadline.weight(.semibold))
                                    .monospacedDigit()
                                    .contentTransition(.numericText())
                            }
                            .frame(minHeight: 52)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint(isOpen ? "Hide" : "Change the range")
                        if isOpen {
                            RepRangeSteppers(name: name)
                                .padding(.bottom, 8)
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }
                    .padding(.horizontal, 16)
                    .background(Theme.tile, in: Theme.squircleSmall)
                }
            }
            if names.isEmpty {
                Text(search.isEmpty ? "Log an exercise and it shows up here." : "No matching exercises")
            }
        }
    }
}
