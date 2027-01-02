import DossierCore
import DossierLink
import DossierStore
import SwiftUI

/// The few settings there are, each with a line saying what it does, and the log itself: import, export, read.
/// Built from the app's own cards and controls (Controls.swift) rather than a stock Form.
struct SettingsScreen: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @PageModel private var model: AppModel
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.verticalSizeClass) private var vSize
    @State private var importing = false
    @State private var search = ""
    @State private var addingDay = false
    @State private var editingList = false
    @State private var newDay = ""
    @State private var beginnerTips = false
    /// A report being written from the Feedback page.
    @State private var feedback: ShakeDraft?
    /// Units tapped in the picker, waiting for the confirm (switching only relabels the numbers).
    @ObservedObject private var cloud = CloudSync.shared
    @ObservedObject private var health = HealthSync.shared
    @AppStorage(HealthSync.enabledKey) private var healthOn = false
    @AppStorage(HealthSync.readsKey) private var healthReads = false
    @AppStorage(HealthSync.classesKey) private var healthClasses = false
    /// The spoken cue. `@AppStorage` so it survives apart from the log file. Default on, default phrase.
    @AppStorage(RestSpeech.enabledKey) private var speakWhenRestEnds = true
    @AppStorage(RestSpeech.phraseKey) private var restPhrase = RestSpeech.defaultOpening
    @FocusState private var phraseFocused: Bool
    @FocusState private var searchFocused: Bool
    /// The keyboard is up for a field on the page, not for the search.
    @State private var makesRoom = false

    private var margin: CGFloat { hSize == .regular ? 32 : Theme.margin }
    private var columnWidth: CGFloat { hSize == .regular ? 640 : .infinity }

    /// The rest lengths offered, in seconds, 15 apart.
    private static let restRange = 60...300

    /// To the next quarter minute that way, from whatever is set.
    private func stepRest(_ rest: Binding<Int>, _ way: Int) {
        let now = rest.wrappedValue
        let next = way > 0 ? (now / 15 + 1) * 15 : ((now + 14) / 15 - 1) * 15
        let seconds = min(Self.restRange.upperBound, max(Self.restRange.lowerBound, next))
        if seconds != now { rest.wrappedValue = seconds }
    }

    private var logExportCard: some View {
        logCard
            // So the Rest timer page has the voice's name when it opens.
            .onAppear { RestSpeech.prepare() }
    }

    private func matches(_ keywords: String) -> Bool {
        search.split(separator: " ").allSatisfy { keywords.localizedCaseInsensitiveContains(String($0)) }
    }

    /// The bar's magnifying glass: back to the top, cursor in the search.
    private var openSearch: PageSearch {
        let focus = $searchFocused
        return PageSearch(tab: .settings) { focus.wrappedValue = true }
    }

    /// In the page's bar, under the title; scrolled down it folds into the magnifying glass.
    private var searchField: some View {
        HStack {
            Image(systemName: "magnifyingglass").fontWeight(.semibold)
            TextField("Search settings", text: $search)
                .autocorrectionDisabled()
                .focused($searchFocused)
                .submitLabel(.search)
                .onSubmit { searchFocused = false }
            if !search.isEmpty {
                ClearButton(text: $search)
            }
        }
        .animation(Theme.snappy, value: search.isEmpty)
        .padding(.horizontal, SearchFold.inset).frame(minHeight: SearchFold.size)
        .tapsInto($searchFocused)
        .foldingSearch()
    }

    private var settingsIndex: some View {
        VStack(alignment: .leading, spacing: Theme.section) {
            Group { matchingCards }.slidesOver(gap: Theme.section)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipped()
        .takesListsPlace()
    }

    @ViewBuilder private var matchingCards: some View {
        let schedule = matches("training schedule other training sport BJJ split days list names remove add rename order repeat rotation weekly beginner brand new lifter preset")
        let places = matches("training places custom locations where gym home apartment add rename remove icon icons location private privacy")
        let progression = matches("training progression weight reps")
        let live = matches("live activity activities lock screen lockscreen dynamic island timer workout")
        let timer = matches("training rest timer notifications voice speak each every exercise main compound lifts")
        let warmups = matches("training warm-up rest timer warm-ups warmups")
        let appearance = matches("display appearance light dark auto system week strip colors calendar finished workout completed plan sets today summary sound sounds silent notes cooldown stretching stretch")
        let units = matches("display powerlifter? units lb kg weight pounds kilograms cardio speed mph km/h pace")
        let ordering = matches("training workout order exercises by completion finished first keep my order drag")
        let log = matches("workout data your log import export AI view spreadsheet excel numbers xlsx")
        let backups = matches("workout data backups iCloud earlier versions restore")
        let healthMatch = matches("apple health workouts sync fitness rings watch walks runs rides cardio heart rate zones bpm class pilates core private privacy")
        let advanced = matches("training rpe effort 1rm one rep max estimated advanced")
        let graph = matches("training progress graph line chart steady estimated max 1rm")
        let likely = matches("training progress goal goals likely expected dates date range pace graph")
        let beginner = matches("beginner tips brand new lifter lifting basics help")
        if schedule {
            SettingsCard(title: "Workout setup", explain: "Your workout days, rest days and other training.", rows: true) {
                destination("Schedule", "calendar", blurb: "Your workout days, rest days and other training.") { dayListCard; splitCard; scheduleCard; sportCard }
            }
        }
        if places {
            SettingsCard(title: "Where you train", explain: "The gym, home, or places you add.", rows: true) {
                destination("Places", "mappin.and.ellipse", blurb: "Where you train: the gym, home, or places you add.") { PlacesList() }
            }
        }
        if units { unitsCard }
        if ordering { orderCard }
        if appearance { appearanceCard }
        if warmups { warmupCard }
        if live { liveCard }
        if matches("apple watch layout buttons wrist") { watchCard }
        if timer { restCard }
        if progression { progressionCard }
        if matches("training rep ranges reps progression every exercise") { repRangesCard }
        if graph { graphCard }
        if likely { likelyCard }
        if advanced { advancedCard }
        if log { logExportCard }
        if backups { backupCard }
        if healthMatch { healthCard }
        if matches("how dossier works tutorial tour walkthrough setup again") { tutorialRow }
        if beginner { beginnerCard }
        if matches("send feedback shake reports idea bug problem privacy policy support help contact") { feedbackCard }
        if !(beginner || matches("apple watch layout buttons wrist") || schedule || places || progression || graph || advanced || matches("training rep ranges reps progression every exercise") || live || timer || warmups || appearance || units || ordering || log || backups || healthMatch || matches("how dossier works tutorial tour walkthrough setup again") || matches("send feedback shake reports idea bug problem privacy policy support help contact")) {
            NothingHere.search(search, words: "Try a simpler word, like timer or units.")
        }
    }

    /// `scrollBar`: long lists (every exercise's rep range) show the scroll bar, so it can be dragged through.
    ///
    /// The page is type-erased on purpose. Without it every sub-page's full view type nests inside the Settings
    /// home's type, and in build 23 that type grew deep enough that resolving it at launch overflowed the iPhone's
    /// 1 MB main-thread stack (the simulator's 8 MB stack hid it). Keep the erasure.
    private func destination<Details: View>(_ name: String, _ icon: String, blurb: String? = nil,
                                            value: String? = nil, scrollBar: Bool = false,
                                            @ViewBuilder details: @escaping () -> Details) -> some View {
        NavigationLink {
            SettingsPage(name: name, scrollBar: scrollBar, columnWidth: columnWidth, margin: margin) { AnyView(details()) }
        } label: {
            SettingsListRow(title: name, systemImage: icon, value: value, blurb: blurb)
        }
        .buttonStyle(.row)
    }

    private var searching: Bool { !search.trimmingCharacters(in: .whitespaces).isEmpty }

    private func settingsBar(compact: Bool) -> some View {
        PageBar(title: "Settings", compact: compact,
                openSearch: openSearch,
                searching: !search.trimmingCharacters(in: .whitespaces).isEmpty) {
            EmptyView()
        } search: {
            searchField
        }
    }

    private var compactSettings: some View {
        ScrollView {
            // Not lazy: the cards differ a lot in height, and a lazy stack re-measuring them as they come back at
            // the top made the page jump down after a bounce.
            VStack(alignment: .leading, spacing: Theme.section) {
                // Typing in the search lists the matching cards themselves; otherwise the quick controls and the
                // short grouped list.
                if searching {
                    settingsIndex
                } else {
                    AnyView(quickSection).givesWayToResults()
                    Group { settingsGroups }.givesWayToResults()
                }
            }
            .animation(Theme.snappy, value: search)
            .frame(maxWidth: columnWidth)
            .padding(.horizontal, margin)
            .padding(.bottom, Theme.group)
            .frame(maxWidth: .infinity)
        }
        .returnToTop(on: .settings)
        .scrollingEndsSearch($searchFocused)
        // The app's own bar: the title gets a glass border and the search folds into a magnifying glass on
        // scroll, everything gliding left. The title keeps its size.
        .pageBar { compact in
            settingsBar(compact: compact)
                .frame(maxWidth: columnWidth)
                .padding(.horizontal, margin)
                .padding(.top, Theme.group)
                .frame(maxWidth: .infinity)
        }
    }

    var body: some View {
        NavigationStack {
            GeometryReader { page in
                let screen = ScreenSize(horizontal: hSize, vertical: vSize)
                if screen.pairs(in: page) && !typeSize.isAccessibilitySize {
                    PairedPanes {
                        VStack(spacing: Theme.block) {
                            PageBar(title: "Settings", compact: false)
                            ScrollView { AnyView(quickSection) }
                                .softEdges()
                                .returnToTop(on: .settings)
                        }
                        .paneInset()
                    } secondary: {
                        VStack(spacing: Theme.block) {
                            searchField.frame(minHeight: 52)
                            ScrollView {
                                VStack(alignment: .leading, spacing: Theme.section) {
                                    if searching { settingsIndex } else { Group { settingsGroups }.givesWayToResults() }
                                }
                                .animation(Theme.snappy, value: search)
                                .padding(.bottom, Theme.group)
                            }
                            .softEdges()
                            .returnToTop(on: .settings)
                            .scrollingEndsSearch($searchFocused)
                        }
                        .paneInset()
                    }
                    .padding(.horizontal, 10)
                } else {
                    compactSettings
                }
            }
            // The search's keyboard goes over the page: made longer under the finger that puts it away, the page jumped.
            // Only a field on the page itself (the spoken phrase, Warm-up rest) needs room above it.
            .ignoresSafeArea(makesRoom ? [] : .keyboard, edges: .bottom)
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                if !searchFocused { makesRoom = true }
            }
            .onChange(of: searchFocused) { _, focused in if focused { makesRoom = false } }
            .background(Theme.background)
            .tint(Theme.text)
            .navigationTitle("Settings")
            // Hidden or not, a bar with a large title keeps its 52 pt for a pull at the top: the page came to rest that
            // much too low, then jumped up in one frame.
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
            .cardCover(isPresented: $importing, tall: true) {
                ImportFlow(onCancel: { importing = false }, onImported: { _ in importing = false })
                    .environmentObject(model)
            }
            .cardCover(isPresented: $beginnerTips, tall: true) {
                BeginnerTipsView(onDone: { beginnerTips = false })
            }
            .cardCover(item: $feedback, tall: true) { ShakeReportSheet(draft: $0).environmentObject(model) }
            .cardCover(isPresented: $editingList, tall: true) { DayListCard().environmentObject(model) }
            .cardCover(isPresented: $addingDay) {
                PromptCard(title: "New day", placeholder: "Name", text: $newDay, actionTitle: "Add",
                           suggestions: model.workoutNames.filter { name in
                               !model.prefs.customSplit.contains { normalizeDay($0).key == normalizeDay(name).key }
                           }, onPick: { day in
                    withAnimation(Theme.spring) { model.setCustomSplit(model.prefs.customSplit + [day]) }
                    addingDay = false
                }, action: {
                    let day = model.typedDay(newDay)
                    if !day.isEmpty {
                        withAnimation(Theme.spring) { model.setCustomSplit(model.prefs.customSplit + [day]) }
                    }
                    addingDay = false
                }, cancel: { addingDay = false })
            }
        }
        .presentationSizing(.form)
    }
}

