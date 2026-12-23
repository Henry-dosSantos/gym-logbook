import DossierCore
import SwiftUI

// RPE and 1RM (Settings > Logging switches): the RPE row under the weight and reps, and how RPE and the
// estimated 1RM read beside a set. Off, none of this shows anywhere.

/// RPE 6 to 10 in halves, in one row. Touch one to pick it, or slide a finger along the row and the pick follows
/// it with a tick per value. Tapping the picked one again clears it. Nothing picked logs no RPE.
struct RPEStrip: View {
    @Binding var selection: Double?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .subheadline) private var height: CGFloat = 44
    /// What was picked when the finger came down, so a plain tap on it clears it while a slide never does.
    @State private var startValue: Double??
    @State private var slid = false

    private let scale = RPE.scale

    var body: some View {
        HStack(spacing: 4) {
            Text("RPE")
                .font(.footnote.weight(.bold))
                .fixedSize()
                .padding(.trailing, 4)
                .accessibilityHidden(true)
            GeometryReader { geo in
                HStack(spacing: 4) {
                    ForEach(scale, id: \.self) { value in
                        let on = selection == value
                        Text(RPE.label(value))
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .foregroundStyle(on ? Theme.onText : Theme.text)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(on ? Theme.text : Theme.tile, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .scaleEffect(on && startValue != nil ? 1.08 : 1)
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { drag in
                            if startValue == nil { startValue = .some(selection); slid = false }
                            let value = value(at: drag.location.x, width: geo.size.width)
                            if abs(drag.translation.width) > 8 { slid = true }
                            if selection != value { pick(value) }
                        }
                        .onEnded { drag in
                            let value = value(at: drag.location.x, width: geo.size.width)
                            // A plain tap on the RPE that was already picked clears it.
                            if !slid, startValue == .some(value) { pick(nil) }
                            withAnimation(reduceMotion ? nil : Theme.quick) { startValue = nil }
                        }
                )
            }
            .frame(height: height)
        }
        .sensoryFeedback(.selection, trigger: selection)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("RPE")
        .accessibilityValue(selection.map { RPE.label($0) } ?? "None")
        .accessibilityAdjustableAction { direction in
            let index = selection.flatMap { scale.firstIndex(of: $0) }
            switch direction {
            case .increment: pick(scale[min(scale.count - 1, (index ?? -1) + 1)])
            case .decrement: pick(index.map { $0 == 0 ? nil : scale[$0 - 1] } ?? nil)
            @unknown default: break
            }
        }
    }

    private func value(at x: CGFloat, width: CGFloat) -> Double {
        let slot = width / CGFloat(scale.count)
        let index = Int((x / max(slot, 1)).rounded(.down))
        return scale[min(scale.count - 1, max(0, index))]
    }

    private func pick(_ value: Double?) {
        withAnimation(reduceMotion ? nil : Theme.quick) { selection = value }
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
                if !search.isEmpty {
                    Button("Clear search", systemImage: "xmark.circle.fill") { search = "" }.labelStyle(.iconOnly)
                        .transition(Theme.transition(.scale))
                }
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
                            // Air above and below a name of three lines.
                            .padding(.vertical, 8)
                            .frame(minHeight: 52)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.press)
                        .accessibilityHint(isOpen ? "Hide" : "Change the range")
                        if isOpen {
                            RepRangeSteppers(name: name)
                                .padding(.bottom, 8)
                                .transition(Theme.unfold)
                        }
                    }
                    .padding(.horizontal, 16)
                    .background(Theme.tile, in: Theme.squircleSmall)
                    .unfolds(in: Theme.squircleSmall)
                    .slidesOver(gap: 8)
                }
            }
            .clipped()
            if names.isEmpty {
                Text(search.isEmpty ? "Log an exercise and it shows up here." : "No matching exercises")
                    .slidesOver(gap: Theme.group)
            }
        }
        .animation(reduceMotion ? nil : Theme.snappy, value: search)
    }
}

// MARK: - 1RM calculator

/// The 1RM calculator's button face: a small calculator, a screen over a three by three grid of keys. Drawn here
/// because SF Symbols has no calculator.
struct CalculatorGlyph: View {
    var height: CGFloat = 19

    var body: some View {
        let line = max(1.3, height * 0.08)
        let inset = line + height * 0.1
        let gap = height * 0.07
        ZStack {
            RoundedRectangle(cornerRadius: height * 0.2, style: .continuous)
                .strokeBorder(Theme.ink, lineWidth: line)
            VStack(spacing: gap * 1.5) {
                RoundedRectangle(cornerRadius: height * 0.05, style: .continuous)
                    .fill(Theme.ink)
                    .frame(height: height * 0.18)
                VStack(spacing: gap) {
                    ForEach(0..<3, id: \.self) { _ in
                        HStack(spacing: gap) {
                            ForEach(0..<3, id: \.self) { _ in
                                Circle().fill(Theme.ink).frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                        }
                    }
                }
            }
            .padding(inset)
        }
        .frame(width: height * 0.8, height: height)
        .accessibilityHidden(true)
    }
}

/// Weight and reps in, the one-rep max out. The formula button steps through Auto (picked from the reps) and each
/// formula by name; the guide under it says which suits which rep range, with the reps typed in bold.
struct OneRMCalculator: View {
    @EnvironmentObject private var model: AppModel
    @CloseCard private var dismiss
    var startWeight: Double? = nil
    var startReps: Int? = nil
    var unit: String? = nil

