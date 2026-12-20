import DossierCore
import SwiftUI

/// Before a workout: what the app expects today to be (day, plan, options) and one dominant Start button.
/// After Finish: today's summary and a way back in.
struct HomeView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dynamicTypeSize) private var typeSize
    @ObservedObject private var plans = PlanStore.shared
    @State private var trainAnyway = false
    @State private var overrideKey: String?
    @State private var naming = false
    @State private var newDay = ""
    @State private var namingSession = false
    @State private var sessionName = ""
    @State private var planTarget: PlanTarget?
    @State private var showCardio = false
    @State private var showCooldown = false
    /// A class workout being logged from Home ("Solid Core", "Pilates"): its type, time and level card.
    @State private var showClass: String?
    /// The Today control whose choices are popped out (the workout name, the place or the effort). One at a time.
    @State private var openControl: HomeControl?
    @State private var remembered = PreparationMemory()
    /// The workout name list: the row under a held finger, the row whose actions are showing, the name being merged
    /// or renamed, the last change (for Undo), and whether merged and hidden names are listed.
    @State private var nameHighlight: Int?
    /// The name list's frame on screen and how far it is scrolled, so a finger sliding down from the name can tell
    /// which row it is over.
    @State private var nameMenuFrame: CGRect = .zero
    @State private var nameMenuScroll: CGFloat = 0
    /// The current touch on the name pulled the list open by sliding down.
    @State private var nameDragOpened = false
    @State private var nameSwipeOpen: String?
    @State private var merging: DayChoice?
    @State private var renaming: DayChoice?
    @State private var renameText = ""
    /// The name the rename card is for, kept while the card slides away.
    @State private var renameShown: DayChoice?
    @State private var undo: NameUndo?
    @State private var showSetAside = false
    @Environment(AppRoute.self) private var route
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.verticalSizeClass) private var vSize

    private var screen: ScreenSize { ScreenSize(horizontal: hSize, vertical: vSize) }

    var body: some View {
        content.task {
            HealthSync.shared.attach(model)
            await CloudSync.shared.attach(model)
        }
    }

    /// After a workout the recap, week strip and actions scroll as one page above the tabs.
    @ViewBuilder
    private var content: some View {
        GeometryReader { geo in
            let height = geo.size.height
            let tight = height < 640
            let pad = padLayout(width: geo.size.width)
            if model.workoutFinished && screen.columns && pad != .column {
                let _ = remembered.plan = nil
                Group {
                    if let pad { completedPad(pad) } else { completedColumns }
                }
                .transition(.opacity)
            } else if model.workoutFinished {
                // A new workout started from here must not bring back this morning's Start screen.
                let _ = remembered.plan = nil
                GeometryReader { room in
                    ScrollView {
                        completedWorkout(tight: tight, page: room.size.height)
                    }
                    .scrollBounceBehavior(.always)
                    .returnToTop(on: .today)
                }
                .frame(maxWidth: 640)
                .padding(.horizontal, screen.margin)
                .frame(maxWidth: .infinity)
                .transition(.opacity)
            } else if showsActiveWorkout {
                Group {
                    if let pad, pad != .column { activePad(pad) }
                    else if screen.columns && pad == nil { activeColumns }
                    else { activeWorkout(tight: tight) }
                }
                .transition(.opacity)
            } else {
                Group {
                    if let pad, pad != .column { preparationPad(pad) }
                    else if screen.columns && pad == nil { preparationColumns }
                    else { preparation(tight: tight) }
                }
                .transition(.opacity)
            }
        }
        // Finishing (with the summary off), starting and discarding a workout fade Today from one state to the next.
        .animation(Theme.spring, value: model.workoutFinished)
        .animation(Theme.spring, value: showsActiveWorkout)
        .background(Theme.background)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $trainAnyway) {
            trainToday.cardCover(isPresented: $naming) { namePrompt }.outsideCard()
        }
        .cardCover(isPresented: $showCardio, tall: true) {
            CardioCard {
                model.logCardio($0)
                showCardio = false
            }
            .environmentObject(model)
        }
        .cardCover(isPresented: $showCooldown, tall: true) {
            CooldownCard().environmentObject(model)
        }
        .cardCover(isPresented: Binding(get: { showClass != nil }, set: { if !$0 { showClass = nil } }), tall: true) {
            CardioForm(name: showClass ?? CardioActivity.pilates.title, standalone: true) {
                model.logCardio($0)
                showClass = nil
            }
            .environmentObject(model)
        }
        .planEditor($planTarget)
        .toolbar(model.inWorkout ? .hidden : .visible, for: .tabBar)
        .onChange(of: model.todayDate) { _, _ in
            trainAnyway = false
            model.restOverride = nil
            model.selectDay(nil)
        }
        .onChange(of: plans.plans[model.todayDate]) { _, _ in model.restOverride = nil }
        .onChange(of: route.tab) { _, _ in openControl = nil }
        .animation(Theme.spring, value: model.place)
        .cardCover(isPresented: Binding(get: { naming && !trainAnyway }, set: { naming = $0 })) { namePrompt }
        .cardCover(isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            if let day = renaming ?? renameShown { renamePrompt(day) }
        }
        .cardCover(isPresented: $namingSession) {
            PromptCard(title: "New workout", message: "This workout will be logged on \(newSessionDate).",
                       placeholder: "Abs, Arms, Cardio\u{2026}", text: $sessionName, actionTitle: "Start",
                       suggestions: model.workoutNames, onPick: { day in
                withAnimation(Theme.spring) { model.startSession(day) }
                sessionName = ""
                namingSession = false
            }, action: {
                let day = sessionName.trimmingCharacters(in: .whitespaces)
                if !day.isEmpty { withAnimation(Theme.spring) { model.startSession(day) } }
                sessionName = ""
                namingSession = false
            }, cancel: { sessionName = ""; namingSession = false })
        }
    }

    /// A started workout with sets (or one being continued) shows as in progress. A workout that was only started
    /// keeps the screen Start was tapped on: leaving it untouched ends it, and Today must already look that way
    /// when it slides back in, not change in view.
    private var showsActiveWorkout: Bool {
        guard model.today.started else { return false }
        if model.sessionProvisional, remembered.plan != nil, remembered.date == model.todayDate { return false }
        remembered.plan = nil
        return true
    }

    private var namePrompt: some View {
            PromptCard(title: "New day", message: "Upper, Arms, Full body\u{2026}", placeholder: "Name",
                       text: $newDay, actionTitle: "Start", suggestions: model.workoutNames, onPick: { day in
                trainAnyway = false
                withAnimation(Theme.spring) { model.start(day) }
                newDay = ""
                naming = false
            }, action: {
                let day = newDay.trimmingCharacters(in: .whitespaces)
                if !day.isEmpty { trainAnyway = false; withAnimation(Theme.spring) { model.start(day) } }
                newDay = ""
                naming = false
            }, cancel: { newDay = ""; naming = false })
    }

    // MARK: Homepage

    private func toggle(_ control: HomeControl) {
        guard !PageGesture.ownsRecentTouch else { return }
        withAnimation(Theme.spring) { openControl = openControl == control ? nil : control }
    }

    private func closeControls() {
        guard openControl != nil else { return }
        withAnimation(Theme.snappy) {
            openControl = nil
            merging = nil
            nameSwipeOpen = nil
            showSetAside = false
        }
        undo = nil
    }

    /// Gym, Apartment or Home: an icon, whose choices pop out beneath it.
    private var placeControl: some View {
        PopOutControl(name: "Place", options: [
            PopOutOption(value: Place.gym, title: "Gym", symbol: Place.gym.symbol),
            PopOutOption(value: Place.apartment, title: "Apartment", symbol: Place.apartment.symbol),
            PopOutOption(value: Place.home, title: "Home", symbol: Place.home.symbol)
        ], selection: model.place, isOpen: openControl == .place, toggle: { toggle(.place) },
           face: { place in AnyView(SymbolWheel(symbols: Place.allCases.map(\.symbol),
                                                index: Place.allCases.firstIndex(of: place) ?? 0)) }) { place in
            withAnimation(Theme.spring) {
                openControl = nil
                if place != model.place { model.setPlace(place) }
            }
        }
    }

    /// Effort: an icon, whose choices pop out beneath it.
    private var effortControl: some View {
        PopOutControl(name: "Effort", options: Effort.allCases.map {
            PopOutOption(value: $0, title: $0.title, symbol: $0.symbol)
        }, selection: model.effort, isOpen: openControl == .effort, toggle: { toggle(.effort) },
           face: { AnyView(EffortDial(effort: $0)) }, optionFace: { AnyView(EffortDial(effort: $0, size: 18, line: 1.6)) }) { effort in
            withAnimation(Theme.spring) {
                openControl = nil
                if effort != model.effort { model.chooseEffort(effort) }
            }
        }
    }

    /// The workout name with the place and effort icons at the top right. Whatever is popped out draws over the
    /// rows below, and a tap anywhere else puts it away.
    private func header(_ choice: DayChoice?, tight: Bool, resting: Bool = false) -> some View {
        HStack(alignment: .center, spacing: 8) {
            workoutPicker(choice, tight: tight, title: resting ? "Rest day" : nil)
            if model.prefs.beginnerTips {
                BeginnerTipsButton().transition(.scale.combined(with: .opacity))
            }
            // A rest day has no place or effort.
            if !resting {
                placeControl
                effortControl
            }
        }
        .background {
            if openControl != nil {
                Color.clear
                    .frame(width: 4000, height: 4000)
                    .contentShape(Rectangle())
                    .onTapGesture { closeControls() }
                    .accessibilityHidden(true)
            }
        }
        .zIndex(1)
    }

    // MARK: Before a workout

    /// Show the saved workout if there is one, even when the rotation skips that date.
    private func nextPlan(after today: DayDate) -> PlannedWorkout {
        let suggestions = model.suggestedDayTypes(through: today.adding(days: 14))
        for offset in 1...14 {
            let day = today.adding(days: offset)
            if let saved = plans.plan(on: day) {
                if !saved.isRest { return saved }
            } else if let name = suggestions[day], !isRestDay(name) {
                return model.suggestedPlan(name, on: day)
            }
        }
        // Even without a rotation there is a concrete day the user can plan.
        let tomorrow = today.adding(days: 1)
        return plans.plan(on: tomorrow) ?? PlannedWorkout(date: tomorrow, dayName: suggestions[tomorrow] ?? "", exercises: [])
    }

    private func trainingPlan(_ choice: DayChoice?) -> PlannedWorkout {
        let items = choice.map { model.plan(for: $0) } ?? []
        return PlannedWorkout(date: model.todayDate, dayName: choice?.name ?? "",
                              exercises: items.map { PlannedExercise(name: $0.name, sets: $0.sets) })
    }

    private var trainingChoices: [DayChoice] {
        var options = model.choices.filter { !isRestDay($0.name) }
        if !options.contains(where: { isCardioDay($0.name) }) {
            options.append(DayChoice(key: "cardio", name: "Cardio", last: nil, exerciseCount: 0))
        }
        // Studio classes are workouts of their own: always one tap away, unless hidden from the list.
        for activity in [CardioActivity.solidCore, .pilates] where !options.contains(where: { classActivity($0.name) == activity }) {
            let key = normalizeDay(activity.title).key ?? activity.rawValue
            if !model.prefs.hiddenDays.contains(key) {
                options.append(DayChoice(key: key, name: activity.title, last: nil, exerciseCount: 0))
            }
        }
        return options
    }

    private var currentChoice: DayChoice? {
        trainingChoices.first { $0.key == model.selectedDayKey } ?? trainingChoices.first
    }

    private func upcomingLabel(_ date: DayDate) -> String {
        date == model.todayDate ? "Today" : date == model.todayDate.adding(days: 1) ? "Tomorrow" : date.date().formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }

    /// What Today shows before a workout: rest or not, the workout, its plan and the week.
    private func preparationState() -> (resting: Bool, choice: DayChoice?, plan: PlannedWorkout, week: [WeekDay]) {
        // Started with nothing logged: what Start was tapped on (see `showsActiveWorkout`).
        let frozen = model.today.started && remembered.plan != nil
        let resting = frozen ? remembered.resting : model.restOverride ?? model.todayRest
        let choice = frozen ? remembered.choice : currentChoice
        let plan = remembered.plan.flatMap { frozen ? $0 : nil }
            ?? (resting ? nextPlan(after: model.todayDate) : trainingPlan(choice))
        let week = frozen ? remembered.week : model.weekStrip()
        if !frozen {
            remembered.resting = resting
            remembered.choice = choice
            remembered.plan = plan
            remembered.week = week
            remembered.date = model.todayDate
        }
        return (resting, choice, plan, week)
    }

    private func preparation(tight: Bool) -> some View {
        let (resting, choice, plan, week) = preparationState()
        return GeometryReader { available in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    // A rest day's title opens the same list as a workout's, so any workout is one tap (or slide) away.
                    header(resting ? nil : choice, tight: tight, resting: resting)
                    trainingNote
                    Spacer(minLength: 16)
                    planCard(plan, upcoming: resting, tight: tight)
                    Spacer(minLength: 16)
                    weekStrip(week, tight: tight, today: resting ? restDayName : choice?.name)
                    Spacer(minLength: 16)
                    preparationActions(plan, resting: resting, choice: choice)
                }
                .padding(.top, 8)
                .frame(maxWidth: .infinity, minHeight: max(0, available.size.height - 10), alignment: .topLeading)
            }
            .scrollBounceBehavior(.always)
            .returnToTop(on: .today)
            .scrollIndicators(.hidden)
            // Scrolling Today puts away whatever is popped out (the name list, place, effort).
            .onScrollPhaseChange { _, phase in if phase.isScrolling { closeControls() } }
            .padding(.bottom, 10)
            .frame(maxWidth: 640)
            .padding(.horizontal, screen.margin)
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder private var trainingNote: some View {
        let sessions = model.prefs.training(on: model.now)
        if !sessions.isEmpty {
            Label(sessions.map(\.name).joined(separator: " · "), systemImage: "figure.mixed.cardio")
                .font(.subheadline.weight(.medium)).padding(.top, 10)
        }
    }

    private func workoutName(_ title: String, tight: Bool) -> some View {
        Text(title)
            .font(.system(size: tight ? 48 : 57, weight: .bold, design: .rounded))
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .accessibilityAddTraits(.isHeader)
    }

    /// The workout name. A tap drops the app's own list of workouts from it; pressing and sliding down opens it
    /// too and lights each name under the finger with a tick, and letting go picks it. A sideways swipe steps
    /// through the names.
    private func workoutPicker(_ choice: DayChoice?, tight: Bool, title: String? = nil) -> some View {
        workoutName(title ?? choice?.name ?? "Workout", tight: tight)
        .contentShape(Rectangle())
        .gesture(nameDrag(choice))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { toggle(.name) }
        // Reserve the visible name only, then fill the row: a swipe beside it pages tabs.
        .reservesHorizontalDrag()
        .overlay(alignment: .bottomLeading) {
            ZStack(alignment: .topLeading) {
                if openControl == .name {
                    nameMenu(choice)
                        .transition(.scale(scale: 0.5, anchor: .topLeading).combined(with: .opacity))
                }
            }
            .fixedSize()
            // The list's top edge sits just under the name.
            .alignmentGuide(.bottom) { $0[.top] - 4 }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityLabel("Change workout, \(title ?? choice?.name ?? "New workout")")
    }

    /// Every row of the name list, in order: index -> its action.
    private var nameRows: [NameMenuRow] {
        let days = trainingChoices
        return merging != nil
            ? days.filter { $0.key != merging?.key }.map { .day($0) }
            : days.map { .day($0) } + [.rest, .new]
    }

    /// The list row under a point on screen, if the list is open and the point is on it.
    private func nameRow(atGlobal point: CGPoint) -> Int? {
        guard openControl == .name, nameMenuFrame.contains(point) else { return nil }
        return rowIndex(at: point.y - nameMenuFrame.minY + nameMenuScroll, merging: merging != nil, count: nameRows.count)
    }

    /// One gesture for the name: tap opens or closes the list, a slide down opens it and picks on release, a
    /// sideways swipe steps through the names.
    private func nameDrag(_ choice: DayChoice?) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { value in
                let d = value.translation
                if !nameDragOpened, d.height > 12, d.height > abs(d.width) {
                    nameDragOpened = true
                    if openControl != .name { toggle(.name) }
                }
                if nameDragOpened || openControl == .name {
                    let row = nameRow(atGlobal: value.location)
                    if row != nameHighlight { nameHighlight = row }
                }
            }
            .onEnded { value in
                let opened = nameDragOpened
                nameDragOpened = false
                let picked = nameHighlight
                nameHighlight = nil
                let rows = nameRows
                if let picked, rows.indices.contains(picked) {
                    act(rows[picked], choice: choice)
                    return
                }
                let d = value.translation
                if abs(d.width) > 38, abs(d.width) > 1.4 * abs(d.height) {
                    guard !PageGesture.ownsRecentTouch else { return }
                    let options: [String?] = trainingChoices.map { $0.key } + [nil]
                    let index = options.firstIndex(of: choice?.key) ?? options.count - 1
                    chooseName(options[(index + (d.width < 0 ? 1 : -1) + options.count) % options.count])
                    return
                }
                // A tap. A slide that opened the list and let go off it leaves the list open.
                if !opened, hypot(d.width, d.height) < 12 { toggle(.name) }
            }
    }

    private func nameMenu(_ choice: DayChoice?) -> some View {
        // Every row, in order, for the hold-and-slide: index -> its action.
        let rows = nameRows
        let extras = (undo != nil ? 1 : 0) + (merging != nil ? 1 : 0)
            + (merging == nil && hasSetAside ? 1 : 0)
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let merging {
                    HStack {
                        Text("Merge \(merging.name) into\u{2026}").font(.subheadline.weight(.semibold)).lineLimit(2)
                        Spacer(minLength: 8)
                        Button("Cancel") { withAnimation(Theme.snappy) { self.merging = nil } }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.text)
                            .frame(minHeight: Theme.tap)
                            .contentShape(Rectangle())
                            .buttonStyle(.press)
                    }
                    .padding(.horizontal, 18)
                    .frame(height: 48)
                }
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    nameMenuRow(row, choice: choice, highlighted: nameHighlight == index)
                }
                if let undo {
                    // One short line and a glass Undo, so it reads at a glance in the narrow list.
                    HStack(spacing: 8) {
                        Text(undo.title)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button("Undo") { undoNameChange(undo) }
                            .buttonStyle(.glassCapsule)
                    }
                    .padding(.leading, 18)
                    .padding(.trailing, 4)
                    .frame(height: 48)
                    .transition(.opacity)
                }
                if merging == nil && hasSetAside {
                    nameRow(showSetAside ? "Hide merged and hidden" : "Merged and hidden",
                            symbol: showSetAside ? "chevron.up" : "arrow.uturn.backward", closes: false) {
                        withAnimation(Theme.snappy) { showSetAside.toggle() }
                    }
                    if showSetAside { setAsideRows }
                }
            }
            .padding(.vertical, 6)
            .coordinateSpace(name: "nameMenu")
            // Hold, then slide over the names: each one lights up with a tick, and letting go picks it. A drag that
            // starts moving at once still scrolls the list.
            .gesture(HoldToDrag(coordinateSpace: .named("nameMenu"),
                                began: { nameHighlight = rowIndex(at: $0.y, merging: merging != nil, count: rows.count) },
                                changed: { nameHighlight = rowIndex(at: $0.y, merging: merging != nil, count: rows.count) },
                                ended: { cancelled in
                                    let picked = nameHighlight
                                    nameHighlight = nil
                                    guard !cancelled, let picked, rows.indices.contains(picked) else { return }
                                    act(rows[picked], choice: choice)
                                }))
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, y in
            nameMenuScroll = y
        }
        .frame(width: 260, height: min(CGFloat(rows.count + extras + (showSetAside ? setAsideCount : 0)) * 48 + 12, 396))
        .background(raisedFill, in: Theme.squircle)
        .overlay(Theme.squircle.strokeBorder(Theme.text.opacity(0.14), lineWidth: 1))
        .clipShape(Theme.squircle)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { nameMenuFrame = $0 }
        .sensoryFeedback(.selection, trigger: nameHighlight) { _, new in new != nil }
        .animation(Theme.snappy, value: undo?.title)
    }

    /// The row under `y` in the menu's own space (6 pt padding, 48 pt rows, the merge header first when merging).
    private func rowIndex(at y: CGFloat, merging: Bool, count: Int) -> Int? {
        let i = Int(((y - 6) / 48).rounded(.down)) - (merging ? 1 : 0)
        return (0..<count).contains(i) ? i : nil
    }

    private func act(_ row: NameMenuRow, choice: DayChoice?) {
        switch row {
        case let .day(day):
            if let merging {
                closeControls()
                let from = merging
                self.merging = nil
                if let merge = model.mergeDayName(from.name, into: day.name) {
                    withAnimation(Theme.snappy) { undo = .merge(merge) }
                    // Keep the list up, so Undo is right there.
                    withAnimation(Theme.spring) { openControl = .name }
                }
                return
            }
            closeControls()
            // Through chooseName so a rest day switches back to training.
            chooseName(day.key)
        case .rest:
            closeControls()
            chooseName(nil)
        case .new:
            closeControls()
            naming = true
        }
    }

    @ViewBuilder
    private func nameMenuRow(_ row: NameMenuRow, choice: DayChoice?, highlighted: Bool) -> some View {
        switch row {
        case let .day(day) where merging == nil:
            // Swipe left for Rename, Merge and Hide.
            NameSwipeRow(id: day.key, open: $nameSwipeOpen, actions: [
                .init(label: "Rename \(day.name)", symbol: "pencil") {
                    renameText = day.name
                    renameShown = day
                    renaming = day
                },
                .init(label: "Merge \(day.name) into another", symbol: "arrow.triangle.merge") {
                    withAnimation(Theme.snappy) { merging = day; undo = nil }
                },
                .init(label: "Hide \(day.name)", symbol: "eye.slash") {
                    withAnimation(Theme.snappy) {
                        model.setDayHidden(day.key, true)
                        undo = .hide(day.key, day.name)
                    }
                }
            ]) {
                nameRow(day.name, symbol: day.key == choice?.key ? "checkmark" : nil, highlighted: highlighted) {
                    act(row, choice: choice)
                }
            }
        case let .day(day):
            nameRow(day.name, symbol: nil, highlighted: highlighted, closes: false) { act(row, choice: choice) }
        case .rest:
            nameRow("Rest", symbol: "bed.double", highlighted: highlighted) { act(row, choice: choice) }
        case .new:
            nameRow("New workout", symbol: "plus", highlighted: highlighted) { act(row, choice: choice) }
        }
    }

    private func renamePrompt(_ day: DayChoice) -> some View {
        PromptCard(title: "Rename \(day.name)", message: "Every \(day.name) workout in your log gets the new name.",
                   placeholder: "Name", text: $renameText, actionTitle: "Rename",
                   suggestions: model.workoutNames.filter { normalizeDay($0).key != day.key }, action: {
            let new = renameText.trimmingCharacters(in: .whitespaces)
            renaming = nil
            guard !new.isEmpty, new != day.name else { return }
            let isMerge = model.choices.contains { $0.key == normalizeDay(new).key }
            withAnimation(Theme.snappy) {
                if isMerge {
                    if let merge = model.mergeDayName(day.name, into: new) { undo = .merge(merge) }
                } else {
                    model.renameDayName(day.name, to: new)
                    undo = .rename(old: day.name, new: new)
                }
            }
        }, cancel: { renaming = nil })
        }

    private var hasSetAside: Bool { !model.prefs.dayMerges.isEmpty || !model.prefs.hiddenDays.isEmpty }
    private var setAsideCount: Int { model.prefs.dayMerges.count + model.prefs.hiddenDays.count }

    /// Merges that can be undone and names that were hidden, newest first.
    @ViewBuilder private var setAsideRows: some View {
        ForEach(model.prefs.dayMerges.reversed()) { merge in
            setAsideRow("\(merge.from) \u{2192} \(merge.into)", action: "Unmerge") {
                withAnimation(Theme.snappy) { model.unmerge(merge) }
            }
        }
        ForEach(model.prefs.hiddenDays.reversed(), id: \.self) { key in
            setAsideRow("\(properName(key)) (hidden)", action: "Show") {
                withAnimation(Theme.snappy) { model.setDayHidden(key, false) }
            }
        }
    }

    private func setAsideRow(_ title: String, action: String, perform: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(action, action: perform)
                .buttonStyle(.glassCapsule)
        }
        .padding(.leading, 18)
        .padding(.trailing, 4)
        .frame(height: 48)
        .transition(.opacity)
    }

    private func undoNameChange(_ change: NameUndo) {
        withAnimation(Theme.snappy) {
            switch change {
            case let .merge(merge): model.unmerge(merge)
            case let .hide(key, _): model.setDayHidden(key, false)
            case let .rename(old, new): model.renameDayName(new, to: old)
            }
            undo = nil
        }
    }

    private func nameRow(_ title: String, symbol: String?, highlighted: Bool = false, closes: Bool = true,
                         action: @escaping () -> Void) -> some View {
        Button {
            action()
        } label: {
            HStack(spacing: 12) {
                Text(title).font(.body.weight(.semibold)).lineLimit(2)
                Spacer(minLength: 8)
                if let symbol { Image(systemName: symbol).font(.body.weight(.semibold)) }
            }
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 18)
            .frame(height: 48)
            .background(highlighted ? Theme.text.opacity(0.14) : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.fluid)
    }

    private func chooseName(_ key: String?) {
        withAnimation(Theme.snappy) {
            if trainAnyway, let key { overrideKey = key; return }
            trainAnyway = false
            model.restOverride = key == nil
            model.selectDay(key)
        }
    }

    private func editPlan(_ plan: PlannedWorkout, focus: String? = nil) {
        planTarget = PlanTarget(date: plan.date, preview: plan, focus: focus)
    }

    /// `editable`: tapping the heading opens the plan editor, tapping an exercise opens it on that exercise.
    private func planCard(_ plan: PlannedWorkout, upcoming: Bool, tight: Bool, editable: Bool = true) -> some View {
        let exercises = plan.exercises
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: 8))
        return VStack(alignment: .leading, spacing: 0) {
            if upcoming {
                Text(upcomingLabel(plan.date)).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.mid)
                    .padding(.bottom, 4)
            }
            Button { if editable { editPlan(plan) } } label: {
                layout {
                    Text(upcoming ? (plan.isRest ? "Rest day" : plan.dayName.isEmpty ? "No plan yet" : plan.dayName) : "Plan")
                        .font(upcoming ? .title2.bold() : .headline)
                        .fontDesign(.rounded)
                        .accessibilityAddTraits(.isHeader)
                    if !exercises.isEmpty {
                        Spacer(minLength: 0)
                        Text("\(countText(exercises.count))")
                            .font(.subheadline.weight(.medium)).foregroundStyle(Theme.mid)
                    }
                }
                .foregroundStyle(Theme.text)
                .contentShape(Rectangle())
            }
            .buttonStyle(.press)
            .accessibilityHint(editable ? "Edit plan" : "")
            .padding(.bottom, 12)
            if exercises.isEmpty && !plan.isRest {
                Text(isClassDay(plan.dayName) ? "Choose the class and its length when you go."
                     : isCardioDay(plan.dayName) ? "Choose the activity and duration when you train." : "Add exercises in Edit plan.")
                    .font(.subheadline).padding(.bottom, 10)
            }
            ForEach(Array(exercises.enumerated()), id: \.offset) { _, exercise in
                Divider()
                // Tap an exercise to edit it directly: the plan editor opens with it expanded.
                Button { if editable { editPlan(plan, focus: exercise.name) } } label: {
                    layout {
                        Text(properName(exercise.name)).font(.body.weight(.medium))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 8)
                        PlanTargets(name: exercise.name, sets: exercise.sets)
                            .layoutPriority(1)
                    }
                    .foregroundStyle(Theme.text)
                    .padding(.vertical, 6)
                    .frame(minHeight: tight ? 38 : 46)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.fluid)
                    .accessibilityElement(children: .combine)
                .accessibilityHint(editable ? "Edit \(properName(exercise.name)) in the plan" : "")
            }
        }
        .padding(.horizontal, 18).padding(.top, 16).padding(.bottom, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.tile, in: Theme.squircle)
    }

    private func preparationActions(_ plan: PlannedWorkout, resting: Bool, choice: DayChoice?) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        return VStack(spacing: 14) {
            layout {
                actionTile("Edit plan", "square.and.pencil", detail: resting ? upcomingLabel(plan.date) : nil) {
                    editPlan(plan)
                }
                if resting || !isCardioDay(plan.dayName) || !plan.exercises.isEmpty {
                    actionTile("Log cardio", "waveform.path.ecg", detail: resting ? "Today" : nil) { showCardio = true }
                }
            }
            if resting {
                Button("Train anyway", systemImage: "play.fill") {
                    overrideKey = trainingChoices.first { $0.key == normalizeDay(plan.dayName).key }?.key
                    trainAnyway = true
                }
                .buttonStyle(PrimaryButtonStyle(height: 74, radius: 30))
            } else {
                startButton(choice)
            }
        }
    }

    private func actionTile(_ name: String, _ symbol: String, detail: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: symbol).font(.title3.weight(.medium))
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.callout.weight(.semibold))
                    if let detail { Text(detail).font(.footnote).foregroundStyle(Theme.mid) }
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, minHeight: 65)
            .background(Theme.tile, in: Theme.squircleSmall)
        }
        .buttonStyle(.fluid)
    }

    private func startButton(_ choice: DayChoice?) -> some View {
        Button(choice.map { "Start \($0.name)" } ?? "New workout", systemImage: "play.fill") {
            openControl = nil
            guard let choice else { naming = true; return }
            trainAnyway = false
            if let activity = classActivity(choice.name), model.plan(for: choice).isEmpty {
                showClass = activity.title
            } else if isCardioDay(choice.name), model.plan(for: choice).isEmpty {
                showCardio = true
            } else {
                withAnimation(Theme.spring) { model.start(choice.name) }
            }
        }
        .buttonStyle(PrimaryButtonStyle(height: 74, radius: 30))
    }

    /// Choosing an extra workout doesn't edit tomorrow or turn the rest day into a saved plan.
    private var trainToday: some View {
        let choice = trainingChoices.first { $0.key == overrideKey } ?? currentChoice
        return VStack(alignment: .leading, spacing: 14) {
            Text("Train today").font(.headline)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header(choice, tight: true)
                    planCard(trainingPlan(choice), upcoming: false, tight: true, editable: false)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            startButton(choice)
            Button("Keep rest day") { trainAnyway = false }
                .buttonStyle(GlassCapsuleStyle(fullWidth: true))
        }
        .padding(screen.margin)
        .frame(maxWidth: 640)
        .presentationDetents([.large])
        .presentationBackground(Theme.background)
    }

    private func weekStrip(_ days: [WeekDay], tight: Bool, today: String?) -> some View {
        HStack(spacing: 4) {
            ForEach(days, id: \.date) { day in
                Button {
                    route.openDay(day.date)
                } label: {
                    WeekCell(day: day, todayName: today, tight: tight, colors: model.dayColorsShown)
                }
                .buttonStyle(.fluid)
            }
        }
    }

    private func countText(_ n: Int) -> String { n == 1 ? "1 exercise" : "\(n) exercises" }

    /// Home while a workout is underway shows what the Workout screen doesn't: time in, sets done of the day's
    /// target, what is still to do, and the week. The set-by-set list lives on the Workout screen only.
    private func activeWorkout(tight: Bool) -> some View {
        GeometryReader { room in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    activeHeader(tight: tight)
                    let left = remainingSteps
                    scoreTiles()
                        .padding(.top, tight ? 14 : 20)
                    Spacer(minLength: 14)
                    stillToDo(left)
                    Spacer(minLength: 14)
                    weekStrip(model.weekStrip(), tight: tight, today: model.today.day)
                }
                .padding(.top, tight ? 4 : 10)
                .padding(.bottom, 8)
                // A short day fills the page, so the week strip sits just above the button.
                .frame(minHeight: max(room.size.height, 1), alignment: .top)
            }
            .scrollBounceBehavior(.basedOnSize)
            .returnToTop(on: .today)
            .safeAreaInset(edge: .bottom, spacing: 12) { backToWorkout(tight: tight) }
        }
        .padding(.bottom, 10)
        .frame(maxWidth: 640)
        .padding(.horizontal, screen.margin)
        .frame(maxWidth: .infinity)
    }

    /// The workout's name, its date top right, and how it is going ("In progress · started 6:10 PM").
    private func activeHeader(tight: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                workoutName(model.today.day ?? "Workout", tight: tight)
                Spacer(minLength: 0)
                // The workout's date, top right while it is underway.
                Text(model.todayDate.date().formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.mid)
                    .fixedSize()
            }
            let bouts = model.todayCardio
            let started = model.sessionStartedAt.map { "started \($0.formatted(date: .omitted, time: .shortened))" }
            let cardio = bouts.isEmpty ? nil : "\(jsNumber(bouts.reduce(0) { $0 + $1.minutes })) min cardio"
            Text((["In progress"] + [started, cardio].compactMap { $0 }).joined(separator: " · "))
                .font(.subheadline.weight(.medium))
        }
    }

    private func backToWorkout(tight: Bool) -> some View {
        Button {
            model.atHome = false
        } label: {
            Label(previousSessionDate.map { "Back to workout · \($0)" } ?? "Back to workout",
                  systemImage: "play.fill")
        }
        .buttonStyle(PrimaryButtonStyle(height: tight ? 56 : 68, radius: 30))
    }

    // MARK: Two columns (a turned iPhone, an iPad, a foldable open)

    /// Two columns side by side, each scrolling on its own when it runs past the height: Today's main column
    /// on the left (name, week, actions), its list on the right.
    private func columns<Left: View, Right: View>(@ViewBuilder left: @escaping (Bool) -> Left,
                                                  @ViewBuilder right: () -> Right) -> some View {
        HStack(alignment: .top, spacing: Theme.section) {
            FillOrScroll { fill in
                VStack(alignment: .leading, spacing: 0) { left(fill) }
                    .padding(.top, 8)
                    .padding(.bottom, 10)
            }
            .frame(maxWidth: .infinity)
            ScrollView {
                right()
                    .padding(.top, 8)
                    .padding(.bottom, 10)
            }
            .scrollBounceBehavior(.basedOnSize)
            .returnToTop(on: .today)
            .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, screen.margin)
    }

    /// Before a workout: the name, week and Start on the left; the plan on the right.
    private var preparationColumns: some View {
        let (resting, choice, plan, week) = preparationState()
        return columns { fill in
            header(resting ? nil : choice, tight: true, resting: resting)
            trainingNote
            Spacer(minLength: 14)
            weekStrip(week, tight: true, today: resting ? restDayName : choice?.name)
            if fill { Spacer(minLength: 14) } else { Color.clear.frame(height: 14) }
            preparationActions(plan, resting: resting, choice: choice)
        } right: {
            planCard(plan, upcoming: resting, tight: true)
        }
    }

    /// During a workout: time and sets, the week and Back to workout on the left; what is still to do on the right.
    private var activeColumns: some View {
        columns { fill in
            activeHeader(tight: true)
            scoreTiles().padding(.top, 14)
            Spacer(minLength: 14)
            weekStrip(model.weekStrip(), tight: true, today: model.today.day)
            if fill { Spacer(minLength: 14) } else { Color.clear.frame(height: 14) }
            backToWorkout(tight: true)
        } right: {
            stillToDo(remainingSteps)
        }
    }

    /// After Finish: the name, the week and the actions on the left; every set of the workout on the right.
    private var completedColumns: some View {
        let byRow = model.prefs.finishedLayout == FinishedLayout.rows
        let total = byRow ? recapLineCount : model.loggedSteps.count
        return columns { fill in
            Button { openCompleted() } label: {
                workoutName(model.today.day ?? "Workout", tight: true)
            }
            .buttonStyle(.press)
            .accessibilityHint("Show this workout in History")
            trainingNote
            if let date = previousSessionDate {
                Text("Last night · \(date)").font(.subheadline.weight(.semibold))
            }
            Spacer(minLength: 14)
            weekStrip(model.weekStrip(), tight: true, today: nil)
            completedActions.padding(.top, 14)
        } right: {
            finishedCard(byRow: byRow, shown: total, total: total, roomy: !byRow)
        }
        .animation(Theme.spring, value: model.prefs.finishedLayout)
    }

    // MARK: iPad (regular width and height)

    /// How Today is laid out on an iPad or a foldable's open screen.
    private enum PadLayout: String {
        /// Two columns, both starting at the top: the name and the list on the left, the week and the actions on
        /// the right.
        case top = "A"
        /// One column in the middle, as on the phone.
        case column = "B"
        /// Two columns; the week at the top right and the actions at the bottom right, by the thumb.
        case thumb = "C"
    }

    /// The iPad layout for this window, or nil on a turned iPhone (short), which keeps its own two columns. A narrow
    /// split or the largest text sizes get the single column.
    private func padLayout(width: CGFloat) -> PadLayout? {
        guard screen.wide && !screen.short else { return nil }
        if width < 700 || typeSize.isAccessibilitySize { return .column }
        // Temporary, for the layout previews: `-padHome B` at launch.
        return UserDefaults.standard.string(forKey: "padHome").flatMap { PadLayout(rawValue: $0) } ?? .top
    }

    private func padPage<Head: View, Main: View, Week: View, Actions: View>(
        _ layout: PadLayout, @ViewBuilder head: () -> Head, @ViewBuilder main: () -> Main,
        @ViewBuilder week: () -> Week, @ViewBuilder actions: () -> Actions
    ) -> some View {
        HStack(alignment: .top, spacing: 32) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    head()
                    main().padding(.top, 20)
                }
                .padding(.top, 8)
                .padding(.bottom, 16)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            .returnToTop(on: .today)
            .onScrollPhaseChange { _, phase in if phase.isScrolling { closeControls() } }
            .frame(maxWidth: .infinity)
            // The name's list drops over the right column too.
            .zIndex(1)
            VStack(spacing: 16) {
                week()
                if layout == .thumb { Spacer(minLength: 16) }
                actions()
            }
            .padding(.top, 20)
            .padding(.bottom, 16)
            .frame(maxWidth: 400, maxHeight: layout == .thumb ? .infinity : nil, alignment: .top)
        }
        .frame(maxWidth: 1040)
        .padding(.horizontal, screen.margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func preparationPad(_ layout: PadLayout) -> some View {
        let (resting, choice, plan, week) = preparationState()
        return padPage(layout) {
            header(resting ? nil : choice, tight: false, resting: resting)
            trainingNote
        } main: {
            planCard(plan, upcoming: resting, tight: false)
        } week: {
            weekStrip(week, tight: false, today: resting ? restDayName : choice?.name)
        } actions: {
            preparationActions(plan, resting: resting, choice: choice)
        }
    }

    private func activePad(_ layout: PadLayout) -> some View {
        padPage(layout) {
            activeHeader(tight: false)
            scoreTiles().padding(.top, 20)
        } main: {
            stillToDo(remainingSteps)
        } week: {
            weekStrip(model.weekStrip(), tight: false, today: model.today.day)
        } actions: {
            backToWorkout(tight: false)
        }
    }

    private func completedPad(_ layout: PadLayout) -> some View {
        let byRow = model.prefs.finishedLayout == FinishedLayout.rows
        let total = byRow ? recapLineCount : model.loggedSteps.count
        return padPage(layout) {
            Button { openCompleted() } label: {
                workoutName(model.today.day ?? "Workout", tight: false)
            }
            .buttonStyle(.press)
            .accessibilityHint("Show this workout in History")
            trainingNote
            if let date = previousSessionDate {
                Text("Last night · \(date)").font(.subheadline.weight(.semibold))
            }
        } main: {
            finishedCard(byRow: byRow, shown: total, total: total, roomy: !byRow)
        } week: {
            weekStrip(model.weekStrip(), tight: false, today: nil)
        } actions: {
            completedActions
        }
        .animation(Theme.spring, value: model.prefs.finishedLayout)
    }

    /// One strength exercise of today's workout with sets still to do.
    private struct LeftStep: Identifiable {
        let name: String
        let logged: Int
        let target: Int
        var id: String { name }
        var left: Int { max(target - logged, 0) }
    }

    /// Strength sets logged today, and the day's target: the plan's (or the usual) set count for each exercise,
    /// never below what was logged. Cardio is left out.
    private var setTotals: (done: Int, target: Int) {
        model.workoutSteps.filter { cardioSpec($0.name) == nil }.reduce((0, 0)) { sum, step in
            (sum.0 + step.sets, sum.1 + max(step.sets, model.targetCount(step.name)))
        }
    }

    /// In workout order, the exercises not yet at their target.
    private var remainingSteps: [LeftStep] {
        model.workoutSteps
            .filter { cardioSpec($0.name) == nil }
            .map { LeftStep(name: $0.name, logged: $0.sets, target: model.targetCount($0.name)) }
            .filter { $0.left > 0 }
    }

    private func scoreTiles() -> some View {
        let totals = setTotals
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            // Once a minute is enough for whole minutes.
            TimelineView(.everyMinute) { context in
                let start = model.sessionStartedAt
                let minutes = start.map { max(Int(context.date.timeIntervalSince($0) / 60), 0) }
                scoreTile("Time", value: minutes.map(elapsedValue) ?? "\u{2013}", unit: minutes.map { $0 >= 60 ? " h" : " min" },
                          detail: start.map { "since \($0.formatted(date: .omitted, time: .shortened))" } ?? "Start not saved")
            }
            let percent = totals.target > 0 ? Int((Double(totals.done) / Double(totals.target) * 100).rounded()) : nil
            scoreTile("Sets", value: "\(totals.done)", unit: totals.target > 0 ? " of \(totals.target)" : nil,
                      detail: percent.map { "\($0)% done" } ?? (totals.done == 1 ? "set logged" : "sets logged"),
                      dimUnit: true)
        }
    }

    /// 42 min, or 1:12 h past the hour.
    private func elapsedValue(_ minutes: Int) -> String {
        minutes < 60 ? "\(minutes)" : String(format: "%d:%02d", minutes / 60, minutes % 60)
    }

    private func scoreTile(_ label: String, value: String, unit: String?, detail: String, dimUnit: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.subheadline.weight(.medium)).foregroundStyle(Theme.mid)
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(value)
                    .font(.system(size: 44, weight: .bold, design: .rounded))
                    .contentTransition(.numericText())
                    .animation(Theme.snappy, value: value)
                if let unit {
                    Text(unit)
                        .font(.system(.title2, design: .rounded).weight(.semibold))
                        .foregroundStyle(dimUnit ? Theme.mid : Theme.text)
                }
            }
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            Text(detail).font(.footnote.weight(.medium)).foregroundStyle(Theme.mid)
        }
        .padding(.horizontal, 18).padding(.vertical, 15)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.tile, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    /// The rest of today's plan. A tap goes straight to that exercise.
    private func stillToDo(_ left: [LeftStep]) -> some View {
        let current = model.current.map(model.key)
        let sets = left.reduce(0) { $0 + $1.left }
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Still to do").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                if sets > 0 {
                    Text(Format.setCount(sets)).font(.subheadline.weight(.medium)).foregroundStyle(Theme.mid)
                }
            }
            .frame(minHeight: 44)
            if left.isEmpty {
                Divider()
                Text("Every planned set is done.")
                    .font(.body)
                    .foregroundStyle(Theme.mid)
                    .frame(minHeight: 46)
            }
            ForEach(left) { step in
                Divider()
                Button {
                    if model.current.map(model.key) != model.key(step.name) { model.select(step.name) }
                    model.atHome = false
                } label: {
                    HStack(spacing: 8) {
                        if current == model.key(step.name) {
                            Circle().fill(Theme.accent).frame(width: 8, height: 8)
                                .accessibilityLabel("Now")
                        }
                        Text(properName(step.name)).font(.body.weight(.medium))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 8)
                        if step.logged > 0 {
                            Text(step.left == 1 ? "1 set left" : "\(step.left) sets left")
                                .font(.subheadline).foregroundStyle(Theme.mid)
                        } else {
                            targetPill(step)
                        }
                    }
                    .foregroundStyle(Theme.text)
                    .frame(minHeight: tightRows ? 40 : 46)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.fluid)
                .accessibilityHint("Go to \(properName(step.name))")
            }
        }
        .padding(.horizontal, 18).padding(.top, 4).padding(.bottom, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.tile, in: Theme.squircle)
    }

    private var tightRows: Bool { remainingSteps.count > 5 }

    /// "3 × 12" in the plan's dashed outline when every planned set has the same reps, else the set count.
    private func targetPill(_ step: LeftStep) -> some View {
        let planned = model.plannedSets(step.name) ?? []
        let reps = planned.first.map(\.count)
        let same = planned.count == step.target && reps.map { r in r > 0 && planned.allSatisfy { $0.count == r && !$0.failure } } == true
        return Text(same ? "\(step.target) \u{00D7} \(jsNumber(reps ?? 0))" : Format.setCount(step.target))
            .font(.subheadline.weight(.medium))
            .monospacedDigit()
            .foregroundStyle(Theme.mid)
            .padding(.horizontal, 9).padding(.vertical, 3)
            .overlay(Capsule().strokeBorder(Theme.mid, style: StrokeStyle(lineWidth: 1, dash: [3, 2.5])))
            .fixedSize()
    }

    private var newSessionDate: String {
        model.now.formatted(.dateTime.month(.abbreviated).day())
    }

    /// Before 4 a.m. the last session may still belong to the preceding calendar day.
    private var previousSessionDate: String? {
        let now = model.now
        guard let entry = todayEntry(model.doc, now),
              entry.month != Calendar.current.component(.month, from: now)
                || entry.day != Calendar.current.component(.day, from: now) else { return nil }
        return DayDate(now).adding(days: -1).date().formatted(.dateTime.month(.abbreviated).day())
    }

    private func openCompleted(_ exercise: String? = nil) {
        guard let entry = model.currentEntry, let day = model.history.last(where: { $0.entry == entry }) else { return }
        route.showWorkout(day, exercise: exercise)
    }

    /// One screen, no scrolling: the workout name, the Completed card, the week strip and the actions, sized to end
    /// right above the tabs. Sets in a line drops to a compact card first; then a recap too long for the space ends
    /// in a "+N more" row (the full list is in History).
    private func completedWorkout(tight: Bool, page: CGFloat) -> some View {
        let byRow = model.prefs.finishedLayout == FinishedLayout.rows
        let total = byRow ? recapLineCount : model.loggedSteps.count
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Button { openCompleted() } label: {
                    workoutName(model.today.day ?? "Workout", tight: tight)
                }
                .buttonStyle(.press)
                .accessibilityHint("Show this workout in History")
                trainingNote
                if let date = previousSessionDate {
                    Text("Last night · \(date)").font(.subheadline.weight(.semibold))
                }
                Spacer(minLength: 14)
                // The first that fits: everything, then one line (or exercise) fewer at a time.
                ViewThatFits(in: .vertical) {
                    if !byRow { finishedCard(byRow: false, shown: total, total: total, roomy: true) }
                    ForEach(Array(stride(from: total, through: 0, by: -1)), id: \.self) { shown in
                        finishedCard(byRow: byRow, shown: shown, total: total, roomy: false)
                    }
                }
                Spacer(minLength: 14)
                weekStrip(model.weekStrip(), tight: tight, today: nil)
                completedActions
                    .padding(.top, 14)
            }
            .padding(.top, 8)
            .padding(.bottom, 12)
            // Exactly the page, so the card is offered only the room left over. At accessibility sizes nothing
            // fits anyway: let it grow and scroll.
            .frame(height: typeSize.isAccessibilitySize ? nil : max(page, 1), alignment: .top)
            .frame(minHeight: max(page, 1), alignment: .top)
        }
        .animation(Theme.spring, value: model.prefs.finishedLayout)
    }

    /// Set by set: every warm-up, set and cardio entry is one line of the card.
    private var recapLineCount: Int {
        model.loggedSteps.reduce(0) { sum, step in
            let lift = step.lift.map { lift in
                lift.sets.count + (model.currentEntry.map { model.warmups(entry: $0, lift.name).count } ?? 0)
            } ?? 0
            return sum + lift + step.bouts.count
        }
    }

    /// `shown` lines (Set by set) or exercises (Sets in a line) of `total`; the rest are counted in a last row.
    private func finishedCard(byRow: Bool, shown: Int, total: Int, roomy: Bool) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        let steps = model.loggedSteps
        return VStack(alignment: .leading, spacing: 0) {
            Button { openCompleted() } label: {
                layout {
                    Text("Completed").font(.headline)
                    Spacer(minLength: 4)
                    if !model.today.exercises.isEmpty {
                        Text("\(countText(model.today.exercises.count))")
                            .font(.subheadline.weight(.medium)).foregroundStyle(Theme.mid)
                    }
                }
                .contentShape(Rectangle())
                .frame(minHeight: Theme.tap)
            }
            .buttonStyle(.press)
            .accessibilityHint("Show this workout in History")
            if byRow {
                let budgets = lineBudgets(steps, shown: shown)
                ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
                    if budgets[index] > 0 { stepRows(step, lines: budgets[index]) }
                }
            } else {
                ForEach(Array(steps.prefix(shown))) { step in stepLine(step, roomy: roomy) }
            }
            if shown < total {
                Button { openCompleted() } label: {
                    VStack(alignment: .leading, spacing: 0) {
                        Divider()
                        Text(verbatim: byRow ? "+\(total - shown) more" : "+\(total - shown) more \(total - shown == 1 ? "exercise" : "exercises")")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.mid)
                            .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.press)
                .accessibilityHint("Show this workout in History")
            }
        }
        .padding(.horizontal, 18).padding(.top, 4).padding(.bottom, byRow ? 7 : 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.tile, in: Theme.squircle)
    }

    /// How many of each step's lines fit in `shown`, in order.
    private func lineBudgets(_ steps: [AppModel.LoggedStep], shown: Int) -> [Int] {
        var left = shown
        return steps.map { step in
            let warm = step.lift.flatMap { lift in model.currentEntry.map { model.warmups(entry: $0, lift.name).count } } ?? 0
            let lines = warm + (step.lift?.sets.count ?? 0) + step.bouts.count
            let take = min(lines, left)
            left -= take
            return take
        }
    }

    /// Set by set (option A): the exercise, then one tight numbered line per set, up to `lines` lines.
    @ViewBuilder
    private func stepRows(_ step: AppModel.LoggedStep, lines: Int) -> some View {
        let warmups = step.lift.flatMap { lift in model.currentEntry.map { model.warmups(entry: $0, lift.name) } } ?? []
        let liftLines = step.lift.map { warmups.count + $0.sets.count } ?? 0
        if let exercise = step.lift, liftLines > 0 {
            Button {
                openCompleted(exercise.key)
            } label: {
                VStack(alignment: .leading, spacing: 0) {
                    recapRow(exercise.name, exercise.sets.isEmpty ? "Warm-up" : Format.setCount(exercise.sets.count), minHeight: 38)
                    WarmupLines(name: exercise.name, sets: Array(warmups.prefix(lines)))
                        .padding(.bottom, warmups.isEmpty ? 0 : 6)
                    ForEach(Array(exercise.sets.prefix(max(0, lines - warmups.count)).enumerated()), id: \.offset) { index, set in
                        HStack(spacing: 10) {
                            Text("\(index + 1)").font(.caption2.bold())
                                .frame(width: 22, height: 22)
                                .background(Theme.text.opacity(0.12), in: Circle())
                            Text(Format.set(model.scale(for: exercise.name).set(set), units: model.unit(exercise.name))).font(.subheadline.monospacedDigit())
                        }
                        .padding(.bottom, 6)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.fluid)
            .accessibilityHint("Show sets in History")
        }
        ForEach(Array(step.bouts.prefix(max(0, lines - liftLines)).enumerated()), id: \.offset) { _, entry in
            boutRow(entry)
        }
    }

    /// Sets in a line (option B): the exercise, then its sets as small pills that wrap.
    @ViewBuilder
    private func stepLine(_ step: AppModel.LoggedStep, roomy: Bool) -> some View {
        if let exercise = step.lift {
            let scale = model.scale(for: exercise.name)
            let unit = model.unit(exercise.name)
            let warmups = model.currentEntry.map { model.warmups(entry: $0, exercise.name) } ?? []
            let weighed = (warmups + exercise.sets).contains { if case .number = $0.weight { return true } else { return false } }
            Button {
                openCompleted(exercise.key)
            } label: {
                VStack(alignment: .leading, spacing: 0) {
                    Divider()
                    HStack(alignment: .firstTextBaseline) {
                        Text(exercise.name).font(roomy ? .title3.weight(.medium) : .body.weight(.medium))
                        Spacer()
                        Text(verbatim: exercise.sets.isEmpty ? "Warm-up" : Format.setCount(exercise.sets.count) + (weighed ? " · \(unit)" : ""))
                            .foregroundStyle(Theme.mid)
                    }
                    .font(.subheadline)
                    .padding(.top, roomy ? 20 : 13)
                    PillFlow(spacing: roomy ? 10 : 8) {
                        ForEach(Array(warmups.enumerated()), id: \.offset) { _, set in
                            setPill("W " + Format.short(scale.set(set)), dim: true, roomy: roomy)
                        }
                        ForEach(Array(exercise.sets.enumerated()), id: \.offset) { _, set in
                            setPill(Format.short(scale.set(set)), dim: false, roomy: roomy)
                        }
                    }
                    .padding(.top, roomy ? 13 : 9)
                    .padding(.bottom, roomy ? 22 : 14)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.fluid)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(([exercise.name] + exercise.sets.map { Format.set(scale.set($0), units: unit) }).joined(separator: ", "))
            .accessibilityHint("Show sets in History")
        }
        ForEach(Array(step.bouts.enumerated()), id: \.offset) { _, entry in boutRow(entry) }
    }

    private func setPill(_ text: String, dim: Bool, roomy: Bool) -> some View {
        Text(text)
            .font((roomy ? Font.body : Font.subheadline).weight(.medium).monospacedDigit())
            .foregroundStyle(dim ? Theme.mid : Theme.text)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, roomy ? 14 : 12).padding(.vertical, roomy ? 8 : 5)
            .background(Theme.text.opacity(0.1), in: Capsule())
    }

    private func boutRow(_ entry: CardioEntry) -> some View {
        Button { openCompleted() } label: {
            VStack(alignment: .leading, spacing: 6) {
                Divider()
                Text(entry.name).font(.headline)
                Text(entry.summary).font(.subheadline.monospacedDigit())
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: Theme.tap, alignment: .leading)
            .padding(.vertical, 6).contentShape(Rectangle())
        }
        .buttonStyle(.press)
    }

    /// Continue is the one main action (solid, like Start); New workout and Log cardio are smaller glass beside
    /// each other, so the three never read as equals.
    private var completedActions: some View {
        VStack(spacing: 10) {
            Button {
                withAnimation(Theme.spring) { model.resume() }
            } label: {
                Label(previousSessionDate.map { "Continue workout · \($0)" } ?? "Continue workout",
                      systemImage: "play.fill")
            }
            .buttonStyle(PrimaryButtonStyle(height: 56, radius: 21))
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
            layout {
                Button { namingSession = true } label: {
                    Label("New workout", systemImage: "plus")
                }
                .accessibilityLabel(Text(verbatim: previousSessionDate == nil ? "New workout" : "New workout, \(Format.spokenDate(newSessionDate))"))
                Button("Log cardio", systemImage: "waveform.path.ecg") { showCardio = true }
                // Settings > Finished workout > Cooldown button. Small on purpose: an extra, not the next step.
                if model.prefs.cooldownButton {
                    Button { showCooldown = true } label: {
                        Image(systemName: "figure.cooldown")
                    }
                    .buttonStyle(GlassCircleStyle(size: 46))
                    .accessibilityLabel("Cooldown")
                    .transition(.scale.combined(with: .opacity))
                }
            }
            .buttonStyle(GlassSquircleStyle(height: 46, radius: 18))
            .animation(Theme.snappy, value: model.prefs.cooldownButton)
            .multilineTextAlignment(.center)
        }
    }

    @ViewBuilder
    private func recapRow(_ name: String, _ value: String, minHeight: CGFloat = 45) -> some View {
        Divider()
        HStack(alignment: .firstTextBaseline) {
            Text(name).font(.body.weight(.medium))
            Spacer()
            Text(value).foregroundStyle(Theme.mid).multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
        .frame(minHeight: minHeight)
        .accessibilityElement(children: .combine)
    }
}

/// Both views use the same order and selection. Never substitute a planned set for a logged one.
struct WorkoutList: View {
    @EnvironmentObject private var model: AppModel
    var onNote: ((String, String?) -> Void)? = nil
    var onDelete: ((String, Int) -> Void)? = nil
    let choose: (String) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var frames: [String: CGRect] = [:]
    @State private var lifted: String?
    @State private var consumedPress = false
    @State private var destination = 0
    @State private var translation: CGFloat = 0
    @State private var holdStart: CGFloat = 0

    var body: some View {
        let steps = model.workoutSteps
        let bouts = model.todayCardio
        let current = model.current.map(model.key)
        let plan = model.choices.first { $0.key == normalizeDay(model.today.day ?? "").key }.map { model.plan(for: $0) } ?? []
        let keys = steps.map { model.key($0.name) }
        ScrollViewReader { scroll in
            VStack(spacing: 10) {
                ForEach(steps, id: \.name) { step in
                    let key = model.key(step.name)
                    let lift = model.today.exercises.first { $0.key == key }
                    let logged = lift?.sets ?? []
                    let planned = plan.first { model.key($0.name) == key }?.sets ?? []
                    let cardio = bouts.filter { model.key($0.name) == key }
                    let selected = current == key
                    let card = Button {
                        if !consumedPress { choose(step.name) }
                    } label: {
                        row(step.name, selected: selected, logged: logged, planned: planned, cardio: cardio)
                    }
                        // No press darkening: a hold (to reorder) must not look like a change.
                        .buttonStyle(StillButtonStyle())
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityAction(named: "Move up") {
                            if let i = keys.firstIndex(of: key), i > 0 { model.moveStep(key, to: i - 1) }
                        }
                        .accessibilityAction(named: "Move down") {
                            if let i = keys.firstIndex(of: key), i + 1 < keys.count { model.moveStep(key, to: i + 1) }
                        }
                    Group {
                        // Swipe left: a short swipe writes a note, a long one deletes (no "..." button).
                        if let onNote, let onDelete, !logged.isEmpty {
                            NoteDeleteSwipe(noteLabel: lift?.note == nil ? "Add note" : "Edit note",
                                            deleteLabel: "Delete \(step.name)",
                                            onNote: { onNote(step.name, lift?.note) },
                                            onDelete: { onDelete(step.name, logged.count) }) { card }
                        } else {
                            card
                        }
                    }
                    .contentShape(Rectangle())
                    // UIKit long press: a drag that starts on the card scrolls; only a still hold lifts it.
                    .gesture(HoldToDrag(coordinateSpace: .named("workoutRows"),
                                        began: { beginReorder(key, keys, at: $0.y) },
                                        changed: { moveReorder(key, keys, to: $0.y, scroll) },
                                        ended: { endReorder(key, cancelled: $0) }))
                    .offset(y: offset(key, keys))
                    .zIndex(lifted == key ? 1 : 0)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("workoutRows")) } action: {
                        frames[key] = $0
                    }
                    .id(key)
                }
            }
            .coordinateSpace(name: "workoutRows")
            .animation(reduceMotion ? nil : Theme.snappy, value: keys)
            .onDisappear { if lifted != nil { lifted = nil; model.endReorder() } }
        }
    }

    private func offset(_ key: String, _ keys: [String]) -> CGFloat {
        guard let lifted, let from = keys.firstIndex(of: lifted), let i = keys.firstIndex(of: key),
              let height = frames[lifted]?.height else { return 0 }
        if lifted == key { return translation }
        if i > from && i <= destination { return -height - 10 }
        if i < from && i >= destination { return height + 10 }
        return 0
    }

    private func beginReorder(_ key: String, _ keys: [String], at y: CGFloat) {
        guard lifted == nil, let from = keys.firstIndex(of: key) else { return }
        consumedPress = true
        model.beginReorder()
        lifted = key
        destination = from
        holdStart = y
        translation = 0
    }

    private func moveReorder(_ key: String, _ keys: [String], to y: CGFloat, _ scroll: ScrollViewProxy) {
        guard lifted == key, let from = keys.firstIndex(of: key), let frame = frames[key] else { return }
        translation = y - holdStart
        // Cross the neighbor’s original midpoint, then require 12 points of reverse travel.
        let mids = keys.map { Double(frames[$0]?.midY ?? .infinity) }
        guard mids.allSatisfy(\.isFinite) else { return }
        let next = reorderDestination(mids: mids, from: from, current: destination, center: Double(frame.midY + translation))
        if next != destination {
            withAnimation(reduceMotion ? nil : Theme.snappy) { destination = next }
            scroll.scrollTo(keys[next])
        }
    }

    private func endReorder(_ key: String, cancelled: Bool) {
        guard lifted == key else { return }
        lifted = nil
        // Held and let go in place: nothing changed, so no pin and no new time on the row.
        if !cancelled, model.workoutSteps.map({ model.key($0.name) }).firstIndex(of: key) != destination {
            model.moveStep(key, to: destination)
        }
        model.endReorder()
        // The row's button sees the same release; keep it from selecting after a reorder.
        DispatchQueue.main.async { consumedPress = false }
    }

    private func row(_ name: String, selected: Bool, logged: [SetInput], planned: [SetInput],
                     cardio: [CardioEntry]) -> some View {
        let count = model.targetCount(name)
        let sets = logged.isEmpty ? planned : logged
        let done = !cardio.isEmpty || (!logged.isEmpty && logged.count >= count)
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(name).font(.headline)
                    // When it was last logged or changed, so a pinned (dragged) exercise is easy to tell apart.
                    if let at = model.lastActivity(name) {
                        Text(at, format: .dateTime.hour().minute())
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Theme.mid)
                            .accessibilityLabel("Last changed \(at.formatted(date: .omitted, time: .shortened))")
                    }
                    Spacer(minLength: 2)
                    if selected {
                        Text("Now").font(.subheadline.bold())
                    } else if done {
                        Image(systemName: "checkmark").font(.subheadline.bold()).accessibilityLabel("Done")
                    }
                }
                if let entry = model.currentEntry {
                    WarmupLines(name: name, sets: model.warmups(entry: entry, name))
                }
                if !cardio.isEmpty {
                    ForEach(Array(cardio.enumerated()), id: \.offset) { _, bout in Text(bout.summary) }
                } else if !sets.isEmpty {
                    let prefix = logged.isEmpty ? "Planned" : count > 0 ? "\(logged.count) of \(count) sets" : Format.setCount(logged.count)
                    if logged.isEmpty && sets.allSatisfy({ $0 == sets.first }) {
                        Text("\(Format.setCount(count)) of \(sets[0].countText) reps" +
                             (Format.weight(model.scale(for: name).set(sets[0]), units: model.unit(name)).map { " at \($0)" } ?? ""))
                    } else {
                        Text(prefix)
                        ForEach(sets.indices, id: \.self) { i in
                            // Indented under the count, so the sets read as belonging to it.
                            Text(Format.set(model.scale(for: name).set(sets[i]), units: model.unit(name)))
                                .padding(.leading, 16)
                        }
                    }
                } else if cardioSpec(name) == nil {
                    Text("No sets logged")
                }
            }
            .font(.subheadline)
            .monospacedDigit()
            .multilineTextAlignment(.leading)
        }
        .foregroundStyle(Theme.text)
        .padding(.horizontal, 18).padding(.vertical, 14)
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
        .background(selected ? Theme.text.opacity(0.17) : Theme.tile, in: Theme.squircleSmall)
        .overlay {
            if selected { Theme.squircleSmall.strokeBorder(Theme.text, lineWidth: 1.5) }
        }
        .contentShape(Theme.squircleSmall)
    }
}

