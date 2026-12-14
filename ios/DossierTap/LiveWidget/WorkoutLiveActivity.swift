import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

private typealias State = WorkoutActivityAttributes.ContentState

/// Laid out like the system's Now Playing card: an artwork tile with the title and a second line, a thin progress
/// line with the time on each side, then one row of plain glyph controls with the main action in the middle.
/// The background is a translucent tint, so the lock screen shows through the system blur (the glass look).
struct WorkoutLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivityAttributes.self) { context in
            LockScreenView(state: context.state, stale: context.isStale)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .activityBackgroundTint(Color.black.opacity(0.32))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let state = context.state
            let rest = RestPhase(state: state, stale: context.isStale)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    ArtworkTile(state: state, size: 44)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    TitleBlock(state: state)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(state.weight)
                        .font(.system(.title3, design: .rounded, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        RestRow(phase: rest)
                        ControlRow(state: state)
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                Image(systemName: state.justLogged || rest.isDone ? "checkmark" : "dumbbell.fill")
                    .foregroundStyle(state.justLogged || rest.isDone ? LivePalette.reward : .white)
            } compactTrailing: {
                if case .running(let start, let end) = rest {
                    Text(timerInterval: start...end, countsDown: true)
                        .monospacedDigit()
                        .foregroundStyle(LivePalette.timer)
                        .frame(width: 44)
                } else {
                    Text("\(state.reps)")
                        .font(.system(.body, design: .rounded, weight: .semibold))
                        .monospacedDigit()
                }
            } minimal: {
                switch rest {
                case .running(let start, let end):
                    ProgressView(timerInterval: start...end, countsDown: true,
                                 label: { EmptyView() }, currentValueLabel: { EmptyView() })
                        .progressViewStyle(.circular)
                        .tint(LivePalette.timer)
                case .done:
                    Image(systemName: "checkmark").foregroundStyle(LivePalette.reward)
                case .none:
                    Image(systemName: "dumbbell.fill")
                }
            }
        }
    }
}

// MARK: - Rest

/// Where the rest timer is: counting, just finished (green), or not shown.
private enum RestPhase {
    case running(start: Date, end: Date)
    case done
    case none

    init(state: State, stale: Bool) {
        if let end = state.restEnd {
            // Stale means the rest ran out while the app was asleep; the clock check covers a redraw just after.
            if stale || end <= .now {
                self = .done
            } else {
                self = .running(start: end.addingTimeInterval(-max(1, state.restTotal)), end: end)
            }
        } else if state.restDone {
            self = .done
        } else {
            self = .none
        }
    }

    var isDone: Bool {
        if case .done = self { return true }
        return false
    }
}

/// The thin line with elapsed time on the left and time left on the right, like a song's scrubber, in the Clock
/// app's orange; +30 at the end. When the rest is over it becomes a green check.
private struct RestRow: View {
    let phase: RestPhase

    var body: some View {
        switch phase {
        case .running(let start, let end):
            HStack(spacing: 10) {
                Text(timerInterval: start...end, countsDown: false)
                    .frame(width: 40, alignment: .leading)
                ProgressView(timerInterval: start...end, countsDown: true,
                             label: { EmptyView() }, currentValueLabel: { EmptyView() })
                    .tint(LivePalette.timer)
                HStack(spacing: 0) {
                    Text("\u{2212}")
                    Text(timerInterval: start...end, countsDown: true)
                }
                .frame(width: 46, alignment: .trailing)
                Button(intent: AddRestIntent()) {
                    Text("+30")
                        .font(.system(.footnote, design: .rounded, weight: .bold))
                        .frame(width: 44, height: 24)
                        .background(Color.white.opacity(0.18), in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add 30 seconds")
            }
            .font(.system(.footnote, design: .rounded, weight: .semibold))
            .monospacedDigit()
        case .done:
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(LivePalette.reward)
                Text("Rest done")
                Spacer(minLength: 0)
            }
            .font(.system(.footnote, design: .rounded, weight: .bold))
            .frame(height: 24)
        case .none:
            EmptyView()
        }
    }
}

// MARK: - Lock screen

private struct LockScreenView: View {
    let state: State
    let stale: Bool

