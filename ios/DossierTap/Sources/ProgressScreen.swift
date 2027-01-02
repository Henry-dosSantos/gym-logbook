import Accessibility
import DossierCore
import SwiftUI
import UniformTypeIdentifiers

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

    /// Muscle filters and equipment filters are separate kinds: picks of one kind widen the list (Chest or Back),
    /// picks of both kinds narrow it (Chest or Back, done with a barbell).
    var isGear: Bool {
        if case .gear = self { return true }
        return false
    }

    func matches(_ item: ExerciseProgress, _ layout: ProgressOrganization) -> Bool {
        let groups = layout.muscles(for: item)
        switch self {
        case .upper: return !groups.isDisjoint(with: ["Chest", "Back", "Shoulders", "Arms"])
        case .lower: return groups.contains("Legs")
        case let .group(g): return layout.groups(for: item).contains(g)
        case let .part(p): return groups.contains("Arms") && bodyPart(item.name) == p
        case let .gear(e): return equipment(item.name) == e
        }
    }
}

extension Set where Element == ProgressFilter {
    /// Every kind picked must match: any one of the picked muscles, and any one of the picked equipment.
    func matches(_ item: ExerciseProgress, _ layout: ProgressOrganization) -> Bool {
        let muscles = filter { !$0.isGear }
        let gear = filter(\.isGear)
        return (muscles.isEmpty || muscles.contains { $0.matches(item, layout) })
            && (gear.isEmpty || gear.contains { $0.matches(item, layout) })
    }
}

/// Collapse the smaller arm groups for browsing. Filters still distinguish each muscle.
private struct ProgressSection: Identifiable {
    let id: String
    /// What is done now, or everything where nothing in the group is.
    let items: [ExerciseProgress]
    /// Not done in the last months: folded away under the others.
    var older: [ExerciseProgress] = []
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

/// Drops on a pinned tile: as a dragged pin enters another, it takes that one's place (the rest shift over), so
/// the grid reorders under the finger instead of on release.
private struct PinReorder: DropDelegate {
    let target: String
    @Binding var dragging: String?
    let move: (String, String) -> Void

    func validateDrop(info: DropInfo) -> Bool { dragging != nil }

    func dropEntered(info: DropInfo) {
        guard let dragging, dragging != target else { return }
        Haptics.row()
        move(dragging, target)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        dragging = nil
        return true
    }
}

/// See `slidesOver`. Under its group, an exercise taken to another folds away.
private struct SearchedRow: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on { content.slidesOver(fill: Theme.tile) } else { content.transition(Theme.unfold) }
    }
}

/// The exercise the Combine card is open for.
private struct CombineTarget: Identifiable {
    let name: String
    var id: String { name }
}

private struct GoalTarget: View {
    var body: some View {
        Image(systemName: "target")
            .overlay { Circle().fill(Theme.accent).frame(width: 6, height: 6) }
            .accessibilityLabel("Has a goal")
    }
}

/// What is open over the Progress list. A class of its own: in the page's state, every tap that opened a chart or a card
/// had the whole list worked out and drawn again first, and what it opened waited for that.
@MainActor @Observable private final class ProgressUp {
    var selection: String?
    var panel: ProgressPanel?
    var combine: CombineTarget?
    var naming: GroupNaming?
    var calculator = false
    /// The class list opened from a class chip in Filters (every Solid Core class, say).
    var classGroup: ClassGroup?
    /// The pushed chart and the selected row represent the same navigation state.
    var path: [String] {
        get { selection.map { [$0] } ?? [] }
        set { selection = newValue.last }
    }
}

/// The list and the chart pushed over it. The list is handed over made, so a push leaves it alone.
private struct ChartStack<List: View>: View {
    @Bindable var up: ProgressUp
    let list: List
    var body: some View {
        NavigationStack(path: $up.path) { list }
    }
}

private struct ProgressCards: ViewModifier {
    @Bindable var up: ProgressUp
    let all: [ExerciseProgress]
    let model: AppModel
    let motion: Animation?
    let named: (GroupNaming, String) -> Void

    func body(content: Content) -> some View {
        content
            .cardCover(item: $up.classGroup, tall: true) { group in
                ClassListCard(group: group)
            }
            .cardCover(isPresented: $up.calculator, swipeAnywhere: false) {
                OneRMCalculator().environmentObject(model)
            }
            .cardCover(item: $up.combine, tall: true) { target in
                GroupSheet(name: target.name)
                    .environmentObject(model)
            }
            .cardCover(item: $up.naming) { naming in
                GroupNameCard(naming: naming) { named(naming, $0) }
            }
            .cardCover(item: $up.panel, tall: true, swipeAnywhere: false) { route in
                ProgressOrganizer(route: route, all: all) { up.naming = GroupNaming(kind: .new($0, from: nil)) }
                    .environmentObject(model)
            }
    }
}

