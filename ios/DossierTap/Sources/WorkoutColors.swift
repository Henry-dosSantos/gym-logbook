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
        DayPalette(id: "soft", name: "Soft", colors: [
            Color(hex: 0xE07A68), Color(hex: 0x7BA4E0), Color(hex: 0x8CC58A), Color(hex: 0xB79BE0),
            Color(hex: 0x6FC2BB), Color(hex: 0xE3C878), Color(hex: 0xE08FB0), Color(hex: 0xA3AEBE)
        ]),
        DayPalette(id: "neon", name: "Neon", colors: [
            Color(hex: 0xFF2D78), Color(hex: 0x00D8FF), Color(hex: 0xA6FF3B), Color(hex: 0xA15CFF),
            Color(hex: 0xFFD23F), Color(hex: 0x2BFFC6), Color(hex: 0xFF7A4D), Color(hex: 0x5A8CFF)
        ]),
        DayPalette(id: "pastel", name: "Pastel", colors: [
            Color(hex: 0xFF9AA2), Color(hex: 0x9CC3FF), Color(hex: 0xA8E6B8), Color(hex: 0xCDB4F0),
            Color(hex: 0xFFE29A), Color(hex: 0x9EE8F0), Color(hex: 0xF8B4E2), Color(hex: 0xC9CED6)
        ]),
        // Okabe-Ito, lightened where the original is too dark on black. Days stay apart with red-green color
        // blindness.
        DayPalette(id: "colorblind", name: "Colorblind", colors: [
            Color(hex: 0xE8731A), Color(hex: 0x56B4E9), Color(hex: 0x1FB58F), Color(hex: 0xF0E442),
            Color(hex: 0xCC79A7), Color(hex: 0x6C9BFF), Color(hex: 0xD5A25C), Color(hex: 0xBBBBBB)
        ]),
    ]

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
}

/// Palette choice plus a row per workout: tap a row to pick its color. Picking a color another day has swaps the
/// two. Used in Settings and in setup's look page.
struct WorkoutColorPicker: View {
    @EnvironmentObject private var model: AppModel
    @State private var open: String?

    var body: some View {
        let colors = model.dayColorScheme
        VStack(alignment: .leading, spacing: 12) {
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
                        .foregroundStyle(on ? Theme.onText : Theme.text)
                        .background(on ? Theme.text : Theme.text.opacity(0.1), in: Capsule())
                    }
                    .buttonStyle(.press)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            ForEach(model.colorDays, id: \.self) { name in
                dayRow(name, colors)
            }
        }
    }

    @ViewBuilder
    private func dayRow(_ name: String, _ colors: DayColors) -> some View {
        let k = DayColors.key(name)
        let isOpen = open == k
        VStack(alignment: .leading, spacing: 8) {
            Button {
                Haptics.lightTap()
                withAnimation(Theme.snappy) { open = isOpen ? nil : k }
            } label: {
                HStack(spacing: 12) {
                    Circle().fill(colors.color(name)).frame(width: 26, height: 26)
                    Text(name).foregroundStyle(Theme.text)
                    Spacer(minLength: 8)
                    Text(isOpen ? "Done" : "Change").font(.subheadline).foregroundStyle(Theme.text)
                }
                .frame(minHeight: Theme.tap)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if isOpen {
                HStack(spacing: 0) {
                    ForEach(0..<8, id: \.self) { slot in
                        let picked = colors.slot(name) == slot
                        Button {
                            Haptics.lightTap()
                            withAnimation(Theme.snappy) { model.setDayColor(name, slot: slot) }
                        } label: {
                            Circle().fill(colors.palette.colors[slot])
                                .frame(width: 28, height: 28)
                                .overlay { if picked { Circle().strokeBorder(Theme.text, lineWidth: 3) } }
                                .frame(maxWidth: .infinity, minHeight: Theme.tap)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Color \(slot + 1)")
                        .accessibilityAddTraits(picked ? .isSelected : [])
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }
}