extension Effort {
    var title: String {
        switch self {
        case .full: return "Normal"
        case .maintain: return "Maintain"
        case .light: return "Light"
        }
    }

    /// A fuller gauge for a harder day.
    var symbol: String {
        switch self {
        case .full: return "gauge.with.dots.needle.100percent"
        case .maintain: return "gauge.with.dots.needle.50percent"
        case .light: return "gauge.with.dots.needle.33percent"
        }
    }
}

// MARK: - Today's pop-out controls

private enum HomeControl { case name, place, effort }

/// A row of the workout name list.
private enum NameMenuRow: Identifiable {
    case day(DayChoice), rest, new
    var id: String {
        switch self {
        case let .day(d): return "day-" + d.key
        case .rest: return "rest"
        case .new: return "new"
        }
    }
}

/// The last change to a workout name, for the list's Undo.
private enum NameUndo {
    case merge(DayMerge)
    case hide(String, String)
    case rename(old: String, new: String)

    var title: String {
        switch self {
        case let .merge(m): return "Merged into \(m.into)"
        case .hide: return "Hidden"
        case let .rename(_, new): return "Renamed to \(new)"
        }
    }
}

/// The fill of something drawn over a tile (the name list, a popped-out choice): one step lighter than the tile.
private let raisedFill = Color(uiColor: .tertiarySystemBackground)