struct ProgressScreen: View {
    @PageModel private var model: AppModel
    private var goals: GoalStore { model.goals }
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.verticalSizeClass) private var vSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The chart that is open and the cards over the page, read only by `ChartStack` and `ProgressCards`.
    @State private var up = ProgressUp()
    private var selection: String? {
        get { up.selection }
        nonmutating set { up.selection = newValue }
    }
    @State private var query = ""
    @State private var filters: Set<ProgressFilter> = []
    /// Filters, open or not. Read only by the button and the chips: read here, a tap on it had the whole page worked out
    /// again, every exercise's group and little chart, before anything could move.
    @State private var filterMenu = MenuState<Bool>()
    private var layout: ProgressOrganization { model.prefs.organization }
    @State private var expanded: String?
    /// The muscle groups whose older exercises are out.
    @State private var olderOpen: Set<String> = []
    /// The row whose actions (Combine, Pin, Groups) are open under it.
    @State private var menuKey: String?
    /// The muscle group whose actions are open under its header (opened by holding the header).
    @State private var groupMenu: String?
    /// The exercise held or dragged. The page itself never reads it: see `ProgressDrag`.
    @State private var drag = ProgressDrag()
    /// The pinned tile being dragged to a new place among the pins.
    @State private var draggingPin: String?
    @FocusState private var searching: Bool

    private var screen: ScreenSize { ScreenSize(horizontal: hSize, vertical: vSize) }
    /// List and chart side by side (iPad, a foldable open). Never on a turned iPhone, even a large one: there the
    /// chart gets the whole page (`ExerciseDetail`'s side layout).
    @State private var roomForSidebar = false
    /// Where a book fold's crease runs down the page.
    @State private var crease: CGFloat?
    /// Beside the chart: the list's end is on screen.
    @State private var listEnds = false
    /// The exercise whose chart shows beside the list until one is picked (the list marks it).
    @State private var firstKey: String?
    private var splits: Bool { screen.wide && !screen.short && roomForSidebar && !model.progressExercises.isEmpty }
    private var listMargin: CGFloat { splits ? 20 : screen.margin }

    private var hasFilters: Bool { !filters.isEmpty }
    private var motion: Animation? { reduceMotion ? nil : Theme.snappy }

    var body: some View {
        let all = model.progressExercises
        let items = filtered(all)
        Group {
            if splits {
                NavigationSplitView {
                    library(all, items: items)
                        // Half open as a book, the list ends and the chart starts at the crease.
                        .navigationSplitViewColumnWidth(min: crease ?? 326, ideal: crease ?? 354, max: crease ?? 430)
                } detail: {
                    let key = selection ?? firstShown(all, items)
                    // One chart takes over from the last in place of a cut.
                    ZStack {
                        if let key { detail(key, all).transition(Theme.change) }
                    }
                    .animation(motion, value: key)
                }
                .navigationSplitViewStyle(.balanced)
                // Ends where the other wide pages do. Touching the bottom safe area, it ran on under it and the list
                // was cut by a line through a row.
                .padding(.bottom, 10)
                .background(Theme.background)
            } else {
                ChartStack(up: up, list: library(all, items: items)
                    .navigationDestination(for: String.self) { detail($0, all) })
            }
        }
        .onGeometryChange(for: Bool.self) { geo in
            geo.size.width >= 740 && !typeSize.isAccessibilitySize
        } action: { roomForSidebar = $0 }
        .onGeometryChange(for: CGFloat?.self) { Fold.of($0).crease?.midX } action: { crease = $0 }
        .onChange(of: splits ? firstShown(all, items) : nil, initial: true) { _, key in firstKey = key }
        // On the page as a whole, not on the list inside the navigation stack: there, the first pin taken in the Pin
        // exercises card changed the list under it, and the card was taken down in one frame and rose again.
        .modifier(ProgressCards(up: up, all: all, model: model, motion: motion,
                                named: { named($0, $1) }))
    }

    /// The chart to open with: the first exercise the list shows (a pin, or the top of the group that starts open).
    private func firstShown(_ all: [ExerciseProgress], _ items: [ExerciseProgress]) -> String? {
        guard !hasFilters, query.trimmingCharacters(in: .whitespaces).isEmpty else { return items.first?.key }
        return layout.pins.first { key in all.contains { $0.key == key } }
            ?? sections(all).first?.items.first?.key ?? items.first?.key
    }

    /// Its chart is the one beside the list.
    private func isShown(_ item: ExerciseProgress) -> Bool { splits && (selection ?? firstKey) == item.key }

    /// The exercises left by the search and the chips. A search matches every word typed, anywhere in the name
    /// ("pull wide" finds "Wide weighted pull ups"); names that start with the search come first.
    private func filtered(_ items: [ExerciseProgress]) -> [ExerciseProgress] {
        guard hasFilters || !query.isEmpty else { return items }
        let words = searched
        let kept = items.filter { nameHolds($0.name, query) && filters.matches($0, layout) }
        guard let first = words.first else { return kept }
        return kept.stableSorted { a, b in
            normName(a.name).hasPrefix(first) && !normName(b.name).hasPrefix(first)
        }
    }

    private var searched: [String] { normName(query).split(separator: " ").map(String.init) }

    private func sections(_ items: [ExerciseProgress]) -> [ProgressSection] {
        var groups: [String: [ExerciseProgress]] = [:]
        for item in items {
            for group in layout.groups(for: item) { groups[group, default: []].append(item) }
        }
        return layout.allGroups.compactMap { name in
            guard let lifts = groups[name] else { return nil }
            let sorted = lifts.stableSorted { ($0.lastDate ?? .distantPast) > ($1.lastDate ?? .distantPast) }
            let split = currentAndOlder(sorted, in: items)
            // One row takes no more room than the row that would hide it.
            guard !split.current.isEmpty, split.older.count > 1 else { return ProgressSection(id: name, items: sorted) }
            return ProgressSection(id: name, items: split.current, older: split.older)
        }
    }

    /// Nothing logged yet: the outline of a chart to come and one way forward, Start a workout.
    private var emptyProgress: some View {
        let classes = !model.classGroups.isEmpty
        return VStack(alignment: .leading, spacing: Theme.section) {
            VStack(alignment: .leading, spacing: Theme.group) {
                SampleChartOutline()
                    .stroke(Theme.mid, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round, dash: [1, 7]))
                    .frame(height: 140)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(classes ? "No exercises yet" : "No workouts yet")
                        .font(.title3.weight(.semibold)).fontDesign(.rounded)
                    Text(classes ? "Charts are for exercises. Your classes are in the list above."
                                 : "Log a workout, and each exercise gets its own chart here.")
                        .font(.subheadline).foregroundStyle(Theme.mid)
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.tile, in: Theme.squircle)
            Button {
                model.route.startWorkout()
            } label: {
                Text(model.sessionActive ? "Go to your workout" : "Start a workout")
            }
            .buttonStyle(.primary).felt()
        }
        .padding(.vertical, Theme.group)
    }

    private func library(_ all: [ExerciseProgress], items: [ExerciseProgress]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Theme.group) {
                    if all.isEmpty {
                        // Classes only, no lifts yet: the class lists are still a tap away.
                        ClassChips(groups: model.classGroups) { up.classGroup = $0 }
                        emptyProgress
                    } else if hasFilters || !query.trimmingCharacters(in: .whitespaces).isEmpty {
                        VStack(spacing: 0) {
                            if screen.short && items.count > 1 {
                                // A turned iPhone: the matches in two cards side by side.
                                let half = (items.count + 1) / 2
                                HStack(alignment: .top, spacing: Theme.group) {
                                    matches(Array(items.prefix(half)))
                                    matches(Array(items.dropFirst(half)))
                                }
                            } else {
                                matches(items)
                            }
                        }
                        .takesListsPlace()
                    } else {
                        let groups = sections(all)
                        Group {
                            goalsSection(all)
                            pinSection(all)
                            VStack(alignment: .leading, spacing: Theme.near) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text("By muscle group").font(.headline)
                                    Spacer()
                                    Text("\(all.count) \(all.count == 1 ? "exercise" : "exercises")")
                                        .font(.subheadline).foregroundStyle(Theme.mid)
                                }
                                .padding(.horizontal, Theme.inset)
                                if screen.short {
                                    // A turned iPhone: the muscle groups in two columns, alternating, so both columns
                                    // start with the groups trained most.
                                    HStack(alignment: .top, spacing: Theme.group) {
                                        ForEach(0..<2, id: \.self) { column in
                                            VStack(spacing: Theme.near) {
                                                ForEach(Array(groups.enumerated()).filter { $0.offset % 2 == column }, id: \.element.id) { _, group in
                                                    groupView(group, first: groups.first?.id)
                                                }
                                            }
                                            .frame(maxWidth: .infinity)
                                        }
                                    }
                                } else {
                                    // One stack: a group that comes or goes unfolds in it, where the page's own rows are held
                                    // still for the search.
                                    VStack(spacing: Theme.near) {
                                        ForEach(groups) { group in
                                            groupView(group, first: groups.first?.id)
                                        }
                                    }
                                }
                            }
                            .padding(.top, Theme.group)
                        }
                        .givesWayToResults()
                    }
                    if splits { ScrollEnd(shown: $listEnds) }
                }
                // The end mark has the same 12 over it.
                .padding(.bottom, splits ? 0 : 12)
                .under { if !all.isEmpty { filterArea } }
            }
            .returnToTop(on: .progress)
            .scrollingEndsSearch($searching)
            .scrollIndicators(.hidden)
            .softBottom(splits, ended: listEnds)
            .overlay(alignment: .top) { PinDropBox(drag: drag, pins: layout.pins) }
            .pageBar(margin: listMargin, half: splits) { compact in
                PageBar(title: "Progress", compact: compact,
                        openSearch: all.isEmpty ? nil : openSearch,
                        searching: !query.trimmingCharacters(in: .whitespaces).isEmpty || hasFilters) {
                    // Beside the chart (iPad, a foldable open) the chart's own lb/kg switch sets the same thing, and the
                    // list's column is too narrow for the title and a second switch: the title was cut to "Pro…".
                    if !all.isEmpty, !splits {
                        ProgressUnitSwitch(unit: model.progressListUnit) { model.setProgressUnit($0) }
                    }
                    // One capsule for the two: beside lb/kg, a third button of its own crowded the bar.
                    HStack(spacing: 0) {
                        Button { up.calculator = true } label: {
                            CalculatorGlyph()
                                .frame(minWidth: Theme.tap, minHeight: Theme.tap)
                                .modifier(ChipStyle(active: false))
                        }
                        .buttonStyle(.press)
                        .accessibilityLabel("1RM calculator")
                        if !all.isEmpty {
                            ProgressPinButton(drag: drag, pins: layout.pins) {
                                searching = false
                                up.panel = .pins
                            }
                        }
                    }
                    .background(Theme.tile, in: Capsule())
                } search: {
                    if !all.isEmpty { searchBar }
                }
            }
        }
        .dragPage(drag)
        .overlay(alignment: .bottom) { GroupTray(drag: drag) }
        .overlay(alignment: .bottom) { GroupUndoBar(drag: drag, undo: { undoGroups($0) }) }
        .coordinateSpace(name: "progress")
        .overlay(alignment: .topLeading) { DragChip(drag: drag) }
        .padding(.horizontal, listMargin)
        .padding(.top, 10)
        .background(Theme.background)
        .animation(motion, value: filters)
        .animation(motion, value: query)
        .animation(motion, value: splits ? selection ?? firstKey : nil)
        .sensoryFeedback(.selection, trigger: filters)
        .staysPutBehindCards()
        .onDisappear { _ = drag.end() }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .navigationBar)
    }

    private var filterArea: some View {
        FilterArea(all: model.progressExercises, layout: layout, menu: filterMenu, filters: $filters) { up.classGroup = $0 }
    }

    /// The bar's magnifying glass: back to the top, cursor in the search.
    private var openSearch: PageSearch {
        let focus = $searching
        return PageSearch(tab: .progress) { focus.wrappedValue = true }
    }

    private var searchBar: some View {
        SearchRow(query: $query, searching: $searching, menu: filterMenu, count: filters.count, splits: splits)
    }

    private func beginHold(_ item: ExerciseProgress, in group: String?, at point: CGPoint) {
        searching = false
        Haptics.row()
        withAnimation(motion) {
            drag.hold(item, in: group, at: point)
            menuKey = item.key
        }
    }

    private func moveHold(to point: CGPoint) {
        if drag.leaves(at: point), let item = drag.item {
            // It moved: this is a drag, so the actions fold away and the places to let go come up.
            let groups = layout, source = drag.source
            withAnimation(motion) {
                drag.lift(to: groups.allGroups.filter { groups.canMove(item, from: source, to: $0) })
                drag.change = nil
                menuKey = nil
            }
        }
        drag.move(to: point)
    }

    private func endHold(cancelled: Bool) {
        var named: GroupNaming?
        withAnimation(motion) {
            guard let drop = drag.end(), !cancelled, let target = drop.target else { return }
            switch target {
            case .pinButton, .pinBox:
                model.organizeProgress { $0.togglePin(drop.item.key) }
                Haptics.success()
            case .group(let name):
                move(drop.item, from: drop.source, to: name)
            case .newGroup:
                named = GroupNaming(kind: .new(drop.item, from: drop.source))
            }
        }
        // The card comes up with its own movement, not the page's.
        if let named { up.naming = named }
    }

    /// Called in an animated change.
    private func move(_ item: ExerciseProgress, from source: String?, to group: String) {
        changeGroups(icon: "folder") { layout in
            layout.move(item, from: source, to: group).map { "\(item.name) moved to \($0)" }
        }
    }

    /// Changes the groups, with Undo. `change` says what it did, or nil for nothing.
    private func changeGroups(icon: String, _ change: (inout ProgressOrganization) -> String?) {
        let before = layout
        var next = before
        guard let text = change(&next), next != before else { return }
        // The group that is open stays open when another becomes the first of the list.
        if expanded == nil { expanded = sections(model.progressExercises).first?.id }
        model.organizeProgress { $0 = next }
        // The filter of a group that is gone has no chip left to turn it off.
        filters = filters.filter { if case .group(let name) = $0 { next.allGroups.contains(name) } else { true } }
        drag.change = GroupChange(text: text, icon: icon, before: before)
        Haptics.success()
    }

    private func undoGroups(_ change: GroupChange) {
        withAnimation(motion) {
            model.organizeProgress { $0.restoreGroups(of: change.before) }
            drag.change = nil
        }
        Haptics.row()
    }

    /// A name was given in the card, which has closed.
    private func named(_ naming: GroupNaming, _ name: String) {
        withAnimation(motion) {
            switch naming.kind {
            case .new(let item, let source):
                move(item, from: source, to: name)
            case .rename(let old):
                let wasOpen = expanded == old, olderOut = olderOpen.contains(old)
                changeGroups(icon: "pencil") { layout in
                    guard let new = layout.renameGroup(old, to: name) else { return nil }
                    if wasOpen { expanded = new }
                    if olderOut { olderOpen.insert(new) }
                    return "\(old) is now \(new)"
                }
            }
        }
    }

    /// Every goal with how it is going, the next one due first and those reached last. A tap opens the exercise.
    @ViewBuilder
    private func goalsSection(_ all: [ExerciseProgress]) -> some View {
        let rows = all.compactMap { item -> (item: ExerciseProgress, goal: Goal, standing: GoalStanding)? in
            guard let goal = goals.goals[item.key] else { return nil }
            let sessions = model.chart(for: item.key).sessions(for: goal)
            guard !sessions.isEmpty else { return nil }
            return (item, goal, GoalStanding(goal, points: sessions, now: model.now))
        }.sorted { a, b in
            let done = (a.standing.status == .reached, b.standing.status == .reached)
            return done.0 != done.1 ? done.1 : a.goal.date != b.goal.date ? a.goal.date < b.goal.date : a.item.name < b.item.name
        }
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: Theme.near) {
                Text("Goals").font(.headline).padding(.horizontal, Theme.inset)
                VStack(spacing: 0) {
                    ForEach(rows, id: \.item.key) { row in
                        VStack(spacing: 0) {
                            if row.item.key != rows.first?.item.key { Divider().padding(.horizontal, Theme.inset) }
                            exerciseLink(row.item, light: .over(AnyShape(Rectangle()))) {
                                GoalRow(name: row.item.name, goal: row.goal, standing: row.standing,
                                        scale: model.progressScale(for: row.item.key), units: model.progressUnit(row.item.key),
                                        assisted: isAssisted(row.item.key) && row.goal.repsOf != .time,
                                        showsLikely: model.prefs.goalLikely)
                            }
                            .accessibilityIdentifier("progress.goal")
                        }
                        .background(isShown(row.item) ? Theme.text.opacity(0.08) : .clear)
                        .transition(Theme.unfold)
                    }
                }
                .background(Theme.tile)
                .clipShape(Theme.squircle)
            }
            .padding(.top, Theme.group)
            .transition(Theme.unfold)
        }
    }

    private func pinSection(_ all: [ExerciseProgress]) -> some View {
        let pinned = layout.pins.compactMap { key in all.first { $0.key == key } }
        return VStack(spacing: Theme.near) {
            HStack {
                Label("Pinned", systemImage: "pin.fill").font(.headline)
                Spacer()
            }
            .padding(.horizontal, Theme.inset)
            if pinned.isEmpty {
                Text("Hold an exercise and drag it up to pin it, or onto a group to move it there.")
                    .fixedSize(horizontal: false, vertical: true)
                    .font(.subheadline)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Theme.inset)
                    .transition(Theme.unfold)
            } else {
                // One pin a row at accessibility text sizes: in half the width a short name broke inside the word.
                LazyVGrid(columns: [typeSize.isAccessibilitySize ? GridItem(.flexible())
                                        : GridItem(.adaptive(minimum: 144), spacing: Theme.near)], spacing: Theme.near) {
                    ForEach(pinned, id: \.key) { item in
                        exerciseLink(item, light: .tile(AnyShape(Theme.squircle))) {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(item.name).font(.subheadline.bold()).fixedSize(horizontal: false, vertical: true)
                                    if model.openGoal(item.key) != nil { Spacer(minLength: 0); GoalTarget() }
                                }
                                if let set = latest(item) {
                                    Text(set)
                                        .font(.footnote.monospacedDigit()).foregroundStyle(Theme.mid)
                                }
                                Spacer(minLength: 0)
                                if item.spark.count < 2 {
                                    Text("\(item.sessions) \(item.sessions == 1 ? "workout" : "workouts")")
                                        .font(.caption)
                                } else {
                                    Sparkline(values: item.spark, places: item.sparkPlaces).equatable().frame(height: 36)
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
                            .padding(16)
                            .background(isShown(item) ? Theme.text.opacity(0.1) : .clear, in: Theme.squircle)
                            .background(Theme.tile, in: Theme.squircle)
                        }
                        // Hold and drag a pin over another: they swap places live, and the order is kept.
                        .onDrag {
                            draggingPin = item.key
                            return NSItemProvider(object: item.key as NSString)
                        }
                        .onDrop(of: [.text], delegate: PinReorder(target: item.key, dragging: $draggingPin) { from, to in
                            withAnimation(motion) { model.organizeProgress { $0.movePin(from, to: to) } }
                        })
                        // A hold here lifts the pin to reorder it (no system menu). Unpin, Combine and Groups are on
                        // the exercise's row below (its dots or a hold); VoiceOver gets them here too.
                        .accessibilityAction(named: "Unpin") {
                            withAnimation(motion) { model.organizeProgress { $0.togglePin(item.key) } }
                        }
                        .accessibilityAction(named: "Combine") { up.combine = CombineTarget(name: item.name) }
                        .accessibilityAction(named: "Muscle groups") { up.panel = .edit(item) }
                        .coachMark(item.key == layout.pins.first ? .lift : nil, radius: Theme.radius)
                        .transition(Theme.grow())
                    }
                }
                .transition(Theme.unfold)
            }
        }
        .padding(.top, Theme.group)
    }

    /// What a row says about an exercise's last session on its line.
    private func latest(_ item: ExerciseProgress) -> String? {
        (item.latest?.best ?? item.latestSets.last).map {
            Format.set(model.progressScale(for: item.key).set($0), units: model.progressUnit(item.key))
        }
    }

    /// The system's own push: it moves as soon as it is tapped, and back.
    @ViewBuilder
    private func exerciseLink<Content: View>(_ item: ExerciseProgress, light: PressLight = .card,
                                             @ViewBuilder content: () -> Content) -> some View {
        if splits {
            Button { selection = item.key } label: { content() }
                .buttonStyle(FluidButtonStyle(haptic: false, light: light))
                .accessibilityAddTraits(isShown(item) ? .isSelected : [])
        } else {
            Button {
                guard !HoldGate.justHeld else { return }
                selection = item.key
            } label: { content() }
                .buttonStyle(FluidButtonStyle(haptic: false, light: light))
        }
    }

    /// From the trailing edge of a group's header to the middle of its dots, which stand before the arrow.
    private static let groupDots: CGFloat = 58

    private func groupView(_ group: ProgressSection, first: String?) -> some View {
        let open = (expanded ?? first) == group.id
        return VStack(spacing: 0) {
            // Held, the header's actions come out of it.
            ActionsRow(isOpen: groupMenu == group.id, button: open ? Self.groupDots : nil) {
                Button {
                    guard !HoldGate.justHeld else { return }
                    // One smooth, unbouncy glide: quick, but the rows unroll instead of popping in.
                    withAnimation(reduceMotion ? nil : Theme.move) {
                        expanded = open ? "" : group.id
                        groupMenu = nil
                    }
                } label: {
                    groupTitle(group, open: open)
                }
                .buttonStyle(.row)
                // Hold still: the group's actions open under its header, like an exercise row's (no system menu).
                .holdForOptions {
                    groupMenu = groupMenu == group.id ? nil : group.id
                }
                .accessibilityLabel(group.id)
                .accessibilityValue("\(group.items.count), \(open ? "expanded" : "collapsed")")
                .accessibilityAction(named: "Add exercises") { up.panel = .group(group.id) }
                .accessibilityAction(named: "Edit pins") { up.panel = .pins }
                .accessibilityAction(named: layout.isCustom(group.id) ? "Delete group" : "Reset \(group.id)") {
                    if layout.isCustom(group.id) { deleteGroup(group.id) } else { resetGroups(group.id) }
                }
                // Holding the header opens the same. Only on the open group: on all of them they said nothing more.
                .overlay(alignment: .trailing) { if open { dotsButton(group.id) } }
            } actions: { button in
                groupActions(group.id, from: button)
            }
            if open {
                // Not lazy here: a lazy stack inside the opening tile builds its rows mid-animation, which is
                // what made the drop-downs stutter.
                VStack(spacing: 0) {
                    Divider().padding(.horizontal, Theme.inset)
                    exerciseRows(group.items, in: group.id, lazy: false)
                    if !group.older.isEmpty { olderRows(group) }
                }
                .transition(Theme.unfold)
            }
        }
        .lightsRows(in: Theme.squircle)
        .background(Theme.tile, in: Theme.squircle)
        .unfolds(in: Theme.squircle)
        .dropsInto(group.id, drag)
        .transition(Theme.unfold)
    }

    private func groupTitle(_ group: ProgressSection, open: Bool) -> some View {
        HStack {
            HStack(alignment: .firstTextBaseline) {
                Text(group.id).font(.body.weight(.semibold))
                Spacer()
                Text("\(group.items.count)").font(.subheadline).foregroundStyle(Theme.mid)
                    .contentTransition(.digits("\(group.items.count)"))
            }
            // The dots' room.
            if open { Color.clear.frame(width: 32, height: 1) }
            Image(systemName: "chevron.down")
                .font(.footnote.weight(.semibold)).foregroundStyle(Theme.mid)
                .rotationEffect(.degrees(open ? 180 : 0))
        }
        .padding(.horizontal, Theme.inset)
        .frame(minHeight: Theme.row)
        .contentShape(Rectangle())
    }

    private func dotsButton(_ group: String) -> some View {
        DotsButton(label: "Options for \(group)") {
            withAnimation(motion) { groupMenu = groupMenu == group ? nil : group }
        }
        .accessibilityValue(groupMenu == group ? "expanded" : "collapsed")
        .padding(.trailing, Self.groupDots - Theme.tap / 2)
        .transition(Theme.grow())
    }

    /// The exercises of a group not done in the last months, behind one row that says when the last of them was.
    @ViewBuilder
    private func olderRows(_ group: ProgressSection) -> some View {
        let open = olderOpen.contains(group.id)
        let since = group.older.compactMap(\.lastDate).max().map(Self.lastDone)
        VStack(spacing: 0) {
            Divider().padding(.horizontal, Theme.inset)
            Button {
                withAnimation(reduceMotion ? nil : Theme.move) {
                    if open { olderOpen.remove(group.id) } else { olderOpen.insert(group.id) }
                }
            } label: {
                HStack(spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(group.older.count) older").font(.body.weight(.semibold))
                            .contentTransition(.digits("\(group.older.count)"))
                        Spacer(minLength: 8)
                        if let since {
                            Text(since).font(.subheadline).foregroundStyle(Theme.mid).multilineTextAlignment(.trailing)
                        }
                    }
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.semibold)).foregroundStyle(Theme.mid)
                        .rotationEffect(.degrees(open ? 180 : 0))
                }
                .padding(.horizontal, Theme.inset)
                .padding(.vertical, 6)
                .frame(minHeight: Theme.row)
                .contentShape(Rectangle())
            }
            .buttonStyle(.row)
            .accessibilityValue(open ? "expanded" : "collapsed")
            .accessibilityIdentifier("progress.older.\(group.id)")
            VStack(spacing: 0) {
                if open {
                    VStack(spacing: 0) {
                        Divider().padding(.horizontal, Theme.inset)
                        exerciseRows(group.older, in: group.id, lazy: false)
                    }
                    .transition(Theme.unfold)
                }
            }
            .clipped()
        }
    }

    /// "Not since September", with the year when it isn't this one.
    private static func lastDone(_ date: Date) -> String {
        let month = Date.FormatStyle.dateTime.month(.wide)
        return "Not since " + date.formatted(Calendar.log.isDate(date, equalTo: .now, toGranularity: .year) ? month : month.year())
    }

    @ViewBuilder
    private func exerciseRows(_ items: [ExerciseProgress], in group: String? = nil, lazy: Bool = true, searched: Bool = false) -> some View {
        if lazy {
            LazyVStack(spacing: 0) { exerciseRowList(items, searched: searched) }
        } else {
            VStack(spacing: 0) { exerciseRowList(items, in: group) }
        }
    }

    /// The search's results, or that there are none, in one tile that closes and opens as the rows do.
    private func matches(_ items: [ExerciseProgress]) -> some View {
        VStack(spacing: 0) {
            if items.isEmpty { nothingFound.slidesOver(fill: Theme.tile) }
            exerciseRows(items, searched: true)
        }
        .background(Theme.tile)
        .clipShape(Theme.squircle)
    }

    /// Filters left on are easy to forget while searching: they are named when it is they that hide what was searched for.
    @ViewBuilder private var nothingFound: some View {
        let typed = query.trimmingCharacters(in: .whitespaces)
        if hasFilters {
            let hidden = model.progressExercises.filter { nameHolds($0.name, query) }.count
            NothingHere(symbol: "line.3.horizontal.decrease",
                        title: typed.isEmpty ? "No exercises match these filters" : NothingHere<EmptyView>.noResults(typed),
                        words: typed.isEmpty ? nil : hidden == 0 ? "Check the spelling, or try part of the name."
                            : "Without the filters there \(hidden == 1 ? "is 1 match" : "are \(hidden) matches").") {
                Button("Clear filters") { withAnimation(motion) { filters = [] } }
                    .buttonStyle(.glassCapsule).felt()
            }
        } else {
            NothingHere.search(typed)
        }
    }

    /// `group`: the one they are listed under. `searched`: the rows a search narrows as it is typed.
    private func exerciseRowList(_ items: [ExerciseProgress], in group: String? = nil, searched: Bool = false) -> some View {
            ForEach(items, id: \.key) { item in
                let open = menuKey == item.key
                let pinned = layout.pins.contains(item.key)
                VStack(spacing: 0) {
                    if item.key != items.first?.key { Divider().padding(.horizontal, Theme.inset) }
                    ActionsRow(isOpen: open, button: Theme.tap / 2 + 4) {
                        HStack(spacing: 0) {
                            exerciseLink(item) { row(item) }
                                // Hold still: the actions open under the row. Hold, then move: drag it to the pin or a group.
                                .gesture(HoldToDrag(coordinateSpace: .named("progress"),
                                                    began: { beginHold(item, in: group, at: $0) },
                                                    changed: { moveHold(to: $0) },
                                                    ended: { endHold(cancelled: $0) }))
                                .accessibilityAction(named: "Combine") { up.combine = CombineTarget(name: item.name) }
                                .accessibilityAction(named: pinned ? "Unpin" : "Pin") {
                                    model.organizeProgress { $0.togglePin(item.key) }
                                }
                                .accessibilityAction(named: "Move to a new group") {
                                    up.naming = GroupNaming(kind: .new(item, from: group))
                                }
                            Button {
                                searching = false
                                withAnimation(motion) { menuKey = menuKey == item.key ? nil : item.key }
                            } label: {
                                Image(systemName: "ellipsis")
                                    .frame(width: Theme.tap, height: Theme.tap)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.press)
                            // Its dots under the arrow of the group's own row.
                            .padding(.trailing, 4)
                            .accessibilityLabel("Actions for \(item.name)")
                            .accessibilityValue(open ? "expanded" : "collapsed")
                        }
                        // Here, not on the group's tile: a search puts a fill behind every row.
                        .lightsRows(in: Rectangle())
                    } actions: { button in
                        rowActions(item, pinned: pinned, from: button)
                    }
                }
                .draggedRow(item.key, lit: open || isShown(item), drag)
                .modifier(SearchedRow(on: searched))
            }
    }

    /// What holding a group's header opens under it. `button`: where on it they come out.
    private func groupActions(_ group: String, from button: CGPoint) -> some View {
        // In rows that wrap: in one line that scrolled sideways, "Reset" was cut off at the edge of every iPhone.
        PillFlow(spacing: 8) {
            Button("Add exercises", systemImage: "plus") {
                withAnimation(motion) { groupMenu = nil }
                up.panel = .group(group)
            }
            .menuTravels(from: button, in: ActionsRowSpace.name, grows: true)
            Button("Edit pins", systemImage: "pin") {
                withAnimation(motion) { groupMenu = nil }
                up.panel = .pins
            }
            .menuTravels(from: button, in: ActionsRowSpace.name, grows: true)
            if layout.isCustom(group) {
                Button("Rename", systemImage: "pencil") {
                    withAnimation(motion) { groupMenu = nil }
                    up.naming = GroupNaming(kind: .rename(group))
                }
                .menuTravels(from: button, in: ActionsRowSpace.name, grows: true)
                Button("Delete group", systemImage: "trash") { deleteGroup(group) }
                    .menuTravels(from: button, in: ActionsRowSpace.name, grows: true)
            } else {
                Button("Reset \(group)", systemImage: "arrow.counterclockwise") { resetGroups(group) }
                .menuTravels(from: button, in: ActionsRowSpace.name, grows: true)
            }
            Button("Reset all groups", systemImage: "arrow.counterclockwise") { resetGroups(nil) }
            .menuTravels(from: button, in: ActionsRowSpace.name, grows: true)
        }
        .buttonStyle(GlassCapsuleStyle(height: 40))
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
    }

    /// Back to the groups the exercises came with; nil for all of them, the user's own groups gone. Pins and the log stay.
    private func resetGroups(_ group: String?) {
        withAnimation(motion) {
            groupMenu = nil
            changeGroups(icon: "arrow.counterclockwise") { layout in
                layout.reset(group, in: model.progressExercises)
                return "\(group ?? "All groups") reset"
            }
        }
    }

    /// A group the user made. Its exercises go back to the groups they had, so there is nothing to ask first.
    private func deleteGroup(_ group: String) {
        withAnimation(motion) {
            groupMenu = nil
            changeGroups(icon: "trash") { layout in
                layout.deleteGroup(group)
                return "\(group) deleted"
            }
        }
    }

    /// What a hold (or the dots) opens, right under the row: no sheet, no trip to the bottom of the exercise. They come
    /// out of the dots, at `button`.
    private func rowActions(_ item: ExerciseProgress, pinned: Bool, from button: CGPoint) -> some View {
        HStack(spacing: 8) {
            Button("Combine", systemImage: "arrow.triangle.merge") {
                withAnimation(motion) { menuKey = nil }
                up.combine = CombineTarget(name: item.name)
            }
            .menuTravels(from: button, in: ActionsRowSpace.name, grows: true)
            Button(pinned ? "Unpin" : "Pin", systemImage: pinned ? "pin.slash" : "pin") {
                withAnimation(motion) {
                    menuKey = nil
                    model.organizeProgress { $0.togglePin(item.key) }
                }
            }
            .menuTravels(from: button, in: ActionsRowSpace.name, grows: true)
            Button("Groups") {
                withAnimation(motion) { menuKey = nil }
                up.panel = .edit(item)
            }
            .menuTravels(from: button, in: ActionsRowSpace.name, grows: true)
            Spacer(minLength: 0)
        }
        .buttonStyle(GlassCapsuleStyle(height: 40))
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
    }

    private func detail(_ selectedKey: String, _ items: [ExerciseProgress]) -> some View {
        let key = model.key(selectedKey)
        return ExerciseDetail(
            key: key,
            name: items.first(where: { $0.key == key })?.name ?? key,
            points: model.chart(for: key).points,
            weighed: model.chart(for: key).weighed,
            recent: model.chart(for: key).history,
            reps: model.chart(for: key).reps,
            firstDate: model.chart(for: key).firstDate,
            beside: splits
        )
        .id(key)
        .staysPutBehindCards()
    }

    private func row(_ item: ExerciseProgress) -> some View {
        let hasGoal = model.openGoal(item.key) != nil
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(item.name).font(.body.weight(.semibold))
                if let set = latest(item) {
                    Text(set)
                        .font(.subheadline.monospacedDigit()).foregroundStyle(Theme.mid)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if hasGoal { GoalTarget() }
            if item.spark.count > 1 {
                // Drawn again only for other numbers: opening a row's actions drew the chart of every row on the page.
                Sparkline(values: item.spark, places: item.sparkPlaces)
                    .equatable()
                    // The same in every row, so the lines stand in one column; less where large words need the room.
                    .frame(width: typeSize.isAccessibilitySize ? 48 : 76, height: 40)
            } else {
                Image(systemName: "chart.line.uptrend.xyaxis").foregroundStyle(Theme.mid).accessibilityHidden(true)
            }
        }
        .padding(.leading, Theme.inset).padding(.trailing, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: Theme.row)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Pin exercises, add exercises to a muscle group, or set one exercise's groups: the app's own tall card with its
/// own search field and tiles (was a system sheet with a stock List and `.searchable`).
private struct ProgressOrganizer: View {
    let route: ProgressPanel
    let all: [ExerciseProgress]
    /// Asks for the name of a new group for this exercise.
    let newGroup: (ExerciseProgress) -> Void
    @PageModel private var model: AppModel
    @CloseCard private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var query = ""
    @State private var draft: Set<String> = []

    private var layout: ProgressOrganization { model.prefs.organization }
    private var motion: Animation? { reduceMotion ? nil : Theme.snappy }

    private var title: String {
        switch route {
        case .pins: return "Pin exercises"
        case .group(let name): return "Add to \(name)"
        case .edit(let item): return item.name
        }
    }

    private var matching: [ExerciseProgress] {
        all.filter { nameHolds($0.name, query) }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.section) {
                    switch route {
                    case .pins: pins
                    case .group(let name): addExercises(to: name)
                    case .edit(let item): edit(item)
                    }
                }
                .padding(.horizontal, Theme.margin)
                .padding(.bottom, 100)
            }
            .scrollDismissesKeyboard(.immediately)
        }
        .safeAreaInset(edge: .bottom) { bottomButton }
        .background(Theme.background)
        .animation(motion, value: query)
        .onAppear { if case .edit(let item) = route { draft = layout.groups(for: item) } }
    }

    private var header: some View {
        CardBar(title: title, close: { dismiss() })
        .padding(.horizontal, Theme.margin)
        .padding(.top, 16)
        .padding(.bottom, 12)
    }

    @ViewBuilder private var bottomButton: some View {
        switch route {
        case .pins:
            EmptyView()
        case .group(let group):
            if !draft.isEmpty {
                Button(draft.count == 1 ? "Add 1 exercise" : "Add \(draft.count) exercises", systemImage: "plus") {
                    model.organizeProgress { layout in
                        for item in all where draft.contains(item.key) {
                            let groups = layout.groups(for: item).union([group])
                            layout.assign(groups, to: item)
                        }
                    }
                    Haptics.success()
                    dismiss()
                }
                .contentTransition(.digits("\(draft.count)"))
                .buttonStyle(.primary)
                .padding(.horizontal, Theme.margin)
                .padding(.bottom, 8)
                .transition(Theme.rise)
            }
        case .edit(let item):
            Button("Done", systemImage: "checkmark") {
                model.organizeProgress { $0.assign(draft, to: item) }
                dismiss()
            }
            .buttonStyle(.primary).felt()
            .disabled(draft.isEmpty)
            .padding(.horizontal, Theme.margin)
            .padding(.bottom, 8)
        }
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").font(.body.weight(.semibold))
            TextField("Search exercises", text: $query)
                .font(.body.weight(.semibold))
                .searchTyping()
            if !query.isEmpty {
                ClearButton(text: $query)
            }
        }
        .padding(.horizontal, Theme.inset)
        .frame(minHeight: Theme.tap)
        .glassEffect(.regular, in: Capsule())
    }

    /// One tile of rows, divided like GroupSheet's list.
    private func tile<Row: View>(_ items: [ExerciseProgress], @ViewBuilder row: @escaping (ExerciseProgress) -> Row) -> some View {
        LazyVStack(spacing: 0) {
            if items.isEmpty { NothingHere.search(query).slidesOver(fill: Theme.tile) }
            ForEach(Array(items.enumerated()), id: \.element.key) { i, item in
                VStack(spacing: 0) {
                    if i > 0 { Divider().padding(.horizontal, Theme.inset) }
                    row(item)
                }
                .slidesOver(fill: Theme.tile)
            }
        }
        .background(Theme.tile)
        .clipShape(Theme.squircle)
    }

    private func rowLabel(_ text: String, symbol: String?) -> some View {
        HStack(spacing: 12) {
            Text(text).font(.body.weight(.semibold)).multilineTextAlignment(.leading).lineLimit(4).minimumScaleFactor(0.8)
            Spacer(minLength: 8)
            if let symbol {
                Image(systemName: symbol)
                    .font(.title3)
                    .contentTransition(.symbolEffect(.replace))
            }
        }
        .foregroundStyle(Theme.text)
        .padding(.horizontal, Theme.inset)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: Theme.row)
        .contentShape(Rectangle())
    }

    @ViewBuilder private var pins: some View {
        searchField
        tile(matching) { item in
            let pinned = layout.pins.contains(item.key)
            Button {
                withAnimation(motion) { model.organizeProgress { $0.togglePin(item.key) } }
            } label: {
                rowLabel(item.name, symbol: pinned ? "pin.fill" : "pin")
            }
            .buttonStyle(.row(in: Rectangle()))
            .accessibilityLabel("\(pinned ? "Unpin" : "Pin") \(item.name)")
            .accessibilityAddTraits(pinned ? .isSelected : [])
        }
        .sensoryFeedback(.selection, trigger: layout.pins)
    }

    @ViewBuilder private func addExercises(to group: String) -> some View {
        searchField
        tile(matching) { item in
            let included = layout.groups(for: item).contains(group)
            let on = included || draft.contains(item.key)
            Button {
                withAnimation(motion) {
                    if draft.contains(item.key) { draft.remove(item.key) } else { draft.insert(item.key) }
                }
            } label: {
                rowLabel(item.name, symbol: on ? "checkmark.circle.fill" : "circle")
            }
            .buttonStyle(.row(in: Rectangle()))
            .disabled(included)
            .opacity(included ? 0.5 : 1)
            .accessibilityAddTraits(on ? .isSelected : [])
        }
        .sensoryFeedback(.selection, trigger: draft)
    }

    @ViewBuilder private func edit(_ item: ExerciseProgress) -> some View {
        let pinned = layout.pins.contains(item.key)
        Button {
            withAnimation(motion) { model.organizeProgress { $0.togglePin(item.key) } }
        } label: {
            Label {
                Text(pinned ? "Unpin exercise" : "Pin above groups").rolls(pinned, alignment: .center)
            } icon: {
                Image(systemName: pinned ? "pin.slash" : "pin").contentTransition(.symbolEffect(.replace))
            }
        }
        .buttonStyle(GlassCapsuleStyle(fullWidth: true)).felt()
        VStack(alignment: .leading, spacing: 8) {
            Text("Muscle groups").font(.title3.bold()).padding(.horizontal, Theme.inset)
            VStack(spacing: 0) {
                ForEach(Array(layout.allGroups.enumerated()), id: \.element) { i, group in
                    if i > 0 { Divider().padding(.horizontal, Theme.inset) }
                    let on = draft.contains(group)
                    Button {
                        withAnimation(motion) {
                            if on { draft.remove(group) } else { draft.insert(group) }
                        }
                    } label: {
                        rowLabel(group, symbol: on ? "checkmark.circle.fill" : "circle")
                    }
                    .buttonStyle(.row(in: Rectangle()))
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .background(Theme.tile, in: Theme.squircle)
            .sensoryFeedback(.selection, trigger: draft)
        }
        // Dragging the exercise onto New group does the same.
        Button("New group", systemImage: "plus") {
            // What was ticked is kept, as with Done.
            if !draft.isEmpty { model.organizeProgress { $0.assign(draft, to: item) } }
            dismiss { newGroup(item) }
        }
        .buttonStyle(GlassCapsuleStyle(fullWidth: true))
        Button("Reset exercise", systemImage: "arrow.counterclockwise") {
            withAnimation(motion) { draft = [ProgressOrganization.original(item)] }
        }
        .buttonStyle(GlassCapsuleStyle(fullWidth: true))
    }
}

/// A picked filter chip: solid in the text color, as every other choice in the app. Unpicked: the tile color.
/// Turned on and off in an animated change. With an animation of its own a chip grew to its new width faster than the
/// ones beside it made room, and lay over them on the way.
struct ChipStyle: ViewModifier {
    let active: Bool

    func body(content: Content) -> some View {
        content
            .fills(active, off: Theme.tile)
    }
}

/// The search field with Filters beside it, or under it at accessibility text sizes, so the field keeps the width for its
/// prompt.
private struct SearchRow: View {
    @Binding var query: String
    let searching: FocusState<Bool>.Binding
    let menu: MenuState<Bool>
    /// How many filters are on.
    let count: Int
    /// Beside the chart, in the narrow column.
    let splits: Bool
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The field's size and the button's width: the field folds over the button.
    @State private var searchSize: CGSize = .zero
    @State private var filtersWidth: CGFloat = 0
    /// `count` as the chips were opened.
    @State private var countBefore = 0

    var body: some View {
        let isOpen = menu.open != nil
        let row = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 8))
                                               : AnyLayout(HStackLayout(spacing: 8))
        row {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").fontWeight(.semibold)
                // The narrow column beside the chart has room for "Search" only, and so has a small iPhone with large
                // words; the full prompt was cut with "…".
                TextField("Search exercises", text: $query, prompt: Text(splits || typeSize > .xLarge ? "Search" : "Search exercises"))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .focused(searching)
                    .submitLabel(.search)
                    .onSubmit { searching.wrappedValue = false }
                if !query.isEmpty {
                    ClearButton(text: $query)
                }
            }
            .padding(.horizontal, SearchFold.inset)
            .frame(minHeight: SearchFold.size)
            .tapsInto(searching)
            .foldingSearch(past: typeSize.isAccessibilitySize ? 0 : filtersWidth + 8)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { searchSize = $0 }
            // Folding, it passes in front of Filters.
            .zIndex(1)
            // Opens the chips in place, under the search: no sheet, and each pick filters the list at once.
            Button {
                searching.wrappedValue = false
                if !isOpen { countBefore = count }
                // Not in an animated change: the page takes its new place at once, and `FilterDrawer` moves it there.
                menu.open = menu.open == nil ? true : nil
            } label: {
                let on = isOpen ? countBefore : count
                let filters = count > 0 ? "Filters \(count)" : "Filters"
                // As wide with "Done" as before. Its width moved with the chips, and the search field beside it was
                // laid out and drawn again on every frame of that.
                Label(on > 0 ? "Filters \(on)" : "Filters", systemImage: "line.3.horizontal.decrease")
                    .hidden()
                    .overlay {
                        // Picks change it out of sight, under "Done". It changes in sight only when they are cleared from
                        // below.
                        Label(filters, systemImage: "line.3.horizontal.decrease")
                            .fixedSize()
                            .rolls(filters)
                            .takesTurn(!isOpen)
                    }
                    .overlay { Label("Done", systemImage: "chevron.up").fixedSize().takesTurn(isOpen) }
                    .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 16).frame(minHeight: SearchFold.size)
                .modifier(ChipStyle(active: count > 0 && !isOpen))
                .animation(Theme.motion(MenuMotion.calm), value: isOpen)
            }
            .buttonStyle(.press)
            .fixedSize(horizontal: true, vertical: false)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { filtersWidth = $0 }
            .foldsBehindSearch(searchSize, gap: 8, below: typeSize.isAccessibilitySize)
            .accessibilityValue(count > 0 ? "\(count) on" : "")
        }
    }
}

