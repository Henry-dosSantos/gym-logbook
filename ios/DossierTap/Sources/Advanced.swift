import DossierCore
import SwiftUI

// RPE and 1RM (Settings > Logging switches): the RPE row under the weight and reps, and how RPE and the
// estimated 1RM read beside a set. Off, none of this shows anywhere.

/// RPE 6 to 10 in halves, in one row. Touch one to pick it, or slide a finger along the row and the pick follows
/// it with a tick per value. Tapping the picked one again clears it. Nothing picked logs no RPE.
struct RPEStrip: View {
    @Binding var selection: Double?
    /// What the plan asks for: said beside the row and outlined in it, never picked by itself. The log says how hard a set
    /// was.
    var target: Double? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .subheadline) private var height: CGFloat = 44
    /// What was picked when the finger came down, so a plain tap on it clears it while a slide never does.
    @State private var startValue: Double??

    private let scale = RPE.scale

    var body: some View {
        HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 0) {
                Text("RPE").font(.footnote.weight(.bold))
                if let target {
                    Text("Plan \(RPE.label(target))")
                        .font(.caption2.weight(.semibold))
                        .contentTransition(.numericText(value: target))
                        .transition(Theme.unfold)
                }
            }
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
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .picked(on, in: RoundedRectangle(cornerRadius: 10, style: .continuous), off: Theme.tile)
                            .overlay {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(Theme.text, lineWidth: target == value ? 2 : 0)
                            }
                            .scaleEffect(on && startValue != nil ? 1.08 : 1)
                    }
                }
                .contentShape(Rectangle())
                // A tap picks, and a tap on the RPE that was already picked clears it. A drag up or down that starts
                // here scrolls the page.
                .onTapGesture { point in
                    let value = value(at: point.x, width: geo.size.width)
                    pick(selection == value ? nil : value)
                }
                .gesture(SidewaysScrub { point, _ in
                    if startValue == nil { startValue = .some(selection) }
                    let value = value(at: point.x, width: geo.size.width)
                    if selection != value { pick(value) }
                } ended: { _ in
                    withAnimation(reduceMotion ? nil : Theme.quick) { startValue = nil }
                })
            }
            .frame(height: height)
        }
        .sensoryFeedback(.selection, trigger: selection)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("RPE")
        .accessibilityValue((selection.map { RPE.label($0) } ?? "None") + (target.map { ", planned \(RPE.label($0))" } ?? ""))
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
        VStack(spacing: 8) {
            StepperRow(title: "From", value: Format.reps(low), canDecrease: { low > 1 }, canIncrease: { low < 30 },
                       decrease: { set(low - 1, high) },
                       increase: { set(low + 1, max(high, low + 1)) })
            Divider()
            StepperRow(title: "To", value: Format.reps(high), canDecrease: { high > 1 }, canIncrease: { high < 40 },
                       decrease: { set(min(low, high - 1), high - 1) },
                       increase: { set(low, high + 1) })
        }
        .padding(.bottom, 12)
        .monospacedDigit()
    }

    private var low: Int { model.repRange(name).lowerBound }
    private var high: Int { model.repRange(name).upperBound }

    private func set(_ low: Int, _ high: Int) {
        withAnimation(Theme.quick) { model.setRepRange(name, max(1, low)...max(1, low, high), stepping: true) }
    }
}

