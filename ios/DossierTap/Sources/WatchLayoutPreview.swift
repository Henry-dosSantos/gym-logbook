import DossierLink
import SwiftUI

/// A small drawing of the Apple Watch app's logging screen, for Settings and the walkthrough. Black screen, gray round
/// buttons, white Log set: orange stays an accent (the selected number in One at a time).
struct WatchLayoutPreview: View {
    let layout: String
    var width: CGFloat = 120

    private var scale: CGFloat { width / 120 }
    private let gray = Color(white: 0.2)

    var body: some View {
        VStack(spacing: 5 * scale) {
            Text("Bench · Set 3 of 4")
                .font(.system(size: 8 * scale, weight: .semibold))
                .foregroundStyle(Color(white: 0.65))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            if layout == WatchLayout.both { both } else { one }
            Text("Log set")
                .font(.system(size: 11 * scale, weight: .heavy, design: .rounded))
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity)
                .frame(height: 22 * scale)
                .background(.white, in: Capsule())
        }
        .padding(.horizontal, 9 * scale)
        .padding(.vertical, 12 * scale)
        .frame(width: width, height: width * 1.2)
        .background(.black, in: RoundedRectangle(cornerRadius: 28 * scale, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 28 * scale, style: .continuous)
                .strokeBorder(Color(white: 0.28), lineWidth: 4 * scale)
        }
        .foregroundStyle(.white)
        .accessibilityHidden(true)
    }

    /// One at a time: the weight/reps switch, the big number, two wide buttons.
    private var one: some View {
        VStack(spacing: 4 * scale) {
            HStack(spacing: 0) {
                Text("185 lb")
                    .frame(maxWidth: .infinity, minHeight: 15 * scale)
                    .background(Color(white: 0.32), in: Capsule())
                    .overlay { Capsule().strokeBorder(Theme.accent, lineWidth: 1.2 * scale) }
                Text("8 reps")
                    .foregroundStyle(Color(white: 0.6))
                    .frame(maxWidth: .infinity, minHeight: 15 * scale)
            }
            .font(.system(size: 7.5 * scale, weight: .bold))
            .padding(2 * scale)
            .background(Color(white: 0.12), in: Capsule())
            Text("185")
                .font(.system(size: 22 * scale, weight: .heavy, design: .rounded))
            HStack(spacing: 4 * scale) {
                wide("minus")
                wide("plus")
            }
        }
    }

    /// Both at once: weight and reps rows, each with round − and +.
    private var both: some View {
        VStack(spacing: 4 * scale) {
            row("185", "lb")
            row("8", "reps")
        }
    }

    private func wide(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 11 * scale, weight: .bold))
            .frame(maxWidth: .infinity)
            .frame(height: 24 * scale)
            .background(gray, in: Capsule())
    }

    private func row(_ value: String, _ unit: String) -> some View {
        HStack(spacing: 2 * scale) {
            round("minus")
            VStack(spacing: 0) {
                Text(value).font(.system(size: 17 * scale, weight: .heavy, design: .rounded))
                Text(unit).font(.system(size: 6.5 * scale)).foregroundStyle(Color(white: 0.65))
            }
            .frame(maxWidth: .infinity)
            round("plus")
        }
    }

    private func round(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 10 * scale, weight: .bold))
            .frame(width: 26 * scale, height: 26 * scale)
            .background(gray, in: Circle())
    }
}
