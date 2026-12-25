import AppIntents
import SwiftUI
import WidgetKit

/// Log set without opening the app: a button for Control Center, a corner of the Lock Screen or the Action button.
struct LogSetControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: LogSetState.kind, provider: Provider()) { state in
            ControlWidgetButton(action: LogSetIntent()) {
                Label("Log set", systemImage: "dumbbell.fill")
                Text(state.line ?? "No workout going")
            } actionLabel: { logging in
                if logging { Label("Logging set", systemImage: "checkmark") }
            }
            .tint(LivePalette.timer)
        }
        .displayName("Log set")
        .description("Logs the set you are on, with its weight and reps.")
    }

    struct Provider: ControlValueProvider {
        var previewValue: LogSetState { LogSetState(line: "Bench Press, 185 \u{00D7} 5") }
        func currentValue() async throws -> LogSetState { LogSetState.load() ?? LogSetState() }
    }
}
