import SwiftUI
import UIKit
import DossierCore

/// What a card keeps of the bar it shows: the plates put on by hand, and what the number pad is there for.
@MainActor @Observable final class LoadedBar {
    /// The plates' unit; nil while it is the weight's own.
    var unit: String?
    /// The pad shows plates to put on in place of its numbers.
    private(set) var building = false
    /// The bars to pick from are open.
    var picking = false
    /// Another bar's weight is being typed, in the last of them.
    private(set) var typing = false
    var typed = NumberEntry()
    var built: BuiltSide?

    /// The pad goes to the plates.
    func build() {
        guard !building else { return }
        withAnimation(CardMotion.pad) { building = true; typing = false }
    }

    /// The pad goes back to the weight's own number.
    func typeWeight() {
        guard building || typing else { return }
        withAnimation(CardMotion.pad) { stop() }
    }

    func typeBar(from start: String) {
        typed = NumberEntry(start)
        withAnimation(CardMotion.pad) { stop(); typing = true }
    }

    func closeBars() {
        withAnimation(Theme.spring) { picking = false; typing = false }
    }

    private func stop() {
        building = false
        typing = false
        if var side = built, side.newest != nil {
            side.newest = nil
            built = side
        }
    }
}

/// The bar of the exercise on a card, for the drawing and the plates on the pad. The weight typed stays the one truth: a
/// plate put on or taken off changes it (`change`), and any other weight loads the bar anew.
@MainActor struct BarLoading {
    let bar: LoadedBar
    let model: AppModel
    let name: String
    let weightUnit: String
    /// The weight typed, in `weightUnit`; nil (nothing typed, bodyweight, Max) is the empty bar. Read anew every time: two
    /// quick taps come before the card is drawn again.
    let weight: () -> Double?
    let change: (Double) -> Void

    var unit: String { bar.unit ?? weightUnit }
    /// What the bar itself weighs.
    var empty: Double { barWeight(model.settings, name, unit: unit) }
    var load: PlateLoad { Plates.load(weight(), in: weightUnit, unit: unit, bar: empty, built: bar.built) }
    /// The plate put on last, shown while more are put on.
    var newest: Int? { bar.building && load.plates == bar.built?.plates ? bar.built?.newest : nil }

    func put(_ size: Double) {
        let side = load.plates
        make(side + [size], newest: side.count)
    }

    func take(_ index: Int) {
        var side = load.plates
        guard side.indices.contains(index) else { return }
        side.remove(at: index)
        make(side)
    }

    func make(_ side: [Double], newest: Int? = nil) {
        let next = BuiltSide(plates: side, unit: unit, bar: empty, weightUnit: weightUnit, newest: newest)
        // The most a weight can be.
        guard next.weight <= 2000 else { return }
        bar.built = next
        change(next.weight)
    }
}

/// One side of a barbell loaded for the weight being typed, in the Weight card and the set card. The plates go on
/// heaviest first next to the collar and slide on one after another; the bar ends a short way past the last plate.
/// A tap on it brings the plates up on the number pad: there each tap puts one on, a tap on one on the bar takes it off,
/// and the weight adds up. They stay in the order they were put on.
/// A lb / kg switch picks the plates: a weight that kg plates can't hit exactly loads the closest one under it and
/// says how far off it is. Colored plates in the Colored look, white and gray in Plain.
struct BarLoader: View {
    let loading: BarLoading
    /// How much height it may take. The cards it sits in hold a number pad, and on a short screen (an iPhone Duo
    /// closed, an iPhone SE) the full drawing made the card taller than the room above it: it was squeezed
    /// while it rose, its plates jumped as it landed, and the rest of the card ended up behind the pad.
    var fit = Fit.full

    enum Fit {
        /// Title and switch, the drawing, then the sum and the conversion.
        case full
        /// The same with shorter plates.
        case short
        /// One row: slim plates with their numbers, the switch beside them. No sum or conversion lines.
        case row