/// The filter chips (opened from Filters) or, closed, what they are set to. At the top of the list, so they
/// scroll away under the bar with it. What opens brings the list's gap after it along.
private struct FilterArea: View {
    let all: [ExerciseProgress]
    let layout: ProgressOrganization
    let menu: MenuState<Bool>
    @Binding var filters: Set<ProgressFilter>
    let openClass: (ClassGroup) -> Void
    @PageModel private var model: AppModel

    var body: some View {
        // Found here, with the page: `FilterOpening` alone is worked out again on a tap on Filters.
        FilterOpening(menu: menu, options: FilterOptions(all, layout), classes: model.classGroups, filters: $filters,
                      openClass: openClass)
            // What every exercise is done with, found off the main thread.
            .task(id: all.count) {
                let names = all.map(\.name)
                Task.detached(priority: .utility) { for name in names { _ = equipment(name) } }
            }
    }
}

private struct FilterOpening: View {
    let menu: MenuState<Bool>
    let options: FilterOptions
    let classes: [ClassGroup]
    @Binding var filters: Set<ProgressFilter>
    let openClass: (ClassGroup) -> Void

    private struct Shown: Hashable {
        let options: FilterOptions
        let picked: Set<ProgressFilter>
        let classes: [String]
    }

    var body: some View {
        FilterDrawer(isOpen: menu.open != nil, sums: !filters.isEmpty,
                     shows: Shown(options: options, picked: filters,
                                  classes: classes.map { "\($0.id) \($0.title) \($0.items.count)" })) {
            VStack(alignment: .leading, spacing: 10) {
                FilterChips(options: options, selection: $filters)
                ClassChips(groups: classes, wraps: true, open: openClass)
            }
            .padding(.bottom, 10)
        } summary: {
            HStack {
                Text(options.summary(filters))
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(4).minimumScaleFactor(0.8)
                Spacer()
                Button("Clear filters") { withAnimation(Theme.snappy) { filters = [] } }
                    .font(.subheadline.bold())
                    .buttonStyle(FluidButtonStyle(haptic: false, word: true))
            }
            .foregroundStyle(Theme.text)
            .padding(.bottom, 9)
        }
    }
}

/// The two kinds of filter there is something to show for.
private struct FilterOptions: Hashable {
    let muscles: [ProgressFilter]
    let gear: [ProgressFilter]

    init(_ all: [ExerciseProgress], _ layout: ProgressOrganization) {
        let listed = Set(all.flatMap { layout.groups(for: $0) })
        let groups = Set(all.flatMap { layout.muscles(for: $0) })
        var muscles = layout.allGroups.filter(listed.contains).map { ProgressFilter.group($0) }
        if !groups.isDisjoint(with: ["Chest", "Back", "Shoulders", "Arms"]) { muscles.insert(.upper, at: 0) }
        if groups.contains("Legs") { muscles.insert(.lower, at: 0) }
        for part in [BodyPart.biceps, .triceps, .forearms] {
            let filter = ProgressFilter.part(part)
            if all.contains(where: { filter.matches($0, layout) }) { muscles.append(filter) }
        }
        let equipmentSet = Set(all.compactMap { equipment($0.name) })
        self.muscles = muscles
        gear = Equipment.allCases.filter { equipmentSet.contains($0) }.map { ProgressFilter.gear($0) }
    }

    /// "Chest, Back · Barbell": the muscle picks, then the equipment picks.
    func summary(_ picked: Set<ProgressFilter>) -> String {
        [muscles, gear].map { $0.filter(picked.contains).map(\.title) }
            .filter { !$0.isEmpty }.map { $0.joined(separator: ", ") }.joined(separator: " · ")
    }
}

/// The filter chips, in place under the search: all of them at once, in as many lines as they need, with a small gap
/// between muscles and equipment (Henry, 2026-12-26: no scrolling). Pick as many as you like; each tap filters the list
/// at once. A pick only changes the chip's color: with a checkmark it grew, and the chips after it changed lines.
private struct FilterChips: View {
    let options: FilterOptions
    @Binding var selection: Set<ProgressFilter>
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !options.muscles.isEmpty { chips(options.muscles, clear: options.gear.isEmpty) }
            if !options.gear.isEmpty { chips(options.gear, clear: true) }
        }
    }

    private func chips(_ options: [ProgressFilter], clear: Bool) -> some View {
        PillFlow(spacing: 6, rowSpacing: 0) {
            ForEach(options, id: \.self) { option in
                let active = selection.contains(option)
                Button {
                    withAnimation(reduceMotion ? nil : Theme.snappy) {
                        if active { selection.remove(option) } else { selection.insert(option) }
                    }
                } label: {
                    Text(option.title).filterChip(active)
                }
                .buttonStyle(.press)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
            if clear {
                // Its place is always kept, last, so that the first pick moves nothing.
                let on = !selection.isEmpty
                Button {
                    withAnimation(reduceMotion ? nil : Theme.snappy) { selection = [] }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "xmark").font(.caption.weight(.semibold))
                        Text("Clear")
                    }
                    .filterChip(false)
                }
                .buttonStyle(.press)
                .grown(on)
                .animation(reduceMotion ? nil : Theme.snappy, value: on)
                .disabled(!on)
                .accessibilityHidden(!on)
            }
        }
    }
}

extension View {
    /// A chip 36 points high that answers a touch on 44: lines of them lie against each other.
    func filterChip(_ active: Bool) -> some View {
        font(.subheadline.weight(.semibold))
            .lineLimit(1).minimumScaleFactor(0.5)
            .padding(.horizontal, 12).frame(minHeight: 36)
            .modifier(ChipStyle(active: active))
            .animation(Theme.motion(Theme.snappy), value: active)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
    }
}

/// "↑ 18 lb since Sep", "↓ 5 lb since Sep", "Holding steady", or nil without a change.
private func changeText(_ change: Double?, _ tail: String, units: String, assisted: Bool = false) -> String? {
    guard let change else { return nil }
    // Up to two decimals, like every weight shown (10 lb is 4.54 kg, not 5).
    let shown = (abs(change) * 100).rounded() / 100
    if shown == 0 { return "Holding steady" }
    if assisted { return "\(jsNumber(shown)) \(units) \(change > 0 ? "less" : "more") help \(tail)" }
    // Reps have no unit: the readout above says what they are.
    return "\(change > 0 ? "↑" : "↓") \(jsNumber(shown)) \(units.isEmpty ? "" : units + " ")\(tail)"
}

/// A lift's recent sessions, small, drawn like its big chart (`TrendPlot`): the soft fill under the line, and the
/// latest session in orange. Two weeks off are as wide as on that chart, so a tap opens the same line, larger.
struct Sparkline: View, Equatable {
    let values: [Double]
    /// How far across each stands (`ExerciseProgress.sparkPlaces`).
    let places: [Double]

    nonisolated static func == (a: Sparkline, b: Sparkline) -> Bool { a.values == b.values && a.places == b.places }

    /// Where the sessions stand.
    nonisolated static func points(_ shown: [Double], at places: [Double], in size: CGSize) -> [CGPoint] {
        guard let low = shown.min(), let high = shown.max(), places.count == shown.count else { return [] }
        // Room for the last dot and its ring.
        let inset = 7.0
        return zip(shown, places).map { value, place in
            CGPoint(x: inset + (size.width - inset * 2) * place,
                    y: high == low ? size.height / 2 : inset + (size.height - inset * 2) * (high - value) / (high - low))
        }
    }

