import DossierCore
import SwiftUI

/// Before a workout: what the app expects today to be (day, plan, options) and one dominant Start button.
/// After Finish: today's summary and a way back in.
struct HomeView: View {
    @PageModel private var model: AppModel
    @Environment(\.dynamicTypeSize) private var typeSize
    private var plans: PlanStore { model.plans }
    private var goals: GoalStore { model.goals }
    @State private var trainAnyway = false
    @State private var overrideKey: String?
    @State private var naming = false
    @State private var newDay = ""
    @State private var namingSession = false
    @State private var sessionName = ""
    @State private var showCardio = false
    @State private var showCooldown = false
    /// A class workout being logged from Home ("Solid Core", "Pilates"): its type, time and level card.
    /// The Today control whose choices are out (the workout name, the place or the effort), one at a time. Read only
    /// by the menus themselves (see `MenuState`).
    @State private var menus = MenuState<HomeControl>()
    @State private var placePick = MenuPick<Place>()
    @State private var effortPick = MenuPick<Effort>()
    @State private var remembered = PreparationMemory()
    @State private var visit = Visit()
    /// How far down the name list may reach: over nothing that is pinned, so its last row can be tapped.
    @State private var listFloor = ListFloor()
    /// The day temporarily shown in the main card.
    @State private var peek = DayPeek()
    /// The name on its way as it is swiped.
    @State private var nameSlide = NameSlide()
    /// The current touch on the name pulled the list open by sliding down.
    @State private var nameDragOpened = false
    /// The workout name list: the row whose actions are showing, the name being merged or renamed, and the last
    /// change (for Undo).
    @State private var nameSwipeOpen: String?
    @State private var merging: DayChoice?
    @State private var renaming: DayChoice?
    /// The name the rename card is for, kept while the card slides away.
    @State private var renameShown: DayChoice?
    @State private var undo: NameUndo?
    /// The card that edits the list itself.
    @State private var editingList = false
    /// Height of the Start / Train anyway button pinned under Today's plan, so a short day still fills the page.
    @State private var pinnedActionHeight: CGFloat = Theme.actionHeight
    @Environment(AppRoute.self) private var route
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.verticalSizeClass) private var vSize
    /// Finishes the workout, a forgotten one as ended then: the summary comes up, as after Finish on the Workout tab.
    let onFinish: (Date?) -> Void
    @State private var showSaveProblem = false
    /// An iPhone SE, or an iPhone Duo closed (as `tight`, without what stands over the page).
    @State private var shortPage = false
    @State private var headlineVisible = false
    @State private var perchVisible = false

    private var screen: ScreenSize { ScreenSize(horizontal: hSize, vertical: vSize) }

    var body: some View {
        // The page starts under the card, so nothing on it is covered.
        VStack(spacing: 0) {
            if model.saveBlocked != nil {
                Group {
                    if shortPage, let why = model.saveBlocked {
                        // A small phone keeps its room for the page: one line, and the card on a tap.
                        Button { showSaveProblem = true } label: {
                            Text(SaveProblemCard.title(why))
                                .font(.headline)
                                .lineLimit(2).minimumScaleFactor(0.8)
                                .frame(maxWidth: .infinity, minHeight: Theme.tap)
                                .padding(.horizontal, Theme.inset)
                                .background(Theme.tile, in: Theme.squircle)
                                .contentShape(Theme.squircle)
                        }
                        .buttonStyle(.press)
                        .accessibilityHint("Shows what you can do")
                    } else {
                        SaveProblemCard()
                            .padding(.horizontal, Theme.inset).padding(.vertical, Theme.block)
                            .background(Theme.tile, in: Theme.squircle)
                    }
                }
                .frame(maxWidth: 640)
                .padding(.horizontal, screen.margin)
                .padding(.vertical, 8)
                .transition(Theme.unfold)
            }
            content
        }
        .onGeometryChange(for: Bool.self) { $0.size.height < 660 } action: { shortPage = $0 }
        .animation(changeOver, value: model.saveBlocked)
        // Back from another tab, Today slides in as it now is.
        .onAppear { visit.appear() }
        .onDisappear { visit.leave() }
        .cardCover(isPresented: $showSaveProblem) { SaveProblemSheet().environmentObject(model) }
        .task {
            HealthSync.shared.attach(model)
            await CloudSync.shared.attach(model)
        }
    }

    /// After a workout the recap, week strip and actions scroll as one page above the tabs.
    @ViewBuilder
    private var content: some View {
        GeometryReader { geo in
            let height = geo.size.height
            // Under 660: an iPhone SE, and an iPhone Duo closed (678 pt, less the tab bar).
            let tight = height < 660
            let pad = screen.pairs(in: geo) && !typeSize.isAccessibilitySize
            let stacked = Fold.of(geo).above != nil
            let finished = showsFinished
            // Kept out of sight while a second workout is underway: it is Today again if all of that is taken back.
            if finished || keepsFinished {
                Held(still: !model.workoutFinished) {
                    if pad {
                        completedPad(stacked: stacked)
                    } else if screen.columns && !regular {
                        completedColumns
                    } else {
                        GeometryReader { room in
                            ScrollView {
                                completedWorkout(tight: tight, page: room.size.height)
                                    // Inside: a ScrollView cuts at its own edge, and today's check stands out past
                                    // the week's when today is the last day in it.
                                    .padding(.horizontal, screen.margin)
                            }
                            .scrollBounceBehavior(.always)
                            .returnToTop(on: .today)
                            .clearsClock()
                        }
                        .frame(maxWidth: 640 + 2 * screen.margin)
                        .frame(maxWidth: .infinity)
                    }
                }
                .equatable()
                .opacity(finished ? 1 : 0)
                .allowsHitTesting(finished)
                .accessibilityHidden(!finished)
                // The second workout's own finished page comes in as a new one.
                .id(remembered.session)
                .transition(Theme.settle)
            }
            if finished {
                EmptyView()
            } else if showsActiveWorkout {
                Group {
                    if pad { activePad(stacked: stacked) }
                    else if screen.columns && !regular { activeColumns }
                    else { activeWorkout(tight: tight) }
                }
                .transition(Theme.settle)
            } else {
                Group {
                    if model.idleRestDay { illustratedRest(paired: pad, tight: tight) }
                    else if pad { preparationPad(stacked: stacked) }
                    else if regular && !typeSize.isAccessibilitySize { preparationUpright }
                    else if screen.columns && !regular { preparationColumns }
                    else { preparation(tight: tight) }
                }
                .transition(Theme.settle)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { listFloor.page = $0 }
        // Finishing (with the summary off), starting and discarding a workout move Today from one state to the next.
        .animation(changeOver, value: model.workoutFinished)
        .animation(changeOver, value: showsActiveWorkout)
        // A new day coming up with the app open: its plan and the week strip change over, never in one frame.
        .animation(changeOver, value: model.todayDate)
        .showsDayPeek(peek)
        .background(Theme.background)
        // See SettingsScreen: a large title keeps its room even in a hidden bar.
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .navigationBar)
        .cardCover(isPresented: $trainAnyway, tall: true) {
            trainToday.cardCover(isPresented: $naming) { namePrompt }
                .cardCover(isPresented: $editingList, tall: true) { DayListCard().environmentObject(model) }
                .cardCover(isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                    if let day = renaming ?? renameShown { renamePrompt(day) }
                }
        }
        .cardCover(isPresented: $showCardio, tall: true) {
            CardioCard { entry in
                withAnimation(Theme.spring) { model.logCardio(entry) }
                showCardio = false
            }
            .environmentObject(model)
        }
        .cardCover(isPresented: $showCooldown, tall: true) {
            CooldownCard().environmentObject(model)
        }
        .cardCover(item: $model.classToLog, tall: true) { ClassLogCard(name: $0.name).environmentObject(model) }
        .toolbar(model.inWorkout ? .hidden : .visible, for: .tabBar)
        .onChange(of: model.todayDate) { _, _ in
            trainAnyway = false
            model.restOverride = nil
            model.selectDay(nil)
        }
        .onChange(of: plans.plans[model.todayDate]) { _, _ in model.restOverride = nil }
        .onChange(of: route.tab) { _, _ in menus.open = nil }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            finishPicks()
        }
        .animation(Theme.spring, value: model.place)
        .cardCover(isPresented: Binding(get: { naming && !trainAnyway }, set: { naming = $0 })) { namePrompt }
        .cardCover(isPresented: Binding(get: { editingList && !trainAnyway }, set: { editingList = $0 }), tall: true) {
            DayListCard().environmentObject(model)
        }
        .cardCover(isPresented: Binding(get: { renaming != nil && !trainAnyway }, set: { if !$0 { renaming = nil } })) {
            if let day = renaming ?? renameShown { renamePrompt(day) }
        }
        .cardCover(isPresented: $namingSession) {
            PromptCard(title: "New workout", message: "This workout will be logged on \(newSessionDate).",
                       placeholder: "Abs, Arms, Cardio\u{2026}", text: $sessionName, actionTitle: "Start",
                       suggestions: model.workoutNames, onPick: { day in
                withAnimation(Theme.spring) { model.begin(day, newSession: true) }
                namingSession = false
            }, action: {
                let day = sessionName.trimmingCharacters(in: .whitespaces)
                if !day.isEmpty { withAnimation(Theme.spring) { model.begin(day, newSession: true) } }
                namingSession = false
            }, cancel: { namingSession = false })
        }
    }

    /// How Today goes from one state to the next: in view, a move. What changed behind another tab is only drawn as
    /// Today slides in, and has no move then: the old Start button rode in over the clock and left half way.
    /// The short wait is for the new page to be built: that took the move's first frames, and it began with a jump.
    private var changeOver: Animation? { visit.settled && route.todayStands ? Theme.spring.delay(0.06) : nil }

    /// A started workout with sets (or one being continued) shows as in progress. A workout that was only started
    /// keeps the screen Start was tapped on: leaving it untouched ends it, and Today must already look that way
    /// when it slides back in, not change in view.
    private var showsActiveWorkout: Bool {
        guard model.today.started else { return false }
        // Also after a set was logged and taken back: leaving ends such a workout too.
        return !model.sessionProvisional
    }

    /// The day's workout is done. A second one started from there, with nothing logged, leaves this page as it was.
    private var showsFinished: Bool {
        if model.workoutFinished {
            // A new workout started from here must not bring back this morning's Start screen.
            remembered.plan = nil
            remembered.finished = model.todayDate
            remembered.session = model.sessionID
            return true
        }
        // Deleted, or the day started over: its page is not coming back.
        if !model.today.started { remembered.finished = nil }
        return model.sessionProvisional && keepsFinished
    }

    /// Another workout is underway on the day of a finished one.
    private var keepsFinished: Bool {
        model.sessionActive && remembered.finished == model.todayDate && remembered.session != model.sessionID
    }

    private var namePrompt: some View {
            PromptCard(title: "New workout", message: "Upper, Arms, Full body\u{2026}", placeholder: "Name",
                       text: $newDay, actionTitle: "Start", suggestions: model.workoutNames, onPick: { day in
                trainAnyway = false
                withAnimation(Theme.spring) { model.begin(day) }
                naming = false
            }, action: {
                let day = newDay.trimmingCharacters(in: .whitespaces)
                if !day.isEmpty { trainAnyway = false; withAnimation(Theme.spring) { model.begin(day) } }
                naming = false
            }, cancel: { naming = false })
    }

    // MARK: Homepage

    private func toggle(_ control: HomeControl) {
        guard !PageGesture.ownsRecentTouch else { return }
        menus.open = menus.open == control ? nil : control
    }

    private func closeControls() {
        if menus.open != nil { menus.open = nil }
    }

    /// A place or effort just picked, on the page now.
    private func finishPicks() {
        placePick.finish()
        effortPick.finish()
    }

    /// The name list is back in the name: the next time it opens, it opens fresh. Done as it closed, its rows changed
    /// under it on the way.
    private func nameMenuClosed() {
        merging = nil
        nameSwipeOpen = nil
        undo = nil
    }

    /// A name picked in the list: the page takes it on, then the list goes back into the name. Both begun in one
    /// step, the menu's first frames went into laying out the new plan.
    private func pick(_ change: () -> Void) {
        change()
        CalmFrame.run { closeControls() }
    }

    /// Gym, Apartment, Home or a place of the user's own: an icon, whose choices pop out beneath it.
    private var placeControl: some View {
        let places = model.places
        return PopOutControl(name: "Place", options: places.map {
            PopOutOption(value: $0, title: $0.title, symbol: model.symbol($0))
        }, selection: model.place, picked: placePick, menus: menus, control: .place, toggle: { toggle(.place) },
           face: { place in AnyView(SymbolWheel(symbols: places.map(model.symbol),
                                                index: places.firstIndex(of: place) ?? 0)) }) { place in
            placePick.pick(place) {
                if place != model.place { withAnimation(Theme.spring) { model.setPlace(place) } }
            }
            closeControls()
        }
    }

    /// Effort: an icon, whose choices pop out beneath it.
    private var effortControl: some View {
        PopOutControl(name: "Effort", options: Effort.allCases.map {
            PopOutOption(value: $0, title: $0.title, symbol: $0.symbol, line: $0.line)
        }, selection: model.effort, picked: effortPick, menus: menus, control: .effort, toggle: { toggle(.effort) },
           face: { AnyView(EffortDial(effort: $0)) }, optionFace: { AnyView(EffortDial(effort: $0, size: 18, line: 1.6)) }) { effort in
            effortPick.pick(effort) {
                if effort != model.effort { withAnimation(Theme.spring) { model.chooseEffort(effort) } }
            }
            closeControls()
        }
    }

    /// The workout name with the place and effort icons at the top right. Whatever is popped out draws over the
    /// rows below, and a tap anywhere else puts it away.
    private func header(_ choice: DayChoice?, tight: Bool, resting: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // A past workout to do again (History), until it is started or planned otherwise.
            if !resting, let day = choice.flatMap({ model.repeatedDay($0.key) }) {
                Text("Today \u{00B7} from \(Format.shortDay(day, now: model.todayDate))")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.mid)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(Theme.unfold)
            }
            HStack(alignment: .center, spacing: 8) {
                workoutPicker(choice, tight: tight, title: resting ? restTitle : nil)
                if model.prefs.beginnerTips {
                    BeginnerTipsButton().transition(Theme.grow())
                }
                if resting, let trip = model.tripToday { AwayButton(trip: trip).transition(Theme.grow()) }
                // A rest day has no place or effort.
                if !resting {
                    placeControl.transition(Theme.grow())
                    effortControl.transition(Theme.grow())
                }
            }
            .background { MenuBackdrop(state: menus, close: closeControls) }
            // Its lists open over what is around it.
            .zIndex(1)
        }
        .zIndex(1)
    }

    // MARK: Illustrated Today

    private var canMove: Bool {
        route.tab == .today && route.todayPlan == nil && peek.open == nil && menus.open == nil
            && !showCardio && !trainAnyway && !naming && !editingList && renaming == nil
            && !namingSession && !showSaveProblem && !showCooldown && model.classToLog == nil
    }

    /// Reserve both panes (or the whole phone column) on the first layout pass.
    /// Only the scrolling region gives up height to long phrases or plan names.
    @ViewBuilder private func illustratedRest(paired: Bool, tight: Bool) -> some View {
        let (_, choice, plan, week) = preparationState()
        let scene = RestDayRotation.scene(on: model.todayDate)
        if paired {
            PairedPanes {
                GeometryReader { area in
                    ScrollView {
                        restHeadline(scene, width: area.size.width, height: area.size.height)
                            .frame(minHeight: area.size.height)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .onScrollPhaseChange { _, phase in if phase.isScrolling { closeControls() } }
                }
                .paneInset()
            } secondary: {
                restColumn(plan, choice, week, scene, tight: tight, showHeading: false)
                    .paneInset()
            }
            .padding(.horizontal, 10)
        } else {
            restColumn(plan, choice, week, scene, tight: tight, showHeading: true)
                .frame(maxWidth: 560)
                .padding(.horizontal, screen.margin)
                .frame(maxWidth: .infinity)
        }
    }

    private func restColumn(_ plan: PlannedWorkout, _ choice: DayChoice?, _ week: [WeekDay],
                            _ scene: RestScene, tight: Bool, showHeading: Bool) -> some View {
        VStack(spacing: Theme.near) {
            GeometryReader { area in
                ScrollView {
                    VStack(spacing: 0) {
                        if showHeading {
                            if scene.style != .week { Spacer(minLength: 0) }
                            restHeadline(scene, width: area.size.width,
                                         height: area.size.height - (tight ? scene.style == .week ? 140 : 132 : 150))
                                .zIndex(1)
                            trainingNote
                        }
                        // The dog on the week reaches above the next workout's button.
                        Spacer(minLength: scene.style == .week ? area.size.width * 0.18 : 8)
                        WeekStrip(days: week, today: restDayName, tight: tight, big: false, plan: nil,
                                  perch: AnyView(upcoming(plan, week, scene, area.size.width)),
                                  // The dog's paws and tail hang over the tiles' upper edge: they stay off the letters.
                                  headroom: scene.style == .week ? 7 : 0)
                        if typeSize.isAccessibilitySize {
                            preparationTiles(plan, resting: true).padding(.top, Theme.block)
                        }
                    }
                    .frame(width: area.size.width)
                    .frame(minHeight: area.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.hidden)
                .returnToTop(on: .today)
                .onScrollPhaseChange { _, phase in if phase.isScrolling { closeControls() } }
            }
            // With the 8 between the buttons, the week stands 16 above them.
            .padding(.bottom, Theme.block - Theme.near)
            if !typeSize.isAccessibilitySize {
                preparationTiles(plan, resting: true, height: tight ? Theme.secondHeight : 56)
            }
            preparationPrimary(plan, resting: true, choice: choice)
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { listFloor.button = $0 }
                .onDisappear { listFloor.button = .infinity }
        }
        .padding(.bottom, Theme.block)
    }

    private func restHeadline(_ scene: RestScene, width: CGFloat, height: CGFloat) -> some View {
        let phrase = RestDayPhrases.phrase(for: model.todayDate)
        let beside = scene.style == .steps && phrase.count <= 15 && typeSize <= .large && width >= 320
        let room = height - (beside ? 0 : 45) - (scene.style == .week ? width * 0.18 : 0)
        let scale = min(width / 360, max(0.56, room / scene.height))
        let inline = beside && scale >= 0.88
        let title = RestIllustration(scene: scene, active: canMove && headlineVisible,
                                     part: scene.style == .week ? .title : .whole)
        return VStack(alignment: scene.style == .lettering ? .center : .leading, spacing: 12) {
            Color.clear
                .overlay { title.allowsHitTesting(false) }
                .frame(width: 360 * scale, height: scene.height * scale)
                .overlay(alignment: .bottomLeading) {
                    if inline {
                        Text(phrase).font(.subheadline.weight(.semibold))
                            .frame(width: 115 * scale, height: 78 * scale, alignment: .leading)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { toggle(.name) }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(inline ? "Rest day, \(phrase)" : "Rest day")
                .accessibilityValue(scene.accessibilityDescription)
                .accessibilityHint("Change workout")
                .accessibilityAddTraits([.isButton, .isHeader])
                .accessibilityAction { toggle(.name) }
                .background { MenuBackdrop(state: menus, close: closeControls) }
                .overlay(alignment: .topLeading) {
                    GeometryReader { geo in
                        let drop = min(74, geo.size.height / 2)
                        StateMenu(state: menus, key: .name, onClosed: nameMenuClosed) {
                            nameMenu(nil, from: CGRect(x: 0, y: -drop / 2, width: geo.size.width, height: 0),
                                     room: listFloor.y(inCard: trainAnyway) - geo.frame(in: .global).minY - drop - 8)
                        }
                        .fixedSize()
                        .offset(y: drop)
                    }
                }
                .onScrollVisibilityChange(threshold: 0.01) { headlineVisible = $0 }
                .zIndex(1)
            if !inline {
                Text(phrase).font(.title3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(Theme.text)
        .frame(maxWidth: .infinity)
        .weekdayCard()
    }

    private func upcoming(_ plan: PlannedWorkout, _ week: [WeekDay], _ scene: RestScene, _ width: CGFloat) -> some View {
        let ledge = scene.style == .week
        let name = plan.isRest ? "Rest day" : plan.dayName.isEmpty ? "No plan yet" : plan.dayName
        let k = max(1, width) / 360
        let saturday = week.firstIndex { $0.date.weekday() == 7 } ?? 6
        // Ends where the dog begins, wherever Saturday puts it.
        let beside = min(width * 0.5, (scene.body.x + RestScene.shift(saturday: saturday, gap: 4 / k)) * k - 8)
        return Button { editPlan(plan) } label: {
            Text("\(upcomingLabel(plan.date)) · \(name)")
                .font(.subheadline.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 6).padding(.vertical, 4)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(ledge ? Theme.tile : Color.clear, in: Theme.squircleSmall)
                .contentShape(Rectangle())
        }
        .buttonStyle(.press)
        .frame(width: ledge ? beside : width)
        .frame(maxWidth: .infinity, alignment: ledge ? .leading : .center)
        .padding(.bottom, 6)
        .overlay {
            if ledge {
                RestIllustration(scene: scene, active: canMove && perchVisible, part: .pet, saturday: saturday)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .onScrollVisibilityChange(threshold: 0.01) { perchVisible = $0 }
        .zIndex(1)
    }

    // MARK: Before a workout

    private var restTitle: String { model.tripToday == nil ? "Rest day" : "Away" }

    /// Show the saved workout if there is one, even when the rotation skips that date.
    private func nextPlan(after today: DayDate) -> PlannedWorkout {
        let suggestions = model.suggestedDayTypes(through: today.adding(days: 14))
        for offset in 1...14 {
            let day = today.adding(days: offset)
            if let saved = model.savedPlan(on: day) {
                if !saved.isRest { return saved }
            } else if let name = suggestions[day], !isRestDay(name) {
                return model.suggestedPlan(name, on: day)
            }
        }
        // Even without a rotation there is a concrete day the user can plan.
        let tomorrow = today.adding(days: 1)
        return model.savedPlan(on: tomorrow) ?? PlannedWorkout(date: tomorrow, dayName: suggestions[tomorrow] ?? "", exercises: [])
    }

    private func trainingPlan(_ choice: DayChoice?) -> PlannedWorkout {
        let items = choice.map { model.plan(for: $0) } ?? []
        var plan = PlannedWorkout(date: model.todayDate, dayName: choice?.name ?? "",
                                  exercises: items.map { PlannedExercise(name: $0.name, sets: $0.sets) })
        if let saved = model.plans.plan(on: model.todayDate), normalizeDay(saved.dayName).key == choice?.key {
            plan.carried = saved.carried
            plan.effort = saved.effort
            plan.note = saved.note
            for i in plan.exercises.indices {
                let own = saved.exercise(plan.exercises[i].name, model.settings.aliases)
                plan.exercises[i].aim(at: own?.targets ?? [])
                plan.exercises[i].note = own?.note
            }
        }
        return plan
    }

    private var trainingChoices: [DayChoice] { model.offeredDays }

    private var currentChoice: DayChoice? {
        let options = trainingChoices
        // The list goes by the user's order; what comes next is the first of the model's choices.
        let next = model.choices.first { !isRestDay($0.name) }?.key
        return options.first { $0.key == model.selectedDayKey } ?? options.first { $0.key == next } ?? options.first
    }

    private func upcomingLabel(_ date: DayDate) -> String {
        date == model.todayDate ? "Today" : date == model.todayDate.adding(days: 1) ? "Tomorrow" : date.date().formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }

    /// What Today shows before a workout: rest or not, the workout, its plan and the week.
    private func preparationState() -> (resting: Bool, choice: DayChoice?, plan: PlannedWorkout, week: [WeekDay]) {
        // Started with nothing logged: what Start was tapped on (see `showsActiveWorkout`).
        let frozen = model.today.started && remembered.plan != nil && remembered.date == model.todayDate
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

    /// The open Duo stood upright: the phone's order, with room to keep the name, the week and every button still.
    /// Only the plan between them scrolls. Scrolled as one page, the round buttons beside the name went under the
    /// clock and Edit plan started out hidden behind Start.
    private var preparationUpright: some View {
        let (resting, choice, plan, week) = preparationState()
        return VStack(spacing: Theme.block) {
            VStack(alignment: .leading, spacing: 0) {
                header(resting ? nil : choice, tight: false, resting: resting)
                trainingNote
            }
            .padding(.top, 8)
            // The name's list drops over the plan.
            .zIndex(1)
            GeometryReader { room in
                ScrollView {
                    planCard(plan, upcoming: resting, tight: false, big: true)
                        .fixedSize(horizontal: false, vertical: true)
                        .weekdayCard(extend: true)
                        // A short plan stands in the middle of its room.
                        .frame(minHeight: room.size.height)
                }
                .softEdges()
                .scrollBounceBehavior(.basedOnSize)
                .returnToTop(on: .today)
                .onScrollPhaseChange { _, phase in if phase.isScrolling { closeControls() } }
            }
            weekStrip(week, tight: false, today: resting ? restDayName : choice?.name, plan: resting ? nil : plan,
                      big: true)
            preparationActions(plan, resting: resting, choice: choice)
        }
        .padding(.bottom, Theme.block)
        .frame(maxWidth: 640)
        .padding(.horizontal, screen.margin)
        .frame(maxWidth: .infinity)
    }

    private func preparation(tight: Bool) -> some View {
        let (resting, choice, plan, week) = preparationState()
        // Edit plan and Log cardio stand with Start, so a long plan never hides them. The iPad has room for all of it,
        // and the largest text sizes need theirs for the plan.
        let pinsTiles = !regular && !typeSize.isAccessibilitySize
        let tightStrip = tight || (!regular && plan.exercises.count >= 5)
        return GeometryReader { available in
            // Start / Train anyway stays at the bottom however long the plan is. The page ends at the button and
            // scrolls above it, never under it (Henry: nothing overlapping; on a short screen such as the iPhone
            // Duo closed, the plan's last rows sat behind Start and showed again below it).
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        // A rest day's title opens the same list as a workout's, so any workout is one tap (or slide) away.
                        header(resting ? nil : choice, tight: tight, resting: resting)
                            .fixedSize(horizontal: false, vertical: true)
                        trainingNote
                            .fixedSize(horizontal: false, vertical: true)
                        // Right under the name; a short plan's spare room is all below it, in one place. A long one
                        // brings its rows closer together first, so the page still fits.
                        planCard(plan, upcoming: resting, tight: tight, big: regular, gives: !regular)
                            .weekdayCard(extend: true)
                            .padding(.top, Theme.block)
                            .layoutPriority(1)
                        Spacer(minLength: Theme.block)
                        weekStrip(week, tight: tightStrip, today: resting ? restDayName : choice?.name,
                                  plan: resting ? nil : plan, big: regular)
                            .fixedSize(horizontal: false, vertical: true)
                        if !pinsTiles {
                            preparationTiles(plan, resting: resting)
                                .padding(.top, Theme.block)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.top, 8)
                    .padding(.bottom, Self.pinnedGap)
                    // A short day fills the page above the pinned button, so the tiles sit just over it.
                    .frame(maxWidth: .infinity, minHeight: max(0, available.size.height - Theme.block - pinnedActionHeight),
                           alignment: .topLeading)
                }
                .scrollBounceBehavior(.always)
                .returnToTop(on: .today)
                .clearsClock(margin: screen.margin)
                .scrollIndicators(.hidden)
                // Scrolling Today puts away whatever is popped out (the name list, place, effort).
                .onScrollPhaseChange { _, phase in if phase.isScrolling { closeControls() } }
                .fadesOutAtBottom(Self.pinnedGap)
                VStack(spacing: Theme.near) {
                    if pinsTiles { preparationTiles(plan, resting: resting) }
                    preparationPrimary(plan, resting: resting, choice: choice)
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { pinnedActionHeight = $0 }
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { listFloor.button = $0 }
                .onDisappear { listFloor.button = .infinity }
            }
            .padding(.bottom, Theme.block)
            .frame(maxWidth: 640)
            .padding(.horizontal, screen.margin)
            .frame(maxWidth: .infinity)
        }
    }

    /// Clear space between the end of Today's page and the button pinned under it. A longer page dissolves across
    /// it (`fadesOutAtBottom`) instead of being cut by a line.
    private static let pinnedGap: CGFloat = Theme.block

    @ViewBuilder private var trainingNote: some View {
        let sessions = model.prefs.training(on: model.now)
        if !sessions.isEmpty {
            Label(sessions.map(\.name).joined(separator: " · "), systemImage: CardioSymbol.symbol(sessions[0].name))
                .font(.subheadline.weight(.medium)).padding(.top, 10)
        }
    }

    /// One size for every name (a word drawn as large as it fits made "Shoulders" smaller than "Push").
    /// `beside`: something stands at its right. A name too long for one line even at half the size takes two smaller
    /// ones, no higher together than the one: it was cut to "Upper Body Strengt…".
    private func workoutName(_ title: String, tight: Bool, beside: Bool = false) -> some View {
        let long = title.count > (beside ? 15 : 20) && title.contains(" ")
        return Text(title)
            .font(.system(size: (regular && !tight ? 62 : 44) * (long ? 0.5 : 1), weight: .bold, design: .rounded))
            .lineLimit(long ? 2 : 1)
            .minimumScaleFactor(long ? 0.5 : 0.35)
            .rolls(title)
            .accessibilityAddTraits(.isHeader)
    }

    /// The workout name. A tap drops the app's own list of workouts from it; pressing and sliding down opens it
    /// too and lights each name under the finger with a tick, and letting go picks it. A sideways swipe steps
    /// through the names. All of it anywhere on the name's line, up to the buttons beside it: the same room for a short
    /// name as for a long one, so a thumb can stay where it is.
    private func workoutPicker(_ choice: DayChoice?, tight: Bool, title: String? = nil) -> some View {
        let shown = title ?? choice?.name ?? "Workout"
        // Rest comes after the last workout.
        let days = trainingChoices
        return ZStack(alignment: .leading) {
            // The line's height, whatever the name on it.
            workoutName("Ag", tight: tight).hidden()
            // The name's own size and place. Drawn over it, where it can move.
            workoutName(shown, tight: tight).hidden()
                // Behind the name: the list comes out from behind the words, as wide as they are, and its top edge comes
                // to rest just under them.
                .background(alignment: .topLeading) {
                    GeometryReader { name in
                        let drop = name.size.height + 4
                        StateMenu(state: menus, key: .name, onClosed: nameMenuClosed) {
                            nameMenu(choice, from: CGRect(x: 0, y: name.size.height / 2 - drop, width: name.size.width, height: 0),
                                     room: listFloor.y(inCard: trainAnyway) - name.frame(in: .global).minY - drop - 8)
                        }
                        .fixedSize()
                        .offset(y: drop)
                    }
                }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay {
            SwipedNames(slide: nameSlide, title: shown, names: { days.map(\.name) + [restTitle] }) {
                workoutName($0, tight: tight)
            }
            .contentShape(Rectangle())
            .gesture(nameDrag(choice))
            .swipesNames(nameSlide, title: shown, names: { days.map(\.name) + [restTitle] }, waits: true, began: {
                // The swipe took the finger: what the touch had begun is off.
                nameDragOpened = false
                menus.highlighted = nil
                closeControls()
            }) { i in
                chooseName(days.indices.contains(i) ? days[i].key : nil)
            }
            // The whole line is the name's: tabs are paged beside and below it.
            .reservesHorizontalDrag()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Change workout, \(title ?? choice?.name ?? "New workout")")
            .accessibilityAddTraits([.isButton, .isHeader])
            .accessibilityAction { toggle(.name) }
        }
    }

    /// Every row of the name list, in order: index -> its action. The last one, Edit list, stands still under the ones
    /// that scroll.
    private var nameRows: [NameMenuRow] {
        let days = trainingChoices
        return merging != nil
            ? days.filter { $0.key != merging?.key }.map { .day($0) }
            : days.map { .day($0) } + [.rest, .new, .edit]
    }

    /// The list row under a point on screen, if the list is open and the point is on it.
    private func nameRow(atGlobal point: CGPoint) -> Int? {
        guard menus.open == .name, menus.frame.contains(point) else { return nil }
        return heldRow(at: point.y - menus.frame.minY + menus.scrolled)
    }

    /// The row a finger is over, `y` down the scrolled rows. Past the end of what shows of them it is on Edit list.
    private func heldRow(at y: CGFloat) -> Int? {
        let count = nameRows.count
        guard merging == nil else { return rowIndex(at: y, merging: true, count: count) }
        let past = y - menus.scrolled - (menus.frame.height - 48)
        if past >= 0 { return past < 48 ? count - 1 : nil }
        // Undo stands between the two.
        if undo != nil, past >= -48 { return nil }
        return rowIndex(at: y, merging: false, count: count - 1)
    }

    /// One gesture for the name: tap opens or closes the list, a slide down opens it and picks on release. A sideways
    /// swipe takes the finger from it (`swipesNames`).
    private func nameDrag(_ choice: DayChoice?) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { value in
                let d = value.translation
                if !nameDragOpened, d.height > 12, d.height > abs(d.width) {
                    nameDragOpened = true
                    if menus.open != .name { toggle(.name) }
                }
                if nameDragOpened || menus.open == .name {
                    let row = nameRow(atGlobal: value.location)
                    if row != menus.highlighted { menus.highlighted = row }
                }
            }
            .onEnded { value in
                let opened = nameDragOpened
                nameDragOpened = false
                let picked = menus.highlighted
                if picked != nil { menus.highlighted = nil }
                let rows = nameRows
                if let picked, rows.indices.contains(picked) {
                    act(rows[picked], choice: choice)
                    return
                }
                let d = value.translation
                // A tap. A slide that opened the list and let go off it leaves the list open.
                if !opened, hypot(d.width, d.height) < 12 { toggle(.name) }
            }
    }

    /// `start`: the name, in the list's own coordinates. `room`: the height left for the list.
    private func nameMenu(_ choice: DayChoice?, from start: CGRect, room: CGFloat) -> some View {
        // Every row, in order, for the hold-and-slide: index -> its action.
        let rows = nameRows
        let scrolled = merging == nil ? rows.count - 1 : rows.count + 1
        let pinned = (merging == nil ? 1 : 0) + (undo == nil ? 0 : 1)
        return VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if let merging {
                        HStack {
                            Text("Merge \(merging.name) into\u{2026}").font(.subheadline.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.6)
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
                        .transition(Theme.unfold)
                    }
                    ForEach(Array((merging == nil ? rows.dropLast() : rows[...]).enumerated()), id: \.element.id) { index, row in
                        nameMenuRow(row, choice: choice, highlighted: menus.highlighted == index)
                            .menuRow(index)
                            .transition(Theme.unfold)
                    }
                }
                .padding(.vertical, 6)
                .coordinateSpace(name: "nameMenu")
                // Hold, then slide over the names: each one lights up with a tick, and letting go picks it. A drag that
                // starts moving at once still scrolls the list.
                .gesture(HoldToDrag(coordinateSpace: .named("nameMenu"),
                                    began: {
                                        menus.swiped = false
                                        menus.highlighted = heldRow(at: $0.y)
                                    },
                                    changed: {
                                        guard !menus.swiped else { return }
                                        let row = heldRow(at: $0.y)
                                        if row != menus.highlighted { menus.highlighted = row }
                                    },
                                    ended: { cancelled in
                                        let picked = menus.highlighted
                                        menus.highlighted = nil
                                        guard !cancelled, !menus.swiped, let picked, rows.indices.contains(picked) else { return }
                                        act(rows[picked], choice: choice)
                                    }))
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, y in
                menus.scrolled = y
            }
            .frame(height: Self.listHeight(rows: scrolled, room: room - CGFloat(pinned) * 48))
            // Undo and Edit list stay in view under a list long enough to scroll.
            if let undo {
                // One short line and a glass Undo, so it reads at a glance in the narrow list.
                HStack(spacing: 8) {
                    Text(undo.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button("Undo") { undoNameChange(undo) }
                        .buttonStyle(.glassCapsule).felt()
                }
                .padding(.leading, 18)
                .padding(.trailing, 4)
                .frame(height: 48)
                .menuRow(rows.count - 1)
                .transition(Theme.unfold)
            }
            if merging == nil, let edit = rows.last {
                nameMenuRow(edit, choice: choice, highlighted: menus.highlighted == rows.count - 1)
                    .overlay(alignment: .top) { Divider() }
                    .menuRow(rows.count)
                    .transition(Theme.unfold)
            }
        }
        // Rows of one height (the slide over them counts on it), so the text stops growing where it fits them.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .frame(width: 260)
        // Its rows are controls of their own, not part of the name they come out of.
        .accessibilityElement(children: .contain)
        .menuPanel(from: start)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { menus.frame = $0 }
        .sensoryFeedback(.selection, trigger: menus.highlighted) { _, new in new != nil }
        .animation(Theme.snappy, value: undo?.title)
    }

    /// The height of the rows that scroll. A list too long for it ends half way down a row, so it shows that it goes on.
    private static func listHeight(rows: Int, room: CGFloat) -> CGFloat {
        let whole = CGFloat(rows) * 48 + 12, most = min(396, max(156, room))
        return whole <= most ? whole : 6 + (((most - 6) / 48 - 0.5).rounded(.down) + 0.5) * 48
    }

    /// The row under `y` in the menu's own space (6 pt padding, 48 pt rows, the merge header first when merging).
    private func rowIndex(at y: CGFloat, merging: Bool, count: Int) -> Int? {
        let i = Int(((y - 6) / 48).rounded(.down)) - (merging ? 1 : 0)
        return (0..<count).contains(i) ? i : nil
    }

    private func act(_ row: NameMenuRow, choice: DayChoice?) {
        switch row {
        case let .day(day):
            if let from = merging {
                // The list stays up, so Undo is right there.
                withAnimation(Theme.snappy) {
                    merging = nil
                    if let merge = model.mergeDayName(from.name, into: day.name) { undo = .merge(merge) }
                }
                return
            }
            // Through chooseName so a rest day switches back to training.
            pick { chooseName(day.key) }
        case .rest:
            pick { chooseName(nil) }
        case .new:
            closeControls()
            naming = true
        case .edit:
            closeControls()
            editingList = true
        }
    }

    @ViewBuilder
    private func nameMenuRow(_ row: NameMenuRow, choice: DayChoice?, highlighted: Bool) -> some View {
        switch row {
        case let .day(day):
            // The same row while a name is being merged, so the names stand still as the question comes over them.
            NameSwipeRow(id: day.key, open: $nameSwipeOpen, actions: merging == nil ? nameActions(day) : [], began: {
                // A finger that rested first had begun to hold the row, and letting go picked the workout it meant to delete.
                menus.swiped = true
                menus.highlighted = nil
            }) {
                nameRow(day.name, symbol: merging == nil && day.key == choice?.key ? "checkmark" : nil,
                        highlighted: highlighted) {
                    act(row, choice: choice)
                }
            }
        case .rest:
            nameRow("Rest", symbol: "bed.double", highlighted: highlighted) { act(row, choice: choice) }
        case .new:
            nameRow("New workout", symbol: "plus", highlighted: highlighted) { act(row, choice: choice) }
        case .edit:
            nameRow("Edit list", symbol: "pencil", highlighted: highlighted) { act(row, choice: choice) }
        }
    }

    /// Swipe left on a name for Rename, Merge and Delete. Delete takes it off the list, the log stays. One never logged and not in the split (Cardio, a class) has
    /// nothing in the log to rename: Edit list does that.
    private func nameActions(_ day: DayChoice) -> [NameSwipeAction] {
        // Today always has a workout to start.
        let remove = trainingChoices.count < 2 ? [] : [NameSwipeAction(label: "Delete \(day.name) from the list", symbol: "trash.fill", deletes: true) {
            withAnimation(Theme.snappy) { undo = .remove(model.removeDay(day.name)) }
        }]
        guard model.isDayName(day.name) else { return remove }
        return [
            NameSwipeAction(label: "Rename \(day.name)", symbol: "pencil") {
                renameShown = day
                renaming = day
            },
            NameSwipeAction(label: "Merge \(day.name) into another", symbol: "arrow.triangle.merge") {
                withAnimation(Theme.snappy) { merging = day; undo = nil }
            }
        ] + remove
    }

    private func renamePrompt(_ day: DayChoice) -> some View {
        RenameDayCard(name: day.name) { new in
            renaming = nil
            guard let new else { return }
            let isMerge = model.isNameTaken(new)
            withAnimation(Theme.snappy) {
                if isMerge {
                    if let merge = model.mergeDayName(day.name, into: new) { undo = .merge(merge) }
                } else {
                    model.renameDayName(day.name, to: new)
                    undo = .rename(old: day.name, new: new)
                }
            }
        }
    }

    private func undoNameChange(_ change: NameUndo) {
        withAnimation(Theme.snappy) {
            switch change {
            case let .merge(merge): model.unmerge(merge)
            case let .remove(before): model.putBack(before)
            case let .rename(old, new): model.renameDayName(new, to: old)
            }
            undo = nil
        }
    }

    private func nameRow(_ title: String, symbol: String?, highlighted: Bool = false, closes: Bool = true,
                         action: @escaping () -> Void) -> some View {
        Button {
            // A hold over the names picks the one it was let go on, not this one, where it began.
            if !HoldGate.justHeld { action() }
        } label: {
            HStack(spacing: 12) {
                Text(title).font(.body.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.6)
                Spacer(minLength: 8)
                if let symbol {
                    Image(systemName: symbol).font(.body.weight(.semibold)).transition(Theme.grow())
                }
            }
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 18)
            .frame(height: 48)
            .background(highlighted ? Theme.text.opacity(0.14) : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.row(in: Rectangle(), felt: true))
    }

    private func chooseName(_ key: String?) {
        // Started while the name was still on its way: the workout under way keeps its plan.
        guard !model.sessionActive else { return }
        withAnimation(Theme.snappy) {
            if trainAnyway, let key { overrideKey = key; return }
            trainAnyway = false
            model.pickToday(key)
            // Worked out here, before the change is drawn (the model keeps both). While it was drawn, the next workout
            // a rest day shows took so long that the page's movement was over before its first frame.
            _ = model.weekStrip()
            if key == nil { _ = nextPlan(after: model.todayDate) }
        }
    }

    private func editPlan(_ plan: PlannedWorkout, focus: String? = nil) {
        route.todayPlan = PlanTarget(date: plan.date, preview: plan, focus: focus)
    }

    /// `editable`: tapping the heading opens the plan editor, tapping an exercise opens it on that exercise.
    /// `narrow`: the wide page's left half, where "Last best" gets a smaller font.
    /// `gives`: the rows close up when the page is short of room (`Give`).
    /// The sets are laid out as on the Completed card, as Settings > Today's workout says.
    private func planCard(_ plan: PlannedWorkout, upcoming: Bool, tight: Bool, editable: Bool = true,
                          big: Bool = false, narrow: Bool = false, gives: Bool = false) -> some View {
        let exercises = plan.exercises
        let byRow = model.prefs.finishedLayout == FinishedLayout.rows
        let unit = byRow ? nil : sharedUnit(exercises.map { ($0.name, $0.sets) })
        // The big rows say what each lift did last time.
        let latest: [String: String] = big
            ? Dictionary(model.progressExercises.compactMap { item in latestText(item).map { (item.key, $0) } },
                         uniquingKeysWith: { first, _ in first })
            : [:]
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: 8))
        let words = SharedStack {
            if upcoming {
                Text(upcomingLabel(plan.date)).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.mid)
                    .padding(.bottom, 4)
                    .transition(Theme.unfold)
            }
            Button { if editable { editPlan(plan) } } label: {
                layout {
                    let title = upcoming ? (plan.isRest ? "Rest day" : plan.dayName.isEmpty ? "No plan yet" : plan.dayName) : "Plan"
                    Text(title)
                        .font(upcoming || big ? .title2.bold() : .headline)
                        .fontDesign(.rounded)
                        .rolls(title)
                        .accessibilityAddTraits(.isHeader)
                    if !exercises.isEmpty {
                        Spacer(minLength: 0)
                        let count = countText(exercises.count, unit: unit)
                        Text(verbatim: count)
                            .font(.subheadline.weight(.medium)).foregroundStyle(Theme.mid)
                            .rolls(count, alignment: .trailing)
                            .transition(Theme.grow(.trailing))
                    }
                }
                .foregroundStyle(Theme.text)
                .contentShape(Rectangle())
            }
            .buttonStyle(.press)
            .accessibilityHint(editable ? "Edit plan" : "")
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, gives ? 0 : 12)
            if gives { Give(6, 12) }
            // Another workout's exercises take over from the last one's, under a line that runs across. So do the words of a
            // workout without any: unfolding above the list, they lay over the exercises on their way out.
            SharedStack {
                if let note = plan.note, !plan.isRest {
                    PlanNoteLine(text: note).padding(.bottom, gives ? 8 : 12)
                        .transition(Theme.unfold)
                }
                if exercises.isEmpty && !plan.isRest {
                    Text(isClassDay(plan.dayName) ? ClassHeartWords.plan
                         : isCardioDay(plan.dayName) ? "Choose the activity and duration when you train." : "Add exercises in Edit plan.")
                        .font(.subheadline).padding(.bottom, 10)
                        .transition(Theme.unfold)
                }
                ForEach(numbered(exercises, by: { $0.name })) { row in
                    let exercise = row.value
                    let rpes = model.prefs.rpeOn ? exercise.targets : []
                    VStack(alignment: .leading, spacing: 0) {
                        Divider()
                        // Tap an exercise to edit it directly: the plan editor opens with it expanded.
                        Button { if editable { editPlan(plan, focus: exercise.name) } } label: {
                            // Other sets for the same exercise (another effort): the whole row takes over from the old one,
                            // or both rows' numbers showed through each other and a name that wraps elsewhere flew apart.
                            ZStack(alignment: .topLeading) {
                                VStack(alignment: .leading, spacing: 0) {
                                    if gives { Give(6, 10) }
                                    nameLayout {
                                        Text(properName(exercise.name)).font(big ? .title3.weight(.semibold) : .body.weight(.medium))
                                            .multilineTextAlignment(.leading)
                                            // Its own height: the page's spare room is shared out, and a long name lost its
                                            // end to it.
                                            .fixedSize(horizontal: false, vertical: true)
                                        Spacer(minLength: 8)
                                        Text(verbatim: planCount(exercise.name, exercise.sets, byRow: byRow, shared: unit != nil))
                                            .font(.subheadline).foregroundStyle(Theme.mid)
                                            .fixedSize()
                                    }
                                    // Here this once, brought along from the workout it was left in.
                                    if let from = plan.carried(exercise.name, model.settings.aliases) {
                                        Text("From \(from.dayName), \(Format.shortDay(from.from, now: model.todayDate))")
                                            .font(.footnote.weight(.semibold))
                                            .foregroundStyle(Theme.finished)
                                            .multilineTextAlignment(.leading)
                                            .fixedSize(horizontal: false, vertical: true)
                                            .padding(.top, 2)
                                    }
                                    if let last = latest[model.key(exercise.name)] {
                                        Text("Last best \(last)")
                                            .font((narrow ? Font.footnote : Font.callout).weight(.medium).monospacedDigit())
                                            .foregroundStyle(Theme.mid)
                                            .multilineTextAlignment(.leading)
                                            .fixedSize(horizontal: false, vertical: true)
                                            .padding(.top, 3)
                                    }
                                    if let note = exercise.note { PlanNoteLine(text: note).padding(.top, 4) }
                                    if !exercise.sets.isEmpty {
                                        if gives { Give(4, 7) }
                                        PlanSets(name: exercise.name, sets: exercise.sets, rpes: rpes, byRow: byRow, roomy: big)
                                            .fixedSize(horizontal: false, vertical: true)
                                            .padding(.top, gives ? 0 : big ? 13 : 9)
                                    }
                                    // The Completed card's spacing: a numbered line ends in 6 pt of its own.
                                    if gives { Give(byRow ? 6 : 10, byRow && !exercise.sets.isEmpty ? 8 : 15) }
                                }
                                .id([AnyHashable(exercise.sets), AnyHashable(exercise.note), AnyHashable(rpes), AnyHashable(byRow), AnyHashable(model.unit(exercise.name))])
                                .transition(Theme.change)
                            }
                            .foregroundStyle(Theme.text)
                            .padding(.top, gives ? 0 : big ? 16 : 13)
                            .padding(.bottom, gives ? 0 : (big ? 18 : 14) - (byRow && !exercise.sets.isEmpty ? 6 : 0))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(FluidButtonStyle(haptic: false, light: editable ? .card : .none))
                        .accessibilityElement(children: .combine)
                        .accessibilityHint(editable ? "Edit \(properName(exercise.name)) in the plan" : "")
                    }
                    .transition(Theme.unfold)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .id(plan.dayName)
            .transition(Theme.change)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // Today's plan and the next one after a rest day have their headings at different heights: the card's words take
        // over as one, or "Tomorrow" lay over "Plan".
        return ZStack(alignment: .topLeading) {
            if upcoming, let trip = model.tripToday {
                AwayTile(trip: trip).padding(.bottom, gives ? 10 : 8).transition(Theme.change)
            } else {
                words.id(upcoming).transition(Theme.change)
            }
        }
        .padding(.horizontal, Theme.inset).padding(.top, Theme.block).padding(.bottom, gives ? 5 : 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lightsRows(in: Theme.squircle)
        .background(Theme.tile, in: Theme.squircle)
        // A longer plan on its way out stays inside the card as it closes up: its last rows showed through the week below.
        .clipShape(Theme.squircle)
    }

    /// "3 sets · lb": the unit only beside pills, whose numbers carry none, and only when the card's heading doesn't
    /// say it for all of them (`shared`).
    private func planCount(_ name: String, _ sets: [SetInput], byRow: Bool, shared: Bool) -> String {
        guard !sets.isEmpty else { return cardioSpec(name) == nil ? "No sets yet" : "Cardio" }
        return Format.setCount(sets.count) + (weighed(sets) && !byRow && !shared ? " · \(model.unit(name))" : "")
    }

    private func weighed(_ sets: [SetInput]) -> Bool {
        sets.contains { if case .number = $0.weight { return true } else { return false } }
    }

    /// The one unit every weight on a card is in; nil when there is none, or lb and kg are mixed.
    private func sharedUnit(_ lifts: [(name: String, sets: [SetInput])]) -> String? {
        let units = Set(lifts.filter { weighed($0.sets) }.map { model.unit($0.name) })
        return units.count == 1 ? units.first : nil
    }

    private func preparationActions(_ plan: PlannedWorkout, resting: Bool, choice: DayChoice?) -> some View {
        VStack(spacing: Theme.near) {
            preparationTiles(plan, resting: resting)
            preparationPrimary(plan, resting: resting, choice: choice)
        }
    }

    /// None while away: nothing is planned until the trip is over.
    @ViewBuilder private func preparationTiles(_ plan: PlannedWorkout, resting: Bool, height: CGFloat = Theme.secondHeight) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Theme.near)) : AnyLayout(HStackLayout(spacing: Theme.near))
        if !resting || model.tripToday == nil {
            layout {
                actionTile("Edit plan", "pencil", detail: resting ? upcomingLabel(plan.date) : nil, height: height) {
                    editPlan(plan)
                }
                if resting || !isCardioDay(plan.dayName) || !plan.exercises.isEmpty {
                    actionTile("Log cardio", "waveform.path.ecg", detail: CardioClock.shared.run != nil ? "Timer on" : resting ? "Today" : nil,
                               height: height) { showCardio = true }
                        .transition(Theme.grow(.trailing))
                }
            }
            .transition(Theme.unfold)
        }
    }

    private func preparationPrimary(_ plan: PlannedWorkout, resting: Bool, choice: DayChoice?,
                                    height: CGFloat = Theme.actionHeight) -> some View {
        startButton(choice, height: height, rests: resting ? plan : nil)
    }

    private func actionTile(_ name: String, _ symbol: String, detail: String?, height: CGFloat,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                VStack(alignment: .leading, spacing: 0) {
                    Text(name)
                    if let detail {
                        Text(detail).font(.footnote).fontDesign(.default).foregroundStyle(Theme.mid)
                            .rolls(detail)
                            .transition(Theme.unfold)
                    }
                }
            }
            .padding(.vertical, 4)
        }
        // As New workout and Log cardio after a workout, in the same place.
        .buttonStyle(GlassSquircleStyle(height: height, radius: height / 2, inset: 12))
    }

    /// `rests`: the next workout, on a rest day. One button for both: two of them lay over each other when the name was
    /// swiped to Rest day.
    private func startButton(_ choice: DayChoice?, height: CGFloat = Theme.actionHeight, rests: PlannedWorkout? = nil) -> some View {
        // A class is logged once it is over, so its button logs rather than starts.
        let logsClass = rests == nil && (choice.map { classActivity($0.name) != nil && model.plan(for: $0).isEmpty } ?? false)
        let away = rests != nil && model.tripToday != nil
        let words = away ? "I\u{2019}m back early" : rests != nil ? "Train anyway" : choice.map { logsClass ? "Log \($0.name)" : "Start \($0.name)" } ?? "New workout"
        let lifts = rests == nil && !logsClass ? choice.flatMap { choice in
            isCardioDay(choice.name) && model.plan(for: choice).isEmpty ? nil : choice.name
        } : nil
        let opening = lifts.map { WorkoutOpening.start($0) }
        return Button {
            if away {
                closeControls()
                withAnimation(Theme.spring) { model.backEarly(on: model.todayDate) }
                return
            }
            if let rests {
                overrideKey = trainingChoices.first { $0.key == normalizeDay(rests.dayName).key }?.key
                trainAnyway = true
                return
            }
            closeControls()
            guard let choice else { naming = true; return }
            trainAnyway = false
            if classActivity(choice.name) != nil, model.plan(for: choice).isEmpty {
                model.classToLog = ClassToLog(name: choice.name)
            } else if isCardioDay(choice.name), model.plan(for: choice).isEmpty {
                showCardio = true
            } else {
                model.route.toWorkout(.start(choice.name)) {
                    finishPicks()
                    withAnimation(Theme.spring) { model.start(choice.name) }
                }
            }
        } label: {
            Label(words, systemImage: away ? "airplane.arrival" : logsClass ? "checkmark" : "play.fill")
                .rolls(words, alignment: .center)
        }
        .buttonStyle(PrimaryButtonStyle(height: height)).felt()
        .onChange(of: opening, initial: true) { _, new in model.route.opening = new }
        .coachMark(rests == nil ? .start : nil, radius: Theme.radiusButton)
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
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { listFloor.card = $0 }
            Button("Keep rest day") { trainAnyway = false }
                .buttonStyle(GlassCapsuleStyle(fullWidth: true))
        }
        .padding(screen.margin)
        .frame(maxWidth: 640)
    }

    /// Show the selected date in the main card. Today uses the plan currently on screen.
    private func weekStrip(_ days: [WeekDay], tight: Bool, today: String?, plan: PlannedWorkout? = nil,
                           big: Bool = false) -> some View {
        WeekStrip(days: days, today: today, tight: tight, big: big, plan: plan)
    }

    private func countText(_ n: Int, unit: String? = nil) -> String {
        (n == 1 ? "1 exercise" : "\(n) exercises") + (unit.map { " · \($0)" } ?? "")
    }

    /// Home while a workout is underway shows what the Workout screen doesn't: time in, sets done of the day's
    /// target, what is still to do, and the week. The set-by-set list lives on the Workout screen only.
    private func activeWorkout(tight: Bool) -> some View {
        // The week and Back to workout under the page, which scrolls above them: a long list or a long exercise name
        // never pushes the week behind the button. At the largest text sizes the page needs that room.
        let pinned = !typeSize.isAccessibilitySize
        return VStack(spacing: 0) {
            GeometryReader { room in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        activeHeader(tight: tight)
                        let left = remainingSteps
                        VStack(alignment: .leading, spacing: Theme.block) {
                            scoreTiles()
                            stillToDo(left)
                        }
                        .weekdayCard(extend: true)
                        .padding(.top, Theme.block)
                        if !pinned {
                            Spacer(minLength: Theme.block)
                            weekStrip(model.weekStrip(), tight: tight, today: activeDayToday)
                        }
                    }
                    .padding(.top, tight ? 4 : 8)
                    .padding(.bottom, pinned ? 6 : Self.pinnedGap)
                    // A short day fills the page, so the week strip sits just above the button.
                    .frame(minHeight: max(room.size.height, 1), alignment: .top)
                }
                .scrollBounceBehavior(.basedOnSize)
                .returnToTop(on: .today)
                .clearsClock(margin: screen.margin)
            }
            .fadesOutAtBottom(pinned ? 6 : Self.pinnedGap)
            if pinned {
                weekStrip(model.weekStrip(), tight: tight, today: activeDayToday)
                    // Clear of the list above also while that list runs on behind the page's end.
                    .padding(.top, 10)
                    .padding(.bottom, Self.pinnedGap)
            }
            backToWorkout(tight: tight)
        }
        .padding(.bottom, Theme.block)
        .frame(maxWidth: 640)
        .padding(.horizontal, screen.margin)
        .frame(maxWidth: .infinity)
    }

    /// The workout's name, its date top right, and how it is going ("In progress · started 6:10 PM").
    private func activeHeader(tight: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                workoutName(model.today.day ?? "Workout", tight: tight, beside: true)
                Spacer(minLength: 0)
                // The workout's date, top right while it is underway.
                Text(model.sessionDate.date().formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.mid)
                    .fixedSize()
            }
            let bouts = model.todayCardio
            let started = model.sessionStartedAt.map { "started \($0.formatted(date: .omitted, time: .shortened))" }
            let cardio = bouts.isEmpty ? nil : "\(jsNumber(bouts.reduce(0) { $0 + $1.minutes })) min cardio"
            let last = model.forgottenFinish.map { "Last set \($0.formatted(date: .omitted, time: .shortened))" }
            Text(([last ?? "In progress"] + [last == nil ? started : nil, cardio].compactMap { $0 }).joined(separator: " · "))
                .font(.subheadline.weight(.medium))
        }
    }

    /// Back to workout; or, when Finish was forgotten or nothing is left to log, finishing first.
    @ViewBuilder
    private func backToWorkout(tight: Bool) -> some View {
        if let last = model.forgottenFinish {
            VStack(spacing: 8) {
                Button("Finish at \(last.formatted(date: .omitted, time: .shortened))") {
                    onFinish(last)
                }
                .buttonStyle(PrimaryButtonStyle()).felt()
                .accessibilityHint("Ends the workout at your last set")
                Button("Keep going") { model.keepGoing() }
                    .buttonStyle(GlassSquircleStyle(height: Theme.secondHeight, radius: Theme.radiusSecond)).felt()
            }
        } else if model.nothingLeftToLog {
            VStack(spacing: 8) {
                Button("Finish workout") { onFinish(nil) }
                    .buttonStyle(PrimaryButtonStyle()).felt()
                backButton.buttonStyle(.second).felt()
            }
        } else {
            backButton.buttonStyle(PrimaryButtonStyle())
        }
    }

    private var backButton: some View {
        Button {
            model.route.toWorkout(.back) { model.atHome = false }
        } label: {
            Label(previousSessionDate.map { "Back to workout · \($0)" } ?? "Back to workout",
                  systemImage: "play.fill")
        }
        .onAppear { model.route.opening = .back }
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
            weekStrip(week, tight: true, today: resting ? restDayName : choice?.name, plan: resting ? nil : plan)
            if fill { Spacer(minLength: 14) } else { Color.clear.frame(height: 14) }
            preparationActions(plan, resting: resting, choice: choice)
        } right: {
            planCard(plan, upcoming: resting, tight: true)
                .weekdayCard()
        }
    }

    /// During a workout: time and sets, the week and Back to workout on the left; what is still to do on the right.
    private var activeColumns: some View {
        columns { fill in
            activeHeader(tight: true)
            scoreTiles().padding(.top, 14)
            Spacer(minLength: 14)
            weekStrip(model.weekStrip(), tight: true, today: activeDayToday)
            if fill { Spacer(minLength: 14) } else { Color.clear.frame(height: 14) }
            backToWorkout(tight: true)
        } right: {
            stillToDo(remainingSteps)
                .weekdayCard()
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
                .weekdayCard()
        }
        .animation(Theme.spring, value: model.prefs.finishedLayout)
    }

    // MARK: Wide Today page

    /// An iPad or a foldable's open screen (never a turned iPhone, which is short).
    private var regular: Bool { screen.wide && !screen.short }

    /// The wide page: the workout and its list on the left; what the list is about, the week and the buttons on the
    /// right, the buttons at the bottom under the thumb. The week sits just above them, as on the phone. Stood half
    /// folded on a table, the lists are on the upright half and the week and the buttons on the flat one.
    /// `names` are the exercises the trend and goal cards are about.
    /// Henry: no "Last Push" card and no month card here.
    private func widePage<Head: View, Main: View, Actions: View>(
        week: [WeekDay], today: String?, plan: PlannedWorkout? = nil, names: [String], stacked: Bool,
        @ViewBuilder head: () -> Head, @ViewBuilder main: () -> Main, @ViewBuilder actions: () -> Actions
    ) -> some View {
        let head = head(), actions = actions()
        // At its own height, whatever is beside it: its rows (which may shrink to their minimum height) ran into each
        // other when a stack offered it less.
        let main = main().fixedSize(horizontal: false, vertical: true)
        let goal = shownGoal(names), trend = trendItems(names)
        return PairedPanes(share: 0.52) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 0) { head }
                        .zIndex(1)
                    main.weekdayCard()
                    if stacked { aboutCards(goal, trend, fill: false) }
                }
            }
            .softEdges()
            .scrollBounceBehavior(.basedOnSize)
            .returnToTop(on: .today)
            .onScrollPhaseChange { _, phase in if phase.isScrolling { closeControls() } }
            .paneInset()
        } secondary: {
            VStack(spacing: 0) {
                if stacked {
                    Spacer(minLength: 0)
                } else {
                    // Room to spare goes to the trend lines; short of room, the cards scroll.
                    ViewThatFits(in: .vertical) {
                        aboutCards(goal, trend, fill: true)
                            .frame(maxHeight: .infinity, alignment: .top)
                        ScrollView { aboutCards(goal, trend, fill: false) }
                            .softEdges()
                            .scrollBounceBehavior(.basedOnSize)
                            .returnToTop(on: .today)
                    }
                }
                weekStrip(week, tight: false, today: today, plan: plan, big: stacked)
                    .padding(.vertical, 14)
                actions
            }
            .paneInset()
        }
        .padding(.horizontal, 10)
    }

    private func aboutCards(_ goal: (item: ExerciseProgress, goal: Goal)?, _ trend: [ExerciseProgress],
                            fill: Bool) -> some View {
        VStack(spacing: 16) {
            if let goal { goalCard(goal) }
            trendCard(trend, fill: fill)
        }
    }

    private func preparationPad(stacked: Bool) -> some View {
        let (resting, choice, plan, week) = preparationState()
        let date = model.todayDate.date().formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
        return widePage(week: week, today: resting ? restDayName : choice?.name, plan: resting ? nil : plan,
                        names: plan.exercises.map(\.name),
                        stacked: stacked) {
            header(resting ? nil : choice, tight: false, resting: resting)
            Text(date).font(.headline).padding(.top, 2)
            trainingNote
        } main: {
            planCard(plan, upcoming: resting, tight: false, big: true, narrow: true)
        } actions: {
            preparationActions(plan, resting: resting, choice: choice)
        }
    }

    private func activePad(stacked: Bool) -> some View {
        widePage(week: model.weekStrip(), today: activeDayToday, names: model.workoutSteps.map(\.name), stacked: stacked) {
            activeHeader(tight: false)
        } main: {
            VStack(spacing: 14) {
                scoreTiles(big: true)
                stillToDo(remainingSteps)
            }
        } actions: {
            backToWorkout(tight: false)
        }
    }

    private func completedPad(stacked: Bool) -> some View {
        let byRow = model.prefs.finishedLayout == FinishedLayout.rows
        let total = byRow ? recapLineCount : model.loggedSteps.count
        return widePage(week: model.weekStrip(), today: nil, names: model.workoutSteps.map(\.name), stacked: stacked) {
            Button { openCompleted() } label: {
                workoutName(model.today.day ?? "Workout", tight: false)
            }
            .buttonStyle(.press)
            .accessibilityHint("Show this workout in History")
            trainingNote
            if let date = previousSessionDate {
                Text("Last night · \(date)").font(.title3.weight(.semibold))
            }
        } main: {
            finishedCard(byRow: byRow, shown: total, total: total, roomy: !byRow)
        } actions: {
            completedActions
        }
        .animation(Theme.spring, value: model.prefs.finishedLayout)
    }

    /// A dashboard card: a heading with a quieter note at its right, then the content, on a tile.
    /// `fill`: its rows may grow into the room there is.
    private func padCard<Content: View>(_ title: String, note: String?, fill: Bool = false,
                                        @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.title2.bold()).fontDesign(.rounded).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                if let note {
                    Text(note).font(.callout.weight(.semibold)).foregroundStyle(Theme.mid).lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            .padding(.bottom, 10)
            content()
        }
        .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 14)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .fixedSize(horizontal: false, vertical: !fill)
        .lightsRows(in: Theme.squircle)
        .background(Theme.tile, in: Theme.squircle)
        .contentShape(Theme.squircle)
    }

    /// Up to four of `names` that have a trend to draw (two or more sessions), in that order; with none of them,
    /// the most trained exercises instead.
    private func trendItems(_ names: [String]) -> [ExerciseProgress] {
        let all = model.progressExercises.filter { $0.spark.count > 1 }
        let keys = names.map(model.key)
        let mine = keys.compactMap { key in all.first { $0.key == key } }
        return Array((mine.isEmpty ? all : mine).prefix(4))
    }

    private func latestText(_ item: ExerciseProgress) -> String? {
        (item.latest?.best ?? item.latestSets.last).map {
            Format.set(model.scale(for: item.key).set($0), units: model.unit(item.key))
        }
    }

    private func trendCard(_ items: [ExerciseProgress], fill: Bool) -> some View {
        padCard("Trend", note: items.isEmpty ? nil : "Best set by workout", fill: fill) {
            // Nothing logged twice yet: what will be here, instead of an empty half of the screen.
            if items.isEmpty {
                SampleChartOutline()
                    .stroke(Theme.text, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round, dash: [8, 8]))
                    .frame(height: 120)
                    .accessibilityHidden(true)
                Text("Each exercise gets a line like this once you log it twice.")
                    .font(.body.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 12)
            }
            ForEach(items, id: \.key) { item in
                Divider()
                Button { route.progressExercise = item.name } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.name).font(.title3.weight(.semibold))
                                .lineLimit(4).minimumScaleFactor(0.8).multilineTextAlignment(.leading)
                            if let text = latestText(item) {
                                Text(text).font(.callout.weight(.medium).monospacedDigit()).foregroundStyle(Theme.mid)
                                    .multilineTextAlignment(.leading)
                            }
                        }
                        // Wraps in the narrower half of a folded Duo; never cut with "…".
                        .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        Sparkline(values: item.spark, places: item.sparkPlaces)
                            .frame(width: 96, height: 40)
                            // At least a 64 pt row, and never less than its text.
                            .padding(.vertical, 4)
                    }
                    .foregroundStyle(Theme.text)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, maxHeight: fill ? 96 : nil)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.row)
                .accessibilityElement(children: .combine)
                .accessibilityHint("Shows the chart")
            }
        }
    }

    /// The goal the page shows: an open one on today's exercises first, then the open goal due soonest.
    private func shownGoal(_ names: [String]) -> (item: ExerciseProgress, goal: Goal)? {
        let pending = goals.goals.filter { $0.value.reachedOn == nil && model.openGoal($0.key) != nil }
        guard !pending.isEmpty else { return nil }
        let all = model.progressExercises
        for key in names.map(model.key) {
            if let goal = pending[key], let item = all.first(where: { $0.key == key }) { return (item, goal) }
        }
        for (key, goal) in pending.sorted(by: { ($0.value.date, $0.key) < ($1.value.date, $1.key) }) {
            if let item = all.first(where: { $0.key == key }) { return (item, goal) }
        }
        return nil
    }

    private func goalCard(_ shown: (item: ExerciseProgress, goal: Goal)) -> some View {
        let (item, goal) = shown
        let target = model.scale(for: item.key).set(goal.set(assisted: isAssisted(item.key)))
        let by = goal.date.formatted(.dateTime.month(.abbreviated).day())
        return Button { route.progressExercise = item.name } label: {
            padCard("Goal", note: "by \(by)") {
                Text(item.name).font(.title3.weight(.semibold)).foregroundStyle(Theme.mid)
                Text(Format.set(target, units: model.unit(item.key)))
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.top, 2)
                if let now = latestText(item) {
                    Text("Now \(now)").font(.callout.weight(.semibold).monospacedDigit()).padding(.top, 8)
                }
            }
            .foregroundStyle(Theme.text)
        }
        .buttonStyle(.press)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Shows the chart")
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
        // Nothing is left to do of one that couldn't be done.
        let missed = model.notDoneToday
        return model.workoutSteps.filter { cardioSpec($0.name) == nil && missed[model.key($0.name)] == nil }.reduce((0, 0)) { sum, step in
            (sum.0 + step.sets, sum.1 + max(step.sets, model.targetCount(step.name)))
        }
    }

    /// In workout order, the exercises not yet at their target.
    private var remainingSteps: [LeftStep] {
        let missed = model.notDoneToday
        return model.workoutSteps
            .filter { cardioSpec($0.name) == nil && missed[model.key($0.name)] == nil }
            .map { LeftStep(name: $0.name, logged: $0.sets, target: model.targetCount($0.name)) }
            .filter { $0.left > 0 }
    }

    private func scoreTiles(big: Bool = false) -> some View {
        let totals = setTotals
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Theme.near)) : AnyLayout(HStackLayout(spacing: Theme.near))
        return layout {
            // Once a minute is enough for whole minutes.
            TimelineView(.everyMinute) { context in
                let start = model.sessionStartedAt
                // Finish forgotten: the time stands at the last set.
                let last = model.forgottenFinish
                let minutes = start.map { max(Int((last ?? context.date).timeIntervalSince($0) / 60), 0) }
                scoreTile("Time", value: minutes.map(elapsedValue) ?? "\u{2013}", unit: minutes.map { $0 >= 60 ? " h" : " min" },
                          detail: start.map { start in
                              // "5:12 – 6:24 PM"
                              if let last, last > start { return (start..<last).formatted(date: .omitted, time: .shortened) }
                              return "since \(start.formatted(date: .omitted, time: .shortened))"
                          } ?? "Start not saved",
                          big: big)
            }
            let percent = totals.target > 0 ? Int((Double(totals.done) / Double(totals.target) * 100).rounded()) : nil
            scoreTile("Sets", value: "\(totals.done)", unit: totals.target > 0 ? " of \(totals.target)" : nil,
                      detail: percent.map { "\($0)% done" } ?? (totals.done == 1 ? "set logged" : "sets logged"),
                      dimUnit: true, big: big)
        }
    }

    /// 42 min, or 1:12 h past the hour.
    private func elapsedValue(_ minutes: Int) -> String {
        minutes < 60 ? "\(minutes)" : String(format: "%d:%02d", minutes / 60, minutes % 60)
    }

    private func scoreTile(_ label: String, value: String, unit: String?, detail: String, dimUnit: Bool = false,
                           big: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(big ? .headline : .subheadline.weight(.medium)).foregroundStyle(Theme.mid)
            // Each line keeps its full height, on its baseline, when its text is drawn smaller to fit ("232 weeks" in
            // a narrow tile): tiles in a row stay the same height with their lines level.
            let number = Font.system(size: big ? 52 : 44, weight: .bold, design: .rounded)
            let small = big ? Font.callout.weight(.medium) : Font.footnote.weight(.medium)
            ZStack(alignment: .leadingFirstTextBaseline) {
                Text("0").font(number).hidden()
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text(value)
                        .font(number)
                        .contentTransition(.digits(value))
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
            }
            ZStack(alignment: .leadingFirstTextBaseline) {
                Text("0").font(small).hidden()
                Text(detail).font(small).foregroundStyle(Theme.mid)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .rolls(detail)
            }
        }
        .padding(.horizontal, Theme.inset).padding(.vertical, Theme.block)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.tile, in: Theme.squircle)
        .accessibilityElement(children: .combine)
    }

    /// The rest of today's plan. A tap goes straight to that exercise.
    private func stillToDo(_ left: [LeftStep]) -> some View {
        let current = model.current.map(model.key)
        let sets = left.reduce(0) { $0 + $1.left }
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Still to do").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                if sets > 0 {
                    Text(Format.setCount(sets)).font(.subheadline.weight(.medium)).foregroundStyle(Theme.mid)
                }
            }
            .frame(minHeight: Theme.row)
            if left.isEmpty {
                Divider()
                Text("Every planned set is done.")
                    .font(.body)
                    .foregroundStyle(Theme.mid)
                    .frame(minHeight: Theme.row)
                    .transition(Theme.unfold)
            }
            ForEach(left) { step in
                VStack(alignment: .leading, spacing: 0) {
                    Divider()
                    Button {
                        let same = model.current.map(model.key) == model.key(step.name)
                        model.route.toWorkout(same ? .back : nil) {
                            if !same { model.select(step.name) }
                            model.atHome = false
                        }
                    } label: {
                        HStack(spacing: 8) {
                            if current == model.key(step.name) {
                                Circle().fill(Theme.accent).frame(width: 8, height: 8)
                                    .accessibilityLabel("Now")
                            }
                            Text(properName(step.name)).font(.body.weight(.medium))
                                .lineLimit(4).minimumScaleFactor(0.8)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 8)
                            if step.logged > 0 {
                                Text(step.left == 1 ? "1 set left" : "\(step.left) sets left")
                                    .font(.subheadline).foregroundStyle(Theme.mid)
                                    .rolls(step.left, alignment: .trailing)
                                    .transition(Theme.grow(.trailing))
                            } else {
                                targetPill(step)
                                    .transition(Theme.grow(.trailing))
                            }
                        }
                        .foregroundStyle(Theme.text)
                        .padding(.vertical, 5)
                        .frame(minHeight: tightRows ? Theme.tap : Theme.row)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.row)
                    .accessibilityHint("Go to \(properName(step.name))")
                }
                .transition(Theme.unfold)
            }
        }
        .padding(.horizontal, Theme.inset)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lightsRows(in: Theme.squircle)
        .background(Theme.tile, in: Theme.squircle)
    }

    private var tightRows: Bool { remainingSteps.count > 5 }

    /// "3 × 12" or "3 × 60 sec" in the plan's outline when every planned set has the same reps or time, else the set count.
    private func targetPill(_ step: LeftStep) -> some View {
        let planned = model.plannedSets(step.name) ?? []
        let first = planned.first
        let same = planned.count == step.target && first.map { one in
            (one.count > 0 || one.measure != nil) && planned.allSatisfy { $0.count == one.count && $0.measure == one.measure && !$0.failure }
        } == true
        return Text(same ? "\(step.target) \u{00D7} \(first?.repsText ?? "")" : Format.setCount(step.target))
            .font(.subheadline.weight(.medium))
            .monospacedDigit()
            .foregroundStyle(Theme.mid)
            .padding(.horizontal, 12).padding(.vertical, 4)
            .overlay(Capsule().strokeBorder(Theme.mid, lineWidth: 1))
            .fixedSize()
    }

    /// The running workout's name for the week strip's today, unless it started before midnight (its own day has it).
    private var activeDayToday: String? { model.sessionDate == model.todayDate ? model.today.day : nil }

    private var newSessionDate: String {
        model.now.formatted(.dateTime.month(.abbreviated).day())
    }

    /// The day of a workout still on this page past midnight: one underway, or finished moments ago.
    private var previousSessionDate: String? {
        let now = model.now
        guard let entry = todayEntry(model.doc, now),
              entry.month != Calendar.log.component(.month, from: now)
                || entry.day != Calendar.log.component(.day, from: now) else { return nil }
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
                // Right under the name; room to spare is all below it.
                // The first that fits: everything, then one line (or exercise) fewer at a time.
                // One list of tries: with a second one beside it SwiftUI stopped the app as the card came up.
                ViewThatFits(in: .vertical) {
                    ForEach(finishedTries(byRow: byRow, total: total), id: \.self) { size in
                        finishedCard(byRow: byRow, shown: size.shown, total: total, roomy: size.roomy, close: size.close,
                                     brief: size.brief)
                    }
                }
                .weekdayCard(extend: true)
                .padding(.top, 12)
                Spacer(minLength: Theme.block)
                weekStrip(model.weekStrip(), tight: tight, today: nil)
                completedActions
                    .padding(.top, Theme.block)
            }
            .padding(.top, 8)
            .padding(.bottom, Theme.block)
            // Exactly the page, so the card is offered only the room left over. At accessibility sizes nothing
            // fits anyway: let it grow and scroll.
            .frame(height: typeSize.isAccessibilitySize ? nil : max(page, 1), alignment: .top)
            .frame(minHeight: max(page, 1), alignment: .top)
        }
        .animation(Theme.spring, value: model.prefs.finishedLayout)
    }

    private func warmups(_ name: String) -> [SetInput] {
        model.currentEntry.map { model.warmups(entry: $0, name) } ?? []
    }

    private struct FinishedTry: Hashable {
        let shown: Int
        var roomy = false
        var close = true
        var brief = false
    }

    /// The ways to draw the Completed card, fullest first. Exercises come closer together before one is left out; at
    /// large text, where not one fits with its sets, their names do.
    private func finishedTries(byRow: Bool, total: Int) -> [FinishedTry] {
        let fewer = Array(stride(from: total, through: 1, by: -1))
        var tries = fewer.map { FinishedTry(shown: $0) }
        if !byRow {
            tries = [FinishedTry(shown: total, roomy: true, close: false), FinishedTry(shown: total, close: false)]
                + tries + fewer.map { FinishedTry(shown: $0, brief: true) }
        } else if model.todayCardio.contains(where: { $0.heartRateZones != nil }) {
            tries.insert(FinishedTry(shown: total, close: false), at: 0)
        }
        return tries + [FinishedTry(shown: 0)]
    }

    /// Set by set: every warm-up, set and cardio entry is one line of the card.
    private var recapLineCount: Int {
        model.loggedSteps.reduce(0) { sum, step in
            let lift = step.lift.map { lift in
                lift.sets.reduce(0) { $0 + 1 + $1.drops.count } + (model.currentEntry.map { model.warmups(entry: $0, lift.name).count } ?? 0)
            } ?? 0
            return sum + lift + step.bouts.count
        }
    }

    /// `shown` lines (Set by set) or exercises (Sets in a line) of `total`; the rest are counted in a last row.
    private func finishedCard(byRow: Bool, shown: Int, total: Int, roomy: Bool, close: Bool = false,
                              brief: Bool = false) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        let steps = model.loggedSteps
        let unit = byRow ? nil : sharedUnit(steps.compactMap(\.lift).map { ($0.name, warmups($0.name) + $0.sets) })
        return VStack(alignment: .leading, spacing: 0) {
            Button { openCompleted() } label: {
                layout {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "checkmark.circle.fill").accessibilityHidden(true)
                        Text("Completed").lineLimit(1).minimumScaleFactor(0.5)
                    }
                    .font(.title3.bold())
                    .foregroundStyle(Theme.finished)
                    .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: true)
                    Spacer(minLength: 12)
                    if !model.today.exercises.isEmpty {
                        Text(verbatim: countText(model.today.exercises.count, unit: unit))
                            .font(.subheadline.weight(.medium)).foregroundStyle(Theme.mid)
                            .lineLimit(1).minimumScaleFactor(0.6)
                    }
                }
                .frame(minHeight: Theme.row)
                .contentShape(Rectangle())
            }
            .buttonStyle(.row)
            .accessibilityHint("Show this workout in History")
            if byRow {
                let budgets = lineBudgets(steps, shown: shown)
                ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
                    if budgets[index] > 0 { stepRows(step, lines: budgets[index], close: close) }
                }
            } else {
                ForEach(Array(steps.prefix(shown))) { step in stepLine(step, roomy: roomy, close: close, shared: unit != nil, brief: brief) }
            }
            if steps.isEmpty {
                Divider()
                // Only a note was written, or what couldn't be done.
                Text(model.note ?? model.currentEntry.flatMap { (entry: Int) -> String? in
                    let missed = model.notDone(on: entry).map { properName($0.name) }
                    return missed.isEmpty ? nil : "Not done: " + missed.joined(separator: ", ")
                } ?? "Nothing logged").font(.body).foregroundStyle(Theme.mid).frame(minHeight: 46)
            }
            if shown < total {
                Button { openCompleted() } label: {
                    VStack(alignment: .leading, spacing: 0) {
                        Divider()
                        let left = total - shown
                        Text(verbatim: shown == 0 && !byRow ? "See \(left == 1 ? "the exercise" : "all \(left) exercises")"
                             : byRow ? "+\(left) more" : "+\(left) more \(left == 1 ? "exercise" : "exercises")")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.mid)
                            .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                    }
                    .touchable(Rectangle(), short: 4, .vertical)
                }
                .buttonStyle(.row)
                .accessibilityHint("Show this workout in History")
            }
        }
        // The last exercise ends as far from the card's edge as its words stand from the side.
        .padding(.horizontal, Theme.inset).padding(.bottom, byRow ? 14 : roomy ? 0 : 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .lightsRows(in: Theme.squircle)
        .background(Theme.tile, in: Theme.squircle)
    }

    /// How many of each step's lines fit in `shown`, in order.
    private func lineBudgets(_ steps: [AppModel.LoggedStep], shown: Int) -> [Int] {
        var left = shown
        return steps.map { step in
            let warm = step.lift.flatMap { lift in model.currentEntry.map { model.warmups(entry: $0, lift.name).count } } ?? 0
            let lines = warm + (step.lift?.sets.reduce(0) { $0 + 1 + $1.drops.count } ?? 0) + step.bouts.count
            let take = min(lines, left)
            left -= take
            return take
        }
    }

    /// One line for each set, and one under it for each drop, which has no number of its own.
    private func setLines(_ exercise: TodayExercise) -> [(number: Int?, text: String)] {
        let scale = model.scale(for: exercise.name), unit = model.unit(exercise.name)
        return exercise.sets.map(scale.set).enumerated().flatMap { index, set in
            [(index + 1, Format.set(set.plain, units: unit))] + set.drops.map { (nil, Format.set($0, units: unit)) }
        }
    }

    /// Set by set (option A): the exercise, then one tight numbered line per set, up to `lines` lines.
    @ViewBuilder
    private func stepRows(_ step: AppModel.LoggedStep, lines: Int, close: Bool) -> some View {
        let warmups = step.lift.flatMap { lift in model.currentEntry.map { model.warmups(entry: $0, lift.name) } } ?? []
        let liftLines = step.lift.map { warmups.count + $0.sets.reduce(0) { $0 + 1 + $1.drops.count } } ?? 0
        if let exercise = step.lift, liftLines > 0 {
            Button {
                openCompleted(exercise.key)
            } label: {
                VStack(alignment: .leading, spacing: 0) {
                    recapRow(exercise.name, exercise.sets.isEmpty ? "Warm-up" : Format.setCount(exercise.sets.count), minHeight: 38)
                    WarmupLines(name: exercise.name, sets: Array(warmups.prefix(lines)))
                        .padding(.bottom, warmups.isEmpty ? 0 : 6)
                    ForEach(Array(setLines(exercise).prefix(max(0, lines - warmups.count)).enumerated()), id: \.offset) { _, line in
                        SetLine(number: line.number, text: line.text)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.row)
            .accessibilityHint("Show sets in History")
        }
        ForEach(Array(step.bouts.prefix(max(0, lines - liftLines)).enumerated()), id: \.offset) { _, entry in
            boutRow(entry, zones: !close)
        }
    }

    /// Sets in a line (option B): the exercise, then its sets as small pills that wrap. `brief`: without the pills.
    @ViewBuilder
    private func stepLine(_ step: AppModel.LoggedStep, roomy: Bool, close: Bool, shared: Bool, brief: Bool) -> some View {
        if let exercise = step.lift {
            let scale = model.scale(for: exercise.name)
            let unit = model.unit(exercise.name)
            let warmups = self.warmups(exercise.name)
            let saysUnit = !shared && weighed(warmups + exercise.sets)
            Button {
                openCompleted(exercise.key)
            } label: {
                VStack(alignment: .leading, spacing: 0) {
                    Divider()
                    nameLayout {
                        Text(exercise.name).font(roomy ? .title3.weight(.medium) : .body.weight(.medium))
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Text(verbatim: exercise.sets.isEmpty ? "Warm-up" : Format.setCount(exercise.sets.count) + (saysUnit ? " · \(unit)" : ""))
                            .foregroundStyle(Theme.mid)
                    }
                    .font(.subheadline)
                    .padding(.top, roomy ? 18 : close ? 7 : 11)
                    if brief {
                        Color.clear.frame(height: 9)
                    } else {
                        PillFlow(spacing: roomy ? 10 : 8) {
                            ForEach(Array(warmups.enumerated()), id: \.offset) { _, set in
                                SetPill(text: "W " + Format.short(scale.set(set)), dim: true, roomy: roomy)
                            }
                            ForEach(Array(exercise.sets.enumerated()), id: \.offset) { _, set in
                                SetPill(text: Format.short(scale.set(set)), roomy: roomy)
                            }
                        }
                        .padding(.top, roomy ? 12 : close ? 6 : 7)
                        .padding(.bottom, roomy ? 22 : close ? 11 : 16)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.row)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(([exercise.name] + exercise.sets.map { Format.set(scale.set($0), units: unit) }).joined(separator: ", "))
            .accessibilityHint("Show sets in History")
        }
        ForEach(Array(step.bouts.enumerated()), id: \.offset) { _, entry in boutRow(entry, zones: !close) }
    }

    /// `zones`: with the bars of a class's heart rate, where there is room for them.
    private func boutRow(_ entry: CardioEntry, zones: Bool) -> some View {
        Button { openCompleted() } label: {
            VStack(alignment: .leading, spacing: 6) {
                Divider()
                Text(entry.name).font(.headline)
                Text(entry.summary).font(.subheadline.monospacedDigit())
                    .fixedSize(horizontal: false, vertical: true)
                if zones, let all = entry.heartRateZones { HeartZoneBars(zones: all).padding(.top, 4) }
            }
            .frame(maxWidth: .infinity, minHeight: Theme.tap, alignment: .leading)
            .padding(.vertical, 6).contentShape(Rectangle())
        }
        .buttonStyle(.row)
    }

    /// The workout is done, so nothing here is the one main action: Continue is glass too, across the whole width over
    /// New workout and Log cardio.
    private var completedActions: some View {
        VStack(spacing: Theme.near) {
            Button {
                model.route.toWorkout(.resume) { withAnimation(Theme.spring) { model.resume() } }
            } label: {
                Label(previousSessionDate.map { "Continue workout · \($0)" } ?? "Continue workout",
                      systemImage: "play.fill")
            }
            .buttonStyle(.second).felt()
            .onAppear { model.route.opening = .resume }
            // Side by side they share the width by what each needs (`SharedRow`): at equal widths "New workout"
            // was drawn smaller than "Log cardio" on a narrow screen.
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: Theme.near)) : AnyLayout(SharedRow(spacing: Theme.near))
            layout {
                Button { namingSession = true } label: {
                    Label("New workout", systemImage: "plus")
                }
                .accessibilityLabel(Text(verbatim: previousSessionDate == nil ? "New workout" : "New workout, \(Format.spokenDate(newSessionDate))"))
                Button(CardioClock.shared.run == nil ? "Log cardio" : "Cardio timer", systemImage: "waveform.path.ecg") { showCardio = true }
                // Settings > Today's workout > Cooldown button. Small on purpose: an extra, not the next step.
                if model.prefs.cooldownButton {
                    Button { showCooldown = true } label: {
                        Image(systemName: "figure.cooldown")
                    }
                    .buttonStyle(GlassCircleStyle(size: Theme.secondHeight))
                    .accessibilityLabel("Cooldown")
                    .transition(Theme.grow(.trailing))
                }
            }
            .buttonStyle(GlassSquircleStyle(height: Theme.secondHeight, radius: Theme.radiusSecond))
            .animation(Theme.snappy, value: model.prefs.cooldownButton)
            .multilineTextAlignment(.center)
        }
    }

    /// A finished exercise's name and its set count: side by side, or at accessibility text sizes the count under the
    /// name, which would otherwise break inside a short word ("Benc" / "h").
    private var nameLayout: AnyLayout {
        typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                                     : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
    }

    @ViewBuilder
    private func recapRow(_ name: String, _ value: String, minHeight: CGFloat = 45) -> some View {
        Divider()
        nameLayout {
            Text(name).font(.body.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Text(value).foregroundStyle(Theme.mid).multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
        // A name on two lines is taller than the row's least height: it keeps its distance from the line above it and
        // from its first set.
        .padding(.vertical, 8)
        .frame(minHeight: minHeight)
        .accessibilityElement(children: .combine)
    }
}

/// Both views use the same order and selection. Never substitute a planned set for a logged one.
struct WorkoutList: View {
    @PageModel private var model: AppModel
    var onNote: ((String, String?) -> Void)? = nil
    var onDelete: ((String) -> Void)? = nil
    /// Holding a card offers these and Delete.
    var onRename: ((String) -> Void)? = nil
    var onSwitch: ((String) -> Void)? = nil
    var onRest: ((String) -> Void)? = nil
    /// Logs these sets of it, the ones its card shows as still to do.
    var onLogAll: ((String, [SetInput]) -> Void)? = nil
    /// Asks why it couldn't be done; false: it can be after all.
    var onNotDone: ((String, Bool) -> Void)? = nil
    /// The supersets as a drop leaves them, told as the card starts to glide; nil once the drop is saved.
    var onRegroup: (([[String]]?) -> Void)? = nil
    /// The cards being deleted.
    var leaving: LeavingCards? = nil
    let choose: (String) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var frames: [String: CGRect] = [:]
    @State private var lifted: String?
    /// Saves the drop, once the card let go has glided to the place it lands in.
    @State private var drop: (() -> Void)?
    /// Counts saved drops: see `endReorder`.
    @State private var landed = 0
    /// The supersets as drawn during a drag, so the rows keep their size for it; once the card is let go, as the drop
    /// leaves them.
    @State private var drawnGroups: [[String]]?
    /// The rows' heights once the card let go has landed: a superset made or split opens or closes its title meanwhile.
    @State private var landedHeights: [String: CGFloat]?
    @Namespace private var marks
    @State private var warmupNames = RowNames()
    /// The time a drop puts on the card let go, shown as it glides instead of popping in once it is saved.
    @State private var stamp: (key: String, at: Date)?
    @State private var consumedPress = false
    @State private var destination = 0
    @State private var translation: CGFloat = 0
    @State private var holdStart: CGFloat = 0
    /// The card the lifted one is over: letting go there makes them a superset.
    @State private var joinTarget: String?
    /// The lifted card is past the end of its own superset: letting go takes it out. With only two exercises, or the
    /// superset at the end of the workout, every place left in the list is still beside a partner.
    @State private var pulledOut = false
    /// The menu of a held card. Read only by its own host, so opening it never works out the list again.
    @State private var hold = CardHold()
    /// The card swiped open.
    @State private var openCard = OpenCard()

    /// What Today planned for the workout under way, also for one that was taken off the list.
    private var todayPlan: [PlanItem] {
        guard let name = model.today.day, let key = normalizeDay(name).key else { return [] }
        let day = model.choices.first { $0.key == key }
            ?? (model.isDayRemoved(name) ? DayChoice(key: key, name: name, last: nil, exerciseCount: 0) : nil)
        return day.map { model.plan(for: $0) } ?? []
    }

    var body: some View {
        let steps = model.workoutSteps
        let bouts = model.todayCardio
        let current = model.current.map(model.key)
        let plan = todayPlan
        let missed = model.notDoneToday
        let keys = steps.map { model.key($0.name) }
        let groups = model.supersets.map { $0.map(model.key) }
        let leaving = lifted.map { leaves($0, keys, drawnGroups ?? groups) } ?? false
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                ForEach(steps, id: \.name) { step in
                    let key = model.key(step.name)
                    let group = (drawnGroups ?? groups).first { $0.contains(key) }
                    let joined = group != nil
                    let raised = lifted == key && drop == nil
                    // Pulled out while lifted: it already looks like a single exercise. Only drawn so: the layout
                    // keeps its room, or every card would move under the finger and the drop would land elsewhere.
                    let pulled = joined && lifted == key && leaving
                    // Its bar and title go with the card, or with the only partner it had.
                    let loose = pulled || leaving && group?.count == 2 && group?.contains(lifted ?? "") == true
                    let lift = model.today.exercises.first { $0.key == key }
                    let logged = lift?.sets ?? []
                    let planned = plan.first { model.key($0.name) == key }?.sets ?? []
                    let cardio = bouts.filter { model.key($0.name) == key }
                    let selected = current == key
                    let card = Button {
                        if !consumedPress { choose(step.name) }
                    } label: {
                        row(step.name, selected: selected, joined: joined, logged: logged,
                            planned: missed[key] == nil ? planned : [], cardio: cardio, notDone: missed[key],
                            dots: onRename != nil && cardio.isEmpty)
                            .overlay {
                                // Gains and loses its width in place, as in the plan (`PlanEditor`).
                                Theme.squircleSmall
                                    .strokeBorder(Theme.text, style: StrokeStyle(lineWidth: joinTarget == key ? 2 : 0, dash: [7, 5]))
                                    .allowsHitTesting(false)
                            }
                    }
                        // No press darkening: a hold (to reorder) must not look like a change.
                        .buttonStyle(StillButtonStyle())
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityValue(group != nil ? "In a superset" : "")
                        .accessibilityIdentifier("workoutRow." + key)
                        .accessibilityAction(named: "Move up") { shift(key, up: true) }
                        .accessibilityAction(named: "Move down") { shift(key, up: false) }
                        .accessibilityActions {
                            // Taking it out of one is in the card's menu, whose options are actions too.
                            if group == nil, let i = keys.firstIndex(of: key), i + 1 < steps.count {
                                Button("Superset with the one below") {
                                    joinBelow(step.name, steps[i + 1].name)
                                }
                            }
                        }
                        // What a hold, a swipe and a drag do, in sight. On the card, so it goes aside with it.
                        .overlay(alignment: .topTrailing) { dots(step.name, key) }
                    Group {
                        // Swipe left for Delete and, with sets logged, a note.
                        if let onNote, let onDelete {
                            NoteDeleteSwipe(id: key, name: step.name, open: openCard,
                                            // Also one with nothing logged yet. Not a cardio bout already done.
                                            enabled: cardio.isEmpty && !raised,
                                            closed: self.leaving?.keys.contains(key) == true,
                                            onNote: logged.isEmpty ? nil : { onNote(step.name, lift?.note) },
                                            onDelete: { onDelete(step.name) }) { card }
                        } else {
                            card
                        }
                    }
                    // Short of the card's end, so the menu stands at its left whether or not it is in a superset.
                    .background { Color.clear.padding(.trailing, 20).menuSource(key, in: hold.sources) }
                    .accessibilityActions {
                        if let held = heldCard(step.name, key) {
                            ForEach(options(held)) { option in Button(option.title, action: option.action) }
                        }
                    }
                    // A superset: its exercises sit in from the edge, joined by a bar down the left, with the word
                    // above the first. The bar runs through the gap to the next one, so the pair reads as one.
                    .offset(x: pulled ? -14 : 0)
                    .padding(.leading, joined ? 14 : 0)
                    .overlay(alignment: .topLeading) {
                        if joined, let group {
                            let last = group.last == key
                            Capsule()
                                .fill(Theme.text)
                                .frame(width: 4)
                                // Past the gap and under the next one's round end, or the two ends left a notch.
                                .padding(.bottom, last ? 0 : -14)
                                .grown(!loose, .top)
                                .transition(Theme.grow(.top))
                                .accessibilityHidden(true)
                        }
                    }
                    .padding(.top, joined && group?.first == key ? Self.titleRoom : 0)
                    .overlay(alignment: .topLeading) {
                        if joined, group?.first == key {
                            Text("SUPERSET")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Theme.text)
                                .frame(height: 20)
                                .grown(!loose, .leading)
                                .transition(Theme.grow(.leading))
                                .accessibilityHidden(true)
                        }
                    }
                    .contentShape(Rectangle())
                    // UIKit long press: a drag that starts on the card scrolls; only a still hold lifts it.
                    .gesture(HoldToDrag(scrollsOver: rowSpan(keys), coordinateSpace: .named("workoutRows"),
                                        began: { beginReorder(key, step.name, keys, at: $0.y) },
                                        changed: { moveReorder(key, keys, to: $0.y) },
                                        ended: { endReorder(key, steps, groups, cancelled: $0) }))
                    .offset(y: offset(key, keys))
                    .modifier(CardLift(key: key, hold: hold, mark: key == keys.first ? .card : nil))
                    // Read after the offset: the reorder maths were tuned on these frames (read before it, drops
                    // overshot by a card). And after the scale: a frame read inside it is 3% too tall, so the others
                    // made too much room and moved 4 or 5 pt once more when the drop was saved.
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("workoutRows")) } action: {
                        frames[key] = $0
                    }
                    // The 10 pt between two cards belong to the one above.
                    .closes(key, in: self.leaving, gap: 10)
                    .id(key)
                    .transition(Theme.unfold)
                    // Outermost, so nothing after it can drop the card back under its neighbors.
                    .modifier(CardOnTop(key: key, carried: lifted == key, hold: hold))
                }
            }
            .padding(.bottom, -10)
            .coordinateSpace(name: "workoutRows")
            // A saved drop draws every card where it already is.
            .transaction(value: landed) { $0.animation = nil }
            // Lift and let go glide (let go in place, the card eases back instead of jumping).
            .animation(reduceMotion ? nil : Theme.snappy, value: lifted)
            // No bounce: a dropped card glides into place and stays (a spring's overshoot read as moving after landing).
            .animation(settle, value: keys)
            .animation(settle, value: groups)
            .sensoryFeedback(.selection, trigger: joinTarget) { _, new in new != nil }
            .sensoryFeedback(.selection, trigger: pulledOut) { _, new in new }
            .background { CardMenu(hold: hold, options: options) }
            .onDisappear {
                hold.stop()
                hold.raised = nil
                saveDrop()
                if lifted != nil { lifted = nil; joinTarget = nil; drawnGroups = nil; stamp = nil; model.endReorder() }
            }
        }
    }

    private var settle: Animation? { reduceMotion ? nil : .smooth(duration: 0.28) }

    /// The order with `key` moved to where it would land now.
    private func landing(_ key: String, _ keys: [String]) -> [String] {
        var out = keys.filter { $0 != key }
        out.insert(key, at: max(0, min(destination, out.count)))
        return out
    }

    /// Lifted `key` would land away from every other exercise of its superset: letting go takes it out.
    private func leaves(_ key: String, _ keys: [String], _ groups: [[String]]) -> Bool {
        guard lifted == key, joinTarget == nil, let group = groups.first(where: { $0.contains(key) }) else { return false }
        if pulledOut { return true }
        let order = landing(key, keys)
        guard let i = order.firstIndex(of: key) else { return false }
        let neighbors = [i - 1, i + 1].filter(order.indices.contains).map { order[$0] }
        return !neighbors.contains { $0 != key && group.contains($0) }
    }

    /// The lifted card's middle is past the first or the last card of its superset. It has to come 12 points back to count
    /// as in it again, so a finger resting on the line doesn't flicker between the two.
    private func isOut(_ key: String, _ groups: [[String]], frame: CGRect) -> Bool {
        guard let group = groups.first(where: { $0.contains(key) }) else { return false }
        let own = group.compactMap { frames[$0] }
        guard own.count == group.count, let top = own.map(\.minY).min(), let bottom = own.map(\.maxY).max() else { return false }
        // The first one's frame holds the title too, which is no part of the card.
        let title = group.first == key ? Self.titleRoom : 0
        let center = frame.midY + title / 2 + translation
        let slack: CGFloat = pulledOut ? 12 : 0
        return center < top + Self.titleRoom + slack || center > bottom - slack
    }

    /// The card under the lifted one's middle, when it is well inside it (the middle half): a drop there joins them.
    private func cardUnder(_ key: String, _ keys: [String], _ groups: [[String]], center: CGFloat) -> String? {
        let own = groups.first { $0.contains(key) } ?? []
        for other in keys where other != key && !own.contains(other) {
            guard let frame = frames[other] else { continue }
            let top = frame.minY + offset(other, keys)
            let inset = frame.height * 0.25
            if center > top + inset && center < top + frame.height - inset { return other }
        }
        return nil
    }

    private func offset(_ key: String, _ keys: [String]) -> CGFloat {
        guard let lifted, let from = keys.firstIndex(of: lifted), let i = keys.firstIndex(of: key),
              let height = landedHeights?[lifted] ?? frames[lifted]?.height else { return 0 }
        if lifted == key { return translation }
        if i > from && i <= destination { return -height - 10 }
        if i < from && i >= destination { return height + 10 }
        return 0
    }

    /// From the first card to the last: how far carrying one scrolls the page.
    private func rowSpan(_ keys: [String]) -> ClosedRange<CGFloat>? {
        let shown = keys.compactMap { frames[$0] }
        guard let top = shown.map(\.minY).min(), let bottom = shown.map(\.maxY).max() else { return nil }
        return top...bottom
    }

    /// What a hold on this card offers. Nil for cardio already done: it has no name or sets to change here.
    /// `dots`: from the dots on the card.
    private func heldCard(_ name: String, _ key: String, dots: Bool = false) -> CardHold.Card? {
        guard onRename != nil, !model.todayCardio.contains(where: { model.key($0.name) == key }) else { return nil }
        return CardHold.Card(key: key, name: name, dots: dots)
    }

    private func options(_ card: CardHold.Card) -> [MenuOption] {
        var options = [MenuOption(title: "Rename", systemImage: "pencil") { onRename?(card.name) },
                       MenuOption(title: "Switch exercise", systemImage: "arrow.left.arrow.right") { onSwitch?(card.name) }]
        if cardioSpec(card.name) == nil {
            let timed = model.usesTime(card.name)
            options.append(MenuOption(title: timed ? "Count reps" : "Count time", systemImage: timed ? "number" : "stopwatch") {
                withAnimation(reduceMotion ? nil : Theme.snappy) { model.setUsesTime(card.name, !timed) }
            })
            if let onRest, model.prefs.restTimer {
                options.append(MenuOption(title: "Rest \(RestFormat.clock(model.workingRest(card.name)))", systemImage: "timer") {
                    onRest(card.name)
                })
            }
        }
        let missed = model.notDoneToday[card.key] != nil
        if let onNotDone, cardioSpec(card.name) == nil, !model.today.exercises.contains(where: { $0.key == card.key && !$0.sets.isEmpty }) {
            options.insert(MenuOption(title: missed ? "Edit reason" : "Couldn\u{2019}t do it", systemImage: "square.and.pencil") {
                onNotDone(card.name, true)
            }, at: 0)
            if missed {
                options.insert(MenuOption(title: "Do it after all", systemImage: "arrow.uturn.backward") { onNotDone(card.name, false) }, at: 0)
            }
        }
        if let onLogAll, !missed {
            let left = model.setsToLogAll(card.name, planned: todayPlan.first { model.key($0.name) == card.key }?.sets ?? [])
            if !left.isEmpty {
                let begun = model.today.exercises.contains { $0.key == card.key && !$0.sets.isEmpty }
                let title = left.count == 1 ? (begun ? "Log the last set" : "Log 1 set")
                                            : "Log \(begun ? "the last" : "all") \(left.count) sets"
                options.insert(MenuOption(title: title, systemImage: "checkmark.circle") { onLogAll(card.name, left) }, at: 0)
            }
        }
        if !model.superset(of: card.name).isEmpty {
            options.append(MenuOption(title: "Remove from superset", systemImage: "minus.circle") { leaveSuperset(card) })
        }
        if card.dots { options += moves(card) }
        options.append(MenuOption(title: "Delete", systemImage: "trash", destructive: true) {
            onDelete?(card.name)
        })
        return options
    }

    /// What dragging the card does, for the dots. A held card is dragged, so its menu leaves these out.
    private func moves(_ card: CardHold.Card) -> [MenuOption] {
        let steps = model.workoutSteps
        guard let at = steps.firstIndex(where: { model.key($0.name) == card.key }) else { return [] }
        var moves: [MenuOption] = []
        if at + 1 < steps.count, model.superset(of: card.name).isEmpty {
            let below = steps[at + 1].name
            moves.append(MenuOption(title: "Superset with \(properName(below))", systemImage: "link") { joinBelow(card.name, below) })
        }
        if place(card.key, up: true) != nil {
            moves.append(MenuOption(title: "Move up", systemImage: "arrow.up") { shift(card.key, up: true) })
        }
        if place(card.key, up: false) != nil {
            moves.append(MenuOption(title: "Move down", systemImage: "arrow.down") { shift(card.key, up: false) })
        }
        return moves
    }

    @ViewBuilder private func dots(_ name: String, _ key: String) -> some View {
        if let held = heldCard(name, key, dots: true) {
            DotsButton(label: "Options for \(properName(name))") {
                openCard.key = nil
                hold.card = held
            }
            .menuSource(held.id, in: hold.sources)
            .padding(.top, 3)
        }
    }

    private func place(_ key: String, up: Bool) -> Int? {
        shiftedPlace(of: key, in: model.workoutSteps.map { model.key($0.name) },
                     groups: model.supersets.map { $0.map(model.key) }, up: up)
    }

    private func shift(_ key: String, up: Bool) {
        guard let place = place(key, up: up) else { return }
        withAnimation(settle) { model.moveStep(key, to: place) }
    }

    /// A superset of an exercise and the one under it, in the order they stand. One that is in a superset already takes
    /// this one in at its end.
    private func joinBelow(_ name: String, _ below: String) {
        let alone = model.superset(of: below).isEmpty
        withAnimation(reduceMotion ? nil : Theme.snappy) {
            model.joinSuperset(alone ? below : name, onto: alone ? name : below)
        }
    }

    /// Out of its superset, right after it: from the middle of three, the other two close up.
    private func leaveSuperset(_ card: CardHold.Card) {
        let keys = model.workoutSteps.map { model.key($0.name) }
        let partners = model.superset(of: card.name).map(model.key).filter { $0 != card.key }
        guard let at = keys.firstIndex(of: card.key), !partners.isEmpty else { return }
        let last = partners.compactMap { keys.firstIndex(of: $0) }.max() ?? at
        let first = partners.compactMap { keys.firstIndex(of: $0) }.min() ?? at
        withAnimation(reduceMotion ? nil : Theme.snappy) {
            model.leaveSuperset(card.name, to: at > first && at < last ? last : at)
        }
    }

    private func beginReorder(_ key: String, _ name: String, _ keys: [String], at y: CGFloat) {
        // One card at a time. One that left the list while it was held doesn't count.
        guard keys.contains(key), ![lifted, hold.raised].contains(where: { $0.map(keys.contains) == true }) else { return }
        consumedPress = true
        holdStart = y
        if openCard.key != nil { openCard.key = nil }
        // Nothing the list is drawn from: working out every row again held up the first frames of the lift.
        withAnimation(reduceMotion ? nil : Theme.snappy) { hold.start(key, heldCard(name, key)) }
    }

    /// The finger moves on: from here the list makes room for the card.
    private func carry(_ key: String, from: Int, at y: CGFloat) {
        hold.move()
        model.beginReorder()
        lifted = key
        destination = from
        holdStart = y
        drawnGroups = model.supersets.map { $0.map(model.key) }
        landedHeights = nil
        pulledOut = false
    }

    private func moveReorder(_ key: String, _ keys: [String], to y: CGFloat) {
        guard hold.raised == key, drop == nil, let from = keys.firstIndex(of: key), let frame = frames[key] else { return }
        if !hold.moved {
            // Resting: the card stays put and its menu opens. A finger that moves on puts the menu away and carries the
            // card, from where it is.
            guard abs(y - holdStart) > 8 else { return }
            carry(key, from: from, at: y)
        }
        translation = y - holdStart
        // Over the middle of another card: it outlines, and the others hold still until the card moves on.
        let groups = model.supersets.map { $0.map(model.key) }
        let out = isOut(key, groups, frame: frame)
        if out != pulledOut {
            withAnimation(reduceMotion ? nil : Theme.snappy) { pulledOut = out }
        }
        let target = cardUnder(key, keys, groups, center: frame.midY + translation)
        if target != joinTarget {
            withAnimation(settle) { joinTarget = target }
        }
        if target != nil { return }
        // Cross the neighbor’s original midpoint, then require 12 points of reverse travel.
        let mids = keys.map { Double(frames[$0]?.midY ?? .infinity) }
        guard mids.allSatisfy(\.isFinite) else { return }
        let next = reorderDestination(mids: mids, from: from, current: destination, center: Double(frame.midY + translation))
        if next != destination {
            withAnimation(reduceMotion ? nil : Theme.snappy) { destination = next }
        }
    }

    /// The finger is up: see `ReorderDrop`.
    private func endReorder(_ key: String, _ steps: [WorkoutStep], _ groups: [[String]], cancelled: Bool) {
        guard hold.raised == key, drop == nil else { return }
        let keys = steps.map { model.key($0.name) }
        guard let from = keys.firstIndex(of: key) else { return }
        guard hold.moved else {
            // Held and let go in place: only the menu, and the card settles back under it.
            withAnimation(reduceMotion ? nil : Theme.snappy) { hold.raised = nil }
            hold.release(cancelled: cancelled)
            DispatchQueue.main.async { consumedPress = false }
            return
        }
        let name = steps[from].name
        let target = joinTarget.flatMap { t in steps.first { model.key($0.name) == t }?.name }
        let leaving = leaves(key, keys, groups)
        // Dropped between two exercises of another superset: it joins that one.
        let order = landing(key, keys)
        let between: String? = order.firstIndex(of: key).flatMap { i in
            guard i > 0, i + 1 < order.count,
                  let group = groups.first(where: { $0.contains(order[i - 1]) && $0.contains(order[i + 1]) }),
                  !group.contains(key) else { return nil }
            return steps.first { model.key($0.name) == order[i - 1] }?.name
        }
        let onto = cancelled ? nil : target ?? between
        let place = cancelled ? from : onto.map { joinPlace(key, onto: model.key($0), keys, groups) } ?? destination
        var glided = keys.filter { $0 != key }
        glided.insert(key, at: min(place, glided.count))
        // A superset made or split opens or closes its title, its bar and its indent as the card glides. Drawn once the
        // drop was saved, they moved the cards a second time after the drop had landed.
        let after = cancelled ? groups : supersets(groups, moving: key, onto: onto.map(model.key), leaving: leaving, order: glided)
        let heights = Dictionary(keys.map { k in
            (k, (frames[k]?.height ?? 0) + room(above: k, after) - room(above: k, groups))
        }, uniquingKeysWith: { a, _ in a })
        let save: () -> Void = {
            withAnimation(settle) {
                lifted = nil
                translation = 0
                if cancelled {
                } else if let onto {
                    model.joinSuperset(name, onto: onto)
                } else if leaving {
                    model.leaveSuperset(name, to: place)
                } else if place != from {
                    // Held and let go in place: nothing changed, so no pin and no new time on the row.
                    model.moveStep(key, to: place)
                }
                // Everything is where the glide left it, unless a name wrapped onto another line in the narrower card.
                let steady = keys.allSatisfy { abs((frames[$0]?.height ?? 0) - (heights[$0] ?? 0)) < 1 }
                if steady, model.workoutSteps.map({ model.key($0.name) }) == glided { landed += 1 }
            }
            model.endReorder()
            // From here the log's own supersets are drawn: the same ones.
            DispatchQueue.main.async {
                withAnimation(settle) {
                    drawnGroups = nil
                    landedHeights = nil
                    stamp = nil
                    onRegroup?(nil)
                }
            }
        }
        withAnimation(ReorderDrop.glide) {
            drop = save
            hold.raised = nil
            joinTarget = nil
            pulledOut = false
            destination = place
            drawnGroups = after
            landedHeights = heights
            if after != groups {
                onRegroup?(after.map { group in group.compactMap { k in steps.first { model.key($0.name) == k }?.name } })
            }
            if model.today.started, !cancelled, onto != nil || leaving || place != from { stamp = (key, model.now) }
            translation = ReorderDrop.pull(from: from, to: place, heights: keys.map { heights[$0] ?? 0 }, spacing: 10)
        } completion: {
            saveDrop()
        }
        // The row's button sees the same release; keep it from selecting after a reorder.
        DispatchQueue.main.async { consumedPress = false }
    }

    private func saveDrop() {
        guard let save = drop else { return }
        save()
        drop = nil
    }

    /// The room a superset's title takes above its first card.
    private static let titleRoom: CGFloat = 26

    private func room(above key: String, _ groups: [[String]]) -> CGFloat {
        groups.contains { $0.first == key } ? Self.titleRoom : 0
    }

    /// The supersets once `key` has joined `onto`'s, left its own, or only moved: each in the workout's order.
    private func supersets(_ groups: [[String]], moving key: String, onto: String?, leaving: Bool,
                           order: [String]) -> [[String]] {
        var out = groups
        if onto != nil || leaving { out = out.map { $0.filter { $0 != key } }.filter { $0.count > 1 } }
        if let onto {
            if let i = out.firstIndex(where: { $0.contains(onto) }) { out[i].append(key) } else { out.append([onto, key]) }
        }
        return out.map { group in order.filter(group.contains) }
    }

    /// Where `key` goes in the order when it joins `target`: right after the last exercise of that superset.
    private func joinPlace(_ key: String, onto target: String, _ keys: [String], _ groups: [[String]]) -> Int {
        let rest = keys.filter { $0 != key }
        let group = groups.first { $0.contains(target) } ?? [target]
        return (group.compactMap { rest.firstIndex(of: $0) }.max() ?? rest.count - 1) + 1
    }

    private func row(_ name: String, selected: Bool, joined: Bool, logged: [SetInput], planned: [SetInput],
                     cardio: [CardioEntry], notDone: String? = nil, dots: Bool = false) -> some View {
        let count = model.targetCount(name)
        // When it was last logged or changed, so a pinned (dragged) exercise is easy to tell apart.
        let changed = stamp.flatMap { $0.key == model.key(name) ? $0.at : nil } ?? model.lastActivity(name)
        // It runs on after the name, so its coming never sends the name's words to another line.
        let sets = logged.isEmpty ? planned : logged
        let pills = model.prefs.finishedLayout != FinishedLayout.rows && cardio.isEmpty && !sets.isEmpty
        // The pills are bare numbers, so their unit stands once beside the name.
        let unit = pills && sets.contains(where: { $0.weight?.value != nil }) ? model.unit(name) : nil
        let title: Text = changed.map { (at: Date) -> Text in
            // Written out: a time saved a moment after the one shown in the glide is the same words, no change to fade.
            let clock = at.formatted(date: .omitted, time: .shortened)
            let time: Text = Text(clock)
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.mid)
                .accessibilityLabel("Last changed \(clock)")
            // The time and the unit go to a second line together: "· lb" stood there alone.
            return Text("\(Text(properName(name)))\u{2002}\(time)\(small(unit, after: "\u{00A0}\u{00B7}\u{00A0}"))")
        } ?? Text("\(Text(properName(name)))\(small(unit, after: "\u{2002}"))")
        let done = !cardio.isEmpty || (!logged.isEmpty && logged.count >= count)
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    title.font(.headline).contentTransition(.numericText())
                        .frame(maxWidth: .infinity, alignment: .leading)
                        // The time of the first set can take a second line: it shows as the pills make room for it.
                        .clipped()
                        // The words change inside the card. Without a group of their own they came from where they last
                        // stood on the page, before the drag or a scroll: a dropped card's name flew in over the others.
                        .geometryGroup()
                        // A card in a superset is 14 pt narrower. The name keeps the same room in and out of one:
                        // broken into other lines on the way, its words ran over each other.
                        .padding(.trailing, (joined ? 0 : 14) + (dots ? 0 : 8))
                    if selected {
                        Text("Now").font(.subheadline.bold())
                            .transition(Theme.grow(.trailing))
                    } else if notDone != nil {
                        Text("Not done").foregroundStyle(Theme.mid).fixedSize()
                            .transition(Theme.grow(.trailing))
                    } else if done {
                        Image(systemName: "checkmark").font(.subheadline.weight(.semibold)).accessibilityLabel("Done")
                            .transition(Theme.grow(.trailing))
                    }
                }
                // Clear of the dots, which stand over the card's corner.
                .padding(.trailing, dots ? Theme.tap - Theme.inset : 0)
                if !pills, let entry = model.currentEntry {
                    WarmupLines(name: name, sets: model.warmups(entry: entry, name))
                }
                if pills {
                    // Done sets are filled, the ones left outlined, as on Today.
                    setPills(name, logged: logged,
                             left: Array(planned.dropFirst(logged.count).prefix(max(0, count - logged.count))))
                        .transition(Theme.unfold)
                } else if !cardio.isEmpty {
                    ForEach(Array(cardio.enumerated()), id: \.offset) { _, bout in Text(bout.summary).transition(Theme.unfold) }
                } else if !sets.isEmpty {
                    let prefix = logged.isEmpty ? "Planned" : count > 0 ? "\(logged.count) of \(count) sets" : Format.setCount(logged.count)
                    if logged.isEmpty && sets.allSatisfy({ $0 == sets.first }) {
                        Text("\(Format.setCount(count)) \(sets[0].failure ? "" : "of ")\(sets[0].repsPhrase)" +
                             (Format.weight(model.scale(for: name).set(sets[0]), units: model.unit(name)).map { " at \($0)" } ?? ""))
                            .transition(Theme.change)
                    } else {
                        Text(prefix).contentTransition(.digits(prefix)).rolls(logged.isEmpty)
                            .transition(Theme.change)
                        ForEach(sets.indices, id: \.self) { i in
                            // Indented under the count, so the sets read as belonging to it.
                            Text(Format.set(model.scale(for: name).set(sets[i]), units: model.unit(name)))
                                .padding(.leading, 16)
                                .transition(Theme.unfold)
                        }
                    }
                } else if let notDone {
                    // The reason, or that there is none to read: "Not done" stands beside the name, or "Now" does.
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "note.text").accessibilityHidden(true)
                        Text(notDone.isEmpty ? "Couldn\u{2019}t do it" : notDone).fixedSize(horizontal: false, vertical: true)
                    }
                    .transition(Theme.unfold)
                } else if cardioSpec(name) == nil {
                    Text("No sets logged")
                        .transition(Theme.change)
                }
            }
            .font(.subheadline)
            .monospacedDigit()
            .multilineTextAlignment(.leading)
        }
        .foregroundStyle(Theme.text)
        .padding(.horizontal, Theme.inset).padding(.vertical, 14)
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
        .background(Theme.tile, in: Theme.squircleSmall)
        // Never see-through: carried over another card, the sets of both ran into each other.
        .background(Theme.background, in: Theme.squircleSmall)
        .overlay {
            // One outline that moves to the exercise picked.
            if selected {
                Theme.squircleSmall.strokeBorder(Theme.text, lineWidth: 2)
                    .matchedGeometryEffect(id: "selected", in: marks)
                    .transition(Theme.transition(.identity))
            }
        }
        .contentShape(Theme.squircleSmall)
    }
}

