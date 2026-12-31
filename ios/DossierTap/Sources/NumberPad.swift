import DossierCore
import SwiftUI

/// The app's own number pad, the lower part of a number card (`SheetCard`'s `pad`): big keys, and Done tall at the right
/// side, under the thumb. It is part of the card, so it comes up, is dragged and closes with it, with nothing to wait for.
///
/// For a barbell lift its keys give their place to the plates (`BarLoading`): a tap puts one on each side.
struct NumberPad: View {
    /// The tall key at the right. With no title it only puts the pad away.
    struct Confirm {
        var title: String?
        /// False while the number can't be used: the key waits, dimmed.
        var ok = true
        let action: () -> Void
    }

    /// The whole stack: saves at once, like the pill it stands for.
    struct MaxKey {
        let selected: Bool
        let action: () -> Void
    }

    @Binding var entry: NumberEntry
    /// The key left of the 0: a point, a colon for a pace, or nothing for whole numbers.
    var mark: NumberEntry.Key? = .point
    var max: MaxKey?
    /// The bar of a barbell lift, whose own weight can be typed here too.
    var plates: BarLoading?
    let confirm: Confirm
    /// On the bottom edge of a whole page, in place of a short card's own round corners.
    var atEdge = false

    @Environment(\.cardShort) private var short
    @Environment(\.padFold) private var fold
    @Environment(\.cardCloseGuard) private var closeGuard

    private static let gap: CGFloat = 7

    /// What the keys type into: the bar's own weight while that is being typed.
    private var typed: Binding<NumberEntry> {
        if let plates, plates.bar.typing { return Bindable(plates.bar).typed }
        return $entry
    }
    private var typesBar: Bool { plates?.bar.typing ?? false }
    private var building: Bool { plates?.bar.building ?? false }

    private var keysHeight: CGFloat {
        // On a table it fills the half under the crease.
        if let fold { return Swift.max(180, fold.below - 8 - 26) }
        return 4 * (short ? 46 : 54) + 3 * Self.gap
    }

