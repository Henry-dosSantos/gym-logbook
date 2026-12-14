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

    private var screen: ScreenSize { ScreenSize(horizontal: hSize, vertical: vSize) }

    var body: some View {
        let since = Calendar.current.date(byAdding: .month, value: -3, to: model.now) ?? model.now
        let all = progressList(model.doc, model.settings, model.now)
        let items = filtered(all)
        let sinceName = since.formatted(.dateTime.month(.abbreviated))
        if screen.wide {
            split(all, items, since: since, sinceName: sinceName)
        } else {
            stack(all, items, since: since, sinceName: sinceName)
        }
    }

    // MARK: Filtering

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
                .foregroundStyle(selected ? Color.black : Theme.text)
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
                        emptyTile("Nothing yet")
                            .padding(.horizontal, screen.margin)
                    } else {
                        filterBar(all)
                        Group {
                            if items.isEmpty {
                                emptyTile("No exercises match")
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
                if filtering {
                    ForEach(items, id: \.key) { item in
                        row(item, since: since, sinceName: sinceName)
                            .tag(item.key)
                            .listRowInsets(EdgeInsets())
                    }
                } else {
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
                    Text("Nothing yet").font(.body.weight(.semibold))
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
            firstDate: entryDates(model.doc, model.now).first
        )
    }

    private func row(_ item: ExerciseProgress, since: Date, sinceName: String) -> some View {
        let points = progressPoints(model.doc, model.settings, item.key, model.now)
        let line = changeText(change(points, since: since), "since \(sinceName)")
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
                    Text(jsNumber(latest.oneRm.rounded()))
                        .font(.title3.bold())
                        .fontDesign(.rounded)
                        .monospacedDigit()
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
            parts.append("est. one rep max \(jsNumber(latest.oneRm.rounded())) \(units)")
        } else if let set = item.latestSets.last {
            parts.append(Format.set(set, units: units))
        }
        if let line { parts.append(Format.spokenChange(line)) }
        if hasGoal { parts.append("has a goal") }
        return parts.joined(separator: ", ")
    }
}

