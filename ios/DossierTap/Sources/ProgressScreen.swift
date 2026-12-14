import Accessibility
import Charts
import DossierCore
import SwiftUI

// MARK: - List

/// Every exercise with its trend. Tap one for its chart and goal. Black and white; the one colour is the green
/// check of a reached goal.
struct ProgressScreen: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var goals = GoalStore.shared

    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.verticalSizeClass) private var vSize
    /// Wide: the exercise shown in the detail column.
    @State private var selection: String?
    @State private var columnVisibility = NavigationSplitViewVisibility.all

    private var screen: ScreenSize { ScreenSize(horizontal: hSize, vertical: vSize) }

    var body: some View {
        let since = Calendar.current.date(byAdding: .month, value: -3, to: model.now) ?? model.now
        let items = progressList(model.doc, model.settings, model.now)
        let sinceName = since.formatted(.dateTime.month(.abbreviated))
        if screen.wide {
            split(items, since: since, sinceName: sinceName)
        } else {
            stack(items, since: since, sinceName: sinceName)
        }
    }

    /// Compact: the list, and a push to the detail.
    private func stack(_ items: [ExerciseProgress], since: Date, sinceName: String) -> some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    if items.isEmpty {
                        Text("Nothing yet")
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(20)
                            .background(Theme.tile, in: Theme.squircle)
                    } else {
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
                }
                .padding(.horizontal, screen.margin)
                .padding(.bottom, screen.margin)
            }
            .background(Theme.background)
            .navigationTitle("Progress")
            .navigationBarTitleDisplayMode(.large)
            .navigationDestination(for: String.self) { key in
                detail(key, items)
            }
        }
    }

    /// Wide: the exercises in the sidebar, the chart and goal in the content column (the first one by default).
    private func split(_ items: [ExerciseProgress], since: Date, sinceName: String) -> some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            List(items, id: \.key, selection: $selection) { item in
                row(item, since: since, sinceName: sinceName)
                    .tag(item.key)
                    .listRowInsets(EdgeInsets())
            }
            .listStyle(.sidebar)
            .overlay {
                if items.isEmpty {
                    Text("Nothing yet").font(.body.weight(.semibold))
                }
            }
            .navigationTitle("Progress")
        } detail: {
            if let key = selection ?? items.first?.key {
                detail(key, items)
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
            reps: repsPoints(model.doc, model.settings, key, model.now)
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
                    // The number is the estimated 1RM: say so, small, under it.
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(jsNumber(latest.oneRm.rounded()))
                            .font(.title3.bold())
                            .fontDesign(.rounded)
                            .monospacedDigit()
                        Text("\(units) 1RM")
                            .font(.caption2.weight(.bold))
                            .textCase(.uppercase)
                    }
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

private enum ChartRange: CaseIterable, Hashable {
    case threeMonths, sixMonths, year, all

    var title: String {
        switch self {
        case .threeMonths: return "3M"
        case .sixMonths: return "6M"
        case .year: return "1Y"
        case .all: return "All"
        }
    }

    var months: Int? {
        switch self {
        case .threeMonths: return 3
        case .sixMonths: return 6
        case .year: return 12
        case .all: return nil
        }
    }

    var spoken: String {
        switch self {
        case .threeMonths: return "3 months"
        case .sixMonths: return "6 months"
        case .year: return "1 year"
        case .all: return "All time"
        }
    }

    var phrase: String {
        switch self {
        case .threeMonths: return "in 3 months"
        case .sixMonths: return "in 6 months"
        case .year: return "in a year"
        case .all: return ""
        }
    }
}

private func rangeStart(_ range: ChartRange, _ points: [ProgressPoint], _ now: Date) -> Date {
    if let months = range.months {
        return Calendar.current.date(byAdding: .month, value: -months, to: now) ?? now
    }
    return points.first?.date ?? now
}

struct ExerciseDetail: View {
    let key: String
    let name: String
    let points: [ProgressPoint]
    let recent: [RecentSession]
    /// Bodyweight exercises (no 1RM): the most reps in a set per session, charted instead.
    let reps: [RepsPoint]

    @EnvironmentObject private var model: AppModel
    @ObservedObject private var goals = GoalStore.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.verticalSizeClass) private var vSize

    @State private var range: ChartRange
    @State private var selectedDate: Date?
    @State private var showGoal = false
    @ScaledMetric(relativeTo: .largeTitle) private var readoutSize: CGFloat = 60
    /// 0 nothing, 1 ring draws, 2 disc fills and check draws. Nil: settled (already celebrated or not reached).
    @State private var badgePhase: Int?

    init(key: String, name: String, points: [ProgressPoint], recent: [RecentSession], reps: [RepsPoint] = []) {
        self.key = key
        self.name = name
        self.points = points
        self.recent = recent
        self.reps = reps
        let now = Date()
        let start = rangeStart(.threeMonths, points, now)
        _range = State(initialValue: points.filter { $0.date >= start }.count >= 2 ? .threeMonths : .all)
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
    private var start: Date { rangeStart(range, points, now) }
    private var visible: [ProgressPoint] { points.filter { $0.date >= start } }
    private var goalIsAhead: Bool { goal.map { $0.date > now } ?? false }

    /// The visible point nearest the finger.
    private var snappedIndex: Int? {
        guard let selectedDate, !visible.isEmpty else { return nil }
        return visible.indices.min {
            abs(visible[$0].date.timeIntervalSince(selectedDate)) < abs(visible[$1].date.timeIntervalSince(selectedDate))
        }
    }

    private var shown: ProgressPoint? { snappedIndex.map { visible[$0] } ?? points.last }

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.section) {
                    if !points.isEmpty {
                        readout
                        chart(height: chartHeight(geo.size.height))
                        rangeButtons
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
                }
                .padding(.horizontal, screen.margin)
                .padding(.bottom, screen.margin)
            }
        }
        .background(Theme.background)
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showGoal) {
            GoalSheet(key: key, name: name, latest: points.last)
                .environmentObject(model)
        }
        .sensoryFeedback(.selection, trigger: snappedIndex) { _, new in new != nil }
        .sensoryFeedback(.impact(weight: .light), trigger: range)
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

    private var readout: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(jsNumber((shown?.oneRm ?? 0).rounded()))
                    .font(Theme.number(readoutSize))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: shown?.oneRm ?? 0))
                Text("\(units) est. 1RM")
                    .font(.headline)
            }
            Text(secondLine)
                .font(.headline)
                .contentTransition(.numericText())
                .frame(minHeight: 22, alignment: .leading)
        }
        .animation(Theme.snappy, value: shown?.date)
        .animation(Theme.snappy, value: range)
    }

    private var secondLine: String {
        if selectedDate != nil, let p = shown {
            return "\(p.dayLabel) · \(Format.set(p.best, units: units))"
        }
        let value = change(points, since: start)
        if range == .all {
            guard let first = points.first, let value else { return "" }
            if abs(value) < 1 { return "Holding steady" }
            let since = first.date.formatted(.dateTime.month(.abbreviated).year())
            return "\(value > 0 ? "↑" : "↓") \(jsNumber(abs(value).rounded())) \(units) since \(since)"
        }
        return changeText(value, range.phrase, units: units) ?? ""
    }

    // MARK: Chart

    private var xDomain: ClosedRange<Date> {
        let latestDate = points.last?.date ?? now
        var upper = max(now, latestDate)
        if let goal, goalIsAhead { upper = goal.date }
        return start...max(upper, start.addingTimeInterval(86400))
    }

    private var yDomain: ClosedRange<Double> {
        var values = visible.map(\.oneRm)
        if let goal { values.append(goal.oneRm) }
        guard let lo = values.min(), let hi = values.max() else { return 0...1 }
        let pad = max((hi - lo) * 0.12, hi * 0.02, 1)
        return (lo - pad)...(hi + pad)
    }

    private func chart(height: CGFloat) -> some View {
        let yRange = yDomain
        let latest = points.last
        let projected: Double? = goal.flatMap { g in
            goalIsAhead ? projectedOneRm(points, on: g.date) : nil
        }
        return Chart {
            ForEach(Array(visible.enumerated()), id: \.offset) { _, p in
                LineMark(x: .value("Date", p.date), y: .value("1RM", p.oneRm), series: .value("Series", "History"))
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(Theme.text)
            }
            if let goal, goalIsAhead, let latest {
                RuleMark(xStart: .value("From", latest.date), xEnd: .value("To", goal.date),
                         y: .value("Goal", goal.oneRm))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 5]))
                    .foregroundStyle(Theme.text)
                if let projected {
                    let end = min(max(projected, yRange.lowerBound), yRange.upperBound)
                    LineMark(x: .value("Date", latest.date), y: .value("1RM", latest.oneRm),
                             series: .value("Series", "Projection"))
                        .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, dash: [1, 6]))
                        .foregroundStyle(Theme.text)
                    LineMark(x: .value("Date", goal.date), y: .value("1RM", end),
                             series: .value("Series", "Projection"))
                        .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, dash: [1, 6]))
                        .foregroundStyle(Theme.text)
                }
                PointMark(x: .value("Date", goal.date), y: .value("Goal", goal.oneRm))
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
                PointMark(x: .value("Date", p.date), y: .value("1RM", p.oneRm))
                    .symbolSize(220)
                    .foregroundStyle(Theme.background)
                PointMark(x: .value("Date", p.date), y: .value("1RM", p.oneRm))
                    .symbolSize(90)
                    .foregroundStyle(Theme.text)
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
        .chartPlotStyle { $0.padding(.horizontal, 8) }
        .chartXSelection(value: $selectedDate)
        .frame(height: height)
        .animation(reduceMotion ? nil : Theme.spring, value: range)
        .accessibilityLabel(chartSummary)
        .accessibilityChartDescriptor(OneRMChartDescriptor(name: name, units: units, points: visible))
    }

    private var axisDates: [Date] {
        var dates = [start, now]
        if let goal, goalIsAhead { dates.append(goal.date) }
        return dates
    }

    private func axisLabel(_ date: Date) -> String {
        if Calendar.current.isDate(date, inSameDayAs: now) { return "Today" }
        if date == start { return start.formatted(.dateTime.month(.abbreviated)) }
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
            return "\(name) estimated one rep max chart, no sessions in this range"
        }
        var text = "\(name) estimated one rep max chart, "
        text += visible.count == 1 ? "1 session on \(first.dayLabel)" : "\(visible.count) sessions from \(first.dayLabel) to \(last.dayLabel)"
        text += ". Latest \(jsNumber(last.oneRm.rounded())) \(units)"
        if let value = change(points, since: start) {
            text += abs(value) < 1 ? ", holding steady" : ", \(value > 0 ? "up" : "down") \(jsNumber(abs(value).rounded())) \(units)"
        }
        if let goal {
            text += ". Goal \(Format.set(SetInput(weight: .number(goal.weight), reps: goal.reps), units: units))"
        }
        return text
    }

    // MARK: Range

    /// Several glass capsules side by side: one container, so they render as one layer and blend as the
    /// selection moves.
    private var rangeButtons: some View {
        GlassEffectContainer(spacing: 8) {
            HStack(spacing: 8) {
                ForEach(ChartRange.allCases, id: \.self) { r in
                    Button {
                        withAnimation(reduceMotion ? nil : Theme.spring) {
                            range = r
                            selectedDate = nil
                        }
                    } label: {
                        Text(r.title).modifier(RangeLabel(selected: r == range))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(r.spoken)
                    .accessibilityAddTraits(r == range ? .isSelected : [])
                }
            }
        }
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
        let status = goalStatus(goal, points, now)
        let latest = points.last?.oneRm ?? 0
        let since = Calendar.current.date(byAdding: .month, value: -3, to: now) ?? now
        let base = points.first(where: { $0.date >= since })?.oneRm ?? points.first?.oneRm ?? latest
        let span = goal.oneRm - base
        let progress = span > 0 ? min(1, max(0, (latest - base) / span)) : (latest >= goal.oneRm ? 1 : 0)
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
        // One element: "Goal: 315 lb for 3 reps by Dec 31. Reached."
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Goal: \(Format.set(goalSet, units: units)) by \(goal.date.formatted(.dateTime.month(.wide).day())). \(statusSentence(status))")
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
        guard let goal, goalStatus(goal, points, now) == .reached,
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
        let values = points.map(\.oneRm)
        let lo = values.min() ?? 0
        let hi = max(values.max() ?? 1, lo + 1)
        let x = AXCategoricalDataAxisDescriptor(title: "Session", categoryOrder: points.map(\.dayLabel))
        let y = AXNumericDataAxisDescriptor(title: "Estimated 1RM (\(units))", range: lo...hi, gridlinePositions: []) {
            "\(jsNumber($0.rounded())) \(units)"
        }
        let series = AXDataSeriesDescriptor(name: name, isContinuous: true, dataPoints: points.map {
            AXDataPoint(x: $0.dayLabel, y: $0.oneRm.rounded(), label: Format.set($0.best, units: units))
        })
        return AXChartDescriptor(title: "\(name) estimated 1RM", summary: nil, xAxis: x, yAxis: y,
                                 additionalAxes: [], series: [series])
    }
}

