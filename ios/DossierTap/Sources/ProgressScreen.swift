import Accessibility
import Charts
import DossierCore
import SwiftUI

// MARK: - List

/// A filter chip on the Progress list: a body part, upper or lower body, or what it is done with.
enum ProgressFilter: Hashable {
    case upper, lower
    case group(String)
    case part(BodyPart)
    case gear(Equipment)

    var title: String {
        switch self {
        case .upper: return "Upper"
        case .lower: return "Lower"
        case let .group(g): return g
        case let .part(p): return p.title
        case let .gear(e): return e.title
        }
    }

    func matches(_ item: ExerciseProgress, _ layout: ProgressOrganization) -> Bool {
        let groups = layout.groups(for: item)
        switch self {
        case .upper: return !groups.isDisjoint(with: ["Chest", "Back", "Shoulders", "Arms"])
        case .lower: return groups.contains("Legs")
        case let .group(g): return groups.contains(g)
        case let .part(p): return groups.contains("Arms") && bodyPart(item.name) == p
        case let .gear(e): return equipment(item.name) == e
        }
    }
}

/// Collapse the smaller arm groups for browsing. Filters still distinguish each muscle.
private struct ProgressSection: Identifiable {
    let id: String
    let items: [ExerciseProgress]
}

private enum ProgressPanel: Identifiable {
    case pins, group(String), edit(ExerciseProgress)

    var id: String {
        switch self {
        case .pins: return "pins"
        case .group(let name): return "group-" + name
        case .edit(let item): return "edit-" + item.key
        }
    }
}

private struct GoalTarget: View {
    var body: some View {
        Image(systemName: "target")
            .overlay { Circle().fill(Theme.accent).frame(width: 6, height: 6) }
            .accessibilityLabel("Has a goal")
    }
}

