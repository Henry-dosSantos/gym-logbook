import Foundation

/// What the Home Screen and Lock Screen widgets show, written by the app into the App Group container whenever it
/// changes and read by the widget extension. Compiled into both targets (see project.yml). Plain values only, so
/// the extension needs neither the log nor DossierCore.
struct WidgetSnapshot: Codable, Equatable {
    struct Item: Codable, Equatable, Hashable {
        /// "Bench Press".
        var name: String
        /// The weight it starts at ("185 lb", "35 lb each", "Max"), or the sets done today ("3 sets"); nil for none.
        var detail: String?
    }

    enum Phase: String, Codable {
        /// Nothing logged today: `day` is the day Home suggests and `items` its plan.
        case next
        /// A workout is going: `day` is today's, `current` the exercise on screen, `items` what is left.
        case inWorkout
        /// Finished today: `items` is what was done.
        case finished
    }

    var phase: Phase = .next
    /// "Push"; nil when the log has no day types yet.
    var day: String?
    var current: String?
    var items: [Item] = []
    /// Today's sets and exercises so far.
    var setsToday = 0
    var exercisesToday = 0
    /// The start of every day with a workout in the last 60 days, oldest first, for the week strip and counts.
    var workoutDays: [Date] = []
    /// "lb" or "kg" (labels only).
    var units = "lb"
    var updated = Date.distantPast
    /// Optional so snapshots from earlier app versions still decode. Calendar keys survive time zone changes.
    var schedule: [String: String]?
    /// When `inWorkout` and `finished` stop being about today, and the workout to show after that.
    var until: Date?
    var nextDay: String?
    var nextItems: [Item]?

    static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
    }

    /// The snapshot as it reads at `date`: "Done today" and "In progress" end with their day, also when the app has
    /// not been opened since.
    func shown(at date: Date) -> WidgetSnapshot {
        guard phase != .next, let until, date >= until else { return self }
        var s = self
        s.phase = .next
        s.current = nil
        s.day = nextDay
        s.items = nextItems ?? []
        s.setsToday = 0
        s.exercisesToday = 0
        return s
    }

    func workout(on date: Date) -> String {
        schedule?[Self.dayKey(date)] ?? "Unplanned"
    }


    static let appGroup = "group.com.henrydossantos.dossier.tap"
    private static let fileName = "widget-snapshot.json"

    private static var url: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appendingPathComponent(fileName)
    }

    /// Nil when the App Group is missing (the capability was removed in signing) or the app has not written yet.
    static func load() -> WidgetSnapshot? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    /// Returns false when there is no App Group container to write to.
    @discardableResult
    func save() -> Bool {
        guard let url = Self.url, let data = try? JSONEncoder().encode(self) else { return false }
        return (try? data.write(to: url, options: .atomic)) != nil
    }

    // MARK: Derived, for the widgets

    /// Workouts in the current week (the locale's first weekday through today).
    func workoutsThisWeek(_ now: Date = .now, calendar: Calendar = .current) -> Int {
        guard let week = calendar.dateInterval(of: .weekOfYear, for: now) else { return 0 }
        return workoutDays.filter { week.contains($0) }.count
    }

    struct WeekDay: Hashable {
        var date: Date
        var done: Bool
        var isToday: Bool
    }

    /// The seven days of the current week, each with whether it had a workout and whether it is today.
    func weekStrip(_ now: Date = .now, calendar: Calendar = .current) -> [WeekDay] {
        guard let start = calendar.dateInterval(of: .weekOfYear, for: now)?.start else { return [] }
        let done = Set(workoutDays.map { calendar.startOfDay(for: $0) })
        return (0..<7).compactMap { i in
            guard let day = calendar.date(byAdding: .day, value: i, to: start) else { return nil }
            return WeekDay(date: day, done: done.contains(calendar.startOfDay(for: day)),
                           isToday: calendar.isDate(day, inSameDayAs: now))
        }
    }

    /// Days in a row, counting back from today (or yesterday, when today has no workout yet), with a workout at
    /// most every `gap` days. A rest day between sessions does not break it with the default gap of 2.
    func streak(_ now: Date = .now, gap: Int = 2, calendar: Calendar = .current) -> Int {
        let days = Set(workoutDays.map { calendar.startOfDay(for: $0) }).sorted(by: >)
        guard let latest = days.first else { return 0 }
        let today = calendar.startOfDay(for: now)
        guard let since = calendar.dateComponents([.day], from: latest, to: today).day, since <= gap else { return 0 }
        var count = 1
        for (a, b) in zip(days, days.dropFirst()) {
            guard let d = calendar.dateComponents([.day], from: b, to: a).day, d <= gap else { break }
            count += 1
        }
        return count
    }

    /// The latest workout before today.
    func lastWorkout(_ now: Date = .now, calendar: Calendar = .current) -> Date? {
        let today = calendar.startOfDay(for: now)
        return workoutDays.last { $0 < today }
    }
}
