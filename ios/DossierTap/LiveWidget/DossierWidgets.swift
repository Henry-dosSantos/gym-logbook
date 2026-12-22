import SwiftUI
import WidgetKit

// Home Screen and Lock Screen widgets. They read `WidgetSnapshot`, which the app writes to the App Group; nothing
// here touches the log. Black and white like the app, with the reward green only for a finished workout. They follow
// the system look (black in Dark, white in Light) and, on a tinted or clear Home Screen, the accented parts take the
// tint: the day name, the done dots and the week ring.

/// The app's Theme.mid: dates and "Tomorrow:" labels. Never the system gray.
private let mid = Color.primary.opacity(0.72)

// MARK: - Timeline

struct SnapshotEntry: TimelineEntry {
    let date: Date
    /// Nil until the app has run once with the App Group (or when the App Group is missing from signing).
    let snapshot: WidgetSnapshot?
}

struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: .now, snapshot: .preview)
    }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        completion(SnapshotEntry(date: .now, snapshot: WidgetSnapshot.load()?.shown(at: .now) ?? (context.isPreview ? .preview : nil)))
    }

    /// Now, then again just after midnight so the week strip and "today" move on, and when a finished workout stops
    /// being today's. The app reloads the timelines whenever the snapshot changes, so nothing else needs scheduling.
    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        let snapshot = WidgetSnapshot.load()
        let calendar = Calendar.current
        let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: .now)) ?? .now
        var dates = [Date.now, midnight.addingTimeInterval(60)]
        if let until = snapshot?.until, until > .now { dates.append(until.addingTimeInterval(60)) }
        let entries = dates.sorted().map { SnapshotEntry(date: $0, snapshot: snapshot?.shown(at: $0)) }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

extension WidgetSnapshot {
    static var preview: WidgetSnapshot {
        var s = WidgetSnapshot()
        s.day = "Push"
        let next = Calendar.current.date(byAdding: .day, value: 1, to: .now) ?? .now
        s.schedule = [Self.dayKey(.now): "Rest", Self.dayKey(next): "Pull"]
        s.items = [.init(name: "Bench Press", detail: "185 lb"), .init(name: "Incline DB Press", detail: "60 lb each"),
                   .init(name: "Cable Fly", detail: "40 lb"), .init(name: "Lateral Raise", detail: "25 lb each"),
                   .init(name: "Triceps Pushdown", detail: "70 lb"), .init(name: "Dips", detail: nil)]
        let calendar = Calendar.current
        s.workoutDays = [-1, -3, -4, -6, -8].compactMap {
            calendar.date(byAdding: .day, value: $0, to: calendar.startOfDay(for: .now))
        }
        return s
    }
}

// MARK: - Next workout (small, medium, large, extra large, Lock Screen)

struct NextWorkoutWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DossierNextWorkout", provider: SnapshotProvider()) { entry in
            NextWorkoutView(entry: entry)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Workout")
        .description("Today's workout: what is next, or how far you are.")
        .supportedFamilies(Self.families)
    }

    /// Extra large: iPad, and the iPhone Duo's open screen. The portrait one is new in iOS 27 (the app still runs on 26).
    private static var families: [WidgetFamily] {
        var families: [WidgetFamily] = [.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge,
                                        .accessoryRectangular, .accessoryInline]
        if #available(iOS 27.0, *) { families.append(.systemExtraLargePortrait) }
        return families
    }
}