        /// The largest that leaves a card with a pad on the screen. `rest` is what the card takes above the pad without
        /// the bar, `screen` the whole screen; the pad, the clock and the strip at the bottom take 374.
        static func most(beside rest: CGFloat, screen: CGFloat, large: Bool) -> Fit {
            let room = screen - 374, scale: CGFloat = large ? 1.15 : 1
            if (rest + 255) * scale <= room { return .full }
            return (rest + 185) * scale <= room ? .short : .row
        }
    }

    @EnvironmentObject private var model: AppModel
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var shown: [ShownPlate] = []
    @State private var sliding: Task<Void, Never>?
    /// The width the plates are centered in.
    @State private var room: CGFloat = 0

    private var state: LoadedBar { loading.bar }
    private var picking: Bool { state.picking }
    private var typing: Bool { state.typing }
    private var building: Bool { state.building }
    private var plateUnit: String { loading.unit }
    private var bar: Double { loading.empty }
    private var load: PlateLoad { loading.load }

    /// The bar as it is now, to tell another bar from the same one in the other unit.
    private struct Bar: Equatable {
        let weight: Double
        let unit: String
    }

    var body: some View {
        Group {
            if fit == .row { row } else { stack }
        }
        .foregroundStyle(Theme.text)
        .onAppear { place(animated: false) }
        .onChange(of: load.plates) { place(animated: true) }
        .onChange(of: plateUnit) { place(animated: true) }
        .onChange(of: Bar(weight: bar, unit: plateUnit)) { old, new in
            guard old.unit == new.unit else { return }
            // While plates are put on by hand they stay on, and the weight follows the other bar.
            guard building else { state.built = nil; return }
            loading.make(Plates.load(loading.weight(), in: loading.weightUnit, unit: old.unit, bar: old.weight,
                                     built: state.built).plates)
        }
        .onDisappear { sliding?.cancel() }
    }