/// One subject's page. It watches the model itself: a pushed page redrawn only by the Settings home under it gets the
/// new values without the tap's animation, so cards that come and go were cut in and out.
private struct SettingsPage: View {
    let name: String
    let scrollBar: Bool
    let columnWidth: CGFloat
    let margin: CGFloat
    let details: () -> AnyView
    @PageModel private var model: AppModel
    /// Kept outside the model (see `speakWhenRestEnds`): its phrase field comes and goes with it.
    @AppStorage(RestSpeech.enabledKey) private var speaks = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.section) { details() }
                .animation(Theme.spring, value: speaks)
                .frame(maxWidth: columnWidth)
                .padding(.horizontal, margin)
                .padding(.top, Theme.group)
                .environment(\.settingsPage, name)
        }
        // iOS lifts a typed field just clear of the keyboard: this much more, so that the taller buttons beside it
        // (Warm-up rest) are clear of it too.
        .safeAreaPadding(.bottom, 24)
        .scrollIndicators(scrollBar ? .visible : .hidden, axes: .vertical)
        .returnToTop(on: .settings)
        .pageTitle(name)
    }
}

// MARK: - Home: quick controls, then the grouped list

extension SettingsScreen {
    /// The Settings page itself: what gets changed often sits on top and changes in place; everything else is one
    /// row per subject, showing its current value, opening its own page.
    @ViewBuilder private var settingsGroups: some View {
        SettingsGroup(title: "Training") {
            destination("Schedule", "calendar", blurb: "Your workout days, rest days and other training.", value: scheduleValue) { dayListCard; splitCard; scheduleCard; sportCard }
            rowDivider()
            destination("Places", "mappin.and.ellipse", blurb: "Where you train: the gym, home, or places you add.",
                        value: "\(model.places.count)") { PlacesList() }
            rowDivider()
            destination("Progression", "chart.line.uptrend.xyaxis", blurb: "When the suggested reps and weight go up.", value: progressionValue) { progressionCard; graphCard; likelyCard; advancedCard }
            rowDivider()
            destination("Rep ranges", "arrow.up.and.down.text.horizontal", blurb: "How many reps to aim for on each exercise.", scrollBar: true) { RepRangeList() }
            rowDivider()
            destination("Rest timer", "timer", blurb: "How long you rest, and how you hear it is over.", value: restValue) { restCard; warmupCard }
            rowDivider()
            destination("Units", "ruler", blurb: "Pounds or kilograms, and the speed for cardio.", value: "\(model.prefs.units) · \(model.speedUnit)") { unitsCard }
        }
        SettingsGroup(title: "Look and devices") {
            destination("Workout colors", "paintpalette", blurb: "A color for each workout on Today and in History.", value: colorsValue) { colorsCard }
            rowDivider()
            destination("Today’s workout", "checkmark.square", blurb: "How Today lists your sets, planned and done.",
                        value: model.prefs.finishedLayout == FinishedLayout.rows ? "Set by set" : "In a line") { finishedCard }
            rowDivider()
            destination("Live Activity", "platter.filled.top.iphone", blurb: "Your workout on the Lock Screen and Dynamic Island.", value: liveValue) { liveCard }
            rowDivider()
            destination("Apple Watch", "applewatch", blurb: "How the logging buttons are laid out on your wrist.",
                        value: model.prefs.watchLayout == WatchLayout.both ? "Both at once" : "One at a time") { watchCard }
            rowDivider()
            destination("Apple Health", "heart", blurb: "Saves your workouts to Health, and reads walks and your heart rate in classes from your Watch.", value: healthOn || healthReads || healthClasses ? "On" : "Off") { healthCard }
        }
        SettingsGroup(title: "Data and help") {
            destination("Your log", "doc.text", blurb: "Import, export or read your whole log.") { logExportCard }
            rowDivider()
            destination("Backups", "icloud", blurb: "Restore everything as it was on an earlier day.", value: cloud.status == .on ? "iCloud" : "Daily") { backupCard }
            rowDivider()
            destination("Help and tips", "questionmark.circle", blurb: "The tutorial, the first setup and the lifting basics.") { tutorialRow; beginnerCard }
            rowDivider()
            destination("Feedback", "bubble.left", blurb: "Report a problem, get help, or read the privacy policy.") { feedbackCard }
        }
    }

    private var scheduleValue: String {
        model.schedule.mode == .weekly ? "Weekly" : "Rotation"
    }

    private var progressionValue: String {
        let rule = globalRule(model.settings, units: model.prefs.logUnit)
        return "\(defaultRepRange(model.settings).upperBound) reps, +\(jsNumber(model.scale.shown(rule.increment))) \(model.prefs.units)"
    }

    private var restValue: String {
        model.prefs.restTimer ? RestFormat.clock(model.prefs.restSeconds) : "Off"
    }

    private var colorsValue: String {
        model.prefs.weekColors ? DayPalette.named(model.prefs.colorPalette).name : "Plain"
    }

    private var liveValue: String {
        model.prefs.lockScreen == .off && model.prefs.island == .off ? "Off" : "On"
    }

    /// Rest length, units, look and exercise order as four small tiles, then the switches used most.
    private var quickSection: some View {
        let restTile = QuickTile(title: "Rest", blurb: "Between sets. Main lifts get \(ExerciseRest.mainExtra) seconds more.") {
            SettledValue(value: model.prefs.restSeconds, save: { model.setRestSeconds($0) }) { rest in
                let seconds = rest.wrappedValue
                HStack(spacing: 4) {
                    Button { stepRest(rest, -1) } label: { Image(systemName: "minus") }
                        .buttonStyle(QuickStepStyle())
                        .disabled(seconds <= Self.restRange.lowerBound)
                        .holdToRepeat { stepRest(rest, -1) }
                        .accessibilityLabel("Shorter rest")
                    Text(RestFormat.clock(seconds))
                        .font(.title3.bold())
                        .fontDesign(.rounded)
                        .monospacedDigit()
                        .contentTransition(.digits("\(seconds)"))
                        .fixedSize()
                        .frame(maxWidth: .infinity)
                    Button { stepRest(rest, 1) } label: { Image(systemName: "plus") }
                        .buttonStyle(QuickStepStyle())
                        .disabled(seconds >= Self.restRange.upperBound)
                        .holdToRepeat { stepRest(rest, 1) }
                        .accessibilityLabel("Longer rest")
                }
                .animation(Theme.quick, value: seconds)
            }
            .opacity(model.prefs.restTimer ? 1 : 0.45)
            .frame(maxHeight: .infinity)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
        let unitsTile = QuickTile(title: "Units", blurb: "For every weight in the app.") {
            ChoiceBar(options: [("lb", "lb"), ("kg", "kg")],
                      selection: Binding(get: { model.prefs.units }, set: { model.setUnits($0) }))
        }
        // Three choices need the full width: in a half-width tile the capsules were jammed together.
        let lookTile = QuickTile(title: "Look", blurb: "Dark, Light, or Auto to match your \(Device.name).") {
            ChoiceBar(options: [("Dark", "dark"), ("Light", "light"), ("Auto", "system")],
                      selection: Binding(get: { model.prefs.appearance },
                                         set: { value in AppearanceFade.run(to: value) { model.setAppearance(value) } }))
        }
        let orderTile = QuickTile(title: "Exercise order", blurb: Self.orderExplain) {
            orderChoice
        }
        return VStack(alignment: .leading, spacing: Theme.section) {
            if typeSize >= .xxLarge {
                // One tile per line at large text sizes: half a small iPhone has no room for the time between − and +.
                restTile
                unitsTile
            } else {
                // Both tiles as tall as the taller one, however long the lines under them are.
                Grid(alignment: .topLeading, horizontalSpacing: Theme.near, verticalSpacing: Theme.near) {
                    GridRow { restTile.name; unitsTile.name }
                    GridRow { restTile.tile; unitsTile.tile }
                    GridRow { restTile.caption; unitsTile.caption }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            lookTile
            orderTile
            // One card, as rows that belong together stand on Apple's pages: the list under them comes up sooner.
            SettingsCard(title: "While you train", explain: Self.trainBlurb, rows: true) {
                Group {
                    SettingSwitch("Rest timer", isOn: Binding(
                        get: { model.prefs.restTimer },
                        set: { on in
                            if on, model.prefs.restNotify { RestNotifications.requestPermission() }
                            withAnimation(Theme.spring) { model.setRestTimer(on) }
                        }))
                    Divider()
                    SettingSwitch("Speak when rest ends", isOn: Binding(
                        get: { speakWhenRestEnds },
                        set: { on in
                            withAnimation(Theme.spring) { speakWhenRestEnds = on }
                            if on, model.restEnds != nil { RestSpeaker.shared.beginRest() } else if !on { RestSpeaker.shared.cancel() }
                        }))
                    Divider()
                    SettingSwitch("Show RPE in logging screen", isOn: Binding(get: { model.prefs.showRPE },
                                                set: { on in withAnimation(Theme.snappy) { model.setShowRPE(on) } }))
                    Divider()
                    SettingSwitch("Show 1RM in logging screen", isOn: Binding(get: { model.prefs.showOneRM },
                                                set: { on in withAnimation(Theme.snappy) { model.setShowOneRM(on) } }))
                }
                .environment(\.settingsRow, Theme.row)
            }
        }
    }
}

/// The line between two list rows, starting under the row's name rather than its icon.
private func rowDivider() -> some View { Divider().padding(.leading, 44) }

/// A titled group of list rows on one tile, the rows split by thin lines.
private struct SettingsGroup<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.near) {
            SettingsTitle(title)
            VStack(spacing: 0) { content }
                .environment(\.settingsRow, Theme.row)
                .padding(.horizontal, Theme.inset)
                .background(Theme.tile, in: Theme.squircle)
        }
    }
}

