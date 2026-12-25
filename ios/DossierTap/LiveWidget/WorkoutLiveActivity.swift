import ActivityKit
import SwiftUI
import WidgetKit

private typealias State = WorkoutActivityAttributes.ContentState

/// Keeps the held open Island's words clear of its round corners: iOS cut the first number of the weight off.
private let islandInset: CGFloat = 10

/// The rest between sets. The countdown and the ring are system timers, so they keep ticking after the app
/// is suspended. At zero they count on, for ten minutes, as the app's own "Rest over" does. The Lock Screen uses the system material: a clear tint on
/// iOS 26 lets Liquid Glass show the wallpaper; StandBy keeps the system default.
struct WorkoutLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivityAttributes.self) { context in
            let state = context.state
            if state.visible(state.lockScreen, stale: context.isStale) {
                LockScreenRest(state: state, stale: context.isStale)
            } else {
                Label("Dossier", systemImage: "dumbbell.fill").font(.headline).padding(14)
            }
        } dynamicIsland: { context in
            let state = context.state
            let visible = state.visible(state.island, stale: context.isStale)
            let rest: RestPhase = visible ? RestPhase(state: state, stale: context.isStale) : .idle
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: rest.symbol)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white)
                        .accessibilityLabel(visible ? (rest.isDone ? "Time to lift" : "Workout") : "Dossier")
                        .padding(.leading, islandInset)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    IslandTime(rest: rest)
                        .padding(.trailing, islandInset)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if visible {
                        RestCaption(state: state)
                            .padding(.horizontal, islandInset)
                            .padding(.bottom, 4)
                    }
                }
            } compactLeading: {
                Image(systemName: rest.symbol)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .accessibilityLabel(visible ? (rest.isDone ? "Time to lift" : "Workout") : "Dossier")
            } compactTrailing: {
                if visible {
                    if case .idle = rest {
                        if state.cardio == true {
                            Image(systemName: "waveform.path.ecg")
                        } else {
                            Text("S\(state.setNumber)").monospacedDigit().accessibilityLabel("Set \(state.setNumber)")
                        }
                    } else {
                        CompactTime(rest: rest)
                    }
                }
            } minimal: {
                MinimalRest(rest: rest)
            }
            .keylineTint(.white.opacity(0.5))
        }
    }
}

private extension WorkoutActivityAttributes.ContentState {
    func visible(_ mode: WorkoutVisibility?, stale: Bool) -> Bool {
        (mode ?? .workout).showsDetails(timerRunning: !stale && (restEnd.map { $0 > .now } ?? false))
    }
}

// MARK: - Phase

/// Counting, just finished, or not resting.
private enum RestPhase {
    case running(start: Date, end: Date)
    /// Over since then (nil from an activity started on an older build).
    case done(since: Date?)
    case idle

    init(state: State, stale: Bool) {
        if let end = state.restEnd {
            // `staleDate` is the rest's end, so a refresh at zero can swap in the bell while the app is asleep.
            if stale || end <= .now {
                self = .done(since: end)
            } else {
                let total = max(1, state.restTotal)
                self = .running(start: end.addingTimeInterval(-total), end: end)
            }
        } else if state.restDone {
            self = .done(since: state.restOver)
        } else {
            self = .idle
        }
    }

    var isDone: Bool {
        if case .done = self { return true }
        return false
    }

    var symbol: String {
        switch self {
        case .running: return "timer"
        case .done: return "bell.fill"
        case .idle: return "dumbbell.fill"
        }
    }

    var interval: ClosedRange<Date>? {
        if case .running(let start, let end) = self, end > start { return start...end }
        return nil
    }

    var over: Date? {
        if case .done(let since) = self { return since }
        return nil
    }
}

// MARK: - Lock Screen

private struct LockScreenRest: View {
    let state: State
    let stale: Bool
    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    @Environment(\.colorScheme) private var scheme

