import SwiftUI
import WidgetKit

// Home Screen and Lock Screen widgets. They read `WidgetSnapshot`, which the app writes to the App Group; nothing
// here touches the log. Black and white like the app, with its orange only for a finished workout. They follow the
// system look (black in Dark, white in Light) and, on a tinted or clear Home Screen, the accented parts take the tint:
// the day name, the finished check and the days with a workout.

/// The app's Theme.mid: dates and "Tomorrow:" labels. Never the system gray.
private let mid = Color.primary.opacity(0.72)

/// The app's Theme.finished: darker on white so it stays readable.
private func finishedOrange(_ scheme: ColorScheme) -> Color {
    scheme == .dark ? LivePalette.timer : Color(red: 199 / 255, green: 84 / 255, blue: 0)
}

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
        s.schedule = [Self.dayKey(.now): "Push", Self.dayKey(next): "Pull"]
        s.items = [.init(name: "Bench Press", detail: "185 \u{00D7} 5"), .init(name: "Incline DB Press", detail: "60s \u{00D7} 8"),
                   .init(name: "Cable Fly", detail: "40 \u{00D7} 12"), .init(name: "Lateral Raise", detail: "25s \u{00D7} 12"),
                   .init(name: "Triceps Pushdown", detail: "70 \u{00D7} 10"), .init(name: "Dips", detail: "10 reps")]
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
        .description("See today’s workout: what is next, or how far you are.")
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
                // A widget never grows with its words: past this they would only be cut off.
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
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
                // Gray, not see-through: the Lock Screen takes how light it is for how strong it stands out.
                if let line = summary(s) { Text(line).foregroundStyle(Color(white: 0.75)).lineLimit(1).minimumScaleFactor(0.75) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .systemSmall:
            VStack(alignment: .leading, spacing: 4) {
                Header(s: s, count: summary(s))
                Spacer(minLength: 0)
                WeekRow(s: s, now: entry.date, circle: 18)
            }
            .foregroundStyle(.primary)
        case .systemMedium:
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Header(s: s, count: summary(s))
                    Spacer(minLength: 0)
                    WeekRow(s: s, now: entry.date, circle: 18)
                }
                .frame(width: 126)
                // As many as fit with their whole names.
                ViewThatFits(in: .vertical) {
                    ForEach([4, 3, 2, 1], id: \.self) {
                        ItemList(items: Array(s.items.prefix($0)), current: s.current, font: .footnote)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .foregroundStyle(.primary)
        default:
            VStack(alignment: .leading, spacing: 12) {
                Header(s: s, count: summary(s))
                // Large: 6 rows. The extra large sizes have room for the whole day.
                ViewThatFits(in: .vertical) {
                    ForEach(family == .systemLarge ? [6, 5, 4, 3, 2] : [14, 12, 10, 8, 6, 4], id: \.self) {
                        ItemList(items: Array(s.items.prefix($0)), current: s.current)
                    }
                }
                Spacer(minLength: 0)
                WeekRow(s: s, now: entry.date, circle: 30)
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
        summary(s).map { "\(headline(s)) \u{00B7} \($0)" } ?? headline(s)
    }

    /// How big the plan is, or how far today got. Nil with nothing to count (a class, an empty log).
    private func summary(_ s: WidgetSnapshot) -> String? {
        let count = s.phase == .next ? s.items.count : s.exercisesToday
        guard count > 0 else { return nil }
        return count == 1 ? "1 exercise" : "\(count) exercises"
    }
}

/// The day's name with one line under it: how big the plan is, the exercise on screen, or how much got done. An orange
/// check stands for finished.
private struct Header: View {
    let s: WidgetSnapshot
    /// "5 exercises"; nil with nothing to count (a class, an empty log).
    let count: String?
    @Environment(\.colorScheme) private var scheme

    private var line: String? {
        switch s.phase {
        case .next: return count
        case .inWorkout: return s.current.map { "Now: \($0)" } ?? "In progress"
        case .finished: return count ?? "Completed"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .top, spacing: 6) {
                Text(s.day ?? "Workout")
                    .font(.system(.title, design: .rounded)).fontWeight(.bold)
                    .lineLimit(2)
                    .minimumScaleFactor(0.5)
                    .widgetAccentable()
                Spacer(minLength: 0)
                if s.phase == .finished {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(finishedOrange(scheme))
                        .widgetAccentable()
                        .accessibilityLabel("Completed")
                }
            }
            if let line {
                Text(line)
                    .font(.system(.subheadline, design: .rounded)).fontWeight(.semibold)
                    .foregroundStyle(mid)
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Exercise names with the set they start with (or how many were done), the one on screen in bold.
private struct ItemList: View {
    let items: [WidgetSnapshot.Item]
    let current: String?
    /// Medium has half the width for its rows.
    var font: Font.TextStyle = .subheadline

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            // By name: when an exercise is done its row leaves and the others move up, in place of every row changing its words.
            ForEach(Array(items.enumerated()), id: \.element.name) { i, _ in
                if i > 0 { Divider() }
                // Beside each other on one line, or the numbers under a long name.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        name(i).lineLimit(1).fixedSize()
                        Spacer(minLength: 0)
                        detail(i)
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        name(i).lineLimit(3).minimumScaleFactor(0.7).fixedSize(horizontal: false, vertical: true)
                        detail(i)
                    }
                }
                .font(.system(font, design: .rounded))
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func name(_ i: Int) -> some View {
        Text(items[i].name).fontWeight(items[i].name == current ? .bold : .semibold)
    }

    @ViewBuilder private func detail(_ i: Int) -> some View {
        if let detail = items[i].detail {
            Text(detail).fontWeight(.medium).monospacedDigit().foregroundStyle(mid).fixedSize()
        }
    }
}

/// The current week in the app's day look: filled for a workout, outlined for one still to come, today the strongest.
/// Small and medium have the weekday's letter in its circle: a letter over a date there took 9 points each, under Apple's
/// smallest of 11, and seven circles of one size were wider than the smallest iPhone's widget.
private struct WeekRow: View {
    let s: WidgetSnapshot
    let now: Date
    let circle: CGFloat
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        Group {
            if circle < 24 { letters } else { dates }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(s.workoutsThisWeek(now)) workouts this week")
    }

    private var letters: some View {
        HStack(spacing: 0) {
            ForEach(s.weekStrip(now), id: \.date) { day in
                Color.clear
                    .aspectRatio(1, contentMode: .fit)
                    .overlay { mark(day, Text(day.date, format: .dateTime.weekday(.narrow)), size: 11) }
                    .frame(maxWidth: circle)
                    .padding(.horizontal, 1)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var dates: some View {
        HStack(spacing: 0) {
            ForEach(Array(s.weekStrip(now).enumerated()), id: \.element.date) { i, day in
                if i > 0 { Spacer(minLength: 1) }
                VStack(spacing: 2) {
                    Text(day.date, format: .dateTime.weekday(.narrow))
                        .font(.system(size: circle * 0.36 + 3, weight: .bold, design: .rounded))
                        .foregroundStyle(day.isToday ? Color.primary : mid)
                    mark(day, Text(day.date, format: .dateTime.day()), size: circle * 0.5).frame(width: circle, height: circle)
                }
            }
        }
    }

    private func mark(_ day: WidgetSnapshot.WeekDay, _ words: Text, size: CGFloat) -> some View {
        // On a tinted or clear Home Screen every color becomes one, so a number on a solid circle would vanish.
        let solid = day.isToday && day.done && mode == .fullColor
        let ring: CGFloat = day.isToday ? (solid ? 0 : 1.8) : !day.done && day.planned ? 1 : 0
        return words
            .font(.system(size: size, weight: .bold, design: .rounded))
            .monospacedDigit()
            .fixedSize()
            .foregroundStyle(solid ? AnyShapeStyle(.background) : AnyShapeStyle(day.done || day.isToday ? Color.primary : mid))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Circle().fill(Color.primary.opacity(solid ? 1 : day.done ? 0.28 : 0)))
            .overlay(Circle().strokeBorder(day.isToday ? Color.primary : mid, lineWidth: ring))
            .widgetAccentable(day.done)
    }
}

private struct EmptyState: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryInline:
            Text("Open Dossier")
        default:
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: "dumbbell.fill")
                Text("Open Dossier once to fill this in.")
                    .font(.system(.footnote, design: .rounded)).fontWeight(.semibold)
            }
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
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
        .description("See your workout or rest day today and what’s scheduled tomorrow.")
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
        .description("See today and tomorrow in two columns.")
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
            let today = Text(snapshot.workout(on: date, today: date))
                .font(.system(size: small ? 35 : 40, weight: .bold, design: .rounded))
                .lineLimit(2).minimumScaleFactor(0.47)
                .multilineTextAlignment(.leading)
            let tomorrow = snapshot.workout(on: next, today: date)
            VStack(alignment: .leading, spacing: 2) {
                Text("Today").font(.system(.headline, design: .rounded)).fontWeight(.bold)
                Text(date.formatted(.dateTime.weekday(small ? .abbreviated : .wide)
                    .month(small ? .abbreviated : .wide).day()))
                    .font(.system(.subheadline, design: .rounded)).fontWeight(.medium).foregroundStyle(mid)
                    .lineLimit(1).minimumScaleFactor(0.76)
                Spacer(minLength: 2)
                if columns {
                    HStack(spacing: 15) {
                        today.frame(maxWidth: .infinity, alignment: .leading)
                        Divider().frame(height: 48)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Tomorrow:").font(.system(.subheadline, design: .rounded)).foregroundStyle(mid)
                            Text(tomorrow).font(.system(.title2, design: .rounded)).fontWeight(.bold)
                                .lineLimit(2).minimumScaleFactor(0.6)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                    today
                    Spacer(minLength: 2)
                    if !small { Divider().padding(.bottom, 4) }
                    Text("Tomorrow: \(Text(tomorrow).bold().foregroundStyle(.primary))")
                        .font(.system(small ? .footnote : .subheadline, design: .rounded))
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
