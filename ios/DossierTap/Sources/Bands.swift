import DossierCore
import SwiftUI

// Resistance bands: the band in the weight's place on a tile, and picking one by its color and thickness.

extension BandColor {
    /// The band's own color, the same in Light and Dark: it is a real thing in the gym.
    var fill: Color {
        let hex: UInt32 = switch self {
        case .yellow: 0xFFD60A
        case .orange: 0xFF8A1F
        case .red: 0xE5332A
        case .pink: 0xFF6FA8
        case .purple: 0x8E44D8
        case .blue: 0x1F7AF0
        case .green: 0x25A244
        case .gray: 0x8E8E93
        case .black: 0x111111
        case .white: 0xFFFFFF
        }
        return Color(light: hex, dark: hex)
    }
}

/// A stretch of the band: its color, as high as the band is thick.
private struct BandStrip: View {
    let color: BandColor?
    let thickness: BandThickness?
    /// The height of the thickest one.
    let height: CGFloat

    private var share: CGFloat {
        switch thickness {
        case .extraThin: 0.16
        case .thin: 0.32
        case .medium, nil: 0.52
        case .thick: 0.76
        case .extraThick: 1
        }
    }

    var body: some View {
        // No color picked: gray like the edge, which shows a black and a white band on any background.
        RoundedRectangle(cornerRadius: height * share * 0.3, style: .continuous)
            .fill(color?.fill ?? Color.gray)
            .overlay { RoundedRectangle(cornerRadius: height * share * 0.3, style: .continuous).strokeBorder(Color.gray, lineWidth: 1) }
            .frame(height: height * share)
            .frame(height: height)
            .accessibilityHidden(true)
    }
}

/// The band where a tile has its big number: a strip of it, and its name under that.
struct BandFace: View {
    let band: Band
    let height: CGFloat

    var body: some View {
        VStack(spacing: 4) {
            BandStrip(color: band.color, thickness: band.thickness, height: height * 0.46)
                .frame(maxWidth: 104)
            Text(band.title)
                .font(.title3.weight(.bold))
                .fontDesign(.rounded)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .rolls(band.title, alignment: .center)
        }
    }
}

/// Every color and every thickness. Tapping the picked one again clears it: a band can go by either alone.
struct BandPicker: View {
    @Binding var color: BandColor?
    @Binding var thickness: BandThickness?
    /// All colors in one line, for a card with more in it.
    var compact = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            title("Color", color?.title)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: compact ? 10 : 5), spacing: 4) {
                ForEach(BandColor.allCases, id: \.self, content: swatch)
            }
            title("Thickness", thickness?.title)
            HStack(spacing: 6) {
                ForEach(BandThickness.allCases, id: \.self, content: size)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .sensoryFeedback(.selection, trigger: color)
        .sensoryFeedback(.selection, trigger: thickness)
    }

    private func title(_ words: String, _ picked: String?) -> some View {
        HStack {
            Text(words).font(.body.weight(.semibold))
            Spacer(minLength: 8)
            Text(picked ?? "Not set").font(.body).rolls(picked ?? "", alignment: .trailing)
        }
        .accessibilityHidden(true)
    }

    private func swatch(_ one: BandColor) -> some View {
        let on = color == one, side: CGFloat = compact ? 24 : 36
        return Button {
            withAnimation(Theme.quick) { color = on ? nil : one }
        } label: {
            Circle()
                .fill(one.fill)
                .overlay { Circle().strokeBorder(Color.gray, lineWidth: 1) }
                .frame(width: side, height: side)
                // The ring comes out from behind the color it is around.
                .background { Circle().strokeBorder(Theme.text, lineWidth: 2.5).padding(on ? -5 : 2) }
                .frame(maxWidth: .infinity, minHeight: compact ? Theme.tap : 48)
                .contentShape(Rectangle())
        }
        .buttonStyle(.press)
        .accessibilityLabel(one.title)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func size(_ one: BandThickness) -> some View {
        let on = thickness == one
        return Button {
            withAnimation(Theme.quick) { thickness = on ? nil : one }
        } label: {
            VStack(spacing: 4) {
                BandStrip(color: color, thickness: one, height: compact ? 16 : 24)
                    .padding(.horizontal, 10)
                Text(one.title)
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, 4)
            }
            .frame(maxWidth: .infinity, minHeight: compact ? 50 : 64)
            .picked(on, in: RoundedRectangle(cornerRadius: 14, style: .continuous), off: Theme.tile)
            .contentShape(Rectangle())
        }
        .buttonStyle(.press)
        .accessibilityLabel(one.title)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The Weight card of an exercise done with a band. No number, so no keypad.
struct BandCard: View {
    let confirmTitle: String
    /// Which exercise and sets it is for, in the plan.
    let subtitle: String?
    /// Back to logging this exercise by weight.
    let useWeight: () -> Void
    let save: (Band) -> Void
    @CloseCard private var dismiss
    @State private var color: BandColor?
    @State private var thickness: BandThickness?
    private let band: Band?
    /// The exercise on the workout screen it is for, by key, and whether its button logs the set.
    private let workout: (lift: String, thenLogs: Bool)?

    init(band: Band?, confirmTitle: String = "Done", subtitle: String? = nil, workout: (lift: String, thenLogs: Bool)? = nil,
         useWeight: @escaping () -> Void, save: @escaping (Band) -> Void) {
        self.band = band
        self.workout = workout
        self.confirmTitle = confirmTitle
        self.subtitle = subtitle
        self.useWeight = useWeight
        self.save = save
        var (color, thickness) = (band?.color, band?.thickness)
        if let workout, case let .band(lift, _, oldColor, oldThickness)? = Unsaved.value(.card, as: KeptCard.self), lift == workout.lift {
            (color, thickness) = (oldColor.flatMap(BandColor.init), oldThickness.flatMap(BandThickness.init))
        }
        _color = State(initialValue: color)
        _thickness = State(initialValue: thickness)
    }

    private var kept: KeptCard? {
        guard let workout, color != band?.color || thickness != band?.thickness else { return nil }
        return .band(lift: workout.lift, thenLogs: workout.thenLogs, color: color?.rawValue, thickness: thickness?.rawValue)
    }

    var body: some View {
        SheetCard(title: "Band", confirmTitle: confirmTitle, onCancel: { dismiss() }, onConfirm: confirm) {
            if let subtitle {
                Text(subtitle)
                    .font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            BandPicker(color: $color, thickness: $thickness)
            // Once the card is away: it would turn into the Weight card on its way down.
            BandButton(title: "Use weight", selected: false, hint: "Logs this exercise by weight again") {
                dismiss { withAnimation(Theme.quick) { useWeight() } }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .modifier(KeepsCard(isOn: workout != nil, kept: kept))
    }

    /// Nothing picked keeps what was there.
    private func confirm() {
        guard let band = Band(color: color, thickness: thickness) else { return dismiss() }
        dismiss { save(band) }
    }
}
