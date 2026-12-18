import SwiftUI

enum RestFormat {
    /// 84 -> "1:24".
    static func clock(_ seconds: Int) -> String {
        let s = max(0, seconds)
        return "\(s / 60):" + (s % 60 < 10 ? "0" : "") + "\(s % 60)"
    }

    /// 84 -> "1 minute 24 seconds", for VoiceOver.
    static func spoken(_ seconds: Int) -> String {
        let s = max(0, seconds)
        var parts: [String] = []
        if s / 60 > 0 { parts.append(s / 60 == 1 ? "1 minute" : "\(s / 60) minutes") }
        if s % 60 > 0 || s == 0 { parts.append(s % 60 == 1 ? "1 second" : "\(s % 60) seconds") }
        return parts.joined(separator: " ")
    }
}

extension AppModel {
    /// "Bench · 275 lb for 5 reps": the set the buttons are building, for the timer sheet and the notification.
    var restNextText: String? {
        guard let current else { return nil }
        return "\(current) · \(Format.set(displaySet(draft), units: liftUnit))"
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
                .stroke(Theme.timer, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
    }
}

/// The big timer: the ring is the content. Under it the set coming next, then -15 / +15 as small glass capsules
/// and Skip on its own row, so a missed -15 or +15 never ends the rest. No primary button here.
struct RestTimerSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var clockSize: CGFloat = 64

    var body: some View {
        GeometryReader { geo in
            content(ring: min(max(min(geo.size.width, geo.size.height) * 0.6, 200), 360))
        }
        .padding(.horizontal, Theme.margin)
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

    /// The ring is 60% of the smaller side (200 to 360 pt) and the digits scale with it.
    private func content(ring: CGFloat) -> some View {
        VStack(spacing: Theme.section) {
            ZStack {
                RestRing(size: ring, lineWidth: 14 * ring / 240)
                Text(RestFormat.clock(model.restRemaining))
                    .font(Theme.number(clockSize * ring / 240))
                    .monospacedDigit()
                    .contentTransition(.numericText(countsDown: true))
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Rest")
            .accessibilityValue("\(RestFormat.spoken(model.restRemaining)) left")
            .padding(.top, 28)

            if let next = model.restNextText {
                Text(next)
                    .font(.headline)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }

            GlassEffectContainer(spacing: Theme.group) {
                VStack(spacing: Theme.group) {
                    HStack(spacing: Theme.group) {
                        Button {
                            withAnimation(Theme.spring) { model.addRest(-15) }
                        } label: {
                            Text("\u{2212}15")
                        }
                        .buttonStyle(GlassCapsuleStyle(fullWidth: true))
                        .holdToRepeat { model.addRest(-15) }
                        .accessibilityLabel("15 seconds less")

                        Button {
                            withAnimation(Theme.spring) { model.addRest(15) }
                        } label: {
                            Text("+15")
                        }
                        .buttonStyle(GlassCapsuleStyle(fullWidth: true))
                        .holdToRepeat { model.addRest(15) }
                        .accessibilityLabel("15 seconds more")
                    }
                    Button("Skip rest") {
                        model.skipRest()
                        dismiss()
                    }
                    .buttonStyle(GlassCapsuleStyle(fullWidth: true))
                }
                .frame(maxWidth: 360)
            }
            Spacer(minLength: 0)
        }
    }
}
