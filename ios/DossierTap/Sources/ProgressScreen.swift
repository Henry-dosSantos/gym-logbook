import Accessibility
import Charts
import DossierCore
import SwiftUI

// MARK: - List

/// A filter chip on the Progress list: a body part, upper or lower body, or what it is done with.
enum ProgressFilter: Hashable {
    case upper, lower
    case part(BodyPart)
    case gear(Equipment)

    var title: String {
        switch self {
        case .upper: return "Upper"
        case .lower: return "Lower"
        case let .part(p): return p.title
        case let .gear(e): return e.title
        }
    }

    func matches(_ name: String) -> Bool {
        switch self {
        case .upper: return bodyPart(name).isUpper
        case .lower: return bodyPart(name).isLower
        case let .part(p): return bodyPart(name) == p
        case let .gear(e): return equipment(name) == e
        }
    }
}

/// One body part's exercises on the Progress list.
struct ProgressSection: Identifiable {
    let part: BodyPart
    let items: [ExerciseProgress]
    var id: BodyPart { part }
}

/// Every exercise with its trend, in sections by body part, most recently done first in each. Pull the list down
/// for the search field, which filters as you type; the chips filter by body part and by equipment. Tap one for its
/// chart and goal. Black and white; the one colour is the green check of a reached goal.
struct ProgressScreen: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var goals = GoalStore.shared

    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.verticalSizeClass) private var vSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Wide: the exercise shown in the detail column.
    @State private var selection: String?
    @State private var columnVisibility = NavigationSplitViewVisibility.all
    @State private var query = ""
    /// At most one body filter (Upper, Lower or a part) and one equipment filter.
    @State private var bodyFilter: ProgressFilter?
    @State private var gearFilter: ProgressFilter?
    /// "See all exercises" was tapped: the all-time list instead of the recently used ones.
    @State private var showAll = false

    private var screen: ScreenSize { ScreenSize(horizontal: hSize, vertical: vSize) }

    var body: some View {
        let since = Calendar.current.date(byAdding: .month, value: -3, to: model.now) ?? model.now
        let all = progressList(model.doc, model.settings, model.now)
        // Recently used by default; a search always looks through every exercise.
        let pool = recentMode ? recentProgress(all, model.doc, model.settings, model.now) : all
        let items = filtered(pool)
        let sinceName = since.formatted(.dateTime.month(.abbreviated))
        if screen.wide {
            split(all, items, since: since, sinceName: sinceName)
        } else {
            stack(all, items, since: since, sinceName: sinceName)
        }
    }

    // MARK: Filtering

    /// Showing only the exercises used lately: until "See all exercises" is tapped, and never while searching.
    private var recentMode: Bool {
        !showAll && query.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private func modeRow(_ title: String, systemImage: String, showAll value: Bool) -> some View {
        Button {
            withAnimation(reduceMotion ? nil : Theme.snappy) { showAll = value }
        } label: {
            HStack {
                Text(title).font(.body.weight(.semibold))
                Spacer(minLength: 8)
                Image(systemName: systemImage)
                    .font(.footnote.weight(.bold))
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity, minHeight: Theme.tap, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.fluid)
        .background(Theme.tile, in: Theme.squircle)
    }

    private var filtering: Bool {
        bodyFilter != nil || gearFilter != nil || !query.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// The exercises left by the search and the chips. A search matches every word typed, anywhere in the name
    /// ("pull wide" finds "Wide weighted pull ups"); names that start with the search come first.
    private func filtered(_ items: [ExerciseProgress]) -> [ExerciseProgress] {
        let words = normName(query).split(separator: " ").map(String.init)
        let kept = items.filter { item in
            let name = normName(item.name)
            return words.allSatisfy { name.contains($0) }
                && (bodyFilter?.matches(item.name) ?? true)
                && (gearFilter?.matches(item.name) ?? true)
        }
        guard let first = words.first else { return kept }
        return kept.stableSorted { a, b in
            normName(a.name).hasPrefix(first) && !normName(b.name).hasPrefix(first)
        }
    }

    /// Sections by body part, in a fixed order; in each, the most recently done first.
    private func sections(_ items: [ExerciseProgress]) -> [ProgressSection] {
        let byPart = Dictionary(grouping: items) { bodyPart($0.name) }
        return BodyPart.allCases.compactMap { part in
            guard let list = byPart[part], !list.isEmpty else { return nil }
            return ProgressSection(part: part,
                                   items: list.stableSorted { ($0.lastDate ?? .distantPast) > ($1.lastDate ?? .distantPast) })
        }
    }

    /// The chips worth showing: Upper and Lower, each body part and each kind of equipment that has exercises.
    private func chips(_ all: [ExerciseProgress]) -> (body: [ProgressFilter], gear: [ProgressFilter]) {
        let parts = Set(all.map { bodyPart($0.name) })
        let gear = Set(all.compactMap { equipment($0.name) })
        var body: [ProgressFilter] = []
        if parts.contains(where: \.isUpper) { body.append(.upper) }
        if parts.contains(where: \.isLower) { body.append(.lower) }
        body += BodyPart.allCases.filter { parts.contains($0) && $0 != .legs && $0 != .other }.map { .part($0) }
        return (body, Equipment.allCases.filter { gear.contains($0) }.map { .gear($0) })
    }

    private func filterBar(_ all: [ExerciseProgress]) -> some View {
        let (parts, gear) = chips(all)
        return ScrollView(.horizontal) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(parts, id: \.self) { f in
                        chip(f, selected: bodyFilter == f) {
                            let new = bodyFilter == f ? nil : f
                            withAnimation(reduceMotion ? nil : Theme.snappy) { bodyFilter = new }
                        }
                    }
                    if !parts.isEmpty && !gear.isEmpty {
                        Capsule().fill(Theme.text).frame(width: 2, height: 22).padding(.horizontal, 4)
                    }
                    ForEach(gear, id: \.self) { f in
                        chip(f, selected: gearFilter == f) {
                            let new = gearFilter == f ? nil : f
                            withAnimation(reduceMotion ? nil : Theme.snappy) { gearFilter = new }
                        }
                    }
                }
                .padding(.horizontal, screen.margin)
                .padding(.vertical, 4)
            }
        }
        .scrollIndicators(.hidden)
        .sensoryFeedback(.selection, trigger: [bodyFilter, gearFilter])
    }

    private func chip(_ filter: ProgressFilter, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(filter.title)
                .font(.subheadline.weight(.semibold))
                .fontDesign(.rounded)
                .foregroundStyle(selected ? Theme.onText : Theme.text)
                .padding(.horizontal, 16)
                .frame(minHeight: 38)
                .contentShape(Capsule())
                .glassEffect(.choice(selected: selected), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Layouts

    /// Compact: chips, then the sections (or one flat list while searching or filtering), and a push to the detail.
    private func stack(_ all: [ExerciseProgress], _ items: [ExerciseProgress], since: Date,
                       sinceName: String) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.section) {
                    if all.isEmpty {
                        emptyTile("Log a workout to see progress.")
                            .padding(.horizontal, screen.margin)
                    } else {
                        filterBar(all)
                        if showAll && query.trimmingCharacters(in: .whitespaces).isEmpty {
                            modeRow("Show recent only", systemImage: "chevron.up", showAll: false)
                                .padding(.horizontal, screen.margin)
                        }
                        Group {
                            if items.isEmpty {
                                VStack(alignment: .leading, spacing: 8) {
                                    emptyTile(recentMode ? "No recent exercises match" : "No exercises match")
                                    if recentMode {
                                        modeRow("See all exercises", systemImage: "chevron.right", showAll: true)
                                    }
                                }
                            } else if recentMode {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("Recently used")
                                        .font(.title3.bold())
                                        .padding(.leading, 4)
                                    tile(items, since: since, sinceName: sinceName)
                                    modeRow("See all exercises (\(all.count))", systemImage: "chevron.right", showAll: true)
                                        .padding(.top, 8)
                                }
                            } else if filtering {
                                tile(items, since: since, sinceName: sinceName)
                            } else {
                                ForEach(sections(items)) { section in
                                    VStack(alignment: .leading, spacing: 8) {
                                        Text(section.part.title)
                                            .font(.title3.bold())
                                            .padding(.leading, 4)
                                        tile(section.items, since: since, sinceName: sinceName)
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, screen.margin)
                    }
                }
                .padding(.bottom, screen.margin)
                .animation(reduceMotion ? nil : Theme.snappy, value: items.map(\.key))
            }
            .scrollDismissesKeyboard(.immediately)
            .background(Theme.background)
            .navigationTitle("Progress")
            .navigationBarTitleDisplayMode(.large)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .automatic),
                        prompt: "Search exercises")
            .navigationDestination(for: String.self) { key in
                detail(key, all)
            }
        }
    }

    private func emptyTile(_ text: String) -> some View {
        Text(text)
            .font(.body.weight(.semibold))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
            .background(Theme.tile, in: Theme.squircle)
    }

    private func tile(_ items: [ExerciseProgress], since: Date, sinceName: String) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.key) { i, item in
                if i > 0 { Divider().padding(.leading, 18) }
                NavigationLink(value: item.key) {
                    row(item, since: since, sinceName: sinceName)
                }
                .buttonStyle(.fluid)
            }
        }
        .background(Theme.tile, in: Theme.squircle)
    }

    /// Wide: the exercises in the sidebar, the chart and goal in the content column (the first one by default).
    private func split(_ all: [ExerciseProgress], _ items: [ExerciseProgress], since: Date,
                       sinceName: String) -> some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            List(selection: $selection) {
                if !all.isEmpty {
                    filterBar(all)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
                if recentMode {
                    Section("Recently used") {
                        ForEach(items, id: \.key) { item in
                            row(item, since: since, sinceName: sinceName)
                                .tag(item.key)
                                .listRowInsets(EdgeInsets())
                        }
                    }
                    Section {
                        Button("See all exercises (\(all.count))") {
                            withAnimation(reduceMotion ? nil : Theme.snappy) { showAll = true }
                        }
                        .font(.body.weight(.semibold))
                    }
                } else if filtering {
                    ForEach(items, id: \.key) { item in
                        row(item, since: since, sinceName: sinceName)
                            .tag(item.key)
                            .listRowInsets(EdgeInsets())
                    }
                } else {
                    if showAll {
                        Button("Show recent only") {
                            withAnimation(reduceMotion ? nil : Theme.snappy) { showAll = false }
                        }
                        .font(.body.weight(.semibold))
                    }
                    ForEach(sections(items)) { section in
                        Section(section.part.title) {
                            ForEach(section.items, id: \.key) { item in
                                row(item, since: since, sinceName: sinceName)
                                    .tag(item.key)
                                    .listRowInsets(EdgeInsets())
                            }
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .overlay {
                if all.isEmpty {
                    Text("Log a workout to see progress.").font(.body.weight(.semibold))
                } else if items.isEmpty {
                    Text("No exercises match").font(.body.weight(.semibold))
                }
            }
            .searchable(text: $query, placement: .sidebar, prompt: "Search exercises")
            .navigationTitle("Progress")
        } detail: {
            if let key = selection ?? items.first?.key {
                detail(key, all)
                    .id(key)
            } else {
                Color.clear
            }
        }
        .onAppear { if selection == nil { selection = items.first?.key } }
    }

    private func detail(_ key: String, _ items: [ExerciseProgress]) -> some View {
        ExerciseDetail(
            key: key,
            name: items.first(where: { $0.key == key })?.name ?? key,
            points: progressPoints(model.doc, model.settings, key, model.now),
            recent: recentSessions(model.doc, model.settings, key, model.now, limit: 10),
            reps: repsPoints(model.doc, model.settings, key, model.now),
            firstDate: entryDates(model.doc, model.now).first
        )
    }

    private func row(_ item: ExerciseProgress, since: Date, sinceName: String) -> some View {
        let points = progressPoints(model.doc, model.settings, item.key, model.now)
        let line = changeText(change(points, since: since), "since \(sinceName)", units: model.prefs.units)
        let units = model.prefs.units
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                if let line {
                    Text(line).font(.subheadline.weight(.semibold))
                }
            }
            Spacer(minLength: 8)
            if let latest = item.latest {
                Sparkline(values: item.spark.map { Double?($0) })
                    .frame(width: 70, height: 26)
                HStack(spacing: 6) {
                    if goals.goals[item.key] != nil {
                        Image(systemName: "target").font(.subheadline.weight(.semibold))
                    }
                    Text(Format.set(latest.best, units: units))
                        .font(.body.weight(.semibold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            } else if let set = item.latestSets.last {
                Text(Format.set(set, units: units))
                    .font(.body.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, minHeight: Theme.tap)
        .contentShape(Rectangle())
        // One element: "Bench, est. one rep max 316 lb, up 18 since Sep".
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(rowLabel(item, line: line, units: units, hasGoal: goals.goals[item.key] != nil))
    }

    private func rowLabel(_ item: ExerciseProgress, line: String?, units: String, hasGoal: Bool) -> String {
        var parts = [item.name]
        if let latest = item.latest {
            parts.append(Format.set(latest.best, units: units))
        } else if let set = item.latestSets.last {
            parts.append(Format.set(set, units: units))
        }
        if let line { parts.append(Format.spokenChange(line)) }
        if hasGoal { parts.append("has a goal") }
        return parts.joined(separator: ", ")
    }
}

/// "↑ 18 lb since Sep", "↓ 5 lb since Sep", "Holding steady", or nil without a change.
private func changeText(_ change: Double?, _ tail: String, units: String) -> String? {
    guard let change else { return nil }
    if abs(change) < 1 { return "Holding steady" }
    return "\(change > 0 ? "↑" : "↓") \(jsNumber(abs(change).rounded())) \(units) \(tail)"
}

struct Sparkline: View {
    let values: [Double?]

    var body: some View {
        let points = values.enumerated().compactMap { i, v in v.map { ChartPoint(x: i, y: $0) } }
        Chart {
            ForEach(points) { p in
                LineMark(x: .value("Session", p.x), y: .value("Value", p.y))
                    .interpolationMethod(.catmullRom)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(Theme.text)
            }
            if let last = points.last {
                PointMark(x: .value("Session", last.x), y: .value("Value", last.y))
                    .symbolSize(28)
                    .foregroundStyle(Theme.text)
            }
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartYScale(domain: .automatic(includesZero: false))
        .padding(4)
        .accessibilityHidden(true)
    }
}

struct ChartPoint: Identifiable {
    let x: Int
    let y: Double
    var id: Int { x }
}

// MARK: - Detail

struct ExerciseDetail: View {
    let key: String
    let name: String
    let points: [ProgressPoint]
    let recent: [RecentSession]
    /// Bodyweight exercises (no 1RM): the most reps in a set per session, charted instead.
    let reps: [RepsPoint]
    /// The first workout in the whole log: where All starts.
    let firstDate: Date?
    /// False on the card over a workout, where the Combine link is not offered.
    var showsCombine = true

    @EnvironmentObject private var model: AppModel
    @ObservedObject private var goals = GoalStore.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.verticalSizeClass) private var vSize

    @State private var period: ProgressPeriod
    @State private var selectedDate: Date?
    @State private var showGoal = false
    @State private var showGroup = false
    @ScaledMetric(relativeTo: .largeTitle) private var readoutSize: CGFloat = 60
    /// 0 nothing, 1 ring draws, 2 disc fills and check draws. Nil: settled (already celebrated or not reached).
    @State private var badgePhase: Int?

    init(key: String, name: String, points: [ProgressPoint], recent: [RecentSession], reps: [RepsPoint] = [],
         firstDate: Date?, showsCombine: Bool = true) {
        self.key = key
        self.name = name
        self.points = points
        self.recent = recent
        self.reps = reps
        self.firstDate = firstDate
        self.showsCombine = showsCombine
        let start = periodStart(.threeMonths, now: Date(), first: firstDate)
        _period = State(initialValue: points.filter { $0.date >= start }.count >= 2 ? .threeMonths : .all)
    }

    private var screen: ScreenSize { ScreenSize(horizontal: hSize, vertical: vSize) }

    /// 250 pt on compact width; wide: 40% of the available height, at least 250.
    private func chartHeight(_ available: CGFloat) -> CGFloat {
        screen.wide ? max(250, available * 0.4) : 250
    }

    /// Wide: as many of the recent sessions as the room under the chart holds. A session block is about
    /// 36 pt of header + 30 pt per set + 16 pt of spacing; at least one is always shown.
    private func recentCount(_ available: CGFloat) -> Int {
        let room = available - chartHeight(available) - 300 - 40
        var used: CGFloat = 0
        var count = 0
        for session in recent.prefix(10) {
            let block = 36 + 30 * CGFloat(session.sets.count) + 16
            if count > 0 && used + block > room { break }
            used += block
            count += 1
        }
        return max(1, count)
    }

    private var now: Date { model.now }
    private var units: String { model.prefs.units }
    private var goal: Goal? { goals.goals[key] }
    /// What the chart plots: the weight of the best set each session (reps, when there is no weight).
    private var series: [ProgressPoint] { goal.map { goalPoints(points, $0) } ?? points }

    private func setLoad(_ point: ProgressPoint) -> Double {
        if case let .number(n)? = point.best.weight, n > 0 { return n }
        return Double(point.best.reps)
    }

    private func goalLoad(_ goal: Goal) -> Double {
        goal.weight > 0 ? goal.weight : Double(goal.reps)
    }
    private var actual: Bool { goal?.mode == .actual }
    private var start: Date { periodStart(period, now: now, first: firstDate ?? points.first?.date) }
    private var visible: [ProgressPoint] { series.filter { $0.date >= start } }
    private var goalIsAhead: Bool { goal.map { $0.date > now } ?? false }

    /// The visible point nearest the finger.
    private var snappedIndex: Int? {
        guard let selectedDate, !visible.isEmpty else { return nil }
        return visible.indices.min {
            abs(visible[$0].date.timeIntervalSince(selectedDate)) < abs(visible[$1].date.timeIntervalSince(selectedDate))
        }
    }

    private var shown: ProgressPoint? { snappedIndex.map { visible[$0] } ?? series.last }

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.section) {
                    if !points.isEmpty {
                        readout
                        chart(height: chartHeight(geo.size.height))
                        PeriodSlider(stops: periodStops(now: now), selected: period) { new in
                            selectedDate = nil
                            withAnimation(reduceMotion ? nil : .smooth(duration: 0.6)) { period = new }
                        }
                        if screen.wide {
                            HStack(alignment: .top, spacing: Theme.section) {
                                goalSection(fill: true)
                                recentTile(count: recentCount(geo.size.height))
                            }
                        } else {
                            goalSection(fill: false)
                            recentTile(count: 3)
                        }
                    } else {
                        if !reps.isEmpty { repsChart }
                        recentTile(count: screen.wide ? recentCount(geo.size.height) : 3)
                    }
                    if showsCombine {
                        // Quiet, at the bottom: most people never need it.
                        Button { showGroup = true } label: {
                            Text("Count another exercise as \(name)")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.mid)
                                .frame(maxWidth: .infinity, minHeight: Theme.tap, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, screen.margin)
                .padding(.bottom, screen.margin)
            }
        }
        .background(Theme.background)
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .cardCover(isPresented: $showGoal, tall: true) {
            GoalSheet(key: key, name: name, points: points)
                .environmentObject(model)
        }
        .cardCover(isPresented: $showGroup, tall: true) {
            GroupSheet(name: name)
                .environmentObject(model)
        }
        .sensoryFeedback(.selection, trigger: snappedIndex) { _, new in new != nil }
        .sensoryFeedback(.impact(weight: .medium), trigger: period)
        .onAppear(perform: startCelebration)
    }

    // MARK: Bodyweight

    /// Pull ups, dips: no 1RM, so the most reps in a set, per session.
    private var repsChart: some View {
        let latest = reps.last
        let first = reps.first
        return VStack(alignment: .leading, spacing: Theme.group) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(latest?.reps ?? 0)")
                        .font(Theme.number(readoutSize))
                        .monospacedDigit()
                    Text("best reps")
                        .font(.headline)
                }
                if let latest, let first, reps.count > 1 {
                    let delta = latest.reps - first.reps
                    Text(delta == 0 ? "Holding steady"
                         : "\(delta > 0 ? "↑" : "↓") \(abs(delta)) since \(first.dayLabel)")
                        .font(.headline)
                }
            }
            Chart {
                ForEach(Array(reps.enumerated()), id: \.offset) { _, p in
                    LineMark(x: .value("Date", p.date), y: .value("Reps", p.reps))
                        .interpolationMethod(.monotone)
                        .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                        .foregroundStyle(Theme.text)
                    PointMark(x: .value("Date", p.date), y: .value("Reps", p.reps))
                        .symbolSize(40)
                        .foregroundStyle(Theme.text)
                }
            }
            .chartYScale(domain: .automatic(includesZero: false))
            .chartXAxis(.hidden)
            .chartYAxis {
                AxisMarks(position: .leading) { _ in
                    AxisValueLabel().font(.footnote.weight(.semibold)).foregroundStyle(Theme.text)
                }
            }
            .frame(height: 200)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(repsSummary)
        }
    }

    private var repsSummary: String {
        guard let first = reps.first, let last = reps.last else { return "" }
        let sessions = reps.count == 1 ? "1 session on \(first.dayLabel)"
            : "\(reps.count) sessions from \(first.dayLabel) to \(last.dayLabel)"
        return "\(name) best reps chart, \(sessions). Latest \(last.reps) reps"
    }

    // MARK: Readout

    /// "225 × 5", the set itself rather than an estimated max.
    private func loadChange(since: Date) -> Double? {
        let inRange = series.filter { $0.date >= since }
        guard inRange.count >= 2, let first = inRange.first, let last = inRange.last else { return nil }
        return setLoad(last) - setLoad(first)
    }

    private func bestSetLine(_ set: SetInput) -> String {
        let times = " \u{00D7} "
        switch set.weight {
        case let .number(n): return "\(jsNumber(n))\(times)\(set.reps)"
        case .max: return "Max\(times)\(set.reps)"
        case nil: return set.reps == 1 ? "1 rep" : "\(set.reps) reps"
        }
    }

    private var measureLabel: String {
        guard let goal, actual else { return "Best set" }
        return goal.reps == 1 ? "\(units) heaviest single" : "\(units) heaviest for \(goal.reps)"
    }

    private var readout: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(shown.map { bestSetLine($0.best) } ?? "")
                    .font(Theme.number(min(readoutSize, 44)))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                if goal != nil {
                    Text(measureLabel)
                        .font(.headline)
                }
            }
            Text(secondLine)
                .font(.headline)
                .contentTransition(.numericText())
                .frame(minHeight: 22, alignment: .leading)
        }
        .animation(Theme.snappy, value: shown?.date)
        .animation(Theme.snappy, value: period)
    }

    private var secondLine: String {
        if selectedDate != nil, let p = shown {
            return "\(p.dayLabel) · \(Format.set(p.best, units: units))"
        }
        let value = loadChange(since: start)
        if period == .all {
            guard let first = series.first, let value else { return "" }
            if abs(value) < 1 { return "Holding steady" }
            let since = first.date.formatted(.dateTime.month(.abbreviated).year())
            return "\(value > 0 ? "↑" : "↓") \(jsNumber(abs(value).rounded())) \(units) since \(since)"
        }
        return changeText(value, period.phrase, units: units) ?? ""
    }

    // MARK: Chart

    private var xDomain: ClosedRange<Date> {
        let latestDate = series.last?.date ?? now
        var upper = max(now, latestDate)
        if let goal, goalIsAhead { upper = goal.date }
        return start...max(upper, start.addingTimeInterval(86400))
    }

    private var yDomain: ClosedRange<Double> {
        var values = visible.map(setLoad)
        // The last point before the period too, so the line entering from the left edge stays in view.
        if let before = series.last(where: { $0.date < start }) { values.append(setLoad(before)) }
        if let goal { values.append(goalLoad(goal)) }
        guard let lo = values.min(), let hi = values.max() else { return 0...1 }
        let pad = max((hi - lo) * 0.12, hi * 0.02, 1)
        return (lo - pad)...(hi + pad)
    }

    /// Every point is always on the chart and only the scales change with the period, so a new period morphs the
    /// line (it slides and stretches into place) instead of swapping one drawing for another. The plot is clipped,
    /// so points before the period stay out of sight.
    private func chart(height: CGFloat) -> some View {
        let yRange = yDomain
        return Chart {
            ForEach(Array(series.enumerated()), id: \.offset) { _, p in
                LineMark(x: .value("Date", p.date), y: .value("Best set", setLoad(p)), series: .value("Series", "History"))
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(Theme.text)
            }
            if let goal, goalIsAhead, let latest = series.last {
                RuleMark(xStart: .value("From", latest.date), xEnd: .value("To", goal.date),
                         y: .value("Goal", goalLoad(goal)))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 5]))
                    .foregroundStyle(Theme.text)
                PointMark(x: .value("Date", goal.date), y: .value("Goal", goalLoad(goal)))
                    .symbol {
                        Circle().strokeBorder(Theme.accent2, lineWidth: 2.5).frame(width: 14, height: 14)
                    }
            }
            if selectedDate != nil, let p = shown {
                RuleMark(x: .value("Selected", p.date))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .foregroundStyle(Theme.text.opacity(0.5))
            }
            if let p = shown {
                PointMark(x: .value("Date", p.date), y: .value("Best set", setLoad(p)))
                    .symbolSize(220)
                    .foregroundStyle(Theme.background)
                PointMark(x: .value("Date", p.date), y: .value("Best set", setLoad(p)))
                    .symbolSize(90)
                    .foregroundStyle(Theme.accent)
            }
        }
        .chartXScale(domain: xDomain)
        .chartYScale(domain: yRange)
        // Labels sit at their real dates (the range start, today, the goal date), not spread evenly.
        .chartXAxis {
            AxisMarks(values: axisDates) { value in
                AxisValueLabel(anchor: axisAnchor(value.as(Date.self))) {
                    if let date = value.as(Date.self) {
                        Text(axisLabel(date))
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.text)
                    }
                }
            }
        }
        .chartYAxis(.hidden)
        .chartPlotStyle { $0.padding(.horizontal, 8).clipped() }
        .chartXSelection(value: $selectedDate)
        .frame(height: height)
        .accessibilityLabel(chartSummary)
        .accessibilityChartDescriptor(OneRMChartDescriptor(name: name, units: units, points: visible))
    }

    private var axisDates: [Date] {
        // With a goal ahead, the goal date takes the right edge, so "Today" is left out instead of overlapping it.
        if let goal, goalIsAhead { return [start, goal.date] }
        return [start, now]
    }

    private func axisLabel(_ date: Date) -> String {
        if Calendar.current.isDate(date, inSameDayAs: now) { return "Today" }
        if date == start { return startLabel }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }

    /// The first label hangs right of its date and the last left of it, so neither is cut off at the edge.
    private func axisAnchor(_ date: Date?) -> UnitPoint {
        guard let date else { return .top }
        if date == axisDates.first { return .topLeading }
        if date == axisDates.last { return .topTrailing }
        return .top
    }

    /// What the chart shows, in a sentence: sessions and dates, the latest value, the change, the goal.
    private var chartSummary: String {
        guard let first = visible.first, let last = visible.last else {
            return "\(name) best set chart, no sessions in this period"
        }
        var text = "\(name) best set chart, "
        text += visible.count == 1 ? "1 session on \(first.dayLabel)" : "\(visible.count) sessions from \(first.dayLabel) to \(last.dayLabel)"
        text += ". Latest \(bestSetLine(last.best))"
        if let value = loadChange(since: start) {
            text += abs(value) < 1 ? ", holding steady" : ", \(value > 0 ? "up" : "down") \(jsNumber(abs(value).rounded())) \(units)"
        }
        if let goal {
            text += ". Goal \(Format.set(SetInput(weight: .number(goal.weight), reps: goal.reps), units: units))"
        }
        return text
    }

    /// The period's first day, with its year when it is not this year ("Mar 2024"), so All and 2Y read differently
    /// from YTD.
    private var startLabel: String {
        let thisYear = Calendar.current.component(.year, from: now)
        if Calendar.current.component(.year, from: start) == thisYear {
            return start.formatted(.dateTime.month(.abbreviated).day())
        }
        return start.formatted(.dateTime.month(.abbreviated).year())
    }

    // MARK: Goal

    @ViewBuilder
    private func goalSection(fill: Bool) -> some View {
        if let goal {
            Button { showGoal = true } label: { goalCard(goal, fill: fill) }
                .buttonStyle(.fluid)
                .accessibilityHint("Edit the goal")
        } else {
            Button { showGoal = true } label: { Label("Set a goal", systemImage: "target") }
                .buttonStyle(.glassSquircle)
        }
    }

    private func goalCard(_ goal: Goal, fill: Bool) -> some View {
        let status = goalStatus(goal, series, now)
        let latest = series.last.map(setLoad) ?? 0
        let since = Calendar.current.date(byAdding: .month, value: -3, to: now) ?? now
        let base = series.first(where: { $0.date >= since }).map(setLoad) ?? series.first.map(setLoad) ?? latest
        let span = goalLoad(goal) - base
        let progress = status == .reached ? 1 : span > 0 ? min(1, max(0, (latest - base) / span)) : 0
        let goalSet = SetInput(weight: .number(goal.weight), reps: goal.reps)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Goal: \(Format.set(goalSet, units: units))")
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 8)
                Text(goal.date.formatted(.dateTime.month(.abbreviated).day()))
            }
            .font(.headline)

            Text(goal.mode == .actual ? "Actual lift" : "Estimated")
                .font(.subheadline.weight(.semibold))

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(uiColor: .systemGray5))
                    Capsule().fill(Theme.text)
                        .frame(width: max(8, geo.size.width * progress))
                }
            }
            .frame(height: 8)
            .animation(reduceMotion ? nil : Theme.spring, value: progress)

            statusLine(status)
                .font(.headline)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: fill ? .infinity : nil, alignment: .topLeading)
        .background(Theme.tile, in: Theme.squircle)
        .contentShape(Theme.squircle)
        // One element: "Goal: 315 lb for 3 reps by Dec 31, on the bar. Reached."
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Goal: \(Format.set(goalSet, units: units)) by \(goal.date.formatted(.dateTime.month(.wide).day()))\(goal.mode == .actual ? ", actual lift" : ", estimated"). \(statusSentence(status))")
    }

    private func statusSentence(_ status: GoalStatus) -> String {
        switch status {
        case .reached: return "Reached."
        case .onPace: return "On pace."
        case let .behind(perWeek):
            return "Behind, \(jsNumber(max(1, perWeek.rounded(.up)))) \(units) a week needed."
        case .noTrend: return "Not enough data yet."
        }
    }

    @ViewBuilder
    private func statusLine(_ status: GoalStatus) -> some View {
        switch status {
        case .reached:
            HStack(spacing: 10) {
                ReachedBadge(phase: badgePhase ?? 2, reduceMotion: reduceMotion)
                Text("Reached")
            }
        case .onPace:
            Text("On pace")
        case let .behind(perWeek):
            Text("Behind · \(jsNumber(max(1, perWeek.rounded(.up)))) \(units) a week needed")
        case .noTrend:
            Text("Not enough data yet")
        }
    }

    // MARK: Recent

    @ViewBuilder
    private func recentTile(count: Int) -> some View {
        if !recent.isEmpty {
            VStack(alignment: .leading, spacing: Theme.group) {
                ForEach(Array(recent.prefix(count).enumerated()), id: \.offset) { i, session in
                    if i > 0 { Divider() }
                    SetTable(title: session.dayLabel,
                             detail: SetTable.detail(day: session.day, tags: session.tags),
                             sets: session.sets, units: units)
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.tile, in: Theme.squircle)
        }
    }

    // MARK: Celebration

    /// When the goal has just been reached and not celebrated before: the ring draws, the disc fills, the check
    /// draws, with the finish reward's haptics.
    private func startCelebration() {
        guard let goal, goalStatus(goal, series, now) == .reached,
              GoalStore.shared.celebrated[key] != true else { return }
        badgePhase = 0
        GoalStore.shared.markCelebrated(key)
        Task { @MainActor in
            Haptics.prepare()
            if reduceMotion {
                badgePhase = 2
                Haptics.success()
                return
            }
            try? await Task.sleep(for: .milliseconds(350))
            badgePhase = 1
            Haptics.rise(0.4)
            try? await Task.sleep(for: .milliseconds(170))
            Haptics.rise(0.6)
            try? await Task.sleep(for: .milliseconds(170))
            Haptics.rise(0.8)
            try? await Task.sleep(for: .milliseconds(160))
            badgePhase = 2
            try? await Task.sleep(for: .milliseconds(300))
            Haptics.success()
        }
    }
}