    private var stack: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Each side")
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 8)
                barButton("\(Self.short(bar)) \(plateUnit) bar")
                UnitSwitch(unit: Binding(get: { plateUnit }, set: { state.unit = $0 }))
            }
            if picking { bars.transition(Theme.unfold) }
            // The open Duo's card is wide: the sum goes beside the plates, which keeps the card on the screen. Under
            // the plates in a card on one half of the phone, and for a bar too long to show whole beside it.
            if hSize == .regular && !typeSize.isAccessibilitySize {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 20) {
                        drawing
                        words(centered: false).frame(width: 230, alignment: .leading)
                    }
                    .frame(minWidth: 520)
                    VStack(alignment: .leading, spacing: 10) { drawing; underneath }
                }
            } else {
                drawing
                underneath
            }
        }
    }

    /// The bars take the room of these words and some of the plates', so the card stays clear of the number pad.
    @ViewBuilder private var underneath: some View {
        if !picking { words(centered: true).transition(Theme.unfold) }
    }

    // MARK: The bar

    /// "45 lb bar", which opens the ones to pick from.
    private func barButton(_ words: String) -> some View {
        Button {
            if picking { state.closeBars() } else { withAnimation(Theme.spring) { state.picking = true } }
        } label: {
            HStack(spacing: 5) {
                Text(words).monospacedDigit().rolls(words, alignment: .center)
                Image(systemName: "chevron.down").font(.caption.weight(.bold))
                    .rotationEffect(.degrees(picking ? 180 : 0))
                    .accessibilityHidden(true)
            }
            .font(.subheadline.weight(.semibold))
            .fontDesign(.rounded)
            .lineLimit(1).minimumScaleFactor(0.8)
            .padding(.horizontal, 12)
            .frame(minHeight: Theme.tap)
            .background(Theme.text.opacity(0.1), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.press)
        .fixedSize()
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .animation(Theme.quick, value: words)
        .accessibilityLabel("\(Self.short(bar)) \(plateUnit) bar")
        .accessibilityHint("Picks another bar for this exercise")
        .accessibilityIdentifier("bar.pick")
    }

    /// The usual bars, and one to type. By place: in the other unit their numbers roll over.
    private var bars: some View {
        let all = Plates.bars(plateUnit), usual = all.contains(bar)
        return HStack(spacing: 8) {
            ForEach(Array(all.enumerated()), id: \.offset) { _, weight in
                let on = weight == bar && !typing
                Button {
                    model.setBar(loading.name, weight, unit: plateUnit)
                    state.closeBars()
                } label: {
                    Text(jsNumber(weight)).monospacedDigit().rolls(jsNumber(weight), alignment: .center)
                        .modifier(BarPill(on: on))
                }
                .buttonStyle(.press)
                .accessibilityLabel("\(jsNumber(weight)) \(plateUnit) bar")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            ZStack {
                if typing {
                    NumberField(label: "Bar weight", entry: state.typed, size: 19)
                        .padding(.horizontal, 12)
                        .frame(maxWidth: .infinity, minHeight: Theme.tap)
                        .background(Theme.tile, in: Capsule())
                        .transition(Theme.sweep)
                } else {
                    Button { state.typeBar(from: Self.short(bar)) } label: {
                        Group {
                            if usual { Image(systemName: "keyboard") } else { Text(Self.short(bar)).monospacedDigit() }
                        }
                        .modifier(BarPill(on: !usual))
                    }
                    .buttonStyle(.press)
                    .accessibilityLabel(usual ? "Another bar" : "\(Self.short(bar)) \(plateUnit) bar, type another")
                    .transition(Theme.sweep)
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .animation(Theme.quick, value: bar)
        .onChange(of: state.typed.text) { _, now in
            // From 5 on: the first digit of 25 is no bar.
            guard typing, let typed = NumberField.typedWeight(now)??.value, (5...200).contains(typed), typed != bar else { return }
            model.setBar(loading.name, typed, unit: plateUnit)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Bars")
    }

    private var drawing: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            BarDrawing(plates: marked, colored: model.prefs.weekColors, height: fit == .short ? (picking ? 0.36 : 0.6) : (picking ? 0.9 : 1.2),
                       thickness: fit == .short ? 1 : 1.2, holdsNumbers: !load.plates.isEmpty, tap: tap)
                .padding(.vertical, 2)
                // In the middle; a bar too long for the card starts at its left edge and scrolls.
                .frame(minWidth: room)
                .modifier(OpensPlates(building: building, sum: sum, open: { state.build() }))
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { room = $0 }
        .scrollBounceBehavior(.basedOnSize)
    }

    /// The plate put on last stands out while more are put on.
    private var marked: [ShownPlate] {
        guard let newest = loading.newest, shown.indices.contains(newest) else { return shown }
        var plates = shown
        plates[newest].mark = .on
        return plates
    }

    /// On a plate: off it goes once the plates are up on the pad. Before, a tap anywhere on the bar brings them up.
    private func tap(_ index: Int) {
        guard building else { return state.build() }
        guard load.plates.indices.contains(index) else { return }
        // That very one slides off, not the last of its size.
        if shown.indices.contains(index) {
            withAnimation(UIAccessibility.isReduceMotionEnabled ? nil : Self.slide) { _ = shown.remove(at: index) }
        }
        Haptics.lightTap()
        loading.take(index)
    }

    /// An empty bar is named once its plates have gone: its name and their numbers take turns, and with both there the
    /// card jumped up and came back down.
    private var named: Bool { shown.isEmpty && load.plates.isEmpty }

    /// The plates' numbers stand under them, so only an empty bar is named.
    private func words(centered: Bool) -> some View {
        VStack(alignment: centered ? .center : .leading, spacing: 4) {
            if named {
                Text(sum)
                    .font(.title3.weight(.bold))
                    .transition(Theme.unfold)
            }
            Text(status)
                .font(.body.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
                .rolls(status, past: Theme.lines)
        }
        .multilineTextAlignment(centered ? .center : .leading)
        .frame(maxWidth: centered ? .infinity : nil)
        .fontDesign(.rounded)
        .animation(Theme.quick, value: named)
        .animation(Theme.quick, value: status)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Each side: \(sum). \(status)")
    }

    /// The plates' numbers under them say the sum; only a load that comes up light gets a word, under the switch.
    /// Always as tall as with plates on and a word under the switch: both go and come back when the plates are changed for
    /// others, and the whole card dropped and rose with them.
    private var row: some View {
        HStack(spacing: 10) {
            BarDrawing(plates: [ShownPlate(id: 0, spec: PlateSpec(size: 45, unit: "lb"))], colored: false, height: 0.36,
                       thickness: 0.6)
                .padding(.vertical, 2)
            VStack(spacing: 2) {
                UnitSwitch(unit: .constant(plateUnit))
                Text("0").font(.caption2.weight(.semibold)).fontDesign(.rounded)
            }
        }
        .frame(maxWidth: .infinity)
        .hidden()
        .overlay {
            // No room for both: the bars take the place of the plates until one is picked.
            ZStack {
                if picking {
                    HStack(spacing: 8) {
                        bars
                        Button { state.closeBars() } label: {
                            Image(systemName: "chevron.up").font(.body.weight(.bold))
                                .frame(width: Theme.tap, height: Theme.tap)
                                .contentShape(Circle())
                        }
                        .buttonStyle(.press)
                        .accessibilityLabel("Close")
                    }
                    .transition(Theme.sweep)
                } else {
                    rowParts.transition(Theme.sweep)
                }
            }
        }
    }

    private var rowParts: some View {
        HStack(spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                BarDrawing(plates: marked, colored: model.prefs.weekColors, height: 0.36, thickness: 0.6, gap: 5, tap: tap)
                    .padding(.vertical, 2)
                    .frame(minWidth: room, alignment: .leading)
                    .modifier(OpensPlates(building: building, sum: "\(sum). \(status)", open: { state.build() }))
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { room = $0 }
            .scrollBounceBehavior(.basedOnSize)
            VStack(alignment: .trailing, spacing: 2) {
                HStack(spacing: 6) {
                    barButton("\(Self.short(bar)) \(plateUnit)")
                    UnitSwitch(unit: Binding(get: { plateUnit }, set: { state.unit = $0 }))
                }
                if let light {
                    Text(light)
                        .font(.caption2.weight(.semibold))
                        .fontDesign(.rounded)
                        .foregroundStyle(Theme.mid)
                        .fixedSize()
                        .contentTransition(.numericText())
                        .transition(Theme.grow(.trailing))
                }
            }
            .animation(Theme.quick, value: light)
        }
    }

    /// "2 lb light" when the plates can't make the typed weight, "Under the bar" below the empty bar.
    private var light: String? {
        if load.underBar { return "Under the bar" }
        return load.short > 0 ? "\(Self.short(load.short)) \(plateUnit) light" : nil
    }

    /// "45 + 45 + 10", or "Empty bar".
    private var sum: String {
        load.plates.isEmpty ? "Empty bar" : load.plates.map(jsNumber).joined(separator: " + ")
    }

    /// "245 lb = 111.13 kg", then how far under the typed weight the closest load is ("110 kg = 242.51 lb, 1.1 kg light").
    private var status: String {
        let u = plateUnit
        if load.underBar { return "Lighter than the \(Self.short(load.bar)) \(u) bar" }
        let other = u == "kg" ? "lb" : "kg"
        let converted = load.loaded * (other == "kg" ? 0.45359237 : 1 / 0.45359237)
        let both = "\(Self.short(load.loaded)) \(u) = \(Self.short(converted)) \(other)"
        guard load.short > 0 else { return both }
        return "\(both), \(Self.short(load.short)) \(u) light"
    }

    private static func short(_ n: Double) -> String { jsNumber((n * 100).rounded() / 100) }

    /// Takes off the plates that changed, then puts the new ones on one at a time.
    private func place(animated: Bool) {
        sliding?.cancel()
        let want = load.plates.map { PlateSpec(size: $0, unit: plateUnit) }
        var keep = 0
        while keep < shown.count, keep < want.count, shown[keep].spec == want[keep] { keep += 1 }
        // Reduce Motion: the plates change in place, with no slide.
        guard animated, !UIAccessibility.isReduceMotionEnabled else {
            if animated, shown.map(\.spec) != want { Haptics.lightTap() }
            shown = want.map { ShownPlate(spec: $0) }
            return
        }
        let removing = keep < shown.count
        if removing {
            withAnimation(Theme.motion(Self.slide)) { shown.removeSubrange(keep...) }
        }
        let adding = want[keep...]
        // One tap for the whole change, not one per plate: typing or holding + would buzz in bursts.
        if removing || !adding.isEmpty { Haptics.lightTap() }
        guard !adding.isEmpty else { return }
        sliding = Task { @MainActor in
            for (i, spec) in adding.enumerated() {
                if i > 0 || removing { try? await Task.sleep(for: .milliseconds(60)) }
                if Task.isCancelled { return }
                withAnimation(Theme.motion(Self.slide)) { shown.append(ShownPlate(spec: spec)) }
            }
        }
    }

    /// Its own curve: a heavier spring reads as a plate sliding on. A fade under Reduce Motion (`Theme.motion`).
    static let slide = Animation.spring(duration: 0.45, bounce: 0.24)
}

/// The drawing of the bar as a button that brings the plates up; once they are, every plate on it is one.
private struct OpensPlates: ViewModifier {
    let building: Bool
    let sum: String
    let open: () -> Void

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .onTapGesture(perform: open)
            .accessibilityElement(children: building ? .contain : .ignore)
            .accessibilityLabel("Each side: \(sum)")
            .accessibilityAddTraits(building ? [] : .isButton)
            .accessibilityHint(building ? "" : "Shows plates to put on")
    }
}

/// One of the bars to pick from.
private struct BarPill: ViewModifier {
    let on: Bool

    func body(content: Content) -> some View {
        content
            .font(.body.weight(.semibold))
            .fontDesign(.rounded)
            .lineLimit(1)
            .minimumScaleFactor(0.65)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: Theme.tap)
            .contentShape(Capsule())
            .picked(on, in: Capsule())
    }
}

/// The plates for the set coming next, on the rest timer: small, or larger with what comes off and goes on.
struct NextPlates: View {
    let steps: [PlateChange.Step]
    let unit: String
    /// One size of the larger drawing, 0 the largest, for a card that sees itself what fits.
    var large: Int?
    @EnvironmentObject private var model: AppModel

    var body: some View {
        // Known by their place on the bar: they are worked out again with every change, and must hold still.
        let plates = steps.enumerated().map {
            ShownPlate(id: $0, spec: PlateSpec(size: $1.size, unit: unit), mark: $1.mark)
        }
        Group {
            switch large {
            case 0?: drawing(plates, height: 0.57, thickness: 0.5, numbers: 12)
            case 1?: drawing(plates, height: 0.49, thickness: 0.4)
            case .some: drawing(plates, height: 0.42, thickness: 0.3)
            case nil:
                // Many plates stand closer; more than fit are left out whole, never cut.
                ViewThatFits(in: .horizontal) {
                    drawing(plates, height: 0.49, thickness: 0.6)
                    drawing(plates, height: 0.42, thickness: 0.4)
                    Color.clear.frame(width: 0, height: 0)
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityHidden(true)
    }

    private func drawing(_ plates: [ShownPlate], height: CGFloat, thickness: CGFloat, numbers: CGFloat = 11) -> some View {
        BarDrawing(plates: plates, colored: model.prefs.weekColors, height: height, thickness: thickness,
                   gap: large == nil ? 2 : 3, numbers: numbers)
            .fixedSize()
    }
}

private struct PlateSpec: Equatable {
    let size: Double
    let unit: String
}

private struct ShownPlate: Identifiable, Equatable {
    var id: AnyHashable = UUID()
    let spec: PlateSpec
    var mark = PlateChange.Mark.stays
}

/// The bar, collar and plates. Every plate sits in a column with its number under it, so the numbers are always
/// on one line, and each column is at least as wide as its number.
private struct BarDrawing: View {
    let plates: [ShownPlate]
    let colored: Bool
    /// Shares of the full-size drawing, for the smaller fits.
    var height: CGFloat = 1
    var thickness: CGFloat = 1
    var gap: CGFloat = 2
    var numbers: CGFloat = 15
    /// Keeps the line of numbers while the plates are changed for others and there are none for a moment.
    var holdsNumbers = false
    /// A tap on a plate, by its place; nil for a drawing only to look at.
    var tap: ((Int) -> Void)?

    /// The tallest plate's height at full size; the others are a share of it.
    @ScaledMetric(relativeTo: .body) private var fullHeight: CGFloat = 116
    private var tallest: CGFloat { fullHeight * height }

    var body: some View {
        HStack(alignment: .top, spacing: gap) {
            // A short stub of bar, then the collar.
            VStack(spacing: height < 0.6 ? 4 : 6) {
                Color.clear.frame(width: 10, height: tallest)
                if holdsNumbers {
                    Text("0").font(.system(size: numbers, weight: .bold, design: .rounded)).fixedSize().hidden()
                }
            }
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(Color(light: 0x8E8E93, dark: 0x8E8E93))
                .frame(width: 10, height: min(30, tallest * 0.6))
                .frame(height: tallest)
            ForEach(Array(plates.enumerated()), id: \.element.id) { i, plate in
                column(plate.spec, plate.mark)
                    .contentShape(Rectangle())
                    .onTapGesture { tap?(i) }
                    .allowsHitTesting(tap != nil)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(jsNumber(plate.spec.size)) \(plate.spec.unit) plate")
                    .accessibilityHint("Takes it off")
                    .accessibilityAddTraits(.isButton)
                    .transition(Theme.transition(.offset(x: 56).combined(with: Theme.grow())))
            }
            // The sleeve ends just past the last plate.
            Color.clear.frame(width: 12, height: tallest)
        }
        .background(alignment: .topLeading) {
            Capsule()
                .fill(Color(light: 0x8E8E93, dark: 0x636366))
                .frame(height: bar)
                .padding(.top, (tallest - bar) / 2)
        }
    }

    /// The bar itself, thinner in the small drawings.
    private var bar: CGFloat { height < 0.6 ? 6 : 10 }

    /// A plate that comes off is an outline with its number struck out; one that goes on is orange.
    private func column(_ spec: PlateSpec, _ mark: PlateChange.Mark) -> some View {
        let look = PlateLook(spec)
        let height = tallest * look.height
        let width = look.thickness * thickness
        let fill = mark == .on ? Theme.timer : colored ? look.color : look.plain
        let shape = RoundedRectangle(cornerRadius: min(width, height) * 0.24, style: .continuous)
        return VStack(spacing: self.height < 0.6 ? 4 : 6) {
            Group {
                if mark == .off {
                    // Over the bar, which would run through it.
                    shape.fill(Theme.tile)
                        .overlay { shape.strokeBorder(Theme.mid, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])) }
                } else {
                    shape.fill(fill)
                        .overlay { shape.strokeBorder(Theme.text.opacity(0.16), lineWidth: 1) }
                }
            }
            .frame(width: width, height: height)
            .frame(height: tallest)
            Text(jsNumber(spec.size))
                .strikethrough(mark == .off)
                .font(.system(size: numbers, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(mark == .on ? Theme.restOver : mark == .off ? Theme.mid : Theme.text)
                .fixedSize()
        }
        .frame(minWidth: width)
    }
}

/// How a plate is drawn: the "easy to read" sizes Henry picked. Real order and proportions for the big plates; the
/// small ones are kept big enough to see and to fit their number.
private struct PlateLook {
    let height: CGFloat
    let thickness: CGFloat
    let color: Color
    let plain: Color

    private static let blue = Color(hex: 0x2F6BFF), yellow = Color(hex: 0xFFCC00), green = Color(hex: 0x30D158),
                       red = Color(hex: 0xFF453A), white = Color(hex: 0xF2F2F7), silver = Color(hex: 0xAEAEB2)
    /// Plain: the big plates near white (a light gray in Light mode), the change plates a mid gray.
    private static let plainBig = Color(light: 0xC7C7CC, dark: 0xE5E5EA)
    private static let plainSmall = Color(light: 0x8E8E93, dark: 0x8E8E93)

    init(_ spec: PlateSpec) {
        let lb = spec.unit != "kg"
        // Competition colors for kg; lb plates have no standard, so the closest lb plate takes the kg color.
        switch (lb, spec.size) {
        case (true, 45):   (height, thickness, color) = (1, 44, Self.blue)
        case (true, 35):   (height, thickness, color) = (0.88, 40, Self.yellow)
        case (true, 25):   (height, thickness, color) = (0.76, 36, Self.green)
        case (true, 10):   (height, thickness, color) = (0.62, 30, Self.white)
        case (true, 5):    (height, thickness, color) = (0.5, 26, Self.red)
        case (true, _):    (height, thickness, color) = (0.4, 28, Self.silver)
        case (false, 25):  (height, thickness, color) = (1, 44, Self.red)
        case (false, 20):  (height, thickness, color) = (0.94, 42, Self.blue)
        case (false, 15):  (height, thickness, color) = (0.86, 38, Self.yellow)
        case (false, 10):  (height, thickness, color) = (0.74, 34, Self.green)
        case (false, 5):   (height, thickness, color) = (0.58, 28, Self.white)
        case (false, 2.5): (height, thickness, color) = (0.46, 28, Self.red)
        default:           (height, thickness, color) = (0.4, 36, Self.silver)
        }
        plain = spec.size >= 10 ? Self.plainBig : Self.plainSmall
    }
}

/// lb | kg, for the plates only: the weight typed keeps its own unit.
private struct UnitSwitch: View {
    @Binding var unit: String

    var body: some View {
        HStack(spacing: 2) {
            option("lb")
            option("kg")
        }
        .padding(3)
        .background(Theme.text.opacity(0.1), in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Plates in")
    }

    private func option(_ value: String) -> some View {
        let on = unit == value
        return Button {
            withAnimation(Theme.snappy) { unit = value }
        } label: {
            Text(value)
                .font(.body.weight(.bold))
                .fontDesign(.rounded)
                .frame(minWidth: 48, minHeight: Theme.tap)
                .picked(on, in: Capsule(), off: .clear)
                .contentShape(Capsule())
        }
        .buttonStyle(.press)
        .accessibilityLabel(value == "kg" ? "Kilograms" : "Pounds")
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// A whole barbell seen from the side, for the plates button on the weight tile.
struct BarbellGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 24
        let x0 = rect.midX - 12 * s, y0 = rect.midY - 12 * s
        func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: CGFloat) -> CGRect {
            CGRect(x: x0 + x * s, y: y0 + y * s, width: w * s, height: h * s)
        }
        var p = Path()
        p.addRoundedRect(in: r(1, 11.1, 22, 1.8, 0), cornerSize: CGSize(width: 0.9 * s, height: 0.9 * s))
        for (x, y, w, h) in [(4.0, 6.0, 2.6, 12.0), (7.2, 8.5, 1.8, 7.0), (17.4, 6.0, 2.6, 12.0), (15.0, 8.5, 1.8, 7.0)] {
            p.addRoundedRect(in: r(x, y, w, h, 0), cornerSize: CGSize(width: 0.9 * s, height: 0.9 * s))
        }
        return p
    }
}

/// Lifts that get the bar loader: barbell lifts, and names that don't say what they're done with.
func loadsPlates(_ name: String?) -> Bool {
    guard let name else { return false }
    let kind = equipment(name)
    return kind == .barbell || kind == nil
}