/// A finger resting on a card of the workout list: first the card lifts, ready to be carried, then its menu opens. Moving
/// before that only carries it; moving after puts the menu away again.
@MainActor @Observable final class CardHold {
    struct Card: Identifiable {
        /// The exercise's key.
        let key: String
        let name: String
        /// Opened from the dots, which it then grows out of. They also offer what dragging the card does.
        var dots = false
        var id: String { dots ? key + " dots" : key }
    }

    /// The card whose menu is up.
    var card: Card?
    /// The key of the card that stands off the page, held or carried. Read only by the cards' own `CardLift`.
    var raised: String?
    @ObservationIgnored let sources = MenuSources()
    @ObservationIgnored private(set) var moved = false
    @ObservationIgnored private var resting: Card?
    @ObservationIgnored private var wait: Task<Void, Never>?

    func start(_ key: String, _ card: Card?) {
        raised = key
        moved = false
        resting = card
        wait?.cancel()
        // With the 0.25 s that lifted it: half a second, as long as iOS takes for its own menus.
        wait = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            if !Task.isCancelled { self?.open() }
        }
    }

    func move() {
        moved = true
        stop()
    }

    /// Let go without having moved: the menu stays, or opens now.
    func release(cancelled: Bool) {
        if cancelled { wait?.cancel(); resting = nil } else { open() }
    }

    func stop() {
        wait?.cancel()
        resting = nil
        if card != nil { card = nil }
    }

    private func open() {
        wait?.cancel()
        guard let resting else { return }
        self.resting = nil
        Haptics.lightTap()
        card = resting
    }
}

