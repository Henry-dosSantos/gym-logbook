import SwiftUI
import WidgetKit

@main
struct DossierLiveBundle: WidgetBundle {
    var body: some Widget {
        WorkoutLiveActivity()
        NextWorkoutWidget()
        ScheduleWidget()
        TwoColumnWidget()
        LogSetControl()
    }
}
