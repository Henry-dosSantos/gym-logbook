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
    /// How far the ring was from its new place when the rest last changed (\u{2212}15, +15, Skip), and when that was.
    @State private var glide: (gap: Double, start: Date)?

    private struct Rest: Equatable {
        let end: Date?
        let total: TimeInterval

        func fraction(at date: Date) -> Double {
            guard let end, total > 0 else { return 0 }
            return max(0, min(1, end.timeIntervalSince(date) / total))
        }
    }

    private var rest: Rest { Rest(end: model.restEnds, total: model.restTotal) }
    private static let glideTime = 0.35

    var body: some View {
        Group {
            if reduceMotion {
                TimelineView(.periodic(from: .now, by: 1)) { context in ring(at: context.date) }
            } else {
                TimelineView(.animation) { context in ring(at: context.date) }
            }
        }
        // The ring is placed by the clock on every frame, so a changed rest used to put it somewhere else in one
        // frame. It runs from where it was to where it belongs instead.
        .onChange(of: rest) { old, new in
            guard !reduceMotion, old.end != nil else { return }
            let now = Date()
            glide = (old.fraction(at: now) + gap(at: now) - new.fraction(at: now), now)
        }
    }

    /// What is left of the last glide: all of it at the start, eased out to none.
    private func gap(at date: Date) -> Double {
        guard let glide else { return 0 }
        let left = 1 - min(1, max(0, date.timeIntervalSince(glide.start) / Self.glideTime))
        return glide.gap * left * left * left
    }

    private func ring(at date: Date) -> some View {
        let fraction = max(0, min(1, rest.fraction(at: date) + gap(at: date)))
        return ZStack {
            Circle().stroke(track, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(Theme.timer, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                // Moved by the clock alone; a tap's own animation on top would make it lag behind.
                .animation(nil, value: fraction)
        }
        .frame(width: size, height: size)
    }
}

/// The big timer: the ring is the content. Under it the set coming next, then -15 / +15 as small glass capsules
/// and Skip on its own row, so a missed -15 or +15 never ends the rest. No primary button here.
struct RestTimerSheet: View {
    @EnvironmentObject private var model: AppModel
    @CloseCard private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .largeTitle) private var clockSize: CGFloat = 64

    var body: some View {
        GeometryReader { geo in
            let horizontal = geo.size.width >= 540 && geo.size.width > geo.size.height && !typeSize.isAccessibilitySize
            let diameter = horizontal ? min(geo.size.width * 0.45, geo.size.height * 0.78)
                : min(geo.size.width * 0.8, max(180, geo.size.height - 252))
            ScrollView {
                content(ring: min(diameter, 360), horizontal: horizontal)
                    .frame(maxWidth: .infinity, minHeight: geo.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(.horizontal, Theme.margin)
        .animation(reduceMotion ? nil : Theme.spring, value: model.restRemaining)
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        // The ring has run out, or the rest was skipped from the Watch: let it sit empty for a moment, then close.
        .task(id: model.restEnds == nil) {
            guard model.restEnds == nil else { return }
            try? await Task.sleep(for: .milliseconds(600))
            if !Task.isCancelled { dismiss() }
        }
    }

    private func content(ring: CGFloat, horizontal: Bool) -> some View {
        let layout = horizontal ? AnyLayout(HStackLayout(spacing: Theme.section))
                                : AnyLayout(VStackLayout(spacing: Theme.section))
        return layout {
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
            // The stroke extends by half its width outside the ring's frame.
            .padding(12)

            VStack(spacing: Theme.section) {
                if let next = model.restNextText {
                    Text(next)
                        .font(.headline)
                        .lineLimit(3).minimumScaleFactor(0.7)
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
                            .holdToRepeat { withAnimation(Theme.spring) { model.addRest(-15) } }
                            .accessibilityLabel("15 seconds less")

                            Button {
                                withAnimation(Theme.spring) { model.addRest(15) }
                            } label: {
                                Text("+15")
                            }
                            .buttonStyle(GlassCapsuleStyle(fullWidth: true))
                            .holdToRepeat { withAnimation(Theme.spring) { model.addRest(15) } }
                            .accessibilityLabel("15 seconds more")
                        }
                        Button("Skip rest") {
                            withAnimation(Theme.spring) { model.skipRest() }
                            dismiss()
                        }
                        .buttonStyle(GlassCapsuleStyle(fullWidth: true))
                    }
                    .frame(maxWidth: 360)
                }
            }
        }
    }
}
