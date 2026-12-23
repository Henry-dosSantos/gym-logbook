import SwiftUI
import UIKit

// How a workout day looks, in the week on Today and in History's month: done is filled with the day's solid color,
// coming is a solid outline in the same color. Nothing is dotted and nothing says Suggested: a coming day is simply the
// plan until it is changed. With workout colors off (Settings), both are gray.

/// A done or coming day's shape. Its middle closes when the day is done, so the outline fills up instead of fading over.
struct DayMark<S: InsettableShape>: View {
    let shape: S
    let done: Bool
    let fill: Color
    let line: Color
    /// What is behind it, which shows through the middle of an outline.
    let behind: Color

    var body: some View {
        shape.fill(done ? fill : line)
            .overlay { shape.inset(by: 1.75).fill(behind).scaleEffect(done ? 0 : 1) }
    }
}

/// On today once its workout is logged: today keeps its own look all day, so its place in the week can't say it.
struct DayCheck: View {
    let color: Color
    let ink: Color
    /// The page's color, as a thin edge between the check and what it stands on.
    let behind: Color
    var size: CGFloat = 18

    var body: some View {
        Image(systemName: "checkmark")
            .font(.system(size: size * 0.5, weight: .black))
            .foregroundStyle(ink)
            .frame(width: size, height: size)
            .background(color, in: Circle())
            .padding(2)
            .background(behind, in: Circle())
            .accessibilityHidden(true)
    }
}

extension Color {
    /// The gray of a done day when workout colors are off. White reads on it in both modes.
    static let plainDay = Color(light: 0x6B6B72, dark: 0x5B5B61)

    /// Black or white, whichever reads better on this color.
    var inkOnTop: Color {
        let color = UIColor(self)
        return Color(uiColor: UIColor { traits in
            let light = color.resolvedColor(with: traits).luminance
            return 1.05 / (light + 0.05) > (light + 0.05) / 0.05 ? .white : .black
        })
    }

    /// This color, made darker or lighter only as far as it takes to read as small text on `ground`: a palette's
    /// yellow or green was too faint for that on a white page.
    func readable(on ground: Color) -> Color {
        let color = UIColor(self), ground = UIColor(ground)
        return Color(uiColor: UIColor { traits in
            let base = color.resolvedColor(with: traits), under = ground.resolvedColor(with: traits).luminance
            let end: UIColor = under > 0.18 ? .black : .white
            for step in 0...20 {
                let mixed = base.mixed(with: end, CGFloat(step) / 20)
                let light = mixed.luminance
                if (max(light, under) + 0.05) / (min(light, under) + 0.05) >= 4.5 { return mixed }
            }
            return end
        })
    }
}

private extension UIColor {
    private var parts: (red: CGFloat, green: CGFloat, blue: CGFloat) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return (r, g, b)
    }

    /// WCAG relative luminance.
    var luminance: CGFloat {
        func linear(_ part: CGFloat) -> CGFloat {
            let c = min(1, max(0, part))
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        let p = parts
        return 0.2126 * linear(p.red) + 0.7152 * linear(p.green) + 0.0722 * linear(p.blue)
    }

    func mixed(with other: UIColor, _ amount: CGFloat) -> UIColor {
        let a = parts, b = other.parts
        return UIColor(red: a.red + (b.red - a.red) * amount, green: a.green + (b.green - a.green) * amount,
                       blue: a.blue + (b.blue - a.blue) * amount, alpha: 1)
    }
}
