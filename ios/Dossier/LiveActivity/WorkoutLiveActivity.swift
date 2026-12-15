import ActivityKit
import SwiftUI
import WidgetKit

@main
struct DossierActivityBundle: WidgetBundle {
    var body: some Widget {
        WorkoutLiveActivity()
    }
}

/// Lock Screen and Dynamic Island for the set you're resting after. The countdown and the ring are system
/// timers (`Text(timerInterval:)` and `ProgressView(timerInterval:)`), so they keep ticking with the app suspended.
struct WorkoutLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutAttributes.self) { context in
            WorkoutLockScreen(state: context.state)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    IslandSymbol(name: state.symbolName)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    IslandTrailing(state: state)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    IslandCaption(state: state)
                }
            } compactLeading: {
                IslandSymbol(name: state.symbolName)
                    .accessibilityLabel(state.ready ? "Time to lift" : "Rest")
            } compactTrailing: {
                CompactTrailing(state: state)
            } minimal: {
                MinimalRest(state: state)
            }
            .keylineTint(.white.opacity(0.5))
        }
    }
}

// MARK: - Lock Screen

/// System glass, not a painted blur. On iOS 26 the clear tint lets Liquid Glass show the wallpaper.
/// Earlier systems, and StandBy (`showsWidgetContainerBackground` false), keep the system material (`nil`).
private struct WorkoutLockScreen: View {
    let state: WorkoutAttributes.ContentState
    @Environment(\.showsWidgetContainerBackground) private var showsBackground

    private var backgroundTint: Color? {
        guard showsBackground else { return nil }
        if #available(iOS 26, *) { return .clear }
        return nil
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: state.symbolName)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(state.exercise)
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if !state.nextTarget.isEmpty {
                    Text(state.nextTarget)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            if let interval = state.restInterval, !state.ready {
                Countdown(interval: interval, font: .system(size: 34, weight: .semibold, design: .rounded))
                    .foregroundStyle(.primary)
            }
        }
        .padding(14)
        .activityBackgroundTint(backgroundTint)
        .activitySystemActionForegroundColor(.primary)
    }
}

// MARK: - Dynamic Island

private struct IslandSymbol: View {
    let name: String

    var body: some View {
        Image(systemName: name)
            .font(.title3.weight(.semibold))
            .foregroundStyle(.white)
    }
}

private struct IslandTrailing: View {
    let state: WorkoutAttributes.ContentState

    var body: some View {
        Group {
            if let interval = state.restInterval, !state.ready {
                Countdown(interval: interval, font: .system(.title, design: .rounded, weight: .semibold))
            } else if state.ready {
                Image(systemName: "bell.fill")
                    .font(.title2.weight(.semibold))
                    .accessibilityLabel("Time to lift")
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

private struct IslandCaption: View {
    let state: WorkoutAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(state.exercise)
                .font(.headline.weight(.semibold))
                .lineLimit(1)
            if !state.nextTarget.isEmpty {
                Text(state.nextTarget)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white.opacity(0.72))
                    .monospacedDigit()
                    .lineLimit(1)
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct CompactTrailing: View {
    let state: WorkoutAttributes.ContentState

    var body: some View {
        if #available(iOS 27, *) {
            LimitedCompactTrailing(state: state)
        } else {
            CompactTrailingBody(state: state, limited: false)
        }
    }
}

@available(iOS 27, *)
private struct LimitedCompactTrailing: View {
    let state: WorkoutAttributes.ContentState
    @Environment(\.isDynamicIslandLimitedInWidth) private var limited

    var body: some View {
        CompactTrailingBody(state: state, limited: limited)
    }
}

private struct CompactTrailingBody: View {
    let state: WorkoutAttributes.ContentState
    let limited: Bool

    var body: some View {
        Group {
            if let interval = state.restInterval, !state.ready {
                if limited {
                    RestRing(interval: interval).frame(width: 16, height: 16)
                } else {
                    Countdown(interval: interval, font: .system(.body, design: .rounded, weight: .semibold))
                }
            } else if state.ready {
                Image(systemName: "bell.fill")
                    .font(.body.weight(.semibold))
                    .accessibilityLabel("Time to lift")
            }
        }
        .foregroundStyle(.white)
    }
}

private struct MinimalRest: View {
    let state: WorkoutAttributes.ContentState

    var body: some View {
        Group {
            if let interval = state.restInterval, !state.ready {
                RestRing(interval: interval)
                    .frame(width: 18, height: 18)
                    .accessibilityLabel("Rest")
            } else {
                Image(systemName: state.symbolName)
                    .font(.body.weight(.semibold))
                    .accessibilityLabel(state.ready ? "Time to lift" : "Workout")
            }
        }
        .foregroundStyle(.white)
    }
}

// MARK: - Pieces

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

/// Fills as the rest elapses, so a full ring is the end of the rest even when the app is not running.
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