/// Lifted, a card rises a little with a shadow, so it reads as on top of the others. On its own, so the lift draws one card
/// and never the list.
private struct CardLift: ViewModifier {
    let key: String
    let hold: CardHold
    /// The first card is the one the walkthrough points at.
    let mark: CoachMark?

    func body(content: Content) -> some View {
        let raised = hold.raised == key
        content
            .scaleEffect(raised ? 1.03 : 1)
            .shadow(color: .black.opacity(raised ? 0.35 : 0), radius: 14, y: 6)
            .coachMark(mark)
    }
}

/// Over the others while it is held, carried, and on its way to its place.
private struct CardOnTop: ViewModifier {
    let key: String
    let carried: Bool
    let hold: CardHold

    func body(content: Content) -> some View { content.zIndex(carried || hold.raised == key ? 2 : 0) }
}

private struct CardMenu: View {
    @Bindable var hold: CardHold
    let options: (CardHold.Card) -> [MenuOption]

    var body: some View {
        Color.clear
            .optionsMenu(item: $hold.card, sources: hold.sources) { card in
                OptionsMenu(title: properName(card.name), options: options(card))
            }
            .accessibilityHidden(hold.card == nil)
    }
}

private extension WorkoutList {
    func small(_ text: String?, after space: String) -> Text {
        guard let text else { return Text(verbatim: "") }
        return Text(verbatim: space + text).font(.caption.weight(.medium)).foregroundStyle(Theme.mid)
    }

