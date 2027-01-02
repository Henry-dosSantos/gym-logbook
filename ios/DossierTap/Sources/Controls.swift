import DossierCore
import SwiftUI

// The app's own controls, used instead of the stock switch, segmented picker and stepper so every screen looks like
// Dossier rather than a Settings clone. All of them are black and white glass, like the rest of the app.

// MARK: - Switch

/// A switch in the app's style. On: a solid white track with a black knob, so it never reads as "all white" the way
/// the stock switch does when tinted the text colour. Off: a grey track with a white knob, so it reads as off rather than disabled.
/// As wide and as high as Apple's own on iOS 26 (measured in its Settings), with its long knob.
///
/// Under a finger the knob stretches toward the middle and the row stays still, and the knob goes with a finger that slides
/// across, as Apple's does.
struct DossierToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View { DossierSwitch(configuration: configuration) }
}

private struct DossierSwitch: View {
    let configuration: ToggleStyleConfiguration
    /// Where the finger was as it last turned the switch, while it slides.
    @State private var turnedAt: Double?

    var body: some View {
        Button { set(!configuration.isOn) } label: {
            configuration.label
                .font(.body.weight(.medium))
                .foregroundStyle(Theme.text)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(SwitchStyle(isOn: configuration.isOn, slides: turnedAt != nil, slid: slid) {
            withAnimation(Theme.reduceMotion ? nil : Theme.snappy) { turnedAt = nil }
        })
        .sensoryFeedback(.selection, trigger: configuration.isOn)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
        }
    }

    private func set(_ on: Bool) {
        withAnimation(Theme.reduceMotion ? nil : Theme.snappy) { configuration.isOn = on }
    }

    private func slid(_ across: CGFloat) {
        let on = configuration.isOn, next = switchSlide(isOn: on, from: turnedAt ?? 0, across: across)
        if turnedAt == nil { withAnimation(Theme.reduceMotion ? nil : Theme.snappy) { turnedAt = next.from } }
        else if turnedAt != next.from { turnedAt = next.from }
        if next.isOn != on { set(next.isOn) }
    }
}

private struct SwitchStyle: ButtonStyle {
    let isOn: Bool
    let slides: Bool
    let slid: (CGFloat) -> Void
    let ended: () -> Void

    func makeBody(configuration: Configuration) -> some View {
        Row(configuration: configuration, isOn: isOn, slides: slides, slid: slid, ended: ended)
    }

    private struct Row: View {
        let configuration: ButtonStyleConfiguration
        let isOn: Bool
        let slides: Bool
        let slid: (CGFloat) -> Void
        let ended: () -> Void
        @State private var touched = false
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            let down = configuration.isPressed || slides || touched && enabled
            HStack(spacing: Theme.group) {
                configuration.label
                Capsule()
                    .fill(isOn ? Theme.text : Color(uiColor: .systemGray3))
                    .frame(width: 63, height: 28)
                    .overlay(alignment: isOn ? .trailing : .leading) {
                        Capsule()
                            .fill(isOn ? Theme.onText : Color.white)
                            .frame(width: down && !Theme.reduceMotion ? 44 : 37)
                            .padding(2)
                    }
                    // Settings > Accessibility > On/Off Labels, which a switch of our own has to draw itself.
                    .overlay(alignment: isOn ? .leading : .trailing) {
                        if UIAccessibility.isOnOffSwitchLabelsEnabled {
                            Group {
                                if isOn { Capsule().fill(Theme.onText).frame(width: 2) } else { Circle().strokeBorder(Theme.text, lineWidth: 2) }
                            }
                            .frame(width: 10, height: 10)
                            .padding(.horizontal, 7)
                        }
                    }
                    .animation(.spring(duration: 0.24, bounce: 0), value: down)
                    .contentShape(Rectangle().inset(by: -8))
                    .gesture(SidewaysScrub(changed: { _, across in if enabled { slid(across) } }, ended: { _ in ended() },
                                           overTaps: true))
            }
            .frame(minHeight: Theme.tap)
            .contentShape(Rectangle())
            .gesture(TouchDown(wait: 0.06) { touched = $0 })
        }
    }
}

extension ToggleStyle where Self == DossierToggleStyle {
    static var dossier: DossierToggleStyle { DossierToggleStyle() }
}