/// One of the four small tiles at the top of Settings: a control that changes in place, its name over the tile and what it
/// does under it, as on the other pages. Side by side, the names, the tiles and the lines under them are laid out apart.
private struct QuickTile<Content: View>: View {
    let title: String
    let blurb: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.near) {
            name
            tile
            caption
        }
    }

    var name: some View {
        SettingsTitle(title).fixedSize(horizontal: false, vertical: true)
    }

    var tile: some View {
        content.environment(\.choicesFade, true)
            .padding(4)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.tile, in: Theme.squircle)
    }

    var caption: some View {
        SettingBlurb(blurb)
            .padding(.horizontal, Theme.inset)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The quick rest tile's − and +: the app's bordered glass, round, as high as the choices beside it.
private struct QuickStepStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        GlassSquircleStyle(height: Theme.tap, radius: Theme.tap / 2, inset: 4).makeBody(configuration: configuration)
            .font(.body.weight(.semibold))
            .frame(width: Theme.tap)
            // Touches just outside count too.
            .contentShape(Rectangle().inset(by: -4))
            .felt()
    }
}

// MARK: - Cards

extension SettingsScreen {
    /// The lifting basics for brand new lifters: the tips button on Today, and the tips themselves.
    fileprivate var beginnerCard: some View {
        SettingsSection(title: "Beginner tips") {
            SettingToggle("Tips button", "A lightbulb beside the workout name on Today that opens the lifting basics.", isOn: Binding(get: { model.prefs.beginnerTips },
                                                set: { on in withAnimation(Theme.spring) { model.setBeginnerTips(on) } }))
            SettingsCard(explain: "Short notes for brand new lifters: form, pain, plans, progress and recovery.", rows: true) {
                Button { beginnerTips = true } label: {
                    SettingsRowLabel(title: "Lifting basics", systemImage: "lightbulb")
                }
                .buttonStyle(.row)
            }
        }
    }

    fileprivate var tutorialRow: some View {
        VStack(alignment: .leading, spacing: Theme.section) {
            SettingsCard(explain: "A practice workout and short topics to choose from: warm-ups, drop sets, plans, charts and more. It runs on sample workouts, so your own log stays as it is.", rows: true) {
                Button { Walkthrough.shared.begin(model) } label: {
                    SettingsRowLabel(title: "Tutorial", systemImage: "play.circle")
                }
                .buttonStyle(.row)
            }
            SettingsCard(explain: "Walk through the first-run setup. Your log stays as it is.", rows: true) {
                Button { withAnimation(Theme.spring) { model.restartSetup() } } label: {
                    SettingsRowLabel(title: "Set up again", systemImage: "arrow.counterclockwise")
                }
                .buttonStyle(.row)
            }
        }
    }

    @ViewBuilder
    fileprivate var progressionCard: some View {
        let rule = globalRule(model.settings, units: model.prefs.logUnit)
        let increment = model.scale.shown(rule.increment)
        let units = model.prefs.units
        SettingsSection(title: "Progression") {
            SettingsCard(explain: "The top of the range, unless an exercise has its own. Dossier suggests one more rep each time until you get there.") {
                SettledValue(value: defaultRepRange(model.settings).upperBound,
                             save: { reps in withAnimation(Theme.quick) { model.setTopReps(reps) } }) { top in
                    StepperRow(title: "Reps to move up",
                               value: "\(top.wrappedValue)",
                               canDecrease: { top.wrappedValue > 1 }, canIncrease: { top.wrappedValue < 30 },
                               decrease: { top.wrappedValue -= 1 }, increase: { top.wrappedValue += 1 })
                        .animation(Theme.quick, value: top.wrappedValue)
                }
            }
            // The same step as the workout's − and +: 5 lb or 2.5 kg.
            SettingsCard(explain: "How much heavier the next weight is. After two workouts in a row at the top of the range, add this and aim for one rep under the top.") {
                SettledValue(value: increment,
                             save: { weight in withAnimation(Theme.quick) { model.setWeightToAdd(model.scale.stored(weight)) } }) { added in
                    StepperRow(title: "Weight to add",
                               value: "\(jsNumber(added.wrappedValue)) \(units)",
                               canDecrease: { added.wrappedValue > model.step }, canIncrease: { added.wrappedValue < 50 },
                               decrease: { added.wrappedValue = max(model.step, added.wrappedValue - model.step) },
                               increase: { added.wrappedValue = min(50, added.wrappedValue + model.step) })
                        .animation(Theme.quick, value: added.wrappedValue)
                }
            }
        }
    }

    /// The two progression values as they are now, for the steppers' holds and drags.
    /// Every exercise's rep range, on its own page.
    fileprivate var repRangesCard: some View {
        SettingsCard(title: "Rep ranges", explain: "How many reps to aim for on each exercise.", rows: true) {
            destination("Rep ranges", "arrow.up.and.down.text.horizontal",
                        blurb: "How many reps to aim for on each exercise.", scrollBar: true) { RepRangeList() }
        }
    }

    /// RPE and 1RM: one switch each, both off by default. Off, nothing about them shows anywhere.
    fileprivate var advancedCard: some View {
        SettingsSection(title: "RPE and 1RM") {
            SettingToggle("Show RPE in logging screen", Self.rpeBlurb, isOn: Binding(get: { model.prefs.showRPE },
                                        set: { on in withAnimation(Theme.snappy) { model.setShowRPE(on) } }))
            SettingToggle("Show 1RM in logging screen", Self.oneRMBlurb, isOn: Binding(get: { model.prefs.showOneRM },
                                        set: { on in withAnimation(Theme.snappy) { model.setShowOneRM(on) } }))
        }
    }

    /// What the graphs of weights draw. Steady from the start (Henry, 2026-12-27).
    fileprivate var graphCard: some View {
        SettingsCard(title: "Graph line", explain: Self.graphExplain, choices: true) {
            ChoiceBar(options: [("Steady", "steady"), ("Estimated max", "estimate")],
                      selection: Binding(get: { model.prefs.chartsEstimate ? "estimate" : "steady" },
                                         set: { model.setChartsEstimate($0 == "estimate") }))
        }
    }

    /// On from the start (Henry, 2026-12-30).
    fileprivate var likelyCard: some View {
        SettingToggle("Expected dates on goals", "The two weeks you’d reach a goal in if you keep the pace of your last three months. Shows once a lift has 8 workouts and is clearly going up. It’s a rough guide: progress often slows down, so many goals take longer.",
                      isOn: Binding(get: { model.prefs.goalLikely }, set: { on in withAnimation(Theme.snappy) { model.setGoalLikely(on) } }))
    }

    private static let graphExplain = "Steady: your heaviest set each day, with easier days as gray dots off the line. Estimated max: the most you could lift once, worked out from your best set each day."

    private static let trainBlurb = "The rest timer starts by itself when you log a set, and your next set is read out when it ends. RPE is how hard a set felt, from 6 to 10. 1RM is the most you could lift once."
    private static let rpeBlurb = "Rate how hard each set felt, from 6 to 10, under the weight and reps. In Edit plan, choose how hard each set should be."
    private static let oneRMBlurb = "The most you could lift once, estimated from each set. Also on your charts and past workouts."

    fileprivate var unitsCard: some View {
        VStack(alignment: .leading, spacing: Theme.section) {
            SettingsCard(title: "Weight", explain: "Shows every weight in the unit you choose, plans, history and goals included. Your original numbers stay saved.", choices: true) {
                ChoiceBar(options: [("lb", "lb"), ("kg", "kg")],
                          selection: Binding(get: { model.prefs.units }, set: { model.setUnits($0) }))
            }
            SettingsCard(title: "Cardio speed", explain: "The speed and pace shown for cardio.", choices: true) {
                ChoiceBar(options: [("mph · min/mi", "mph"), ("km/h · min/km", "km/h")],
                          selection: Binding(get: { model.speedUnit }, set: { model.setSpeedUnit($0) }))
            }
            PowerlifterOption()
        }
    }