/// "↑ 18 since Sep", "↓ 5 since Sep", "Holding steady", or nil without a change.
private func changeText(_ change: Double?, _ tail: String) -> String? {
    guard let change else { return nil }
    if abs(change) < 1 { return "Holding steady" }
    return "\(change > 0 ? "↑" : "↓") \(jsNumber(abs(change).rounded())) \(tail)"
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
    /// The first workout in the whole log: where All starts.
    let firstDate: Date?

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

    init(key: String, name: String, points: [ProgressPoint], recent: [RecentSession], firstDate: Date?) {
        self.key = key
        self.name = name
        self.points = points
        self.recent = recent
        self.firstDate = firstDate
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
    /// What the chart plots: the estimated 1RM, or for a real-set goal the heaviest weight lifted for its reps.
    private var series: [ProgressPoint] { goal.map { goalPoints(points, $0) } ?? points }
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
                        VStack(alignment: .leading, spacing: Theme.group) {
                            chart(height: chartHeight(geo.size.height))
                            axisLabels
                        }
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
                        recentTile(count: screen.wide ? recentCount(geo.size.height) : 3)
                    }
                }
                .padding(.horizontal, screen.margin)
                .padding(.bottom, screen.margin)
            }
        }
        .background(Theme.background)
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Group", systemImage: "square.stack.3d.up") { showGroup = true }
                    .accessibilityLabel("Group with other exercises")
            }
        }
        .sheet(isPresented: $showGoal) {
            GoalSheet(key: key, name: name, points: points)
                .environmentObject(model)
        }
        .sheet(isPresented: $showGroup) {
            GroupSheet(name: name)
                .environmentObject(model)
        }
        .sensoryFeedback(.selection, trigger: snappedIndex) { _, new in new != nil }
        .sensoryFeedback(.impact(weight: .medium), trigger: period)
        .onAppear(perform: startCelebration)
    }

    // MARK: Readout

    private var measureLabel: String {
        guard let goal, actual else { return "\(units) est. 1RM" }
        return goal.reps == 1 ? "\(units) heaviest single" : "\(units) heaviest for \(goal.reps)"
    }

    private var readout: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(jsNumber((shown?.oneRm ?? 0).rounded()))
                    .font(Theme.number(readoutSize))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: shown?.oneRm ?? 0))
                Text(measureLabel)
                    .font(.headline)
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
        let value = change(series, since: start)
        if period == .all {
            guard let first = series.first, let value else { return "" }
            if abs(value) < 1 { return "Holding steady" }
            let since = first.date.formatted(.dateTime.month(.abbreviated).year())
            return "\(value > 0 ? "↑" : "↓") \(jsNumber(abs(value).rounded())) since \(since)"
        }
        return changeText(value, period.phrase) ?? ""
    }

    // MARK: Chart

    private var xDomain: ClosedRange<Date> {
        let latestDate = series.last?.date ?? now
        var upper = max(now, latestDate)
        if let goal, goalIsAhead { upper = goal.date }
        return start...max(upper, start.addingTimeInterval(86400))
    }

    private var yDomain: ClosedRange<Double> {
        var values = visible.map(\.oneRm)
        // The last point before the period too, so the line entering from the left edge stays in view.
        if let before = series.last(where: { $0.date < start }) { values.append(before.oneRm) }
        if let goal { values.append(goal.target) }
        guard let lo = values.min(), let hi = values.max() else { return 0...1 }
        let pad = max((hi - lo) * 0.12, hi * 0.02, 1)
        return (lo - pad)...(hi + pad)
    }

    /// Every point is always on the chart and only the scales change with the period, so a new period morphs the
    /// line (it slides and stretches into place) instead of swapping one drawing for another. The plot is clipped,
    /// so points before the period stay out of sight.
    private func chart(height: CGFloat) -> some View {
        let yRange = yDomain
        let latest = series.last
        let projected: Double? = goal.flatMap { g in
            goalIsAhead ? projectedOneRm(series, on: g.date) : nil
        }
        return Chart {
            ForEach(Array(series.enumerated()), id: \.offset) { _, p in
                LineMark(x: .value("Date", p.date), y: .value("Value", p.oneRm), series: .value("Series", "History"))
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(Theme.text)
            }
            if let goal, goalIsAhead, let latest {
                RuleMark(xStart: .value("From", latest.date), xEnd: .value("To", goal.date),
                         y: .value("Goal", goal.target))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 5]))
                    .foregroundStyle(Theme.text)
                if let projected {
                    let end = min(max(projected, yRange.lowerBound), yRange.upperBound)
                    LineMark(x: .value("Date", latest.date), y: .value("Value", latest.oneRm),
                             series: .value("Series", "Projection"))
                        .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, dash: [1, 6]))
                        .foregroundStyle(Theme.text)
                    LineMark(x: .value("Date", goal.date), y: .value("Value", end),
                             series: .value("Series", "Projection"))
                        .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, dash: [1, 6]))
                        .foregroundStyle(Theme.text)
                }
                PointMark(x: .value("Date", goal.date), y: .value("Goal", goal.target))
                    .symbol {
                        Circle().strokeBorder(Theme.text, lineWidth: 2.5).frame(width: 14, height: 14)
                    }
            }
            if selectedDate != nil, let p = shown {
                RuleMark(x: .value("Selected", p.date))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .foregroundStyle(Theme.text.opacity(0.5))
            }
            if let p = shown {
                PointMark(x: .value("Date", p.date), y: .value("Value", p.oneRm))
                    .symbolSize(220)
                    .foregroundStyle(Theme.background)
                PointMark(x: .value("Date", p.date), y: .value("Value", p.oneRm))
                    .symbolSize(90)
                    .foregroundStyle(Theme.text)
            }
        }
        .chartXScale(domain: xDomain)
        .chartYScale(domain: yRange)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartPlotStyle { $0.padding(.horizontal, 8).clipped() }
        .chartXSelection(value: $selectedDate)
        .frame(height: height)
        .accessibilityLabel(chartSummary)
    }

    /// What the chart shows, in a sentence: sessions and dates, the latest value, the change, the goal.
    private var chartSummary: String {
        let what = actual ? "heaviest set" : "estimated one rep max"
        guard let first = visible.first, let last = visible.last else {
            return "\(name) \(what) chart, no sessions in this period"
        }
        var text = "\(name) \(what) chart, "
        text += visible.count == 1 ? "1 session on \(first.dayLabel)" : "\(visible.count) sessions from \(first.dayLabel) to \(last.dayLabel)"
        text += ". Latest \(jsNumber(last.oneRm.rounded())) \(units)"
        if let value = change(series, since: start) {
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

    private var axisLabels: some View {
        HStack {
            Text(startLabel)
                .contentTransition(.opacity)
            Spacer()
            Text("Today")
            if let goal, goalIsAhead {
                Spacer()
                Text(goal.date.formatted(.dateTime.month(.abbreviated).day()))
            }
        }
        .font(.footnote.weight(.semibold))
        .padding(.horizontal, 8)
        .animation(Theme.snappy, value: period)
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
        let latest = series.last?.oneRm ?? 0
        let since = Calendar.current.date(byAdding: .month, value: -3, to: now) ?? now
        let base = series.first(where: { $0.date >= since })?.oneRm ?? series.first?.oneRm ?? latest
        let span = goal.target - base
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

            Text(goal.mode == .actual ? "On the bar" : "Estimated max")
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
        .accessibilityLabel("Goal: \(Format.set(goalSet, units: units)) by \(goal.date.formatted(.dateTime.month(.wide).day()))\(goal.mode == .actual ? ", on the bar" : ", estimated"). \(statusSentence(status))")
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
                .fill(Theme.reward)
                .scaleEffect(phase >= 2 || reduceMotion ? 1 : 0.85)
                .opacity(phase >= 2 ? 1 : 0)
                .animation(motion(.spring(duration: 0.55, bounce: 0.45)), value: phase)
            Circle()
                .trim(from: 0, to: phase >= 1 ? 1 : 0)
                .stroke(Theme.reward, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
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

// MARK: - History
// (Kept in this file so a project generated before it existed still compiles without running xcodegen.)


/// Past workouts on a month calendar. Days with a workout are filled; tap one to see it under the calendar, every
/// exercise with its sets. Viewing is the point; tap a set to fix it if it was logged wrong.
struct HistoryScreen: View {
    @EnvironmentObject private var model: AppModel
    @State private var year = 0
    @State private var month = 0
    /// The workout shown under the calendar, by its entry index.
    @State private var selected: Int?
    @State private var editing: PastEdit?

    private let calendar = Calendar.current

    var body: some View {
        let days = model.history
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.section) {
                    if days.isEmpty {
                        Text("Workouts you log show up here.")
                            .font(.body)
                    } else {
                        VStack(spacing: Theme.group) {
                            monthHeader(days)
                            grid(days)
                        }
                        .padding(16)
                        .background(Theme.tile, in: Theme.squircle)
                        if let day = days.last(where: { $0.entry == selected }) {
                            detail(day)
                        }
                    }
                }
                .padding(.horizontal, Theme.margin)
                .padding(.top, 8)
                .padding(.bottom, Theme.section)
            }
            .background(Theme.background)
            .navigationTitle("History")
            .navigationBarTitleDisplayMode(.large)
            .onAppear { start(days) }
            .sheet(item: $editing) { edit in
                SetEditSheet(index: edit.index, original: edit.set,
                             allowsBodyweight: bodyweightPossible(model.doc, model.settings, edit.name)) { set in
                    model.editSet(entry: edit.entry, edit.name, at: edit.index, to: set)
                }
                .environmentObject(model)
            }
            .sensoryFeedback(.selection, trigger: selected)
        }
    }

    /// Opens on the month of the latest workout, with it selected.
    private func start(_ days: [WorkoutDay]) {
        guard year == 0 else { return }
        if let last = days.last {
            year = last.year
            month = last.month
            selected = last.entry
        } else {
            let c = calendar.dateComponents([.year, .month], from: model.now)
            year = c.year ?? 2026
            month = c.month ?? 1
        }
    }

    // MARK: Month

    private func monthHeader(_ days: [WorkoutDay]) -> some View {
        let first = days.first.map { $0.year * 12 + $0.month } ?? 0
        let now = calendar.dateComponents([.year, .month], from: model.now)
        let last = max((now.year ?? year) * 12 + (now.month ?? month), days.last.map { $0.year * 12 + $0.month } ?? 0)
        let here = year * 12 + month
        return HStack {
            Button { move(-1) } label: { Image(systemName: "chevron.left") }
                .buttonStyle(GlassCircleStyle())
                .disabled(here <= first)
                .accessibilityLabel("Previous month")
            Spacer()
            Text(monthTitle)
                .font(.title3.weight(.bold))
                .fontDesign(.rounded)
                .contentTransition(.numericText())
            Spacer()
            Button { move(1) } label: { Image(systemName: "chevron.right") }
                .buttonStyle(GlassCircleStyle())
                .disabled(here >= last)
                .accessibilityLabel("Next month")
        }
    }

    private var monthTitle: String {
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: 1)) else { return "" }
        return date.formatted(.dateTime.month(.wide).year())
    }

    private func move(_ by: Int) {
        let index = year * 12 + (month - 1) + by
        withAnimation(Theme.snappy) {
            year = index / 12
            month = index % 12 + 1
        }
    }

    // MARK: Grid

    private func grid(_ days: [WorkoutDay]) -> some View {
        // The last workout on a date, when a day has more than one entry.
        var onDay: [Int: WorkoutDay] = [:]
        for d in days where d.year == year && d.month == month { onDay[d.day] = d }
        let first = calendar.date(from: DateComponents(year: year, month: month, day: 1)) ?? model.now
        let count = calendar.range(of: .day, in: .month, for: first)?.count ?? 30
        let lead = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let ordered = Array(symbols[(calendar.firstWeekday - 1)...] + symbols[..<(calendar.firstWeekday - 1)])
        let today = calendar.dateComponents([.year, .month, .day], from: model.now)
        let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)

        // Blank cells before the 1st, then the days: one list, so every cell has its own id.
        let cells: [Int?] = Array(repeating: nil, count: lead) + Array(1...count)

        return VStack(spacing: 6) {
            HStack(spacing: 4) {
                ForEach(Array(ordered.enumerated()), id: \.offset) { _, s in
                    Text(s)
                        .font(.footnote.weight(.bold))
                        .frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(cells.indices, id: \.self) { cell in
                    if let day = cells[cell] {
                        let workout = onDay[day]
                        let isToday = today.year == year && today.month == month && today.day == day
                        let isSelected = workout != nil && workout?.entry == selected
                        Button {
                            if let workout { withAnimation(Theme.snappy) { selected = workout.entry } }
                        } label: {
                            Text("\(day)")
                                .font(.body.weight(workout == nil ? .regular : .bold))
                                .monospacedDigit()
                                .foregroundStyle(workout != nil ? Color.black : Theme.text)
                                .frame(width: 38, height: 38)
                                .background {
                                    if workout != nil {
                                        Circle().fill(Theme.text)
                                    }
                                }
                                .overlay {
                                    if isSelected {
                                        Circle().stroke(Theme.text, lineWidth: 2).padding(-4)
                                    } else if isToday && workout == nil {
                                        Circle().stroke(Theme.text, lineWidth: 1.5)
                                    }
                                }
                                .frame(maxWidth: .infinity, minHeight: 40)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        // Not disabled: that would dim the number. A day without a workout just does nothing.
                        .accessibilityLabel(dayLabel(day, workout))
                    } else {
                        Color.clear.frame(height: 40)
                    }
                }
            }
        }
    }

    private func dayLabel(_ day: Int, _ workout: WorkoutDay?) -> String {
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day)) else { return "\(day)" }
        let text = date.formatted(.dateTime.month(.wide).day())
        guard let workout else { return text }
        return "\(text), \(workout.dayName ?? "Workout"), \(Format.setCount(workout.exercises.reduce(0) { $0 + $1.sets.count }))"
    }

    // MARK: Detail

    private func detail(_ day: WorkoutDay) -> some View {
        let date = calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day))
        return VStack(alignment: .leading, spacing: Theme.group) {
            HStack(alignment: .firstTextBaseline) {
                Text(day.dayName ?? "Workout")
                    .font(.title2.bold())
                    .fontDesign(.rounded)
                Spacer(minLength: 8)
                if let date {
                    Text(date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                        .font(.subheadline.weight(.semibold))
                }
            }
            ForEach(day.exercises, id: \.key) { ex in
                VStack(alignment: .leading, spacing: Theme.group) {
                    Text(properName(ex.name)).font(.headline)
                    SetRows(sets: ex.sets, units: model.prefs.units) { i in
                        editing = PastEdit(entry: day.entry, name: ex.name, index: i, set: ex.sets[i])
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.tile, in: Theme.squircle)
            }
        }
        .id(day.entry)
        .transition(.opacity)
    }
}

/// A set in a past workout, tapped to fix.
private struct PastEdit: Identifiable {
    let entry: Int
    let name: String
    let index: Int
    let set: SetInput
    var id: String { "\(entry)-\(name)-\(index)" }
}