struct ProgressScreen: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var goals = GoalStore.shared
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.verticalSizeClass) private var vSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selection: String?
    @State private var query = ""
    @State private var bodyFilter: ProgressFilter?
    @State private var gearFilter: ProgressFilter?
    @State private var filtersOpen = false
    @State private var panel: ProgressPanel?
    private var layout: ProgressOrganization { model.prefs.organization }
    @State private var resetGroup: String?
    @State private var expanded: String?
    @FocusState private var searching: Bool

    private var screen: ScreenSize { ScreenSize(horizontal: hSize, vertical: vSize) }
    private var hasFilters: Bool { bodyFilter != nil || gearFilter != nil }

    var body: some View {
        let all = model.progressExercises
        let items = filtered(all)
        if screen.wide {
            NavigationSplitView {
                library(all, items: items)
            } detail: {
                if let key = selection ?? items.first?.key { detail(key, all).id(key) }
            }
        } else {
            NavigationStack {
                library(all, items: items)
                    .navigationDestination(for: String.self) { detail($0, all) }
            }
        }
    }

    /// The exercises left by the search and the chips. A search matches every word typed, anywhere in the name
    /// ("pull wide" finds "Wide weighted pull ups"); names that start with the search come first.
    private func filtered(_ items: [ExerciseProgress]) -> [ExerciseProgress] {
        guard hasFilters || !query.isEmpty else { return items }
        let words = normName(query).split(separator: " ").map(String.init)
        let kept = items.filter { item in
            let name = normName(item.name)
            return words.allSatisfy { name.contains($0) }
                && (bodyFilter?.matches(item, layout) ?? true)
                && (gearFilter?.matches(item, layout) ?? true)
        }
        guard let first = words.first else { return kept }
        return kept.stableSorted { a, b in
            normName(a.name).hasPrefix(first) && !normName(b.name).hasPrefix(first)
        }
    }

    private func sections(_ items: [ExerciseProgress]) -> [ProgressSection] {
        var groups: [String: [ExerciseProgress]] = [:]
        for item in items {
            for group in layout.groups(for: item) { groups[group, default: []].append(item) }
        }
        return ProgressOrganization.groups.compactMap { name in
            guard let lifts = groups[name] else { return nil }
            return ProgressSection(id: name, items: lifts.stableSorted {
                ($0.lastDate ?? .distantPast) > ($1.lastDate ?? .distantPast)
            })
        }
    }

    private func library(_ all: [ExerciseProgress], items: [ExerciseProgress]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Progress").font(.largeTitle.bold()).fontDesign(.rounded)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
            }
            if !all.isEmpty {
                searchBar
                if hasFilters {
                    HStack {
                        Text([bodyFilter?.title, gearFilter?.title].compactMap { $0 }.joined(separator: " · "))
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Button("Clear filters") { bodyFilter = nil; gearFilter = nil }
                            .font(.subheadline.bold()).frame(minHeight: Theme.tap)
                    }
                }
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 9) {
                    if items.isEmpty {
                        Text(all.isEmpty ? "Log a workout to see progress." : "No exercises match")
                            .font(.body.weight(.semibold)).padding(.vertical, 18)
                    } else if hasFilters || !query.trimmingCharacters(in: .whitespaces).isEmpty {
                        exerciseRows(items)
                            .background(Theme.tile, in: Theme.squircleSmall)
                    } else {
                        let groups = sections(all)
                        pinSection(all)
                        HStack {
                            Text("By muscle group").font(.headline)
                            Spacer()
                            Text("\(all.count) \(all.count == 1 ? "exercise" : "exercises")")
                                .font(.subheadline).foregroundStyle(Theme.mid)
                        }
                        .padding(.vertical, 4)
                        ForEach(groups) { group in
                            groupView(group, first: groups.first?.id)
                        }
                    }
                }
                .padding(.bottom, 12)
            }
            .returnToTop(on: .progress)
            .scrollDismissesKeyboard(.immediately)
            .scrollIndicators(.hidden)
        }
        .padding(.horizontal, screen.margin)
        .padding(.top, 10)
        .background(Theme.background)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .navigationBar)
        .cardCover(isPresented: Binding(get: { resetGroup != nil }, set: { if !$0 { resetGroup = nil } })) {
            ConfirmCard(title: "Reset \(resetGroup ?? "")?", message: "Restore default muscle groups. Your pins and workout log stay intact.",
                        confirmTitle: "Reset", confirm: {
                if let name = resetGroup {
                    model.organizeProgress { $0.reset(name == "all groups" ? nil : name, in: all) }
                }
                resetGroup = nil
            }, cancel: { resetGroup = nil })
        }
        .sheet(item: $panel) { route in
            ProgressOrganizer(route: route, all: all)
                .environmentObject(model)
        }
        .sheet(isPresented: $filtersOpen) {
            ProgressFilters(all: all, query: query, layout: layout, part: bodyFilter, gear: gearFilter) { part, gear in
                bodyFilter = part
                gearFilter = gear
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.mid)
                TextField("Search exercises", text: $query)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .focused($searching)
                    .submitLabel(.search)
                    .onSubmit { searching = false }
                if !query.isEmpty {
                    Button("Clear search", systemImage: "xmark.circle.fill") { query = "" }
                        .labelStyle(.iconOnly).frame(minWidth: 36, minHeight: Theme.tap)
                }
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 46)
            .background(Theme.tile, in: Capsule())
            Button {
                searching = false
                filtersOpen = true
            } label: {
                Label("Filters", systemImage: "slider.horizontal.3")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 12).frame(minHeight: 46)
                    .foregroundStyle(hasFilters ? Theme.onText : Theme.text)
                    .background(hasFilters ? Theme.text : Theme.tile, in: Capsule())
            }
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: false)
        }
    }

    private func pinSection(_ all: [ExerciseProgress]) -> some View {
        let pinned = layout.pins.compactMap { key in all.first { $0.key == key } }
        return VStack(spacing: 8) {
            HStack {
                Label("Pinned", systemImage: "pin.fill").font(.headline)
                Spacer()
                Button("Pin", systemImage: "plus") { panel = .pins }
                    .font(.subheadline.bold()).frame(minHeight: Theme.tap)
            }
            if !pinned.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 144), spacing: 10)], spacing: 10) {
                    ForEach(pinned, id: \.key) { item in
                        exerciseLink(item) {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(item.name).font(.subheadline.bold()).fixedSize(horizontal: false, vertical: true)
                                    if goals.goals[item.key] != nil { Spacer(minLength: 0); GoalTarget() }
                                }
                                if let set = item.latest?.best ?? item.latestSets.last {
                                    Text(Format.set(model.scale(for: item.key).set(set), units: model.unit(item.key)))
                                        .font(.caption.monospacedDigit()).foregroundStyle(Theme.mid)
                                }
                                Spacer(minLength: 0)
                                if item.spark.count < 2 {
                                    Text("\(item.sessions) \(item.sessions == 1 ? "session" : "sessions")")
                                        .font(.caption)
                                } else {
                                    Sparkline(values: item.spark.map { Double?($0) }).frame(height: 36)
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
                            .padding(13)
                            .background(Theme.tile, in: Theme.squircleSmall)
                        }
                        .contextMenu {
                            Button("Unpin", systemImage: "pin.slash") { model.organizeProgress { $0.togglePin(item.key) } }
                            Button("Muscle groups", systemImage: "folder") { panel = .edit(item) }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func exerciseLink<Content: View>(_ item: ExerciseProgress, @ViewBuilder content: () -> Content) -> some View {
        if screen.wide {
            Button { selection = item.key } label: { content() }
                .buttonStyle(.fluid)
                .background(selection == item.key ? Theme.text.opacity(0.1) : .clear, in: Theme.squircleSmall)
        } else {
            NavigationLink(value: item.key) { content() }.buttonStyle(.fluid)
        }
    }

    private func groupView(_ group: ProgressSection, first: String?) -> some View {
        let open = (expanded ?? first) == group.id
        return VStack(spacing: 0) {
            Button {
                withAnimation(reduceMotion ? nil : Theme.snappy) { expanded = open ? "" : group.id }
            } label: {
                HStack {
                    Text(group.id).font(.body.weight(.semibold))
                    Spacer()
                    Text("\(group.items.count)").font(.subheadline).foregroundStyle(Theme.mid)
                    Image(systemName: open ? "chevron.up" : "chevron.down")
                        .font(.footnote.bold()).foregroundStyle(Theme.mid)
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .contextMenu {
                Button("Add exercises", systemImage: "plus") { panel = .group(group.id) }
                Button("Edit pins", systemImage: "pin") { panel = .pins }
                Divider()
                Button("Reset all groups", systemImage: "arrow.counterclockwise", role: .destructive) { resetGroup = "all groups" }
                Button("Reset \(group.id)", systemImage: "arrow.uturn.backward", role: .destructive) { resetGroup = group.id }
            }
            .accessibilityLabel(group.id)
            .accessibilityValue("\(group.items.count), \(open ? "expanded" : "collapsed")")
            if open {
                Divider().padding(.leading, 16)
                exerciseRows(group.items)
            }
        }
        .background(Theme.tile, in: Theme.squircleSmall)
    }

    private func exerciseRows(_ items: [ExerciseProgress]) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(items, id: \.key) { item in
                if item.key != items.first?.key { Divider().padding(.leading, 16) }
                HStack(spacing: 0) {
                    exerciseLink(item) { row(item) }
                    Button {
                        searching = false
                        panel = .edit(item)
                    } label: {
                        Image(systemName: "ellipsis")
                            .frame(width: Theme.tap, height: Theme.tap)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Organize \(item.name)")
                }
            }
        }
    }

    private func detail(_ selectedKey: String, _ items: [ExerciseProgress]) -> some View {
        let key = model.key(selectedKey)
        return ExerciseDetail(
            key: key,
            name: items.first(where: { $0.key == key })?.name ?? key,
            points: model.chart(for: key).points,
            recent: model.chart(for: key).history,
            reps: model.chart(for: key).reps,
            firstDate: model.chart(for: key).firstDate
        ).id(key)
    }

    private func row(_ item: ExerciseProgress) -> some View {
        let hasGoal = goals.goals[item.key] != nil
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(item.name).font(.body.weight(.semibold))
                if let set = item.latest?.best ?? item.latestSets.last {
                    Text(Format.set(model.scale(for: item.key).set(set), units: model.unit(item.key)))
                        .font(.subheadline.monospacedDigit()).foregroundStyle(Theme.mid)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if hasGoal { GoalTarget() }
            if item.spark.count > 1 {
                Sparkline(values: item.spark.map { Double?($0) })
                    .frame(width: 42, height: 24).accessibilityHidden(true)
            } else {
                Image(systemName: "chart.line.uptrend.xyaxis").foregroundStyle(Theme.mid).accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: Theme.tap)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct ProgressOrganizer: View {
    let route: ProgressPanel
    let all: [ExerciseProgress]
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var draft: Set<String> = []

    private var layout: ProgressOrganization { model.prefs.organization }

    var body: some View {
        NavigationStack {
            Group {
                switch route {
                case .pins: pins
                case .group(let name): addExercises(to: name)
                case .edit(let item): edit(item)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
            }
        }
    }

    private var pins: some View {
        List(all.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }, id: \.key) { item in
            let pinned = layout.pins.contains(item.key)
            Button {
                model.organizeProgress { $0.togglePin(item.key) }
            } label: {
                HStack {
                    Text(item.name)
                    Spacer()
                    Image(systemName: pinned ? "pin.fill" : "plus")
                }.frame(minHeight: Theme.tap).contentShape(Rectangle())
            }
            .accessibilityLabel("\(pinned ? "Unpin" : "Pin") \(item.name)")
            .accessibilityAddTraits(pinned ? .isSelected : [])
        }
        .navigationTitle("Pin exercises")
        .searchable(text: $query, prompt: "Search exercises")
        .sensoryFeedback(.selection, trigger: layout.pins)
    }

    private func addExercises(to group: String) -> some View {
        List(all.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }, id: \.key) { item in
            let included = layout.groups(for: item).contains(group)
            Button {
                if draft.contains(item.key) { draft.remove(item.key) } else { draft.insert(item.key) }
            } label: {
                HStack {
                    Text(item.name)
                    Spacer()
                    Image(systemName: included || draft.contains(item.key) ? "checkmark" : "plus")
                }
                .frame(minHeight: Theme.tap).contentShape(Rectangle())
            }
            .disabled(included)
        }
        .searchable(text: $query, prompt: "Search exercises")
        .navigationTitle("Add to \(group)")
        .safeAreaInset(edge: .bottom) {
            Button("Add exercises", systemImage: "plus") {
                model.organizeProgress { layout in
                    for item in all where draft.contains(item.key) {
                        let groups = layout.groups(for: item).union([group])
                        layout.assign(groups, to: item)
                    }
                }
                dismiss()
            }.buttonStyle(.primary).disabled(draft.isEmpty).padding()
        }
    }

    private func edit(_ item: ExerciseProgress) -> some View {
        let pinned = layout.pins.contains(item.key)
        return List {
            Button(pinned ? "Unpin exercise" : "Pin above groups", systemImage: pinned ? "pin.slash" : "pin") {
                model.organizeProgress { $0.togglePin(item.key) }
            }
            Section("Muscle groups") {
                ForEach(ProgressOrganization.groups, id: \.self) { group in
                    Button {
                        if draft.contains(group) { draft.remove(group) } else { draft.insert(group) }
                    } label: {
                        HStack {
                            Text(group)
                            Spacer()
                            if draft.contains(group) { Image(systemName: "checkmark") }
                        }.frame(minHeight: Theme.tap).contentShape(Rectangle())
                    }
                    .accessibilityAddTraits(draft.contains(group) ? .isSelected : [])
                }
            }
            Button("Reset exercise", systemImage: "arrow.counterclockwise") {
                draft = [ProgressOrganization.original(item)]
            }
        }
        .onAppear { draft = layout.groups(for: item) }
        .navigationTitle(item.name)
        .safeAreaInset(edge: .bottom) {
            Button("Done", systemImage: "checkmark") {
                model.organizeProgress { $0.assign(draft, to: item) }
                dismiss()
            }.buttonStyle(.primary).disabled(draft.isEmpty).padding()
        }
    }
}

private struct ProgressFilters: View {
    let all: [ExerciseProgress]
    let query: String
    let layout: ProgressOrganization
    @State var part: ProgressFilter?
    @State var gear: ProgressFilter?
    let apply: (ProgressFilter?, ProgressFilter?) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let groups = Set(all.flatMap { layout.groups(for: $0) })
        let equipmentSet = Set(all.compactMap { equipment($0.name) })
        var types: [ProgressFilter] {
            var options = ProgressOrganization.groups.filter(groups.contains).map { ProgressFilter.group($0) }
            if !groups.isDisjoint(with: ["Chest", "Back", "Shoulders", "Arms"]) { options.insert(.upper, at: 0) }
            if groups.contains("Legs") { options.insert(.lower, at: 0) }
            for part in [BodyPart.biceps, .triceps, .forearms] {
                let filter = ProgressFilter.part(part)
                if all.contains(where: { filter.matches($0, layout) }) { options.append(filter) }
            }
            return options
        }
        let tools = Equipment.allCases.filter { equipmentSet.contains($0) }.map { ProgressFilter.gear($0) }
        let words = normName(query).split(separator: " ").map(String.init)
        let count = all.filter { item in
            let name = normName(item.name)
            return words.allSatisfy { name.contains($0) } && (part?.matches(item, layout) ?? true)
                && (gear?.matches(item, layout) ?? true)
        }.count
        VStack(spacing: 12) {
            HStack {
                Text("Filters").font(.title2.bold())
                Spacer()
                Button("Close", systemImage: "xmark") { dismiss() }
                    .labelStyle(.iconOnly).frame(width: Theme.tap, height: Theme.tap)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    choices("Muscle group", types, $part)
                    choices("Equipment", tools, $gear)
                }
            }
            Button("Show \(count) \(count == 1 ? "exercise" : "exercises")") {
                apply(part, gear)
                dismiss()
            }
            .buttonStyle(PrimaryButtonStyle(height: 52))
            Button("Clear filters") { part = nil; gear = nil }.frame(minHeight: Theme.tap)
        }
        .padding(.horizontal, Theme.margin)
        .padding(.top, 16)
        .background(Theme.background)
    }

    @ViewBuilder
    private func choices(_ title: String, _ options: [ProgressFilter], _ selection: Binding<ProgressFilter?>) -> some View {
        if !options.isEmpty {
            Text(title).font(.headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 99))], spacing: 8) {
                ForEach(options, id: \.self) { option in
                    let active = selection.wrappedValue == option
                    Button {
                        selection.wrappedValue = active ? nil : option
                    } label: {
                        Text(option.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(active ? Theme.onText : Theme.text)
                            .frame(maxWidth: .infinity, minHeight: Theme.tap)
                            .background(active ? Theme.text : Theme.tile, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(active ? .isSelected : [])
                }
            }
        }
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

    private var now: Date { model.now }
    private var units: String { model.unit(key) }
    private var goal: Goal? { goals.goals[key] }
    /// What the chart plots: the weight of the best set each session (reps, when there is no weight).
    private var displayedSeries: [ProgressPoint] {
        let scale = model.scale(for: key)
        guard model.unit(key) != model.prefs.logUnit else { return series }
        return series.map {
            ProgressPoint(date: $0.date, oneRm: scale.shown($0.oneRm), best: scale.set($0.best),
                          setsText: $0.setsText, dayLabel: $0.dayLabel, sets: $0.sets.map(scale.set))
        }
    }

    private var displayedGoal: Goal? {
        guard var value = goal else { return nil }
        value.weight = model.scale(for: key).shown(value.weight)
        return value
    }

    private var series: [ProgressPoint] { goal.map { goalPoints(points, $0) } ?? points }

    private func setLoad(_ point: ProgressPoint) -> Double {
        if case let .number(n)? = point.best.weight, n > 0 { return n }
        return Double(point.best.reps)
    }

    private func goalLoad(_ goal: Goal) -> Double {
        goal.weight > 0 ? goal.weight : Double(goal.reps)
    }
    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.section) {
                    if !points.isEmpty {
                        TrendExplorer(name: name, units: units, series: displayedSeries, goal: displayedGoal,
                                      first: firstDate ?? points.first?.date, now: now,
                                      height: chartHeight(geo.size.height), period: $period)
                        if screen.wide {
                            HStack(alignment: .top, spacing: Theme.section) {
                                goalSection(fill: true)
                                recentTile
                            }
                        } else {
                            goalSection(fill: false)
                            recentTile
                        }
                    } else {
                        if !reps.isEmpty { repsChart }
                        recentTile
                    }
                    if showsCombine {
                        // Quiet, at the bottom: most people never need it.
                        Button { showGroup = true } label: {
                            Label("Combine into another exercise", systemImage: "arrow.triangle.merge")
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
        let goalSet = SetInput(weight: .number(model.scale(for: key).shown(goal.weight)), reps: goal.reps)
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
            return "Behind, \(jsNumber(max(1, model.scale(for: key).shown(perWeek).rounded(.up)))) \(units) a week needed."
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
            Text("Behind · \(jsNumber(max(1, model.scale(for: key).shown(perWeek).rounded(.up)))) \(units) a week needed")
        case .noTrend:
            Text("Not enough data yet")
        }
    }

    // MARK: Recent

    @ViewBuilder
    private var recentTile: some View {
        LazyVStack(alignment: .leading, spacing: Theme.group) {
            ForEach(recent, id: \.entryIndex) { session in
                VStack(alignment: .leading, spacing: 8) {
                    if session.sets.isEmpty { Text(session.dayLabel).font(.headline) }
                    WarmupLines(name: key, sets: session.warmups)
                    if !session.sets.isEmpty {
                        SetTable(title: session.dayLabel,
                                 detail: SetTable.detail(day: session.day, tags: session.tags),
                                 sets: session.sets.map(model.scale(for: key).set), units: units)
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.tile, in: Theme.squircle)
            }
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


/// Drag state stays local to the graph. Scrubbing never reloads exercise history or goal cards.
private struct TrendExplorer: View {
    let name: String
    let units: String
    let series: [ProgressPoint]
    let goal: Goal?
    let first: Date?
    let now: Date
    let height: CGFloat
    @Binding var period: ProgressPeriod
    @State private var position: Double?
    @GestureState private var inspection: Double?
    @State private var scale: PeriodScale?

    private var target: Date? { goal.flatMap { $0.date > now ? $0.date : nil } }

    var body: some View {
        let timeline = scale ?? PeriodScale(now: now, first: first)
        let stops = timeline.stops
        let raw = position ?? stops.first(where: { $0.period == period })?.position ?? 1
        let start = timeline.start(at: raw)
        let end = target ?? now
        let duration = max(86400, end.timeIntervalSince(start))
        let visible = series.drop { $0.date < start }
        let selected = inspection.map { start.addingTimeInterval($0 * duration) }
        let shown = selected.flatMap { date in
            visible.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
        } ?? visible.last
        let dateText = formatted(start)
        let endText = target.map(formatted) ?? "Today"
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(shown.map { Format.set($0.best, units: units) } ?? "No sets in this period")
                    .font(Theme.number(40)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.46)
                Text(subtitle(visible, shown: shown, start: dateText))
                    .font(.headline).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .transaction { $0.animation = nil }
            VStack(spacing: 8) {
                TrendPlot(series: series, end: end, logDuration: log(duration),
                          goal: target == nil ? nil : goal, inspecting: inspection != nil,
                          selected: shown?.date)
                    .frame(height: height - 28)
                    .overlay {
                        GeometryReader { geo in
                            Color.clear.contentShape(Rectangle())
                                .gesture(DragGesture(minimumDistance: 0)
                                    .updating($inspection) { value, fraction, _ in
                                        fraction = max(0, min(1, (value.location.x - 10) / max(1, geo.size.width - 20)))
                                    })
                        }
                    }
                    .reservesHorizontalDrag()
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(name), \(visible.count) sessions, \(dateText) to \(endText)")
                    .accessibilityChartDescriptor(OneRMChartDescriptor(name: name, units: units, points: Array(visible)))
                HStack {
                    Text(dateText)
                    Spacer()
                    Text(endText)
                }
                .font(.footnote.weight(.semibold))
            }
            PeriodSlider(stops: stops, selected: period, dragPosition: $position) { period = $0 }
        }
        .sensoryFeedback(.selection, trigger: inspection == nil ? nil : shown?.date) { _, new in new != nil }
        .onAppear { scale = timeline }
        .onChange(of: first) { _, date in scale = PeriodScale(now: now, first: date) }
        .onChange(of: DayDate(now)) { _, _ in scale = PeriodScale(now: now, first: first) }
    }

    private func formatted(_ date: Date) -> String {
        if Calendar.current.isDate(date, equalTo: now, toGranularity: .year) {
            return date.formatted(.dateTime.month(.abbreviated).day())
        }
        return date.formatted(.dateTime.month(.abbreviated).year())
    }

    private func subtitle(_ points: ArraySlice<ProgressPoint>, shown: ProgressPoint?, start: String) -> String {
        guard let shown, let first = points.first else { return "Choose a longer period" }
        if inspection != nil { return shown.dayLabel }
        if points.count == 1 { return "\(shown.dayLabel) · Log another session to see a trend" }
        if position != nil { return "\(points.count) sessions since \(start)" }
        let change = shown.load - first.load
        let tail = period == .all ? "since \(first.dayLabel)" : period.phrase
        return changeText(change, tail, units: units) ?? ""
    }
}

private extension ProgressPoint {
    var load: Double {
        if let weight = best.weight?.value, weight > 0 { return weight }
        return Double(best.reps)
    }
}

/// One continuous path in date coordinates. Moving the viewing window never reindexes points.
/// Off-screen extremes gradually lose influence on the vertical scale as they leave the plot.
private struct TrendPlot: View, Animatable {
    let series: [ProgressPoint]
    let end: Date
    var logDuration: Double
    let goal: Goal?
    let inspecting: Bool
    let selected: Date?

    var animatableData: Double {
        get { logDuration }
        set { logDuration = newValue }
    }

    var body: some View {
        Canvas { context, size in
            guard let latest = series.last else { return }
            let seconds = exp(logDuration)
            let width = max(1, size.width - 20)
            let height = max(1, size.height - 28)
            let target = goal.map { $0.weight > 0 ? $0.weight : Double($0.reps) }
            var low = min(latest.load, target ?? latest.load)
            var high = max(latest.load, target ?? latest.load)
            var samples: [(x: Double, value: Double, date: Date)] = []
            for point in series.reversed() {
                let fraction = 1 - end.timeIntervalSince(point.date) / seconds
                let x = 10 + width * fraction
                samples.append((x, point.load, point.date))
                if fraction < -0.25 { break }
                let t = max(0, min(1, 1 + 4 * fraction))
                let value = latest.load + (point.load - latest.load) * t * t * (3 - 2 * t)
                low = min(low, value)
                high = max(high, value)
            }
            let pad = max((high - low) * 0.12, high * 0.02, 1)
            func y(_ value: Double) -> Double {
                14 + height * (high + pad - value) / (high - low + pad * 2)
            }
            func dot(_ point: CGPoint, _ radius: Double, _ color: Color) {
                let box = CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)
                context.fill(Path(ellipseIn: box), with: .color(color))
            }

            var path = Path()
            var previous: CGPoint?
            var highlight: CGPoint?
            for sample in samples.reversed() {
                let point = CGPoint(x: sample.x, y: y(sample.value))
                if let previous {
                    let dx = (point.x - previous.x) * 0.25
                    path.addCurve(to: point,
                                  control1: CGPoint(x: previous.x + dx, y: previous.y),
                                  control2: CGPoint(x: point.x - dx, y: point.y))
                } else {
                    path.move(to: point)
                }
                previous = point
                if sample.x >= -4 { dot(point, 3.2, Theme.text) }
                if sample.date == selected { highlight = point }
            }
            context.stroke(path, with: .color(Theme.text), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            if let target, let previous {
                let endPoint = CGPoint(x: width + 10, y: y(target))
                var rule = Path()
                rule.move(to: previous)
                rule.addLine(to: endPoint)
                context.stroke(rule, with: .color(Theme.mid), style: StrokeStyle(lineWidth: 1.5, dash: [5, 5]))
                dot(endPoint, 7, Theme.text)
                dot(endPoint, 5, Theme.background)
                dot(endPoint, 2.5, Theme.accent)
            }
            if let highlight {
                if inspecting {
                    var cursor = Path()
                    cursor.move(to: CGPoint(x: highlight.x, y: 0))
                    cursor.addLine(to: CGPoint(x: highlight.x, y: size.height))
                    context.stroke(cursor, with: .color(Theme.mid), lineWidth: 1)
                }
                dot(highlight, 8, Theme.background)
                dot(highlight, 5, Theme.accent)
            }
        }
        .clipped()
    }
}

struct WarmupLines: View {
    @EnvironmentObject private var model: AppModel
    let name: String
    let sets: [SetInput]
    var body: some View {
        ForEach(sets.indices, id: \.self) { index in
            Text("Warm-up · \(Format.set(model.scale(for: name).set(sets[index]), units: model.unit(name)))")
                .font(.subheadline.monospacedDigit())
        }
    }
}
