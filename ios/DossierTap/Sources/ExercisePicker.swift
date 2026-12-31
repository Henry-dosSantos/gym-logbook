import DossierCore
import SwiftUI

/// Add or pick the exercise, on its own screen. Adding is the main thing: a name field at the top (the keyboard waits
/// for a tap on it), with Add beside it, and a gentle "Did you mean" under it when a new name looks like a typo of one
/// you have. Under that, the same text filters your exercises (up next first) or a catalog of common ones.
/// Hold one of yours to rename or hide it, or tap Edit over them; the exercise on screen has its own Rename and Delete. A name from the catalog or
/// typed by hand that matches one of yours (case and spacing aside) is logged under yours.
/// During a workout a tap ticks an exercise, as many as wanted, and the button at the bottom puts them all on today's
/// list with nothing logged. One that is on the list already comes on screen at once.
struct ExercisePicker: View {
    /// When set (planning a day on the calendar), a pick goes here instead of onto the workout screen.
    var onPick: ((String) -> Void)? = nil
    var inline = false
    /// Planning a workout: its name. The list starts with what is usually done on it.
    var day: String? = nil
    var excludedKeys: Set<String> = []
    /// Adding to a workout other than today's: its name, and what it has.
    var workout: (day: String?, names: [String])? = nil
    /// Off when the screen that opened the picker closes it itself (it may show more on the same card).
    var dismissesOnPick = true
    /// Off where the pick takes over sets already logged: those can't become a cardio bout.
    var offersCardio = true
    /// Switch exercise: the one to replace. The user's own for the same muscle come first, in case its machine is taken.
    var insteadOf: String? = nil
    /// Another exercise is on the workout screen, behind this card.
    var willShow: (() -> Void)? = nil
    /// Deletes the exercise on the workout screen from today, once this card is gone.
    var onDelete: ((String) -> Void)? = nil
    @EnvironmentObject private var model: AppModel
    @CloseCard private var dismiss
    @State private var search = ""
    /// The names ticked, in order.
    @State private var picked: [String] = []
    @State private var chips = ScrollPosition(edge: .trailing)
    @State private var tab: Tab = .yours
    @State private var renamingFrom: String?
    @State private var renameText = ""
    /// The exercise whose options card is up (opened by holding its row).
    @State private var optionsFor: String?
    @State private var menuSources = MenuSources()
    /// Edit over your exercises: a tap on one opens its options, and the hidden ones are there too.
    @State private var editing = false
    /// A rename whose new name is another exercise: confirm before the two become one.
    @State private var merging: Merge?
    /// An exercise was picked and the card is closing: it goes down as it was. Now, the checkmark and Up next changed
    /// to the pick under the finger, and names wrapped anew and rows moved as the card left.
    @State private var atClose: Shown?
    /// The body parts open in the catalog. One stays open as another opens: closed above it, it pulled the page up and
    /// carried the name just tapped out of sight.
    @State private var openGroups: Set<String> = []
    @State private var position = ScrollPosition()
    @FocusState private var searching: Bool
    @State private var typed = TypedName()
    /// Time or Reps tapped for the new exercise being typed; nil goes by its name.
    @State private var newTimed: Bool?
    @State private var swaps = SwapList()
    @State private var dayList = UsualList()
    /// Add beside the field: 1 once it is out.
    @State private var addGlide = SearchGlide(seconds: 0.24)
    @State private var addWidth: CGFloat = 0
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.verticalSizeClass) private var vSize

    /// On an open Duo the card floats, with the page around it in view.
    private var seenBehind: Bool { hSize == .regular && vSize == .regular }

    private struct Merge: Identifiable {
        let from: String
        let into: String
        var id: String { from + "\n" + into }
    }

    private struct Shown {
        let now: String?
        let next: [String]
        let listed: Set<String>
    }

    private var now: String? { atClose == nil ? model.current : atClose?.now }
    private var next: [String] {
        if let workout { return model.upcoming(for: workout.day, with: workout.names) }
        return atClose?.next ?? model.upcoming
    }

    /// Several can be ticked: on the workout screen, where nothing else takes the pick.
    private var ticks: Bool { onPick == nil && !inline }
    /// What today's list has already.
    private var listedToday: Set<String> { atClose?.listed ?? Set(model.workoutSteps.map { model.key($0.name) }) }

    private func isPicked(_ name: String) -> Bool {
        !picked.isEmpty && picked.contains { model.key($0) == model.key(name) }
    }

    private enum Tab { case yours, catalog }

    private var query: String { search.trimmingCharacters(in: .whitespaces).lowercased() }
    private func matches(_ name: String) -> Bool { nameHolds(name, query) }

    /// Hidden exercises stay out of the lists until a search names them.
    private func listed(_ name: String) -> Bool {
        matches(name) && (offersCardio || cardioSpec(name) == nil) && (!query.isEmpty || editing || !model.hidden.contains(model.key(name)))
    }

    /// What to do in place of `insteadOf`. A search goes through the lists under it.
    private var instead: [Substitute] {
        guard let name = insteadOf, query.isEmpty else { return [] }
        return swaps.list(of: name, model)
    }

    private var insteadKeys: Set<String> { Set(instead.map { model.key($0.name) }) }

    private var suggested: [String] {
        let shown = insteadKeys
        return next.filter { listed($0) && !shown.contains(model.key($0)) }
    }

    /// Away from the gym: exercises done at this place before, minus what is already under Up next.
    private var atApartment: [String] {
        guard model.place != .gym else { return [] }
        let shown = insteadKeys.union(suggested.map { model.key($0) })
        return model.placeNames.filter { !shown.contains(model.key($0)) && listed($0) }
    }

    /// "At home", "At the apartment", "At Iron Temple".
    private var atPlace: String {
        switch model.place {
        case .home: return "At home"
        case .apartment: return "At the apartment"
        default: return "At \(model.place.title)"
        }
    }

    private var rest: [String] {
        let shown = insteadKeys.union((suggested + atApartment).map { model.key($0) })
        return model.allNames.filter { !shown.contains(model.key($0)) && listed($0) }
    }

    /// Every name you have, for "Did you mean" and to fold catalog names into yours.
    private var yourNames: [String] { model.next + model.allNames }

    private var catalog: [String] { exerciseCatalog.filter(matches) }
    private var cardio: [String] { offersCardio ? cardioCatalog.filter(matches) : [] }

    /// The typed name when it is new: not one of yours, not in the catalog.
    private var newName: String? { read.new }

    /// A close name for a new one, yours before the catalog's. Offered, never forced.
    private var didYouMean: String? { read.close }

    /// Every name there is, gone through once for each letter typed: asked for again by each part of the card, it held up
    /// the frame in which the list and Add begin to move.
    private var read: TypedName.Reading {
        typed.reading(of: search, log: model.text) {
            let name = cleanExerciseName(search)
            guard !name.isEmpty else { return .init() }
            let k = model.key(name), yours = yourNames
            guard !(yours + exerciseCatalog + cardioCatalog).contains(where: { model.key($0) == k }) else { return .init() }
            let new = properName(name)
            return .init(new: new, close: closeMatch(new, among: yours + exerciseCatalog))
        }
    }

    var body: some View {
        if inline {
            inlinePicker.onAppear { searching = true }
        } else {
            fullPicker
        }
    }

    private var inlinePicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            searchField
            let usual = self.usual
            VStack(alignment: .leading, spacing: 8) {
                if let countedName {
                    countChoice(countedName).slidesOver(gap: 8)
                }
                if let day, !usual.isEmpty {
                    inlineTitle("Usually on \(day)")
                    ForEach(usual, id: \.name) { item in
                        row(item.name, icon: "plus", last: item)
                    }
                    inlineTitle("Other exercises")
                }
                ForEach(Array(inlineMatches(after: usual).prefix(12)), id: \.self) { name in
                    row(name, icon: "plus")
                }
            }
            .clipped()
            .animation(Theme.snappy, value: query)
        }
    }

    private func inlineTitle(_ title: String) -> some View {
        Text(title).font(.headline)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 8)
            .accessibilityAddTraits(.isHeader)
            .slidesOver(gap: 8)
    }

    /// What is usually done on `day` and not in its plan yet. A search goes through everything at once.
    private var usual: [Substitute] {
        guard let day, query.isEmpty else { return [] }
        let open = dayList.list(of: day, model).filter { !excludedKeys.contains(model.key($0.name)) && listed($0.name) }
        // Nor what the plan has enough of: that is under it, with everything else.
        let fits = Set(leavingOutEnough(open.map(\.name), listed: Array(excludedKeys), model.doc, model.settings,
                                        dayKey: normalizeDay(day).key, model.now))
        return open.filter { fits.contains($0.name) }
    }

    private func inlineMatches(after usual: [Substitute] = []) -> [String] {
        var seen = excludedKeys.union(usual.map { model.key($0.name) })
        // Up next is about today, whatever day is planned.
        let mine = day == nil ? suggested + atApartment + rest : model.allNames.filter(listed)
        return (mine + catalog).filter { name in
            cardioSpec(name) == nil && seen.insert(model.key(name)).inserted
        }
    }

    private var canAddTypedName: Bool {
        let name = cleanExerciseName(search)
        guard !name.isEmpty, offersCardio || cardioSpec(name) == nil else { return false }
        return !inline || (cardioSpec(name) == nil && !excludedKeys.contains(model.key(name)))
    }

    private var fullPicker: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Theme.section) {
                    if onPick == nil, let current = now, query.isEmpty {
                        currentCard(current)
                            .padding(.horizontal, Theme.margin)
                            .slidesOver(gap: Theme.section)
                    }
                    if let countedName {
                        countChoice(countedName)
                            .padding(.horizontal, Theme.margin)
                            .slidesOver(gap: Theme.section)
                    }
                    if let didYouMean {
                        row(didYouMean, icon: "magnifyingglass", prefix: "Did you mean ")
                            .padding(.horizontal, Theme.margin)
                            .slidesOver(gap: Theme.section)
                    }
                    // Picking one of the two lists: it takes the other's place.
                    ZStack(alignment: .top) {
                        switch tab {
                        case .yours:
                            VStack(alignment: .leading, spacing: Theme.section) { yours }
                                .padding(.horizontal, Theme.margin)
                                .transition(Theme.settle)
                        case .catalog:
                            catalogList
                                .padding(.horizontal, Theme.margin)
                                .transition(Theme.settle)
                        }
                    }
                    .background { Theme.background.padding(.top, -Theme.section) }
                }
                .padding(.top, Theme.group)
                .padding(.bottom, Theme.section)
                .clipped()
                .animation(Theme.snappy, value: query)
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollPosition($position)
            // What a search finds starts at the top: typed further down the list, it stood above the screen, which
            // showed an empty page.
            .onChange(of: query) { _, _ in
                withAnimation(reduceMotion ? nil : SearchResults.motion) { position.scrollTo(edge: .top) }
            }
        }
        .background(Theme.background)
        .overlay(alignment: .bottom) {
            ZStack(alignment: .bottom) {
                if let renamed = model.shownRenameUndo {
                    RenameUndoBar(renamed: renamed, margin: Theme.margin).transition(Theme.grow(.bottom))
                }
            }
        }
        // A search can leave out the list that Done stands over.
        .onChange(of: query) { _, _ in if editing { withAnimation(Theme.snappy) { editing = false } } }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !picked.isEmpty { addBar.transition(Theme.rise) }
        }
        .sensoryFeedback(.selection, trigger: picked)
        // The keyboard stays down until the field is tapped, so the whole list shows. With none of your own lifts
        // yet ("Yours" would hold only cardio), the picker opens on the catalog.
        .onAppear { if instead.isEmpty && suggested.isEmpty && atApartment.isEmpty && rest.isEmpty { tab = .catalog } }
        .optionsMenu(item: Binding<PickerName?>(get: { optionsFor.map(PickerName.init) },
                                                set: { if $0 == nil { optionsFor = nil } }), sources: menuSources) {
            options($0.id)
        }
        .cardCover(item: Binding<PickerName?>(get: { renamingFrom.map(PickerName.init) },
                                              set: { if $0 == nil { renamingFrom = nil } })) { _ in
            PromptCard(title: "Rename exercise", message: "Every set logged under this name moves with it.",
                       placeholder: "Name", text: $renameText, actionTitle: "Rename",
                       suggestions: renameText.isEmpty ? [] : (yourNames + exerciseCatalog).filter {
                           model.key($0) != model.key(renamingFrom ?? "")
                       }, action: {
                if let from = renamingFrom { rename(from, to: renameText) }
                renamingFrom = nil
            }, cancel: { renamingFrom = nil })
        }
        .cardCover(item: $merging) { merge in
            ConfirmCard(title: "Merge \(merge.from) into \(merge.into)?",
                        message: mergeMessage,
                        confirmTitle: "Merge", confirm: {
                withAnimation(Theme.spring) { renamed(merge.from, to: merge.into, merged: true) }
                merging = nil
            }, cancel: { merging = nil })
        }
    }

    /// Renames, or asks first when the new name is another exercise you have (the two would become one).
    private func rename(_ from: String, to raw: String) {
        let name = properName(cleanExerciseName(raw))
        guard !name.isEmpty else { return }
        let k = model.key(name)
        if k != model.key(from), let other = yourNames.first(where: { model.key($0) == k }) {
            // After the rename alert has gone, so the two presentations never overlap.
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(400))
                merging = Merge(from: from, into: other)
            }
        } else {
            withAnimation(Theme.spring) { renamed(from, to: name, merged: false) }
        }
    }

    /// A ticked one stays ticked under its new name.
    private func renamed(_ from: String, to name: String, merged: Bool) {
        let old = model.key(from), new = model.key(name)
        model.renameWithUndo(from, to: name, merged: merged)
        var seen = Set<String>()
        picked = picked.map { [old, new].contains(model.key($0)) ? name : $0 }.filter { seen.insert(model.key($0)).inserted }
    }

    // MARK: Adding what is ticked

    private var addBar: some View {
        VStack(spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(picked, id: \.self) { name in
                        Button { tick(name) } label: {
                            HStack(spacing: 8) {
                                Text(name).fixedSize()
                                Image(systemName: "xmark").font(.footnote.weight(.semibold))
                            }
                            .font(.subheadline.weight(.semibold)).fontDesign(.rounded)
                            .foregroundStyle(Theme.text)
                            .padding(.horizontal, 16)
                            .frame(minHeight: Theme.tap)
                            .background(Theme.tile, in: Capsule())
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.press)
                        .accessibilityLabel("Remove \(name)")
                        .transition(Theme.grow(.leading))
                    }
                }
                .padding(.horizontal, Theme.margin)
            }
            .scrollPosition($chips)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            let words = picked.count == 1 ? "Add 1 exercise" : "Add \(picked.count) exercises"
            Button { addPicked() } label: {
                Text(words).rolls(words, alignment: .center)
            }
            .buttonStyle(.primary).felt()
            .padding(.horizontal, Theme.margin)
        }
        .padding(.top, 10)
        .padding(.bottom, Theme.group)
        .background(Theme.background)
    }

    /// Ticks `name`, or takes the tick back.
    private func tick(_ name: String) {
        let k = model.key(name), more = !isPicked(name)
        withAnimation(reduceMotion ? nil : Theme.snappy) {
            if more { picked.append(properName(name)) } else { picked.removeAll { model.key($0) == k } }
            if more { chips.scrollTo(edge: .trailing) }
        }
    }

    /// Everything ticked goes on today's list. `shown`: one that was on it already, to go to.
    private func addPicked(showing shown: String? = nil) {
        guard atClose == nil else { return }
        let before = model.current
        atClose = Shown(now: before, next: model.upcoming, listed: listedToday)
        // The workout screen changes in one go, unseen behind the card, and stands still as the card goes down. With
        // both at once a large iPhone could not keep up: the card stood still, then left in a few steps.
        var change = Transaction(animation: seenBehind ? Theme.spring : nil)
        change.disablesAnimations = !seenBehind
        withTransaction(change) { model.addToToday(picked, showing: shown) }
        if model.current != before { willShow?() }
        dismiss()
    }

    // MARK: Header

    private var header: some View {
        VStack(spacing: Theme.group) {
            CardBar(title: "Exercise", close: { dismiss() })
            searchField
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    tabButton("Yours", .yours)
                    tabButton("Catalog", .catalog)
                }
            }
        }
        .padding(.horizontal, Theme.margin)
        .padding(.top, Theme.group)
        .padding(.bottom, 4)
    }

    /// The name field and Add: the main action. Add takes the typed name as it is; a name you already have (case
    /// and spacing aside) goes to that exercise instead of making a second one.
    private var searchField: some View {
        let adds = canAddTypedName
        return ZStack(alignment: .trailing) {
            HStack(spacing: 8) {
                Image(systemName: "plus")
                    .fontWeight(.bold)
                    .accessibilityHidden(true)
                TextField(inline ? "Search exercises" : "Search or add", text: $search)
                    .focused($searching)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .onSubmit(submit)
                ClearButton(text: $search)
                    .grown(!search.isEmpty)
                    .animation(reduceMotion ? nil : Theme.snappy, value: search.isEmpty)
                    .allowsHitTesting(!search.isEmpty)
                    .accessibilityHidden(search.isEmpty)
            }
            .font(.title3.weight(.semibold))
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 14)
            // The words get their new width at once and only the tile behind them moves: the system's text field was laid
            // out again for every frame.
            .padding(.trailing, adds ? addWidth + 8 : 0)
            .frame(minHeight: Theme.actionHeight)
            .tapsInto($searching)
            .background { FieldTile(glide: addGlide, room: addWidth + 8) }

            // Only out once there is a name to add, so it never shows greyed out.
            Button("Add", action: add)
                .buttonStyle(PrimaryButtonStyle(fullWidth: false)).felt()
                .accessibilityLabel(newName.map { "Add \($0)" } ?? "Add exercise")
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { addWidth = $0 }
                .modifier(ComesOut(glide: addGlide))
                .allowsHitTesting(adds)
                .accessibilityHidden(!adds)
        }
        .onChange(of: search.isEmpty) { _, empty in if empty { newTimed = nil } }
        .onChange(of: adds) { _, out in addGlide.go(folded: out, atOnce: reduceMotion) }
    }

    private func add() {
        guard canAddTypedName else { return }
        // Only what differs from its name is kept.
        if let new = countedName, let newTimed, newTimed != namesTime(new) { model.setUsesTime(new, newTimed) }
        chooseTyped(cleanExerciseName(search))
    }

    /// The new name being typed, when it is a lift, so it can be counted by reps or time.
    private var countedName: String? { newName.flatMap { cardioSpec($0) == nil && canAddTypedName ? $0 : nil } }

    /// Under the name of a new exercise: what its sets count. Goes by the name ("Plank" counts time) until one is tapped.
    private func countChoice(_ name: String) -> some View {
        let timed = newTimed ?? namesTime(name)
        return HStack(spacing: 8) {
            Text("Count").font(.headline).fixedSize()
            Spacer(minLength: 0)
            countButton("Reps", false, on: !timed)
            countButton("Time", true, on: timed)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(.leading, 16)
        .padding(.trailing, 6)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity)
        .background(Theme.tile, in: Theme.squircleSmall)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("What \(name) counts")
    }

    private func countButton(_ title: String, _ value: Bool, on: Bool) -> some View {
        Button {
            withAnimation(Theme.snappy) { newTimed = value }
        } label: {
            Text(title)
                .font(.headline)
                .fontDesign(.rounded)
                .frame(minWidth: 84, minHeight: Theme.tap)
                .contentShape(Capsule())
                .picked(on, in: Capsule())
        }
        .buttonStyle(.press)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// Return on the keyboard: the top match in the list on screen when there is one ("ben" picks Bench Press),
    /// else the typed name as a new exercise. Only the Add button always takes the name exactly as typed.
    private func submit() {
        guard !cleanExerciseName(search).isEmpty else { return }
        if newName != nil, let top = topMatch {
            chooseTyped(top)
        } else if canAddTypedName {
            add()  // an exact name you have, one from the catalog, or nothing matches
        }
    }

    /// A ticked name leaves the field empty for the next one, with the keyboard still up.
    private func chooseTyped(_ name: String) {
        guard ticks, !listedToday.contains(model.key(name)) else { return choose(name) }
        if !isPicked(name) { tick(model.canonicalName(name)) }
        search = ""
        searching = true
    }

    /// The first row of the list on screen for the typed text.
    private var topMatch: String? {
        // Holding the words as typed comes before holding them in another order.
        func top(_ names: [String]) -> String? { names.first { $0.lowercased().contains(query) } ?? names.first }
        if inline { return top(inlineMatches()) }
        let mine = suggested + atApartment + rest + (query.isEmpty ? [] : cardio)
        switch tab {
        case .yours: return top(mine) ?? top(catalog)
        case .catalog: return top(catalog) ?? top(mine)
        }
    }

    private func tabButton(_ title: String, _ value: Tab) -> some View {
        let selected = tab == value
        return Button {
            withAnimation(Theme.snappy) { tab = value }
        } label: {
            Text(title)
                .font(.headline)
                .fontDesign(.rounded)
                .frame(maxWidth: .infinity, minHeight: Theme.tap)
                .contentShape(Capsule())
                .picked(selected, in: Capsule())
        }
        .buttonStyle(.press)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Sections

    private func currentCard(_ name: String) -> some View {
        // Large text: Rename goes under the name, which was cut in the middle of a word beside it.
        // So do two buttons, which left a name little room on a small iPhone.
        // With one exercise there is no list on the workout screen to delete it from.
        let deletes = onDelete != nil && model.workoutSteps.count == 1
        let under = deletes || typeSize.isAccessibilitySize
        let layout = under ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.group))
                                                  : AnyLayout(HStackLayout(spacing: Theme.group))
        return layout {
            VStack(alignment: .leading, spacing: 2) {
                Text("Now")
                    .font(.footnote.weight(.bold))
                    .textCase(.uppercase)
                Text(name)
                    .font(.title3.weight(.semibold))
                    .lineLimit(4).minimumScaleFactor(0.8)
            }
            if !under { Spacer(minLength: 8) }
            let buttons = under ? AnyLayout(PillFlow(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
            buttons {
                Button {
                    startRename(name)
                } label: {
                    Label("Rename", systemImage: "pencil")
                }
                if deletes {
                    Button("Delete", systemImage: "trash") { dismiss { onDelete?(name) } }
                        .accessibilityLabel("Delete \(name) from today")
                }
            }
            .buttonStyle(.glassCapsule)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.tile, in: Theme.squircle)
    }

    @ViewBuilder
    private var yours: some View {
        // Cardio is part of the list like any exercise: first when the search names it, else after yours.
        let bouts = cardio
        if !query.isEmpty && !bouts.isEmpty {
            section("Cardio", bouts, owned: false)
        }
        if instead.isEmpty && suggested.isEmpty && atApartment.isEmpty && rest.isEmpty && bouts.isEmpty {
            nothing(query.isEmpty ? "No exercises yet" : "None of yours match", other: .catalog, catalog.count)
                .slidesOver(gap: Theme.section)
        } else {
            insteadSection
            section("Up next", suggested)
            section(atPlace, atApartment)
            section("All exercises", rest, edits: true)
            if query.isEmpty { section("Cardio", bouts, owned: false) }
        }
    }

    /// Neither list is the whole of it: what the other one has is a tap away, and any name can be added as it is.
    private func nothing(_ title: String, other: Tab, _ found: Int) -> some View {
        let there = other == .catalog ? "The catalog" : "Your list"
        return NothingHere(symbol: "dumbbell", title: title,
                           words: query.isEmpty ? "Choose one from the catalog, or type a name and tap Add."
                               : found > 0 ? "\(there) has \(found)." : canAddTypedName ? "Tap Add to make it your own." : nil) {
            if found > 0 {
                Button(other == .catalog ? "Show catalog" : "Show yours") { withAnimation(Theme.snappy) { tab = other } }
                    .buttonStyle(.glassCapsule)
            }
        }
    }

    /// "Instead of Underhand Rows": each with the set done last on it, to load the next machine by.
    @ViewBuilder
    private var insteadSection: some View {
        let list = instead
        if let insteadOf, !list.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Instead of \(insteadOf)").font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                exerciseGrid {
                    ForEach(list, id: \.name) { item in
                        row(item.name, icon: unavailable(item.name) ? "slash.circle" : nil, owned: true, last: item)
                    }
                }
            }
            .clipped()
            .slidesOver(gap: Theme.section)
        }
    }

    /// "450 × 8" over "Oct 11".
    private func lastTime(_ item: Substitute) -> some View {
        let set = model.scale(for: item.name).set(item.last), date = item.day.date()
        let thisYear = Calendar.log.isDate(date, equalTo: model.now, toGranularity: .year)
        let day = date.formatted(thisYear ? .dateTime.month(.abbreviated).day() : .dateTime.month(.abbreviated).day().year())
        return VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 0) {
            Text(Format.short(set)).font(.body.weight(.semibold))
            Text(day).font(.footnote).foregroundStyle(Theme.mid)
        }
        .monospacedDigit()
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Last time \(Format.set(set, units: model.unit(item.name))), \(day)")
    }

    /// By body part, folded; what a search finds slides up over them in one list.
    private var catalogList: some View {
        let mine = Set(yourNames.map { model.key($0) })
        return ZStack(alignment: .top) {
            if query.isEmpty {
                VStack(spacing: 8) {
                    ForEach(catalogGroups + (offersCardio ? [.cardio] : []), id: \.title) { catalogGroup($0, mine: mine) }
                }
                .givesWayToResults()
            } else {
                catalogResults(mine).takesListsPlace()
            }
        }
    }

    @ViewBuilder
    private func catalogResults(_ mine: Set<String>) -> some View {
        let cardio = self.cardio
        VStack(alignment: .leading, spacing: 8) {
            if catalog.isEmpty && cardio.isEmpty {
                nothing("Not in the catalog", other: .yours, (suggested + atApartment + rest).count)
                    .slidesOver(gap: 8)
            }
            if !cardio.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Cardio").font(.headline)
                    ForEach(cardio, id: \.self) { name in
                        row(name, icon: nil, owned: false)
                    }
                }
                .slidesOver(gap: 8)
            }
            exerciseGrid {
                ForEach(catalog, id: \.self) { name in
                    // Already yours: shows your spelling, logs under it.
                    let yoursToo = mine.contains(model.key(name))
                    row(yoursToo ? model.canonicalName(name) : name, icon: nil, owned: yoursToo)
                }
            }
        }
        .clipped()
    }

    /// One body part of the catalog: its name and how many it holds, and its exercises under it once tapped.
    private func catalogGroup(_ group: CatalogGroup, mine: Set<String>) -> some View {
        let open = openGroups.contains(group.title)
        return VStack(spacing: 0) {
            Button {
                withAnimation(reduceMotion ? nil : Theme.move) {
                    if open { openGroups.remove(group.title) } else { openGroups.insert(group.title) }
                }
            } label: {
                HStack {
                    HStack(alignment: .firstTextBaseline) {
                        Text(group.title).font(.body.weight(.semibold))
                        Spacer()
                        Text("\(group.names.count)").font(.subheadline).foregroundStyle(Theme.mid)
                    }
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.semibold)).foregroundStyle(Theme.mid)
                        .rotationEffect(.degrees(open ? 180 : 0))
                }
                .foregroundStyle(Theme.text)
                .padding(.horizontal, 16)
                .frame(minHeight: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(.row)
            .accessibilityLabel(group.title)
            .accessibilityValue("\(group.names.count), \(open ? "expanded" : "collapsed")")
            if open {
                VStack(spacing: 0) {
                    ForEach(group.names, id: \.self) { name in
                        Divider().padding(.leading, 16)
                        let yoursToo = mine.contains(model.key(name))
                        row(yoursToo ? model.canonicalName(name) : name, icon: nil, owned: yoursToo, inGroup: true)
                    }
                }
                .transition(Theme.unfold)
            }
        }
        .lightsRows(in: Theme.squircleSmall)
        .background(Theme.tile, in: Theme.squircleSmall)
        .unfolds(in: Theme.squircleSmall)
    }

    @ViewBuilder
    private func section(_ title: String, _ names: [String], owned: Bool = true, edits: Bool = false) -> some View {
        if !names.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text(title).font(.headline)
                    Spacer(minLength: 0)
                    // Holding a name opens the same options.
                    if edits {
                        Button { withAnimation(Theme.snappy) { editing.toggle() } } label: {
                            Text(editing ? "Done" : "Edit").font(.body.weight(.semibold))
                                .rolls(editing, alignment: .trailing)
                                .frame(minWidth: Theme.tap, minHeight: Theme.tap, alignment: .trailing)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.press)
                        .padding(.vertical, -10)
                        .accessibilityLabel(editing ? "Done editing" : "Edit your exercises")
                    }
                }
                exerciseGrid {
                    ForEach(names, id: \.self) { name in
                        row(name, icon: unavailable(name) ? "slash.circle" : nil, owned: owned)
                    }
                }
            }
            .clipped()
            .slidesOver(gap: Theme.section)
        }
    }

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Preserve reading order and give long names one column as text grows.
    @ViewBuilder
    private func exerciseGrid<Rows: View>(@ViewBuilder rows: () -> Rows) -> some View {
        if hSize != .regular || typeSize.isAccessibilitySize {
            // Only the rows on screen are built: every exercise at once held up the card as it opened.
            LazyVStack(spacing: 8, content: rows)
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: Theme.group)], spacing: 8, content: rows)
        }
    }

    private func unavailable(_ name: String) -> Bool {
        model.place != .gym && model.unavailable.contains(model.key(name))
    }

    // MARK: Rows

    private func row(_ name: String, icon: String?, prefix: String = "", owned: Bool = false, inGroup: Bool = false,
                     last: Substitute? = nil) -> some View {
        // Only where Done is, over the same list.
        let edits = editing && owned && tab == .yours
        let listed = ticks && !edits && listedToday.contains(model.key(name)), on = ticks && !edits && isPicked(name)
        return Button {
            guard !HoldGate.justHeld else { return }
            if edits { optionsFor = name } else { choose(name) }
        } label: {
            HStack(spacing: Theme.group) {
                if let icon {
                    Image(systemName: icon)
                        .fontWeight(.semibold)
                        .accessibilityLabel(icon == "slash.circle" ? "Not available here" : "")
                        .accessibilityHidden(icon != "slash.circle")
                }
                // Large text: the last set goes under the name.
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(prefix)\(Text(name).fontWeight(.semibold))")
                        .font(.body)
                        .lineLimit(4).minimumScaleFactor(0.8)
                        .multilineTextAlignment(.leading)
                    if let last, typeSize.isAccessibilitySize { lastTime(last) }
                }
                Spacer(minLength: 8)
                if let last, !typeSize.isAccessibilitySize { lastTime(last) }
                if edits {
                    if model.hidden.contains(model.key(name)) {
                        Text("Hidden").font(.footnote.weight(.semibold)).foregroundStyle(Theme.mid).fixedSize()
                    }
                    Image(systemName: "ellipsis").font(.body.weight(.semibold)).accessibilityHidden(true)
                } else if listed {
                    Text("In workout").font(.footnote.weight(.semibold)).fixedSize()
                } else if ticks {
                    Image(systemName: on ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .contentTransition(.symbolEffect(.replace))
                        .accessibilityHidden(true)
                }
            }
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 16)
            .padding(.vertical, last == nil ? 0 : 6)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            // In a body part of the catalog the rows stand on that part's own tile.
            .background(inGroup ? Color.clear : Theme.tile, in: Theme.squircleSmall)
            .contentShape(Theme.squircleSmall)
        }
        // A tick has its own haptic (`picked`).
        .buttonStyle(FluidButtonStyle(haptic: !edits && (!ticks || listed),
                                       light: inGroup ? .over(AnyShape(Rectangle())) : .tile(AnyShape(Theme.squircleSmall))))
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityHint(edits ? "Opens its options" : listed ? "Goes to it" : "")
        // Hold still for Rename, Hide and Not available here, in a menu that grows out of the row.
        .modifier(HoldOptions(enabled: owned) { optionsFor = name })
        .menuSource(name, in: menuSources)
        .accessibilityAction(named: "Options") { if owned { optionsFor = name } }
        .slidesOver(gap: 8, fill: inGroup ? .clear : Theme.background)
    }

    private func options(_ name: String) -> OptionsMenu {
        let hidden = model.hidden.contains(model.key(name))
        var options = [MenuOption(title: "Rename", systemImage: "pencil") { startRename(name) }]
        options.append(.init(title: hidden ? "Show in list" : "Hide from list", systemImage: hidden ? "eye" : "eye.slash") {
            withAnimation(Theme.spring) { model.setHidden(name, !hidden) }
        })
        if cardioSpec(name) == nil {
            let timed = model.usesTime(name)
            options.append(.init(title: timed ? "Count reps" : "Count time", systemImage: timed ? "number" : "stopwatch") {
                withAnimation(Theme.spring) { model.setUsesTime(name, !timed) }
            })
        }
        if model.place != .gym {
            let gone = unavailable(name)
            options.append(.init(title: gone ? "Available here" : "Not available here",
                                 systemImage: gone ? "checkmark.circle" : "slash.circle") {
                withAnimation(Theme.spring) { model.setUnavailable(name, !gone) }
            })
        }
        return OptionsMenu(title: name, options: options)
    }

    private func startRename(_ name: String) {
        renameText = name
        renamingFrom = name
    }

    private func choose(_ name: String) {
        let pick = model.canonicalName(name)
        guard !pick.isEmpty else { return }
        if inline {
            guard cardioSpec(pick) == nil, !excludedKeys.contains(model.key(pick)) else { return }
            // The search stays as it is: the list would fill up again while its card slides away.
            onPick?(pick)
            return
        }
        if let onPick {
            onPick(pick)
            if dismissesOnPick { dismiss() }
        } else {
            // Already on the list: straight to it, and nothing ticked is lost.
            if listedToday.contains(model.key(pick)) { return addPicked(showing: pick) }
            // Ticked: the field is empty for the next name, as after Return.
            if !isPicked(pick) { search = "" }
            tick(pick)
        }
    }
}