    var body: some View {
        PadGrid(columns: 4, rows: 4, spacing: Self.gap) {
            // The numbers and the plates take each other's place; Done stands still.
            ZStack {
                if building, let plates {
                    plateKeys(plates).transition(Theme.change)
                } else {
                    numberKeys.transition(Theme.change)
                }
            }
            .padSpot(0, 0, across: 3, down: 4)
            ZStack {
                if building, let plates {
                    Button { plates.bar.typeWeight() } label: {
                        Text("Type").font(.system(size: 17, weight: .semibold, design: .rounded))
                    }
                    .accessibilityLabel("Type the weight")
                    .transition(Theme.change)
                } else {
                    Button { press(.delete) } label: { Image(systemName: "delete.left") }
                        .holdToRepeat(haptic: false) { press(.delete) }
                        .accessibilityLabel("Delete")
                        .transition(Theme.change)
                }
            }
            .padSpot(3, 0)
            confirmKey.padSpot(3, 1, down: 3)
        }
        .buttonStyle(PadKeyStyle())
        .frame(height: keysHeight)
        .padding(.horizontal, 10)
        .padding(.top, 12)
        .padding(.bottom, 14)
        // The keys keep their size: larger words would not fit them.
        .dynamicTypeSize(...DynamicTypeSize.large)
        .background {
            let low = atEdge ? 0 : Theme.radiusLarge
            UnevenRoundedRectangle(topLeadingRadius: 26, bottomLeadingRadius: low, bottomTrailingRadius: low,
                                   topTrailingRadius: 26, style: .continuous)
                .fill(PadColor.pad)
                .ignoresSafeArea(edges: atEdge ? .bottom : [])
        }
        // A thumb that rolls over a key doesn't pull the card down.
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { closeGuard?.pad = $0 }
        .onDisappear { closeGuard?.pad = .zero }
        .background { HardwareKeys(press: pressed) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(building ? "Plates" : "Number pad")
    }

    private func press(_ key: NumberEntry.Key) { typed.wrappedValue.press(key) }

    // MARK: Keys

    private var numberKeys: some View {
        PadGrid(columns: 3, rows: 4, spacing: Self.gap) {
            ForEach(1..<10, id: \.self) { n in
                digit(n).padSpot(CGFloat((n - 1) % 3), CGFloat((n - 1) / 3))
            }
            let left = mark != nil, right = max != nil && !typesBar
            if let mark {
                Button { press(mark) } label: { Text(mark == .colon ? ":" : ".") }
                    .accessibilityLabel(mark == .colon ? "Colon" : "Point")
                    .padSpot(0, 3)
                    .transition(Theme.grow())
            }
            // As wide as the keys that are not there beside it.
            digit(0).padSpot(left ? 1 : 0, 3, across: 1 + (left ? 0 : 1) + (right ? 0 : 1))
            if right, let max {
                Button(action: max.action) {
                    Text("Max").font(.system(size: 19, weight: .semibold, design: .rounded))
                }
                .buttonStyle(PadKeyStyle(filled: max.selected))
                .accessibilityHint("Logs the whole stack")
                .accessibilityAddTraits(max.selected ? .isSelected : [])
                .padSpot(2, 3)
                .transition(Theme.grow())
            }
        }
    }

    private func digit(_ n: Int) -> some View {
        Button { press(.digit(n)) } label: { Text(verbatim: "\(n)") }
            .accessibilityIdentifier("pad.\(n)")
    }

    /// The words on the line of the 1, 2 and 3, the plates in the room under them.
    private func plateKeys(_ plates: BarLoading) -> some View {
        let sizes = Plates.standard(plates.unit)
        let lines = (sizes.count + 2) / 3, down = 3 / CGFloat(lines)
        return PadGrid(columns: 3, rows: 4, spacing: Self.gap) {
            Text("Tap to put on each side")
                .font(.system(size: 16, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.mid)
                .minimumScaleFactor(0.7)
                .padding(.leading, 8)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .padSpot(0, 0, across: 3)
            ForEach(Array(sizes.enumerated()), id: \.offset) { i, size in
                Button { plates.put(size) } label: {
                    Text(jsNumber(size)).monospacedDigit().rolls(jsNumber(size), alignment: .center)
                }
                // The plate that slides on ticks.
                .buttonStyle(PadKeyStyle(ticks: false))
                .accessibilityLabel("\(jsNumber(size)) \(plates.unit) plate")
                .accessibilityHint("Puts one on each side")
                // The last one alone on its line has all of it.
                .padSpot(CGFloat(i % 3), 1 + CGFloat(i / 3) * down,
                         across: i == sizes.count - 1 ? CGFloat(3 - i % 3) : 1, down: down)
            }
        }
        .animation(Theme.quick, value: plates.unit)
    }

    private var confirmKey: some View {
        Button(action: confirm.action) {
            if let title = confirm.title {
                Text(title)
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, 6)
            } else {
                Image(systemName: "keyboard.chevron.compact.down")
            }
        }
        .buttonStyle(PadKeyStyle(filled: confirm.title != nil))
        .disabled(!confirm.ok)
        .opacity(confirm.ok ? 1 : 0.4)
        .animation(Theme.quick, value: confirm.ok)
        .accessibilityLabel(confirm.title ?? "Close number pad")
        .accessibilityIdentifier("pad.done")
    }

    // MARK: A keyboard beside the phone

    private func pressed(_ key: KeyPress) -> KeyPress.Result {
        if key.key == .return {
            if confirm.ok { confirm.action() }
            return .handled
        }
        guard let sign = key.characters.first else { return .ignored }
        if key.key == .delete || sign == "\u{7F}" || sign == "\u{8}" {
            plates?.bar.typeWeight()
            press(.delete)
        } else if let n = sign.wholeNumberValue, (0...9).contains(n) {
            // Typing goes back to the number when the plates are up.
            if building { plates?.bar.typeWeight() }
            press(.digit(n))
        } else if sign == "." || sign == ",", mark == .point {
            press(.point)
        } else if sign == ":", mark == .colon {
            press(.colon)
        } else {
            return .ignored
        }
        return .handled
    }
}

/// Listens to a keyboard connected to the phone. A view of its own behind the pad, so that taking the keys never gets in
/// the way of a tap on one of the buttons.
private struct HardwareKeys: View {
    let press: (KeyPress) -> KeyPress.Result
    @FocusState private var listens: Bool

