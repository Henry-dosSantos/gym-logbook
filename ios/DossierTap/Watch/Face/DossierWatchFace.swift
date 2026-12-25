import DossierLink
import SwiftUI
import WidgetKit

@main
struct DossierWatchFaceBundle: WidgetBundle {
    var body: some Widget { WorkoutFace() }
}

private struct FaceEntry: TimelineEntry {
    let glance: WatchGlance
    var date: Date { glance.date }
}

private struct FaceProvider: TimelineProvider {
    private static let sample = WatchGlance(date: .now, kind: .workout, label: "Today", title: "Push",
                                            detail: "Bench, Incline DB and 2 more")

    private func glances() -> [WatchGlance] {
        let saved = WatchFace.load()
        return WatchGlance.timeline(saved?.state, made: saved?.made ?? .distantPast, now: .now)
    }

    func placeholder(in context: Context) -> FaceEntry { FaceEntry(glance: Self.sample) }

    func getSnapshot(in context: Context, completion: @escaping (FaceEntry) -> Void) {
        completion(FaceEntry(glance: context.isPreview ? Self.sample : glances().first ?? Self.sample))
    }

    /// The watch app asks for a new one whenever the phone sends something else (`PhoneLink.face`).
    func getTimeline(in context: Context, completion: @escaping (Timeline<FaceEntry>) -> Void) {
        completion(Timeline(entries: glances().map(FaceEntry.init), policy: .atEnd))
    }
}

private struct FaceView: View {
    let glance: WatchGlance
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            switch family {
            case .accessoryRectangular: RectangleFace(glance: glance)
            case .accessoryInline: LineFace(glance: glance)
            case .accessoryCorner: CircleFace(glance: glance).widgetLabel { LineFace(glance: glance) }
            default: CircleFace(glance: glance)
            }
        }
        // Shown in the Smart Stack; a watch face takes it away.
        .containerBackground(Color(white: 0.11), for: .widget)
    }
}

private struct WorkoutFace: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WatchFace.kind, provider: FaceProvider()) { FaceView(glance: $0.glance) }
            .configurationDisplayName("Workout")
            .description("Today's workout, your rest and what you did.")
            .supportedFamilies([.accessoryRectangular, .accessoryCircular, .accessoryCorner, .accessoryInline])
    }
}