    var body: some View {
        Canvas { context, size in
            let points = Self.points(values, at: places, in: size)
            guard let first = points.first, let last = points.last else { return }
            var line = Path()
            line.move(to: first)
            for point in points.dropFirst() { line.step(to: point) }
            var area = line
            area.addLine(to: CGPoint(x: last.x, y: size.height))
            area.addLine(to: CGPoint(x: first.x, y: size.height))
            area.closeSubpath()
            context.fill(area, with: .linearGradient(
                Gradient(colors: [Theme.text.opacity(0.22), Theme.text.opacity(0)]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            context.stroke(line, with: .color(Theme.text), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            func dot(_ radius: Double, _ color: Color) {
                context.fill(Path(ellipseIn: CGRect(x: last.x - radius, y: last.y - radius, width: radius * 2, height: radius * 2)),
                             with: .color(color))
            }
            dot(6, Theme.accent.opacity(0.3))
            dot(3.5, Theme.accent)
        }
        .accessibilityHidden(true)
    }
}

struct ChartPoint: Identifiable {
    let x: Int
    let y: Double
    var id: Int { x }
}

// MARK: - Detail

/// A filter icon; tapping it brings out the places it was done at, each turned on or off on its own, so any mix of places
/// shows on the chart and in the numbers. They come out from behind the icon and go back in like Place on Today.
private struct PlaceFilter: View {
    let places: [Place]
    let shown: Set<Place>
    let symbol: (Place) -> String
    /// A place is turned off.
    let filtered: Bool
    let menu: MenuState<Bool>
    let toggle: (Place) -> Void

    private let step: CGFloat = 50

    var body: some View {
        let on = menu.open != nil || filtered
        Button {
            menu.open = menu.open == nil ? true : nil
        } label: {
            Image(systemName: "line.3.horizontal.decrease")
                .font(.body.weight(.semibold))
                .frame(width: Theme.tap, height: Theme.tap)
                .fills(on, off: Theme.tile)
                .animation(MenuMotion.button(on, calm: true), value: on)
                .contentShape(Circle())
        }
        .buttonStyle(.press)
        .accessibilityLabel("Places shown, \(places.filter(shown.contains).map(\.title).joined(separator: ", "))")
        // Behind the icon, so they come out from under it.
        .background(alignment: .topTrailing) {
            StateMenu(state: menu, key: true, calm: true) {
                VStack(alignment: .trailing, spacing: step - Theme.tap) {
                    ForEach(Array(places.enumerated()), id: \.element) { index, place in
                        chip(place)
                            .modifier(PopOutDrop(back: CGFloat(index + 1) * step))
                            .zIndex(Double(-index))
                    }
                }
                .padding(.top, step)
            }
            .fixedSize()
        }
        .sensoryFeedback(.selection, trigger: shown)
    }

    private func chip(_ place: Place) -> some View {
        let on = shown.contains(place)
        return Button { toggle(place) } label: {
            HStack(spacing: 8) {
                Image(systemName: "checkmark").frame(width: 20).grown(on)
                NoWider(most: NoWider.menuName) { Text(place.title).lineLimit(1).minimumScaleFactor(0.5) }
                FittedSymbol(name: symbol(place), size: 24)
            }
            .font(.subheadline.weight(.semibold))
            .dynamicTypeSize(...(place.title.count > 14 ? .large : DynamicTypeSize.xxxLarge))
            .padding(.leading, 12)
            .padding(.trailing, 10)
            .frame(height: Theme.tap)
            .menuCapsule(selected: on, from: .trailingCircle)
        }
        .buttonStyle(.menuChoice)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// A request to scroll the exercise page to one session's card. New each tap, so the same card can be asked twice.
private struct RevealRequest: Equatable {
    let entry: Int
    let id = UUID()
}

/// The stretch of time the chart is zoomed into.
private struct ZoomWindow: Equatable {
    let start: Date
    let end: Date
}

struct ExerciseDetail: View {
    let key: String
    let name: String
    /// The default line: full-effort sessions at every place (or every session when there are none).
    let basePoints: [ProgressPoint]
    /// The same without the sessions that only have the whole stack ("Max"): what the 1RM goes by.
    let baseWeighed: [ProgressPoint]
    let recent: [RecentSession]
    /// Bodyweight exercises (no 1RM): the most reps in a set per session, charted instead.
    let reps: [RepsPoint]
    /// The first workout in the whole log: where All starts.
    let firstDate: Date?
    /// False on the card over a workout, where the Combine link is not offered.
    var showsCombine = true
    /// False lays everything out at its own height with no scroll view, for a card that is as tall as its contents.
    var scrolls = true
    /// Beside the list: the page ends in the open, not under a tab bar, so its lower edge dissolves.
    var beside = false

    @PageModel private var model: AppModel
    private var goals: GoalStore { model.goals }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.verticalSizeClass) private var vSize

    @State private var period: ProgressPeriod
    @State private var showGoal = false
    @State private var goneGoal: GoneGoal?
    @State private var showGroup = false
    /// 0 nothing, 1 ring draws, 2 disc fills and check draws. Nil: settled (already celebrated or not reached).
    @State private var badgePhase: Int?
    /// The places shown, when some are turned off. Nil: all of them (Henry, 2026-12-27).
    @State private var placeFilter: Set<Place>?
    /// The filter's place choices, out or not. Read only by the filter itself: read here, a tap on it had the whole page
    /// worked out again and the chart drawn again on every frame.
    @State private var placeMenu = MenuState<Bool>()
    /// The session the chart is stopped on (or under the finger): its card below gets the orange outline.
    @State private var focus: Date?
    /// Set by a tap on the chart's readout: scrolls down to that session's card.
    @State private var reveal: RevealRequest?
    /// Landscape: the chart opened full screen (it zooms out of its place beside the panel, and back into it).
    @State private var fullChart = false
    /// The day to open once the full-screen chart has finished closing.
    @State private var revealAfterFullChart: Date?
    @Namespace private var chartSpace
    /// Beside the exercise list: the end of the page is on screen.
    @State private var ends = false

    init(key: String, name: String, points: [ProgressPoint], weighed: [ProgressPoint], recent: [RecentSession], reps: [RepsPoint] = [],
         firstDate: Date?, showsCombine: Bool = true, scrolls: Bool = true, beside: Bool = false) {
        self.key = key
        self.name = name
        self.basePoints = points
        self.baseWeighed = weighed
        self.recent = recent
        self.reps = reps
        self.firstDate = firstDate
        self.showsCombine = showsCombine
        self.scrolls = scrolls
        self.beside = beside
        let now = Date()
        let dates = points.isEmpty ? reps.map(\.date) : points.map(\.date)
        let first = dates.first ?? firstDate
        let start = periodStart(.threeMonths, now: now, first: first)
        let offered = availablePeriods(now: now, first: first).contains(.threeMonths)
        _period = State(initialValue: offered && dates.filter { $0 >= start }.count >= 2 ? .threeMonths : .all)
    }

    private var screen: ScreenSize { ScreenSize(horizontal: hSize, vertical: vSize) }

    /// Compact width: 250 pt, less on a short page (the iPhone Duo closed, an iPhone SE) so the periods and
    /// Set a goal are all on screen when the page opens instead of cut off at the bottom, never under 180. About
    /// 394 pt of the page is everything but the plot: the switch row, the readout, the axis, the strip, the periods, the key
    /// to the dotted lines, the goal button and the gaps between them. Reserve space for the controls and the range selector on wide pages.
    private func chartHeight(_ available: CGFloat) -> CGFloat {
        if screen.wide && available > 0 { return min(340, max(166, min(available * 0.4, available - 390))) }
        guard available > 0 else { return 250 }
        return min(250, max(180, (available - 394).rounded()))
    }

    private var now: Date { model.now }
    private var units: String { model.progressUnit(key) }

    /// Places this exercise was done at. The filter shows only when there are two or more.
    private var places: [Place] { model.places(for: key) }

    /// The places the filter shows as on.
    private var shownPlaces: Set<Place> { placeFilter ?? Set(places) }

    /// The longest set of each session, while the exercise is counted by time. They take the chart over.
    private var times: [ProgressPoint] { model.chart(for: key).times }

    /// The sessions charted: every picked place's, oldest first.
    private var points: [ProgressPoint] { picked(basePoints, \.points) }
    /// Those with a weight.
    private var weighed: [ProgressPoint] { picked(baseWeighed, \.weighed) }

    private func picked(_ base: [ProgressPoint],
                        _ line: KeyPath<(points: [ProgressPoint], weighed: [ProgressPoint]), [ProgressPoint]>) -> [ProgressPoint] {
        guard let placeFilter, places.count > 1 else { return base }
        if placeFilter.count == 1, let only = placeFilter.first { return model.chartPoints(for: key, at: only)[keyPath: line] }
        return places.filter(placeFilter.contains)
            .flatMap { model.chartPoints(for: key, at: $0)[keyPath: line] }
            .sorted { $0.date < $1.date }
    }

    /// Where All starts: the first session the filter shows, never the log's first workout or another place's, or the
    /// line began after months of empty chart (Henry, build 29).
    private var chartFirst: Date? { times.first?.date ?? series.first?.date ?? points.first?.date ?? (points.isEmpty ? reps.first?.date : nil) ?? firstDate }

    /// The line the chart draws: its unit and its places.
    private var chartLine: String { units + (estimates ? " max " : "") + places.filter(shownPlaces.contains).map(\.title).joined(separator: ",") }

    /// Turns a place on or off. The last one on stays on.
    private func togglePlace(_ place: Place) {
        var next = shownPlaces
        if next.contains(place) {
            guard next.count > 1 else { return }
            next.remove(place)
        } else {
            next.insert(place)
        }
        withAnimation(reduceMotion ? nil : Theme.snappy) { placeFilter = next.isSuperset(of: places) ? nil : next }
    }

    /// Above the side panel, or with nothing to chart: the lb/kg switch (weighted exercises) on the left, the place
    /// filter on the right. Over a chart the page scrolls with, they stand beside its readout.
    @ViewBuilder private var topRow: some View {
        if !basePoints.isEmpty {
            HStack(alignment: .top, spacing: 8) {
                unitSwitch
                Spacer(minLength: 0)
                if places.count > 1 { placeButton }
            }
            .background { MenuBackdrop(state: placeMenu) { placeMenu.open = nil } }
            .zIndex(1)
        }
    }

    private var unitSwitch: some View {
        ProgressUnitSwitch(unit: units) { model.setProgressUnit($0) }
    }

    private var placeButton: some View {
        PlaceFilter(places: places, shown: shownPlaces, symbol: model.symbol, filtered: placeFilter != nil, menu: placeMenu,
                    toggle: togglePlace)
    }

    /// Nil while a goal waits for the exercise to be switched back between time and reps.
    private var goal: Goal? { model.openGoal(key) }

    /// A goal just deleted, for Undo.
    private struct GoneGoal: Identifiable {
        let id = UUID()
        let key: String
        let goal: Goal
        let celebrated: Bool?
    }

    private func deleteGoal() {
        guard let old = model.goals.goals[key] else { return }
        withAnimation(Theme.motion(Theme.spring)) {
            goneGoal = GoneGoal(key: key, goal: old, celebrated: model.goals.celebrated[key])
            model.goals.remove(for: key)
        }
    }

    private var goalUndo: some View {
        ZStack(alignment: .bottom) {
            if let gone = goneGoal, gone.key == key, model.goals.goals[key] == nil {
                UndoBar(text: "Goal deleted", icon: "target", label: "Undo delete goal", id: gone.id, seconds: 10,
                        margin: screen.margin) {
                    withAnimation(Theme.motion(Theme.spring)) {
                        model.goals.bringBack(gone.goal, celebrated: gone.celebrated, for: gone.key)
                        goneGoal = nil
                    }
                } dismiss: { id in
                    if goneGoal?.id == id { withAnimation(Theme.motion(Theme.snappy)) { goneGoal = nil } }
                }
                .transition(Theme.grow(.bottom))
            }
        }
    }
    /// What the chart plots: the heaviest set of each session (reps, when there is no weight).
    private var displayedSeries: [ProgressPoint] { displayed(series) }
    /// The sessions with a weight, at their estimates and in the units shown. Never on a goal's measure: with one that
    /// takes the real set, the best estimated 1RM was the heaviest weight.
    private var displayedWeighed: [ProgressPoint] { displayed(weighed) }

    private func displayed(_ series: [ProgressPoint]) -> [ProgressPoint] {
        let scale = model.progressScale(for: key)
        guard model.progressUnit(key) != model.prefs.logUnit else { return series }
        return series.map {
            ProgressPoint(date: $0.date, oneRm: scale.shown($0.oneRm), best: scale.set($0.best),
                          setsText: $0.setsText, dayLabel: $0.dayLabel, sets: $0.sets.map(scale.set), place: $0.place,
                          assisted: $0.assisted, atEstimate: $0.atEstimate)
        }
    }

    /// On the chart. A goal in reps has no place among weights without a session at Max.
    private var displayedGoal: Goal? {
        guard var value = goal, value.repsOf == nil || value.repsOf == .max && points.contains(where: \.isMax) else { return nil }
        value.weight = model.progressScale(for: key).shown(value.weight)
        return value
    }

    /// The sessions with a weight, on the measure of a goal that is one.
    private var measured: [ProgressPoint] { goal.flatMap { $0.repsOf == nil ? goalPoints(weighed, $0) : nil } ?? weighed }
    /// The sessions `goal` goes by: with places turned off, those of the places shown.
    private func sessions(for goal: Goal) -> [ProgressPoint] {
        if placeFilter == nil { return allSessions(for: goal) }
        switch goal.repsOf {
        case nil: return weighed
        case .max: return points
        case .bodyweight: return reps.map(\.charted)
        case .time: return times
        }
    }
    /// The same whatever places are shown: what the next goal must be past.
    private func allSessions(for goal: Goal) -> [ProgressPoint] {
        switch goal.repsOf {
        case nil: return model.chart(for: key).goalLine.weighed
        case .max: return model.chart(for: key).goalLine.points
        case .bodyweight: return reps.map(\.charted)
        case .time: return times
        }
    }
    /// A goal can be set, or the one there is has sessions to go by.
    private var offersGoal: Bool {
        guard let goal else { return !times.isEmpty || !weighed.isEmpty || points.contains(where: \.isMax) || points.isEmpty && !reps.isEmpty }
        return !sessions(for: goal).isEmpty
    }
    /// The sessions charted. With a goal that takes the real set, the ones it goes by and those with the whole stack. An
    /// estimated goal goes by estimates: the line stays the heaviest set of each day.
    private var series: [ProgressPoint] {
        if estimates { return estimatedLine(charted: points, weighed: weighed) }
        guard let goal, goal.repsOf == nil, goal.mode == .actual || assisted else { return points }
        let full = points.filter(\.isMax)
        guard !full.isEmpty else { return measured }
        let days = Set(full.map(\.date))
        return (full + measured.filter { !days.contains($0.date) }).sorted { $0.date < $1.date }
    }

    private var assisted: Bool { isAssisted(key) && times.isEmpty }
    /// The line is of estimated maxes (Settings, Graph line). Help on an assisted lift has none.
    private var estimates: Bool { model.prefs.chartsEstimate && !isAssisted(key) }

    /// Where this exercise fell in that day's logged order: "3rd of 5". Nil when the day can't be found.
    private func orderText(on date: Date) -> String? {
        guard let entry = entryIndex(on: date), let workout = model.workout(entry: entry) else { return nil }
        let keys = workout.exercises.map { model.key($0.name) }
        guard let i = keys.firstIndex(of: key) else { return nil }
        let place = Self.ordinal.string(from: NSNumber(value: i + 1)) ?? "\(i + 1)"
        return "\(place) of \(keys.count)"
    }

    /// What was written on the workout of a point on the chart.
    private func dayNote(on date: Date) -> String? {
        entryIndex(on: date).flatMap { PeekDay.note($0, model) }
    }

    private static let ordinal: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .ordinal
        return f
    }()

    /// The session cards under the chart: only the ones inside the chosen period (3M: the last 3 months; All:
    /// every one).
    private var shownRecent: [RecentSession] {
        guard !points.isEmpty || !reps.isEmpty, period != .all else { return recent }
        let first = chartFirst
        // A period the log no longer offers shows as All on the chart, so it lists everything here too.
        guard availablePeriods(now: now, first: first).contains(period) else { return recent }
        // The same cut the chart makes, on the same dates, so every point charted has its card and no other.
        let start = periodStart(period, now: now, first: first)
        return recent.filter { session in model.entryDate(session.entryIndex).map { $0 >= start } ?? true }
    }

    /// The workout (log entry) a point on the chart came from.
    /// Matched by entry, the way the chart dates them, never by History's calendar date (see `AppModel.entries(on:)`).
    private func entryIndex(on date: Date) -> Int? {
        let sessions = Set(shownRecent.map(\.entryIndex))
        return model.entries(on: date).last { sessions.contains($0) }
    }

    /// The card of the session the chart is on, when it is in the list below.
    private var focusedEntry: Int? {
        guard let focus else { return nil }
        return entryIndex(on: focus)
    }

    /// A tap on the readout: glide down to that session's card. Opens it in History only when it has no card here.
    private func revealWorkout(on date: Date) {
        if let entry = entryIndex(on: date) {
            reveal = RevealRequest(entry: entry)
        } else {
            openWorkout(on: date)
        }
    }

    /// The session a point on the chart came from, opened in History with this exercise expanded.
    private func openWorkout(on date: Date) {
        let workouts = model.historyByDate[DayDate(date)] ?? []
        guard let workout = entryIndex(on: date).flatMap(model.workout(entry:))
                ?? workouts.last(where: { $0.exercises.contains { $0.key == key } }) ?? workouts.last else { return }
        let route = model.route
        // Over a workout the chart is a card: it closes as History slides in.
        route.progressExercise = nil
        route.showWorkout(workout, exercise: workout.exercises.first { $0.key == key }?.key)
    }
    /// A session card: that workout opened in History on its day, this exercise expanded.
    private func openWorkout(entry: Int) {
        guard let workout = model.workout(entry: entry) else { return }
        let route = model.route
        route.progressExercise = nil
        route.showWorkout(workout, exercise: workout.exercises.first { $0.key == key }?.key)
    }

    /// A turned iPhone: the chart on the left, the goal and sessions beside it (`sideLayout`).
    private var sideBySide: Bool { scrolls && screen.short && !points.isEmpty && times.isEmpty }

    /// The goal's steps and expected days, for the chart: the same as on its own graph.
    private var goalWay: (steps: GoalSteps, likely: ClosedRange<Date>?)? {
        guard let goal else { return nil }
        let standing = GoalStanding(goal, points: sessions(for: goal), now: now)
        return (standing.steps(scale: model.progressScale(for: key), units: units), model.prefs.goalLikely ? standing.likely : nil)
    }

    private func explorer(_ layout: ChartLayout, height: CGFloat) -> some View {
        let way = goalWay
        return TrendExplorer(name: name, units: units, line: chartLine, series: displayedSeries, goal: displayedGoal, way: way?.steps, likely: way?.likely, assisted: assisted,
                      first: chartFirst, now: now,
                      height: height, period: $period, focus: $focus,
                      open: { date in
                          // From full screen, back beside the sessions first, then on to the session's card.
                          if fullChart {
                              // The session's card opens when the full screen has actually closed, not on a guess.
                              revealAfterFullChart = date
                              fullChart = false
                          } else {
                              revealWorkout(on: date)
                          }
                      },
                      order: orderText, note: dayNote, layout: layout,
                      expand: { withAnimation(reduceMotion ? nil : Theme.spring) { fullChart.toggle() } })
    }

    /// Landscape: the chart fills the left 60% of the page at the full height; the goal, 1RM and the sessions
    /// scroll on the right. The corner button opens the chart full screen.
    private var sideLayout: some View {
        GeometryReader { geo in
            HStack(alignment: .top, spacing: Theme.section) {
                explorer(.side, height: geo.size.height)
                    .padding(.top, 4)
                    .frame(width: (geo.size.width - Theme.section) * 0.6)
                    .frame(maxHeight: .infinity)
                    .matchedTransitionSource(id: "chart", in: chartSpace)
                VStack(alignment: .leading, spacing: Theme.group) {
                    topRow
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(alignment: .leading, spacing: Theme.group) {
                                if model.showsOneRM(key) { oneRMSummary }
                                if offersGoal { goalSection }
                                recentTile(columns: 1)
                                if showsCombine { combineButton }
                            }
                            .padding(.top, 4)
                            .padding(.bottom, Theme.group)
                        }
                        .scrollIndicators(.visible, axes: .vertical)
                        .onChange(of: reveal) { _, request in
                            guard let request else { return }
                            withAnimation(reduceMotion ? nil : .smooth(duration: 0.45)) {
                                proxy.scrollTo(request.entry, anchor: .center)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, screen.margin)
            .padding(.bottom, 8)
        }
    }

    /// The chart alone, edge to edge. It zooms out of the chart beside the panel and back into it.
    private var fullScreenChart: some View {
        GeometryReader { geo in
            explorer(.full, height: geo.size.height)
                .padding(.horizontal, screen.margin)
                .padding(.top, 12)
                .padding(.bottom, 8)
        }
        .background(Theme.background)
        .statusBarHidden()
        .navigationTransition(.zoom(sourceID: "chart", in: chartSpace))
    }

    var body: some View {
        Group {
            if sideBySide {
                sideLayout
            } else if scrolls {
                GeometryReader { geo in
                    ScrollViewReader { proxy in
                        ScrollView {
                            sections(available: geo.size.height, width: geo.size.width)
                                .padding(.top, 8)
                                .background(alignment: .bottom) { if beside { ScrollEnd(shown: $ends) } }
                        }
                            .softBottom(beside, ended: ends)
                            // The app hides scroll bars; this list can run to hundreds of sessions, so its bar shows
                            // (hold it to drag through the list fast).
                            .scrollIndicators(.visible, axes: .vertical)
                            // As on Today. Left open out of sight above, the places took the first tap on a card below.
                            .onScrollPhaseChange { _, phase in
                                if phase.isScrolling, placeMenu.open != nil { placeMenu.open = nil }
                            }
                            .modifier(BackToTop(margin: screen.margin, reveal: reveal, proxy: proxy))
                    }
                }
            } else {
                sections(available: 0)
            }
        }
        .background(Theme.background)
        .pageTitle(name, blurs: !sideBySide, half: beside)
        // The list hides its bar and this page shows one. Said outright, the push brings the bar in with the
        // page; left automatic, it appeared after the slide and shoved the chart down (the "opens, then jumps").
        .toolbarVisibility(.visible, for: .navigationBar)
        .cardCover(isPresented: $showGoal, tall: true) {
            GoalSheet(key: key, name: name, points: weighed, charted: points, reps: reps, times: times, model: model, delete: deleteGoal)
                .environmentObject(model)
        }
        .overlay(alignment: .bottom) { goalUndo }
        // The goal that was being set when iOS closed the app.
        .task {
            guard !model.isSample, Unsaved.value(.goal, as: KeptGoal.self)?.key == key else { return }
            await Unsaved.settled()
            if !Task.isCancelled { showGoal = true }
        }
        .cardCover(isPresented: $showGroup, tall: true) {
            GroupSheet(name: name)
                .environmentObject(model)
        }
        .sensoryFeedback(.selection, trigger: reveal)
        .onAppear(perform: startCelebration)
        .fullScreenCover(isPresented: $fullChart, onDismiss: {
            if let date = revealAfterFullChart {
                revealAfterFullChart = nil
                revealWorkout(on: date)
            }
        }) { fullScreenChart }
        // Turned back to portrait: the full-screen chart zooms back into its place.
        .onChange(of: sideBySide) { _, side in if !side { fullChart = false } }
    }

    private func sections(available: CGFloat, width: CGFloat = 0) -> some View {
                // Two sessions side by side where both fit (the open Duo upright).
                let columns = width >= 620 && !typeSize.isAccessibilitySize ? 2 : 1
                let way = goalWay
                return VStack(alignment: .leading, spacing: screen.wide && available < 610 ? 16 : Theme.section) {
                    if points.isEmpty, times.isEmpty { topRow }
                    if !times.isEmpty {
                        // Counted by time: the longest set of each session.
                        TrendExplorer(name: name, units: "sec", line: "time", series: times, goal: goal, way: way?.steps, likely: way?.likely, assisted: false,
                                      first: chartFirst, now: now, height: chartHeight(available),
                                      period: $period, focus: $focus, open: revealWorkout, order: orderText, note: dayNote)
                        if offersGoal { goalSection }
                        recentTile(columns: columns)
                    } else if !points.isEmpty {
                        TrendExplorer(name: name, units: units, line: chartLine, series: displayedSeries, goal: displayedGoal, way: way?.steps, likely: way?.likely, assisted: assisted,
                                      first: chartFirst, now: now,
                                      height: chartHeight(available), period: $period, focus: $focus,
                                      open: revealWorkout, order: orderText, note: dayNote, unitSwitch: AnyView(unitSwitch),
                                      places: places.count > 1 ? AnyView(placeButton) : nil, placeMenu: placeMenu)
                            // The places drop over what is under the chart.
                            .zIndex(1)
                        if model.showsOneRM(key) { oneRMSummary }
                        if offersGoal { goalSection }
                        recentTile(columns: columns)
                    } else {
                        if !reps.isEmpty {
                            // Pull-ups, dips: no weight to chart, so the most reps in a set.
                            TrendExplorer(name: name, units: "", line: "reps", series: reps.map(\.charted),
                                          goal: goal?.repsOf == .bodyweight ? goal : nil,
                                          way: way?.steps, likely: way?.likely, assisted: false, first: chartFirst, now: now, height: chartHeight(available),
                                          period: $period, focus: $focus, open: revealWorkout, order: orderText,
                                          note: dayNote)
                            if offersGoal { goalSection }
                        }
                        recentTile(columns: columns)
                    }
                    // At the bottom: most people never need it.
                    if showsCombine { combineButton }
                }
                .padding(.horizontal, width < 560 ? Theme.margin : screen.margin)
                // Room for the Back to top button, which covered the end of Combine.
                .padding(.bottom, scrolls ? 76 : screen.margin)
    }

    /// At the bottom: most people never need it. Filled and outlined so it reads as a button.
    private var combineButton: some View {
        Button { showGroup = true } label: {
            Label("Combine other exercises into this", systemImage: "arrow.triangle.merge")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.text)
                .frame(maxWidth: .infinity, minHeight: Theme.secondHeight)
                .background(Theme.tile, in: Capsule())
                .overlay {
                    Capsule().strokeBorder(Theme.outline, lineWidth: 1)
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.press)
    }

    // MARK: Goal

    @ViewBuilder
    private var goalSection: some View {
        if let goal {
            let standing = GoalStanding(goal, points: sessions(for: goal), now: now)
            VStack(spacing: 0) {
                Button { showGoal = true } label: { goalCard(goal, standing) }
                    .buttonStyle(.press)
                    .accessibilityHint("Edit the goal")
                goalStep(goal, standing.status)
            }
            .background(Theme.tile, in: Theme.squircle)
            .unfolds(in: Theme.squircle)
            .transition(Theme.unfold)
        } else {
            Button { showGoal = true } label: { Label("Set a goal", systemImage: "target") }
                .buttonStyle(.second)
                .coachMark(.goal, radius: Theme.radiusSecond)
                // Under the goal's card, which folds up off it: growing over the card, its glass smeared the goal's words.
                .zIndex(-1)
                .transition(.asymmetric(insertion: Theme.transition(.identity), removal: Theme.grow()))
        }
    }

    /// What comes after a goal: the next one once it is reached, more time once its day has gone.
    @ViewBuilder
    private func goalStep(_ goal: Goal, _ status: GoalStatus) -> some View {
        switch status {
        case .reached:
            if let next = nextGoal(after: goal, allSessions(for: goal), scale: model.progressScale(for: key), units: units, now) {
                goalButtons { oneLine in
                    Button { setGoal(next) } label: {
                        Text("Next: \(goalWords(next)) by \(next.date.formatted(.dateTime.month(.abbreviated).day()))")
                            .font(.headline)
                            .fixedSize(horizontal: oneLine, vertical: false)
                    }
                    .buttonStyle(PrimaryButtonStyle(height: Theme.secondHeight, radius: Theme.radiusSecond)).felt()
                }
            }
        case .past:
            goalButtons { oneLine in
                Button {
                    var longer = goal
                    longer.date = Calendar.log.date(byAdding: .day, value: 28, to: Calendar.log.startOfDay(for: now)) ?? now
                    setGoal(longer)
                } label: {
                    Text("Four more weeks").font(.headline).fixedSize(horizontal: oneLine, vertical: false)
                }
                .buttonStyle(PrimaryButtonStyle(height: Theme.secondHeight, radius: Theme.radiusSecond)).felt()
                Button { showGoal = true } label: {
                    Text("Change goal").fixedSize(horizontal: oneLine, vertical: false)
                }
                    .buttonStyle(.second)
            }
        default:
            EmptyView()
        }
    }

    /// Side by side when each fits on one line; else one under the other (a small iPhone, large text).
    private func goalButtons<Buttons: View>(@ViewBuilder _ buttons: (_ oneLine: Bool) -> Buttons) -> some View {
        VStack(spacing: 16) {
            Divider()
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { buttons(true) }
                VStack(spacing: 8) { buttons(false) }
            }
        }
        .padding(.horizontal, Theme.inset).padding(.bottom, 16)
        .transition(Theme.unfold)
    }

    /// "305 \u{00D7} 3"; "10 reps, no help" for an assisted goal that asks for none.
    private func goalWords(_ goal: Goal) -> String {
        let set = model.progressScale(for: key).set(goal.set(assisted: assisted))
        return assisted && goal.weight <= 0 ? "\(set.repsPhrase), no help" : Format.short(set)
    }

    private func setGoal(_ goal: Goal) {
        withAnimation(reduceMotion ? nil : Theme.spring) { goals.set(goal, for: key) }
    }

    private func goalCard(_ goal: Goal, _ standing: GoalStanding) -> some View {
        let status = standing.status
        let goalSet = model.progressScale(for: key).set(goal.set(assisted: assisted))
        // An assisted goal of 0 has no weight to show.
        let noHelp = assisted && goal.weight <= 0 ? ", no help" : ""
        let reached = status == .reached
        let steps = standing.steps(scale: model.progressScale(for: key), units: units)
        return VStack(alignment: .leading, spacing: 14) {
            // Digits of one width: with their own, the words after a changed number were drawn twice as they moved.
            let asked = Text("Goal: \(Format.set(goalSet, units: units))\(noHelp)").monospacedDigit()
            // The day itself stands at the graph's end.
            let left = goalTimeLeft(goal, status)
            Group {
                if typeSize > .xLarge {
                    // Large text: side by side, the goal ended in dots.
                    VStack(alignment: .leading, spacing: 2) {
                        asked.fixedSize(horizontal: false, vertical: true)
                        if let left { Text(left).foregroundStyle(Theme.mid) }
                    }
                } else {
                    HStack(alignment: .firstTextBaseline) {
                        asked.lineLimit(1).minimumScaleFactor(0.7)
                        Spacer(minLength: 8)
                        if let left { Text(left).lineLimit(1).layoutPriority(1) }
                    }
                }
            }
            .font(.headline)

            VStack(alignment: .leading, spacing: 14) {
                GoalStairsChart(steps: steps, assisted: assisted, likely: model.prefs.goalLikely ? standing.likely : nil)

                // Reached: the line on top says the goal, and a lighter day since must not stand beside it.
                if !reached, let now = standing.nowWords(goal, scale: model.progressScale(for: key), units: units, assisted: assisted) {
                    Text(now)
                        .rolls(now)
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .transition(Theme.unfold)
                }
            }
            .animation(reduceMotion ? nil : Theme.spring, value: steps)

            goalStanding(status, steps)
        }
        // The same edge as the cards above and below it.
        .padding(.horizontal, Theme.inset).padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .contentShape(Rectangle())
        // One element: "Goal: 315 lb for 3 reps by Dec 31, on the bar. Reached."
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Goal: \(Format.set(goalSet, units: units))\(noHelp) by \(goal.date.formatted(.dateTime.month(.wide).day()))\(assisted ? ", assisted" : goal.repsOf != nil ? "" : goal.mode == .actual ? ", actual lift" : ", estimated")\(goalCurrentText(standing).map { ", now \($0)" } ?? ""). \(statusSentence(status))\(goalPace(status, steps).map { " \($0)." } ?? "")\(likelySentence(standing))")
    }

    /// How it is going, and what it takes each week: side by side when both fit on a line.
    private func goalStanding(_ status: GoalStatus, _ steps: GoalSteps) -> some View {
        let pace = goalPace(status, steps)
        let color = status == .reached ? Theme.text : Theme.mid
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                statusShort(status).foregroundStyle(color).fixedSize().rolls(statusSentence(status))
                Spacer(minLength: 0)
                if let pace { Text(pace).fixedSize().rolls(pace, alignment: .trailing).transition(Theme.grow(.trailing)) }
            }
            VStack(alignment: .leading, spacing: 4) {
                statusShort(status).foregroundStyle(color)
                    .fixedSize(horizontal: false, vertical: true)
                    .rolls(statusSentence(status))
                if let pace { Text(pace).rolls(pace).transition(Theme.unfold) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.subheadline.weight(.semibold))
        .monospacedDigit()
    }

    private func likelySentence(_ standing: GoalStanding) -> String {
        guard model.prefs.goalLikely, let likely = standing.likely else { return "" }
        return " \(GoalStairsDrawing.words(likely))."
    }

    /// "Needs 2 lb a week": what to add each week from now to be there on the goal's day.
    private func goalPace(_ status: GoalStatus, _ steps: GoalSteps) -> String? {
        // Within reach says what is left itself.
        if case .withinReach = status { return nil }
        guard status != .reached, let perWeek = steps.perWeek else { return nil }
        if let counts = goal?.repsOf { return "Needs \(GoalStanding.amount(perWeek: perWeek, counts))" }
        let amount = perWeek < 1 ? "under 1" : jsNumber(perWeek.rounded(.up))
        return "Needs \(amount) \(units) \(assisted ? "less " : "")a week"
    }

    /// "21 weeks left", "6 days left", "Last day". Nil once reached; the status says when the day has passed.
    private func goalTimeLeft(_ goal: Goal, _ status: GoalStatus) -> String? {
        if status == .reached { return nil }
        let calendar = Calendar.log
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: goal.date)).day ?? 0
        if days < 0 { return nil }
        if days == 0 { return "Last day" }
        if days < 14 { return "\(days) \(days == 1 ? "day" : "days") left" }
        return "\(days / 7) weeks left"
    }

    /// "205 lb × 3": the set the bar stands on (the latest session's best toward the goal), in the units shown. Nil
    /// before any session counts.
    private func goalCurrentText(_ standing: GoalStanding) -> String? {
        standing.latest.map { Format.set(model.progressScale(for: key).set($0.best), units: units) }
    }

    /// Pounds of the goal's own weight, not of the estimated max it is worth.
    private var goalShare: Double { assisted ? 1 : goal?.share ?? 1 }

    private func statusSentence(_ status: GoalStatus) -> String {
        switch status {
        case .reached: return "Reached."
        case .onPace: return "On pace."
        case .behind: return "Behind."
        case .past, .withinReach: return GoalStanding.words(status, share: goalShare, scale: model.progressScale(for: key), units: units, assisted: assisted, counts: goal?.repsOf)
        case .noTrend: return "Not enough data yet."
        }
    }

    @ViewBuilder
    private func statusShort(_ status: GoalStatus) -> some View {
        switch status {
        // What is needed stands beside it.
        case .behind: Text("Behind")
        case .reached:
            HStack(spacing: 10) {
                ReachedBadge(phase: badgePhase ?? 2, reduceMotion: reduceMotion)
                Text("Reached")
            }
        default:
            Text(GoalStanding.words(status, share: goalShare, scale: model.progressScale(for: key), units: units, assisted: assisted,
                                    counts: goal?.repsOf))
        }
    }

    // MARK: 1RM

    /// 1RM switch on: the best estimated 1RM of all time.
    @ViewBuilder
    private var oneRMSummary: some View {
        if let best = displayedWeighed.max(by: { $0.oneRm < $1.oneRm }) {
            oneRMTile("Best est. 1RM", "\(jsNumber(best.oneRm.rounded())) \(units)", best.date.dayAndYear)
        }
    }

    private func oneRMTile(_ title: String, _ value: String, _ date: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline.weight(.semibold))
            Text(value).font(.title2.bold()).fontDesign(.rounded).monospacedDigit()
                .contentTransition(.digits(value))
            Text(date).font(.footnote)
                .rolls(date)
        }
        .padding(.horizontal, Theme.inset)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.tile, in: Theme.squircle)
        .accessibilityElement(children: .combine)
    }