/// What Home showed before Start (see `HomeView.showsActiveWorkout`). A reference, so writing it while the
/// screen is drawn never redraws anything.
private final class PreparationMemory {
    var resting = false
    var choice: DayChoice?
    var plan: PlannedWorkout?
    var week: [WeekDay] = []
    var date: DayDate?
}

private struct PopOutOption<Value: Hashable> {
    let value: Value
    let title: String
    let symbol: String
}

/// An icon-only control. A tap pops its choices out of it as mini buttons, one under the other; tapping one picks
/// it and they go back in. No menu and no sheet.
private struct PopOutControl<Value: Hashable>: View {
    let name: String
    let options: [PopOutOption<Value>]
    let selection: Value
    let isOpen: Bool
    let toggle: () -> Void
    /// Draws the current choice on the icon so a change moves (the place rolls, the effort needle turns). Without
    /// it the symbol is swapped.
    var face: ((Value) -> AnyView)? = nil
    /// Draws a choice in the popped-out list, so it matches `face`.
    var optionFace: ((Value) -> AnyView)? = nil
    let choose: (Value) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let step: CGFloat = 50

    var body: some View {
        let current = options.first { $0.value == selection } ?? options[0]
        Button(action: toggle) {
            Group {
                if let face { face(current.value) }
                else { Image(systemName: current.symbol).contentTransition(.symbolEffect(.replace)) }
            }
                .font(.body.weight(.semibold))
                .foregroundStyle(isOpen ? Theme.onText : Theme.text)
                .frame(width: Theme.tap, height: Theme.tap)
                .background(isOpen ? Theme.text : Theme.tile, in: Circle())
        }
        .buttonStyle(.fluid)
        .accessibilityLabel("\(name), \(current.title)")
        .accessibilityHint("Shows the choices")
        .overlay(alignment: .bottomTrailing) {
            VStack(alignment: .trailing, spacing: step - Theme.tap) {
                if isOpen {
                    ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                        mini(option).transition(pop(index))
                    }
                }
            }
            .fixedSize()
            // The first choice sits just under the icon.
            .alignmentGuide(.bottom) { $0[.top] - (step - Theme.tap) }
        }
    }

    /// Each choice grows out of the icon and travels down to its place, the nearest one first.
    private func pop(_ index: Int) -> AnyTransition {
        guard !reduceMotion else { return .opacity }
        return AnyTransition.scale(scale: 0.2, anchor: .topTrailing)
            .combined(with: .offset(y: -CGFloat(index + 1) * step))
            .combined(with: .opacity)
            .animation(Theme.spring.delay(Double(index) * 0.03))
    }

    private func mini(_ option: PopOutOption<Value>) -> some View {
        let selected = option.value == selection
        return Button { choose(option.value) } label: {
            HStack(spacing: 8) {
                Text(option.title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                Group {
                    if let optionFace { optionFace(option.value) }
                    else { Image(systemName: option.symbol) }
                }
                .font(.subheadline.weight(.semibold)).frame(width: 24)
            }
            .foregroundStyle(selected ? Theme.onText : Theme.text)
            .padding(.leading, 16)
            .padding(.trailing, 10)
            .frame(height: Theme.tap)
            .background(selected ? Theme.text : raisedFill, in: Capsule())
            .overlay {
                if !selected { Capsule().strokeBorder(Theme.text.opacity(0.14), lineWidth: 1) }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.fluid)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}


struct Stat: View {
    let value: String
    let label: String
    /// The number behind `value`, so digits roll in the right direction.
    var number: Double?

    private var transition: ContentTransition {
        number.map { ContentTransition.numericText(value: $0) } ?? .numericText()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value)
                .font(.largeTitle.bold())
                .fontDesign(.rounded)
                .monospacedDigit()
                .contentTransition(transition)
            Text(label)
                .font(.footnote.weight(.semibold))
        }
    }
}