/// Under the question whether to merge.
let mergeMessage = "Every set of the first moves into the second. You can undo it for 10 seconds. After that, a backup in Settings is the way back."

/// "Merged into Underhand Rows" or "Renamed to Rows", with Undo.
struct RenameUndoBar: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let renamed: RenamedExercise
    let margin: CGFloat

    var body: some View {
        UndoBar(text: renamed.title, icon: renamed.merged ? "arrow.triangle.merge" : "pencil",
                label: "Undo, \(renamed.from) as it was", id: renamed.id,
                // What is left of it: a card can close over a page that shows it too.
                seconds: max(0.5, RenamedExercise.time - model.now.timeIntervalSince(renamed.at)), margin: margin) {
            withAnimation(reduceMotion ? nil : Theme.spring) { model.undoRename() }
        } dismiss: { id in
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.35)) { model.clearRenameUndo(id) }
        }
    }
}

/// What to do in place of an exercise, worked out once while the card is open and the log stays as it is.
private final class SwapList {
    private var known: (name: String, text: String, hidden: [String], list: [Substitute])?

    @MainActor
    func list(of name: String, _ model: AppModel) -> [Substitute] {
        let hidden = model.prefs.hiddenExercises
        if let known, known.name == name, known.hidden == hidden, known.text == model.text { return known.list }
        // What today has anyway is under Up next.
        let today = Set(model.workoutSteps.map { model.key($0.name) })
        let list = substitutes(model.doc, model.settings, for: name, among: model.allNames.filter { cardioSpec($0) == nil },
                               excluding: today.union(model.hidden), model.now)
        known = (name, model.text, hidden, list)
        return list
    }
}