    func setPills(_ name: String, logged: [SetInput], left: [SetInput]) -> some View {
        let scale = model.scale(for: name), units = model.unit(name)
        let warmups = model.currentEntry.map { model.warmups(entry: $0, name) } ?? []
        // The ones left say what was dropped to after them last time.
        let sets = logged.map(scale.set) + model.remindingDrops(name, left.map(scale.set), from: logged.count)
        // The warm-ups on a line of their own: in one flow, a filled-in ramp sent the sets after it across each other on
        // their way to the next line.
        return VStack(alignment: .leading, spacing: 7) {
            if !warmups.isEmpty {
                PillFlow(spacing: 7) {
                    // By name, so deleting one closes its own place: by position the others changed their words and the
                    // last left.
                    ForEach(warmupNames.rows(warmups, in: model.key(name), by: { "\($0)" })) { row in
                        SetPill(text: "W " + Format.short(scale.set(row.value)), dim: true, roomy: false)
                            .contentTransition(.digits(Format.short(scale.set(row.value))))
                            .accessibilityLabel("Warm-up, " + Format.set(scale.set(row.value), units: units))
                            // Out of its corner, so it only fills the room the ones after it have left.
                            .transition(Theme.grow(.topLeading))
                    }
                }
                .transition(Theme.unfold)
            }
            if !sets.isEmpty {
                PillFlow(spacing: 7) {
                    ForEach(sets.indices, id: \.self) { i in
                        let planned = i >= logged.count
                        SetPill(text: Format.short(sets[i]), planned: planned, roomy: false)
                            .accessibilityLabel((planned ? "To do, " : "") + Format.set(sets[i], units: units))
                            .transition(Theme.grow())
                    }
                }
                .transition(Theme.unfold)
            }
        }
        .changes(with: units)
        .padding(.top, 3)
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

    /// What it does to the sets.
    var line: String {
        switch self {
        case .full: return "Your usual weights."
        case .maintain: return "Same weights, one fewer set."
        case .light: return "About 85% of the weight, one fewer set."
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
    case day(DayChoice), rest, new, edit
    var id: String {
        switch self {
        case let .day(d): return "day-" + d.key
        case .rest: return "rest"
        case .new: return "new"
        case .edit: return "edit"
        }
    }
}

/// The last change to a workout name, for the list's Undo.
private enum NameUndo {
    case merge(DayMerge)
    case remove(AppModel.RemovedDay)
    case rename(old: String, new: String)

    var title: String {
        switch self {
        case let .merge(m): return "Merged into \(m.into)"
        case .remove: return "Deleted"
        case let .rename(_, new): return "Renamed to \(new)"
        }
    }
}

/// What Home showed before Start (see `HomeView.showsActiveWorkout`). A reference, so writing it while the
/// screen is drawn never redraws anything.
private final class PreparationMemory {
    var resting = false
    var choice: DayChoice?
    var plan: PlannedWorkout?
    var week: [WeekDay] = []
    var date: DayDate?
    /// The day whose finished workout Today showed last, and which of its workouts that was.
    var finished: DayDate?
    var session: String?
}

/// A page that stays as it was last drawn while `still`.
private struct Held<Page: View>: View, Equatable {
    let still: Bool
    @ViewBuilder let page: () -> Page

    var body: some View { page() }

    nonisolated static func == (_: Self, new: Self) -> Bool { new.still }
}

/// Whether Today stands on screen. A reference, so noting it never redraws Today.
private final class Visit {
    /// On screen, and past the first moment, in which a change made meanwhile is drawn (before or after `onAppear`).
    /// Set by a timer, not read off the clock: a phone busy drawing that change used the time up before it was drawn, and
    /// the page then landed a little high and dropped.
    private(set) var settled = false
    private var visits = 0

    func appear() {
        leave()
        let visit = visits
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            if self?.visits == visit { self?.settled = true }
        }
    }

    func leave() {
        visits += 1
        settled = false
    }
}

/// See `HomeView.listFloor`. On screen; a reference, so measuring never redraws Today.
private final class ListFloor {
    /// The end of the page, and the button pinned above it while there is one.
    var page = CGFloat.infinity
    var button = CGFloat.infinity
    /// The Start button of the Train today card.
    var card = CGFloat.infinity

    func y(inCard: Bool) -> CGFloat { inCard ? card : min(page, button) }
}

private struct PopOutOption<Value: Hashable> {
    let value: Value
    let title: String
    let symbol: String
    /// What it does, under its name.
    var line: String? = nil
}

/// A choice waits on the icon itself, `back` points above its own place.
struct PopOutDrop: ViewModifier {
    let back: CGFloat
    @Environment(\.menuGrown) private var grown
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View { content.offset(y: grown || reduceMotion ? 0 : -back) }
}

/// An icon-only control. A tap brings its choices out from behind it: each one starts as the button's own circle, drops to
/// its place under it and draws out into a capsule. Tapping one picks it and they go back in. No menu and no sheet.
private struct PopOutControl<Value: Hashable>: View {
    let name: String
    let options: [PopOutOption<Value>]
    let selection: Value
    let picked: MenuPick<Value>
    let menus: MenuState<HomeControl>
    let control: HomeControl
    let toggle: () -> Void
    /// Draws the current choice on the icon so a change moves (the place rolls, the effort needle turns). Without
    /// it the symbol is swapped.
    var face: ((Value) -> AnyView)? = nil
    /// Draws a choice in the popped-out list, so it matches `face`.
    var optionFace: ((Value) -> AnyView)? = nil
    let choose: (Value) -> Void

    private let step: CGFloat = 50
    private var shown: Value { picked.value ?? selection }

    var body: some View {
        let isOpen = menus.open == control
        let current = options.first { $0.value == shown } ?? options[0]
        Button(action: toggle) {
            Group {
                if let face { face(current.value) }
                else { Image(systemName: current.symbol).contentTransition(.symbolEffect(.replace)) }
            }
                .font(.body.weight(.semibold))
                .frame(width: Theme.tap, height: Theme.tap)
                .fills(isOpen, off: Theme.tile)
                .animation(MenuMotion.button(isOpen, calm: true), value: isOpen)
                .contentShape([.interaction, .accessibility], Circle())
        }
        .buttonStyle(.press)
        .accessibilityLabel("\(name), \(current.title)")
        .accessibilityHint("Shows the choices")
        // Behind the icon, so they come out from under it.
        .background(alignment: .topTrailing) {
            StateMenu(state: menus, key: control, calm: true) {
                VStack(alignment: .trailing, spacing: step - Theme.tap) {
                    ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                        mini(option)
                            .modifier(PopOutDrop(back: CGFloat(index + 1) * step))
                            .zIndex(Double(-index))
                    }
                }
                .padding(.top, step)
            }
            .fixedSize()
        }
    }

    private func mini(_ option: PopOutOption<Value>) -> some View {
        let selected = option.value == shown
        return Button { choose(option.value) } label: {
            HStack(spacing: 8) {
                VStack(alignment: .trailing, spacing: 0) {
                    NoWider(most: NoWider.menuName) { Text(option.title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.5) }
                    if let line = option.line {
                        NoWider(most: NoWider.menuName) { Text(line).font(.caption).lineLimit(1).minimumScaleFactor(0.5) }
                    }
                }
                Group {
                    if let optionFace { optionFace(option.value) }
                    else { FittedSymbol(name: option.symbol, size: 24) }
                }
                .font(.subheadline.weight(.semibold)).frame(width: 24)
            }
            // A long place name keeps to the width between the button and the screen's other edge.
            .dynamicTypeSize(...(option.title.count > 14 ? .large : option.line == nil ? .xxxLarge : DynamicTypeSize.xLarge))
            .padding(.leading, 16)
            .padding(.trailing, 10)
            .frame(height: Theme.tap)
            .menuCapsule(selected: selected, from: .trailingCircle)
        }
        .buttonStyle(.menuChoice)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}


struct Stat: View {
    let value: String
    let label: String
    /// The number behind `value`, so digits roll in the right direction.
    var number: Double?

    private var transition: ContentTransition {
        number.map { ContentTransition.numericText(value: $0) } ?? .digits(value)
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
        return Calendar.log.shortMonthSymbols[parts[0] - 1] + " \(parts[1])"
    }

    /// "1 rep", "8 reps".
    static func reps(_ count: Int) -> String { count == 1 ? "1 rep" : "\(count) reps" }

    static func weight(_ w: Weight?) -> String {
        switch w {
        case nil: return "BW"
        case .max: return "Max"
        case let .band(band): return band.title
        case let .number(n): return jsNumber(n)
        }
    }

    /// "290 lb for 4 reps", "60 lb each for 10 reps", "Max for 6 reps", "10 reps", "315 lb for 1 rep".
    static func set(_ s: SetInput, units: String = "lb") -> String {
        if !s.drops.isEmpty { return ([s.plain] + s.drops).map { set($0, units: units) }.joined(separator: ", then ") }
        let reps = s.repsPhrase
        // "95 lb to failure", "95 lb for 8 reps".
        let joiner = s.failure ? " " : " for "
        switch s.weight {
        case nil: return s.failure ? "To failure" : reps
        case .max: return "Max" + joiner + reps
        case let .band(band): return band.phrase + joiner + reps
        case let .number(n): return "\(jsNumber(n)) \(units)\(s.pair ? " each" : "")" + joiner + reps
        }
    }

    /// "205 lb × 5 reps", "60 lb each × 10 reps", "95 lb to failure": a set where the exercise's name stands above it.
    static func times(_ s: SetInput, units: String = "lb") -> String {
        guard !s.failure, let load = weight(s, units: units) else { return set(s, units: units) }
        return "\(load) \u{00D7} \(s.repsPhrase)"
    }

    /// Only the weight a set starts at, for Home: "185 lb", "35 lb each" for a pair, "Max"; nil for bodyweight.
    static func weight(_ s: SetInput, units: String = "lb") -> String? {
        switch s.weight {
        case nil: return nil
        case .max: return "Max"
        case let .band(band): return band.phrase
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

    /// A set in a pill: "185 × 8", "60s × 10" for a pair, "Max × 6", "95 × F" to failure, "12 reps" for bodyweight,
    /// "25 × 60 sec" for a timed set. A set with drops: "230 × 9 ↓ 185 × 7". `after`: more on the set itself, its RPE.
    static func short(_ s: SetInput, after: String = "") -> String {
        if !s.drops.isEmpty {
            // Too long for one line, it breaks between its drops.
            return (short(s.plain) + after).replacingOccurrences(of: " ", with: "\u{00A0}")
                + s.drops.map { " " + drop($0) }.joined()
        }
        return short(plain: s) + after
    }

    /// "↓ 185 × 7", a drop where its set stands before it.
    static func drop(_ s: SetInput) -> String { "\u{2193} \(short(plain: s))".replacingOccurrences(of: " ", with: "\u{00A0}") }

    /// "↓ 185 lb for 7 reps", a drop on a line of its own under its set.
    static func dropLine(_ s: SetInput, units: String) -> String { "\u{2193} " + set(s, units: units) }

    private static func short(plain s: SetInput) -> String {
        let reps = s.failure ? "F" : s.measure?.phrase ?? s.countText
        guard let weight = s.weightText else { return s.failure ? "Failure" : s.repsPhrase }
        return "\(weight)\(s.pair ? "s" : "") × \(reps)"
    }
}

/// Pills in rows that wrap to the width they are given.
struct PillFlow: Layout {
    var spacing: CGFloat = 6
    /// Between rows; as much as between pills when nil.
    var rowSpacing: CGFloat?
    /// Each row in the middle of the width instead of at its start.
    var centered = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews)
        let width = rows.map { $0.width }.max() ?? 0
        let height = rows.reduce(0) { $0 + $1.height } + (rowSpacing ?? spacing) * CGFloat(max(0, rows.count - 1))
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews) {
            var x = bounds.minX + (centered ? max(0, bounds.width - row.width) / 2 : 0)
            for index in row.items {
                let size = Self.size(subviews[index], bounds.width)
                let width = min(size.width, bounds.width)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: width, height: size.height))
                x += width + spacing
            }
            y += row.height + (rowSpacing ?? spacing)
        }
    }

    private struct Row { var items: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    /// As wide as it likes, up to the whole row.
    private static func size(_ pill: LayoutSubview, _ width: CGFloat) -> CGSize {
        let ideal = pill.sizeThatFits(.unspecified)
        return ideal.width > width ? pill.sizeThatFits(ProposedViewSize(width: width, height: nil)) : ideal
    }

    private func arrange(width: CGFloat, _ subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            let size = Self.size(subviews[index], width)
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

/// A set in a pill: filled once logged, a solid outline while it is only planned.
struct SetPill: View {
    let text: String
    var dim = false
    var planned = false
    /// A personal best: the finish summary's orange.
    var best = false
    let roomy: Bool
    /// The finish summary with many exercises.
    var small = false
    /// The words can change while the pill stays (Edit workout): the new ones take their place.
    var changes = false
    @Environment(\.accessibilityDifferentiateWithoutColor) private var needsShape

    private var words: some View {
        // Orange alone says little to some eyes: the sets' own star with it (Settings, Differentiate Without Color).
        (best && needsShape ? Text("\(Image(systemName: "star.fill")) \(text)") : Text(text))
            .font((roomy ? Font.body : small ? .footnote : .subheadline).weight(.medium).monospacedDigit())
            .foregroundStyle(best ? Theme.finished : dim ? Theme.mid : Theme.text)
            // Only a set with drops can be longer than the row.
            .lineLimit(text.contains("\u{2193}") ? nil : 1)
            .minimumScaleFactor(0.8)
    }

    var body: some View {
        Group { if changes { words.rolls(text, alignment: .center) } else { words } }
            .padding(.horizontal, roomy ? 14 : small ? 7 : 12).padding(.vertical, roomy ? 8 : small ? 2 : 4)
            .background { if !planned { Capsule().fill(best ? Theme.accent.opacity(0.14) : Theme.text.opacity(0.1)) } }
            .overlay {
                if planned || best { Capsule().strokeBorder(best ? Theme.finished : Theme.mid, lineWidth: best ? 1.5 : 1) }
            }
            // On its way to another row it passes over a neighbor, whose words showed through its own.
            .background { if changes { Capsule().fill(Theme.tile) } }
    }
}

/// A set on its own numbered line: the number in a filled circle once logged, an outlined one while it is only planned.
private struct SetLine: View {
    /// Nil for a drop, which has an arrow in its place.
    let number: Int?
    let text: String
    var planned = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // At accessibility sizes the text takes two lines: the number stays beside the first.
        HStack(alignment: typeSize.isAccessibilitySize ? .firstTextBaseline : .center, spacing: 10) {
            ZStack {
                SetNumber(number: number ?? 0, planned: planned).opacity(number == nil ? 0 : 1)
                if number == nil { Image(systemName: "arrow.down").font(.caption2.bold()).foregroundStyle(Theme.mid) }
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            Text(text).font(.subheadline.monospacedDigit()).foregroundStyle(number == nil ? Theme.mid : Theme.text)
        }
        .padding(.bottom, 6)
    }
}

/// Rows under each other that first all get the height they need, then share what is left. A `VStack` offers every row
/// the same height: on a small iPhone a row with one line of pills took spare room that a two-line row needed, and the
/// plan's last exercise was cut off by the card's end.
private struct SharedStack: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        return CGSize(width: width, height: heights(width: width, height: proposal.height, subviews).reduce(0, +))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for (row, height) in zip(subviews, heights(width: bounds.width, height: bounds.height, subviews)) {
            row.place(at: CGPoint(x: bounds.minX, y: y), proposal: ProposedViewSize(width: bounds.width, height: height))
            y += height
        }
    }

    private func heights(width: CGFloat, height: CGFloat?, _ subviews: Subviews) -> [CGFloat] {
        var heights = subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
        guard let height else { return heights }
        var spare = height - heights.reduce(0, +)
        guard spare > 0 else { return heights }
        let room = zip(subviews, heights).map {
            max(0, $0.sizeThatFits(ProposedViewSize(width: width, height: .infinity)).height - $1)
        }
        // Whoever can take least goes first, so what it leaves goes to the others.
        for (turn, index) in room.indices.sorted(by: { room[$0] < room[$1] }).enumerated() {
            let share = min(room[index], spare / CGFloat(room.count - turn))
            heights[index] += share
            spare -= share
        }
        return heights
    }
}