    /// A choice's name inside a card.
    private func choiceTitle(_ title: String) -> some View {
        Text(title).font(.body.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
    }

    private var orderCard: some View {
        SettingsCard(title: "Exercise order", explain: Self.orderExplain, choices: true) { orderChoice }
    }

    private var orderChoice: some View {
        ChoiceBar(options: [("Finished first", "auto"), ("Keep my order", "manual")],
                  selection: Binding(get: { model.prefs.automaticOrder ? "auto" : "manual" },
                                     set: { model.setAutomaticOrder($0 == "auto") }))
    }

    /// What each choice does to the workout's list.
    private static let orderExplain = "Finished first: an exercise you finish moves above the ones you have left. Keep my order: nothing moves unless you hold and drag it."

    @ViewBuilder
    fileprivate var appearanceCard: some View {
        SettingsCard(title: "Appearance",
                     explain: "Dark, Light, or Auto to match your \(Device.name).", choices: true) {
            ChoiceBar(options: [("Dark", "dark"), ("Light", "light"), ("Auto", "system")],
                      selection: Binding(get: { model.prefs.appearance },
                                         set: { value in AppearanceFade.run(to: value) { model.setAppearance(value) } }))
        }
        colorsCard
        finishedCard
    }

    fileprivate var colorsCard: some View {
        SettingsSection(title: "Workout colors") {
            SettingsCard(explain: "Color gives each workout its own color, in Today’s week and on the History calendar. Plain leaves them all alike.", choices: true) {
                ChoiceBar(options: [("Plain", "plain"), ("Color", "color")],
                          selection: Binding(get: { model.prefs.weekColors ? "color" : "plain" },
                                             set: { value in withAnimation(Theme.snappy) { model.setWeekColors(value == "color") } }))
            }
            if model.prefs.weekColors {
                SettingsCard(explain: "Choose a set of colors, then tap a workout to change its own. Choosing a color another workout has swaps the two.") {
                    choiceTitle("Palette")
                    WorkoutColorPicker()
                }
                .transition(Theme.unfold)
            }
        }
    }

    fileprivate var finishedCard: some View {
        SettingsSection(title: "Today’s workout") {
            SettingsCard(explain: "How Today lists your sets, in the plan before a workout and in the recap after it. Set by set gives each set its own line, and a long recap ends in \"+ more\" so the week still fits.") {
                HStack(spacing: 12) {
                    finishedChoice(FinishedLayout.line, "Sets in a line")
                    finishedChoice(FinishedLayout.rows, "Set by set")
                }
            }
            SettingToggle("Summary after Finish", "Shows your sets and any new bests when you tap Finish.", isOn: Binding(get: { model.prefs.showSummary },
                                                         set: { on in withAnimation(Theme.snappy) { model.setShowSummary(on) } }))
            if model.prefs.showSummary {
                SettingsCard(title: "Sound after Finish", explain: "Plays as the summary’s check appears, over your music without stopping it, and never while your \(Device.name) is on silent. Tap one to hear it.", choices: true) {
                    ChoiceBar(options: [("Two notes", FinishChoice.twoNotes), ("One note", .oneNote), ("Plate", .plate), ("No sound", .silent)],
                              selection: Binding(get: { model.prefs.finishSound }, set: { sound in
                                  model.setFinishSound(sound)
                                  FinishSound.play(sound)
                              }), wraps: true)
                }
                .transition(Theme.unfold)
            }
            SettingToggle("Cooldown button", "A button after a workout or class for light cardio, stretching, bands or foam rolling.", isOn: Binding(get: { model.prefs.cooldownButton },
                                                    set: { on in withAnimation(Theme.snappy) { model.setCooldownButton(on) } }))
        }
    }

    @ViewBuilder
    fileprivate var sportCard: some View {
        let days = Set(model.prefs.sportDays)
        SettingsCard(title: "Other training",
                     explain: "A sport or class you do besides lifting, and the weekdays you do it. On those days the suggested weights are easier: Maintain repeats your last weight, Light goes a little under it.") {
            TextField("Sport", text: Binding(
                get: { model.prefs.sportName },
                set: { model.setSportName($0) }
            ), prompt: Text("Sport, e.g. BJJ"))
            .font(.body.weight(.semibold))
            .namesTyping()
            .tapsAnywhere()

            choiceTitle("Days")
            // Seven glass circles in a row: one container, so they render as one layer.
            GlassEffectContainer(spacing: 6) {
                HStack(spacing: 6) {
                    // In the locale's week order (Monday first where that is the custom).
                    ForEach(0..<7, id: \.self) { i in
                        let weekday = (i + Calendar.log.firstWeekday - 1) % 7 + 1
                        let on = days.contains(weekday)
                        Button {
                            var next = days
                            if on { next.remove(weekday) } else { next.insert(weekday) }
                            withAnimation(Theme.spring) { model.setSportDays(Array(next)) }
                        } label: {
                            Text(Calendar.log.veryShortStandaloneWeekdaySymbols[weekday - 1])
                        }
                        .buttonStyle(DayToggleStyle(selected: on))
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel(Calendar.log.weekdaySymbols[weekday - 1])
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }

            choiceTitle("On those days")
            ChoiceBar(options: [("Maintain", Effort.maintain), ("Light", Effort.light)],
                      selection: Binding(get: { model.prefs.sportEffort }, set: { model.setSportEffort($0) }))
        }
        ForEach(model.prefs.additionalTraining) { entry in
            let binding = Binding<ExtraTraining>(get: {
                model.prefs.additionalTraining.first { $0.id == entry.id } ?? entry
            }, set: { value in
                model.setExtraTraining(model.prefs.additionalTraining.map { $0.id == value.id ? value : $0 })
            })
            SettingsCard(title: "Other training", explain: "Another activity, with its own days.") {
                TextField("Activity, e.g. Swimming", text: binding.name)
                    .namesTyping()
                    .tapsAnywhere()
                HStack(spacing: 6) {
                    ForEach(0..<7, id: \.self) { i in
                        let day = (i + Calendar.log.firstWeekday - 1) % 7 + 1
                        let selected = entry.days.contains(day)
                        Button {
                            withAnimation(Theme.spring) {
                                binding.days.wrappedValue = selected ? entry.days.filter { $0 != day } : entry.days + [day]
                            }
                        } label: { Text(Calendar.log.veryShortStandaloneWeekdaySymbols[day - 1]) }
                        .buttonStyle(DayToggleStyle(selected: selected))
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel(Calendar.log.weekdaySymbols[day - 1])
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                ChoiceBar(options: [("Maintain", Effort.maintain), ("Light", Effort.light)], selection: binding.effort)
                Button(role: .destructive) {
                    withAnimation(Theme.spring) {
                        model.setExtraTraining(model.prefs.additionalTraining.filter { $0.id != entry.id })
                    }
                } label: {
                    Label("Remove activity", systemImage: "trash").frame(minHeight: Theme.tap).contentShape(Rectangle())
                }
            }
        }
        Button("Add activity", systemImage: "plus") {
            withAnimation(Theme.spring) { model.setExtraTraining(model.prefs.additionalTraining + [ExtraTraining()]) }
        }.buttonStyle(.second).felt()
    }

    /// Rotation (a rest day after every N workout days) or Weekly (a day type or Rest for each weekday).
    @ViewBuilder
    fileprivate var scheduleCard: some View {
        let schedule = model.schedule
        VStack(alignment: .leading, spacing: 8) {
            SettingsCard(title: "Schedule",
                         explain: "Rotation puts a rest day after a set number of workout days. Weekly gives every weekday its own workout or rest. A day you plan yourself always wins.",
                         alwaysTitled: true) {
                ChoiceBar(options: [("Rotation", Schedule.Mode.rotation), ("Weekly", Schedule.Mode.weekly)],
                          selection: Binding(
                            get: { schedule.mode },
                            set: { mode in
                                var next = schedule
                                next.mode = mode
                                // First time on Weekly: start from what each weekday usually was lately.
                                if mode == .weekly, next.weekly.allSatisfy({ isRestDay($0) }) {
                                    next.weekly = weeklyGuess(model.doc, model.now)
                                }
                                withAnimation(Theme.spring) { model.setSchedule(next) }
                            }))
                if schedule.mode == .rotation {
                    // The app's big − / + (the stock stepper was too small to hit).
                    let every = schedule.restEvery
                    StepperRow(title: "Rest after every",
                               value: "\(every) workout \(every == 1 ? "day" : "days")",
                               canDecrease: { model.schedule.restEvery > 1 }, canIncrease: { model.schedule.restEvery < 7 },
                               decrease: { setRestEvery(model.schedule.restEvery - 1) },
                               increase: { setRestEvery(model.schedule.restEvery + 1) })
                        .transition(Theme.change)
                } else {
                    let weekdays = Calendar.log.weekdaySymbols
                    // In the locale's week order, as the days of Other training under it.
                    ForEach((0..<7).map { ($0 + Calendar.log.firstWeekday - 1) % 7 }, id: \.self) { i in
                        HStack {
                            Text(weekdays[i]).font(.body.weight(.medium))
                            Spacer(minLength: 8)
                            WeekdayDayPicker(weekday: weekdays[i], current: schedule.weekly[i],
                                             options: scheduleDayOptions(including: schedule.weekly[i])) { name in
                                var next = model.schedule
                                next.weekly[i] = name
                                withAnimation(Theme.snappy) { model.setSchedule(next) }
                            }
                        }
                        .transition(Theme.change)
                    }
                }
            }
            if schedule.guessed {
                SettingBlurb("Guessed from your history until you change it.")
                    .padding(.horizontal, Theme.inset)
                    .transition(Theme.unfold)
            }
        }
    }

    private func setRestEvery(_ n: Int) {
        var next = model.schedule
        next.restEvery = min(7, max(1, n))
        withAnimation(Theme.quick) { model.setSchedule(next) }
    }

    /// A weekday's day type in Schedule: tapping it opens the choices beside it (`optionsMenu`).
    fileprivate struct WeekdayDayPicker: View {
        let weekday: String
        let current: String
        let options: [String]
        let pick: (String) -> Void
        private struct Choosing: Identifiable { let id: String }
        @State private var choosing: Choosing?
        @State private var sources = MenuSources()

        var body: some View {
            Button { choosing = Choosing(id: weekday) } label: {
                HStack(spacing: 4) {
                    Text(current).rolls(current)
                    Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.semibold))
                }
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.text)
                .frame(minHeight: Theme.tap)
                .contentShape(Rectangle())
            }
            .buttonStyle(.press)
            .accessibilityLabel("\(weekday): \(current)")
            .menuSource(weekday, in: sources)
            .optionsMenu(item: $choosing, sources: sources) { _ in
                OptionsMenu(title: weekday, options: options.map { name in
                    MenuOption(title: name, selected: name == current) { pick(name) }
                })
            }
        }
    }

    /// The day types a weekday can be set to: the ones on Today's list, Push, Pull and Legs unless taken off it, then Rest.
    private func scheduleDayOptions(including current: String) -> [String] {
        var names: [String] = []
        let usual = ["Push", "Pull", "Legs", "Cardio"].filter { !model.isDayRemoved($0) }
        for name in model.workoutNames + usual + [current] where !isRestDay(name) {
            if !names.contains(where: { normalizeDay($0).key == normalizeDay(name).key }) { names.append(name) }
        }
        return names + [restDayName]
    }

    /// Which workouts Today offers, edited on its own card (also opened from the name list on Today).
    fileprivate var dayListCard: some View {
        SettingsCard(title: "Your workouts",
                     explain: "What you swipe through on Today. Removing one keeps its workouts in History.") {
            Button { editingList = true } label: {
                HStack(spacing: 12) {
                    Text(model.workoutNames.joined(separator: ", ")).font(.body.weight(.semibold))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "pencil").font(.body.weight(.semibold))
                }
                .foregroundStyle(Theme.text)
                .frame(minHeight: Theme.tap)
                .contentShape(Rectangle())
            }
            .buttonStyle(.row)
            .accessibilityLabel("Edit your workouts")
        }
    }

    @ViewBuilder
    fileprivate var splitCard: some View {
        SettingsCard(title: "How your days repeat",
                     explain: "The order your workouts come in, which decides what Today suggests next.") {
            VStack(spacing: 0) {
                ForEach(SplitPreset.allCases, id: \.self) { preset in
                    let on = model.prefs.split == preset
                    Button {
                        withAnimation(Theme.spring) { model.setSplit(preset) }
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(preset.title).font(.body.weight(.semibold))
                                SettingBlurb(splitBlurb(preset))
                            }
                            .padding(.vertical, 6)
                            Spacer()
                            if on { Image(systemName: "checkmark").font(.body.weight(.semibold)).transition(Theme.grow()) }
                        }
                        .foregroundStyle(Theme.text)
                        .frame(minHeight: Theme.tap)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.row)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .sensoryFeedback(.selection, trigger: model.prefs.split)

            if model.prefs.split == .custom {
                VStack(alignment: .leading, spacing: 0) {
                    Divider()
                    customDays
                }
                .transition(Theme.unfold)
            }
        }
    }

    private func splitBlurb(_ preset: SplitPreset) -> String {
        switch preset {
        case .auto: "Follows the order in your past workouts."
        case .pushPullLegs: "Three days, then around again."
        case .upperLowerAB: "Lower A, Upper A, Lower B, Upper B."
        case .upperLower: "Two days, taking turns."
        case .fullBody: "The same workout name every time."
        case .beginner: "Push, Pull and Legs. 4 exercises a day, 3 sets each."
        case .custom: "Your own list of days, in your order."
        }
    }

    @ViewBuilder
    private var customDays: some View {
        let days = model.prefs.customSplit
        ForEach(numbered(days, by: { $0 })) { item in
            let i = item.index
            let day = item.value
            HStack(spacing: 8) {
                Text("\(i + 1)").font(.body.weight(.bold)).fontDesign(.rounded).monospacedDigit().frame(width: 24)
                Text(day).font(.body.weight(.semibold)).frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    var next = days
                    next.swapAt(i, i - 1)
                    withAnimation(Theme.spring) { model.setCustomSplit(next) }
                } label: { Image(systemName: "arrow.up") }
                .buttonStyle(GlassCircleStyle(size: Theme.tap)).felt()
                .disabled(i == 0)
                .accessibilityLabel("Move \(day) up")
                Button {
                    var next = days
                    next.remove(at: i)
                    withAnimation(Theme.spring) { model.setCustomSplit(next) }
                } label: { Image(systemName: "minus") }
                .buttonStyle(GlassCircleStyle(size: Theme.tap)).felt()
                .accessibilityLabel("Remove \(day)")
            }
        }
        Button {
            addingDay = true
        } label: {
            Label("Add day", systemImage: "plus")
        }
        .buttonStyle(GlassCapsuleStyle())
    }