/// Settings > Rep ranges: every exercise in the log with its range. Tap one to open its steppers in place.
struct RepRangeList: View {
    @EnvironmentObject private var model: AppModel
    @State private var open: String?
    @State private var search = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let names = model.allNames.filter { nameHolds($0, search) }
        VStack(alignment: .leading, spacing: Theme.group) {
            Text("Reach the top of the range to move the suggested weight up.")
                .font(.subheadline)
            HStack {
                Image(systemName: "magnifyingglass").fontWeight(.semibold)
                TextField("Search exercises", text: $search).searchTyping()
                if !search.isEmpty {
                    ClearButton(text: $search)
                }
            }
            .padding(.horizontal, Theme.inset).frame(minHeight: Theme.tap).background(Theme.tile, in: Capsule())
            LazyVStack(spacing: 8) {
                // One counted by time has no range.
                ForEach(names.filter { !model.usesTime($0) }, id: \.self) { name in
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
                                    .contentTransition(.digits("\(range.lowerBound)\u{2013}\(range.upperBound)"))
                            }
                            // Air above and below a name of three lines.
                            .padding(.vertical, 8)
                            .frame(minHeight: Theme.row)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.row)
                        .accessibilityHint(isOpen ? "Hide" : "Change the range")
                        if isOpen {
                            RepRangeSteppers(name: name)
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

/// Weight and reps in; out come the one-rep max and the weight for 1 to 15 reps, all of them on screen, rounded to what
/// a bar can hold. The formula button steps through Auto (picked from the reps) and each formula by name.
struct OneRMCalculator: View {
    @EnvironmentObject private var model: AppModel
    @CloseCard private var dismiss
    private let unit: String?
    /// Opened over the workout: what is typed comes back after iOS closed the app.
    private let overWorkout: Bool

    @State private var weight: NumberEntry
    @State private var reps: NumberEntry
    /// "auto" or a formula's raw value. Auto again each time the app is opened (`startOnAuto`).
    @AppStorage(Self.formulaKey) private var picked = "auto"
    /// The box the number pad types into; nil once it was put away to see all the weights.
    @State private var field: Field?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Field { case weight, reps }

    private static let formulaKey = "oneRMFormula"

    /// A formula picked lasts until the app is opened again (Henry, 2027-01-02).
    static func startOnAuto() { UserDefaults.standard.removeObject(forKey: formulaKey) }

    init(startWeight: Double? = nil, startReps: Int? = nil, unit: String? = nil, overWorkout: Bool = false) {
        self.unit = unit
        self.overWorkout = overWorkout
        var weight = NumberEntry(startWeight.map { jsNumber($0) } ?? ""), reps = NumberEntry(startReps.map(String.init) ?? "")
        if overWorkout, case let .oneRM(typedWeight, typedReps)? = Unsaved.value(.card, as: KeptCard.self) {
            weight = NumberEntry(weight.start, typed: typedWeight)
            reps = NumberEntry(reps.start, typed: typedReps)
        }
        _weight = State(initialValue: weight)
        _reps = State(initialValue: reps)
        let first: Field? = startWeight == nil ? .weight : .reps
        _field = State(initialValue: first)
    }

    private var choices: [String] { ["auto"] + OneRMFormula.allCases.map(\.rawValue) }
    private var typedWeight: Double? { Double(weight.text) }
    private var typedReps: Int? { Int(reps.text) }

    /// The formula in use: the picked one, or Auto's pick for these reps (nil for a single).
    private var formula: OneRMFormula? {
        if let f = OneRMFormula(rawValue: picked) { return f }
        return typedReps.flatMap { OneRMFormula.recommended(reps: $0) }
    }

    /// The formula the weights come from: the one on the button. A single under Auto has none, so Epley, the most used.
    private var gridFormula: OneRMFormula { formula ?? .epley }

    /// What goes for `reps`, rounded to a weight that can be loaded; the set typed stays as typed.
    private func load(for reps: Int, _ units: String) -> Double? {
        guard let w = typedWeight, w.isFinite, let r = typedReps else { return nil }
        return gridFormula.loadable(typed: w, typedReps: r, reps: reps, step: loadableStep(units))
    }

    private var formulaTitle: String {
        let auto = picked == "auto"
        if typedReps == 1 { return auto ? "Auto \u{00B7} Actual 1RM" : "\(formula?.title ?? "") \u{00B7} Actual 1RM" }
        guard let formula else { return "Auto" }
        return auto ? "Auto \u{00B7} \(formula.title)" : formula.title
    }

    var body: some View {
        let units = unit ?? model.prefs.units
        SheetCard(title: "1RM calculator", padUp: field != nil, onCancel: { dismiss() }, onConfirm: nil) {
            HStack(spacing: Theme.group) {
                box(units, .weight) {
                    NumberField(label: "Weight", entry: weight, active: field == .weight)
                }
                box("reps", .reps) {
                    NumberField(label: "Reps", entry: reps, active: field == .reps)
                }
            }
            scrollArea(units)
        } pad: {
            // Nothing to save: the tall key puts the pad away.
            NumberPad(entry: field == .weight ? $weight : $reps, mark: field == .weight ? .point : nil,
                      confirm: .init(action: { showPad(nil) }))
        }
        .sensoryFeedback(.selection, trigger: picked)
        .modifier(KeepsCard(isOn: overWorkout, kept: weight.text == weight.start && reps.text == reps.start ? nil
                            : .oneRM(weight: weight.text, reps: reps.text)))
    }

    private func showPad(_ next: Field?) {
        withAnimation(CardMotion.pad) { field = next }
    }

    /// Everything under the two boxes, at its full height. Only where the pad leaves less than that (a small iPhone,
    /// large text) does it scroll.
    private func scrollArea(_ units: String) -> some View {
        // Down into the card's own padding: cut off above it, the weights ended in a straight line in mid card.
        let past: CGFloat = 16
        return results(units)
            .padding(.bottom, past)
            .hidden()
            .frame(minHeight: 120 + past, alignment: .top)
            .overlay(alignment: .top) {
                ScrollView {
                    results(units).padding(.bottom, past)
                }
                .scrollIndicatorsFlash(onAppear: true)
                .scrollBounceBehavior(.basedOnSize)
            }
            .clipped()
            .padding(.bottom, -past)
    }

    private func results(_ units: String) -> some View {
        VStack(spacing: Theme.group) {
            resultRow(units)
            grid(units)
            Text("Rounded to the nearest \(jsNumber(loadableStep(units))) \(units.hasPrefix("kg") ? "kg" : "lb"). Estimates can be off by 10% or more, most of all at high reps.")
                .font(.footnote)
                .foregroundStyle(Theme.mid)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func resultRow(_ units: String) -> some View {
        let result = load(for: 1, units)
        return HStack(alignment: .center, spacing: Theme.group) {
            VStack(alignment: .leading, spacing: 2) {
                Text("1RM").font(.subheadline.weight(.semibold))
                Text(result.map { "\(jsNumber($0)) \(units)" } ?? "\u{2014}")
                    .font(Theme.number(40))
                    .monospacedDigit()
                    .contentTransition(.digits(result.map { jsNumber($0) } ?? ""))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            Spacer(minLength: 8)
            // Steps to the next formula; Auto first.
            Button {
                let i = choices.firstIndex(of: picked) ?? 0
                withAnimation(reduceMotion ? nil : Theme.quick) { picked = choices[(i + 1) % choices.count] }
            } label: {
                Label {
                    Text(formulaTitle)
                } icon: {
                    // Once round for each formula it steps to.
                    Image(systemName: "arrow.triangle.2.circlepath").symbolEffect(.rotate, value: reduceMotion ? nil : picked)
                }
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                    .padding(.horizontal, 14)
                    .frame(minHeight: Theme.tap)
                    .background(Theme.tile, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.press)
            .accessibilityLabel("Formula, \(formulaTitle)")
            .accessibilityHint("Switches to the next formula")
        }
        .animation(reduceMotion ? nil : Theme.quick, value: result)
    }

    /// 1 to 15 reps, the count typed in the last place when it is more than that.
    private var gridReps: [Int] { Array(1...14) + [max(15, typedReps ?? 15)] }

    /// Three columns of five, read down. The set typed is the filled one.
    private func grid(_ units: String) -> some View {
        HStack(spacing: 4) {
            ForEach(0..<3, id: \.self) { column in
                VStack(spacing: 0) {
                    ForEach(0..<5, id: \.self) { row in
                        cell(gridReps[column * 5 + row], units)
                    }
                }
                .accessibilityElement(children: .contain)
            }
        }
        .padding(8)
        .background(Theme.tile, in: Theme.squircleSmall)
    }

    private func cell(_ reps: Int, _ units: String) -> some View {
        let w = load(for: reps, units)
        let yours = w != nil && reps == typedReps
        let text = "\(w.map { jsNumber($0) } ?? "\u{2013}") \u{00D7} \(reps)"
        return Text(text)
            .font(.subheadline.weight(.semibold))
            .monospacedDigit()
            .contentTransition(.digits(text))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, minHeight: 34)
            .picked(yours, in: Capsule(), off: .clear)
            .animation(reduceMotion ? nil : Theme.quick, value: text)
            .animation(reduceMotion ? nil : Theme.snappy, value: yours)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(w.map { "\(Format.reps(reps)), \(jsNumber($0)) \(units)" } ?? Format.reps(reps))
            .accessibilityValue(yours ? "Your set" : "")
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
        .onTapGesture {
            if focus == .weight { weight.select() } else { reps.select() }
            showPad(focus)
        }
    }
}