enum Format {
    /// "11/28" -> "Nov 28".
    static func date(_ md: String) -> String {
        let parts = md.split(separator: "/").compactMap { Int($0) }
        guard parts.count == 2, (1...12).contains(parts[0]) else { return md }
        return Calendar.current.shortMonthSymbols[parts[0] - 1] + " \(parts[1])"
    }

    static func weight(_ w: Weight?) -> String {
        switch w {
        case nil: return "BW"
        case .max: return "Max"
        case let .number(n): return jsNumber(n)
        }
    }

    /// "290 lb for 4 reps", "60 lb each for 10 reps", "Max for 6 reps", "10 reps", "315 lb for 1 rep".
    static func set(_ s: SetInput, units: String = "lb") -> String {
        let reps = s.repsPhrase
        // "95 lb to failure", "95 lb for 8 reps".
        let joiner = s.failure ? " " : " for "
        switch s.weight {
        case nil: return s.failure ? "To failure" : reps
        case .max: return "Max" + joiner + reps
        case let .number(n): return "\(jsNumber(n)) \(units)\(s.pair ? " each" : "")" + joiner + reps
        }
    }

    /// Only the weight a set starts at, for Home: "185 lb", "35 lb each" for a pair, "Max"; nil for bodyweight.
    static func weight(_ s: SetInput, units: String = "lb") -> String? {
        switch s.weight {
        case nil: return nil
        case .max: return "Max"
        case let .number(n): return "\(jsNumber(n)) \(units)\(s.pair ? " each" : "")"
        }
    }

