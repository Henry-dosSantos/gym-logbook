import SwiftUI

/// A set of up to eight workout colors, one per slot. A split with no more days than colors gets one color per day.
struct DayPalette: Identifiable, Equatable {
    let id: String
    let name: String
    /// By slot. Picks are saved as slot numbers, so a color that was taken out leaves nil and the rest keep theirs.
    let colors: [Color?]

    /// The slots that have a color, in the order the picker shows them.
    var offered: [Int] { colors.indices.filter { colors[$0] != nil } }

    /// Only for a slot in `offered`.
    func color(_ slot: Int) -> Color { colors[slot] ?? .gray }

    // Slot 6 was iOS pink, which looks like a second red.
    static let classic = DayPalette(id: "classic", name: "Classic", colors: [
        .red, .blue, .green, .purple, .cyan, .yellow, nil, Color(hex: 0x7D7AFF)
    ])
    static let all: [DayPalette] = [
        classic,
        // Checked with protan, deutan and tritan simulation (Machado 2009): every pair stays at least ~12 CIEDE2000
        // apart in each, in both modes (the old Okabe-Ito tweak let its two blues merge at ~6). Dark mode colors
        // are lighter so they read on a dark tile; Light mode ones darker for a white tile.
        DayPalette(id: "colorblind", name: "Colorblind", colors: [
            Color(light: 0xD6343C, dark: 0xE97D05), Color(light: 0x2EA4A4, dark: 0x75D7FF),
            Color(light: 0x117414, dark: 0x1EAD79), Color(light: 0xC28E00, dark: 0xF9D419),
            Color(light: 0x0D62CB, dark: 0x1674C9), Color(light: 0x78383C, dark: 0xB25900),
            Color(light: 0x896182, dark: 0xAE8BAC), Color(light: 0x8F9676, dark: 0xB5CCC6)
        ]),
    ]

    /// Pastel, Soft, Neon and Jewel were removed; anyone who had one gets Classic, each day on the color they put there.
    static func named(_ id: String) -> DayPalette { all.first { $0.id == id } ?? classic }
}

/// Which palette color each workout gets: the user's own picks first, then a color by meaning (Push red, Pull
/// blue, Legs green in Classic), then the next free color, so every day of the split has its own. With Custom on, a color
/// chosen on the wheel goes before all of it, and a day without one keeps its color from the palette.
struct DayColors: Equatable {
    let palette: DayPalette
    /// Day key (see `key`) to palette slot, for every day of the user's split and recent days.
    let slots: [String: Int]
    /// Day key to the color from the wheel, 0xRRGGBB. Empty unless Custom is on.
    let own: [String: Int]

    /// The same key for "Upper A", "upper a" and "Upper A (light)".
    static func key(_ name: String) -> String {
        let bare = name.split(separator: "(").first.map(String.init) ?? name
        return bare.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// The slot a name gets by meaning, from its first word.
    private static let known: [String: Int] = [
        "push": 0, "chest": 0, "pull": 1, "back": 1, "legs": 2, "leg": 2, "upper": 3, "lower": 4, "cardio": 4,
        "full": 5, "core": 5, "arms": 6, "shoulders": 7, "delts": 7
    ]
    /// Where a day goes when its meaning's slot is taken or it has none: the later colors first, so a second
    /// "Upper" day does not take Push's red.
    private static let spare = [5, 6, 7, 3, 4, 0, 1, 2]

    private static func meaning(_ key: String) -> Int? {
        key.split(separator: " ").first.flatMap { known[String($0)] }
    }

    init(palette: DayPalette, days: [String], saved: [String: Int], own: [String: Int] = [:]) {
        self.palette = palette
        self.own = own
        var out: [String: Int] = [:]
        var keys: [String] = []
        for name in days {
            let k = Self.key(name)
            if !k.isEmpty, !keys.contains(k) { keys.append(k) }
        }
        // Saved picks first, so a default never takes a color the user chose for another day.
        for k in keys { if let slot = saved[k], (0..<8).contains(slot) { out[k] = slot } }
        for k in keys where out[k] == nil {
            let taken = Set(out.values)
            if let slot = Self.meaning(k), !taken.contains(slot) {
                out[k] = slot
            } else {
                out[k] = Self.spare.first { !taken.contains($0) } ?? Self.hashed(k)
            }
        }
        // Last, so only a day on a color that was taken out moves, and every other day keeps its own.
        for k in keys { if let slot = out[k] { out[k] = Self.offered(slot, in: palette, used: out.values) } }
        slots = out
    }

    /// `slot`, or the least used color (a free one while there is one) if the palette no longer has it.
    private static func offered(_ slot: Int, in palette: DayPalette, used: some Sequence<Int>) -> Int {
        guard palette.colors[slot] == nil else { return slot }
        var days: [Int: Int] = [:]
        for s in used { days[s, default: 0] += 1 }
        return spare.filter { palette.colors[$0] != nil }.min { days[$0, default: 0] < days[$1, default: 0] } ?? 0
    }

    private static func hashed(_ key: String) -> Int {
        abs(key.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }) % 8
    }

    func slot(_ name: String) -> Int {
        let k = Self.key(name)
        return slots[k] ?? Self.offered(Self.meaning(k) ?? Self.hashed(k), in: palette, used: slots.values)
    }

    func color(_ name: String) -> Color {
        own[Self.key(name)].map { Color(hex: UInt32(truncatingIfNeeded: $0) & 0xFFFFFF) } ?? palette.color(slot(name))
    }
}

