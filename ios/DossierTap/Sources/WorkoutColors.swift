import SwiftUI

/// A set of eight workout colors. A split with up to eight different days gets one color per day.
struct DayPalette: Identifiable, Equatable {
    let id: String
    let name: String
    let colors: [Color]

    static let classic = DayPalette(id: "classic", name: "Classic", colors: [
        .red, .blue, .green, .purple, .cyan, .yellow, .pink, Color(hex: 0x7D7AFF)
    ])
    static let all: [DayPalette] = [
        classic,
        // Deep gem tones in Light, lit up in Dark so they still read on a dark tile.
        DayPalette(id: "jewel", name: "Jewel", colors: [
            Color(light: 0xB0122B, dark: 0xE0405A), Color(light: 0x0F4FB8, dark: 0x4C86F0),
            Color(light: 0x007A55, dark: 0x22B583), Color(light: 0x6A2BB3, dark: 0x9A63E8),
            Color(light: 0xB86E00, dark: 0xF0A830), Color(light: 0x007C89, dark: 0x1FB5C4),
            Color(light: 0xA8326E, dark: 0xDD5E9E), Color(light: 0x4B5B00, dark: 0x9CB82E)
        ]),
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

    /// Pastel, Soft and Neon were removed; anyone who had one gets Classic, with their own color per day kept.
    static func named(_ id: String) -> DayPalette { all.first { $0.id == id } ?? classic }
}

/// Which palette color each workout gets: the user's own picks first, then a color by meaning (Push red, Pull
/// blue, Legs green in Classic), then the next free color, so every day of the split has its own.
struct DayColors: Equatable {
    let palette: DayPalette
    /// Day key (see `key`) to palette slot, for every day of the user's split and recent days.
    let slots: [String: Int]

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

    init(palette: DayPalette, days: [String], saved: [String: Int]) {
        self.palette = palette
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
        slots = out
    }

    private static func hashed(_ key: String) -> Int {
        abs(key.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }) % 8
    }

    func slot(_ name: String) -> Int {
        let k = Self.key(name)
        return slots[k] ?? Self.meaning(k) ?? Self.hashed(k)
    }

    func color(_ name: String) -> Color { palette.colors[slot(name)] }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }

    /// One color for Light mode and another for Dark, following the app's appearance.
    init(light: UInt32, dark: UInt32) {
        func ui(_ hex: UInt32) -> UIColor {
            UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                    blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        }
        self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? ui(dark) : ui(light) })
    }
}

/// The user's own week, as Today draws it, over the palettes and a pill per workout: each pick shows on it at once. The
/// workout that is on has its eight colors under the pills. Picking a color another day has swaps the two. Used in
/// Settings and in setup's look page.
struct WorkoutColorPicker: View {
    @EnvironmentObject private var model: AppModel
    /// The key of the workout whose colors show; the first one until another is tapped.
    @State private var chosen: String?

    var body: some View {
        let colors = model.dayColorScheme
        let days = model.colorDays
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
                    let on = palette.id == colors.palette.id
                    Button {
                        Haptics.lightTap()
                        withAnimation(Theme.snappy) { model.setColorPalette(palette.id) }
                    } label: {
                        HStack(spacing: 6) {
                            HStack(spacing: 2) {
                                ForEach(0..<3, id: \.self) { i in
                                    Circle().fill(palette.colors[i]).frame(width: 8, height: 8)
                                }
                            }
                            Text(palette.name).font(.subheadline.weight(.semibold)).fixedSize()
                        }
                        .padding(.horizontal, 12)
                        .frame(minHeight: Theme.tap)
                        .picked(on, in: Capsule(), off: Theme.text.opacity(0.1))
                    }
                    .buttonStyle(.press)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            if let name = days.first(where: { DayColors.key($0) == chosen }) ?? days.first {
                Divider()
                PillFlow(spacing: 8) {
                    ForEach(days, id: \.self) { day in dayPill(day, on: day == name, colors) }
                }
                swatches(name, colors)
            }
        }
    }

    private func dayPill(_ name: String, on: Bool, _ colors: DayColors) -> some View {
        Button {
            Haptics.lightTap()
            withAnimation(Theme.snappy) { chosen = DayColors.key(name) }
        } label: {
            HStack(spacing: 7) {
                Circle().fill(colors.color(name)).frame(width: 14, height: 14)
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
        .accessibilityHint("Shows its colors")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func swatches(_ name: String, _ colors: DayColors) -> some View {
        HStack(spacing: 0) {
            ForEach(0..<8, id: \.self) { slot in
                let picked = colors.slot(name) == slot
                Button {
                    Haptics.lightTap()
                    withAnimation(Theme.snappy) { model.setDayColor(name, slot: slot) }
                } label: {
                    Circle().fill(colors.palette.colors[slot])
                        .frame(width: 28, height: 28)
                        .padding(4)
                        .overlay { if picked { Circle().strokeBorder(Theme.text, lineWidth: 2.5).transition(Theme.grow()) } }
                        .frame(maxWidth: .infinity, minHeight: Theme.tap)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.press)
                .accessibilityLabel("Color \(slot + 1) for \(name)")
                .accessibilityAddTraits(picked ? .isSelected : [])
            }
        }
    }
}