    private var rest: RestPhase { RestPhase(state: state, stale: stale) }

    /// Clear on the Lock Screen so the system glass shows through. Nil in StandBy, where the system
    /// background blends into the bezel.
    private var backgroundTint: Color? {
        showsBackground ? .clear : nil
    }

    /// Dark enough to read where the Lock Screen is light, as in the app.
    private var orange: Color {
        scheme == .light ? Color(red: 199 / 255, green: 84 / 255, blue: 0) : LivePalette.timer
    }

    /// The rest as a ring that drains, full again and still once it is over.
    @ViewBuilder private var symbol: some View {
        if let interval = rest.interval {
            RestRing(interval: interval, tint: orange)
        } else if rest.over != nil {
            Circle().strokeBorder(orange, lineWidth: 4).padding(2)
        } else {
            Image(systemName: rest.symbol)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.primary)
        }
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            symbol
                .frame(width: 28, height: 28)
                .accessibilityHidden(true)
            RestCaption(state: state, onIsland: false)
            Spacer(minLength: 8)
            if let interval = rest.interval {
                let long = interval.upperBound.timeIntervalSince(interval.lowerBound) >= 600
                timeRoom(long ? "88:88" : "8:88") {
                    Countdown(interval: interval, font: Self.digits).foregroundStyle(.primary)
                }
            } else if let since = rest.over {
                // Orange numbers were hard to read over a colorful wallpaper: only the ring is orange.
                timeRoom("+8:88") { OverTime(since: since, font: Self.digits).foregroundStyle(.primary) }
            }
        }
        .padding(14)
        .activityBackgroundTint(backgroundTint)
        .activitySystemActionForegroundColor(.primary)
    }

    private static let digits = Font.system(size: 34, weight: .semibold, design: .rounded)

    /// The room the widest time takes and no more: a running time asks for all it is offered, half the card, and a long
    /// name ended in dots beside it.
    private func timeRoom(_ widest: String, @ViewBuilder _ time: () -> some View) -> some View {
        Text(widest).font(Self.digits).monospacedDigit().lineLimit(1).fixedSize().hidden()
            .accessibilityHidden(true)
            .overlay(alignment: .trailing, content: time)
    }
}

private struct RestCaption: View {
    let state: State
    var onIsland = true