    @State private var weight = ""
    @State private var reps = ""
    /// "auto" or a formula's raw value; kept for next time.
    @AppStorage("oneRMFormula") private var picked = "auto"
    @FocusState private var field: Field?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Field { case weight, reps }

    private var choices: [String] { ["auto"] + OneRMFormula.allCases.map(\.rawValue) }
    private var typedWeight: Double? { Double(weight.replacingOccurrences(of: ",", with: ".")) }
    private var typedReps: Int? { Int(reps) }

    /// The formula in use: the picked one, or Auto's pick for these reps (nil for a single).
    private var formula: OneRMFormula? {
        if let f = OneRMFormula(rawValue: picked) { return f }
        return typedReps.flatMap { OneRMFormula.recommended(reps: $0) }
    }

    private var result: Double? {
        guard let w = typedWeight, w.isFinite, w > 0, let r = typedReps else { return nil }
        if r == 1 { return w }
        return formula?.estimate(w, r)
    }

    private var formulaTitle: String {
        let auto = picked == "auto"
        if typedReps == 1 { return auto ? "Auto \u{00B7} Actual 1RM" : "\(formula?.title ?? "") \u{00B7} Actual 1RM" }
        guard let formula else { return "Auto" }
        return auto ? "Auto \u{00B7} \(formula.title)" : formula.title
    }

    var body: some View {
        let units = unit ?? model.prefs.units
        SheetCard(title: "1RM calculator", confirmTitle: "Done", onCancel: nil, onConfirm: { dismiss() }) {
            HStack(spacing: Theme.group) {
                box(units, .weight) {
                    NumberField(label: "Weight", text: $weight, start: startWeight.map { jsNumber($0) } ?? "",
                                onSubmit: { field = .reps })
                        .focused($field, equals: .weight)
                }
                box("reps", .reps) {
                    NumberField(label: "Reps", text: $reps, start: startReps.map(String.init) ?? "", decimal: false,
                                onSubmit: { field = nil })
                        .focused($field, equals: .reps)
                }
            }
            scrollArea(units)
        }
        .sensoryFeedback(.selection, trigger: picked)
        .onAppear { field = startWeight == nil ? .weight : .reps }
        // Opens the keypad as it appears: rises on it, like the weight and reps cards.
        .ridesKeyboard()
    }

