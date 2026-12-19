import DossierCore
import SwiftUI

/// Before a workout: what the app expects today to be (day, plan, options) and one dominant Start button.
/// After Finish: today's summary and a way back in.
struct HomeView: View {
    let onViewSummary: () -> Void
    @EnvironmentObject private var model: AppModel
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var bounce = RecapBounce()
    @ObservedObject private var plans = PlanStore.shared
    @State private var trainAnyway = false
    @State private var overrideKey: String?
    @State private var naming = false
    @State private var newDay = ""
    @State private var namingSession = false
    @State private var sessionName = ""
    @State private var planTarget: PlanTarget?
    @State private var showCardio = false
    @Environment(AppRoute.self) private var route
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.verticalSizeClass) private var vSize

    private var screen: ScreenSize { ScreenSize(horizontal: hSize, vertical: vSize) }

    var body: some View {
        content.task { await CloudSync.shared.attach(model) }
    }

    /// Keep the summary within thumb reach. Longer recaps and expanded plans scroll above the tabs.
    @ViewBuilder
    private var content: some View {
        GeometryReader { geo in
            let height = geo.size.height
            let tight = height < 640
            if model.workoutFinished {
                VStack(spacing: 0) {
                    GeometryReader { room in
                        ScrollView {
                            completedWorkout(tight: tight)
                                .frame(minHeight: room.size.height, alignment: .top)
                        }
                        // The footer moves on overscroll. Clip at the page edge so rows
                        // can follow it into the space it leaves behind.
                        .scrollClipDisabled()
                        .scrollBounceBehavior(.always)
                        .onScrollGeometryChange(for: CGFloat.self) { metrics in
                            let top = metrics.contentOffset.y + metrics.contentInsets.top
                            let bottom = max(0, metrics.contentSize.height + metrics.contentInsets.top + metrics.contentInsets.bottom - metrics.containerSize.height)
                            return max(0, top - bottom) + min(0, top)
                        } action: { _, distance in bounce.offset = -distance }
                        .returnToTop(on: .today)
                    }
                    Button("View summary", systemImage: "list.clipboard", action: onViewSummary)
                        .buttonStyle(PrimaryButtonStyle(height: 68, radius: 30))
                        .padding(.top, 15)
                        .padding(.bottom, 10)
                        .background(Theme.background)
                        .modifier(RecapOffset(bounce: bounce))
                }
                .clipped()
                .frame(maxWidth: 640)
                .padding(.horizontal, screen.margin)
                .frame(maxWidth: .infinity)
            } else if model.today.started {
                activeWorkout(tight: tight)
            } else {
                preparation(tight: tight)
            }
        }
        .background(Theme.background)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $trainAnyway) {
            trainToday.cardCover(isPresented: $naming) { namePrompt }
        }
        .cardCover(isPresented: $showCardio, tall: true) {
            CardioCard {
                model.logCardio($0)
                showCardio = false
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
        .animation(Theme.spring, value: model.apartment)
        .cardCover(isPresented: Binding(get: { naming && !trainAnyway }, set: { naming = $0 })) { namePrompt }
        .cardCover(isPresented: $namingSession) {
            PromptCard(title: "New workout", message: "This workout will be logged on \(newSessionDate).",
                       placeholder: "Abs, Arms, Cardio\u{2026}", text: $sessionName, actionTitle: "Start", action: {
                let day = sessionName.trimmingCharacters(in: .whitespaces)
                if !day.isEmpty { withAnimation(Theme.spring) { model.startSession(day) } }
                sessionName = ""
                namingSession = false
            }, cancel: { sessionName = ""; namingSession = false })
        }
    }

    private var namePrompt: some View {
            PromptCard(title: "New day", message: "Upper, Arms, Full body\u{2026}", placeholder: "Name",
                       text: $newDay, actionTitle: "Start", action: {
                let day = newDay.trimmingCharacters(in: .whitespaces)
                if !day.isEmpty { trainAnyway = false; withAnimation(Theme.spring) { model.start(day) } }
                newDay = ""
                naming = false
            }, cancel: { newDay = ""; naming = false })
    }

    // MARK: Homepage

    @State private var effortOpen = false

    private var effortMenu: some View {
        Button { effortOpen = true } label: {
            Label(model.effort.title, systemImage: "gauge.with.dots.needle.50percent")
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
        return options
    }

    private var currentChoice: DayChoice? {
        trainingChoices.first { $0.key == model.selectedDayKey } ?? trainingChoices.first
    }

    private func upcomingLabel(_ date: DayDate) -> String {
        date == model.todayDate ? "Today" : date == model.todayDate.adding(days: 1) ? "Tomorrow" : date.date().formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }

    private func preparation(tight: Bool) -> some View {
        let resting = model.restOverride ?? model.todayRest
        let choice = currentChoice
        let plan = resting ? nextPlan(after: model.todayDate) : trainingPlan(choice)
        return GeometryReader { available in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if resting {
                        // Only the title owns the swipe; the space beside it pages between tabs.
                        workoutName("Rest day", tight: tight)
                            .contentShape(Rectangle())
                            .gesture(nameSwipe(nil))
                            .reservesHorizontalDrag()
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        workoutPicker(choice, tight: tight)
                        preferences.padding(.top, tight ? 6 : 14)
                    }
                    trainingNote
                    Spacer(minLength: 16)
                    planCard(plan, upcoming: resting, tight: tight)
                    Spacer(minLength: 16)
                    weekStrip(tight: tight, today: resting ? restDayName : choice?.name)
                    Spacer(minLength: 16)
                    preparationActions(plan, resting: resting)
                }
                .padding(.top, 8)
                .frame(maxWidth: .infinity, minHeight: max(0, available.size.height - 10), alignment: .topLeading)
            }
            .scrollBounceBehavior(.always)
            .returnToTop(on: .today)
            .scrollIndicators(.hidden)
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

    private func workoutPicker(_ choice: DayChoice?, tight: Bool) -> some View {
        Menu {
            ForEach(trainingChoices, id: \.key) { day in
                Button {
                    if trainAnyway { overrideKey = day.key } else { model.selectDay(day.key) }
                } label: {
                    if day.key == choice?.key { Label(day.name, systemImage: "checkmark") }
                    else { Text(day.name) }
                }
            }
            Button("Rest", systemImage: "bed.double") { chooseName(nil) }
            Button("New workout", systemImage: "plus") { naming = true }
        } label: {
            HStack(spacing: 10) {
                workoutName(choice?.name ?? "Workout", tight: tight)
                Image(systemName: "chevron.down").font(.title3.bold()).foregroundStyle(Theme.mid)
            }
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
        .simultaneousGesture(nameSwipe(choice))
        // Reserve the visible name and chevron only, then fill the row: a swipe beside it pages tabs.
        .reservesHorizontalDrag()
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityLabel("Change workout, \(choice?.name ?? "New workout")")
    }

    private func nameSwipe(_ choice: DayChoice?) -> some Gesture {
        DragGesture(minimumDistance: 18).onEnded { value in
            let d = value.translation
            guard !PageGesture.ownsRecentTouch, abs(d.width) > 38, abs(d.width) > 1.4 * abs(d.height) else { return }
            let options: [String?] = trainingChoices.map { $0.key } + [nil]
            let index = options.firstIndex(of: choice?.key) ?? 0
            chooseName(options[(index + (d.width < 0 ? 1 : -1) + options.count) % options.count])
        }
    }

    private func chooseName(_ key: String?) {
        withAnimation(Theme.snappy) {
            if trainAnyway, let key { overrideKey = key; return }
            trainAnyway = false
            model.restOverride = key == nil
            model.selectDay(key)
        }
    }

    private var preferences: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            placeSwitch.padding(.horizontal, 14).background(Theme.tile, in: Capsule())
            effortMenu.padding(.horizontal, 10).background(Theme.tile, in: Capsule())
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
            .buttonStyle(.plain)
            .accessibilityHint(editable ? "Edit plan" : "")
            .padding(.bottom, 12)
            if exercises.isEmpty && !plan.isRest {
                Text(isCardioDay(plan.dayName) ? "Choose the activity and duration when you train." : "Add exercises in Edit plan.")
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

    private func preparationActions(_ plan: PlannedWorkout, resting: Bool) -> some View {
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
                startButton(currentChoice)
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
            guard let choice else { naming = true; return }
            trainAnyway = false
            if isCardioDay(choice.name), model.plan(for: choice).isEmpty {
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
                    workoutPicker(choice, tight: true)
                    preferences
                    planCard(trainingPlan(choice), upcoming: false, tight: true, editable: false)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            startButton(choice)
            Button("Keep rest day") { trainAnyway = false }
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: Theme.tap)
        }
        .padding(screen.margin)
        .frame(maxWidth: 640)
        .presentationDetents([.large])
    }

    private func weekStrip(tight: Bool, today: String?) -> some View {
        HStack(spacing: 4) {
            ForEach(model.weekStrip(), id: \.date) { day in
                Button {
                    route.openDay(day.date)
                } label: {
                    WeekCell(day: day, todayName: today, tight: tight, colored: model.prefs.weekColors)
                }
                .buttonStyle(.fluid)
            }
        }
    }

    private func countText(_ n: Int) -> String { n == 1 ? "1 exercise" : "\(n) exercises" }

    private func activeWorkout(tight: Bool) -> some View {
        VStack(spacing: 12) {
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        VStack(alignment: .leading, spacing: 4) {
                            workoutName(model.today.day ?? "Workout", tight: tight)
                            let bouts = model.todayCardio
                            let counts = [bouts.isEmpty ? nil : "\(jsNumber(bouts.reduce(0) { $0 + $1.minutes })) min cardio"]
                            Text((["In progress"] + counts.compactMap { $0 }).joined(separator: " · "))
                                .font(.subheadline.weight(.medium))
                        }
                        WorkoutList { name in
                            if model.current.map(model.key) != model.key(name) { model.select(name) }
                            model.atHome = false
                        }
                    }
                    .padding(.top, tight ? 4 : 10)
                    .padding(.bottom, 8)
                }
                .scrollBounceBehavior(.always)
                .returnToTop(on: .today)
                .onAppear {
                    if let current = model.current, (model.workoutIndex ?? 0) >= 4 {
                        scroll.scrollTo(model.key(current), anchor: .center)
                    }
                }
            }
            Button {
                model.atHome = false
            } label: {
                Label(previousSessionDate.map { "Back to workout · \($0)" } ?? "Back to workout",
                      systemImage: "play.fill")
            }
            .buttonStyle(PrimaryButtonStyle(height: tight ? 56 : 68, radius: 30))
        }
        .padding(.bottom, 10)
        .frame(maxWidth: 640)
        .padding(.horizontal, screen.margin)
        .frame(maxWidth: .infinity)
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

    private func completedWorkout(tight: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { openCompleted() } label: {
                workoutName(model.today.day ?? "Workout", tight: tight)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Show this workout in History")
            trainingNote
            if let date = previousSessionDate {
                Text("Last night · \(date)").font(.subheadline.weight(.semibold))
            }
            Spacer(minLength: 17)
            finishedCard
            Spacer(minLength: 17)
            weekStrip(tight: tight, today: nil)
            Spacer(minLength: 17)
            completedActions
        }
        .padding(.top, 8)
    }

    private var finishedCard: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
        return VStack(alignment: .leading, spacing: 0) {
            Button { openCompleted() } label: {
                layout {
                    Text("Completed").font(.headline)
                    Spacer(minLength: 4)
                    if !model.today.exercises.isEmpty {
                        Text("\(countText(model.today.exercises.count))")
                            .font(.subheadline.weight(.medium)).foregroundStyle(Theme.mid)
                    }
                    Image(systemName: "chevron.right").font(.subheadline.bold())
                }
                .contentShape(Rectangle())
                .frame(minHeight: Theme.tap)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Show this workout in History")
            ForEach(model.loggedSteps) { step in
                if let exercise = step.lift {
                    Button {
                        openCompleted(exercise.key)
                    } label: {
                        VStack(alignment: .leading, spacing: 0) {
                            recapRow(exercise.name, exercise.sets.isEmpty ? "Warm-up" : Format.setCount(exercise.sets.count))
                            Group {
                                if let entry = model.currentEntry {
                                    WarmupLines(name: exercise.name, sets: model.warmups(entry: entry, exercise.name))
                                }
                                ForEach(Array(exercise.sets.enumerated()), id: \.offset) { index, set in
                                    HStack {
                                        Text("\(index + 1)").font(.caption.bold())
                                            .frame(width: 26, height: 26)
                                            .background(Theme.text.opacity(0.12), in: Circle())
                                        Text(Format.set(model.scale(for: exercise.name).set(set), units: model.unit(exercise.name))).font(.subheadline.monospacedDigit())
                                    }
                                    .padding(.bottom, 8)
                                }
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.fluid)
                    .accessibilityHint("Show sets in History")
                }
                ForEach(Array(step.bouts.enumerated()), id: \.offset) { _, entry in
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
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 18).padding(.top, 6).padding(.bottom, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.tile, in: Theme.squircle)
    }

    private var completedActions: some View {
        VStack(spacing: 10) {
            Button {
                withAnimation(Theme.spring) { model.resume() }
            } label: {
                Label(previousSessionDate.map { "Continue workout · \($0)" } ?? "Continue workout",
                      systemImage: "play.fill")
            }
            .buttonStyle(GlassSquircleStyle(height: 56, radius: 21))
            let layout = typeSize.isAccessibilitySize || previousSessionDate != nil
                ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
            layout {
                Button { namingSession = true } label: {
                    Label(previousSessionDate == nil ? "New workout" : "New workout · \(newSessionDate)",
                          systemImage: "plus")
                }
                Button("Log cardio", systemImage: "waveform.path.ecg") { showCardio = true }
            }
            .buttonStyle(GlassSquircleStyle(height: 55, radius: 21))
            .multilineTextAlignment(.center)
        }
    }

    @ViewBuilder
    private func recapRow(_ name: String, _ value: String) -> some View {
        Divider()
        HStack(alignment: .firstTextBaseline) {
            Text(name).font(.body.weight(.medium))
            Spacer()
            Text(value).foregroundStyle(Theme.mid).multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
        .frame(minHeight: 45)
        .accessibilityElement(children: .combine)
    }

    /// Gym or Apartment, quiet, only before a workout starts.
    private var placeSwitch: some View {
        Button {
            withAnimation(Theme.spring) { model.setApartment(!model.apartment) }
        } label: {
            Label(model.apartment ? "Apartment" : "Gym", systemImage: model.apartment ? "house" : "dumbbell")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.mid)
                .frame(minHeight: Theme.tap)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(model.apartment ? "Apartment" : "Gym")
        .accessibilityHint("Switches where you train today")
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
                    HStack(spacing: 4) {
                        Button {
                            if !consumedPress { choose(step.name) }
                        } label: {
                            row(step.name, selected: selected, logged: logged, planned: planned, cardio: cardio)
                        }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                            .accessibilityAction(named: "Move up") {
                                if let i = keys.firstIndex(of: key), i > 0 { model.moveStep(key, to: i - 1) }
                            }
                            .accessibilityAction(named: "Move down") {
                                if let i = keys.firstIndex(of: key), i + 1 < keys.count { model.moveStep(key, to: i + 1) }
                            }
                        if let onNote, let onDelete, !logged.isEmpty {
                            Menu {
                                Button(lift?.note == nil ? "Add note" : "Edit note", systemImage: "square.and.pencil") {
                                    onNote(step.name, lift?.note)
                                }
                                Button("Delete", systemImage: "trash", role: .destructive) {
                                    onDelete(step.name, logged.count)
                                }
                            } label: {
                                Image(systemName: "ellipsis").frame(width: 44, height: 44)
                            }.accessibilityLabel("Options for \(step.name)")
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
        if !cancelled { model.moveStep(key, to: destination) }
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
                        Text("\(Format.setCount(count)) of \(sets[0].reps) reps" +
                             (Format.weight(model.scale(for: name).set(sets[0]), units: model.unit(name)).map { " at \($0)" } ?? ""))
                    } else {
                        Text(prefix)
                        ForEach(sets.indices, id: \.self) { i in
                            Text(Format.set(model.scale(for: name).set(sets[i]), units: model.unit(name)))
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

/// A planned exercise's weights and the reps to aim for. Reps sit in a dashed outline, the calendar's mark for
/// "planned", so they read as a target and not as something already done. Runs of the same set are one line.
private struct PlanTargets: View {
    @EnvironmentObject private var model: AppModel
    let name: String
    let sets: [SetInput]

    private var runs: [(set: SetInput, count: Int)] {
        var out: [(set: SetInput, count: Int)] = []
        for set in sets {
            if let last = out.last, last.set == set { out[out.count - 1].count += 1 } else { out.append((set, 1)) }
        }
        return out
    }

    var body: some View {
        let scale = model.scale(for: name)
        let unit = model.unit(name)
        VStack(alignment: .trailing, spacing: 6) {
            if sets.isEmpty {
                Text("No sets yet").font(.subheadline)
            }
            ForEach(Array(runs.prefix(3).enumerated()), id: \.offset) { _, run in
                let set = scale.set(run.set)
                HStack(spacing: 8) {
                    // Each piece keeps its one-line size, so a long name squeezes the name, never the numbers.
                    Text([run.count > 1 ? Format.setCount(run.count) : nil, Format.weight(set, units: unit) ?? "Bodyweight"]
                        .compactMap { $0 }.joined(separator: " · "))
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .fixedSize()
                    RepsTarget(reps: set.reps)
                }
            }
            if runs.count > 3 {
                Text("+ \(Format.setCount(runs.dropFirst(3).reduce(0) { $0 + $1.count }))")
                    .font(.footnote).foregroundStyle(Theme.mid).lineLimit(1).fixedSize()
            }
        }
        .monospacedDigit()
        .fixedSize()
        .accessibilityElement(children: .combine)
        .accessibilityLabel(sets.map { "target " + Format.set(scale.set($0), units: unit) }.joined(separator: ", "))
    }
}

/// Target reps in a dashed outline. Every outline is as wide as "00 reps", so they line up in one column down
/// the card whatever the number.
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
        .padding(.horizontal, 9)
        .padding(.vertical, 3)
        .overlay(Capsule().strokeBorder(Theme.mid, style: StrokeStyle(lineWidth: 1, dash: [3, 2.5])))
    }
}

// MARK: - Week strip

private struct WeekCell: View {
    let day: WeekDay
    let todayName: String?
    let tight: Bool
    /// Settings > Week strip > Color: each workout in its own color. Today's tile stays as it is.
    let colored: Bool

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

    private func tint(_ name: String) -> Color? { colored && !day.isToday ? WorkoutColor.of(name) : nil }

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
        .overlay { if day.isToday { shape.strokeBorder(Theme.accent, lineWidth: 2) } }
        .contentShape(shape)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(day.isToday ? [.isButton, .isSelected] : .isButton)
        .accessibilityHint("Opens this day in History")
    }
}

/// One color per workout for the week strip's Color setting. Common names get fixed colors; any other name always
/// gets the same color from the rest of the palette. Matches on the first word, so "Push A" is Push.
enum WorkoutColor {
    private static let known: [String: Color] = [
        "push": .red, "pull": .blue, "legs": .green, "leg": .green, "upper": .purple, "lower": .teal,
        "full": .yellow, "arms": .pink, "chest": .red, "back": .blue, "shoulders": .indigo, "cardio": .mint
    ]
    private static let others: [Color] = [.indigo, .mint, .cyan, .pink, .brown, .yellow]

    static func of(_ name: String) -> Color {
        let key = name.lowercased().split(separator: " ").first.map(String.init) ?? ""
        if let color = known[key] { return color }
        let sum = key.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }
        return others[abs(sum) % others.count]
    }
}

struct FinishedExercise: Identifiable {
    let entry: Int
    let name: String
    var id: String { "\(entry)-\(name)" }
}

// Only the pinned button needs updates during overscroll.
@Observable private final class RecapBounce {
    var offset: CGFloat = 0
}

private struct RecapOffset: ViewModifier {
    let bounce: RecapBounce

    func body(content: Content) -> some View {
        content.offset(y: bounce.offset)
    }
}