// MARK: - Choice bar

extension EnvironmentValues {
    /// In Settings, a choice picked in a `ChoiceBar` fades in as the one before fades out (Henry, 2026-12-26). Everywhere
    /// else one pill travels between them.
    @Entry var choicesFade = false
}

/// A row of glass capsules, one selected: the app's segmented control. A tap picks, and so does a finger that slides along
/// the row: the pill goes with it, and what it stands on as the finger lifts is picked.
struct ChoiceBar<Value: Hashable>: View {
    /// Each choice's label and value.
    let options: [(String, Value)]
    @Binding var selection: Value
    /// An icon before each label, or nil for text only.
    var symbol: ((Value) -> String)? = nil
    /// Choices the user can add to: two to a line once they are more than three, or one has a long name.
    var wraps = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.choicesFade) private var fades
    @Environment(\.isEnabled) private var enabled
    /// Under a sliding finger, and until the choice it lifted from has been taken on.
    @State private var slid: Int?
    @State private var spots = Spots()

    /// Where each choice stands in the row.
    private final class Spots {
        private(set) var places: [Int: CGRect] = [:]
        var turn = 0
        func take(_ new: [Int: CGRect]) { places = new }
    }

    private var shown: Value { slid.flatMap { options.indices.contains($0) ? options[$0].1 : nil } ?? selection }

    var body: some View {
        let picked = shown
        GlassEffectContainer(spacing: Theme.near) {
            row { i, scale in
                let value = options[i].1
                Button {
                    withAnimation(Theme.snappy) { selection = value }
                } label: {
                    label(i, scale)
                        .foregroundStyle(Theme.text)
                        .contentShape(Capsule())
                        .glassEffect(.regular, in: Capsule())
                }
                .buttonStyle(.glassPress)
                .accessibilityAddTraits(value == selection ? .isSelected : [])
                .anchorPreference(key: ChoicePlaces.self, value: .bounds) { [i: $0] }
            }
        }
        // One solid pill that travels to the choice picked, and shows the words it passes in the other color. Where
        // choices fade, each has its own.
        .overlayPreferenceValue(ChoicePlaces.self) { places in
            GeometryReader { bar in
                let _ = spots.take(places.mapValues { bar[$0] })
                if fades {
                    row { i, scale in
                        label(i, scale)
                            .foregroundStyle(Theme.onText)
                            .background(Theme.text)
                            .clipShape(Capsule())
                            .opacity(options[i].1 == picked ? 1 : 0)
                    }
                    .animation(Theme.fade, value: picked)
                } else if let at = options.firstIndex(where: { $0.1 == picked }), let place = places[at] {
                    row { label($0, $1).foregroundStyle(Theme.onText) }
                        .background(Theme.text)
                        .clipShape(PickedWindow(place: bar[place]))
                        // Under Reduce Motion it stands still: one pill for each choice.
                        .id(Theme.reduceMotion ? at : 0)
                        .transition(Theme.transition(.identity))
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .sensoryFeedback(.selection, trigger: picked)
        .gesture(SidewaysScrub(changed: { point, _ in slide(to: point) }, ended: lift, overTaps: true))
        .onChange(of: selection) { _, _ in if slid != nil { slid = nil } }
    }

    private func slide(to point: CGPoint) {
        guard enabled else { return }
        spots.turn += 1
        // The nearest one: the gaps between them, and a finger that has left the row, count too.
        func far(_ place: CGRect) -> CGFloat {
            hypot(max(place.minX - point.x, 0, point.x - place.maxX), max(place.minY - point.y, 0, point.y - place.maxY))
        }
        guard let near = spots.places.filter({ options.indices.contains($0.key) }).min(by: { far($0.value) < far($1.value) })?.key,
              near != slid else { return }
        withAnimation(Theme.snappy) { slid = near }
    }

    /// Nil: the system took the finger away, and nothing is picked.
    private func lift(_ point: CGPoint?) {
        guard let at = slid, options.indices.contains(at) else { return }
        guard point != nil, options[at].1 != selection else { return withAnimation(Theme.snappy) { slid = nil } }
        withAnimation(Theme.snappy) { selection = options[at].1 }
        // A choice that was not taken after all.
        let this = spots.turn
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            if spots.turn == this, slid != nil { withAnimation(Theme.snappy) { slid = nil } }
        }
    }

    /// At accessibility text sizes the choices stack, one per line, so no label is ever cut to "D…".
    /// On one line all labels are one size, the largest at which they fit: "Apartment" alone shrank beside "Gym".
    @ViewBuilder
    private func row<Choice: View>(@ViewBuilder _ choice: @escaping (Int, CGFloat) -> Choice) -> some View {
        let all = { (scale: CGFloat) in ForEach(options.indices, id: \.self) { choice($0, scale) } }
        if typeSize.isAccessibilitySize {
            VStack(spacing: Theme.near) { all(1) }
        } else if wraps && (options.count > 3 || options.contains { $0.0.count > 10 }) {
            TwoPerLine(spacing: Theme.near) { all(1) }
        } else {
            ViewThatFits(in: .horizontal) {
                ForEach([1, 0.92, 0.85, 0.78, 0.7, 0.6], id: \.self) { scale in OneLine(spacing: Theme.near) { all(scale) } }
            }
        }
    }

    @ScaledMetric(relativeTo: .subheadline) private var labelSize: CGFloat = 15

    private func label(_ i: Int, _ scale: CGFloat) -> some View {
        HStack(spacing: 5) {
            if let symbol { Image(systemName: symbol(options[i].1)).imageScale(.small) }
            Text(options[i].0)
        }
        .font(scale == 1 ? .subheadline.weight(.semibold) : .system(size: labelSize * scale, weight: .semibold))
        .fontDesign(.rounded)
        .lineLimit(1)
        // "Apartment" beside two others on a small iPhone, at the largest standard text size.
        .minimumScaleFactor(wraps ? 0.5 : 0.6)
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, minHeight: Theme.tap)
    }
}

