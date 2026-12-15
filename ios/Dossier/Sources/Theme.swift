import CoreText
import SwiftUI
import UIKit

/// The design tokens from the top of the web app's src/styles.css. Monochrome only: no accent colours,
/// gradients, shadows or glows.
enum Theme {
    static let background = Color(hex: 0x000000)
    static let text = Color(hex: 0xF2F2F2)
    static let date = Color(hex: 0xFFFFFF)
    static let secondary = Color(hex: 0x8A8A8A)
    static let ghost = Color(red: 242 / 255, green: 242 / 255, blue: 242 / 255, opacity: 0.30)
    static let hairline = Color(hex: 0x262626)
    static let pressed = Color(hex: 0x161616)
    static let sheet = Color(hex: 0x0A0A0A)

    static let uiBackground = UIColor.black
    static let uiText = UIColor(red: 242 / 255, green: 242 / 255, blue: 242 / 255, alpha: 1)
    /// Ghost text: the text colour at 30 %.
    static let uiGhost = UIColor(red: 242 / 255, green: 242 / 255, blue: 242 / 255, alpha: 0.30)
    /// The Lint panel's highlight on the line being looked at (the web's .cm-l-focus, the hairline grey).
    static let uiFocus = UIColor(red: 38 / 255, green: 38 / 255, blue: 38 / 255, alpha: 1)

    /// Sizes 10 / 13 / 15 / 17 pt, 34 pt readout.
    static let editorSize: CGFloat = 17
    static let lineHeightMultiple: CGFloat = 1.5

    /// iOS's spring-like curve, cubic-bezier(0.32, 0.72, 0, 1).
    static func ease(_ duration: Double) -> Animation { .timingCurve(0.32, 0.72, 0, 1, duration: duration) }

    /// IBM Plex Mono when its .ttf files are bundled (see ios/README.md), else the system monospaced font.
    static func mono(_ size: CGFloat, weight: UIFont.Weight = .regular) -> UIFont {
        // Plex Mono 2.x (bundled) names its faces "IBMPlexMono" and "IBMPlexMono-SmBld"; 1.x used the longer names.
        let names = weight == .semibold
            ? ["IBMPlexMono-SmBld", "IBMPlexMono-SemiBold"]
            : ["IBMPlexMono", "IBMPlexMono-Regular"]
        for name in names {
            if let font = UIFont(name: name, size: size) { return font }
        }
        return .monospacedSystemFont(ofSize: size, weight: weight)
    }

    /// IBM Plex Mono at `size` for the default text size, scaling with Dynamic Type from the nearest text style.
    /// Falls back to the system monospaced font when Plex is not registered yet.
    static func monoFont(_ size: CGFloat, weight: UIFont.Weight = .regular) -> Font {
        let style: Font.TextStyle
        switch size {
        case 28...: style = .largeTitle
        case 20..<28: style = .title2
        case 16..<20: style = .body
        case 14..<16: style = .subheadline
        case 12..<14: style = .footnote
        default: style = .caption2
        }
        let face = mono(size, weight: weight)
        if face.fontName.hasPrefix(".") {
            return Font.system(size: size, weight: fontWeight(weight), design: .monospaced)
        }
        return Font.custom(face.fontName, size: size, relativeTo: style)
    }

    /// The editor face at the user's body size. Default content size stays 17 pt.
    static func editorFont(compatibleWith traits: UITraitCollection?) -> UIFont {
        UIFontMetrics(forTextStyle: .body).scaledFont(for: mono(editorSize), compatibleWith: traits)
    }

    private static func fontWeight(_ weight: UIFont.Weight) -> Font.Weight {
        if weight == .semibold { return .semibold }
        if weight == .bold { return .bold }
        if weight == .medium { return .medium }
        return .regular
    }

    /// Registers any .ttf / .otf files bundled with the app, so they need no Info.plist list.
    static func registerFonts() {
        for ext in ["ttf", "otf"] {
            for url in Bundle.main.urls(forResourcesWithExtension: ext, subdirectory: nil) ?? [] {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}