    /// Everything under the two boxes. The card keeps the height of the 1RM, the guide and the table's title (a
    /// hidden copy sets it, so nothing is measured and nothing jumps once the card has landed); the rep table and its
    /// note scroll up from under the title.
    private func scrollArea(_ units: String) -> some View {
        VStack(spacing: Theme.group) {
            resultRow(units)
            guide
            tableTitle
        }
        .hidden()
        .overlay(alignment: .top) {
            ScrollView {
                VStack(spacing: Theme.group) {
                    resultRow(units)
                    guide
                    VStack(alignment: .leading, spacing: 8) {
                        tableTitle
                        repTable(units)
                        disclaimer
                    }
                }
                .animation(reduceMotion ? nil : Theme.quick, value: typedReps)
                .animation(reduceMotion ? nil : Theme.snappy, value: result == nil)
            }
            .scrollIndicators(.visible)
            .scrollIndicatorsFlash(onAppear: true)
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private func resultRow(_ units: String) -> some View {
        HStack(alignment: .center, spacing: Theme.group) {
            VStack(alignment: .leading, spacing: 2) {
                Text("1RM").font(.subheadline.weight(.semibold))
                Text(result.map { "\(jsNumber(($0 * 10).rounded() / 10)) \(units)" } ?? "\u{2014}")
                    .font(Theme.number(40))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            Spacer(minLength: 8)
            // Steps to the next formula; Auto first.
            Button {
                let i = choices.firstIndex(of: picked) ?? 0
                withAnimation(reduceMotion ? nil : Theme.quick) { picked = choices[(i + 1) % choices.count] }
            } label: {
                Label(formulaTitle, systemImage: "arrow.triangle.2.circlepath")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                    .padding(.horizontal, 14)
                    .frame(minHeight: Theme.tap)
                    .background(Theme.tile, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.fluid)
            .accessibilityLabel("Formula, \(formulaTitle)")
            .accessibilityHint("Switches to the next formula")
        }
        .animation(reduceMotion ? nil : Theme.quick, value: result)
    }

    /// The formula the rep table runs backwards: the one on the button. A single under Auto has none, so Epley, the
    /// most used.
    private var tableFormula: OneRMFormula { formula ?? .epley }

    /// Reps 1 to 15, plus the reps typed when that is more than 15.
    private var tableReps: [Int] {
        var reps = Array(1...15)
        if let r = typedReps, r > 15 { reps.append(r) }
        return reps
    }

    private var tableTitle: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Weight for each rep count").font(.subheadline.weight(.semibold))
            Spacer(minLength: 8)
            Text(tableFormula.title).font(.footnote).foregroundStyle(Theme.mid)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// What the 1RM says goes for each number of reps. The reps typed are the highlighted row, showing the weight
    /// typed (the formula gives it back anyway, to a rounding).
    @ViewBuilder
    private func repTable(_ units: String) -> some View {
        if let oneRM = result {
            VStack(spacing: 2) {
                HStack {
                    Text("Reps").frame(width: 56, alignment: .leading)
                    Text("Weight").frame(maxWidth: .infinity, alignment: .trailing)
                    Text("% 1RM").frame(width: 64, alignment: .trailing)
                }
                .font(.footnote.weight(.bold))
                .textCase(.uppercase)
                .foregroundStyle(Theme.mid)
                .padding(.horizontal, 12)
                .padding(.bottom, 4)
                .accessibilityHidden(true)
                ForEach(tableReps, id: \.self) { reps in
                    let yours = reps == typedReps
                    let w = yours ? typedWeight : tableFormula.weight(forOneRM: oneRM, reps: reps)
                    HStack {
                        Text("\(reps)").frame(width: 56, alignment: .leading)
                        Text(w.map { "\(jsNumber(($0 * 10).rounded() / 10)) \(units)" } ?? "\u{2014}")
                            .frame(maxWidth: .infinity, alignment: .trailing)
                            .contentTransition(.numericText())
                        Text(w.map { "\(Int((($0 / oneRM) * 100).rounded()))%" } ?? "\u{2014}")
                            .frame(width: 64, alignment: .trailing)
                            .contentTransition(.numericText())
                    }
                    .font(.body.weight(yours ? .bold : .regular))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(yours ? Theme.onText : Theme.text)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 36)
                    .background {
                        if yours { Theme.text.clipShape(Theme.squircleSmall) }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(w.map { "\(reps) reps, \(jsNumber(($0 * 10).rounded() / 10)) \(units)" } ?? "\(reps) reps")
                    .accessibilityValue(yours ? "Your set" : "")
                }
            }
            .padding(.vertical, 10)
            .background(Theme.tile, in: Theme.squircleSmall)
            .animation(reduceMotion ? nil : Theme.quick, value: oneRM)
            .animation(reduceMotion ? nil : Theme.pop, value: typedReps)
            .transition(Theme.sweep)
        } else {
            Text("Type a weight and reps to see the weight for 1 to 15 reps.")
                .font(.footnote)
                .foregroundStyle(Theme.mid)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(Theme.tile, in: Theme.squircleSmall)
                .transition(Theme.sweep)
        }
    }

    private var disclaimer: some View {
        Text("These are estimates from one set, not a prediction. What you can really lift for a given number of reps depends on the exercise, your training and how tired you are, and can be off by 10% or more, most of all at high reps. Use them as a starting point.")
            .font(.footnote)
            .foregroundStyle(Theme.mid)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 4)
            .padding(.bottom, 8)
    }

    /// Which formula suits which reps. The line for the reps typed is bold.
    private var guide: some View {
        let r = typedReps ?? 0
        let rows: [(String, String, Bool)] = [
            ("1 rep", "Actual 1RM, no formula", r == 1),
            ("2\u{2013}5", "Brzycki", (2...5).contains(r)),
            ("6\u{2013}10", "Epley", (6...10).contains(r)),
            ("11+", "Mayhew", r >= 11),
        ]
        return VStack(alignment: .leading, spacing: 4) {
            ForEach(rows, id: \.0) { row in
                HStack(spacing: 8) {
                    Text(row.0).frame(width: 56, alignment: .leading)
                    Text(row.1)
                }
                .font(.footnote.weight(row.2 ? .bold : .regular))
                .accessibilityElement(children: .combine)
            }
            Text("Auto uses the formula on the line for your reps. Past about 10 reps every estimate is rough.")
                .font(.footnote)
                .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Theme.tile, in: Theme.squircleSmall)
    }

    private func box(_ label: String, _ focus: Field, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(label).font(.footnote.weight(.bold)).textCase(.uppercase).accessibilityHidden(true)
            content()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .background(Theme.tile, in: Theme.squircleSmall)
        .modifier(TypingRing(on: field == focus))
        .contentShape(Theme.squircleSmall)
        .onTapGesture { field = focus }
    }
}