    // MARK: Recent

    @ViewBuilder
    private func recentTile(columns: Int) -> some View {
        // Worked out once, not once per card.
        let focused = focusedEntry
        let sessions = shownRecent
        // None in the period: the chart over it says so, and has the way out.
        if !sessions.isEmpty {
            VStack(alignment: .leading, spacing: Theme.group) {
                // By every workout, not the ones in the period: another period doesn't move the cards.
                if recent.contains(where: { model.recordIndex(entry: $0.entryIndex, key) != nil }) { orangeNote }
                if columns > 1 {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.group, alignment: .top), count: columns),
                              alignment: .leading, spacing: Theme.group) {
                        sessionCards(sessions, focused: focused)
                    }
                } else {
                    // One list on one card, a line between two days.
                    LazyVStack(alignment: .leading, spacing: 0) { sessionCards(sessions, focused: focused, list: true) }
                        .background(Theme.tile, in: Theme.squircle)
                }
            }
        }
    }

    /// What an orange set in the cards under it is (`recordStars`).
    private var orangeNote: some View {
        Text("\(Text("Orange").fontWeight(.semibold).foregroundStyle(Theme.finished)): a new personal best that day, by \(assisted ? "least help" : "weight and reps together")")
            .font(.subheadline)
            .foregroundStyle(Theme.mid)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.inset)
            .accessibilityIdentifier("progress.orangeNote")
    }

    /// `list`: rows on the card of the whole list. Side by side (iPad, an open Duo) each has its own.
    private func sessionCards(_ sessions: [RecentSession], focused: Int?, list: Bool = false) -> some View {
        ForEach(sessions, id: \.entryIndex) { session in
            // A tap slides to History on that session's day with the whole workout showing.
            Button { openWorkout(entry: session.entryIndex) } label: {
                SessionPills(title: session.dayLabel, detail: SetTable.detail(day: session.day, tags: session.tags),
                             warmups: session.warmups.map(model.progressScale(for: key).set),
                             sets: session.sets.map(model.progressScale(for: key).set), units: units,
                             best: model.recordIndex(entry: session.entryIndex, key),
                             rpes: model.prefs.rpeOn ? model.rpes(entry: session.entryIndex, key) : [],
                             showsOneRM: model.showsOneRM(key), note: session.note,
                             setNotes: session.setNotes.map {
                                 RecentSession.SetNote(set: model.progressScale(for: key).set($0.set), note: $0.note)
                             })
                .padding(.horizontal, Theme.inset)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .top) {
                    if list, session.entryIndex != sessions.first?.entryIndex { Divider().padding(.leading, Theme.inset) }
                }
                .background { if !list { Theme.squircle.fill(Theme.tile) } }
                // Kilograms can take a line more: the pills on it hung out of the card until it had grown.
                // A row of the list has straight ends: rounded, they cut the line between two days short.
                .clipShape(list ? AnyShape(Rectangle()) : AnyShape(Theme.squircle))
                // The session the chart is stopped on: outlined where it is, nothing moves.
                .overlay {
                    if focused == session.entryIndex {
                        Theme.squircle.strokeBorder(Theme.accent, lineWidth: 2.5)
                            .transition(Theme.change)
                    }
                }
                .animation(reduceMotion ? nil : Theme.snappy, value: focused == session.entryIndex)
                .contentShape(Theme.squircle)
            }
            .buttonStyle(FluidButtonStyle(haptic: false, light: list ? .over(AnyShape(Rectangle())) : .tile(AnyShape(Theme.squircle))))
            .accessibilityHint("Opens this workout in History")
            .accessibilityIdentifier("progress.session")
            .id(session.entryIndex)
        }
    }

    // MARK: Celebration

    /// When the goal has just been reached and not celebrated before: the ring draws, the disc fills, the check
    /// draws, with the finish reward's haptics.
    private func startCelebration() {
        guard let goal, goalStatus(goal, goalPoints(sessions(for: goal), goal), now) == .reached,
              model.goals.celebrated[key] != true else { return }
        badgePhase = 0
        model.goals.markCelebrated(key)
        if model.logProblem == nil, !model.doc.entries.isEmpty {
            model.goals.recordReached(model.doc, model.settings, now)
        }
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
    let easier: Set<Date>
    let full: MaxScale?
    /// What a point says: its set, or its estimate.
    let read: (ProgressPoint) -> String
    /// What the chart shows, in a sentence.
    let summary: String

    func makeChartDescriptor() -> AXChartDescriptor {
        let values = points.map { $0.load(full) }
        let lo = values.min() ?? 0
        let hi = max(values.max() ?? 1, lo + 1)
        // One name each: March 5 of two years, or two workouts on a day, were one place on the graph.
        var times: [String: Int] = [:]
        let days = points.map { point -> String in
            let day = point.date.dayAndYear
            times[day, default: 0] += 1
            return times[day] == 1 ? day : "\(day), \(times[day] ?? 1)"
        }
        let x = AXCategoricalDataAxisDescriptor(title: "Workout", categoryOrder: days)
        let y = AXNumericDataAxisDescriptor(title: "\(points.contains(where: \.atEstimate) ? "Estimated max" : "Best set") (\(units.isEmpty ? "reps" : units))", range: lo...hi, gridlinePositions: []) {
            if let full, $0 >= full.base { return "Max" }
            return "\(jsNumber(abs($0.rounded()))) \(units.isEmpty ? "reps" : units)"
        }
        let series = AXDataSeriesDescriptor(name: name, isContinuous: true, dataPoints: zip(days, points).map { day, point in
            AXDataPoint(x: day, y: point.load(full), label: read(point) + (easier.contains(point.date) ? ", easier day" : ""))
        })
        return AXChartDescriptor(title: "\(name) best set", summary: summary, xAxis: x, yAxis: y,
                                 additionalAxes: [], series: [series])
    }
}

/// The green ring, disc and check of a reached goal, small. `phase` as in the finish reward: 1 ring draws,
/// 2 disc fills and check draws.
private struct ReachedBadge: View {
    let phase: Int
    let reduceMotion: Bool