private struct NextWorkoutView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry

    var body: some View {
        if let s = entry.snapshot {
            content(s)
                .widgetURL(URL(string: s.phase == .finished ? "dossier://today" : "dossier://start"))
        } else {
            EmptyState()
        }
    }

    @ViewBuilder
    private func content(_ s: WidgetSnapshot) -> some View {
        switch family {
        case .accessoryInline:
            Text(inlineText(s))
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text(headline(s)).font(.headline).lineLimit(1).minimumScaleFactor(0.7).widgetAccentable()
                if let first = s.items.first {
                    Text(first.detail.map { "\(first.name) \u{00B7} \($0)" } ?? first.name)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                Text(summary(s, now: entry.date)).lineLimit(1).minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .systemSmall:
            VStack(alignment: .leading, spacing: 4) {
                Header(s: s)
                Spacer(minLength: 0)
                Text(summary(s, now: entry.date))
                    .font(.system(.footnote, design: .rounded, weight: .semibold))
                WeekDots(s: s, now: entry.date, labels: false)
            }
            .foregroundStyle(.primary)
        case .systemMedium:
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Header(s: s)
                    Spacer(minLength: 0)
                    WeekDots(s: s, now: entry.date, labels: false)
                }
                ItemList(items: Array(s.items.prefix(4)), current: s.current)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .foregroundStyle(.primary)
        default:
            VStack(alignment: .leading, spacing: 12) {
                Header(s: s)
                // Large: 7 rows. The extra large sizes have room for the whole day.
                ItemList(items: Array(s.items.prefix(family == .systemLarge ? 7 : 14)), current: s.current)
                Spacer(minLength: 0)
                HStack(alignment: .bottom) {
                    WeekDots(s: s, now: entry.date, labels: true)
                    Spacer(minLength: 8)
                    Text(summary(s, now: entry.date))
                        .font(.system(.footnote, design: .rounded, weight: .semibold))
                }
            }
            .foregroundStyle(.primary)
        }
    }

    private func headline(_ s: WidgetSnapshot) -> String {
        let day = s.day ?? "Workout"
        switch s.phase {
        case .next: return "\(day) next"
        case .inWorkout: return day
        case .finished: return "\(day) done"
        }
    }

    private func inlineText(_ s: WidgetSnapshot) -> String {
        "\(headline(s)) \u{00B7} \(s.workoutsThisWeek(entry.date)) this week"
    }

    /// The second line: how big the plan is, or how far today got.
    private func summary(_ s: WidgetSnapshot, now: Date) -> String {
        switch s.phase {
        case .next:
            return "\(s.workoutsThisWeek(now)) this week"
        case .inWorkout, .finished:
            return s.exercisesToday == 1 ? "1 exercise" : "\(s.exercisesToday) exercises"
        }
    }
}

private func sets(_ n: Int) -> String { n == 1 ? "1 set" : "\(n) sets" }

/// "Next" / "In progress" / "Done" over the day's name.
private struct Header: View {
    let s: WidgetSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                if s.phase == .finished {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(LivePalette.reward)
                }
                Text(label)
            }
            .font(.system(.caption, design: .rounded, weight: .bold))
            .textCase(.uppercase)
            Text(s.day ?? "Workout")
                .font(.system(.title2, design: .rounded, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .widgetAccentable()
            if s.phase == .inWorkout, let current = s.current {
                Text(current)
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            } else if s.phase == .next {
                // A class, or an empty log, has no exercises to count.
                if !s.items.isEmpty { Text(s.items.count == 1 ? "1 exercise" : "\(s.items.count) exercises")
                    .font(.system(.subheadline, design: .rounded, weight: .semibold)) }
            } else {
                Text(s.phase == .inWorkout ? "In progress" : "Completed")
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
            }
        }
    }

    private var label: String {
        switch s.phase {
        case .next: return "Next"
        case .inWorkout: return "In progress"
        case .finished: return "Done today"
        }
    }
}

/// Exercise names with their starting weight (or set count), the one on screen in bold.
private struct ItemList: View {
    let items: [WidgetSnapshot.Item]
    let current: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(items, id: \.self) { item in
                HStack(spacing: 6) {
                    Text(item.name)
                        .fontWeight(item.name == current ? .bold : .medium)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Spacer(minLength: 4)
                    if let detail = item.detail {
                        Text(detail).fontWeight(.semibold).lineLimit(1).minimumScaleFactor(0.75)
                    }
                }
                .font(.system(.subheadline, design: .rounded))
            }
        }
    }
}

/// The current week as seven dots: filled for a workout, ringed for today.
private struct WeekDots: View {
    let s: WidgetSnapshot
    let now: Date
    let labels: Bool

    var body: some View {
        let strip = s.weekStrip(now)
        HStack(spacing: labels ? 10 : 5) {
            ForEach(strip, id: \.date) { day in
                VStack(spacing: 3) {
                    if labels {
                        Text(day.date, format: .dateTime.weekday(.narrow))
                            .font(.system(.caption2, design: .rounded, weight: .bold))
                    }
                    Circle()
                        .fill(day.done ? Color.primary : Color.primary.opacity(0.2))
                        .overlay(Circle().stroke(Color.primary, lineWidth: day.isToday ? 1.5 : 0).padding(-2.5))
                        .frame(width: labels ? 10 : 8, height: labels ? 10 : 8)
                        .widgetAccentable(day.done)
                }
            }
        }
        .padding(.leading, 2.5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(s.workoutsThisWeek(now)) workouts this week")
    }
}

private struct EmptyState: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryInline:
            Text("Open Dossier")
        case .accessoryCircular:
            Image(systemName: "dumbbell.fill")
        default:
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: "dumbbell.fill")
                Text("Open Dossier once to fill this in.")
                    .font(.system(.footnote, design: .rounded, weight: .semibold))
            }
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

