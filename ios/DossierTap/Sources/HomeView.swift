import DossierCore
import SwiftUI

/// Before a workout: what the app expects today to be (day, plan, options) and one dominant Start button.
/// After Finish: today's summary and a way back in.
struct HomeView: View {
    @EnvironmentObject private var model: AppModel
    @State private var naming = false
    @State private var newDay = ""
    @State private var namingSession = false
    @State private var sessionName = ""
    @State private var showSettings = false
    /// The day picked in the week strip, shown in the day block; nil is today.
    @State private var pickedDate: DayDate?
    /// The last page of today's pager (naming a new day) is showing.
    @State private var onNewPage = false
    /// The day whose plan card is open, from the day block's Edit or Plan this day.
    @State private var planTarget: PlanTarget?
    /// The exercise list under the day name is open.
    @State private var expanded = false
    /// The page the pager is showing (follows the swipe before it is committed).
    @State private var shownKey: String?
    /// Train anyway was tapped on a rest day.
    @State private var trainAnyway = false
    @State private var showCardio = false
    @EnvironmentObject private var route: AppRoute
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.verticalSizeClass) private var vSize

    private var screen: ScreenSize { ScreenSize(horizontal: hSize, vertical: vSize) }

    var body: some View {
        content
            // Start the iCloud Drive mirror (once; it does nothing without the iCloud capability).
            .task { await CloudSync.shared.attach(model) }
    }

    /// One screen, no scrolling. Top to bottom: Today, then the day and its Start button (the point of the screen),
    /// the other days, and low down the small things: Recent, Effort and Settings. On a small phone everything
    /// tightens a little; a landscape phone has no room and scrolls.
    @ViewBuilder
    private var content: some View {
        GeometryReader { geo in
            let height = geo.size.height
            let tight = height < 640
            if height < 440 {
                ScrollView { stack(tight: true, minHeight: 0) }
            } else {
                stack(tight: tight, minHeight: height)
            }
        }
        .background(Theme.background)
        // No navigation title: the large "Today" in the content is the only one.
        .toolbar(.hidden, for: .navigationBar)
        .cardCover(isPresented: $showSettings, tall: true) {
            SettingsScreen()
                .environmentObject(model)
        }
        .cardCover(isPresented: $showCardio, tall: true) {
            CardioForm(name: cardioCatalogue[0], units: model.prefs.units, picksType: true) {
                model.logCardio($0)
                showCardio = false
            }
            .environmentObject(model)
        }
        .planCard($planTarget)
        .toolbar(planTarget == nil && !model.inWorkout ? .visible : .hidden, for: .tabBar)
        .onChange(of: model.today.started) { _, _ in pickedDate = nil }
        .sensoryFeedback(.selection, trigger: pickedDate)
        .animation(Theme.spring, value: model.apartment)
        .cardCover(isPresented: $naming) {
            PromptCard(title: "New day", message: "Upper, Arms, Full body\u{2026}", placeholder: "Name",
                       text: $newDay, actionTitle: "Start", action: {
                let day = newDay.trimmingCharacters(in: .whitespaces)
                if !day.isEmpty { withAnimation(Theme.spring) { model.start(day) } }
                newDay = ""
                naming = false
            }, cancel: { newDay = ""; naming = false })
        }
        .cardCover(isPresented: $namingSession) {
            PromptCard(title: "Add another workout today", message: "A separate workout, same day.",
                       placeholder: "Abs, Arms, Cardio\u{2026}", text: $sessionName, actionTitle: "Start", action: {
                let day = sessionName.trimmingCharacters(in: .whitespaces)
                if !day.isEmpty { withAnimation(Theme.spring) { model.startSession(day) } }
                sessionName = ""
                namingSession = false
            }, cancel: { sessionName = ""; namingSession = false })
        }
    }

    // MARK: Homepage

    private var homeHeader: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Today")
                .font(.system(size: todaySize, weight: .bold, design: .rounded))
            Text(model.now.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                .font(.system(size: dateSize, weight: .semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @State private var effortOpen = false
    @ScaledMetric(relativeTo: .largeTitle) private var todaySize: CGFloat = 40
    @ScaledMetric(relativeTo: .body) private var dateSize: CGFloat = 17

    private var effortMenu: some View {
        Button { effortOpen = true } label: {
            Text(model.effort.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.mid)
                .padding(.horizontal, 4)
                .frame(minHeight: Theme.tap)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Effort, \(model.effort.title)")
        .cardCover(isPresented: $effortOpen) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Effort")
                    .font(.title2.bold())
                    .fontDesign(.rounded)
                ForEach(Effort.allCases, id: \.self) { effort in
                    Button {
                        withAnimation(Theme.spring) { model.chooseEffort(effort) }
                        effortOpen = false
                    } label: {
                        HStack {
                            Text(effort.title).font(.body.weight(.semibold))
                            Spacer()
                            if model.effort == effort {
                                Image(systemName: "checkmark").font(.body.weight(.bold))
                            }
                        }
                        .foregroundStyle(Theme.text)
                        .frame(maxWidth: .infinity, minHeight: Theme.tap, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Button("Close") { effortOpen = false }
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: Theme.tap)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.background, in: RoundedRectangle(cornerRadius: 36, style: .continuous))
            .padding(.horizontal, 8)
            .padding(.bottom, 8)
        }
    }

    /// Recent: the label and the last three workouts on one line, each a tap to its page in History.
    private func recentLine() -> some View {
        let days = Array(workoutDays(model.doc, model.settings, model.now).suffix(3).reversed())
        return HStack(spacing: 0) {
            Text("Recent")
                .font(.system(size: 15))
                .foregroundStyle(.secondary)
                .padding(.trailing, 16)
            ForEach(days, id: \.entry) { day in
                Button {
                    route.historyDay = day.date
                    route.tab = .history
                } label: {
                    Text("\(day.dayName ?? "Workout") \(monthDay(day))")
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.trailing, 16)
                        .frame(minHeight: Theme.tap)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.fluid)
                .accessibilityHint("Opens this workout in History")
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: Day block

    /// One page of the day block's pager: a day type (or Rest), one line about it, and its exercises for the expanded list.
    fileprivate struct DayPage {
        let key: String
        let name: String
        let line: String
        var rows: [DayRow] = []
    }

    fileprivate struct DayRow: Equatable {
        let name: String
        let detail: String
    }

    private struct DayBlock {
        let label: String
        let pages: [DayPage]
        let selected: String
        /// False for a past day: it is shown, not changed.
        let swipe: Bool
    }

    private func countText(_ n: Int) -> String { n == 1 ? "1 exercise" : "\(n) exercises" }

    /// "4 exercises \u{00B7} RDLs, Leg Curls +2".
    private func summary(_ names: [String]) -> String {
        names.isEmpty ? countText(0) : "\(countText(names.count)) \u{00B7} \(exerciseSummaryLine(names, maxChars: 28))"
    }

    /// "135 lb \u{00D7} 8 \u{00B7} 3 sets": the first set's weight and reps, and how many sets.
    /// "185-210 lb . 3 sets", or "210 lb x 2 . 2 sets" when every set matches: the per-set plan.
    private func targetText(_ sets: [SetInput]) -> String {
        plannedSetsSummary(sets, units: model.prefs.units)
    }

    /// What the day block shows. Worked out again only when the log, the plans or the picked day change, not on
    /// every swipe: the pager keeps its own selection while a swipe is under way.
    private func dayBlock() -> DayBlock {
        guard let date = pickedDate else {
            var pages = model.choices.map { c -> DayPage in
                let plan = model.plan(for: c)
                let rows = plan.map { DayRow(name: $0.name, detail: targetText($0.sets)) }
                return DayPage(key: c.key, name: c.name, line: summary(plan.map(\.name)), rows: rows)
            }
            pages.append(DayPage(key: "new", name: "New day", line: "Name a new kind of day"))
            return DayBlock(label: "Up next", pages: pages, selected: onNewPage ? "new" : (model.selectedChoice?.key ?? ""), swipe: true)
        }
        let label = date.date().formatted(.dateTime.weekday(.wide).month(.wide).day())
        func page(_ name: String, _ plan: PlannedWorkout) -> DayPage {
            DayPage(key: normalizeDay(name).key ?? name.lowercased(), name: name, line: summary(plan.exercises.map(\.name)),
                    rows: plan.exercises.map { DayRow(name: $0.name, detail: targetText($0.sets)) })
        }
        var pages = model.choices.map { page($0.name, model.suggestedPlan($0.name, on: date)) }
        pages.append(DayPage(key: "rest", name: "Rest", line: "Rest day"))
        switch model.dayContents(date) {
        case let .logged(days):
            let exercises = days.flatMap(\.exercises)
            let only = DayPage(key: "logged", name: days.last?.dayName ?? "Workout", line: summary(exercises.map(\.name)),
                               rows: exercises.map { DayRow(name: $0.name, detail: targetText($0.sets)) })
            return DayBlock(label: label, pages: [only], selected: "logged", swipe: false)
        case .missed:
            return DayBlock(label: label, pages: [DayPage(key: "missed", name: "Nothing", line: "Nothing logged")],
                            selected: "missed", swipe: false)
        case .rest:
            return DayBlock(label: label, pages: pages, selected: "rest", swipe: true)
        case let .workout(plan, _):
            let current = page(plan.dayName, plan)
            if let i = pages.firstIndex(where: { $0.key == current.key }) {
                pages[i] = current
            } else {
                pages.insert(current, at: 0)
            }
            return DayBlock(label: label, pages: pages, selected: current.key, swipe: true)
        case .nothing:
            let none = DayPage(key: "", name: "Nothing", line: "Nothing planned \u{00B7} swipe to pick a day type")
            return DayBlock(label: label, pages: [none] + pages, selected: "", swipe: true)
        }
    }

    /// The swipe settled on a page. It only changes what is on screen. A plan is saved from the plan card.
    private func commitSwipe(_ key: String) {
        model.markDayHintSeen()
        if pickedDate != nil {
            guard !key.isEmpty else { return }
            shownKey = key
        } else if key == "new" {
            onNewPage = true
        } else {
            onNewPage = false
            model.selectDay(key)
        }
    }

    /// The day on show: a label row (with Edit on a coming day), then the day type and one line about it, and the
    /// full list when it is expanded. Today's day types, or the day picked in the week strip.
    private func dayBlockView(tight: Bool) -> some View {
        let block = dayBlock()
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 0) {
                Text(block.label)
                    .font(.system(size: 15))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                if let date = pickedDate, block.swipe {
                    Button("Edit") {
                        let name = shownPage(block)?.name
                        planTarget = PlanTarget(date: date, dayName: name == "Rest" ? restDayName : name)
                    }
                        .font(.system(size: 15, weight: .semibold))
                        .buttonStyle(.plain)
                        .frame(minWidth: Theme.tap, minHeight: Theme.tap, alignment: .trailing)
                        .padding(.vertical, -12)
                        .accessibilityHint("Opens the plan card for this day")
                }
            }
            .frame(height: 20)
            if block.swipe {
                DayPager(pages: block.pages, selected: block.selected, size: tight ? 40 : 48, label: block.label,
                         expanded: $expanded, shown: $shownKey, onCommit: commitSwipe)
                    .id(pickedDate?.logText ?? "today")
            } else if let only = block.pages.first {
                DayPageText(page: only, size: tight ? 40 : 48)
                    .frame(height: tight ? 68 : 76)
                    .contentShape(Rectangle())
                    .onTapGesture { toggleExpanded(only) }
                    .onAppear { shownKey = only.key }
            }
            if !model.prefs.seenDayHint, pickedDate == nil {
                Text("Swipe the name for another day, or tap it to see the exercises.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.mid)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if expanded, let page = shownPage(block), !page.rows.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(page.rows.enumerated()), id: \.offset) { _, row in
                            HStack(alignment: .firstTextBaseline) {
                                Text(row.name)
                                    .font(.system(size: 17, weight: .semibold))
                                    .lineLimit(1)
                                Spacer(minLength: 8)
                                Text(row.detail)
                                    .font(.system(size: 15))
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.7)
                            }
                            .frame(minHeight: 36)
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .frame(height: min(CGFloat(page.rows.count) * 36, tight ? 120 : 240))
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private func shownPage(_ block: DayBlock) -> DayPage? {
        block.pages.first { $0.key == (shownKey ?? block.selected) } ?? block.pages.first { $0.key == block.selected }
    }

    private func toggleExpanded(_ page: DayPage) {
        guard !page.rows.isEmpty else { return }
        model.markDayHintSeen()
        withAnimation(Theme.spring) { expanded.toggle() }
    }

    private func pick(_ date: DayDate) {
        withAnimation(Theme.spring) {
            pickedDate = date == model.todayDate ? nil : date
            expanded = false
            shownKey = nil
        }
    }

    /// The week on one row: tap a day to see it in the block above. A check marks a done day, an outline a planned
    /// one; today has a ring and the day on show is solid blue.
    private func weekStrip() -> some View {
        HStack(spacing: 8) {
            ForEach(model.weekStrip(), id: \.date) { day in
                Button { pick(day.date) } label: { WeekCell(day: day, selected: pickedDate == day.date || (pickedDate == nil && day.isToday)) }
                    .buttonStyle(.fluid)
            }
        }
    }

    /// Under the strip: Start for today; for a picked day what that day offers.
    @ViewBuilder
    private func pickedAction(_ date: DayDate) -> some View {
        switch model.dayContents(date) {
        case .nothing:
            Button { planTarget = PlanTarget(date: date) } label: { Text("Plan this day") }
                .buttonStyle(PrimaryButtonStyle(height: 56))
        case .logged, .missed:
            Button {
                route.historyDay = date
                route.tab = .history
            } label: { Text("View in History") }
                .buttonStyle(GlassSquircleStyle(height: 56))
        case let .workout(_, planned):
            if planned {
                Button {
                    let name = dayBlock().pages.first { $0.key == shownKey }?.name
                    planTarget = PlanTarget(date: date, dayName: name)
                } label: { Text("Change plan") }
                    .buttonStyle(PrimaryButtonStyle(height: 56))
            } else {
                Button { withAnimation(Theme.spring) { pickedDate = nil } } label: { Text("Back to today") }
                    .buttonStyle(GlassSquircleStyle(height: 56))
            }
        case .rest:
            Button { planTarget = PlanTarget(date: date, dayName: restDayName) } label: { Text("Add exercise") }
                .buttonStyle(GlassSquircleStyle(height: 56))
        }
    }

    private func stack(tight: Bool, minHeight: CGFloat) -> some View {
        let resting = model.todayRest && !model.today.started && !trainAnyway
        let idle = !model.today.started && !resting
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                Button { pick(model.todayDate) } label: { homeHeader }
                    .buttonStyle(.plain)
                    .accessibilityHint("Back to today")
                Spacer(minLength: 8)
                if idle {
                    placeSwitch
                    effortMenu
                }
                Button { showSettings = true } label: {
                    Image(systemName: "gearshape").font(.title3).foregroundStyle(.secondary)
                        .frame(width: Theme.tap, height: Theme.tap).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Settings")
            }
            if idle {
                dayBlockView(tight: tight)
                    .padding(.top, 16)
                recentLine()
                    .padding(.top, 4)
                Button("Log cardio") { showCardio = true }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.mid)
                    .frame(minHeight: Theme.tap, alignment: .leading)
                    .buttonStyle(.plain)
                Spacer(minLength: 16)
                weekStrip()
                    .padding(.bottom, 16)
                if let date = pickedDate {
                    pickedAction(date)
                } else if onNewPage {
                    Button { naming = true } label: { Text("Name a new day") }
                        .buttonStyle(PrimaryButtonStyle(height: 56))
                } else {
                    bottomAction
                }
            } else {
                Spacer(minLength: 16)
                recentLine()
                Button("Log cardio") { showCardio = true }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.mid)
                    .frame(minHeight: Theme.tap, alignment: .leading)
                    .buttonStyle(.plain)
                hero(tight: tight, resting: resting)
                    .padding(.top, 8)
            }
        }
        .padding(.horizontal, screen.margin)
        .padding(.top, tight ? 4 : 8)
        .padding(.bottom, 8)
        .frame(maxWidth: screen.columns ? 640 : .infinity, alignment: .leading)
        .frame(maxWidth: .infinity, minHeight: minHeight, maxHeight: minHeight == 0 ? nil : minHeight, alignment: .top)
    }

    /// The day and its Start button: the biggest thing on the screen. A rest day says so, with a quiet way to train
    /// anyway.
    @ViewBuilder
    private func hero(tight: Bool, resting: Bool) -> some View {
        let name = model.today.started ? (model.today.day ?? "Workout") : (model.selectedChoice?.name ?? "Workout")
        let count = model.today.started ? model.today.exercises.count : (model.selectedChoice.map { model.plan(for: $0).count } ?? 0)
        let detail: String = {
            if model.workoutFinished { return "Done \u{00B7} \(count == 1 ? "1 exercise" : "\(count) exercises")" }
            if model.today.started { return count == 1 ? "1 exercise logged" : "\(count) exercises logged" }
            return count == 1 ? "1 exercise" : "\(count) exercises"
        }()
        VStack(alignment: .leading, spacing: tight ? 4 : 8) {
            if resting {
                Text("Rest day")
                    .font(.system(size: tight ? 44 : 56, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text(nextTrainingLine)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                HStack(spacing: 20) {
                    Button("Train anyway") { withAnimation(Theme.spring) { trainAnyway = true } }
                    Button("Add exercise") { planTarget = PlanTarget(date: model.todayDate, dayName: restDayName) }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .buttonStyle(.plain)
                .frame(minHeight: Theme.tap)
                .padding(.top, tight ? 0 : 6)
            } else {
                Text(name)
                    .font(.system(size: tight ? 44 : 60, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text(detail)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.secondary)
                bottomAction
                    .padding(.top, tight ? 6 : 12)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "Back at it tomorrow: Pull": the next day on the schedule that is not a rest day.
    private var nextTrainingLine: String {
        let today = model.todayDate
        let upcoming = model.suggestedDayTypes(through: today.adding(days: 8))
        for offset in 1...8 {
            let day = today.adding(days: offset)
            if let name = upcoming[day], !isRestDay(name) {
                let when = offset == 1 ? "tomorrow" : day.date().formatted(.dateTime.weekday(.wide))
                return "Back at it \(when): \(name)"
            }
        }
        return "Take it easy today"
    }

    /// Gym or Apartment, quiet, only before a workout starts.
    private var placeSwitch: some View {
        Button {
            withAnimation(Theme.spring) { model.setApartment(!model.apartment) }
        } label: {
            Text(model.apartment ? "Apartment" : "Gym")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.mid)
                .frame(minHeight: Theme.tap)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(model.apartment ? "Apartment" : "Gym")
        .accessibilityHint("Switches where you train today")
    }

    private func monthDay(_ day: WorkoutDay) -> String {
        "\(day.month)/\(day.day)"
    }


    /// The one dominant element: Start (or, after Finish, a quiet Keep going). Unpadded; the caller places it.
    @ViewBuilder
    private var bottomAction: some View {
        VStack(spacing: 4) {
            if model.today.started && !model.workoutFinished {
                // Home in the middle of a workout: straight back to it.
                Button {
                    withAnimation(Theme.spring) { model.atHome = false }
                } label: {
                    Text("Back to workout")
                }
                .buttonStyle(PrimaryButtonStyle(height: 56))
            } else if model.today.started {
                Button {
                    withAnimation(Theme.spring) { model.resume() }
                } label: {
                    Label("Keep going", systemImage: "arrow.uturn.backward")
                }
                .buttonStyle(GlassSquircleStyle(height: 56))
            } else if let selected = model.selectedChoice {
                Button {
                    withAnimation(Theme.spring) { model.start(selected.name) }
                } label: {
                    Text("Start \(selected.name)")
                }
                .buttonStyle(PrimaryButtonStyle(height: 56))
            }
            if model.today.started {
                Button("Add another workout today") { namingSession = true }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.mid)
                    .buttonStyle(.plain)
                    .frame(minHeight: Theme.tap)
                    .accessibilityHint("Starts another workout today")
            }
        }
    }
}

extension Effort {
    var title: String {
        switch self {
        case .full: return "Normal"
        case .maintain: return "Steady"
        case .light: return "Light"
        }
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
        let reps = s.reps == 1 ? "1 rep" : "\(s.reps) reps"
        switch s.weight {
        case nil: return reps
        case .max: return "Max for \(reps)"
        case let .number(n): return "\(jsNumber(n)) \(units)\(s.pair ? " each" : "") for \(reps)"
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
}

// MARK: - Week strip

/// One day: weekday letter, date, and what it holds. A done day has a check, a planned one an outline, Rest is dim.
/// Today has a white ring; the day on show above (today, unless another is picked) is solid blue, the one bright
/// fill. The app has no accent colour, so the blue is only for this strip.
private struct WeekCell: View {
    let day: WeekDay
    let selected: Bool

    private var label: String {
        switch day.state {
        case let .done(name), let .planned(name): return name.split(separator: " ").first.map(String.init) ?? name
        case .rest: return "Rest"
        case .none: return " "
        }
    }

    private var spoken: String {
        let date = day.date.date().formatted(.dateTime.weekday(.wide).month(.wide).day())
        switch day.state {
        case let .done(name): return "\(date), \(name), done"
        case let .planned(name): return "\(date), \(name) planned"
        case .rest: return "\(date), rest day"
        case .none: return "\(date), nothing planned"
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        let done: Bool = { if case .done = day.state { return true } else { return false } }()
        let planned: Bool = { if case .planned = day.state { return true } else { return false } }()
        let quiet: Bool = { switch day.state { case .rest, .none: return true; default: return false } }()
        VStack(spacing: 0) {
            Text(day.date.date().formatted(.dateTime.weekday(.narrow)))
                .font(.footnote)
            Text("\(day.date.day)")
                .font(.body.weight(.semibold))
                .fontDesign(.rounded)
            HStack(spacing: 2) {
                if done { Image(systemName: "checkmark").font(.caption2.weight(.bold)) }
                Text(label)
                    .font(.footnote)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
        }
        .foregroundStyle(selected ? Color.white : (quiet ? Color.secondary : Theme.text))
        .frame(maxWidth: .infinity, minHeight: 56)
        .background(selected ? Theme.accent : Color.clear, in: shape)
        .overlay {
            if day.isToday {
                shape.strokeBorder(Theme.text, lineWidth: 1.5)
            } else if planned && !selected {
                shape.strokeBorder(Color.secondary.opacity(0.5), lineWidth: 1)
            }
        }
        .contentShape(shape)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityHint("Shows this day above")
    }
}

// MARK: - Day pager

/// The name and its line, as one page. Text only, so a swipe stays light.
private struct DayPageText: View {
    let page: HomeView.DayPage
    let size: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(page.name)
                .font(.system(size: size, weight: .bold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(page.line)
                .font(.system(size: 15))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// The swipeable day name. It keeps its own selection while a swipe is under way and tells Home only once the
/// swipe has settled, so nothing is saved or recomputed mid-swipe. One prepared haptic per change. A tap on the
/// name expands the list.
private struct DayPager: View {
    let pages: [HomeView.DayPage]
    let selected: String
    let size: CGFloat
    let label: String
    @Binding var expanded: Bool
    @Binding var shown: String?
    let onCommit: (String) -> Void

    @State private var current: String?
    @State private var settle: Task<Void, Never>?

    private var key: String { current ?? selected }

    var body: some View {
        TabView(selection: Binding(get: { key }, set: { current = $0 })) {
            ForEach(pages, id: \.key) { page in
                DayPageText(page: page, size: size)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        guard !page.rows.isEmpty else { return }
                        withAnimation(Theme.spring) { expanded.toggle() }
                    }
                    .tag(page.key)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .frame(height: size > 44 ? 76 : 68)
        .onAppear {
            Haptics.prepare()
            shown = key
        }
        .onChange(of: current) { _, new in
            guard let new else { return }
            shown = new
            Haptics.lightTap()
            settle?.cancel()
            settle = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
                if new != selected { onCommit(new) }
            }
        }
        .onChange(of: selected) { _, new in
            // Changed from outside (a plan saved elsewhere): follow it.
            if settle == nil || settle?.isCancelled == true { current = new }
        }
        .onDisappear { settle?.cancel() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(pages.first { $0.key == key }.map { "\(label), \($0.name), \($0.line)" } ?? label)
        .accessibilityHint("Swipe left or right to change the day")
        .accessibilityAction(named: expanded ? "Hide the exercises" : "Show the exercises") {
            withAnimation(Theme.spring) { expanded.toggle() }
        }
        .accessibilityAdjustableAction { direction in
            let by = direction == .increment ? 1 : -1
            guard let i = pages.firstIndex(where: { $0.key == key }), pages.indices.contains(i + by) else { return }
            current = pages[i + by].key
        }
    }
}
