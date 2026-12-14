import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

private typealias State = WorkoutActivityAttributes.ContentState

private let reward = Color(red: 48 / 255, green: 209 / 255, blue: 88 / 255)

struct WorkoutLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivityAttributes.self) { context in
            LockScreenView(state: context.state)
                .padding(16)
                .activityBackgroundTint(.black)
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    WeightText(state: state, size: 22)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text("Set \(state.setNumber) of \(state.targetSets)")
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(state.exercise)
                        .font(.system(.headline, design: .rounded, weight: .bold))
                        .lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        if let end = state.restEnd { RestLine(end: end, total: state.restTotal) }
                        HStack(spacing: 8) {
                            StepButton(intent: PreviousExerciseIntent(), symbol: "chevron.left",
                                       enabled: state.previous != nil)
                            StepButton(intent: RepsDownIntent(), symbol: "minus", enabled: true)
                            Text("\(state.reps)")
                                .font(.system(size: 22, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .frame(minWidth: 30)
                                .accessibilityLabel("\(state.reps) reps")
                            StepButton(intent: RepsUpIntent(), symbol: "plus", enabled: true)
                            LogButton(height: 44)
                            StepButton(intent: NextExerciseIntent(), symbol: "chevron.right",
                                       enabled: state.next != nil)
                        }
                    }
                }
            } compactLeading: {
                Image(systemName: state.justLogged ? "checkmark" : "dumbbell.fill")
                    .foregroundStyle(state.justLogged ? reward : .white)
            } compactTrailing: {
                if let end = state.restEnd, end > .now {
                    Text(timerInterval: Date.now...end, countsDown: true)
                        .monospacedDigit()
                        .frame(width: 44)
                } else {
                    Text("\(state.reps)")
                        .font(.system(.body, design: .rounded, weight: .semibold))
                        .monospacedDigit()
                }
            } minimal: {
                if let end = state.restEnd, end > .now {
                    ProgressView(timerInterval: (end.addingTimeInterval(-state.restTotal))...end, countsDown: true,
                                 label: { EmptyView() }, currentValueLabel: { EmptyView() })
                        .progressViewStyle(.circular)
                        .tint(.white)
                } else {
                    Image(systemName: "dumbbell.fill")
                }
            }
        }
    }
}

/// The lock screen / banner layout.
private struct LockScreenView: View {
    let state: State

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(state.exercise)
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .lineLimit(1)
                if state.justLogged {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(reward)
                }
                Spacer(minLength: 8)
                Text("Set \(state.setNumber) of \(state.targetSets)")
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
            }
            if let end = state.restEnd, end > .now {
                RestLine(end: end, total: state.restTotal)
            }
            HStack {
                WeightText(state: state, size: 34)
                Spacer(minLength: 8)
                HStack(spacing: 4) {
                    StepButton(intent: RepsDownIntent(), symbol: "minus", enabled: true)
                    Text("\(state.reps)")
                        .font(.system(size: 28, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .frame(minWidth: 40)
                        .accessibilityLabel("\(state.reps) reps")
                    StepButton(intent: RepsUpIntent(), symbol: "plus", enabled: true)
                }
            }
            HStack(spacing: 10) {
                StepButton(intent: PreviousExerciseIntent(), symbol: "chevron.left", enabled: state.previous != nil)
                LogButton(height: 48)
                StepButton(intent: NextExerciseIntent(), symbol: "chevron.right", enabled: state.next != nil)
            }
        }
        .foregroundStyle(.white)
    }
}

private struct WeightText: View {
    let state: State
    let size: CGFloat

    var body: some View {
        Text(state.weight)
            .font(.system(size: size, weight: .semibold, design: .rounded))
            .minimumScaleFactor(0.6)
            .lineLimit(1)
    }
}

/// A slim countdown that ticks without updates from the app.
private struct RestLine: View {
    let end: Date
    let total: TimeInterval

    var body: some View {
        HStack(spacing: 10) {
            ProgressView(timerInterval: end.addingTimeInterval(-max(1, total))...end, countsDown: true,
                         label: { EmptyView() }, currentValueLabel: { EmptyView() })
                .tint(.white)
            Text(timerInterval: Date.now...end, countsDown: true)
                .font(.system(.subheadline, design: .rounded, weight: .semibold))
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
                .frame(width: 52, alignment: .trailing)
        }
    }
}

/// A 44 pt round-rect button for minus, plus and the exercise arrows.
private struct StepButton<I: AppIntent>: View {
    let intent: I
    let symbol: String
    let enabled: Bool

    var body: some View {
        Button(intent: intent) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0)
        .accessibilityLabel(spoken)
        .accessibilityHidden(!enabled)
    }

    /// What VoiceOver says for each symbol (it would otherwise read the symbol's name, or nothing).
    private var spoken: String {
        switch symbol {
        case "minus": return "Fewer reps"
        case "plus": return "More reps"
        case "chevron.left": return "Previous exercise"
        case "chevron.right": return "Next exercise"
        default: return symbol
        }
    }
}

/// The one primary action: white fill, black label.
private struct LogButton: View {
    let height: CGFloat

    var body: some View {
        Button(intent: LogSetIntent()) {
            Text("Log set")
                .font(.system(.body, design: .rounded, weight: .semibold))
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity, minHeight: height)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