/// A range button: solid text colour when selected, glass otherwise.
private struct RangeLabel: ViewModifier {
    let selected: Bool

    func body(content: Content) -> some View {
        let shape = Capsule()
        content
            .font(.headline)
            .foregroundStyle(selected ? Theme.onText : Theme.text)
            .frame(maxWidth: .infinity, minHeight: Theme.tap)
            .contentShape(shape)
            .glassEffect(.choice(selected: selected), in: shape)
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
    /// A workout whose Delete was tapped, waiting for the confirm.
    @State private var deleting: WorkoutDay?
    /// "entry-key" of the exercises whose warm-ups are expanded.
    @State private var openWarmups: Set<String> = []
    /// One calendar day: 38 pt at the default text size, never under the 44 pt tap height with its padding.
    @ScaledMetric(relativeTo: .body) private var cell: CGFloat = 38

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
                        .contentShape(Rectangle())
                        .simultaneousGesture(monthSwipe(days))
                        .background(Theme.tile, in: Theme.squircle)
                        // Every workout on the selected date, not only the last one.
                        if let picked = days.last(where: { $0.entry == selected }) {
                            let sameDay = days.filter {
                                $0.year == picked.year && $0.month == picked.month && $0.day == picked.day
                            }
                            ForEach(sameDay, id: \.entry) { day in
                                detail(day)
                            }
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
            .confirmationDialog(deleting.map { "Delete \($0.dayName ?? "this workout")?" } ?? "",
                                isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                                titleVisibility: .visible) {
                Button("Delete workout", role: .destructive) {
                    if let day = deleting {
                        withAnimation(Theme.spring) {
                            model.deleteWorkout(entry: day.entry)
                            selected = model.history.last?.entry
                        }
                    }
                    deleting = nil
                }
                Button("Cancel", role: .cancel) { deleting = nil }
            } message: {
                Text("Every set of it is removed from the log. A snapshot in Settings can bring it back.")
            }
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
        // Every workout on a date (a day can have more than one entry); the last one is what a tap selects.
        var onDayAll: [Int: [WorkoutDay]] = [:]
        for d in days where d.year == year && d.month == month { onDayAll[d.day, default: []].append(d) }
        let onDay = onDayAll.mapValues { $0.last! }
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
                        let isSelected = onDayAll[day]?.contains(where: { $0.entry == selected }) ?? false
                        Button {
                            if let workout { withAnimation(Theme.snappy) { selected = workout.entry } }
                        } label: {
                            Text("\(day)")
                                .font(.body.weight(workout == nil ? .regular : .bold))
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                                .foregroundStyle(workout != nil ? Theme.onText : Theme.text)
                                .frame(width: cell, height: cell)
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
                                .frame(maxWidth: .infinity, minHeight: max(Theme.tap, cell + 6))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        // Not disabled: that would dim the number. A day without a workout just does nothing.
                        .accessibilityLabel(dayLabel(day, onDayAll[day] ?? []))
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    } else {
                        Color.clear.frame(height: max(Theme.tap, cell + 6))
                    }
                }
            }
        }
    }

    private func dayLabel(_ day: Int, _ workouts: [WorkoutDay]) -> String {
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day)) else { return "\(day)" }
        let text = date.formatted(.dateTime.month(.wide).day())
        guard !workouts.isEmpty else { return text }
        let each = workouts.map {
            "\($0.dayName ?? "Workout"), \(Format.setCount($0.exercises.reduce(0) { $0 + $1.sets.count }))"
        }
        return ([text] + each).joined(separator: ", ")
    }

    /// Swipe the month sideways, as well as the chevrons. Simultaneous, so it never takes the page's scroll.
    private func monthSwipe(_ days: [WorkoutDay]) -> some Gesture {
        DragGesture(minimumDistance: 30)
            .onEnded { value in
                let dx = value.translation.width
                guard abs(dx) > 60, abs(dx) > abs(value.translation.height) * 1.5 else { return }
                let first = days.first.map { $0.year * 12 + $0.month } ?? 0
                let now = calendar.dateComponents([.year, .month], from: model.now)
                let last = max((now.year ?? year) * 12 + (now.month ?? month),
                               days.last.map { $0.year * 12 + $0.month } ?? 0)
                let here = year * 12 + month
                if dx < 0, here < last { move(1) }
                if dx > 0, here > first { move(-1) }
            }
    }

    // MARK: Detail

    private func detail(_ day: WorkoutDay) -> some View {
        let date = calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day))
        return VStack(alignment: .leading, spacing: Theme.group) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(day.dayName ?? "Workout")
                        .font(.title2.bold())
                        .fontDesign(.rounded)
                    if let date {
                        Text(date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                            .font(.subheadline.weight(.semibold))
                    }
                }
                Spacer(minLength: 8)
                Button {
                    deleting = day
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(GlassCircleStyle())
                .accessibilityLabel("Delete workout")
            }
            ForEach(day.exercises, id: \.key) { ex in
                let warm = model.warmups(entry: day.entry, ex.name)
                let open = openWarmups.contains("\(day.entry)-\(ex.key)")
                VStack(alignment: .leading, spacing: Theme.group) {
                    HStack {
                        Text(properName(ex.name)).font(.headline)
                        Spacer(minLength: 8)
                        // Warm-ups stay hidden until this is tapped.
                        if !warm.isEmpty {
                            Button {
                                withAnimation(Theme.snappy) {
                                    let id = "\(day.entry)-\(ex.key)"
                                    if open { openWarmups.remove(id) } else { openWarmups.insert(id) }
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Text(warm.count == 1 ? "1 warm-up" : "\(warm.count) warm-ups")
                                    Image(systemName: "chevron.down")
                                        .font(.caption.weight(.bold))
                                        .rotationEffect(.degrees(open ? 180 : 0))
                                        .accessibilityHidden(true)
                                }
                                .font(.subheadline.weight(.semibold))
                                .frame(minHeight: Theme.tap)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.fluid)
                            .accessibilityValue(open ? "Shown" : "Hidden")
                        }
                    }
                    if open {
                        SetRows(sets: warm, units: model.prefs.units)
                            .opacity(0.7)
                    }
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
