import Foundation
@testable import Model
import SwiftUI

/// Workout colors: palettes that are gone, and Custom with the wheel's colors.
@MainActor func colors() {
    let m = opened()
    func expect(_ holds: Bool, _ what: String) { if !holds { fail(what) } }
    m.setSplit(.pushPullLegs)
    m.setWeekColors(true)
    expect(DayPalette.all.map(\.id) == ["classic", "colorblind"], "the palettes are \(DayPalette.all.map(\.name))")
    // Whoever had one of these gets Classic, and no two days the same color in it.
    m.setDayColor("Push", slot: 4)
    for gone in ["neon", "jewel", "soft", "pastel"] {
        m.setColorPalette(gone)
        let now = m.dayColorScheme
        expect(now.palette == .classic && now.slot("Push") == 4, "\(gone) doesn't become Classic with the days' own places")
        expect(Set(["Push", "Pull", "Legs"].map(now.slot)).count == 3, "\(gone): two days share a color")
    }
    // Turned on, Custom changes nothing until a color is chosen, whatever palette was on.
    m.setColorPalette("colorblind")
    let before = ["Push", "Pull", "Legs"].map(m.dayColorScheme.color)
    m.setCustomColors()
    expect(["Push", "Pull", "Legs"].map(m.dayColorScheme.color) == before, "Custom changed a color by itself")
    m.setCustomColor("Push", 0x12AB9F)
    expect(m.dayColorScheme.color("push") == Color(hex: 0x12AB9F), "the chosen color isn't the one shown")
    expect(["Pull", "Legs"].map(m.dayColorScheme.color) == Array(before.dropFirst()), "another workout's color changed too")
    // A palette puts it away, Custom brings it back, and a new name and a restart keep it.
    m.setColorPalette("colorblind")
    expect(["Push", "Pull", "Legs"].map(m.dayColorScheme.color) == before, "the palette still shows the chosen color")
    m.setCustomColors()
    m.renameDayName("Push", to: "Chest day")
    expect(m.dayColorScheme.color("Chest day") == Color(hex: 0x12AB9F), "a renamed workout lost its color")
    Disk.finish()
    expect(AppModel().dayColorsShown?.color("Chest day") == Color(hex: 0x12AB9F), "the color is gone after opening the app again")
    expect(Prefs().restoring(m.prefs.forBackup).customDayColors == m.prefs.customDayColors, "a backup doesn't carry the colors")
    print("Workout colors: old palettes become Classic, and the wheel's colors stay with their workouts.")
}
