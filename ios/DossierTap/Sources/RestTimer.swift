import SwiftUI

enum RestFormat {
    /// 84 -> "1:24".
    static func clock(_ seconds: Int) -> String {
        let s = max(0, seconds)
        return "\(s / 60):" + (s % 60 < 10 ? "0" : "") + "\(s % 60)"
    }
}

extension AppModel {
    /// "Bench · 275 lb for 5 reps": the set the buttons are building, for the timer sheet and the notification.
    var restNextText: String? {
        guard let current else { return nil }
        return "\(current) · \(Format.set(draft, units: prefs.units))"
    }
}

/// A ring that drains as the rest runs out. Redrawn every frame (every second under Reduce Motion), so it moves
/// smoothly without being animated by hand.
struct RestRing: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let size: CGFloat
    let lineWidth: CGFloat
    var track: Color = Theme.tile

    var body: some View {
        if reduceMotion {
            TimelineView(.periodic(from: .now, by: 1)) { context in ring(at: context.date) }
        } else {
            TimelineView(.animation) { context in ring(at: context.date) }
        }
    }

    private func ring(at date: Date) -> some View {
        var fraction = 0.0
        if let end = model.restEnds, model.restTotal > 0 {
            fraction = max(0, min(1, end.timeIntervalSince(date) / model.restTotal))
        }
        return ZStack {
            Circle().stroke(track, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(Theme.text, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
    }
}

/// The big timer: ring, seconds, the set coming next, and -15 / Skip / +15.
struct RestTimerSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 18) {
            ZStack {
                RestRing(size: 240, lineWidth: 14)
                Text(RestFormat.clock(model.restRemaining))
                    .font(Theme.number(64))
                    .monospacedDigit()
                    .contentTransition(.numericText(countsDown: true))
            }
            .padding(.top, 28)

            if let next = model.restNextText {
                Text(next)
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }

            GlassEffectContainer(spacing: 16) {
                HStack(spacing: 16) {
                    Button {
                        withAnimation(Theme.spring) { model.addRest(-15) }
                    } label: {
                        Text("\u{2212}15")
                    }
                    .buttonStyle(GlassCircleStyle(size: 64))
                    .accessibilityLabel("15 seconds less")

                    Button("Skip") {
                        model.skipRest()
                        dismiss()
                    }
                    .buttonStyle(PrimaryButtonStyle(height: 64, fullWidth: false))

                    Button {
                        withAnimation(Theme.spring) { model.addRest(15) }
                    } label: {
                        Text("+15")
                    }
                    .buttonStyle(GlassCircleStyle(size: 64))
                    .accessibilityLabel("15 seconds more")
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .animation(reduceMotion ? nil : Theme.spring, value: model.restRemaining)
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        // The ring has run out: let it sit empty for a moment, then close.
        .onChange(of: model.restFinished) { _, _ in
            Task {
                try? await Task.sleep(for: .milliseconds(600))
                dismiss()
            }
        }
    }
}