    private func motion(_ animation: Animation) -> Animation {
        reduceMotion ? Theme.fade : animation
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(Theme.success)
                .grown(phase >= 2)
                .animation(motion(.spring(duration: 0.55, bounce: 0.45)), value: phase)
            Circle()
                .trim(from: 0, to: phase >= 1 ? 1 : 0)
                .stroke(Theme.success, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .padding(1.25)
                .animation(motion(.easeInOut(duration: 0.5)), value: phase)
            GoalCheckmark()
                .trim(from: 0, to: phase >= 2 ? 1 : 0)
                .stroke(Theme.onText, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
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


/// Past the chart: a button that glides back up to it. Also the glide down to a session's card. Its state is its own:
/// kept by the page, the button leaving half way up laid the whole page out again, in a spring, under the glide.
private struct BackToTop: ViewModifier {
    let margin: CGFloat
    let reveal: RevealRequest?
    let proxy: ScrollViewProxy
    @State private var position = ScrollPosition()
    /// Scrolled well past the chart. Read by the button only.
    @State private var place = PagePlace()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top > max(320, geometry.containerSize.height * 0.6)
            } action: { _, far in
                withAnimation(reduceMotion ? nil : Theme.spring) { place.compact = far }
            }
            .overlay(alignment: .bottomTrailing) {
                BackToTopButton(place: place, margin: margin) {
                    // To the edge, not to a view at the top: that one's place was worked out at the tap, and the cards
                    // change their guessed heights on the way up.
                    withAnimation(reduceMotion ? nil : .smooth(duration: 0.5)) { position.scrollTo(edge: .top) }
                }
            }
            .onChange(of: reveal) { _, request in
                guard let request else { return }
                // Lets go of the top edge, which would hold the page there.
                position = ScrollPosition()
                withAnimation(reduceMotion ? nil : .smooth(duration: 0.45)) {
                    proxy.scrollTo(request.entry, anchor: .center)
                }
            }
    }
}

private struct BackToTopButton: View {
    let place: PagePlace
    let margin: CGFloat
    let glide: () -> Void

    var body: some View {
        ZStack {
            if place.compact {
                Button(action: glide) {
                    Image(systemName: "arrow.up")
                        .font(.body.weight(.bold))
                        .frame(width: 20)
                }
                .buttonStyle(GlassCapsuleStyle(height: 52))
                .padding(.trailing, margin)
                .padding(.bottom, 12)
                .accessibilityLabel("Back to top")
                .transition(Theme.grow(.bottomTrailing))
            }
        }
    }
}

/// A finger held still on the chart: up or down zooms from here, or is zooming around a session.
private enum HoldZoom {
    case ready(from: CGPoint)
    case zooming(on: Date)
}

/// Drag state stays local to the graph. Scrubbing never reloads exercise history or goal cards.
private struct TrendExplorer: View {
    let name: String
    let units: String
    /// Which line this is (unit and places): with a change the new line takes over from the old one.
    let line: String
    let series: [ProgressPoint]
    let goal: Goal?
    /// The way to it, as its own graph has it: the steps still to do, and the days it would be reached at this pace.
    var way: GoalSteps? = nil
    var likely: ClosedRange<Date>? = nil
    let assisted: Bool
    let first: Date?
    let now: Date
    let height: CGFloat
    @Binding var period: ProgressPeriod
    /// The session under the finger or stopped on (nil on the default reading), for the outline on its card.
    @Binding var focus: Date?
    /// A tap on the readout of a stopped point: goes to that session.
    var open: ((Date) -> Void)? = nil
    /// Where the exercise fell in that day's order ("3rd of 5"), shown while a past point is under the finger, or left on
    /// with nothing gained since.
    var order: ((Date) -> String?)? = nil
    /// The note of that day's workout, beside a point left on.
    var note: ((Date) -> String?)? = nil
    /// Portrait (`height` tall), beside a side panel, or full screen (see `ChartLayout`).
    var layout: ChartLayout = .regular
    /// The full-screen button in the chart's corner (landscape only): opens or closes the full-screen chart.
    var expand: (() -> Void)? = nil
    /// Beside the readout: lb or kg, and the places shown. Nil where a panel beside the chart has them.
    var unitSwitch: AnyView? = nil
    var places: AnyView? = nil
    var placeMenu: MenuState<Bool>? = nil
    /// Room at the right of the plot for its weights, so the line never runs through them: it starts at the page's edge, as
    /// everything else on the page does (Apple's Health and Stocks).
    @ScaledMetric(relativeTo: .caption2) private var scaledTrail: CGFloat = 28
    private var trail: CGFloat { min(scaledTrail, 44) }
    /// Room under the plot for the days.
    @ScaledMetric(relativeTo: .caption2) private var scaledFoot: CGFloat = 20
    private var foot: CGFloat { min(scaledFoot, 34) }
    @State private var inspection: Double?
    /// The point the finger last let go on. It stays shown (and opens its workout on a tap) until Today, or until
    /// the chart leaves the screen.
    @State private var pinned: Date?
    @State private var scale: PeriodScale?
    /// Zoomed in: the stretch of time shown instead of the whole period. Nil: the period.
    @State private var zoom: ZoomWindow?
    /// The same while fingers move or zoom it, until they lift. Never read here, only by what moves (`LiveWindow`).
    @State private var live = LiveWindow()
    /// What a finger held still can do or does (nil: it reads the line).
    @State private var holdZoom: HoldZoom?
    /// How far down a finger that zooms was the last time it moved.
    @State private var zoomY: CGFloat = 0
    /// Where the finger is, where it stopped, and the timer that lets it zoom if it stays there.
    @State private var finger: CGPoint?
    @State private var holdAnchor: CGPoint?
    @State private var holdTimer: Task<Void, Never>?
    @State private var zoomTick = 0
    /// Two fingers: the stretch shown when they came down, and where between them (0 left, 1 right) they did.
    @State private var pinchBase: ClosedRange<Date>?
    @State private var pinchFraction = 0.5
    /// How far the fingers have spread (1: not at all), and how far they have slid sideways, as a fraction of the
    /// chart's width. Both count at once, as on a map: a touch used to be one or the other, and nearly every slide was
    /// taken for a pinch (Henry, 2026-12-27).
    @State private var pinchScale: CGFloat = 1
    @State private var panShift = 0.0
    /// The stretch shown last changed by a zoom: it glides with the spot zoomed into standing still.
    @State private var zoomGlides = false
    /// Which of the two-finger gestures are still running; the touch ends when neither is.
    @State private var magnifying = false
    @State private var panning = false
    /// This touch pinched, so lifting the last finger neither leaves a point nor zooms.
    @State private var pinched = false
    /// One finger is on the chart as the dot.
    @State private var scrubbing = false
    /// What each zoom in (swipe or pinch) came from, so the zoom-out button steps back one level per tap.
    @State private var zoomTrail: [ZoomWindow?] = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Where the sessions with the whole stack stand: from the whole line, so a period never moves them.
    private var full: MaxScale? { series.maxScale }

    /// The line is of estimated maxes (Settings), not of the heaviest sets.
    private var estimated: Bool { series.contains(where: \.atEstimate) }

    /// Where the goal stands on this line.
    private func goalLoad(_ goal: Goal, _ full: MaxScale?) -> Double {
        estimated && goal.repsOf == nil ? goal.oneRm.rounded() : goal.load(assisted: assisted, full)
    }

    /// "225 lb for 3 reps", or "243 lb est. max" on a line of estimates.
    private func reading(_ point: ProgressPoint) -> String {
        point.atEstimate ? "\(jsNumber(point.load)) \(units) est. max" : Format.set(point.best, units: units)
    }

    /// The goal's day, while the way there is ahead. A goal that is reached only keeps its own line, as on its graph.
    private var target: Date? { goal.flatMap { $0.date > now && way?.stops.last?.done != true ? $0.date : nil } }

    /// The steps from the line's last session to the goal, on this chart's scale.
    private func stairs(from last: ProgressPoint?, _ full: MaxScale?) -> [GoalStair] {
        guard let goal, let way, let last, target != nil else { return [] }
        let top = goalLoad(goal, full)
        return goalStairs(way, from: GoalStair(date: last.date, load: last.load(full)), to: top) { value in
            if goal.repsOf == .max { return full?.load(value) ?? value }
            // At the same reps an estimate goes up evenly with the weight.
            return estimated && goal.repsOf == nil && way.goal > 0 ? value * top / way.goal : value
        }
    }

    var body: some View {
        // The kept scale only while it is this line's: with another place or goal the old one drew a frame of its dates.
        let last = series.last?.date
        let timeline = scale.flatMap { $0.first == first && $0.last == last ? $0 : nil }
            ?? PeriodScale(now: now, first: first, last: last)
        let stops = timeline.stops
        // A period the log no longer offers (the stops follow how long the log runs) shows as All.
        let current = stops.contains { $0.period == period } ? period : .all
        let raw = stops.first(where: { $0.period == current })?.position ?? 1
        let periodStart = timeline.start(at: raw)
        let wholeLog = current == .all && first != nil && zoom == nil
        // All ends at the last session charted: a lift not done for months left the rest of the chart empty.
        // At the pace it goes the goal can come after its day: those days are on the chart too.
        let goalDays = target.map { max($0, likely?.upperBound ?? $0) }
        let periodEnd = goalDays ?? timeline.end(at: raw)
        // Zoomed in: only that stretch of time; else the whole period.
        let start = zoom?.start ?? periodStart
        let end = zoom?.end ?? periodEnd
        let duration = max(86400, end.timeIntervalSince(start))
        let inPeriod = periodStart...max(periodStart, periodEnd)
        // As far as zooming and moving go: every session charted, up to today or the goal, whatever the period.
        let earliest = min(timeline.start(at: 1), periodStart)
        let whole = earliest...max(earliest, goalDays ?? now, last ?? now)
        // The line passes by easier days; they are dots of their own.
        let easier = easierDays(series)
        let easy = Set(zip(series, easier).filter(\.1).map(\.0.date))
        let steady = series.filter { !easy.contains($0.date) }
        // A second to spare: the day zoomed around can sit right on an edge, and rounding must not drop it.
        let visible = series.filter { $0.date >= start - 1 && (zoom == nil || $0.date <= end + 1) }
        // Done once, and nothing to aim for yet: the first point and where the next one goes, in place of a chart of one day.
        let alone = series.count == 1 && goal == nil && zoom == nil && visible.count == 1
        let nearest: (Double) -> ProgressPoint? = { fraction in
            let date = start.addingTimeInterval(fraction * duration)
            return visible.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
        }
        // The goal sits at the right end of the line, when that is in view: the finger is on it when it is nearer
        // the goal's date than any session's.
        let goalEnd = target.flatMap { end >= $0 - 1 ? $0 : nil }
        let isGoal: (Double) -> Bool = { fraction in
            guard let goalEnd else { return false }
            let date = start.addingTimeInterval(fraction * duration)
            let toGoal = abs(goalEnd.timeIntervalSince(date))
            return nearest(fraction).map { toGoal < abs($0.date.timeIntervalSince(date)) } ?? true
        }
        let onGoal = inspection.map(isGoal) ?? false
        let held = inspection == nil ? pinned.flatMap { date in visible.last { $0.date == date } } : nil
        let shown: ProgressPoint? = onGoal ? nil : inspection.flatMap(nearest) ?? held
            ?? visible.last { !easy.contains($0.date) } ?? visible.last
        let focusDate = inspection != nil || held != nil ? shown?.date : nil
        let readout: String = onGoal ? goalText : shown.map(reading)
            ?? unmetReps.map { "No sets of \($0) reps yet" } ?? "No sets in this period"
        let dateText = alone ? fullDate(series[0].date) : zoom != nil ? fullDate(start) : wholeLog ? fullDate(start) : formatted(start)
        let endText = alone ? "Next time" : Calendar.log.isDate(end, inSameDayAs: now) ? "Today" : zoom != nil ? fullDate(end) : formatted(target ?? end)
        // The usual range: its dotted edges are always on the chart (Henry, 2027-01-02), until it shows too long a time to tell
        // them from the line (`usualStrength`). Under a finger, the word for a day over it. None for one under it: the edges
        // show that, and nobody needs to be told.
        let usual = usualRanges(series, easier: easier)
        let aboveUsual = inspection != nil && !onGoal && zip(series, usual).contains { point, range in
            point.date == focusDate && range.map { point.load > $0.high } == true
        }
        let place: String? = aboveUsual ? "Above usual" : focusDate.flatMap { easy.contains($0) ? "Easier day" : order?($0) }
        let written = held.flatMap { note?($0.date) }
        let detail: String = held.map(heldDetail) ?? subtitle(visible, line: visible.filter { !easy.contains($0.date) }, shown: shown)
        let records = recordMarks(series)
        // Beside a day left on: how much further it has gone since; when it hasn't, that it was the heaviest yet, or
        // where in that day it was.
        let gain = held.flatMap { easy.contains($0.date) ? nil : gainText($0) ?? recordText($0, records) }
        let readoutSubtitle: String = onGoal ? goalSubtitle : [detail, gain ?? place].compactMap { $0 }.joined(separator: " \u{00B7} ")
        // All, down to the day, for VoiceOver: "2 years, 3 months, 5 days". Nothing for a single day.
        let span: String? = !wholeLog ? nil : first.flatMap { first in
            let last = last ?? now
            return alone || Calendar.log.isDate(first, inSameDayAs: last) ? nil : spanText(from: first, to: last)
        }
        let regular = layout == .regular
        let spoken = "\(readout). \(Format.spokenChange(readoutSubtitle))"
        // At accessibility sizes the readout has a row of its own: beside the buttons its second line ended in dots.
        let large = regular && typeSize.isAccessibilitySize
        let top = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
        return VStack(alignment: .leading, spacing: regular ? 14 : 8) {
            top {
                Button {
                    if let held { open?(held.date) }
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        // Both keep their line's height when they shrink beside a button, or the chart under them moves.
                        ZStack(alignment: .leading) {
                            Text("0").font(Theme.number(regular ? 40 : 30)).hidden()
                            Text(readout)
                                .font(Theme.number(regular ? 40 : 30)).monospacedDigit()
                                .contentTransition(.digits(readout))
                                .lineLimit(1).minimumScaleFactor(0.46)
                                .foregroundStyle(held == nil && !onGoal ? Theme.text : Theme.accentInk)
                                // Another unit takes over from the old one: rolling its digits, the longer number ran over "lb" and
                                // the words after it jumped aside.
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .changes(with: units)
                        }
                        ZStack(alignment: .leading) {
                            Text("0").font(regular ? .headline : .subheadline.weight(.semibold)).hidden()
                            subtitleWords(readoutSubtitle, detail: detail, gain: gain)
                                // Both lines' room is kept, so the chart stays put when one is enough.
                                .lineLimit(large ? 2 : 1, reservesSpace: large).minimumScaleFactor(0.5)
                                .rolls(readoutSubtitle)
                                // While fingers move the chart, the days it shows, as over a chart in Apple's Health.
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .modifier(LiveDates(live: live, whole: whole, now: now))
                                .font(regular ? .headline : .subheadline.weight(.semibold))
                                .foregroundStyle(Theme.text)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.press)
                .accessibilityLabel(spoken)
                .accessibilityHint(held == nil ? "" : "Opens this workout")
                // Under a finger the words keep up with it; any other change (Today, a period, lb or kg) moves them. Inside
                // the animations: outside them it was overruled, and a slide piled up a change for every new date.
                .transaction { if inspection != nil || live.pull != nil || handZooms { $0.animation = nil } }
                .animation(reduceMotion ? nil : Theme.snappy, value: readout)
                .animation(reduceMotion ? nil : Theme.snappy, value: readoutSubtitle)
                // Full screen has the width for the periods beside the readout.
                if layout == .full, stops.count > 1 {
                    PeriodPills(stops: stops, selected: zoom == nil ? current : nil, onPick: pick)
                }
                if let expand {
                    Button(action: expand) {
                        Image(systemName: layout == .full ? "arrow.down.right.and.arrow.up.left"
                                                          : "arrow.up.left.and.arrow.down.right")
                            .font(.body.weight(.semibold))
                    }
                    .buttonStyle(GlassCircleStyle())
                    .accessibilityLabel(layout == .full ? "Close full screen" : "Full screen")
                }
                // One button at a time, so the row is never taller than the readout and the chart under it stays put.
                // Zoomed in on days gone by, the way back is out first, then to today.
                // lb and kg give their place to it, or the readout would shrink.
                ZStack(alignment: .topTrailing) {
                    if let unitSwitch, held == nil, zoom == nil {
                        unitSwitch.transition(Theme.grow(.trailing))
                    }
                    if held != nil, zoom == nil {
                        Button("Today") { withAnimation(Theme.snappy) { pinned = nil } }
                            .buttonStyle(GlassCapsuleStyle(height: Theme.tap))
                            .transition(Theme.grow(.trailing))
                    }
                    if zoom != nil {
                        Button { stepOut(inPeriod) } label: {
                            Image(systemName: "minus.magnifyingglass").font(.body.weight(.semibold))
                        }
                        .buttonStyle(GlassCapsuleStyle(height: Theme.tap))
                        .accessibilityLabel("Zoom out")
                        .transition(Theme.grow(.trailing))
                    }
                }
                if let places { places }
            }
            .background { if let placeMenu { MenuBackdrop(state: placeMenu) { placeMenu.open = nil } } }
            .zIndex(1)
            .animation(Theme.snappy, value: held == nil)
            .animation(Theme.snappy, value: zoom == nil)
            .coachMark(.readout, radius: 24)
            VStack(spacing: 0) {
                // Another unit or place is another line: it takes over from the old one from left to right (a canvas
                // can't bend between them).
                ZStack {
                    LivePlot(live: live, window: start...max(start, end), whole: whole, lineEnd: steady.last?.date,
                             plot: TrendPlot(series: series, easier: easier, full: full, endTime: 0, logDuration: 0, duration: 0,
                                             holdsSpot: zoomGlides, goalShown: 0, goalTime: target,
                                             goalLoad: goal.map { goalLoad($0, full) } ?? steady.last?.load(full) ?? 0,
                                             inspecting: inspection != nil || held != nil, selected: shown?.date,
                                             goalSelected: onGoal, trail: trail, foot: foot, note: written,
                                             usual: usual, stairs: stairs(from: steady.last, full),
                                             likely: target == nil ? nil : likely, goalLine: goal == nil ? 0 : 1,
                                             goalName: goal.map(goalName) ?? ""))
                        .id(line)
                        .transition(Theme.change)
                        .opacity(alone ? 0 : 1)
                        // The days and weights stand in room that stops growing here (`foot`, `trail`).
                        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                    if alone {
                        // No days to mark with a single workout: its own, and the next.
                        VStack(spacing: 0) {
                            FirstPointPlot()
                            HStack(spacing: 8) {
                                Text(dateText)
                                Spacer(minLength: 4)
                                Text(endText)
                            }
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Theme.mid)
                            .lineLimit(1).minimumScaleFactor(0.7)
                            .frame(height: foot, alignment: .bottom)
                        }
                        .transition(Theme.change)
                    }
                }
                    .frame(minHeight: (regular ? height - 28 : 120) + foot, maxHeight: regular ? height - 28 + foot : .infinity)
                    .transaction { if handZooms { $0.animation = nil } }
                    .overlay {
                        GeometryReader { geo in
                            chartGestures(width: geo.size.width, window: start...max(start, end), bounds: whole, inPeriod: inPeriod, newest: steady.last?.date,
                                          nearest: nearest, isGoal: isGoal)
                        }
                        .allowsHitTesting(!alone)
                    }
                    .reservesHorizontalDrag(!alone)
                    .coachMark(.plot)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(name), \(visible.count) \(visible.count == 1 ? "workout" : "workouts"), \(dateText)" + (alone ? "" : " to \(endText)") + (span.map { ", \($0)" } ?? "") + (written.map { ". Note: \($0)" } ?? ""))
                    .accessibilityChartDescriptor(OneRMChartDescriptor(name: name, units: units, points: visible, easier: easy, full: full, read: reading, summary: spoken))
                    // Nothing in this period, but there is before it. Outside the chart's one element, so VoiceOver reaches the button.
                    .overlay {
                        ZStack {
                            if visible.isEmpty, !series.isEmpty {
                                Button("Show all") { withAnimation(reduceMotion ? nil : Theme.snappy) { pick(.all) } }
                                    .buttonStyle(.glassCapsule)
                                    .transition(Theme.grow())
                            }
                        }
                        .animation(reduceMotion ? nil : Theme.snappy, value: visible.isEmpty)
                    }
            }
            if stops.count > 1 {
                VStack(spacing: 10) {
                    HistoryStrip(line: steady.map { StripPoint(date: $0.date, load: $0.load(full)) },
                                 goal: target.flatMap { date in goal.map { StripPoint(date: date, load: goalLoad($0, full)) } },
                                 whole: whole, window: start...max(start, end), live: live,
                                 pulled: { fingers, strip in pull(fingers, on: strip, from: start...max(start, end)) },
                                 ended: {
                                     let held = live.pull != nil
                                     live.letGo()
                                     guard held else { return }
                                     lift(within: whole, inPeriod: inPeriod)
                                     Walkthrough.shared.note(.changedPeriod)
                                 },
                                 moved: { time in moveWindow(start...max(start, end), by: time, within: whole, inPeriod: inPeriod) })
                    // Full screen has the periods beside the readout.
                    if layout != .full {
                        PeriodPills(stops: stops, selected: zoom == nil ? current : nil, fills: regular, onPick: pick)
                            .frame(maxWidth: .infinity)
                    }
                }
                .coachMark(.period)
                .transition(Theme.unfold)
            }
            // Where the question comes up: under the lines themselves. Beside or full screen there is no room for it.
            if regular, usual.contains(where: { $0 != nil }) { UsualRangeKey() }
        }
        .frame(maxHeight: regular ? nil : .infinity, alignment: .top)
        .sensoryFeedback(.selection, trigger: inspection == nil ? nil : onGoal ? goalEnd : shown?.date) { old, new in
            // Not together with the hold's own tap.
            new != nil && (old != nil || holdZoom == nil)
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: zoomTick)
        .onAppear { scale = timeline }
        // Back on the chart after leaving it: today again, the whole period.
        .onDisappear {
            pinned = nil
            zoom = nil
            live.shown = nil
            live.letGo()
            zoomTrail.removeAll()
            endHold()
        }
        .onChange(of: focusDate, initial: true) { _, date in focus = date }
        // A new period shows the whole of it.
        .onChange(of: period) { _, _ in
            zoomOut()
            Walkthrough.shared.note(.changedPeriod)
            // The numbers over the chart change with it, away from the button.
            Spoken.say(spoken)
        }
        .onChange(of: [first, last]) { _, _ in scale = PeriodScale(now: now, first: first, last: last) }
        .onChange(of: DayDate(now)) { _, _ in scale = PeriodScale(now: now, first: first, last: series.last?.date) }
    }

    /// An actual-lift goal's reps when no set in the log has that many: the line is empty in every period then, and
    /// "Choose a longer period" would send you looking for nothing.
    private var unmetReps: Int? {
        guard let goal, goal.mode == .actual || assisted, series.isEmpty else { return nil }
        return goal.reps
    }

    /// At the end of the goal's line: its weight, or its reps ("\u{00D7} 12" over the whole stack).
    private func goalName(_ goal: Goal) -> String {
        if goal.repsOf == .max { return "\u{00D7} \(goal.reps)" }
        return jsNumber(abs(goalLoad(goal, full)))
    }

    /// The readout with the finger on the goal: "225 lb × 3", and under it "Goal · by Mar 31".
    private var goalText: String {
        guard let goal else { return "" }
        return Format.set(goal.set(assisted: assisted), units: units)
    }

    private var goalSubtitle: String {
        guard let goal else { return "Goal" }
        return "Goal \u{00B7} by \(fullDate(goal.date))"
    }

    private func fullDate(_ date: Date) -> String {
        date.formatted(.dateTime.month(.abbreviated).day().year())
    }

    // MARK: Hold, then swipe to zoom

    /// How long a finger that was sliding stays still before it can zoom. One that came down and stayed can at once: the
    /// chart only takes it after a rest.
    static let holdDelay = 0.5

    /// One finger on the chart: whether it zooms (true) or reads the line. Held still it taps once; from there up zooms in
    /// around `day`, the session under it, down zooms back out, and sideways goes on reading. A finger that started to
    /// zoom zooms until it lifts.
    private func holdZooms(at location: CGPoint, landed: Bool, on day: Date?, window: ClosedRange<Date>, bounds: ClosedRange<Date>) -> Bool {
        finger = location
        switch holdZoom {
        case let .zooming(day):
            zoomBy(location.y - zoomY, on: day, y: location.y, window: window, bounds: bounds)
            return true
        case let .ready(from):
            let dx = abs(location.x - from.x), dy = abs(location.y - from.y)
            if let day, dy > 10, dy > dx * 1.2 {
                zoomTrail.append(zoom)
                // From here, not from where it was held: the chart doesn't jump by those first points.
                zoomY = location.y
                holdZoom = .zooming(on: day)
                inspection = day.timeIntervalSince(window.lowerBound) / max(1, window.upperBound.timeIntervalSince(window.lowerBound))
                return true
            }
            guard dx > 10 else { return false }
            holdZoom = nil
        case nil:
            if landed { holdReady(day, bounds) }
            if holdZoom != nil { return false }
            if let holdAnchor, hypot(holdAnchor.x - location.x, holdAnchor.y - location.y) < 6 { return false }
        }
        holdAnchor = location
        holdTimer?.cancel()
        holdTimer = Task { @MainActor in
            try? await Task.sleep(for: .seconds(Self.holdDelay))
            guard !Task.isCancelled else { return }
            holdReady(day, bounds)
        }
        return false
    }

    /// The tap that says up and down zoom now. None where nothing could: no session, or a line as short as the closest zoom.
    private func holdReady(_ day: Date?, _ bounds: ClosedRange<Date>) {
        guard day != nil, let finger, bounds.upperBound.timeIntervalSince(bounds.lowerBound) * 0.9 > closestZoom else { return }
        holdZoom = .ready(from: finger)
        zoomTick += 1
    }

    /// The finger went `dy` down (up: negative) while it zooms: the stretch shown follows it, `day` staying where it is.
    private func zoomBy(_ dy: CGFloat, on day: Date, y: CGFloat, window: ClosedRange<Date>, bounds: ClosedRange<Date>) {
        // Less than this is left to add up.
        guard abs(dy) >= 0.5 else { return }
        zoomY = y
        // What is shown now, not when the page was last drawn. The dot stays on `day`, which the page still reads from
        // the stretch shown when the finger came down.
        let window = live.shown ?? window
        let shown = window.upperBound.timeIntervalSince(window.lowerBound)
        show(zoomedWindow(window, to: swipedSpan(shown, by: Double(dy)),
                          at: day.timeIntervalSince(window.lowerBound) / max(1, shown), within: bounds), from: window)
    }

    /// The finger lifted: the session it zoomed around stays shown, and nearly the whole period goes back to all of it.
    /// False when it didn't zoom.
    private func endHoldZoom(bounds: ClosedRange<Date>, inPeriod: ClosedRange<Date>, newest: Date?, cancelled: Bool) -> Bool {
        guard case let .zooming(day) = holdZoom else { return false }
        holdZoom = nil
        if !cancelled { pinned = day == newest ? nil : day }
        lift(within: bounds, inPeriod: inPeriod)
        if zoom != nil { Walkthrough.shared.note(.zoomedChart) }
        return true
    }

    private func endHold() {
        holdTimer?.cancel()
        holdTimer = nil
        holdAnchor = nil
        finger = nil
        holdZoom = nil
    }

    /// Fingers are zooming or moving the chart right now: it is under them, with no animation of its own.
    private var handZooms: Bool {
        if case .zooming = holdZoom { return true }
        return pinchBase != nil
    }

    /// `from`: what the chart showed when they came down.
    private func show(_ next: ClosedRange<Date>, from: ClosedRange<Date>, onStrip: Bool = false) {
        guard live.shown != next else { return }
        var glide = live.shown == nil ? ZoomGlide(from) : live.glide ?? ZoomGlide(from)
        glide.move(to: next, at: CACurrentMediaTime())
        live.glide = glide
        var move = Transaction(animation: nil)
        move.chartHand = ChartHand(glides: onStrip || glide.widened, glide: glide)
        withTransaction(move) { live.shown = next }
        live.looksAgain { change in
            // Stopped: from here at the pace of a chart at rest.
            var still = Transaction(animation: nil)
            still.chartHand = ChartHand(glides: onStrip || glide.widened, glide: live.glide)
            withTransaction(still, change)
        }
    }

    /// The fingers lifted: the stretch they left is the chart's own now.
    private func lift(within bounds: ClosedRange<Date>, inPeriod: ClosedRange<Date>) {
        guard let shown = live.shown else { return }
        settle(shown, within: bounds, inPeriod: inPeriod)
    }

    /// Shows `next`: as good as the period is the period again, and as good as everything is All. `glides`: from what is
    /// shown now. Else only those two do, over the last bit.
    private func settle(_ next: ClosedRange<Date>, within bounds: ClosedRange<Date>, inPeriod: ClosedRange<Date>, glides: Bool = false) {
        let shown = next.upperBound.timeIntervalSince(next.lowerBound), slack = shown * 0.03
        let isPeriod = abs(next.lowerBound.timeIntervalSince(inPeriod.lowerBound)) < slack
            && abs(next.upperBound.timeIntervalSince(inPeriod.upperBound)) < slack
        let isAll = !isPeriod && shown > bounds.upperBound.timeIntervalSince(bounds.lowerBound) * 0.9
        if isPeriod || isAll { zoomTrail.removeAll() }
        // What is left of the fingers' own glide goes on as it was.
        zoomGlides = live.shown == nil || live.glide?.byRatio != true
        var move = Transaction(animation: !reduceMotion && (isPeriod || isAll || glides) ? .smooth(duration: 0.45) : nil)
        // Let go where it was: the last of its glide still plays out.
        if move.animation == nil {
            live.glide?.rest()
            move.chartHand = ChartHand(glides: true, glide: live.glide)
        }
        withTransaction(move) {
            live.shown = nil
            zoom = isPeriod || isAll ? nil : ZoomWindow(start: next.lowerBound, end: next.upperBound)
            if isAll { period = .all }
        }
    }

    /// A tap on a period shows the whole of it, the one already chosen too.
    private func pick(_ next: ProgressPeriod) {
        zoomTrail.removeAll()
        live.glide = nil
        zoomGlides = false
        zoom = nil
        period = next
        Walkthrough.shared.note(.changedPeriod)
    }

    // MARK: The strip under the chart

    /// The fingers on the strip moved, or one joined or lifted.
    private func pull(_ fingers: [StripFinger], on strip: StripScale, from window: ClosedRange<Date>) {
        if live.pull == nil {
            if scrubbing || pinchBase != nil { live.idle = true }
            guard !live.idle else { return }
            live.pull = StripPull(window, on: strip)
            zoomTrail.append(zoom)
            if pinned != nil { pinned = nil }
        }
        guard let next = live.pull?.move(fingers) else { return }
        live.hold(fingers.count)
        show(next, from: window, onStrip: true)
    }

    /// A tap on the strip beside the window brings the window there, `time` from where it is.
    private func moveWindow(_ window: ClosedRange<Date>, by time: TimeInterval, within bounds: ClosedRange<Date>, inPeriod: ClosedRange<Date>) {
        zoomTrail.append(zoom)
        settle(movedWindow(window, by: time, within: bounds), within: bounds, inPeriod: inPeriod, glides: true)
        withAnimation(reduceMotion ? nil : Theme.snappy) { pinned = nil }
        Walkthrough.shared.note(.changedPeriod)
    }

    /// The chart's touch layer: one finger is the dot (hold still, then up or down, to zoom), two fingers pinch and
    /// slide. Split out of the body so it type-checks in reasonable time.
    private func chartGestures(width: CGFloat, window: ClosedRange<Date>, bounds: ClosedRange<Date>,
                               inPeriod: ClosedRange<Date>, newest: Date?,
                               nearest: @escaping (Double) -> ProgressPoint?,
                               isGoal: @escaping (Double) -> Bool) -> some View {
        // The same edges as the plot's (`TrendPlot`).
        let left = 10.0
        let inner = max(1, Double(width) - 10 - Double(trail) - left)
        let fraction: (CGFloat) -> Double = { x in max(0, min(1, (Double(x) - left) / inner)) }
        // Lifting the finger leaves the point it was on. The line's latest one is the reading anyway, so nothing stays
        // pinned there.
        // Let go on the goal: nothing stays pinned (the goal is always there to drag back to).
        let leave: (CGPoint) -> Void = { location in
            let at = fraction(location.x)
            let point = isGoal(at) ? nil : nearest(at)
            pinned = point?.date == newest ? nil : point?.date
        }
        // Sideways, or resting a moment first. A finger that goes up or down scrolls the page.
        let drag = SidewaysScrub(changed: { location, across in
            // Not beside a finger on the strip: that has the chart.
            guard scrubbing || live.pull == nil else { return }
            // The first of this touch: a pinch before it is over.
            let first = !scrubbing
            if first { scrubbing = true; pinched = false }
            guard !pinched else { return }
            let at = fraction(location.x)
            // It came down and stayed, or it slid here.
            let landed = first && abs(across) < 8
            guard !holdZooms(at: location, landed: landed, on: nearest(at)?.date, window: window, bounds: bounds) else { return }
            inspection = at
            if abs(across) > 30 { Walkthrough.shared.note(.slidChart) }
        }, ended: { location in
            guard scrubbing else { return }
            scrubbing = false
            let zoomed = endHoldZoom(bounds: bounds, inPeriod: inPeriod, newest: newest, cancelled: location == nil)
            endHold()
            inspection = nil
            if let location, !pinched, !zoomed { leave(location) }
            pinched = false
        }, rest: 0.25)
        // Pinch out to zoom in, pinch in to zoom back out; the chart follows the fingers.
        let magnify = MagnifyGesture(minimumScaleDelta: 0.01)
            .onChanged { value in
                beginTwoFinger(at: fraction(value.startLocation.x), window: window)
                magnifying = true
                pinchScale = value.magnification
                twoFinger(width: inner, bounds: bounds)
            }
            .onEnded { _ in
                magnifying = false
                endTwoFinger(bounds: bounds, inPeriod: inPeriod)
            }
        // Two fingers sliding sideways move the stretch shown through everything charted.
        let pan = TwoFingerPan(changed: { x, dx in
            // Where the fingers started: where they are now, less how far they have come.
            beginTwoFinger(at: fraction(x - dx), window: window)
            panning = true
            panShift = Double(dx) / inner
            twoFinger(width: inner, bounds: bounds)
        }, ended: {
            // Fewer than two fingers left, so the pinch is over too.
            panning = false
            magnifying = false
            endTwoFinger(bounds: bounds, inPeriod: inPeriod)
        })
        return Color.clear.contentShape(Rectangle())
            .onTapGesture { if live.pull == nil { leave($0) } }
            .gesture(drag)
            .simultaneousGesture(magnify)
            // A UIKit recognizer: SwiftUI attaches these only with gesture(_:). Its delegate lets it run with the
            // others anyway.
            .gesture(pan)
    }

    /// Two fingers came down (the first of the pinch or the slide to notice): remember the stretch shown and where
    /// between the fingers it was held. The later of the two finds it already set.
    private func beginTwoFinger(at fraction: Double, window: ClosedRange<Date>) {
        guard pinchBase == nil, live.pull == nil else { return }
        endHold()
        inspection = nil
        pinched = true
        pinchBase = window
        pinchFraction = fraction
        pinchScale = 1
        panShift = 0
        zoomTrail.append(zoom)
    }

    /// The stretch shown when the fingers came down, divided by how far they spread since, with the day first between them
    /// still between them. Kept inside everything charted.
    private func twoFinger(width: Double, bounds: ClosedRange<Date>) {
        guard let base = pinchBase else { return }
        // The first points of a slide are left out: with one finger still, the middle of a pinch wanders by that much.
        let across = panShift * width
        let slid = abs(across) > 8 ? across - (across < 0 ? -8 : 8) : 0
        let next = heldWindow(base, to: base.upperBound.timeIntervalSince(base.lowerBound) / max(0.05, Double(pinchScale)),
                              from: pinchFraction, at: pinchFraction + slid / width, within: bounds)
        show(next, from: base)
    }

    /// Both fingers lifted: nearly the period, or nearly everything, snaps to it. A pinch ticks; a plain slide does not.
    private func endTwoFinger(bounds: ClosedRange<Date>, inPeriod: ClosedRange<Date>) {
        guard !magnifying, !panning, let base = pinchBase else { return }
        pinchBase = nil
        panShift = 0
        lift(within: bounds, inPeriod: inPeriod)
        // Nothing to feel where nothing zoomed: at the closest already.
        let was = base.upperBound.timeIntervalSince(base.lowerBound)
        if abs(log(max(0.05, Double(pinchScale)))) > 0.08, zoom.map({ abs($0.end.timeIntervalSince($0.start) - was) > 1 }) ?? true {
            zoomTick += 1
            if zoom != nil { Walkthrough.shared.note(.zoomedChart) }
        }
        pinchScale = 1
    }

    /// One tap on zoom out: back to the stretch shown before the last zoom in, so 1 to 3 taps reach the whole
    /// period, and from there everything. Levels no wider than what is shown now (a pinch that already went back out, a
    /// slide) are skipped.
    private func stepOut(_ inPeriod: ClosedRange<Date>) {
        guard let shown = zoom.map({ $0.end.timeIntervalSince($0.start) * 1.05 }) else { return }
        zoomTick += 1
        while let last = zoomTrail.popLast() {
            guard let last, last.end.timeIntervalSince(last.start) > shown else { continue }
            zoomGlides = true
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.45)) { zoom = last }
            return
        }
        zoomOut(to: inPeriod.upperBound.timeIntervalSince(inPeriod.lowerBound) > shown ? nil : .all)
    }