/// Keeps what is in it to `most` points: longer words shrink into them instead of running off the screen.
struct NoWider: Layout {
    let most: CGFloat

    /// For a name in a menu that opens beside its button: 232 on the smallest phone, more on a wider one.
    @MainActor static var menuName: CGFloat { min(320, max(232, (ScreenPicture.window?.bounds.width ?? 375) - 143)) }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let view = subviews.first else { return .zero }
        let ideal = view.sizeThatFits(.unspecified)
        return ideal.width <= most ? ideal : view.sizeThatFits(ProposedViewSize(width: most, height: nil))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// Equal parts of the width, or, when one needs more than its part, each its own width and an equal share of what is left.
private struct OneLine: Layout {
    let spacing: CGFloat

    private func widths(_ subviews: Subviews, _ width: CGFloat?) -> [CGFloat] {
        let own = subviews.map { $0.sizeThatFits(.unspecified).width }
        guard let width, !own.isEmpty else { return own }
        let room = width - spacing * CGFloat(own.count - 1), part = room / CGFloat(own.count)
        if own.allSatisfy({ $0 <= part }) { return own.map { _ in part } }
        let sum = own.reduce(0, +)
        guard sum <= room else { return own.map { $0 * room / sum } }
        return own.map { $0 + (room - sum) / CGFloat(own.count) }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let widths = widths(subviews, proposal.width)
        let height = zip(subviews, widths).map { $0.sizeThatFits(ProposedViewSize(width: $1, height: nil)).height }.max() ?? 0
        return CGSize(width: widths.reduce(0, +) + spacing * CGFloat(max(0, widths.count - 1)), height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        for (view, width) in zip(subviews, widths(subviews, bounds.width)) {
            view.place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: width, height: bounds.height))
            x += width + spacing
        }
    }
}

/// A title on as many lines as it needs, small enough that no word breaks inside: "Condition-ing" beside the badge.
struct WholeWords: View {
    let text: String
    let style: Font.TextStyle
    @ScaledMetric(relativeTo: .largeTitle) private var large: CGFloat = 34
    @ScaledMetric(relativeTo: .title) private var medium: CGFloat = 28