    var body: some View {
        Color.clear
            .focusable(interactions: .edit)
            .focused($listens)
            .focusEffectDisabled()
            .onKeyPress(phases: [.down, .repeat], action: press)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onAppear { listens = true }
    }
}

enum PadColor {
    static let pad = Color(light: 0xE3E3E8, dark: 0x2A2A2C)
    static let key = Color(light: 0xFFFFFF, dark: 0x3E3E41)
    static let pressed = Color(light: 0xC9C9CF, dark: 0x5E5E63)
}

/// A key: it lights up and gives under the finger at once, and goes back a little slower.
private struct PadKeyStyle: ButtonStyle {
    /// Solid in the text color: Done, and Max when it is on.
    var filled = false
    var ticks = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous), down = configuration.isPressed
        configuration.label
            .font(.system(size: 27, weight: .semibold, design: .rounded))
            .foregroundStyle(filled ? Theme.onText : Theme.text)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(filled ? Theme.text : down ? PadColor.pressed : PadColor.key, in: shape)
            .modifier(ContrastEdge(shape: shape, glass: false))
            .contentShape(shape)
            .scaleEffect(down && !reduceMotion ? 0.95 : 1)
            .animation(down ? .spring(duration: 0.08, bounce: 0) : .spring(duration: 0.24, bounce: 0.2), value: down)
            .sensoryFeedback(trigger: down) { old, new in
                !old && new && ticks ? .impact(weight: .light, intensity: 0.7) : nil
            }
    }
}

// MARK: - Grid

/// Where a key stands, counted in keys; half ones too.
private struct PadSpot: LayoutValueKey {
    static let defaultValue = CGRect(x: 0, y: 0, width: 1, height: 1)
}

private extension View {
    func padSpot(_ column: CGFloat, _ row: CGFloat, across: CGFloat = 1, down: CGFloat = 1) -> some View {
        layoutValue(key: PadSpot.self, value: CGRect(x: column, y: row, width: across, height: down))
    }
}

/// Equal keys in columns and rows, where one may take the room of several.
private struct PadGrid: Layout {
    let columns: CGFloat
    let rows: CGFloat
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 320, height: 240))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        // One key and the gap after it.
        let across = (bounds.width + spacing) / columns, down = (bounds.height + spacing) / rows
        for view in subviews {
            let spot = view[PadSpot.self]
            view.place(at: CGPoint(x: bounds.minX + spot.minX * across, y: bounds.minY + spot.minY * down),
                       proposal: ProposedViewSize(width: max(0, spot.width * across - spacing),
                                                  height: max(0, spot.height * down - spacing)))
        }
    }
}

// MARK: - The number

/// The big number of a card, typed on its `NumberPad`. It opens highlighted: the next key replaces it, and Delete clears
/// it. Emptied it shows what it opened with, dimmed: nothing typed keeps that. The digits roll in and out as they are
/// typed (`RollingDigits`) and scale with Dynamic Type.
struct NumberField: View {
    let label: String
    let entry: NumberEntry
    /// The pad types into this one.
    var active = true
    var size: CGFloat = 48
    var alignment: Alignment = .trailing
    @ScaledMetric(relativeTo: .largeTitle) private var scale: CGFloat = 1

