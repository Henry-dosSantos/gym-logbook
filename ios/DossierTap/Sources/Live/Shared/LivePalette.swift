import SwiftUI

/// Colours shared by the app, the Live Activity and the widgets (this file is compiled into both targets).
enum LivePalette {
    /// The rest timer's colour: Apple's Dark Mode systemOrange (#FF9F0A), the orange of the Clock app's timer.
    static let timer = Color(red: 255 / 255, green: 159 / 255, blue: 10 / 255)
    /// Apple's Dark Mode systemGreen (#30D158), as `Theme.reward` is in Dark Mode: a logged set and a finished rest.
    static let reward = Color(red: 48 / 255, green: 209 / 255, blue: 88 / 255)
}