    var body: some View {
        let longest = text.split(separator: " " as Character).max { $0.count < $1.count }.map { String($0) } ?? text
        ViewThatFits(in: .horizontal) {
            ForEach([1, 0.9, 0.8, 0.7, 0.6, 0.5], id: \.self) { scale in
                WideAsWord {
                    Text(text)
                    Text(longest).lineLimit(1).hidden().accessibilityHidden(true)
                }
                .font(scale == 1 ? .system(style, design: .rounded).bold()
                    : .system(size: (style == .title ? medium : large) * scale, weight: .bold, design: .rounded))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Asked how wide it would like to be, it answers with the second view, the longest word.
    private struct WideAsWord: Layout {
        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            guard let width = proposal.width else {
                let word = subviews[1].sizeThatFits(.unspecified).width + 2
                return CGSize(width: word, height: subviews[0].sizeThatFits(ProposedViewSize(width: word, height: nil)).height)
            }
            return subviews[0].sizeThatFits(ProposedViewSize(width: width, height: nil))
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
            subviews[1].place(at: bounds.origin, proposal: .unspecified)
        }
    }
}

/// Equal halves of the width, line under line. One too long for half, or an odd one, has a line of its own.
private struct TwoPerLine: Layout {
    let spacing: CGFloat

    /// Which views share a line.
    private func lines(_ subviews: Subviews, _ width: CGFloat) -> [[Int]] {
        let half = (width - spacing) / 2
        var lines: [[Int]] = [], waiting = false
        for i in subviews.indices {
            let long = subviews[i].sizeThatFits(.unspecified).width > half
            if waiting, !long { lines[lines.count - 1].append(i) } else { lines.append([i]) }
            waiting = !long && lines[lines.count - 1].count == 1
        }
        return lines
    }

    private func height(_ subviews: Subviews, _ width: CGFloat) -> CGFloat {
        subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }.max() ?? 0
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        let count = CGFloat(lines(subviews, width).count)
        return CGSize(width: width, height: count * height(subviews, (width - spacing) / 2) + max(0, count - 1) * spacing)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let half = (bounds.width - spacing) / 2, line = height(subviews, half)
        for (row, views) in lines(subviews, bounds.width).enumerated() {
            for (column, i) in views.enumerated() {
                subviews[i].place(at: CGPoint(x: bounds.minX + CGFloat(column) * (half + spacing),
                                              y: bounds.minY + CGFloat(row) * (line + spacing)),
                                  proposal: ProposedViewSize(width: views.count == 1 ? bounds.width : half, height: line))
            }
        }
    }
}

/// Where each choice of a `ChoiceBar` stands.
private struct ChoicePlaces: PreferenceKey {
    static let defaultValue: [Int: Anchor<CGRect>] = [:]
    static func reduce(value: inout [Int: Anchor<CGRect>], nextValue: () -> [Int: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

// MARK: - Moving icons

/// An icon that changes by rolling, like a wheel: every choice sits in a column and the column slides to the
/// current one, so going from the first to the last passes the middle. Used for the place.
struct SymbolWheel: View {
    let symbols: [String]
    let index: Int
    /// The side of the square window the icons roll through.
    var size: CGFloat = 26
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            // By position: two places can have the same icon.
            ForEach(symbols.indices, id: \.self) { i in
                FittedSymbol(name: symbols[i], size: size)
            }
        }
        // The window keeps its size: grown with the text, the icons ran into each other in it.
        .dynamicTypeSize(...DynamicTypeSize.large)
        .frame(width: size, height: size, alignment: .top)
        .offset(y: -CGFloat(index) * size)
        .clipped()
        // Clipping hides the other icons and no more: their column still took touches and counted as part of the button,
        // so a tap on the card under the place button opened its menu.
        .allowsHitTesting(false)
        .contentShape([.interaction, .accessibility], Rectangle())
        .animation(reduceMotion ? nil : Theme.spring, value: index)
        .accessibilityHidden(true)
    }
}

/// An icon in a square of its own, drawn smaller when it is wider than that (a tent, two people): at full size it ran
/// into the name beside it, and the place button cut off its sides. The 2 pt are the empty edges of an icon.
struct FittedSymbol: View {
    let name: String
    let size: CGFloat