    private static let monthNames = ["January", "February", "March", "April", "May", "June", "July", "August",
                                     "September", "October", "November", "December"]

    /// "Dec 2" -> "December 2", for VoiceOver. Anything else comes back as it was.
    static func spokenDate(_ short: String) -> String {
        let parts = short.split(separator: " ", maxSplits: 1).map(String.init)
        guard parts.count == 2,
              let month = monthNames.first(where: { $0.lowercased().hasPrefix(parts[0].lowercased()) && parts[0].count == 3 })
        else { return short }
        return "\(month) \(parts[1])"
    }

    /// "↑ 18 since Sep" -> "up 18 since Sep", for VoiceOver.
    static func spokenChange(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{2191} ", with: "up ").replacingOccurrences(of: "\u{2193} ", with: "down ")
    }

    /// "3 sets".
    static func setCount(_ n: Int) -> String { n == 1 ? "1 set" : "\(n) sets" }

    /// A set in a pill: "185 × 8", "60s × 10" for a pair, "Max × 6", "95 × F" to failure, "12 reps" for bodyweight.
    static func short(_ s: SetInput) -> String {
        let reps = s.failure ? "F" : s.countText
        guard let weight = s.weightText else { return s.failure ? "Failure" : s.repsPhrase }
        return "\(weight)\(s.pair ? "s" : "") × \(reps)"
    }
}