    var body: some View {
        let font = Theme.number(size * min(scale, 1.6))
        // The room of one line of digits; the number is drawn over it.
        Text(verbatim: " ")
            .font(font)
            .frame(maxWidth: .infinity)
            .modifier(RollingDigits(text: entry.text, font: font, alignment: alignment,
                                    placeholder: entry.start.isEmpty ? "0" : entry.start, selected: entry.fresh && active))
            .overlay(alignment: .trailing) {
                // Where the next digit goes.
                if active, !entry.fresh, alignment == .trailing {
                    Capsule().fill(Theme.text).frame(width: 2.5, height: size * min(scale, 1.6) * 0.78).offset(x: 2)
                        .transition(Theme.grow())
                }
            }
            .animation(Theme.quick, value: entry.fresh)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityValue(entry.text.isEmpty ? entry.start : entry.text)
            .accessibilityAddTraits(active ? [.isButton, .isSelected] : .isButton)
            .onChange(of: entry.text) { _, now in
                // VoiceOver says a key's name; this is what it made.
                if active { AccessibilityNotification.Announcement(now.isEmpty ? "Empty" : now).post() }
            }
    }

    /// "135" for a weight field: "Max", or "0" for bodyweight.
    static func weightText(_ weight: Weight?) -> String {
        switch weight {
        // A band has no number: the field starts as with no weight.
        case nil, .band: return "0"
        case .max: return "Max"
        case let .number(n): return jsNumber(n)
        }
    }

    static let mostWeight = 2000.0

    /// Whether a card can take what is typed: nothing, what it opened with, or a number that is saved as it stands. "0" reps
    /// and 5000 lb used to close the card as if they counted.
    static func takes(_ entry: NumberEntry, _ usable: (String) -> Bool) -> Bool {
        entry.text.isEmpty || entry.text == entry.start || usable(entry.text)
    }

    /// `takes` for a weight. 0 is bodyweight, where the exercise can be done that way.
    static func takes(weight entry: NumberEntry, bodyweight: Bool) -> Bool {
        takes(entry) { text in Double(text).map { $0 <= mostWeight && ($0 > 0 || bodyweight) } ?? false }
    }

    /// `takes` for reps, or the time or distance in their place.
    @MainActor static func takes(count entry: NumberEntry, _ measure: SetMeasure?) -> Bool {
        takes(entry) { text in measure.map { $0.typed(text) != nil } ?? (typedReps(text) != nil) }
    }

    /// The weight typed, or nil when nothing usable was typed (keep what was there). 0 is bodyweight.
    static func typedWeight(_ text: String) -> Weight?? {
        guard let w = Double(text), w.isFinite, w >= 0 else { return nil }
        let clamped = (min(w, mostWeight) * 100).rounded() / 100
        return .some(clamped == 0 ? nil : .number(clamped))
    }

    /// The reps typed, 1 to `mostReps`, in whole or half reps ("8.5" from a set dragged to a half rep), or nil to keep
    /// what was there. Anything else to the nearest half.
    static func typedReps(_ text: String) -> Double? {
        guard let r = Double(text), r.isFinite else { return nil }
        let half = (r * 2).rounded() / 2
        guard (1...mostReps).contains(half) else { return nil }
        return half
    }

    /// The seconds or the distance of a set that has one in place of reps.
    static func typedAmount(_ text: String) -> Double? {
        guard let n = Double(text), n > 0, n < 100_000 else { return nil }
        return (n * 100).rounded() / 100
    }
}

extension SetMeasure {
    /// The key a time or a distance needs beside the digits.
    var mark: NumberEntry.Key {
        if case .seconds = self { return .colon }
        return .point
    }

    /// This time or distance with the number in `text`; nil to keep what was there.
    @MainActor func typed(_ text: String) -> SetMeasure? {
        if case .seconds = self { return SetMeasure.typedSeconds(text).map(SetMeasure.seconds) }
        return NumberField.typedAmount(text).map(with)
    }
}