    var body: some View {
        let room = size + 2
        Image(systemName: name)
            .fixedSize()
            .visualEffect { icon, at in
                icon.scaleEffect(min(1, room / max(at.size.width, 1), room / max(at.size.height, 1)))
            }
            .frame(width: size, height: size)
    }
}

/// The effort gauge, drawn so its needle turns to the new effort instead of one gauge icon fading into another.
/// Needle positions match the gauge symbols it replaces: Light a third, Maintain half, Normal full.
struct EffortDial: View {
    let effort: Effort
    var size: CGFloat = 22
    var line: CGFloat = 1.9
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Straight up is half; a quarter turn either way is empty or full.
    private var angle: Double {
        switch effort {
        case .light: return -30
        case .maintain: return 0
        case .full: return 90
        }
    }

    var body: some View {
        ZStack {
            Circle().strokeBorder(lineWidth: line)
            ForEach(0..<5, id: \.self) { i in
                Circle()
                    .frame(width: line * 1.15, height: line * 1.15)
                    .offset(y: -size * 0.3)
                    .rotationEffect(.degrees(-90 + Double(i) * 45))
            }
            Capsule()
                .frame(width: line * 1.25, height: size * 0.36)
                .offset(y: -size * 0.15)
                .rotationEffect(.degrees(angle))
            Circle().frame(width: line * 2.6, height: line * 2.6)
        }
        .frame(width: size, height: size)
        .animation(reduceMotion ? nil : Theme.spring, value: effort)
        .accessibilityHidden(true)
    }
}

// MARK: - Search

/// The x that empties a search field, the same in all of them: a touch anywhere in the field's last 44 points is enough,
/// and it takes no more room than its icon. The field animates `text.isEmpty`.
struct ClearButton: View {
    @Binding var text: String
    var label = "Clear search"

    var body: some View {
        Button { text = "" } label: {
            Image(systemName: "xmark.circle.fill")
                .frame(width: Theme.tap, height: Theme.tap)
                .contentShape(Rectangle())
        }
        .buttonStyle(.press)
        .padding(.horizontal, -12)
        .accessibilityLabel(label)
        .transition(Theme.grow())
    }
}

// MARK: - Typed words

extension View {
    /// A name: each word with a capital, never "corrected" (RDL, BJJ), and Done on the keyboard.
    func namesTyping() -> some View {
        textInputAutocapitalization(.words).autocorrectionDisabled().submitLabel(.done)
    }

    /// The search field of a list. Return says Search and puts the keyboard away.
    func searchTyping() -> some View {
        textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.search).tapsAnywhere()
    }

    /// Right on a `TextField` with no focus of its own: a tap above or under the words counts too. The system's field is only
    /// as tall as its line.
    func tapsAnywhere(height: CGFloat = Theme.tap) -> some View { modifier(TapsAnywhere(height: height)) }

    /// On the tile around a field: a tap beside the words starts typing.
    func tapsInto(_ focused: FocusState<Bool>.Binding) -> some View {
        background { Color.clear.contentShape(Rectangle()).onTapGesture { focused.wrappedValue = true }.accessibilityHidden(true) }
    }

    /// A note, which the log keeps on one line: Return is Done, not a new line that is gone once the note is saved.
    func noteTyping(_ text: Binding<String>, done: @escaping () -> Void) -> some View {
        submitLabel(.done).onChange(of: text.wrappedValue) { old, new in
            guard let typed = noteTyped(from: old, to: new) else { return }
            text.wrappedValue = typed.text
            if typed.done { done() }
        }
    }
}

private struct TapsAnywhere: ViewModifier {
    let height: CGFloat
    @FocusState private var typing: Bool

    func body(content: Content) -> some View {
        content.focused($typing).frame(minHeight: height).tapsInto($typing)
    }
}

// MARK: - Typed numbers

/// A number field whose digits move as they are typed: a new digit rolls in, a deleted one rolls out and the others
/// slide over, the way the weight and reps numbers move everywhere else. A system field swaps its text in one frame.
///
/// A system field stays underneath (keyboard, cursor, VoiceOver); only its text is drawn here instead, so give it
/// the same font and alignment. `NumberField` draws its number with it too.
struct RollingDigits: ViewModifier {
    let text: String
    let font: Font
    var alignment: Alignment = .trailing
    /// Shown dimmed while the field is empty: the value it keeps when nothing is typed.
    var placeholder = ""
    /// The next key replaces the number: it sits on a highlight, like selected text, and the cursor is hidden.
    var selected = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Emptied, a centred field would draw its cursor through the middle of the dimmed number: the dimming says it.
    private var hidesCursor: Bool { selected || (text.isEmpty && !placeholder.isEmpty && alignment == .center) }