// MARK: - This week (small, Lock Screen)

struct WeekWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DossierWeek", provider: SnapshotProvider()) { entry in
            WeekView(entry: entry)
                .containerBackground(.background, for: .widget)
                .widgetURL(URL(string: "dossier://history"))
        }
        .configurationDisplayName("This week")
        .description("Workouts this week and your streak.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular])
    }
}

private struct WeekView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry

    var body: some View {
        if let s = entry.snapshot {
            let count = s.workoutsThisWeek(entry.date)
            switch family {
            case .accessoryCircular:
                // Out of 7 days; the ring fills as the week does.
                Gauge(value: Double(count), in: 0...7) {
                    Image(systemName: "dumbbell.fill")
                } currentValueLabel: {
                    Text("\(count)")
                }
                .gaugeStyle(.accessoryCircularCapacity)
                .widgetAccentable()
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 3) {
                    Text(count == 1 ? "1 workout this week" : "\(count) workouts this week")
                        .font(.headline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    WeekDots(s: s, now: entry.date, labels: false)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            default:
                VStack(alignment: .leading, spacing: 4) {
                    Text("This week")
                        .font(.system(.caption, design: .rounded, weight: .bold))
                        .textCase(.uppercase)
                    Text("\(count)")
                        .font(.system(size: 44, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Text(streakText(s))
                        .font(.system(.footnote, design: .rounded, weight: .semibold))
                    Spacer(minLength: 0)
                    WeekDots(s: s, now: entry.date, labels: false)
                }
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            EmptyState()
        }
    }

    private func streakText(_ s: WidgetSnapshot) -> String {
        let streak = s.streak(entry.date)
        if streak > 1 { return "\(streak) sessions in a row" }
        if let last = s.lastWorkout(entry.date) {
            return "Last: " + last.formatted(.dateTime.weekday(.abbreviated))
        }
        return "No workouts yet"
    }
}

// MARK: - Today and tomorrow

struct ScheduleWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DossierTwoDays", provider: SnapshotProvider()) { entry in
            ScheduleWidgetView(entry: entry, columns: false)
                .containerBackground(.background, for: .widget)
                .widgetURL(URL(string: "dossier://today"))
        }
        .configurationDisplayName("Today & Tomorrow")
        .description("Your workout or rest day today and what’s scheduled tomorrow.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct TwoColumnWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DossierTwoDaysColumns", provider: SnapshotProvider()) { entry in
            ScheduleWidgetView(entry: entry, columns: true)
                .containerBackground(.background, for: .widget)
                .widgetURL(URL(string: "dossier://today"))
        }
        .configurationDisplayName("Side by side")
        .description("Today and tomorrow in two columns.")
        .supportedFamilies([.systemMedium])
    }
}

private struct ScheduleWidgetView: View {
    let entry: SnapshotEntry
    let columns: Bool
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let snapshot = entry.snapshot, snapshot.schedule != nil {
            let small = family == .systemSmall
            let date = entry.date
            let next = Calendar.current.date(byAdding: .day, value: 1, to: date) ?? date
            let today = Text(snapshot.workout(on: date))
                .font(.system(size: small ? 35 : 40, weight: .bold, design: .rounded))
                .lineLimit(2).minimumScaleFactor(0.47)
                .multilineTextAlignment(.leading)
            let tomorrow = snapshot.workout(on: next)
            VStack(alignment: .leading, spacing: 2) {
                Text("Today").font(.system(.headline, design: .rounded, weight: .bold))
                Text(date.formatted(.dateTime.weekday(small ? .abbreviated : .wide)
                    .month(small ? .abbreviated : .wide).day()))
                    .font(.subheadline.weight(.medium)).foregroundStyle(mid)
                    .lineLimit(1).minimumScaleFactor(0.76)
                Spacer(minLength: 2)
                if columns {
                    HStack(spacing: 15) {
                        today.frame(maxWidth: .infinity, alignment: .leading)
                        Divider().frame(height: 48)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Tomorrow:").font(.subheadline).foregroundStyle(mid)
                            Text(tomorrow).font(.system(.title2, design: .rounded, weight: .bold))
                                .lineLimit(2).minimumScaleFactor(0.6)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                    today
                    Spacer(minLength: 2)
                    if !small { Divider().padding(.bottom, 4) }
                    Text("Tomorrow: \(Text(tomorrow).bold().foregroundStyle(.primary))")
                        .font(small ? .footnote : .subheadline)
                        .foregroundStyle(mid).lineLimit(2).minimumScaleFactor(0.8)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .foregroundStyle(.primary)
        } else {
            EmptyState()
        }
    }
}