/// Space between two rows that shrinks to `least` before the page they are on has to scroll.
private struct Give: View {
    let least: CGFloat
    let most: CGFloat

    init(_ least: CGFloat, _ most: CGFloat) {
        self.least = least
        self.most = most
    }

    var body: some View {
        // `least` is its ideal: a scrolling page asks for that first, then shares out what the screen has left.
        Color.clear.frame(minHeight: least, idealHeight: least, maxHeight: most)
    }
}

/// The number in its circle, which grows with it.
private struct SetNumber: View {
    let number: Int
    let planned: Bool
    @ScaledMetric(relativeTo: .caption2) private var size: CGFloat = 22

    var body: some View {
        Text("\(number)").font(.caption2.bold())
            .frame(width: size, height: size)
            .background { if !planned { Circle().fill(Theme.text.opacity(0.12)) } }
            .overlay { if planned { Circle().strokeBorder(Theme.mid, lineWidth: 1) } }
    }
}

/// A planned exercise's sets, in the layout the Completed card uses (Settings > Today's workout), so Today looks the
/// same before and after a workout.
private struct PlanSets: View {
    @PageModel private var model: AppModel
    let name: String
    let sets: [SetInput]
    /// The RPE each set is meant to be; empty with none, or with RPE turned off.
    let rpes: [Double?]
    let byRow: Bool
    let roomy: Bool