    /// The Apple Watch app's logging layout, picked from two small drawings of it.
    private var watchCard: some View {
        SettingsCard(title: "Apple Watch",
                     explain: "One at a time has the biggest buttons: tap weight or reps, then − or +. Both at once gives weight and reps their own − and + on one screen.") {
            HStack(spacing: 12) {
                watchChoice(WatchLayout.one, "One at a time")
                watchChoice(WatchLayout.both, "Both at once")
            }
        }
    }

    private func watchChoice(_ value: String, _ name: String) -> some View {
        let on = model.prefs.watchLayout == value
        return Button {
            Haptics.lightTap()
            withAnimation(Theme.snappy) { model.setWatchLayout(value) }
        } label: {
            VStack(spacing: 8) {
                WatchLayoutPreview(layout: value)
                Text(name)
                    .font(.subheadline.weight(on ? .bold : .medium))
                    .foregroundStyle(on ? Theme.text : Theme.mid)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(Theme.tile, in: Theme.squircleSmall)
            .overlay { if on { Theme.squircleSmall.strokeBorder(Theme.accent, lineWidth: 2.5) } }
            .contentShape(Theme.squircleSmall)
        }
        .buttonStyle(.press)
        .accessibilityLabel(name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// One of Today's two workout layouts, drawn small with sample sets, so both can be compared here.
    private func finishedChoice(_ value: String, _ name: String) -> some View {
        let on = model.prefs.finishedLayout == value
        return Button {
            Haptics.lightTap()
            withAnimation(Theme.snappy) { model.setFinishedLayout(value) }
        } label: {
            VStack(spacing: 8) {
                FinishedLayoutPreview(layout: value)
                Text(name)
                    .font(.subheadline.weight(on ? .bold : .medium))
                    .foregroundStyle(on ? Theme.text : Theme.mid)
            }
            .frame(maxWidth: .infinity)
            .padding(8)
            .background(Theme.tile, in: Theme.squircleSmall)
            .overlay { if on { Theme.squircleSmall.strokeBorder(Theme.accent, lineWidth: 2.5) } }
            .contentShape(Theme.squircleSmall)
        }
        .buttonStyle(.press)
        .accessibilityLabel(name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var liveCard: some View {
        VStack(alignment: .leading, spacing: Theme.section) {
            visibility("Lock Screen", "What the Lock Screen shows during a workout. Workout shows details even between timers. Timer only shows them during rest.", \.lockScreen)
            VStack(alignment: .leading, spacing: 0) {
                visibility("Dynamic Island", "What shows at the top of the screen in other apps. iOS may still show the app’s icon or name there when it is off. Set both to Off to stop the Live Activity.", \.island)
                // No gap of its own while there is nothing to say.
                if model.prefs.lockScreen != .off || model.prefs.island != .off {
                    PhoneOffNote(about: .activities).padding(.horizontal, Theme.inset).transition(Theme.unfold)
                }
            }
            .animation(Theme.spring, value: model.prefs.lockScreen == .off && model.prefs.island == .off)
        }
    }

    private func visibility(_ title: String, _ blurb: String, _ key: WritableKeyPath<Prefs, WorkoutVisibility>) -> some View {
        SettingsCard(title: title, explain: blurb, choices: true) {
            ChoiceBar(options: [("Workout", WorkoutVisibility.workout), ("Timer only", .timer), ("Off", .off)],
                      selection: Binding(get: { model.prefs[keyPath: key] },
                                         set: { model.setVisibility(key, $0) }))
        }
    }

    fileprivate var restCard: some View {
        SettingsSection(title: "Rest timer") {
            SettingToggle("Rest timer", "Starts by itself when you log a set, and counts down so you know when to go again.", isOn: Binding(
                get: { model.prefs.restTimer },
                set: { on in
                    if on, model.prefs.restNotify { RestNotifications.requestPermission() }
                    withAnimation(Theme.spring) { model.setRestTimer(on) }
                }
            ))
            if model.prefs.restTimer {
                VStack(alignment: .leading, spacing: Theme.section) {
                    restLengthCard
                    SettingsCard(explain: "A notification with your next set when you are out of the app or the screen is off.", rows: true) {
                        SettingSwitch("Notify when rest ends", isOn: Binding(
                            get: { model.prefs.restNotify },
                            set: { on in
                                if on { RestNotifications.requestPermission() }
                                withAnimation(Theme.spring) { model.setRestNotify(on) }
                            }
                        ))
                        if model.prefs.restNotify {
                            PhoneOffNote(about: .notifications, divided: true).transition(Theme.unfold)
                        }
                    }
                    SettingToggle("Tap at ten seconds", "One light tap ten seconds before the rest ends, on your iPhone with Dossier on screen and on your Apple Watch.", isOn: Binding(
                        get: { model.prefs.restHeadsUp },
                        set: { model.setRestHeadsUp($0) }
                    ))
                    speechCard
                }
                .transition(Theme.unfold)
            }
        }
    }

    /// How long a rest is, for every exercise and for one.
    private var restLengthCard: some View {
        SettingsCard(explain: "Main lifts, like squats, presses and rows, get \(ExerciseRest.mainExtra) seconds more. Any exercise can have its own rest.", rows: true) {
            SettledValue(value: model.prefs.restSeconds, save: { model.setRestSeconds($0) }) { rest in
                StepperRow(title: "Rest between sets",
                           value: RestFormat.clock(rest.wrappedValue),
                           canDecrease: { rest.wrappedValue > Self.restRange.lowerBound },
                           canIncrease: { rest.wrappedValue < Self.restRange.upperBound },
                           decrease: { stepRest(rest, -1) }, increase: { stepRest(rest, 1) })
                    .animation(Theme.quick, value: rest.wrappedValue)
            }
            .padding(.vertical, 12)
            Divider()
            destination("Rest for each exercise", "timer", blurb: "Give any exercise its own rest.", scrollBar: true) { RestLengthList() }
        }
    }

    /// The spoken cue: its switch, and while it is on what it says and who says it.
    private var speechCard: some View {
        SettingsCard(explain: "When the timer ends, says a short phrase and then your next set out loud, while Dossier is on screen.", rows: true) {
            SettingSwitch("Speak when rest ends", isOn: Binding(
                get: { speakWhenRestEnds },
                set: { on in
                    withAnimation(Theme.spring) { speakWhenRestEnds = on }
                    if on, model.restEnds != nil {
                        RestSpeaker.shared.beginRest()
                    } else if !on {
                        RestSpeaker.shared.cancel()
                    }
                }
            ))
            if speakWhenRestEnds {
                VStack(alignment: .leading, spacing: Theme.group) {
                    Divider()
                    // A labeled, outlined field with a pencil, so it reads as something to type in.
                    VStack(alignment: .leading, spacing: 6) {
                        choiceTitle("What it says first")
                        HStack(spacing: 10) {
                            TextField(RestSpeech.defaultOpening, text: $restPhrase)
                                .font(.body.weight(.semibold))
                                .textInputAutocapitalization(.sentences)
                                .submitLabel(.done)
                                .focused($phraseFocused)
                                .onSubmit(commitPhrase)
                                .onChange(of: phraseFocused) { _, focused in
                                    if !focused { commitPhrase() }
                                }
                            Image(systemName: phraseFocused ? "checkmark" : "pencil")
                                .font(.body.weight(.semibold))
                                .contentTransition(.symbolEffect(.replace))
                                .accessibilityHidden(true)
                        }
                        // A one-line field: at the largest text sizes the phrase was cut with dots.
                        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                        .padding(.horizontal, 14)
                        .frame(minHeight: Theme.tap)
                        .background(Theme.text.opacity(0.06), in: RoundedRectangle(cornerRadius: Theme.radiusSmall, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: Theme.radiusSmall, style: .continuous)
                                .strokeBorder(phraseFocused ? Theme.accent : Theme.outline, lineWidth: phraseFocused ? 2 : 1)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { phraseFocused = true }
                        .animation(Theme.snappy, value: phraseFocused)
                    }
                    RestVoicePicker(commit: commitPhrase)
                    Button("Test") {
                        commitPhrase()
                        RestSpeaker.shared.test()
                    }
                    .buttonStyle(GlassCapsuleStyle())
                    .accessibilityHint("Speaks an example")
                }
                .padding(.top, 4)
                .padding(.bottom, 12)
                .transition(Theme.unfold)
            }
        }
    }

    /// An empty field is put back to the default, so the cue always says that the rest is over.
    private func commitPhrase() {
        let trimmed = restPhrase.trimmingCharacters(in: .whitespacesAndNewlines)
        restPhrase = trimmed.isEmpty ? RestSpeech.defaultOpening : trimmed
    }

    fileprivate var warmupCard: some View {
        SettingsCard(title: "Warm-ups",
                     explain: "How long you rest after a warm-up set, when the rest timer is on. Regular sets keep their own time.") {
            SettledValue(value: model.prefs.warmupSeconds, save: { model.setWarmupSeconds($0) }) { rest in
                WarmupDuration(seconds: rest)
            }
        }
    }

    fileprivate var feedbackCard: some View {
        SettingsSection(title: "Feedback") {
            SettingsCard(explain: "Write what went wrong, or what you’d like to see.", rows: true) {
                Button {
                    feedback = ShakeDraft(image: nil, context: ShakeContext.describe(model: model, route: model.route), when: Date())
                } label: {
                    SettingsRowLabel(title: "Send feedback", systemImage: "square.and.pencil")
                }
                .buttonStyle(.row)
            }
            SettingToggle("Shake to report", "Shake your \(Device.name) to write a note with a picture of the screen. Nothing is sent until you tap Send.", isOn: Binding(
                get: { model.prefs.shakeToReport },
                set: { model.setShakeToReport($0) }
            ))
            SettingsCard(explain: "Copies of reports you sent. Open one to read it, share it, or delete it.", rows: true) {
                NavigationLink {
                    FeedbackList()
                        .environmentObject(model)
                } label: {
                    SettingsRowLabel(title: "Feedback reports", systemImage: "bubble.left")
                }
                .buttonStyle(.row)
            }
            // App Review Guideline 5.1.1(i): the privacy policy must be easy to reach inside the app.
            SettingsCard(explain: "What Dossier does with your data.", rows: true) {
                Link(destination: AppLinks.privacy) {
                    SettingsRowLabel(title: "Privacy policy", systemImage: "hand.raised")
                }
                .buttonStyle(.row)
            }
            SettingsCard(explain: "Answers to common questions, and how to reach us.", rows: true) {
                Link(destination: AppLinks.support) {
                    SettingsRowLabel(title: "Support", systemImage: "questionmark.circle")
                }
                .buttonStyle(.row)
            }
        }
    }

    /// Five ways in and out of the log. Copy log and Copy for AI are gone: the share sheet behind each Export already
    /// has Copy.
    fileprivate var logCard: some View {
        SettingsSection(title: "Your log") {
            SettingsCard(explain: "Add workouts from a file or a chatbot. You review them first.", rows: true) {
                Button { importing = true } label: {
                    SettingsRowLabel(title: "Import", systemImage: "square.and.arrow.down")
                }
                .buttonStyle(.row)
            }
            SettingsCard(explain: "Save a plain text copy.", rows: true) {
                ShareLink(item: model.text, preview: SharePreview("Dossier log")) {
                    SettingsRowLabel(title: "Export", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.row)
            }
            SettingsCard(explain: "One row for each set. Opens in Excel and Numbers.", rows: true) { ExportRow(kind: .sheet) }
            SettingsCard(explain: "Share a readable training summary.", rows: true) { ExportRow(kind: .forAI) }
            SettingsCard(explain: "Every workout, newest first. Your original log is stored on this \(Device.name).", rows: true) {
                NavigationLink {
                    LogPages(text: model.text)
                } label: {
                    SettingsRowLabel(title: "View log", systemImage: "text.alignleft")
                }
                .buttonStyle(.row)
            }
        }
    }

    fileprivate var backupCard: some View {
        SettingsSection(title: "Backups") {
            SettingsCard(explain: "Restore everything as it was on an earlier day. A copy is saved on this \(Device.name) before the first change each day, and before an import or a restore.", rows: true) {
                NavigationLink {
                    SnapshotList()
                } label: {
                    SettingsRowLabel(title: "Earlier versions", systemImage: "clock.arrow.circlepath")
                }
                .buttonStyle(.row)
            }
            // Without the iCloud entitlement the section is left out: a shipped build never says "not yet".
            if cloud.status != .notInBuild {
                VStack(alignment: .leading, spacing: 8) {
                    SettingsCard(rows: true) {
                        HStack(spacing: Theme.group) {
                            SettingsRowLabel(title: "iCloud", systemImage: "icloud")
                            if cloud.status != .starting {
                                Text(cloud.status == .on ? "On" : "Off")
                                    .font(.subheadline)
                                    .foregroundStyle(Theme.mid)
                                    .rolls(cloud.status == .on ? "On" : "Off", alignment: .trailing)
                            }
                        }
                        .accessibilityElement(children: .combine)
                        if cloud.status == .on {
                            VStack(alignment: .leading, spacing: 0) {
                                Divider()
                                NavigationLink {
                                    CloudCopyList()
                                } label: {
                                    SettingsRowLabel(title: "iCloud copies", systemImage: "icloud.and.arrow.down")
                                }
                                .buttonStyle(.row)
                            }
                            .transition(Theme.unfold)
                        }
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        switch cloud.status {
                        case .starting: SettingBlurb("Checking iCloud…")
                        case .on:
                            SettingBlurb("Your workouts, plans, goals and settings are copied to iCloud Drive after every change, with a copy for each of the last \(CloudSync.keepDays) days. Open iCloud copies to restore one. A new device gets them back on first launch.\(healthReads ? " Walks, runs and rides you added from your Apple Watch stay on this \(Device.name): Apple doesn’t allow Health data in iCloud." : "")\(healthClasses ? " So does your heart rate in classes." : "")")
                            switch cloud.waiting {
                            case .answer: SettingBlurb("The first backup waits until iCloud says whether an older log is there. Your workouts are saved on this \(Device.name). If it takes long, check your connection and iCloud storage.")
                            case .finish: SettingBlurb("Your older log is in iCloud. The two are combined when you finish this workout.")
                            case nil: EmptyView()
                            }
                            if let last = cloud.lastBackup {
                                SettingBlurb("Last backup \(last.formatted(date: Calendar.current.isDateInToday(last) ? .omitted : .abbreviated, time: .shortened)).")
                            }
                        case .signedOut: SettingBlurb("Sign in to iCloud and turn on iCloud Drive in \(Device.name) Settings.")
                        case .notInBuild: EmptyView()
                        }
                    }
                    .padding(.horizontal, Theme.inset)
                    .transition(Theme.unfold)
                }
                .animation(Theme.snappy, value: cloud.status)
                .animation(Theme.snappy, value: cloud.waiting)
            }
        }
        // Read ahead, so Earlier versions opens with its lines filled in.
        .task { await readCopies(model.snapshots.map { ($0.url, $0.date) }) }
    }
}

extension SettingsScreen {
    /// The two ways between Dossier and Apple Health: finished workouts go there, cardio from the Watch comes from there.
    fileprivate var healthCard: some View {
        SettingsSection(title: "Apple Health") {
            VStack(alignment: .leading, spacing: 8) {
                SettingToggle("Save workouts to Health", "Saves a copy of each workout when you tap Finish, so it is listed with your other workouts there. The copy has the kind of workout, its name, the start and end time and the number of sets. Your exercises, weights and reps stay in Dossier. Workouts from before you turned it on are not added.", isOn: Binding(
                    get: { healthOn && health.status != .unavailable },
                    set: { on in Task { await health.setEnabled(on) } }
                ))
                .disabled(health.status == .unavailable)
                Group {
                    switch health.status {
                    case .unavailable: Text("Health isn’t available on this device.").transition(Theme.unfold)
                    case .denied: Text("Health access is off. Turn it on in the Health app: Profile, Apps, Dossier.").transition(Theme.unfold)
                    case .on, .off:
                        if let error = health.lastError {
                            Text(error).rolls(error).transition(Theme.unfold)
                        } else if healthOn, let saved = health.lastSaved {
                            Text("Last saved \(saved.formatted(date: .omitted, time: .shortened)).").transition(Theme.unfold)
                        }
                    }
                }
                .font(.subheadline)
                .padding(.horizontal, Theme.inset)
            }
            VStack(alignment: .leading, spacing: 8) {
                SettingToggle("Cardio from Apple Watch", "Walks, runs and other cardio your Watch recorded in the last week are offered on the Cardio card: the kind, the time and the distance, nothing else. Nothing is logged until you tap Add.", isOn: Binding(
                    get: { healthReads && health.status != .unavailable },
                    set: { on in Task { await health.setReads(on) } }
                ))
                .disabled(health.status == .unavailable)
                if healthReads {
                    Text("If none show up, allow Workouts in the Health app: Profile, Apps, Dossier.").font(.subheadline)
                        .padding(.horizontal, Theme.inset)
                        .transition(Theme.unfold)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                SettingToggle("Heart rate in classes", "Shows your average and highest heart rate and your time in each zone after a class. Start a workout on your Watch before class, or there is too little to read. It is saved with the class. The zones are the ones your Watch uses. They need iOS 27 and your date of birth in the Health app.", isOn: Binding(
                    get: { healthClasses && health.status != .unavailable },
                    set: { on in Task { await health.setReadsClasses(on) } }
                ))
                .disabled(health.status == .unavailable)
                if healthClasses {
                    Text("If nothing shows up, allow Workouts and Heart Rate in the Health app: Profile, Apps, Dossier.").font(.subheadline)
                        .padding(.horizontal, Theme.inset)
                        .transition(Theme.unfold)
                }
            }
            // True as written: `HealthSync`, and `logForICloud` for the backup. Change it with what is done there.
            PrivacyNote("Dossier has no servers and no accounts, so nothing here is sent to us or anyone else unless you email a problem report yourself, and you see all of it first. Walks, runs and rides from your Watch are only offered to you, and saved in your log if you tap Add. Your heart rate is saved with the class it was read for. Both are kept on this \(Device.name), and Dossier\u{2019}s iCloud backup leaves them out. The rest of your log is backed up to your own iCloud when iCloud Drive is on, and you can restore it any time in Settings, under Backups.")
                .padding(.horizontal, Theme.inset)
        }
        .animation(Theme.snappy, value: health.status)
        .animation(Theme.snappy, value: healthOn)
        .animation(Theme.snappy, value: healthReads)
        .animation(Theme.snappy, value: healthClasses)
        .animation(Theme.snappy, value: health.lastError)
        .onAppear { health.refreshStatus() }
    }
}

/// A file made of the whole log, to share. It is made as the page opens and again when the log has changed, only while Settings
/// is on screen: not for every set logged on another tab. Until it is there the row can't open, and says so.
private struct ExportRow: View {
    enum Kind { case sheet, forAI }

    let kind: Kind
    @PageModel private var model: AppModel
    @State private var url: URL?
    @State private var made: Source?
    @State private var failed = false
    /// Taps on a row whose file could not be written.
    @State private var tries = 0

    private struct Source: Equatable {
        let log: String
        let unit: String
        let stored: String
    }

    private struct Job: Equatable {
        let source: Source
        let onScreen: Bool
        let tries: Int
    }

    private var source: Source { Source(log: model.text, unit: model.prefs.units, stored: model.prefs.logUnit) }

    var body: some View {
        // Never the file of a log that has changed since.
        let ready = made == source ? url : nil
        let onScreen = model.route.tab == .settings
        ZStack {
            if let ready {
                ShareLink(item: ready) { label }.buttonStyle(.row)
            } else if failed {
                Button { tries += 1 } label: { label }.buttonStyle(.row)
            } else if onScreen {
                HStack(spacing: 8) { label; Waiting() }
            } else {
                label
            }
        }
        .overlayPreferenceValue(WaitVisible.self) { waiting in
            if waiting {
                // Reach the edge of this SettingsCard, leaving its explanation below untouched.
                FileEdgeGlow(compact: true)
                    .padding(.horizontal, -Theme.inset)
                    .padding(.vertical, -4)
            }
        }
        .task(id: Job(source: source, onScreen: onScreen, tries: tries)) { await make() }
    }

    private var label: some View {
        kind == .sheet ? SettingsRowLabel(title: "Export as spreadsheet", systemImage: "tablecells")
            : SettingsRowLabel(title: "Export for AI", systemImage: "sparkles")
    }

    private func make() async {
        let source = source
        guard model.route.tab == .settings, made != source else { return }
        failed = false
        let kind = kind, settings = model.settings, now = model.now
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(kind == .sheet ? "Dossier log.xlsx" : "Dossier log.md")
        let result = await Task.detached(priority: .userInitiated) { () -> Result<Void, any Error> in
            let doc = parseDoc(source.log)
            let data = kind == .sheet ? spreadsheetExport(doc, settings, now, units: source.unit, from: source.stored)
                : Data(readableExport(doc, settings, now, units: source.unit, from: source.stored).utf8)
            return Result { try data.write(to: file, options: .atomic) }
        }.value
        guard !Task.isCancelled else { return }
        switch result {
        case .success:
            (url, made) = (file, source)
        case let .failure(error):
            failed = true
            // Only once it was asked for.
            guard tries > 0 else { return }
            StorageProblem.report(kind == .sheet ? "The spreadsheet couldn\u{2019}t be made" : "The file for AI couldn\u{2019}t be made",
                                  StorageProblem.isFull(error) ? "\(Device.name) storage is full. Delete something large, like a video, then try again."
                                      : "Try again. If this keeps coming up, restart your \(Device.name).")
        }
    }
}

/// What putting a copy back changes, for the card that asks. Copies from before plans, goals and settings were in them
/// hold the log alone.
private func restoreMessage(withSetup: Bool) -> String {
    (withSetup ? "Your workouts, plans, goals and settings go back to how they were then."
               : "This copy has only your workouts. Your plans, goals and settings stay as they are.")
        + " What you have now is saved in Earlier versions first, so you can undo this."
}

/// What a saved copy holds, once it has been read.
private enum CopyFacts: Equatable {
    case read(CopySummary)
    /// Only in iCloud: reading it would download it, so it is downloaded when it is picked.
    case away
    case unreadable
}

/// What the copies looked at so far hold, so a list opens with its lines in place. A copy that has been written again
/// since then (today's in iCloud) is read again.
@MainActor
private enum CopyShelf {
    static var facts: [URL: CopyFacts] = [:]
    static var written: [URL: Date] = [:]
}

private func writtenAt(_ url: URL) -> Date? {
    (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
}

/// Reads the copies of a list a few at a time, off the main thread, the newest first: each is a whole log.
@MainActor
private func readCopies(_ copies: [(url: URL, date: Date)], into facts: Binding<[URL: CopyFacts]>? = nil) async {
    var left = copies.filter { copy in
        guard case .read? = CopyShelf.facts[copy.url] else { return true }
        return CopyShelf.written[copy.url] != writtenAt(copy.url)
    }
    // Read by the page before this one after the list was made.
    if let facts, facts.wrappedValue != CopyShelf.facts {
        withAnimation(Theme.reduceMotion ? nil : Theme.snappy) { facts.wrappedValue = CopyShelf.facts }
    }
    while !left.isEmpty, !Task.isCancelled {
        let some = Array(left.prefix(12))
        left.removeFirst(some.count)
        let found = await Task.detached(priority: .userInitiated) {
            some.map { copy -> (URL, Date?, CopyFacts) in
                let written = writtenAt(copy.url)
                guard CloudSync.isOnThisPhone(copy.url) else { return (copy.url, written, .away) }
                guard let data = try? Data(contentsOf: copy.url) else { return (copy.url, written, .unreadable) }
                // Saved some time that day: the day's own workout counts as past.
                let made = Calendar.log.startOfDay(for: copy.date).addingTimeInterval(24 * 3600 - 1)
                return (copy.url, written, .read(summarizeCopy(String(decoding: data, as: UTF8.self), made: made)))
            }
        }.value
        for (url, written, fact) in found {
            CopyShelf.facts[url] = fact
            CopyShelf.written[url] = written
        }
        guard !Task.isCancelled else { return }
        if let facts { withAnimation(Theme.reduceMotion ? nil : Theme.snappy) { facts.wrappedValue = CopyShelf.facts } }
    }
}

/// A copy in a list: its day, what it was made for when that is special, how many workouts it holds and the last one.
private struct CopyRow: View {
    let date: Date
    var reason: String?
    let facts: CopyFacts?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
        layout {
            VStack(alignment: .leading, spacing: 2) {
                // On the smallest iPhone the date and a long reason don't fit beside each other.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) { dateText.fixedSize(); why?.fixedSize() }
                    VStack(alignment: .leading, spacing: 2) { dateText; why }
                }
                // Holds its line until the copy has been read, so no row moves then.
                Text(last)
                    .font(.subheadline)
                    .foregroundStyle(Theme.mid)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .rolls(last)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: 0) {
                Text(verbatim: count.map { $0.formatted() } ?? " ")
                    .font(.body.weight(.semibold).monospacedDigit())
                    .rolls(count, alignment: .trailing)
                Text(count == nil ? " " : count == 1 ? "workout" : "workouts")
                    .font(.footnote)
                    .foregroundStyle(Theme.mid)
                    .rolls(count == nil, alignment: .trailing)
            }
            .fixedSize()
        }
        .foregroundStyle(Theme.text)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(.isButton)
    }

    private var spoken: String {
        var parts = [day(date, year: true)]
        if let reason { parts.append(reason) }
        if let count { parts.append(count == 1 ? "1 workout" : "\(count) workouts") }
        if facts != nil { parts.append(last) }
        return parts.joined(separator: ", ")
    }

    private var dateText: Text { Text(day(date, year: false)).font(.body.weight(.semibold)) }
    private var why: Text? { reason.map { Text($0).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.finished) } }

    private var count: Int? {
        guard case let .read(copy)? = facts else { return nil }
        return copy.workouts
    }

    private var last: String {
        switch facts {
        case nil: return " "
        case .away: return "In iCloud. Downloads when you restore it."
        case .unreadable: return "This copy can’t be read."
        case .read(let copy):
            guard let date = copy.lastDate else { return "No workouts" }
            let format = Date.FormatStyle.dateTime.month(.abbreviated).day()
            let when = date.formatted(sameYear(date) ? format : format.year())
            return "Last workout: " + (copy.lastName.map { "\($0), " } ?? "") + when
        }
    }

    private func sameYear(_ date: Date) -> Bool { Calendar.log.isDate(date, equalTo: .now, toGranularity: .year) }

    /// "Thu, Dec 24", with the year when it is another one.
    private func day(_ date: Date, year: Bool) -> String {
        let format = Date.FormatStyle.dateTime.weekday(.abbreviated).month(.abbreviated).day()
        return date.formatted(year || !sameYear(date) ? format.year() : format)
    }
}

/// The daily iCloud copies, newest first; tapping one offers to put it back.
private struct CloudCopyList: View {
    @PageModel private var model: AppModel
    @State private var copies: [CloudSync.DailyCopy]?
    @State private var facts: [URL: CopyFacts] = CopyShelf.facts
    @State private var picked: CloudSync.DailyCopy?
    /// Set as the card opens, so its words don't change while it closes.
    @State private var pickedSetup = false
    @State private var restored = false
    @State private var restoreFailed = false
    @State private var restoring: Task<Void, Never>?
    /// The copy is only in iCloud, and on its way.
    @State private var downloading = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let copies {
                    if copies.isEmpty {
                        NothingHere(symbol: "icloud", title: "No copies yet", words: "The first one is saved the next time your log changes.")
                    }
                    ForEach(Array(copies.enumerated()), id: \.element.id) { i, copy in
                        if i > 0 { Divider() }
                        Button {
                            pickedSetup = copy.setup != nil
                            picked = copy
                        } label: {
                            CopyRow(date: copy.date, facts: facts[copy.id])
                        }
                        .buttonStyle(.row)
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: Theme.tap)
                }
            }
            .padding(.horizontal, Theme.inset).padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .lightsRows(in: Theme.squircle)
            .background(Theme.tile, in: Theme.squircle)
            .padding(Theme.margin)
        }
        .background(Theme.background)
        .navigationTitle("iCloud copies")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            let found = await CloudSync.shared.dailyCopies()
            withAnimation(Theme.quick) { copies = found }
            await readCopies(found.map { ($0.url, $0.date) }, into: $facts)
        }
        .cardCover(isPresented: Binding(get: { picked != nil }, set: { if !$0 { picked = nil } })) {
            ConfirmCard(title: restoreFailed ? "Restore paused" : "Restore this copy?",
                        message: restoreFailed
                            ? "Couldn’t download, back up or save the copy. Nothing was changed."
                            : restoreMessage(withSetup: pickedSetup),
                        confirmTitle: restoreFailed ? "Try again" : "Restore",
                        waiting: downloading ? "Downloading" : nil, confirm: {
                guard let picked, restoring == nil else { return }
                downloading = !CloudSync.isOnThisPhone(picked.url)
                restoring = Task {
                    let copy = await CloudSync.shared.read(picked)
                    // The card was closed meanwhile: nothing is put back.
                    guard !Task.isCancelled else { return }
                    restoring = nil
                    guard let copy, !copy.log.isEmpty else {
                        withAnimation(Theme.quick) { (restoreFailed, downloading) = (true, false) }
                        return
                    }
                    do {
                        try model.restoreCloudCopy(copy.log, setup: copy.setup)
                        self.picked = nil
                        restored.toggle()
                    } catch {
                        withAnimation(Theme.quick) { (restoreFailed, downloading) = (true, false) }
                    }
                }
            }, cancel: { picked = nil })
        }
        // On opening: set back as the card closed, its title changed while it slid away.
        .onChange(of: picked) { _, now in
            if now != nil { return (restoreFailed, downloading) = (false, false) }
            restoring?.cancel()
            restoring = nil
        }
        .sensoryFeedback(.success, trigger: restored)
    }
}

/// A round weekday toggle: plain glass when off, tinted solid in the text colour with a black letter when on.
private struct DayToggleStyle: ButtonStyle {
    let selected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.bold())
            .fontDesign(.rounded)
            // 44 pt tall to tap; as wide as seven fit across the row (up to 44), the glass a circle inside.
            .frame(minWidth: 32, maxWidth: Theme.tap, minHeight: Theme.tap)
            .contentShape(Rectangle())
            .picked(selected, in: Circle())
            .modifier(GlassPress(isPressed: configuration.isPressed))
            .sensoryFeedback(.selection, trigger: selected)
    }
}