    var body: some View {
        // 44 + 24 + 46 + 2 * 8 + 2 * 12 = 154 pt: inside the lock screen's 160 pt limit.
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                ArtworkTile(state: state, size: 44)
                TitleBlock(state: state)
                Spacer(minLength: 4)
                Text(state.weight)
                    .font(.system(size: 24, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .contentTransition(.numericText())
            }
            RestRow(phase: RestPhase(state: state, stale: stale))
            ControlRow(state: state)
        }
        .foregroundStyle(.white)
    }
}

/// The "album art": a rounded tile with a dumbbell, or a green check for a moment after a set is logged.
private struct ArtworkTile: View {
    let state: State
    let size: CGFloat

    var body: some View {
        Image(systemName: state.justLogged ? "checkmark" : "dumbbell.fill")
            .font(.system(size: size * 0.42, weight: .bold))
            .foregroundStyle(state.justLogged ? LivePalette.reward : .white)
            .contentTransition(.symbolEffect(.replace))
            .frame(width: size, height: size)
            .background(Color.white.opacity(0.16), in: RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
    }
}

/// The exercise as the "song title" and the set as the "artist" line. A Live Activity cannot animate on its own, so
/// a long name shrinks to fit and then truncates instead of scrolling.
private struct TitleBlock: View {
    let state: State

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(state.exercise)
                .font(.system(.headline, design: .rounded, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(setLabel)
                .font(.system(.subheadline, design: .rounded, weight: .medium))
                .lineLimit(1)
        }
    }

    /// "Set 2 of 3", or "Set 4 · extra" once past the plan (never "Set 4 of 3").
    private var setLabel: String {
        state.setNumber > state.targetSets
            ? "Set \(state.setNumber) \u{00B7} extra"
            : "Set \(state.setNumber) of \(state.targetSets)"
    }
}

/// One row of plain glyphs, spread evenly: previous exercise, fewer reps, the reps, more reps, Log (the big round
/// one, like Play), next exercise. Every target is at least 44 pt.
private struct ControlRow: View {
    let state: State

    var body: some View {
        HStack(spacing: 0) {
            Glyph(intent: PreviousExerciseIntent(), symbol: "backward.end.fill", size: 20,
                  enabled: state.previous != nil, label: "Previous exercise")
            Spacer(minLength: 0)
            Glyph(intent: RepsDownIntent(), symbol: "minus", size: 20, enabled: state.reps > 1, label: "Fewer reps")
            VStack(spacing: -2) {
                Text("\(state.reps)")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(state.reps)))
                Text(state.reps == 1 ? "rep" : "reps")
                    .font(.system(.caption2, design: .rounded, weight: .semibold))
            }
            .frame(minWidth: 40)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(state.reps == 1 ? "1 rep" : "\(state.reps) reps")
            Glyph(intent: RepsUpIntent(), symbol: "plus", size: 20, enabled: true, label: "More reps")
            Spacer(minLength: 0)
            Button(intent: LogSetIntent()) {
                Image(systemName: "checkmark")
                    .font(.system(size: 22, weight: .heavy))
                    .foregroundStyle(.black)
                    .frame(width: 46, height: 46)
                    .background(Color.white, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Log set")
            Spacer(minLength: 0)
            Glyph(intent: NextExerciseIntent(), symbol: "forward.end.fill", size: 20,
                  enabled: state.next != nil, label: "Next exercise")
        }
        .animation(.snappy(duration: 0.18), value: state.reps)
    }
}

private struct Glyph<I: AppIntent>: View {
    let intent: I
    let symbol: String
    let size: CGFloat
    let enabled: Bool
    let label: String

    var body: some View {
        Button(intent: intent) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .bold))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.3)
        .accessibilityLabel(label)
    }
}