/// The 1RM chart as data, so VoiceOver can play it as an Audio Graph and step through the sessions.
private struct OneRMChartDescriptor: AXChartDescriptorRepresentable {
    let name: String
    let units: String
    let points: [ProgressPoint]

    func makeChartDescriptor() -> AXChartDescriptor {
        let values = points.map { point -> Double in
            if case let .number(n)? = point.best.weight, n > 0 { return n }
            return Double(point.best.reps)
        }
        let lo = values.min() ?? 0
        let hi = max(values.max() ?? 1, lo + 1)
        let x = AXCategoricalDataAxisDescriptor(title: "Session", categoryOrder: points.map(\.dayLabel))
        let y = AXNumericDataAxisDescriptor(title: "Best set (\(units))", range: lo...hi, gridlinePositions: []) {
            "\(jsNumber($0.rounded())) \(units)"
        }
        func load(_ point: ProgressPoint) -> Double {
            if case let .number(n)? = point.best.weight, n > 0 { return n }
            return Double(point.best.reps)
        }
        let series = AXDataSeriesDescriptor(name: name, isContinuous: true, dataPoints: points.map {
            AXDataPoint(x: $0.dayLabel, y: load($0), label: Format.set($0.best, units: units))
        })
        return AXChartDescriptor(title: "\(name) best set", summary: nil, xAxis: x, yAxis: y,
                                 additionalAxes: [], series: [series])
    }
}