extension Color {
    /// A color from the wheel (`WheelColor.hex`).
    init(saved: Int) { self.init(hex: UInt32(truncatingIfNeeded: saved) & 0xFFFFFF) }

    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }

    /// One color for Light mode and another for Dark, following the app's appearance.
    /// `lightStrong`, `darkStrong`: in their place under Increase Contrast.
    init(light: UInt32, dark: UInt32, lightStrong: UInt32? = nil, darkStrong: UInt32? = nil) {
        func ui(_ hex: UInt32) -> UIColor {
            UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                    blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        }
        self.init(uiColor: UIColor {
            let strong = $0.accessibilityContrast == .high
            return $0.userInterfaceStyle == .dark ? ui(strong ? darkStrong ?? dark : dark) : ui(strong ? lightStrong ?? light : light)
        })
    }
}

/// The user's own week, as Today draws it, over the palettes and a pill per workout: each pick shows on it at once. The
/// workout that is on has the palette's colors under the pills. Picking a color another day has swaps the two. With Custom,
/// a workout opens the color wheel instead. Used in Settings.
struct WorkoutColorPicker: View {
    @EnvironmentObject private var model: AppModel
    /// The key of the workout whose colors show; the first one until another is tapped.
    @State private var chosen: String?
    @State private var choosing: ColorToChoose?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let colors = model.dayColorScheme
        let days = model.colorDays
        let custom = model.prefs.customColors
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 4) {
                ForEach(model.weekStrip(), id: \.date) { day in
                    WeekCell(day: day, todayName: nil, tight: true, colors: colors)
                }
            }
            // On the page's own ground, as on Today: on the card its days had no tiles.
            .padding(8)
            .background(Theme.background, in: RoundedRectangle(cornerRadius: Theme.radiusSmall + 8, style: .continuous))
            .accessibilityHidden(true)
            PillFlow(spacing: 8) {
                ForEach(DayPalette.all) { palette in
                    let on = !custom && palette.id == colors.palette.id
                    palettePill(palette.name, on: on) { model.setColorPalette(palette.id) } sample: {
                        HStack(spacing: 2) {
                            ForEach(0..<3, id: \.self) { i in
                                Circle().fill(palette.color(i)).frame(width: 8, height: 8)
                            }
                        }
                    }
                }
                palettePill("Custom", on: custom) { model.setCustomColors() } sample: {
                    Circle()
                        .fill(AngularGradient(colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red], center: .center))
                        .frame(width: 16, height: 16)
                }
            }
            if let name = days.first(where: { DayColors.key($0) == chosen }) ?? days.first {
                Divider()
                PillFlow(spacing: 8) {
                    ForEach(days, id: \.self) { day in dayPill(day, on: !custom && day == name, colors, custom: custom) }
                }
                if !custom { swatches(name, colors).transition(Theme.unfold) }
            }
        }
        .cardCover(item: $choosing, swipeAnywhere: false) { workout in
            ColorWheelCard(workout) { hex in
                withAnimation(Theme.snappy) { model.setCustomColor(workout.name, hex) }
            }
        }
    }

    private func palettePill<Sample: View>(_ name: String, on: Bool, choose: @escaping () -> Void,
                                           @ViewBuilder sample: () -> Sample) -> some View {
        Button {
            Haptics.lightTap()
            withAnimation(Theme.snappy) { choose() }
        } label: {
            HStack(spacing: 6) {
                sample()
                Text(name).font(.subheadline.weight(.semibold)).fixedSize()
            }
            .padding(.horizontal, 12)
            .frame(minHeight: Theme.tap)
            .picked(on, in: Capsule(), off: Theme.text.opacity(0.1))
        }
        .buttonStyle(.press)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func dayPill(_ name: String, on: Bool, _ colors: DayColors, custom: Bool) -> some View {
        let color = colors.color(name)
        return Button {
            if custom {
                choosing = ColorToChoose(name: name, hex: color.hex(scheme))
            } else {
                Haptics.lightTap()
                withAnimation(Theme.snappy) { chosen = DayColors.key(name) }
            }
        } label: {
            HStack(spacing: 7) {
                DayMark(shape: Circle(), done: true, fill: color, line: color, behind: Theme.tile)
                    .frame(width: 14, height: 14)
                Text(name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                    .multilineTextAlignment(.leading)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: Theme.tap)
            .background(Theme.text.opacity(0.1), in: Capsule())
            .overlay { if on { Capsule().strokeBorder(Theme.text, lineWidth: 2.5).transition(Theme.grow()) } }
            .contentShape(Capsule())
        }
        .buttonStyle(.press)
        .accessibilityHint(custom ? "Opens the color wheel" : "Shows its colors")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func swatches(_ name: String, _ colors: DayColors) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(colors.palette.offered.enumerated()), id: \.element) { index, slot in
                let picked = colors.slot(name) == slot
                Button {
                    Haptics.lightTap()
                    withAnimation(Theme.snappy) { model.setDayColor(name, slot: slot) }
                } label: {
                    Circle().fill(colors.palette.color(slot))
                        .frame(width: 28, height: 28)
                        .padding(4)
                        .overlay { if picked { Circle().strokeBorder(Theme.text, lineWidth: 2.5).transition(Theme.grow()) } }
                        .frame(maxWidth: .infinity, minHeight: Theme.tap)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.press)
                .accessibilityLabel("Color \(index + 1) for \(name)")
                .accessibilityAddTraits(picked ? .isSelected : [])
            }
        }
    }
}