/// What is usually done on a day, worked out once while the card is open and the log stays as it is.
private final class UsualList {
    private var known: (day: String, text: String, list: [Substitute])?

    @MainActor
    func list(of day: String, _ model: AppModel) -> [Substitute] {
        if let known, known.day == day, known.text == model.text { return known.list }
        let list = usualOn(model.doc, model.settings, day: day, model.now).map {
            Substitute(name: model.canonicalName($0.name), last: $0.last, day: $0.day)
        }
        known = (day, model.text, list)
        return list
    }
}

/// What a typed name comes to, kept until another letter or a change of the log.
private final class TypedName {
    struct Reading {
        /// Nil when the name is already there.
        var new: String?
        var close: String?
    }
    private var last: (search: String, log: String, reading: Reading)?

    func reading(of search: String, log: String, make: () -> Reading) -> Reading {
        if let last, last.search == search, last.log == log { return last.reading }
        let reading = make()
        last = (search, log, reading)
        return reading
    }
}

/// The tile behind the name field: it draws back from Add as that comes out.
private struct FieldTile: View {
    let glide: SearchGlide
    let room: CGFloat
    var body: some View {
        Theme.squircleSmall.fill(Theme.tile).padding(.trailing, room * SearchFold.ease(glide.fold))
    }
}

/// Add comes up at the field's end as the field draws back from it.
private struct ComesOut: ViewModifier {
    let glide: SearchGlide
    func body(content: Content) -> some View {
        let out = SearchFold.ease(glide.fold)
        content
            .scaleEffect(0.8 + 0.2 * out, anchor: .trailing)
            .opacity(max(0, 2 * out - 1))
    }
}

private extension CatalogGroup {
    /// Last in the picker's catalog: most who open it are after a lift.
    static let cardio = CatalogGroup("Cardio", cardioCatalog)
}

/// Hold for options only where there are options to show (a catalog name has none).
private struct HoldOptions: ViewModifier {
    let enabled: Bool
    let open: () -> Void

    func body(content: Content) -> some View {
        if enabled { content.holdForOptions(open) } else { content }
    }
}

/// The name whose options are open, or which is being renamed.
private struct PickerName: Identifiable { let id: String }