    /// Quick enough to keep up with typing, long enough to be seen.
    static let roll = Animation.snappy(duration: 0.2)

    func body(content: Content) -> some View {
        content
            .foregroundStyle(.clear)
            .tint(hidesCursor ? Color.clear : Theme.text)
            .overlay {
                Text(text.isEmpty ? placeholder : text)
                    .font(font)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .foregroundStyle(text.isEmpty ? Theme.outline : Theme.text)
                    .background {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Theme.text.opacity(selected && !text.isEmpty ? 0.2 : 0))
                            .padding(.horizontal, -5)
                    }
                    // Room for the cursor after the last digit.
                    .padding(.trailing, alignment == .trailing ? 3 : 0)
                    .animation(reduceMotion ? Theme.fade : Self.roll, value: text)
                    .animation(reduceMotion ? Theme.fade : Self.roll, value: selected)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
                    // Rolling digits travel past their line: kept in the field (and the highlight's own margin), and
                    // tied to it when the card moves, so none is ever drawn outside the box.
                    .geometryGroup()
                    .clipShape(Rectangle().inset(by: -5))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }
}

/// The outline of the number box being typed in.
struct TypingRing: ViewModifier {
    let on: Bool

    func body(content: Content) -> some View {
        content.overlay {
            ZStack {
                if on {
                    Theme.squircleSmall
                        .strokeBorder(Theme.text, lineWidth: 1.5)
                        .transition(Theme.grow())
                }
            }
            .animation(Theme.snappy, value: on)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

// MARK: - Stepper

/// The − / + of every stepper: the same big glass squircle as the weight and reps tiles' buttons, so each one
/// has a visible edge and an easy target (64 by 48).
struct StepButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        GlassSquircleStyle(height: Theme.secondHeight, radius: Theme.radiusSecond).makeBody(configuration: configuration)
            .font(.title3.weight(.semibold))
            .frame(width: 64)
            .felt()
    }
}

/// A label, its value, and big − / + glass buttons: the app's stepper.
struct StepperRow: View {
    let title: String
    let value: String
    /// These four are called over and over by one hold or drag, while the row is not drawn again: each has to read the
    /// value as it is then. With one read as the row was drawn, holding moved a single step (rules.py looks for it).
    let canDecrease: () -> Bool
    let canIncrease: () -> Bool
    let decrease: () -> Void
    let increase: () -> Void
    /// Steps taken by the current hold-and-drag, so the value follows the finger back to where it started.
    @State private var applied = 0

    private func follow(_ steps: Int) {
        while applied < steps, canIncrease() { increase(); applied += 1; if !canIncrease() { break } }
        while applied > steps, canDecrease() { decrease(); applied -= 1; if !canDecrease() { break } }
    }

    var body: some View {
        HStack(spacing: Theme.group) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.medium))
                Text(value)
                    .font(.title3.bold())
                    .fontDesign(.rounded)
                    .contentTransition(.digits(value))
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
                        .disabled(!canDecrease())
                        .holdToRepeat { if canDecrease() { decrease() } }
                        .accessibilityLabel("Less")
                    Button(action: increase) { Image(systemName: "plus") }
                        .buttonStyle(StepButtonStyle())
                        .disabled(!canIncrease())
                        .holdToRepeat { if canIncrease() { increase() } }
                        .accessibilityLabel("More")
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(value)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: if canIncrease() { increase() }
            case .decrement: if canDecrease() { decrease() }
            @unknown default: break
            }
        }
    }
}

/// Keeps a number that is being stepped to itself, and saves it once it has rested: a save on every step of a hold
/// redraws the whole page, and the number stutters.
struct SettledValue<Number: Equatable & Sendable, Content: View>: View {
    private let value: Number
    private let save: (Number) -> Void
    private let content: (Binding<Number>) -> Content
    @Environment(\.scenePhase) private var scenePhase
    /// What stands on screen. The binding reads only this: a hold keeps the binding it began with, and `value` in there
    /// is the number from before the hold.
    @State private var shown: Number
    /// Stepped, and not saved yet.
    @State private var pending = false