    var body: some View {
        VStack(alignment: onIsland ? .leading : .leading, spacing: 2) {
            Text(state.exercise)
                .font(.headline.weight(.semibold))
                // The Lock Screen's words share the row with the time: two lines cut a long name off there.
                .lineLimit(onIsland ? 2 : 3)
                .minimumScaleFactor(0.6)
            // An exercise that comes next may have no set planned.
            if !state.weight.isEmpty {
                Text(state.weight)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(onIsland ? AnyShapeStyle(.white.opacity(0.72)) : AnyShapeStyle(Color.primary.opacity(0.72)))
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
            }
        }
        .foregroundStyle(onIsland ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Island

private struct IslandTime: View {
    let rest: RestPhase

    var body: some View {
        Group {
            if let interval = rest.interval {
                Countdown(interval: interval, font: .system(.title, design: .rounded, weight: .semibold))
            } else if let since = rest.over {
                OverTime(since: since, font: .system(.title, design: .rounded, weight: .semibold))
                    .foregroundStyle(LivePalette.timer)
            } else if rest.isDone {
                Image(systemName: "bell.fill")
                    .font(.title2.weight(.semibold))
                    .accessibilityLabel("Time to lift")
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

private struct CompactTime: View {
    let rest: RestPhase

    var body: some View {
        if #available(iOS 27, *) {
            LimitedCompactTime(rest: rest)
        } else {
            CompactTimeBody(rest: rest, limited: false)
        }
    }
}

@available(iOS 27, *)
private struct LimitedCompactTime: View {
    let rest: RestPhase
    @Environment(\.isDynamicIslandLimitedInWidth) private var limited

    var body: some View {
        CompactTimeBody(rest: rest, limited: limited)
    }
}

private struct CompactTimeBody: View {
    let rest: RestPhase
    let limited: Bool

    var body: some View {
        Group {
            if let interval = rest.interval {
                if limited {
                    RingTime(rest: rest)
                } else {
                    Countdown(interval: interval, font: .system(.body, design: .rounded, weight: .semibold))
                        .frame(maxWidth: 56)
                }
            } else if let since = rest.over {
                if limited {
                    RingTime(rest: rest)
                } else {
                    OverTime(since: since, font: .system(.body, design: .rounded, weight: .semibold))
                        .foregroundStyle(LivePalette.timer)
                        .frame(maxWidth: 60)
                }
            } else if rest.isDone {
                Image(systemName: "bell.fill")
                    .font(.body.weight(.semibold))
                    .accessibilityLabel("Time to lift")
            }
        }
        .foregroundStyle(.white)
    }
}

/// The Lock Screen's ring with the time inside, for where the Island has room for one small circle only: beside
/// another app's activity, and on a narrow Island. Once the rest is over the ring is full and orange.
private struct RingTime: View {
    let rest: RestPhase

    /// Smaller for a rest of ten minutes or more: "10:00" was cut to "10:…".
    private var font: Font {
        let long = rest.interval.map { $0.upperBound.timeIntervalSince($0.lowerBound) >= 600 } ?? false
        return .system(size: long ? 7 : 9, weight: .bold, design: .rounded)
    }

    var body: some View {
        ZStack {
            if let interval = rest.interval {
                RestRing(interval: interval).accessibilityHidden(true)
                Countdown(interval: interval, font: font, alignment: .center).frame(width: 21)
            } else if let since = rest.over {
                Circle().strokeBorder(LivePalette.timer, lineWidth: 2).accessibilityHidden(true)
                // No plus sign, and still at 9:59: more characters would be too small to read.
                OverTime(since: since, font: font, sign: "", alignment: .center, limit: 599).frame(width: 21)
                    .accessibilityLabel("Rest over")
            }
        }
        // At 30 points the Island cut the ring flat at the top and bottom.
        .frame(width: 26, height: 26)
    }
}

private struct MinimalRest: View {
    let rest: RestPhase

    var body: some View {
        Group {
            if rest.interval != nil || rest.over != nil {
                RingTime(rest: rest)
            } else {
                Image(systemName: rest.symbol)
                    .font(.body.weight(.semibold))
                    .accessibilityLabel(rest.isDone ? "Time to lift" : "Workout")
            }
        }
        .foregroundStyle(.white)
    }
}

private struct Countdown: View {
    let interval: ClosedRange<Date>
    let font: Font
    var alignment = TextAlignment.trailing

    var body: some View {
        Text(timerInterval: interval, countsDown: true)
            .font(font)
            .monospacedDigit()
            .multilineTextAlignment(alignment)
            .contentTransition(.numericText(countsDown: true))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }
}

/// How long ago the rest ran out: "+0:24". Stands still at ten minutes, when the app stops counting too.
private struct OverTime: View {
    let since: Date
    let font: Font
    var sign = "+"
    var alignment = TextAlignment.trailing
    var limit: TimeInterval = 600

    var body: some View {
        Text("\(sign)\(Text(timerInterval: since...since.addingTimeInterval(limit), countsDown: false))")
            .font(font)
            .monospacedDigit()
            .multilineTextAlignment(alignment)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }
}

/// Drains as the rest runs out, like the app's own ring, even when the app is not running.
private struct RestRing: View {
    let interval: ClosedRange<Date>
    var tint = Color.white

    var body: some View {
        ProgressView(timerInterval: interval, countsDown: true) {
            EmptyView()
        } currentValueLabel: {
            EmptyView()
        }
        .progressViewStyle(.circular)
        .labelsHidden()
        .tint(tint)
    }
}