/// Pills in rows that wrap to the width they are given.
struct PillFlow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews)
        let width = rows.map { $0.width }.max() ?? 0
        let height = rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews) {
            var x = bounds.minX
            for index in row.items {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var items: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, _ subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = row.items.isEmpty ? size.width : row.width + spacing + size.width
            if !row.items.isEmpty && needed > width {
                rows.append(row)
                row = Row()
            }
            row.width = row.items.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.items.append(index)
        }
        if !row.items.isEmpty { rows.append(row) }
        return rows
    }
}

/// A planned exercise's sets, one line each: the weight and the reps to aim for, the reps underlined.
private struct PlanTargets: View {
    @EnvironmentObject private var model: AppModel
    let name: String
    let sets: [SetInput]

    /// The heaviest planned weight, when the sets don't all share one weight (a top set and back-offs). Nil for
    /// straight sets, where every set is the top set and saying so would only add words.
    private var topWeight: Double? {
        let weights = Set(sets.compactMap { $0.weight?.value })
        return weights.count > 1 ? weights.max() : nil
    }

    var body: some View {
        let scale = model.scale(for: name)
        let unit = model.unit(name)
        let top = topWeight
        VStack(alignment: .trailing, spacing: 6) {
            if sets.isEmpty {
                Text("No sets yet").font(.subheadline)
            }
            // Every planned set on its own line, weight then reps, in the order they'll be done. The heaviest
            // set of a top-set-and-back-off plan starts with "Top"; straight sets get no label.
            ForEach(Array(sets.enumerated()), id: \.offset) { _, planned in
                let set = scale.set(planned)
                let isTop = top != nil && planned.weight?.value == top
                HStack(spacing: 8) {
                    // Each piece keeps its one-line size, so a long name squeezes the name, never the numbers.
                    Text([isTop ? "Top" : nil, Format.weight(set, units: unit) ?? "Bodyweight"]
                        .compactMap { $0 }.joined(separator: " · "))
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .fixedSize()
                    RepsTarget(reps: set.reps)
                }
            }
        }
        .monospacedDigit()
        .fixedSize()
        .accessibilityElement(children: .combine)
        .accessibilityLabel(sets.map { (top != nil && $0.weight?.value == top ? "top set " : "target ") + Format.set(scale.set($0), units: unit) }.joined(separator: ", "))
    }
}