    init(value: Number, save: @escaping (Number) -> Void, @ViewBuilder content: @escaping (Binding<Number>) -> Content) {
        self.value = value
        self.save = save
        self.content = content
        _shown = State(initialValue: value)
    }

    private func settle() {
        guard pending else { return }
        pending = false
        if shown != value { save(shown) }
    }

    var body: some View {
        content(Binding(get: { shown }, set: { if $0 != shown { shown = $0; pending = true } }))
            .task(id: shown) {
                try? await Task.sleep(for: .milliseconds(400))
                if !Task.isCancelled { settle() }
            }
            .onChange(of: value) { if !pending { shown = value } }
            .onChange(of: scenePhase) { _, phase in if phase != .active { settle() } }
            .onDisappear(perform: settle)
    }
}

// MARK: - Settings card

extension EnvironmentValues {
    /// The name of the Settings page this is on. A card or section called the same leaves its title out: the bar says it.
    @Entry var settingsPage: String? = nil
    /// How high a `SettingsListRow` is: 52 with the 4 points a card has over and under its rows, or on its own in a list.
    @Entry var settingsRow: CGFloat = Theme.tap
}

/// Controls on a tile, and under the tile, in gray, what they do: as in Apple's Settings (Henry, 2026-12-27).
///
/// `explain` says the same whatever is picked in the card, so nothing below it moves with a tap.
struct SettingsCard<Content: View>: View {
    var title: String?
    var explain: String?
    /// Rows that bring their own height (a switch, a link) instead of controls that need room around them.
    var rows = false
    /// One row of choices and nothing else: the tile is a rim around them.
    var choices = false
    /// Shown even when the page has the same name: among other titled cards, one without its title looks like part of the
    /// card above it.
    var alwaysTitled = false
    @ViewBuilder let content: Content
    @Environment(\.settingsPage) private var page

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title, alwaysTitled || title != page { SettingsTitle(title) }
            VStack(alignment: .leading, spacing: rows ? 0 : Theme.group) {
                content
            }
            .environment(\.choicesFade, true)
            .padding(.horizontal, choices ? 4 : Theme.inset)
            .padding(.vertical, rows || choices ? 4 : 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            // Rows on their way out are cut off at the closing card's edge: they ran over the text below it.
            .clipped()
            .lightsRows(in: Theme.squircle)
            .background(Theme.tile, in: Theme.squircle)
            if let explain { SettingBlurb(explain).padding(.horizontal, Theme.inset) }
        }
    }
}

/// Several cards about one subject, under its title.
///
/// Type-erased on purpose, like the pages (`destination`): the search lists every section on the Settings home, and its
/// type must not grow with what is in them.
struct SettingsSection: View {
    let title: String
    private let cards: AnyView
    @Environment(\.settingsPage) private var page

    init<Content: View>(title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        cards = AnyView(VStack(alignment: .leading, spacing: Theme.section) { content() })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if title != page { SettingsTitle(title) }
            cards
        }
    }
}

/// The name over a card or a section.
struct SettingsTitle: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.headline).padding(.horizontal, Theme.inset).accessibilityAddTraits(.isHeader)
    }
}

/// The gray line that says what a setting does (Henry, 2026-12-23: every setting has one).
struct SettingBlurb: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.footnote.leading(.tight))
            .foregroundStyle(Theme.mid)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// What happens with something private, said where it is turned on. Every word has to be true of the code, and of the
/// privacy policy (site/privacy.html).
struct PrivacyNote: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.group) {
            Image(systemName: "lock.fill")
                .font(.footnote.weight(.semibold))
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Completely private").font(.subheadline.weight(.semibold))
                SettingBlurb(text)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// A switch on its own card, with what it does under it.
struct SettingToggle: View {
    let title: String
    let blurb: String
    @Binding var isOn: Bool

    init(_ title: String, _ blurb: String, isOn: Binding<Bool>) {
        self.title = title
        self.blurb = blurb
        _isOn = isOn
    }

    var body: some View {
        SettingsCard(explain: blurb, rows: true) { SettingSwitch(title, isOn: $isOn) }
    }
}

/// The switch alone, for a card that holds more than it.
struct SettingSwitch: View {
    let title: String
    @Binding var isOn: Bool
    @Environment(\.settingsRow) private var height