/// Every snapshot of the log, newest first; tapping one offers to put it back.
private struct SnapshotList: View {
    @PageModel private var model: AppModel
    @State private var picked: Snapshot?
    /// Set as the card opens, so its words don't change while it closes.
    @State private var pickedSetup = false
    @State private var restored = false
    @State private var restoreFailed = false
    @State private var facts: [URL: CopyFacts] = CopyShelf.facts

    var body: some View {
        let snapshots = model.snapshots
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if snapshots.isEmpty {
                    NothingHere(symbol: "clock.arrow.circlepath", title: "No earlier versions yet",
                                words: "The first one is saved when your log changes on a new day.")
                }
                ForEach(Array(snapshots.enumerated()), id: \.element.url) { i, snapshot in
                    if i > 0 { Divider() }
                    Button {
                        pickedSetup = snapshot.setup != nil
                        picked = snapshot
                    } label: {
                        CopyRow(date: snapshot.date, reason: reason(snapshot), facts: facts[snapshot.url])
                    }
                    .buttonStyle(.row)
                }
            }
            .padding(.horizontal, Theme.inset).padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .lightsRows(in: Theme.squircle)
            .background(Theme.tile, in: Theme.squircle)
            .padding(Theme.margin)
        }
        .background(Theme.background)
        .pageTitle("Earlier versions")
        .task(id: snapshots.map(\.url)) {
            await readCopies(snapshots.map { ($0.url, $0.date) }, into: $facts)
        }
        .cardCover(isPresented: Binding(get: { picked != nil }, set: { if !$0 { picked = nil } })) {
            ConfirmCard(title: restoreFailed ? "Restore paused" : "Restore this version?",
                        message: restoreFailed
                            ? "Couldn’t read, back up or save this version. Nothing was changed."
                            : restoreMessage(withSetup: pickedSetup),
                        confirmTitle: restoreFailed ? "Try again" : "Restore", confirm: {
                guard let picked else { return }
                do {
                    try model.restore(picked)
                    self.picked = nil
                    restored.toggle()
                } catch {
                    withAnimation(Theme.quick) { restoreFailed = true }
                }
            }, cancel: { picked = nil })
        }
        // On opening: set back as the card closed, its title changed while it slid away.
        .onChange(of: picked) { _, now in if now != nil { restoreFailed = false } }
        .sensoryFeedback(.success, trigger: restored)
    }

    /// What a copy was made for. Nil for the usual one, of how each day started.
    private func reason(_ s: Snapshot) -> String? {
        switch s.kind {
        case .daily: return nil
        case .before:
            switch s.reason {
            case "import": return "Before import"
            case "import original": return "Imported file as written"
            case "restore": return "Before restore"
            case "icloud": return "Before iCloud copy"
            case "icloud conflict": return "iCloud conflict"
            case "icloud other phone": return "From another device"
            case "files": return "Changed in the Files app"
            default: return "Before change"
            }
        }
    }
}

