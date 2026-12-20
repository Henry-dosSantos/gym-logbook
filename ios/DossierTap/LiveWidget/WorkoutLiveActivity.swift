import ActivityKit
import SwiftUI
import WidgetKit

private typealias State = WorkoutActivityAttributes.ContentState

/// The rest between sets. The countdown and the ring are system timers, so they keep ticking after the app
/// is suspended. At zero the symbol becomes a bell. The Lock Screen uses the system material: a clear tint on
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
                }
                DynamicIslandExpandedRegion(.trailing) {
                    IslandTime(rest: rest)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if visible { RestCaption(state: state) }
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
    case done
    case idle

    init(state: State, stale: Bool) {
        if let end = state.restEnd {
            // `staleDate` is the rest's end, so a refresh at zero can swap in the bell while the app is asleep.
            if stale || end <= .now {
                self = .done
            } else {
                let total = max(1, state.restTotal)
                self = .running(start: end.addingTimeInterval(-total), end: end)
            }
        } else if state.restDone {
            self = .done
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
}

// MARK: - Lock Screen

private struct LockScreenRest: View {
    let state: State
    let stale: Bool
    @Environment(\.showsWidgetContainerBackground) private var showsBackground

    private var rest: RestPhase { RestPhase(state: state, stale: stale) }

    /// Clear on the Lock Screen so the system glass shows through. Nil in StandBy, where the system
    /// background blends into the bezel.
    private var backgroundTint: Color? {
        showsBackground ? .clear : nil
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: rest.symbol)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 28)
                .accessibilityHidden(true)
            RestCaption(state: state, onIsland: false)
            Spacer(minLength: 8)
            if let interval = rest.interval {
                Countdown(interval: interval, font: .system(size: 34, weight: .semibold, design: .rounded))
                    .foregroundStyle(.primary)
            }
        }
        .padding(14)
        .activityBackgroundTint(backgroundTint)
        .activitySystemActionForegroundColor(.primary)
    }
}

private struct RestCaption: View {
    let state: State
    var onIsland = true

    var body: some View {
        VStack(alignment: onIsland ? .leading : .leading, spacing: 2) {
            Text(state.exercise)
                .font(.headline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(state.weight)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(onIsland ? AnyShapeStyle(.white.opacity(0.72)) : AnyShapeStyle(Color.primary.opacity(0.72)))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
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
                    RestRing(interval: interval).frame(width: 16, height: 16)
                } else {
                    Countdown(interval: interval, font: .system(.body, design: .rounded, weight: .semibold))
                        .frame(maxWidth: 56)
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

private struct MinimalRest: View {
    let rest: RestPhase

    var body: some View {
        Group {
            if let interval = rest.interval {
                RestRing(interval: interval)
                    .frame(width: 18, height: 18)
                    .accessibilityLabel("Rest")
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

    var body: some View {
        Text(timerInterval: interval, countsDown: true)
            .font(font)
            .monospacedDigit()
            .multilineTextAlignment(.trailing)
            .contentTransition(.numericText(countsDown: true))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }
}

/// Fills as the rest elapses. A full ring is the end, even when the app is not running.
private struct RestRing: View {
    let interval: ClosedRange<Date>

    var body: some View {
        ProgressView(timerInterval: interval, countsDown: false) {
            EmptyView()
        } currentValueLabel: {
            EmptyView()
        }
        .progressViewStyle(.circular)
        .labelsHidden()
        .tint(.white)
    }
}