/// Target reps, underlined so they read as a target and not as something already done. Every underline is as
/// wide as "00 reps", so they line up in one column down the card whatever the number.
private struct RepsTarget: View {
    let reps: Int

    var body: some View {
        ZStack {
            Text("00 reps").hidden()
            Text(reps == 1 ? "1 rep" : "\(reps) reps")
        }
        .font(.footnote.weight(.semibold))
        .lineLimit(1)
        .fixedSize()
        .padding(.bottom, 4)
        .overlay(alignment: .bottom) {
            Capsule().fill(Theme.text).frame(height: 1.5)
        }
    }
}

// MARK: - Week strip

private struct WeekCell: View {
    let day: WeekDay
    let todayName: String?
    let tight: Bool
    /// Settings > Workout colors > Color: each workout in its own color (nil: Plain). Today's tile stays as it is.
    let colors: DayColors?

    private var state: WeekDay.State {
        if day.isToday, let todayName {
            return isRestDay(todayName) ? .rest : .planned(todayName)
        }
        return day.state
    }

    private var spoken: String {
        let date = day.date.date().formatted(.dateTime.weekday(.wide).month(.wide).day())
        switch state {
        case let .done(name): return "\(date), \(name), done"
        case let .planned(name): return "\(date), \(name)"
        case .rest: return "\(date), rest day"
        case .none: return "\(date), nothing planned"
        }
    }