struct WarmupDuration: View {
    @Binding var seconds: Int
    var invalid: Binding<Bool> = .constant(false)
    @State private var editing: String?
    @State private var selection: TextSelection?
    /// The rest the field was opened with: deleting everything goes back to it, not to the last digit left.
    @State private var opened: Int?
    @FocusState private var focused: Bool

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                label.fixedSize()
                Spacer()
                controls
            }
            VStack(alignment: .leading) { label; controls }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var label: some View {
        Label("Warm-up rest", systemImage: "timer").font(.body.weight(.semibold))
    }

    private func shown(_ seconds: Int) -> String { seconds == 0 ? "Off" : RestFormat.clock(seconds) }

    private var controls: some View {
        HStack(spacing: 0) {
            step(-15)
            TextField("Warm-up rest", text: Binding(get: {
                editing ?? shown(seconds)
            }, set: {
                editing = $0
                invalid.wrappedValue = WarmupRest.parse($0) == nil
                // Emptied, or not a time yet ("1:"): the rest it was opened with.
                if let value = WarmupRest.parse($0) ?? opened { seconds = value }
            }), selection: $selection, prompt: Text(verbatim: " "))
            // Not the number pad: "1:15" needs the colon. No suggestions: their bar covered the buttons beside the field.
            .keyboardType(.numbersAndPunctuation)
            .submitLabel(.done)
            .autocorrectionDisabled()
            .multilineTextAlignment(.center)
            .font(.headline.monospacedDigit()).fontDesign(.rounded)
            .modifier(RollingDigits(text: editing ?? shown(seconds), font: .headline.monospacedDigit(), alignment: .center,
                                    placeholder: shown(seconds)))
            .fontDesign(.rounded)
            .frame(width: 66, height: 44)
            .focused($focused)
            .onSubmit { focused = false }
            .onChange(of: focused) { _, active in
                if active {
                    opened = seconds
                    let text = editing ?? shown(seconds)
                    selection = TextSelection(range: text.startIndex..<text.endIndex)
                } else if !invalid.wrappedValue {
                    editing = nil
                }
            }
            .accessibilityLabel("Warm-up rest, enter seconds or minutes and seconds")
            step(15)
        }
        .background(Color.warmWell, in: Capsule())
    }

    private func change(by amount: Int) {
        editing = nil
        invalid.wrappedValue = false
        focused = false
        seconds = min(5999, max(0, seconds + amount))
    }

    private func step(_ amount: Int) -> some View {
        Button { change(by: amount) } label: {
            Image(systemName: amount < 0 ? "minus" : "plus")
        }
        // Bordered and easy to hit, like every other − / + in the app.
        .buttonStyle(GlassSquircleStyle(height: Theme.tap, radius: Theme.tap / 2)).felt()
        .frame(width: 52)
        .holdToRepeat { change(by: amount) }
        .accessibilityLabel(amount < 0 ? "Decrease rest by 15 seconds" : "Increase rest by 15 seconds")
    }
}

struct PowerlifterOption: View {
    @PageModel private var model: AppModel
    var body: some View {
        SettingToggle("Powerlifter?", "Compound barbell lifts default to kg. Other exercises use your general unit unless you choose one for that exercise.",
                      isOn: Binding(get: { model.prefs.powerlifter }, set: model.setPowerlifter))
    }
}

/// The pages App Store Connect also lists (AppStore.md, URLs). The files are in `site/`, uploaded by hand (site/README.md).
enum AppLinks {
    static let privacy = URL(string: "https://dossiergymlog.tcjrj6jkj2.workers.dev/privacy")!
    static let support = URL(string: "https://dossiergymlog.tcjrj6jkj2.workers.dev/support")!
}