    private func zoomOut(to next: ProgressPeriod? = nil) {
        zoomTrail.removeAll()
        guard zoom != nil else { return }
        zoomGlides = true
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.45)) {
            zoom = nil
            if let next { period = next }
        }
    }

    private func formatted(_ date: Date) -> String {
        if Calendar.log.isDate(date, equalTo: now, toGranularity: .year) {
            return date.formatted(.dateTime.month(.abbreviated).day())
        }
        return date.formatted(.dateTime.month(.abbreviated).year())
    }

    /// "40 lb more since": the heaviest session after `point`, in any period, against it. Nil when none was heavier.
    private func gainText(_ point: ProgressPoint) -> String? {
        func amount(_ value: Double) -> String? {
            let shown = (value * 100).rounded() / 100
            return shown > 0 ? "\(jsNumber(shown)) \(units)" : nil
        }
        switch gainSince(point, in: series) {
        case nil: return nil
        case .max: return "Max since"
        case let .weight(value): return amount(value).map { "\($0) more since" }
        case let .help(value): return amount(value).map { "\($0) less help since" }
        case let .reps(value): return "\(SetInput(weight: nil, count: value).repsPhrase) more since"
        case let .time(value): return "\(SetMeasure.seconds(value).phrase) more since"
        }
    }

    /// "Heaviest yet" for a day that went further than every one before (`recordMarks`).
    private func recordText(_ point: ProgressPoint, _ records: [Bool]) -> String? {
        guard let i = series.lastIndex(where: { $0.date == point.date }), records[i] else { return nil }
        if point.best.seconds != nil { return "Longest yet" }
        if point.assisted { return "Least help yet" }
        if point.atEstimate { return "Highest yet" }
        let counted = point.best.weight == nil || point.isMax && series[..<i].contains(where: \.isMax)
        return counted ? "Most reps yet" : "Heaviest yet"
    }

    /// The line under the readout, with what was gained since (or "Heaviest yet") in orange.
    private func subtitleWords(_ words: String, detail: String, gain: String?) -> Text {
        guard let gain else { return Text(words) }
        return Text("\(detail) \u{00B7} \(Text(gain).foregroundStyle(Theme.accentInk))")
    }

    /// A point left on: its day, and on a line of estimates the set the estimate is from.
    private func heldDetail(_ point: ProgressPoint) -> String {
        let day = fullDate(point.date)
        return point.atEstimate ? "\(day) \u{00B7} \(Format.set(point.best, units: units))" : day
    }

    private func weight(_ point: ProgressPoint) -> String {
        point.atEstimate ? "\(jsNumber(point.load)) \(units)" : Format.weight(point.best, units: units) ?? ""
    }

    /// `line`: the points that are no easier days. What changed is counted from one of those to another.
    private func subtitle(_ points: [ProgressPoint], line: [ProgressPoint], shown: ProgressPoint?) -> String {
        guard let shown, let first = line.first ?? points.first else {
            return unmetReps.map { "Your goal counts sets of \($0) reps or more" }
                ?? series.last.map { "Last done \(fullDate($0.date))" } ?? "Choose a longer period"
        }
        // While dragging along the line: the session's day and where it was.
        if inspection != nil { return "\(shown.date.dayAndYear) · \(shown.atEstimate ? Format.set(shown.best, units: units) : shown.place.title)" }
        if points.count == 1, zoom == nil {
            // The day of the only one there is stands under the chart.
            return series.count == 1 ? "One more workout starts your line" : "\(shown.date.dayAndYear) · The only one in this period"
        }
        if let zoom {
            let end = Calendar.log.isDate(zoom.end, inSameDayAs: now) ? "today" : zoom.end.dayAndYear
            return "\(zoom.start.dayAndYear) to \(end) \u{00B7} \(points.count) \(points.count == 1 ? "workout" : "workouts")"
        }
        let current = scale?.stops.contains { $0.period == period } == false ? .all : period
        // All: how long it took, as every other period says. It is the whole chart under it, so its first day is there too.
        let oneDay = Calendar.log.isDate(first.date, inSameDayAs: shown.date)
        let tail = current != .all ? current.phrase
            : oneDay ? "since \(first.date.dayAndYear)" : "in \(spanText(from: first.date, to: shown.date, most: 2))"
        switch (first.isMax, shown.isMax) {
        case (false, true):
            return "From \(weight(first)) to Max \(tail)"
        case (true, false):
            return "From Max to \(weight(shown)) \(tail)"
        case (true, true):
            let more = shown.best.count - first.best.count
            return changeText(more, tail, units: abs(more) == 1 ? "rep" : "reps") ?? ""
        case (false, false):
            return changeText(shown.load - first.load, tail, units: units, assisted: shown.assisted) ?? ""
        }
    }
}

extension Date {
    /// "Jul 11", with the year when it isn't this one: "since Jul 11" on a chart of four years named the wrong summer.
    var dayAndYear: String {
        let day = Date.FormatStyle.dateTime.month(.abbreviated).day()
        return formatted(Calendar.log.isDate(self, equalTo: Date(), toGranularity: .year) ? day : day.year())
    }
}

private extension [ProgressPoint] {
    var maxScale: MaxScale? {
        MaxScale(weights: filter { !$0.isMax }.map(\.load), reps: filter(\.isMax).map(\.best.count))
    }
}

extension Goal {
    func load(assisted: Bool) -> Double {
        repsOf != nil ? Double(reps) : assisted ? 0 - weight : weight > 0 ? weight : Double(reps)
    }

    /// On a chart: reps at Max stand over every weight.
    func load(assisted: Bool, _ full: MaxScale?) -> Double {
        repsOf == .max ? full?.load(Double(reps)) ?? Double(reps) : load(assisted: assisted)
    }

    /// The set asked for. An assisted goal of 0 is one with no help: bodyweight.
    func set(assisted: Bool) -> SetInput {
        if let time { return SetInput(weight: nil, measure: time) }
        if let repsOf { return SetInput(weight: repsOf == .max ? .max : nil, reps: reps) }
        return SetInput(weight: assisted && weight <= 0 ? nil : .number(weight), reps: reps)
    }
}

/// Fingers moved the chart with this change (nil: they didn't). `LivePlot` goes by it.
private struct ChartHand {
    /// The time glides after them: they are on the strip, or have zoomed out. Else it is exactly under them.
    let glides: Bool
    /// The springs' responses: slower for the time and quicker for the height when they zoom out or race (`ZoomGlide`).
    let time: Double
    let height: Double

    init(glides: Bool, glide: ZoomGlide?) {
        self.glides = glides
        time = glide?.timeResponse ?? 0.12
        height = glides ? glide?.heightResponse ?? ZoomGlide.calmHeight : ZoomGlide.calmHeight
    }
}

private struct ChartHandKey: TransactionKey {
    static let defaultValue: ChartHand? = nil
}

private extension Transaction {
    var chartHand: ChartHand? {
        get { self[ChartHandKey.self] }
        set { self[ChartHandKey.self] = newValue }
    }
}

/// The plot over the stretch of time shown now: a finger's, else the chart's own. It alone is drawn again while a finger
/// moves it.
private struct LivePlot: View {
    let live: LiveWindow
    let window: ClosedRange<Date>
    /// Everything the strip runs over.
    let whole: ClosedRange<Date>
    /// The line's last session, which the goal's line comes out of.
    let lineEnd: Date?
    /// Everything about it but the time.
    let plot: TrendPlot
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let window = live.shown ?? window
        let duration = max(86400, window.upperBound.timeIntervalSince(window.lowerBound))
        let end = window.lowerBound.addingTimeInterval(duration)
        // Read for `rests`: the glide itself is not watched.
        let _ = live.rests
        let glide = live.glide
        // Racing along the strip it shows a longer stretch. Not under Reduce Motion: that is a zoom nobody asked for.
        let opening = reduceMotion ? 0 : live.opening(within: whole)
        let shownEnd = whole.opened(window, by: opening).upperBound
        let now = plot.over(duration, until: end, holdsSpot: live.shown == nil ? plot.holdsSpot : glide?.byRatio != true,
                            still: glide?.still ?? 1, goalShown: goalShown(opening > 0 ? shownEnd : end), within: whole)
        // The longer stretch has room for what comes in already.
        let ahead = glide?.margin ?? reachMargin, margin = live.shown == nil ? 0 : opening > 0 ? min(ahead, 0.7) : ahead
        let (low, high) = now.opened(opening).reach(margin)
        let resting = now.resting(length: duration, low: low, high: high)
        GlidingPlot(low: low, high: high, margin: margin, opening: opening, plot: resting)
            // Under fingers the time follows them and the weights glide after it (see `GlidingPlot`).
            .transaction {
                // Zooming out or racing, the height is in a hurry: it makes room for what comes in.
                if let hand = $0.chartHand { $0.animation = reduceMotion ? nil : .spring(response: hand.height, dampingFraction: 1) }
            }
    }

    /// How much of the way from the line's last session to the goal is in view.
    private func goalShown(_ end: Date) -> Double {
        guard let goal = plot.goalTime, let lineEnd else { return 0 }
        return max(0, min(1, end.timeIntervalSince(lineEnd) / max(1, goal.timeIntervalSince(lineEnd))))
    }
}

/// The plot's weights from bottom to top, animated apart from its time. While a finger zooms, a heavy or a light session
/// leaves the chart from one frame to the next, and the whole line jumped to its new height with it, by half the chart at
/// times. Now it glides there however fast the finger goes.
private struct GlidingPlot: View, Animatable {
    var low: Double
    var high: Double
    /// How far past its sides sessions count (`chartReach`): not at all once it stands still.
    var margin: Double
    /// How much longer the stretch is while the window races along the strip (`ZoomGlide.opening`). It opens and closes
    /// together with the height, which has to fit what comes into view.
    var opening: Double
    let plot: TrendPlot
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var animatableData: AnimatablePair<AnimatablePair<Double, Double>, AnimatablePair<Double, Double>> {
        get { AnimatablePair(AnimatablePair(low, high), AnimatablePair(margin, opening)) }
        set {
            low = newValue.first.first
            high = newValue.first.second
            margin = newValue.second.first
            opening = newValue.second.second
        }
    }

    var body: some View {
        plot.opened(opening).reaching(low, high, margin)
            // A pixel on the strip can be days on the chart: from one to the next it glides, a few frames behind the
            // finger, which is on the strip and not on it. Fingers on the chart itself keep the day they hold under them:
            // exactly until they zoom out, and then because that is the day standing still (`ZoomGlide.still`).
            .transaction {
                guard let hand = $0.chartHand else { return }
                $0.animation = !hand.glides || reduceMotion ? nil
                    : .interactiveSpring(response: hand.time, dampingFraction: 1, blendDuration: 0)
            }
    }
}

/// While fingers move the chart, the days it shows, drawn over the words that are there without them: a wider or narrower
/// date lays nothing out again.
private struct LiveDates: ViewModifier {
    let live: LiveWindow
    let whole: ClosedRange<Date>
    let now: Date
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        // Read for `rests`, as in `LivePlot`: they name what the chart shows, also while it races.
        let _ = live.rests
        let shown = live.shown.map { whole.opened($0, by: reduceMotion ? 0 : live.opening(within: whole)) }
        content
            .opacity(shown == nil ? 1 : 0)
            .animation(nil, value: shown == nil)
            .overlay(alignment: .leading) {
                if let shown {
                    let end = Calendar.log.isDate(shown.upperBound, inSameDayAs: now) ? "today" : shown.upperBound.dayAndYear
                    Text("\(shown.lowerBound.dayAndYear) to \(end)")
                        .monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .transaction { $0.animation = nil }
                        .transition(Theme.transition(.identity))
                }
            }
    }
}

private extension ClosedRange<Date> {
    /// `window`, that much longer and inside this (`openedStretch`).
    func opened(_ window: ClosedRange<Date>, by opening: Double) -> ClosedRange<Date> {
        guard opening > 0 else { return window }
        let next = openedStretch(end: window.upperBound.timeIntervalSinceReferenceDate,
                                 length: window.upperBound.timeIntervalSince(window.lowerBound), opening: opening, within: seconds)
        return Date(timeIntervalSinceReferenceDate: next.end - next.length)...Date(timeIntervalSinceReferenceDate: next.end)
    }

    var seconds: ClosedRange<Double> { lowerBound.timeIntervalSinceReferenceDate...upperBound.timeIntervalSinceReferenceDate }
}

/// One continuous path in date coordinates. Moving the viewing window never reindexes points.
/// Off-screen extremes gradually lose influence on the vertical scale as they leave the plot (`chartReach`).
private struct TrendPlot: View, Animatable {
    let series: [ProgressPoint]
    /// Which of them the line passes by (`easierDays`): gray dots of their own.
    let easier: [Bool]
    /// Where the sessions with the whole stack ("Max") stand. Nil without one.
    let full: MaxScale?
    /// The lowest and highest weight it reaches, or further where what is on it needs more (`GlidingPlot`).
    var low = 0.0
    var high = 0.0
    var margin = 0.0
    /// The right edge, as seconds since the reference date (so a zoom can glide it).
    var endTime: Double
    var logDuration: Double
    /// The same length in seconds. A zoom glides by this one: with the right edge it keeps a straight course, and the
    /// spot zoomed into stands still. By the logarithm that spot swung off to the left and back.
    var duration: Double
    var holdsSpot: Bool
    /// By the logarithm: how far across the day is that stands still (`ZoomGlide.still`). 1 is the right edge.
    var still = 1.0
    /// It shows this much more around that stretch, inside `whole` (`openedStretch`). Animated by `GlidingPlot`.
    var opening = 0.0
    var whole: ClosedRange<Double> = 0...0
    /// How far the goal's line has come out of the last session: 0 with no goal, 1 all the way. It grows out of that
    /// point and draws back into it.
    var goalShown: Double
    /// The goal's day. Its line heads there, and runs off the right side while that is not in view.
    let goalTime: Date?
    /// Where the goal stands on the scale (the last session's place with none), so a new or changed goal bends the
    /// chart to its new scale. Out of the goal itself it jumped there in one frame.
    var goalLoad: Double
    let inspecting: Bool
    let selected: Date?
    /// The finger is on the goal: its dot turns orange, with the cursor through it.
    var goalSelected = false
    /// Room for the weights at the right, which the line stays out of, and for the days at the bottom.
    var trail: CGFloat = 0
    var foot: CGFloat = 0
    /// What was written on the selected session's day, beside its point.
    var note: String? = nil
    /// The usual range around each session's day (`usualRanges`), its edges dotted. Empty: none.
    var usual: [UsualRange?] = []
    /// The steps from the last session to the goal (`goalStairs`), and the days it would be reached at this pace.
    var stairs: [GoalStair] = []
    var likely: ClosedRange<Date>? = nil
    /// 1 with a goal: its own line, dashed, all the way across. Animated, so it comes and goes with the goal.
    var goalLine = 0.0
    var goalName = ""
    /// How long a stretch and how many weights it shows once it stands still, for its marks (`chartRest`). Not animated.
    var aim: (length: Double, low: Double, high: Double) = (1, 0, 1)
    /// An easier day is a ring then, not only gray.
    @Environment(\.accessibilityDifferentiateWithoutColor) private var needsShape

    func resting(length: Double, low: Double, high: Double) -> TrendPlot {
        var plot = self
        plot.aim = (length, low, high)
        return plot
    }

    func over(_ duration: Double, until end: Date, holdsSpot: Bool, still: Double, goalShown: Double,
              within whole: ClosedRange<Date>) -> TrendPlot {
        var plot = self
        plot.endTime = end.timeIntervalSinceReferenceDate
        plot.logDuration = log(duration)
        plot.duration = duration
        plot.holdsSpot = holdsSpot
        plot.still = still
        plot.goalShown = goalShown
        plot.whole = whole.seconds
        return plot
    }

    func opened(_ opening: Double) -> TrendPlot {
        var plot = self
        plot.opening = opening
        return plot
    }

    func reaching(_ low: Double, _ high: Double, _ margin: Double) -> TrendPlot {
        var plot = self
        plot.low = low
        plot.high = high
        plot.margin = margin
        return plot
    }

    /// The stretch drawn: its right edge as seconds since the reference date, and how long it is.
    private var stretch: (end: Double, length: Double) {
        let length = holdsSpot ? max(1, duration) : exp(logDuration)
        let end = holdsSpot ? endTime : glidedEnd(endTime, linear: duration, length: length, still: still)
        return openedStretch(end: end, length: length, opening: opening, within: whole)
    }

    /// How far across every session stands: 0 the left side, 1 the right.
    private var places: [Double] {
        let (edge, seconds) = stretch, end = Date(timeIntervalSinceReferenceDate: edge)
        return series.map { 1 - end.timeIntervalSince($0.date) / seconds }
    }

    private func place(_ date: Date) -> Double {
        let (edge, seconds) = stretch
        return 1 + (date.timeIntervalSinceReferenceDate - edge) / seconds
    }

    /// The lowest and highest weight what is shown needs.
    func reach(_ margin: Double) -> (low: Double, high: Double) { reach(series.map { $0.load(full) }, places, margin) }

    private func reach(_ loads: [Double], _ places: [Double], _ margin: Double) -> (low: Double, high: Double) {
        let (low, high) = chartReach(loads, at: places, easier: easier, goal: (goalLoad, max(0, goalShown)),
                                     stairs: stairs.map { ($0.load, place($0.date)) }, beside: Self.beside, margin: margin)
        // Over the Max line, that line stays on screen: the reps above it mean nothing without it.
        return (full.map { min($0.base, low) } ?? low, high)
    }

    var animatableData: AnimatablePair<AnimatablePair<AnimatablePair<Double, Double>, AnimatablePair<Double, Double>>, AnimatablePair<Double, Double>> {
        get {
            AnimatablePair(AnimatablePair(AnimatablePair(logDuration, goalLine), AnimatablePair(goalLoad, goalShown)), AnimatablePair(duration, endTime))
        }
        set {
            logDuration = newValue.first.first.first
            goalLine = newValue.first.first.second
            goalLoad = newValue.first.second.first
            goalShown = newValue.first.second.second
            duration = newValue.second.first
            endTime = newValue.second.second
        }
    }

    /// The plot's scales for its size: how far across every session stands, and the weights from bottom to top.
    private struct Fit {
        let loads, fractions: [Double]
        /// The sessions the line goes through.
        let onLine: [Int]
        let left, width, inset, height, low, high, pad: Double
        /// Where the plot ends and the days begin.
        let bottom: Double

        func y(_ value: Double) -> Double {
            inset + height * (high + pad - value) / (high - low + pad * 2)
        }
    }

    /// The line runs on to the page's edge, 10 pt left of the first day (`fit`): that part of the narrowest chart.
    private static let beside = 0.036

    private static func pad(_ low: Double, _ high: Double) -> Double { max((high - low) * 0.12, high * 0.02, 1) }

    private func fit(_ size: CGSize) -> Fit {
        let loads = series.map { $0.load(full) }, fractions = places
        let left = 10.0, bottom = max(1, size.height - Double(foot))
        let width = max(1, size.width - 10 - Double(trail) - left)
        // Room above and below the line, never more than the chart has: while the chart's frame grows (opening,
        // going full screen) a fixed 14 pt each side put the line under the bottom edge, where it was cut off.
        // The line may only leave through the sides (the time period), never the top or bottom: a scale still gliding
        // gives way to what is on screen now, unless that is gone again before it is seen (`chartGive`).
        let inset = min(14, bottom / 6)
        let height = max(1, bottom - inset * 2)
        let needed = reach(loads, fractions, max(0, margin))
        let give = chartGive(margin)
        let low = low + give * min(0, needed.low - low), high = high + give * max(0, needed.high - high)
        return Fit(loads: loads, fractions: fractions, onLine: series.indices.filter { !easier[$0] }, left: left, width: width,
                   inset: inset, height: height, low: low, high: high, pad: Self.pad(low, high), bottom: bottom)
    }

    /// Where the selected session stands.
    private func spot(_ size: CGSize) -> CGPoint? {
        guard let i = series.lastIndex(where: { $0.date == selected }) else { return nil }
        let scales = fit(size)
        return CGPoint(x: scales.left + scales.width * scales.fractions[i], y: scales.y(scales.loads[i]))
    }