    private func tint(_ name: String) -> Color? { day.isToday ? nil : colors?.color(name) }

    /// A done day's color, washed over its tile.
    private var doneTint: Color? {
        if case let .done(name) = state { return tint(name) }
        return nil
    }

    /// The workout's name in a chip: solid once done, dashed while planned (the Plan card's mark for a target).
    /// Plain and Color differ only in color.
    private func chip(_ name: String, done: Bool) -> some View {
        let ink = day.isToday ? Theme.onText : Theme.text
        let color = tint(name)
        return Text(name.split(separator: " ").first.map(String.init) ?? name)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(color ?? (done || day.isToday ? ink : Theme.mid))
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background { if done { Capsule().fill((color ?? ink).opacity(color == nil ? 0.16 : 0.26)) } }
            .overlay {
                if !done {
                    Capsule().strokeBorder((color ?? ink).opacity(0.75), style: StrokeStyle(lineWidth: 1, dash: [2.5, 2]))
                }
            }
            .padding(.horizontal, 2)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 17, style: .continuous)
        VStack(spacing: 5) {
            Text(day.date.date().formatted(.dateTime.weekday(.narrow))).font(.caption.weight(.medium))
            Text("\(day.date.day)").font(.body.bold()).fontDesign(.rounded)
            Group {
                switch state {
                case let .done(name): chip(name, done: true)
                case let .planned(name): chip(name, done: false)
                case .rest: Text("Rest").foregroundStyle(day.isToday ? Theme.onText : Theme.mid).padding(.vertical, 2)
                case .none: Text(" ").padding(.vertical, 2)
                }
            }
            .font(.caption2.weight(.semibold))
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .foregroundStyle(day.isToday ? Theme.onText : Theme.text)
        .frame(maxWidth: .infinity, minHeight: tight ? 68 : 80)
        .background {
            shape.fill(day.isToday ? Theme.text : Theme.tile)
            if let tint = doneTint { shape.fill(tint.opacity(0.2)) }
        }
        .contentShape(shape)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(day.isToday ? [.isButton, .isSelected] : .isButton)
        .accessibilityHint("Opens this day in History")
    }
}

struct FinishedExercise: Identifiable {
    let entry: Int
    let name: String
    var id: String { "\(entry)-\(name)" }
}