    /// The heaviest planned weight, when the sets don't all share one weight (a top set and back-offs). Nil for
    /// straight sets, where every set is the top set and saying so would only add words.
    private var topWeight: Double? {
        let weights = Set(sets.compactMap { $0.weight?.value })
        guard weights.count > 1 else { return nil }
        // Assisted: the hardest set is the one with the least help, or none.
        if isAssisted(model.key(name)) { return sets.contains { $0.weight == nil } ? nil : weights.min() }
        return weights.max()
    }

    var body: some View {
        let scale = model.scale(for: name)
        let unit = model.unit(name)
        let top = topWeight
        let isTop = { (set: SetInput) in top != nil && set.weight?.value == top }
        let shown = model.remindingDrops(name, sets.map(scale.set))
        Group {
            if byRow {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(sets.enumerated()), id: \.offset) { index, set in
                        SetLine(number: index + 1,
                                text: (isTop(set) ? "Top · " : "") + Format.set(shown[index].plain, units: unit) + rated(index), planned: true)
                        ForEach(Array(shown[index].drops.enumerated()), id: \.offset) { _, drop in
                            SetLine(number: nil, text: Format.set(drop, units: unit), planned: true)
                        }
                    }
                }
            } else {
                PillFlow(spacing: roomy ? 10 : 8) {
                    ForEach(Array(sets.enumerated()), id: \.offset) { index, set in
                        SetPill(text: (isTop(set) ? "Top " : "") + Format.short(shown[index], after: rated(index)), planned: true, roomy: roomy)
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(zip(sets, shown).enumerated().map { index, set in
            (isTop(set.0) ? "top set " : "target ") + Format.set(set.1, units: unit) + rated(index)
        }.joined(separator: ", "))
    }

    private func rated(_ index: Int) -> String {
        rpes.indices.contains(index) ? rpes[index].map { " " + AdvancedFormat.rpe($0) } ?? "" : ""
    }
}

// MARK: - Week strip

struct WeekCell: View {
    let day: WeekDay
    let todayName: String?
    let tight: Bool
    /// Only the workout label follows the optional workout palette.
    let colors: DayColors?
    /// The iPad dashboard's larger cell.
    var big = false
    /// Room above the weekday for the rest-day illustration.
    var headroom: CGFloat = 0
    /// Nil in the normal strip and the Settings preview.
    var inspecting: Bool? = nil

    private var state: WeekDay.State {
        if day.isToday, let todayName {
            return isRestDay(todayName) ? .rest : .planned(todayName)
        }
        return day.state
    }

    private var spoken: String {
        let today = day.isToday ? ", today" : ""
        let date = day.date.date().formatted(.dateTime.weekday(.wide).month(.wide).day()) + today
        switch state {
        case let .done(name): return "\(date), \(name), done"
        case let .planned(name): return "\(date), \(name), planned"
        case .rest: return day.away ? "\(date), away" : "\(date), rest day"
        case .none: return "\(date), nothing planned"
        }
    }

    private var ground: Color { day.isToday ? Theme.ink : Theme.tile }
    private var ink: Color { day.isToday ? Theme.onText : Theme.text }

    private var word: String {
        switch state {
        case let .done(name), let .planned(name): name
        case .rest: day.away ? "Away" : "Rest"
        case .none: ""
        }
    }

    private var labelColor: Color {
        switch state {
        case let .done(name), let .planned(name):
            return colors?.color(name).readable(on: ground) ?? ink
        case .rest, .none:
            return day.isToday ? ink : Theme.mid
        }
    }

    private var workout: Bool {
        switch state {
        case .done, .planned: true
        case .rest, .none: false
        }
    }

    /// The normal width of the system font at every size. Longer custom names
    /// get a short label on narrow phones, with the full name spoken and in the card.
    private var label: some View {
        let words = word.split(separator: " ")
        let first = words.first.map(String.init) ?? " "
        let short = words.count > 1 ? String(words.prefix(3).compactMap(\.first)).uppercased() : String(first.prefix(4))
        return ViewThatFits(in: .horizontal) {
            Text(first).fixedSize()
            Text(short).fixedSize()
            Text(String(first.prefix(2))).fixedSize()
            Text(String(first.prefix(1)))
        }
        .font(big ? .subheadline.weight(.semibold) : .caption.weight(workout ? .semibold : .medium))
        .foregroundStyle(labelColor)
        .lineLimit(1)
        .frame(minHeight: big ? 20 : 18)
        .padding(.horizontal, 2)
        .rolls(word, alignment: .center)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: big ? Theme.radiusMedium : Theme.radiusSmall, style: .continuous)
        let date = day.date.date()
        VStack(spacing: big ? 6 : 3) {
            ViewThatFits(in: .horizontal) {
                Text(date.formatted(.dateTime.weekday(.abbreviated))).fixedSize()
                Text(date.formatted(.dateTime.weekday(.narrow)))
            }
            .font(big ? .subheadline.weight(.semibold) : .caption.weight(.medium))
            .foregroundStyle(day.isToday ? ink : Theme.mid)
            Text("\(day.date.day)")
                .font(big ? .title.bold() : .title3.weight(.semibold))
                .fontDesign(.rounded)
                .monospacedDigit()
            label
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .foregroundStyle(ink)
        .padding(.vertical, headroom)
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: big ? 108 : tight ? 68 : 80)
        .background(ground, in: shape)
        .overlay(alignment: .topTrailing) {
            if day.isToday, case .done = state {
                DayCheck(color: Theme.finished, ink: Theme.onText, behind: Theme.background)
                    .offset(x: 4, y: -6)
                    .transition(Theme.grow())
            }
        }
        .contentShape(shape)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits((inspecting ?? day.isToday) ? [.isButton, .isSelected] : .isButton)
        .accessibilityHint(inspecting == true ? "Return to Today" : "Shows this day’s workout")
    }
}

struct FinishedExercise: Identifiable {
    let entry: Int
    let name: String
    var id: String { "\(entry)-\(name)" }
}