    init(_ title: String, isOn: Binding<Bool>) {
        self.title = title
        _isOn = isOn
    }

    var body: some View {
        Toggle(isOn: $isOn) {
            Text(title).fixedSize(horizontal: false, vertical: true)
        }
        .toggleStyle(.dossier)
        .frame(minHeight: height)
        .accessibilityLabel(title)
    }
}

/// A tappable row inside a settings card: icon and title; the card says under it what it does. No chevron: rows are
/// taken to be tappable.
struct SettingsRowLabel: View {
    let title: String
    let systemImage: String
    var preparing = false

    var body: some View {
        HStack(spacing: Theme.group) {
            Group {
                if preparing {
                    Waiting(symbol: systemImage)
                } else {
                    Image(systemName: systemImage)
                }
            }
            .font(.body.weight(.medium))
            .frame(width: 28)
            Text(title)
                .font(.body.weight(.medium))
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(Theme.text)
        .frame(minHeight: Theme.tap)
        .contentShape(Rectangle())
    }
}

/// A row of the Settings list: an icon, the name and its current value. What the page is for is said on the page, not here
/// (Henry, 2026-12-27); VoiceOver still says it. No chevron: rows are taken to be tappable.
struct SettingsListRow: View {
    let title: String
    let systemImage: String
    var value: String?
    var blurb: String?
    @Environment(\.settingsRow) private var height

    private var name: some View {
        Text(title).font(.body.weight(.medium))
    }

    @ViewBuilder private var detail: some View {
        if let value {
            Text(value)
                .font(.subheadline)
                .foregroundStyle(Theme.mid)
                .rolls(value)
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.body.weight(.medium))
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .frame(width: 32, height: 32)
            // Side by side when both fit on one line; otherwise the value goes under the name and both wrap, so
            // neither is ever cut short at large text sizes.
            VStack(alignment: .leading, spacing: 2) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        name.lineLimit(1).fixedSize()
                        Spacer(minLength: 0)
                        detail.lineLimit(1).fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        name.fixedSize(horizontal: false, vertical: true)
                        detail.fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, height > Theme.tap ? 8 : 4)
        .foregroundStyle(Theme.text)
        .frame(minHeight: height)
        .contentShape(Rectangle())
        .accessibilityHint(blurb ?? "")
    }
}

/// A row in a list whose items have no id of their own. It is told apart by what it says (and which of its twins it
/// is), so deleting or moving one slides the others into place. Told apart by position, every row under it changed
/// its text and the last one vanished.
struct Numbered<Value>: Identifiable {
    let id: String
    let index: Int
    let value: Value
}

func numbered<Value>(_ items: [Value], by text: (Value) -> String) -> [Numbered<Value>] {
    var seen: [String: Int] = [:]
    return items.enumerated().map { index, item in
        let key = text(item)
        seen[key, default: 0] += 1
        return Numbered(id: "\(key)#\(seen[key] ?? 1)", index: index, value: item)
    }
}

/// Names for rows that also change in place. `numbered` tells a row apart by what it says, so changing one took the old
/// row away and put another in the same spot, one on top of the other. These remember what the list said before: a row
/// that was changed keeps its name, and one that was deleted takes only its own with it. Kept in a view's `@State`.
@MainActor
final class RowNames {
    private var lists: [String: [(id: Int, says: String)]] = [:]
    private var next = 0

    func rows<Value>(_ items: [Value], in list: String = "", by text: (Value) -> String) -> [Numbered<Value>] {
        let new = items.map(text), old = lists[list] ?? []
        var ids = old.map(\.id)
        if new.count != old.count {
            let shorter = min(new.count, old.count)
            var top = 0
            while top < shorter, old[top].says == new[top] { top += 1 }
            var end = 0
            while end < shorter - top, old[old.count - 1 - end].says == new[new.count - 1 - end] { end += 1 }
            let added = (0..<(new.count - top - end)).map { _ in next += 1; return next }
            ids = Array(ids.prefix(top)) + added + Array(ids.suffix(end))
        }
        lists[list] = Array(zip(ids, new)).map { (id: $0.0, says: $0.1) }
        return items.indices.map { Numbered(id: "\(list)#\(ids[$0])", index: $0, value: items[$0]) }
    }
}