    var body: some View {
        Canvas { context, size in
            guard !series.isEmpty else { return }
            let assisted = series[0].assisted
            let scales = fit(size)
            let loads = scales.loads, fractions = scales.fractions, low = scales.low, high = scales.high, pad = scales.pad
            let left = scales.left, width = scales.width, inset = scales.inset, height = scales.height, bottom = scales.bottom
            let shown = max(0, goalShown), (rightEdge, seconds) = stretch
            // Drawn: the points on screen and one past each edge, so the line runs off the sides.
            let onLine = scales.onLine
            let first = max(0, (onLine.firstIndex { fractions[$0] >= -0.25 } ?? onLine.count) - 1)
            let last = min(onLine.count - 1, (onLine.lastIndex { fractions[$0] <= 1.25 } ?? -1) + 1)
            var samples: [(x: Double, value: Double)] = []
            if first <= last {
                for i in onLine[first...last].reversed() { samples.append((left + width * fractions[i], loads[i])) }
            }
            func y(_ value: Double) -> Double { scales.y(value) }
            func dot(_ point: CGPoint, _ radius: Double, _ color: Color) {
                let box = CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)
                context.fill(Path(ellipseIn: box), with: .color(color))
            }

            // Look B (Henry's pick, Dec 2026): three faint weight guides, a soft fade under the line, and a dot on every
            // workout (Henry, Dec 26 2026), orange on the one held or stopped on.
            var labels: [(text: GraphicsContext.ResolvedText, y: Double, strength: Double)] = []
            // The goal's own line, as on its graph. It has its weight, in full, before any round one near it.
            let goalY = y(goalLoad), goalOn = max(0, min(1, goalLine))
            let lowShown = high + pad - (bottom - inset) * (high - low + pad * 2) / height
            func guide(_ value: Double, _ name: String, _ strength: Double = 1, dash: [CGFloat] = []) {
                let gy = y(value)
                // Weights, Max and reps share the height: none is written over another.
                guard gy > 18, gy < bottom - 4, full == nil || labels.allSatisfy({ abs($0.y + 3 - gy) >= 20 }) else { return }
                var rule = Path()
                rule.move(to: CGPoint(x: 0, y: gy))
                rule.addLine(to: CGPoint(x: size.width, y: gy))
                context.stroke(rule, with: .color((dash.isEmpty ? Theme.line(0.12, strong: 0.4) : Theme.line(0.2, strong: 0.5)).opacity(strength)),
                               style: StrokeStyle(lineWidth: 1, dash: dash))
                let clear = 1 - goalOn * (1 - max(0, min(1, (abs(gy - goalY) - 11) / 5)))
                labels.append((context.resolve(Text(name).font(.caption2.weight(.semibold)).foregroundStyle(Theme.mid)), gy - 3, strength * clear))
            }
            if let full, high >= full.base {
                guide(full.base, "Max")
                // Above it, the reps.
                for reps in Self.guides(from: full.fewest, to: full.reps(high + pad)) where reps == reps.rounded() {
                    guide(full.load(reps), "\u{00D7} \(jsNumber(reps))", dash: [2, 5])
                }
            }
            // As many round weights as there is room for, and none half there once the chart stands still.
            let span = high - low + pad * 2, aimed = aim.high - aim.low + Self.pad(aim.low, aim.high) * 2
            let top = min(high + pad, full?.base ?? .infinity), part = (top - lowShown) / span
            for mark in weightMarks(from: lowShown, to: top, height: height * part, aim: aimed * part,
                                    rest: chartRest(span, aim: aimed, margin: margin)) where !assisted || mark.value <= 0 {
                // A machine with nothing but Max has no weights to name.
                if full?.base != 0 { guide(mark.value, jsNumber(abs(mark.value)), mark.strength) }
            }

            if goalOn > 0.01, goalY > 4, goalY < bottom - 4 {
                var level = Path()
                level.move(to: CGPoint(x: 0, y: goalY))
                level.addLine(to: CGPoint(x: size.width, y: goalY))
                context.stroke(level, with: .color(Theme.line(0.45, strong: 0.8).opacity(goalOn)),
                               style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [2, 5]))
                labels.append((context.resolve(Text(goalName).font(.caption2.weight(.bold)).foregroundStyle(Theme.text)), goalY - 3, goalOn * max(0, min(1, (goalY - 15) / 5))))
            }

            // The days it runs over, on round ones, each name beside its line. They slide with the line as it moves or zooms.
            let day = Date(timeIntervalSinceReferenceDate: rightEdge)
            for mark in dateMarks(from: day.addingTimeInterval(-seconds * (1 + left / width)), to: day, width: width + left,
                                  aim: aim.length * (1 + left / width), rest: chartRest(seconds, aim: aim.length, margin: margin),
                                  scale: max(1, Double(foot) / 20)) {
                let x = left + width * (1 + mark.date.timeIntervalSince(day) / seconds)
                var rule = Path()
                rule.move(to: CGPoint(x: x, y: 0))
                rule.addLine(to: CGPoint(x: x, y: size.height))
                context.stroke(rule, with: .color(Theme.line(0.09, strong: 0.35).opacity(mark.strength)), lineWidth: 1)
                let name = context.resolve(Text(Self.name(mark)).font(.caption2.weight(.semibold)).foregroundStyle(Theme.mid))
                let room = name.measure(in: size)
                // One that would run off the side is on its way out.
                let fits = max(0, min(1, (size.width - x - 4 - room.width) / 6 + 1))
                guard fits > 0 else { continue }
                var words = context
                words.opacity = mark.strength * fits
                words.draw(name, at: CGPoint(x: x + 4, y: size.height), anchor: .bottomLeading)
            }

            // Behind the line, so the line and its dots stay whole under the finger, and no further than the plot.
            func cursor(_ x: Double) {
                var rule = Path()
                rule.move(to: CGPoint(x: x, y: 0))
                rule.addLine(to: CGPoint(x: x, y: bottom))
                context.stroke(rule, with: .color(Theme.mid), lineWidth: 1)
            }

            var path = Path()
            var previous: CGPoint?
            var firstPoint: CGPoint?
            for sample in samples.reversed() {
                let point = CGPoint(x: sample.x, y: y(sample.value))
                if previous == nil {
                    path.move(to: point)
                    firstPoint = point
                } else {
                    path.step(to: point)
                }
                previous = point
            }
            let highlight = series.lastIndex { $0.date == selected }.flatMap { i in
                fractions[i] >= -0.25 && fractions[i] <= 1.25 ? CGPoint(x: left + width * fractions[i], y: y(loads[i])) : nil
            }
            if inspecting, let highlight { cursor(highlight.x) }
            // Zoomed in, the line runs on to sessions past this stretch: it ends where the weights begin.
            var line = context
            line.clip(to: Path(CGRect(x: 0, y: 0, width: left + width + 7, height: bottom)))
            if let firstPoint, let previous, previous.x > firstPoint.x {
                var area = path
                area.addLine(to: CGPoint(x: previous.x, y: bottom))
                area.addLine(to: CGPoint(x: firstPoint.x, y: bottom))
                area.closeSubpath()
                line.fill(area, with: .linearGradient(
                    Gradient(colors: [Theme.text.opacity(0.22), Theme.text.opacity(0)]),
                    startPoint: CGPoint(x: 0, y: 14), endPoint: CGPoint(x: 0, y: bottom)))
            } else if let previous {
                // One session on screen: no line to fill, so it gets its dot.
                dot(previous, 4, Theme.text)
            }
            // The more time is shown, the thinner the line and the smaller the dots, so they still stand out on it.
            let days = seconds / 86400
            line.stroke(path, with: .color(Theme.text), style: StrokeStyle(lineWidth: chartLineWidth(days: days), lineCap: .round, lineJoin: .round))
            // Every workout, in the line's own color, never one over another. An easier day, off the line, is gray.
            let drawn = series.indices.reversed().filter { fractions[$0] >= -0.25 && fractions[$0] <= 1.25 }
            let spots = drawn.map { (x: left + width * fractions[$0], y: y(loads[$0])) }
            var dots = Path(), gray = Path()
            for (i, (spot, radius)) in zip(drawn, zip(spots, dotRadii(spots, most: dotRadius(days: days)))) {
                let box = CGRect(x: spot.x - radius, y: spot.y - radius, width: radius * 2, height: radius * 2)
                if easier[i] { gray.addEllipse(in: box) } else { dots.addEllipse(in: box) }
            }
            line.fill(gray, with: .color(needsShape ? Theme.background : Theme.line(0.5, strong: 0.75)))
            if needsShape { line.stroke(gray, with: .color(Theme.text), lineWidth: 1.5) }
            line.fill(dots, with: .color(Theme.text))
            // The line ends left of the weights. One too wide for its room (large text, "1,002.5") still goes over
            // it, and the line parts softly around the number.
            for label in labels {
                let room = label.text.measure(in: size)
                let box = CGRect(x: size.width - room.width, y: label.y - room.height, width: room.width, height: room.height)
                var words = context
                words.opacity = label.strength
                words.drawLayer { layer in
                    layer.addFilter(.blur(radius: 2))
                    layer.fill(Path(roundedRect: box.insetBy(dx: -3, dy: 0), cornerRadius: 4), with: .color(Theme.background))
                }
                words.draw(label.text, at: CGPoint(x: size.width, y: label.y), anchor: .bottomTrailing)
            }
            if shown > 0.01, let previous {
                let part = CGFloat(shown), edge = CGFloat(left + width), level = CGFloat(goalY)
                func x(_ date: Date) -> CGFloat { CGFloat(left + width * (1 + (date.timeIntervalSinceReferenceDate - rightEdge) / seconds)) }
                let far = goalTime.map(x) ?? edge, endPoint = CGPoint(x: far, y: level)
                // It comes out of the last session from left to right.
                let out: CGFloat = previous.x + (max(far, likely.map { x($0.upperBound) } ?? far) - previous.x) * part
                // The ring grows once the goal itself is nearly in view.
                let ring = max(0, min(1, (shown - 0.9) * 10))
                if goalSelected { cursor(endPoint.x) }
                // The way there, as on the goal's graph: level to each step's day, then up, the last one to the ring.
                var way = Path()
                way.move(to: previous)
                for step in stairs { way.step(to: CGPoint(x: x(step.date), y: y(step.load))) }
                way.step(to: endPoint)
                var ahead = line
                let length: CGFloat = max(0, out - previous.x)
                ahead.clip(to: Path(CGRect(x: previous.x, y: 0, width: length + 2, height: CGFloat(bottom))))
                ahead.stroke(way, with: .color(Theme.line(0.55, strong: 0.9)),
                             style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round, dash: [0.5, 6]))
                // Words only where they have room, and by degrees: the chart zooms under them.
                func fade(_ room: CGFloat, _ over: CGFloat) -> Double { max(0, min(1, Double(room / over))) }
                let wide = fade(far - previous.x - 50, 4)
                // The day of each step, on the step as far as it reaches and under the goal's line.
                for (i, step) in stairs.enumerated() {
                    let text = context.resolve(Text(step.date.formatted(.dateTime.month(.abbreviated).day()))
                        .font(.caption2.weight(.semibold)).foregroundStyle(Theme.text))
                    let room = text.measure(in: size), at = CGPoint(x: x(step.date) + 3, y: y(step.load) - 3)
                    let stop = min(out, edge, i + 1 < stairs.count ? x(stairs[i + 1].date) : far)
                    var words = context
                    words.opacity = wide * fade(stop - at.x - room.width, 8) * fade(at.y - room.height - level - 2, 4)
                    if words.opacity > 0.01 { words.draw(text, at: at, anchor: .bottomLeading) }
                }
                // The days it would be reached at this pace: a soft bar on the goal's line, the words over it.
                if let likely {
                    let from = x(likely.lowerBound), to = x(likely.upperBound), thick: CGFloat = 9
                    let long = max(thick, to - from), middle = (from + to) / 2, half = max(1, min(20, (to - from) / 2))
                    let bar = CGRect(x: middle - long / 2, y: level - thick / 2, width: long, height: thick)
                    var soft = line
                    soft.opacity = wide * fade(out - middle, half) * fade(middle, 20)
                    if soft.opacity > 0.01 {
                        soft.fill(Path(roundedRect: bar, cornerRadius: thick / 2), with: .color(Theme.line(0.26, strong: 0.55)))
                    }
                    let text = context.resolve(Text(GoalStairsDrawing.words(likely)).font(.caption2.weight(.semibold)).foregroundStyle(Theme.text))
                    let room = text.measure(in: size)
                    let box = CGRect(x: max(4, min(edge - room.width, middle - room.width / 2)), y: level - 8 - room.height,
                                     width: room.width, height: room.height)
                    // How far the line stays from them: one over the goal (a heavy set of fewer reps) can run where they are.
                    var clear = CGFloat.infinity, before: CGPoint?
                    for sample in samples.reversed() {
                        let point = CGPoint(x: sample.x, y: y(sample.value)), last = before ?? point
                        let run = CGRect(x: last.x, y: min(last.y, point.y), width: point.x - last.x, height: abs(point.y - last.y))
                        clear = min(clear, max(run.minX - box.maxX, box.minX - run.maxX, run.minY - box.maxY, box.minY - run.maxY))
                        before = point
                    }
                    var words = context
                    words.opacity = soft.opacity * fade(edge - middle, 20) * fade(box.minY, 4) * fade(clear - 4, 6)
                    if words.opacity > 0.01 { words.draw(text, at: CGPoint(x: box.minX, y: box.maxY), anchor: .bottomLeading) }
                }
                if goalSelected {
                    dot(endPoint, 9, Theme.background)
                    dot(endPoint, 6, Theme.accent)
                } else {
                    dot(endPoint, 7 * ring, Theme.text)
                    dot(endPoint, 5 * ring, Theme.background)
                }
            }
            if let highlight {
                dot(highlight, 11, Theme.accent.opacity(0.3))
                dot(highlight, 8, Theme.background)
                dot(highlight, 5, Theme.accent)
            }
        }
        // Behind the chart, so the line, its fade and the dots stay as they are.
        .background {
            ZStack {
                if usual.contains(where: { $0 != nil }) { usualEdges.transition(Theme.change) }
            }
            .animation(Theme.snappy, value: usual.isEmpty)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .overlay {
            // Goes with its point as the chart zooms, and from one point to the next.
            GeometryReader { geo in
                if let note, let point = spot(geo.size) {
                    BesidePoint(point: point, right: trail + 4, bottom: foot) { bubble(note) }
                        .transition(Theme.grow(UnitPoint(x: point.x / max(1, geo.size.width), y: point.y / max(1, geo.size.height))))
                }
            }
            .animation(Theme.snappy, value: note)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .clipped()
    }

    /// The top and bottom of the usual range, dotted from session to session. The chart's scale never makes room for them.
    private var usualEdges: some View {
        Canvas { context, size in
            let strength = usualStrength(days: stretch.length / 86400)
            guard usual.count == series.count, strength > 0 else { return }
            let scales = fit(size)
            context.clip(to: Path(CGRect(x: 0, y: 0, width: scales.left + scales.width + 7, height: scales.bottom)))
            var edges = Path()
            for side in [\UsualRange.high, \UsualRange.low] {
                var drawing = false
                for (place, i) in scales.onLine.enumerated() {
                    // On screen, and one past each side, so they run off it.
                    let before = scales.onLine[max(0, place - 1)], after = scales.onLine[min(scales.onLine.count - 1, place + 1)]
                    guard let range = usual[i], scales.fractions[after] >= 0, scales.fractions[before] <= 1 else {
                        drawing = false
                        continue
                    }
                    let point = CGPoint(x: scales.left + scales.width * scales.fractions[i], y: scales.y(range[keyPath: side]))
                    if drawing { edges.addLine(to: point) } else { edges.move(to: point) }
                    drawing = true
                }
            }
            context.stroke(edges, with: .color(Theme.line(0.6, strong: 0.9).opacity(strength)),
                           style: StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round, dash: [0.5, 5.5]))
        }
    }

    /// Solid, so the line and its weights don't run through the words.
    private func bubble(_ note: String) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "note.text").font(.caption.weight(.semibold))
            Text(note).fixedSize(horizontal: false, vertical: true).rolls(note)
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(Theme.text)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Theme.tile, in: shape)
        .overlay { shape.strokeBorder(Theme.edge, lineWidth: 1) }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private static func name(_ mark: DateMark) -> String {
        switch mark.name {
        case .day: return "\(Calendar.log.component(.day, from: mark.date))"
        case .monthAndDay: return mark.date.formatted(.dateTime.month(.abbreviated).day())
        case .month: return mark.date.formatted(.dateTime.month(.abbreviated))
        case .year: return mark.date.formatted(.dateTime.year())
        }
    }

    /// Up to three round numbers of reps to draw guides at, inside `low...high`: steps of 1, 2, 2.5 or 5 times a power of
    /// ten, the smallest that keeps it to three.
    static func guides(from low: Double, to high: Double) -> [Double] {
        let span = high - low
        guard span > 0, span.isFinite else { return [] }
        let raw = span / 3
        let power = pow(10, floor(log10(raw)))
        let step = [1.0, 2, 2.5, 5, 10].map { $0 * power }.first { $0 >= raw } ?? 10 * power
        var value = ceil(low / step) * step
        var out: [Double] = []
        while value <= high, out.count < 3 {
            out.append(value)
            value += step
        }
        return out
    }
}

/// What the dotted lines on the chart are, right under it, and how they are worked out on a tap (Henry, 2027-01-02).
private struct UsualRangeKey: View {
    @State private var explains = false

    var body: some View {
        Button { explains = true } label: {
            HStack(spacing: 8) {
                VStack(spacing: 7) {
                    ForEach(0..<2, id: \.self) { _ in UsualSwatch().frame(width: 24, height: 3) }
                }
                Text("Your usual range")
                Image(systemName: "info.circle")
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.text)
            .frame(minHeight: 20)
            .touchable(Capsule(), short: 24, .vertical)
        }
        .buttonStyle(.press)
        .accessibilityLabel("Your usual range")
        .accessibilityHint("Explains the dotted lines on the chart")
        .accessibilityIdentifier("usual-range")
        .cardCover(isPresented: $explains) { UsualRangeCard() }
    }
}

/// A piece of the dotted line, as the chart draws it.
private struct UsualSwatch: View {
    var body: some View {
        Canvas { context, size in
            var line = Path()
            line.move(to: CGPoint(x: 1, y: size.height / 2))
            line.addLine(to: CGPoint(x: size.width, y: size.height / 2))
            context.stroke(line, with: .color(Theme.line(0.6, strong: 0.9)),
                           style: StrokeStyle(lineWidth: 1.75, lineCap: .round, dash: [0.5, 5.5]))
        }
        .accessibilityHidden(true)
    }
}

private struct UsualRangeCard: View {
    @CloseCard private var dismiss

    var body: some View {
        SheetCard(title: "Your usual range", onCancel: { dismiss() }) {
            ViewThatFits(in: .vertical) {
                words
                ScrollView { words }.scrollBounceBehavior(.basedOnSize).softEdges()
            }
        }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: Theme.group) {
            part("What they mean", "The two dotted lines show where a normal day lands. Most of your workouts are between them. One over the top line was better than usual for you at that time.")
            part("How they’re worked out", "For each day, Dossier looks at your workouts from nine weeks before it to nine weeks after it. The closest ones count most. It finds the trend through them, then how far your workouts usually land from that trend. The dotted lines are that far over and under it.")
            part("When they show", "Once there are 8 workouts close enough together. Easier days, the gray dots, don’t count. Zoomed far out, the lines go away so the chart stays easy to read.")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func part(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            Text(text).font(.body).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Puts a note on the side of its point with more room, level with it and inside the chart. One too long for that goes
/// across the chart, over or under the point.
private struct BesidePoint: Layout {
    let point: CGPoint
    /// The room the weights take at the right, and the days at the bottom.
    let right: CGFloat
    let bottom: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let note = subviews.first else { return }
        let gap: CGFloat = 18, edge: CGFloat = 4
        let before = point.x - gap - edge, after = bounds.width - right - point.x - gap
        let bounds = CGRect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: max(1, bounds.height - bottom))
        let room = ProposedViewSize(width: max(1, min(230, max(before, after))), height: nil)
        let size = note.sizeThatFits(room)
        if size.height <= bounds.height - 2 * edge {
            let x = before >= after ? point.x - gap - size.width : point.x + gap
            let y = max(edge, min(bounds.height - size.height - edge, point.y - size.height / 2))
            note.place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + y), proposal: room)
        } else {
            let wide = ProposedViewSize(width: max(1, bounds.width - right - edge), height: nil)
            let height = note.sizeThatFits(wide).height
            let y = point.y > bounds.height / 2 ? edge : max(edge, bounds.height - height - edge)
            note.place(at: CGPoint(x: bounds.minX + edge, y: bounds.minY + y), proposal: wide)
        }
    }
}

struct WarmupLines: View {
    @PageModel private var model: AppModel
    let name: String
    let sets: [SetInput]
    var body: some View {
        let scale = model.scale(for: name)
        let units = model.unit(name)
        ForEach(numbered(sets, by: { "\($0)" })) { row in
            Text("Warm-up · \(Format.set(scale.set(row.value), units: units))")
                .font(.subheadline.monospacedDigit())
                .transition(Theme.unfold)
        }
    }
}

/// Progress's lb/kg switch (list and charts): both units in one capsule, the shown one lit; the light slides
/// across. Display only: the log keeps its own unit.
struct ProgressUnitSwitch: View {
    let unit: String
    let choose: (String) -> Void
    @Namespace private var space
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var other: String { unit == "kg" ? "lb" : "kg" }

    private func pick(_ option: String) {
        withAnimation(reduceMotion ? nil : Theme.snappy) { choose(option) }
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(["lb", "kg"], id: \.self) { option in
                let on = option == unit
                Button { pick(option) } label: {
                    Text(option)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(on ? Theme.onText : Theme.text)
                        .fixedSize()
                        .frame(minWidth: 38, minHeight: 38)
                        .background {
                            if on {
                                Capsule().fill(Theme.ink)
                                    .matchedGeometryEffect(id: "lit", in: space)
                            }
                        }
                        // With the capsule's edge around it, 44.
                        .touchable(Capsule(), short: 6, .vertical)
                }
                .buttonStyle(.press)
            }
        }
        .padding(3)
        .background(Theme.tile, in: Capsule())
        .fixedSize()
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .sensoryFeedback(.selection, trigger: unit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Weight units")
        .accessibilityValue(unit == "kg" ? "Kilograms" : "Pounds")
        .accessibilityHint("Switches Progress to \(other == "kg" ? "kilograms" : "pounds")")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { pick(other) }
        .accessibilityAdjustableAction { _ in pick(other) }
        .accessibilityIdentifier("progress-unit-switch")
    }
}

/// The empty Progress card's chart: a line that climbs with a few dips, as a log usually does.
struct SampleChartOutline: Shape {
    func path(in rect: CGRect) -> Path {
        let points: [CGFloat] = [0.15, 0.3, 0.25, 0.45, 0.55, 0.5, 0.7, 0.85]
        var path = Path()
        for (i, y) in points.enumerated() {
            let p = CGPoint(x: rect.minX + rect.width * CGFloat(i) / CGFloat(points.count - 1),
                            y: rect.maxY - rect.height * y)
            if i == 0 { path.move(to: p) } else { path.step(to: p) }
        }
        return path
    }
}