/// The green ring, disc and check of a reached goal, small. `phase` as in the finish reward: 1 ring draws,
/// 2 disc fills and check draws.
private struct ReachedBadge: View {
    let phase: Int
    let reduceMotion: Bool

    private func motion(_ animation: Animation) -> Animation {
        reduceMotion ? .easeOut(duration: 0.2) : animation
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(Theme.success)
                .scaleEffect(phase >= 2 || reduceMotion ? 1 : 0.85)
                .opacity(phase >= 2 ? 1 : 0)
                .animation(motion(.spring(duration: 0.55, bounce: 0.45)), value: phase)
            Circle()
                .trim(from: 0, to: phase >= 1 ? 1 : 0)
                .stroke(Theme.success, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .padding(1.25)
                .animation(motion(.easeInOut(duration: 0.5)), value: phase)
            GoalCheckmark()
                .trim(from: 0, to: phase >= 2 ? 1 : 0)
                .stroke(Color.white, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                .frame(width: 12, height: 9)
                .animation(motion(.easeOut(duration: 0.3)), value: phase)
        }
        .frame(width: 26, height: 26)
        .accessibilityHidden(true)
    }
}

private struct GoalCheckmark: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY + rect.height * 0.1))
        path.addLine(to: CGPoint(x: rect.width * 0.36, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        return path
    }
}
