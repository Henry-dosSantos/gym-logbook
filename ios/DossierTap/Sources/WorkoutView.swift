import DossierCore
import SwiftUI

/// The workout: one exercise at a time, the next set already filled in. Most sets are one tap on Log set.
/// Once you have done as many sets as last time, the big button turns into the next exercise.
struct WorkoutView: View {
    @EnvironmentObject private var model: AppModel
    /// Finish was tapped: the root shows the summary (this view goes away once the workout is finished).
    let onFinish: () -> Void

    @State private var picking = false
    @State private var wheel: WheelTarget?
    /// A logged set tapped to fix.
    @State private var editing: SetEdit?
    @State private var renaming = false
    @State private var newDay = ""
    @State private var namingSession = false
    @State private var sessionName = ""
    @State private var options = false
    @State private var restSheet = false
    @State private var noteSheet = false
    @State private var showSettings = false
    /// Today's other exercises: one summary line until opened.
    @State private var showTodayList = false
    /// A warm-up set tapped, waiting for the delete confirm.
    @State private var deletingWarmup: Int?
    /// A warm-up just logged, shown for a moment when completed warm-ups are hidden.
    @State private var flashingWarmup = false
    /// Which way the name last moved, so the slide comes from that side.
    @State private var pageForward = true
    /// Finish was tapped while the exercise on screen is part-way through: asked once before finishing.
    @State private var confirmingFinish = false
    @EnvironmentObject private var route: AppRoute
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// An exercise to take out of today, waiting for "Yes".
    @State private var deleting: ExerciseRef?
    /// The exercise or set whose note is being written.
    @State private var noting: NoteTarget?
    /// The bottom buttons morph into each other: Log set into Next, Skip to into One more set, Go light out of them.
    @Namespace private var glass
    /// One Up next row, 44 pt at the default text size.
    @ScaledMetric(relativeTo: .body) private var upNextRow: CGFloat = 44
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.verticalSizeClass) private var vSize

    private var screen: ScreenSize { ScreenSize(horizontal: hSize, vertical: vSize) }

    var body: some View {
        content
            // Start the iCloud Drive mirror (once; it does nothing without the iCloud capability).
            .task { await CloudSync.shared.attach(model) }
            .onChange(of: model.current) { _, _ in flashingWarmup = false }
    }

    @ViewBuilder
    private var content: some View {
        Group {
            if screen.columns {
                twoColumns
            } else {
                oneColumn
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Button {
                    options = true
                } label: {
                    Text(titleText)
                        .font(.headline)
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                }
                .accessibilityLabel("Workout options")
                .accessibilityHint("Opens the list of changes for this workout")
            }
            ToolbarItem(placement: .topBarLeading) {
                Button("Home", systemImage: "house") {
                    withAnimation(Theme.spring) { model.atHome = true }
                }
            }
            if model.prefs.restTimer, model.restEnds != nil {
                ToolbarItem(placement: .topBarLeading) { restCapsule }
            }
            ToolbarItem(placement: .topBarTrailing) {
                // Icon only, so a long day title keeps its room.
                Button { noteSheet = true } label: {
                    Label("Note", systemImage: model.note == nil ? "square.and.pencil" : "pencil.line")
                        .labelStyle(.iconOnly)
                }
                .accessibilityLabel(model.note == nil ? "Add note" : "Edit note")
            }
            // Its own glass, apart from Note, so the two never read as one control.
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    if finishNeedsConfirm { confirmingFinish = true } else { finish() }
                } label: {
                    Label("Finish", systemImage: "flag.checkered")
                        .labelStyle(.titleAndIcon)
                        .fontWeight(.bold)
                        .foregroundStyle(Theme.onText)
                }
                .buttonStyle(.glassProminent)
                .tint(Theme.text)
                .accessibilityLabel("Finish workout")
            }
        }
        .cardCover(isPresented: $confirmingFinish) {
            ConfirmCard(title: "Finish this workout?", message: finishMessage, confirmTitle: "Finish workout",
                        confirm: { confirmingFinish = false; finish() },
                        cancel: { confirmingFinish = false })
        }
        .cardCover(isPresented: $showSettings, tall: true) {
            SettingsScreen()
                .environmentObject(model)
        }
        .cardCover(isPresented: $options, tall: true) {
            WorkoutOptionsSheet(renaming: $renaming, newDay: $newDay, namingSession: $namingSession,
                                sessionName: $sessionName, showSettings: $showSettings)
                .environmentObject(model)
        }
        .cardCover(isPresented: $picking, tall: true) {
            ExercisePicker()
                .environmentObject(model)
        }
        .cardCover(item: $editing) { edit in
            SetEditSheet(index: edit.index, original: edit.set, allowsBodyweight: model.bodyweightOK,
                         note: model.currentExercise?.setNote(edit.index),
                         onNote: { model.setSetNote(at: edit.index, $0) }) { set in
                model.editSet(at: edit.index, to: set)
            }
            .environmentObject(model)
        }
        .cardCover(item: $wheel) { target in
            Group {
                switch target {
                case .weight: WeightEntrySheet()
                case .weightThenLog: WeightEntrySheet(logAfter: true)
                case .reps: RepsEntrySheet()
                }
            }
            .environmentObject(model)
        }
        .cardCover(isPresented: $restSheet, tall: true) {
            RestTimerSheet()
                .environmentObject(model)
        }
        .cardCover(isPresented: $noteSheet) {
            NoteSheet()
                .environmentObject(model)
        }
        .cardCover(item: $deleting) { ref in
            DeleteExerciseSheet(name: ref.name, sets: ref.sets) {
                withAnimation(Theme.spring) { model.deleteExercise(ref.name) }
            }
        }
        .cardCover(item: $noting) { target in
            TextNoteSheet(title: target.title, initial: target.initial) { text in
                withAnimation(Theme.spring) {
                    switch target {
                    case let .exercise(name, _): model.setExerciseNote(name, text)
                    case let .set(index, _): model.setSetNote(at: index, text)
                    }
                }
            }
        }
        .cardCover(isPresented: $renaming) {
            PromptCard(title: "Rename day", placeholder: "Name", text: $newDay, actionTitle: "Save", action: {
                let day = newDay.trimmingCharacters(in: .whitespaces)
                if !day.isEmpty { model.rename(day) }
                renaming = false
            }, cancel: { renaming = false })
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
        .sensoryFeedback(trigger: model.today.setCount) { old, new in
            new > old ? SensoryFeedback.success : SensoryFeedback.impact(weight: .light)
        }
        .sensoryFeedback(.selection, trigger: model.current)
        // A light tick at 3, 2, 1 and a success when the rest is over.
        .sensoryFeedback(.impact(weight: .light), trigger: model.restRemaining) { old, new in
            (1...3).contains(new) && new < old
        }
        .sensoryFeedback(.success, trigger: model.restFinished)
        .sensoryFeedback(.warning, trigger: confirmingFinish) { _, new in new }
        // A gentle tap when the "Tough day?" banner springs in.
        .sensoryFeedback(.impact(weight: .light), trigger: model.showLightPrompt) { _, new in new }
    }

    // MARK: Layouts

    /// Compact width, portrait: the name, then the weight and reps with Log set toward the middle,
    /// and the sets below that.
    private var oneColumn: some View {
        FillOrScroll { fill in
            VStack(alignment: .leading, spacing: Theme.group) {
                pager
                if fill { Spacer(minLength: 20) }
                if model.current != nil {
                    tiles
                    lastTime
                    bottomArea
                }
                if fill { Spacer(minLength: 12) }
                if model.current != nil { todaysSets }
                doneToday
                noteCard
                addExercise
            }
            .padding(.horizontal, screen.margin)
            .padding(.top, 4)
            .padding(.bottom, Theme.group)
        }
    }

    /// Wide or short: the exercise, last time and the large tiles on the left; the sets, today's list, the
    /// note, the Tough day banner and the action area on the right, the buttons at its bottom.
    private var twoColumns: some View {
        GeometryReader { geo in
            HStack(alignment: .top, spacing: Theme.group) {
                FillOrScroll { fill in
                    VStack(alignment: .leading, spacing: Theme.group) {
                        pager
                        if fill { Spacer(minLength: 16) }
                        if model.current != nil {
                            lastTime
                            tiles
                        }
                    }
                    .padding(.leading, screen.margin)
                    .padding(.top, 4)
                    .padding(.bottom, Theme.group)
                }
                .frame(width: (geo.size.width - Theme.group) * 0.56)

                VStack(spacing: Theme.group) {
                    FillOrScroll { fill in
                        VStack(alignment: .leading, spacing: Theme.group) {
                            if fill { Spacer(minLength: 12) }
                            bottomArea
                            todaysSets
                            doneToday
                            noteCard
                            addExercise
                            if !model.upNextPlan.isEmpty {
                                upNextCard(fill: fill)
                            }
                        }
                        .padding(.top, 4)
                    }
                    .frame(maxHeight: .infinity)
                }
                .padding(.trailing, screen.margin)
                .padding(.bottom, 8)
                .frame(maxWidth: .infinity)
            }
        }
    }

    /// Two columns: the exercises after this one, each with the weight it starts at; tap to switch to it. Fills the
    /// height between the sets and the buttons, as many rows as fit, then "N more".
    private func upNextCard(fill: Bool) -> some View {
        let items = model.upNextPlan
        return VStack(alignment: .leading, spacing: Theme.group) {
            Text("Up next").font(.headline)
            GeometryReader { geo in
                let fit = max(1, Int(geo.size.height / upNextRow))
                let count = items.count
                let rows = count <= fit ? count : max(1, fit - 1)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(items.prefix(rows)) { item in
                        Button {
                            withAnimation(Theme.spring) { model.select(item.name) }
                        } label: {
                            HStack(alignment: .firstTextBaseline, spacing: Theme.group) {
                                Text(item.name)
                                    .font(.body.weight(.semibold))
                                    .lineLimit(1)
                                Spacer(minLength: 8)
                                if let set = item.set, let weight = Format.weight(set, units: model.prefs.units) {
                                    Text(weight)
                                        .font(.body)
                                        .monospacedDigit()
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.7)
                                        .layoutPriority(1)
                                }
                            }
                            .frame(height: upNextRow)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.fluid)
                    }
                    if count > rows {
                        Text("\(count - rows) more")
                            .font(.body.weight(.semibold))
                            .frame(height: upNextRow, alignment: .leading)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
            }
            .frame(maxHeight: .infinity)
        }
        .padding(20)
        .frame(maxWidth: .infinity, minHeight: upNextMin, alignment: .topLeading)
        .frame(maxHeight: fill ? .infinity : upNextMin, alignment: .topLeading)
        .background(Theme.tile, in: Theme.squircle)
    }

    /// Room for the header and three rows; below that the column scrolls instead.
    private var upNextMin: CGFloat { 40 + 40 + 3 * upNextRow }

    /// Another exercise, from your list, the catalogue or a new name.
    private var addExercise: some View {
        Button {
            picking = true
        } label: {
            Label("Add exercise", systemImage: "plus")
        }
        .buttonStyle(.glassCapsule)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var noteCard: some View {
        if let note = model.note {
            Button {
                noteSheet = true
            } label: {
                Text(note)
                    .font(.body)
                    .foregroundStyle(Theme.text)
                    .multilineTextAlignment(.leading)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.tile, in: Theme.squircleSmall)
                    .contentShape(Theme.squircleSmall)
            }
            .buttonStyle(.fluid)
            .accessibilityLabel("Note: \(note)")
            .accessibilityHint("Edit the note")
        }
    }

    /// The Tough day banner (when offered) above the action buttons. One glass container for all of it, so the
    /// banner's buttons and the action buttons render together and morph as they come and go.
    private var bottomArea: some View {
        GlassEffectContainer(spacing: Theme.group) {
            VStack(spacing: Theme.group) {
                if model.showLightPrompt {
                    lightPrompt
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                actions
            }
        }
        .animation(Theme.spring, value: model.showLightPrompt)
        .animation(Theme.spring, value: model.currentDone)
    }

    // MARK: Navigation

    /// "Push", "Push \u{00B7} Light", "Push \u{00B7} Light \u{00B7} Apartment": parts that are the default are left out.
    private var titleText: String {
        var parts = [model.today.day ?? "Workout"]
        if model.todayEffort != .full { parts.append(model.todayEffort.title) }
        if model.apartment { parts.append("Apartment") }
        return parts.joined(separator: " \u{00B7} ")
    }

    private func finish() {
        model.finish()
        onFinish()
    }

    /// Asked only when it looks like a slip: nothing logged today, or the exercise on screen is part-way through.
    private var finishNeedsConfirm: Bool {
        model.today.setCount == 0 || (1..<max(model.target, 1)).contains(model.currentSets.count)
    }

    private var finishMessage: String {
        if model.today.setCount == 0 { return "Nothing is logged yet." }
        let name = model.current ?? "This exercise"
        let n = model.currentSets.count
        if n == 0 { return "\(name) has no sets yet. You can still finish." }
        return "\(name) has \(n == 1 ? "1 set" : "\(n) sets") logged."
    }

    /// The first logged set of the day asks for the rest notification, not the moment the workout opens.
    private func logSet() {
        let first = model.today.setCount == 0
        withAnimation(Theme.spring) { model.logDraft() }
        if first, model.prefs.restTimer { RestNotifications.requestPermission() }
    }

    /// A small ring and the seconds left; tap for the big timer. The toolbar gives it its glass.
    private var restCapsule: some View {
        Button {
            restSheet = true
        } label: {
            HStack(spacing: 8) {
                RestRing(size: 16, lineWidth: 2.5, track: Theme.text.opacity(0.3))
                Text(RestFormat.clock(model.restRemaining))
                    .font(.subheadline.weight(.semibold))
                    .fontDesign(.rounded)
                    .monospacedDigit()
                    .contentTransition(.numericText(countsDown: true))
            }
            .foregroundStyle(Theme.text)
        }
        .accessibilityLabel("Rest timer")
        .accessibilityValue("\(RestFormat.spoken(model.restRemaining)) left")
        .accessibilityHint("Opens the timer")
    }

    /// The exercise name. Swipe sideways to move through today's workout.
    private var pager: some View {
        VStack(alignment: .leading, spacing: 2) {
            header
            if model.workoutSteps.count > 1, let index = model.workoutIndex {
                Text("\(index + 1) of \(model.workoutSteps.count)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(reduceMotion ? nil : Theme.snappy, value: index)
                    .accessibilityHidden(true)
            }
        }
    }

    /// Runs beside the scroll view, so a vertical drag still scrolls. Only a sideways drag on the name turns the page.
    /// The name itself is not a button: a drag cannot open exercise search.
    private var pageSwipe: some Gesture {
        DragGesture(minimumDistance: 24, coordinateSpace: .local)
            .onEnded { value in
                guard let forward = horizontalPage(dx: value.translation.width, dy: value.translation.height) else { return }
                turnPage(forward: forward)
            }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 4) {
                if let name = model.current {
                    Text(name)
                        .font(.largeTitle.bold())
                        .fontDesign(.rounded)
                        .multilineTextAlignment(.leading)
                        .lineLimit(3)
                        // The whole name row, not just the glyphs: full width, at least a 44 pt row.
                        .frame(maxWidth: .infinity, minHeight: Theme.tap, alignment: .leading)
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                        .simultaneousGesture(pageSwipe)
                        .id(name)
                        .transition(reduceMotion ? .opacity : .push(from: pageForward ? .trailing : .leading))
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityHint("Swipe for the next or previous exercise")
                        .accessibilityAdjustableAction { direction in
                            switch direction {
                            case .increment: turnPage(forward: true)
                            case .decrement: turnPage(forward: false)
                            default: break
                            }
                        }
                    Button {
                        picking = true
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.headline.weight(.semibold))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Choose exercise")
                } else {
                    Button {
                        picking = true
                    } label: {
                        Text("Choose exercise")
                            .font(.largeTitle.bold())
                            .fontDesign(.rounded)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                }

                if let name = model.current {
                    Button {
                        withAnimation(Theme.spring) { route.progressExercise = name }
                    } label: {
                        Image(systemName: "chart.xyaxis.line")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.text)
                            .frame(width: 40, height: 40)
                            .overlay { Circle().strokeBorder(Theme.text.opacity(0.35), lineWidth: 1) }
                            .frame(width: Theme.tap, height: Theme.tap)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Progress for \(name)")
                    Button {
                        deleting = ExerciseRef(name: name, sets: model.currentSets.count)
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(GlassCircleStyle())
                    .accessibilityLabel("Delete \(name) from today")
                }
            }

        }
        .animation(reduceMotion ? nil : Theme.spring, value: model.current)
    }

    private func turnPage(forward: Bool) {
        let before = model.current
        pageForward = forward
        withAnimation(reduceMotion ? nil : Theme.spring) { model.pageWorkout(forward: forward) }
        if model.current != before { Haptics.row() }
    }

    /// Offered after a set falls well short on a full day: switch the rest of the day to Light.
    private var lightPrompt: some View {
        HStack(spacing: Theme.group) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Tough day?")
                    .font(.headline)
                // What Go light does, in one line: an outcome, not a tip.
                Text("Lighter weights for the rest of today")
                    .font(.footnote.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, 8)
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            Button("Go light") {
                withAnimation(Theme.spring) { model.acceptLight() }
            }
            .buttonStyle(.glassCapsule)
            .glassEffectID("goLight", in: glass)
            Button {
                withAnimation(Theme.spring) { model.dismissLightPrompt() }
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(GlassCircleStyle())
            .glassEffectID("dismissLight", in: glass)
            .accessibilityLabel("Dismiss")
        }
        .padding(8)
        .background(Theme.tile, in: Theme.squircle)
    }

    /// What the same set was last time, the number to lift against.
    @ViewBuilder
    private var lastTime: some View {
        if let last = model.last {
            let setNumber = model.currentSets.count + 1
            let text = setNumber <= last.sets.count
                ? Format.set(last.sets[setNumber - 1], units: model.prefs.units)
                : Format.setCount(last.sets.count)
            HStack(spacing: 16) {
                Text("Last time \(text)")
                    .monospacedDigit()
                Text("Next: \(Format.set(model.draft, units: model.prefs.units))")
                    .monospacedDigit()
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.mid)
            .frame(maxWidth: .infinity, alignment: .leading)
            .animation(Theme.spring, value: setNumber)
        }
    }

    // MARK: Numbers

    /// Both tiles at the height their contents need: no stretching to fill the screen.
    private var tiles: some View {
        HStack(spacing: Theme.group) {
            ValueTile(
                label: model.draft.pair ? "\(model.prefs.units) each" : model.prefs.units,
                // A lift with no weight yet shows a dash, not a "0" that reads like a real value.
                value: model.needsWeight ? "\u{2013}" : Format.weight(model.draft.weight),
                numeric: model.draft.weight?.value ?? 0,
                labelAction: model.currentSupportsEach ? { withAnimation(Theme.quick) { model.togglePair() } } : nil,
                switchTitle: model.currentSupportsEach ? (model.draft.pair ? "Each" : "Total") : nil,
                tap: { wheel = .weight },
                minus: { withAnimation(Theme.quick) { model.weightDown() } },
                plus: { withAnimation(Theme.quick) { model.weightUp() } },
                noun: "weight",
                spoken: spokenWeight,
                tapHint: "Type the weight"
            )
            ValueTile(
                label: "reps",
                value: "\(model.draft.reps)",
                numeric: Double(model.draft.reps),
                labelAction: nil,
                tap: { wheel = .reps },
                minus: { withAnimation(Theme.quick) { model.repsDown() } },
                plus: { withAnimation(Theme.quick) { model.repsUp() } },
                noun: "reps",
                spoken: model.draft.reps == 1 ? "1 rep" : "\(model.draft.reps) reps",
                tapHint: "Type the reps"
            )
        }
        .fixedSize(horizontal: false, vertical: true)
        .sensoryFeedback(.selection, trigger: model.draft)
    }

    /// "135 lb", "60 lb each", "Max", "Bodyweight": the weight tile's value for VoiceOver.
    private var spokenWeight: String {
        switch model.draft.weight {
        case nil: return model.bodyweightOK ? "Bodyweight" : "No weight yet"
        case .max: return "Max"
        case let .number(n): return "\(jsNumber(n)) \(model.prefs.units)\(model.draft.pair ? " each" : "")"
        }
    }

    // MARK: Sets so far

    @ViewBuilder
    private var todaysSets: some View {
        let sets = model.currentSets
        let warmups = warmupRows
        if !sets.isEmpty || !warmups.isEmpty, let name = model.current {
            let exercise = model.currentExercise
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Spacer(minLength: 0)
                    if !sets.isEmpty {
                        // A note on the exercise itself (sets get theirs from tapping the set).
                        Button {
                            noting = .exercise(name, exercise?.note)
                        } label: {
                            Image(systemName: exercise?.note == nil ? "square.and.pencil" : "pencil.line")
                        }
                        .buttonStyle(GlassCircleStyle())
                        .accessibilityLabel(exercise?.note == nil ? "Add a note to \(name)" : "Edit the note on \(name)")
                        Button {
                            withAnimation(Theme.spring) { model.undo() }
                        } label: {
                            Image(systemName: "arrow.uturn.backward")
                        }
                        .buttonStyle(GlassCircleStyle())
                        .accessibilityLabel("Undo last set")
                    }
                }
                if let note = exercise?.note {
                    Button {
                        noting = .exercise(name, note)
                    } label: {
                        Text(note)
                            .font(.body)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.fluid)
                    .accessibilityLabel("Note: \(note)")
                    .accessibilityHint("Edit the note")
                }
                if !warmups.isEmpty { warmupRowsView(warmups) }
                SetRows(sets: sets, units: model.prefs.units, notes: exercise?.setNotes ?? [], onTap: { i in
                    editing = SetEdit(index: i, set: sets[i])
                }, highlightCurrent: true, recordIndex: model.recordIndex(entry: model.currentEntry, model.current ?? ""))
            }
            .padding(12)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.tile, in: Theme.squircle)
        }
    }

    /// Warm-ups on screen: all of them, or only the one just logged when they hide after completing.
    private var warmupRows: [(index: Int, set: SetInput)] {
        let all = model.currentWarmups
        if !model.prefs.hideWarmups { return all.enumerated().map { ($0.offset, $0.element) } }
        guard flashingWarmup, let last = all.indices.last else { return [] }
        return [(last, all[last])]
    }

    /// Logs a warm-up. It does not start the rest timer. When hiding is on, the row leaves after a moment.
    private func logWarmupAnimated() {
        guard !model.needsWeight else { return }
        withAnimation(reduceMotion ? nil : Theme.spring) { model.logWarmup() }
        guard model.prefs.hideWarmups else { return }
        flashingWarmup = true
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 0 : 700))
            withAnimation(reduceMotion ? nil : Theme.spring) { flashingWarmup = false }
        }
    }

    /// A completed warm-up: a W, lower contrast, tap to remove.
    private func warmupRowsView(_ rows: [(index: Int, set: SetInput)]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(rows, id: \.index) { row in
                Button {
                    deletingWarmup = row.index
                } label: {
                    HStack(spacing: 8) {
                        Text("W")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.secondary)
                            .frame(width: 16)
                        Text(Format.set(row.set, units: model.prefs.units))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Warm-up, \(Format.set(row.set, units: model.prefs.units))")
                .accessibilityHint("Remove this warm-up")
            }
        }
        .cardCover(isPresented: Binding(get: { deletingWarmup != nil }, set: { if !$0 { deletingWarmup = nil } })) {
            ConfirmCard(title: "Delete this warm-up?", confirmTitle: "Delete warm-up", confirm: {
                if let i = deletingWarmup { withAnimation(reduceMotion ? nil : Theme.spring) { model.deleteWarmup(i) } }
                deletingWarmup = nil
            }, cancel: { deletingWarmup = nil })
        }
    }

    /// Today's exercises, out of the way: one line ("5 exercises · 2 done") until it is opened. The exercise
    /// on screen is already the header, so the rows are a slim list, not a second set of tiles.
    @ViewBuilder
    private var doneToday: some View {
        let rows = todayRows
        if rows.count > 1 || (rows.count == 1 && !rows[0].isCurrent) {
            let done = rows.filter { $0.sets > 0 }.count
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    withAnimation(reduceMotion ? nil : Theme.snappy) { showTodayList.toggle() }
                } label: {
                    HStack(spacing: 8) {
                        Text(todaySummary(rows.count, done))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .rotationEffect(.degrees(showTodayList ? 180 : 0))
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(todaySummary(rows.count, done))
                .accessibilityValue(showTodayList ? "Expanded" : "Collapsed")
                .accessibilityHint("Shows today's exercises")
                .sensoryFeedback(.selection, trigger: showTodayList)

                if showTodayList {
                    ForEach(rows) { row in
                        todayLine(row)
                    }
                }
            }
            .animation(reduceMotion ? nil : Theme.snappy, value: showTodayList)
        }
    }

    /// "5 exercises · 2 done".
    private func todaySummary(_ count: Int, _ done: Int) -> String {
        let exercises = count == 1 ? "1 exercise" : "\(count) exercises"
        return "\(exercises) · \(done) done"
    }

    /// One line: the name and how many sets, or Now for the exercise on screen. Hold for Note and Delete.
    private func todayLine(_ row: TodayRow) -> some View {
        Button {
            guard !row.isCurrent else { return }
            withAnimation(reduceMotion ? nil : Theme.spring) { model.select(row.name) }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(row.name)
                    .font(.subheadline.weight(row.isCurrent ? .semibold : .regular))
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(row.sets == 0 ? "Now" : Format.setCount(row.sets))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
            .padding(.vertical, 4)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(row.isCurrent ? .isSelected : [])
        .contextMenu {
            if row.sets > 0 {
                Button(row.note == nil ? "Add note" : "Edit note", systemImage: "square.and.pencil") {
                    noting = .exercise(row.name, row.note)
                }
            }
            Button("Delete", systemImage: "trash", role: .destructive) {
                deleting = ExerciseRef(name: row.name, sets: row.sets)
            }
        }
    }

    /// Today's exercises for the Today list, with the one on screen marked (and added at the end before its
    /// first set).
    private var todayRows: [TodayRow] {
        let currentKey = model.current.map(model.key)
        return model.workoutSteps.map { step in
            let k = model.key(step.name)
            let logged = model.today.exercises.first { $0.key == k }
            return TodayRow(key: k, name: step.name, sets: step.sets, note: logged?.note,
                            isCurrent: k == currentKey)
        }
    }

    // MARK: Actions

    /// Log set and Next swap places once the exercise has as many sets as last time. One dominant button; the
    /// small glass capsule under it is the alternative. The primary always carries the glass id "primary" and the
    /// capsule "secondary", so when one becomes the other (Log set to Next, Skip to to One more set) the glass
    /// morphs in place instead of cross-fading.
    @ViewBuilder
    private var actions: some View {
        let nextName = model.workoutNextName
        VStack(spacing: Theme.group) {
            if model.current == nil {
                Button {
                    if nextName != nil {
                        withAnimation(Theme.spring) { model.goNext() }
                    } else {
                        picking = true
                    }
                } label: {
                    Text(nextName.map { "Start \($0)" } ?? "Choose exercise")
                }
                .buttonStyle(.primary)
                .glassEffectID("primary", in: glass)
            } else if model.currentDone, let nextName {
                Button {
                    withAnimation(Theme.spring) { model.goNext() }
                } label: {
                    Text("Next: \(nextName)")
                }
                .buttonStyle(.primary)
                .glassEffectID("primary", in: glass)

                Button("One more set") {
                    if model.needsWeight { wheel = .weightThenLog } else { logSet() }
                }
                .buttonStyle(.glassCapsule)
                .glassEffectID("secondary", in: glass)
            } else {
                Button {
                    // A lift with no weight yet: ask for it, then log the set as soon as it is typed.
                    if model.needsWeight { wheel = .weightThenLog } else { logSet() }
                } label: {
                    Text("Log set")
                }
                .buttonStyle(.primary)
                .glassEffectID("primary", in: glass)
                .contextMenu {
                    if !model.needsWeight {
                        Button("Log as warm-up", systemImage: "flame") {
                            logWarmupAnimated()
                        }
                    }
                }
                .accessibilityAction(named: "Log as warm-up") {
                    logWarmupAnimated()
                }

                Button("Warm-up") { logWarmupAnimated() }
                    .buttonStyle(.plain)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(minHeight: 44)
                    .disabled(model.needsWeight)

                if let nextName {
                    Button {
                        withAnimation(Theme.spring) { model.goNext() }
                    } label: {
                        Text("Skip to \(nextName)")
                            .font(.subheadline)
                            .foregroundStyle(Theme.mid)
                            .frame(minHeight: Theme.tap)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

/// One row of the workout's Today list.
private struct TodayRow: Identifiable {
    let key: String
    let name: String
    let sets: Int
    let note: String?
    let isCurrent: Bool
    var id: String { key }
}

/// An exercise to delete, with how many sets go with it (for the question).
struct ExerciseRef: Identifiable {
    let name: String
    let sets: Int
    var id: String { name }
}

/// Whose note is being written: an exercise (by name) or a set of the one on screen (by index), with the note
/// it has now.
enum NoteTarget: Identifiable {
    case exercise(String, String?)
    case set(Int, String?)

    var id: String {
        switch self {
        case let .exercise(name, _): return "exercise-" + name
        case let .set(i, _): return "set-\(i)"
        }
    }

    var title: String {
        switch self {
        case let .exercise(name, _): return name
        case let .set(i, _): return "Set \(i + 1)"
        }
    }

    var initial: String {
        switch self {
        case let .exercise(_, note), let .set(_, note): return note ?? ""
        }
    }
}

// MARK: - Number tile

/// A number with a minus and a plus under it. Holding a button repeats it; tapping the number opens a keypad
/// (weight) or a wheel (reps).
struct ValueTile: View {
    let label: String
    let value: String
    let numeric: Double
    let labelAction: (() -> Void)?
    /// When set, the label is a Total / Each switch with this title.
    var switchTitle: String? = nil
    let tap: () -> Void
    let minus: () -> Void
    let plus: () -> Void
    /// "weight" or "reps", for the stepper labels: "Increase weight".
    var noun = "value"
    /// The value as VoiceOver says it ("135 lb"); the plain value when nil.
    var spoken: String?
    /// What tapping the number does, for VoiceOver.
    var tapHint = "Type the value"

    /// The giant number: 80% of its 76 pt row (about 60 pt), scaled with Dynamic Type.
    @ScaledMetric(relativeTo: .largeTitle) private var numberSize: CGFloat = 96
    @ScaledMetric(relativeTo: .largeTitle) private var numberHeight: CGFloat = 76

    var body: some View {
        VStack(spacing: 6) {
            Group {
                if let labelAction {
                    // A swap icon so it reads as a switch, not a caption: the only way to log a dumbbell pair.
                    Button(action: labelAction) {
                        Text(switchTitle ?? label)
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14)
                            .frame(minHeight: Theme.tap)
                            .contentShape(Capsule())
                            .background(Theme.tile, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(switchTitle ?? label)
                    .accessibilityHint("Switches between the total weight and the weight in each hand")
                } else {
                    Text(label)
                        .textCase(.uppercase)
                }
            }
            .font(.footnote.weight(.bold))
            .foregroundStyle(Theme.text)
            .frame(minHeight: Theme.tap)
            .padding(.top, 4)

            GeometryReader { geo in
                Button(action: tap) {
                    Text(value)
                        .font(Theme.number(min(numberSize, geo.size.height * 0.8)))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: numeric))
                        .lineLimit(1)
                        .minimumScaleFactor(0.4)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.fluid)
                // Swipe up and down to change it; double tap opens the keypad or wheel.
                .accessibilityLabel(noun.capitalized)
                .accessibilityValue(spoken ?? value)
                .accessibilityHint(tapHint)
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: plus()
                    case .decrement: minus()
                    @unknown default: break
                    }
                }
            }
            .frame(height: numberHeight)

            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    step("minus", minus)
                    step("plus", plus)
                }
            }
            .padding([.horizontal, .bottom], 10)
        }
        .frame(maxWidth: .infinity)
        .background(Theme.tile, in: Theme.squircleLarge)
    }

    private func step(_ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
        }
        // No press haptic: the draft's selection tick already fires once per value, and holding repeats it.
        .buttonStyle(GlassSquircleStyle(height: 58, radius: Theme.radiusSmall + 6, haptic: nil))
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel("\(symbol == "plus" ? "Increase" : "Decrease") \(noun)")
    }
}

// MARK: - Wheel and keypad

enum WheelTarget: String, Identifiable {
    /// `weightThenLog`: Log set was tapped on a lift with no weight; Done types it and logs the set.
    case weight, weightThenLog, reps
    var id: String { rawValue }
}

/// A big number field for the number pad. It opens showing `start`; the first key replaces it, as if it were
/// selected, and Delete clears it, so a new number is typed straight in. The digits scale with Dynamic Type.
struct NumberField: View {
    let label: String
    @Binding var text: String
    /// The value the field opens with.
    let start: String
    var decimal = true
    var size: CGFloat = 48
    var onSubmit: () -> Void = {}
    @State private var fresh = true
    @ScaledMetric(relativeTo: .largeTitle) private var scale: CGFloat = 1

    var body: some View {
        TextField(label, text: $text)
            .keyboardType(decimal ? .decimalPad : .numberPad)
            .font(Theme.number(size * min(scale, 1.6)))
            .monospacedDigit()
            .multilineTextAlignment(.trailing)
            .minimumScaleFactor(0.5)
            .onSubmit(onSubmit)
            .onAppear { if text.isEmpty { text = start } }
            .onChange(of: text) { old, new in
                // The first change is filling in `start`; the one after it is the user.
                guard fresh, old == start else { return }
                fresh = false
                text = new.hasPrefix(old) && new.count > old.count ? String(new.dropFirst(old.count)) : ""
            }
            .accessibilityLabel(label)
    }

    /// "135" for a weight field: "Max", or "0" for bodyweight.
    static func weightText(_ weight: Weight?) -> String {
        switch weight {
        case nil: return "0"
        case .max: return "Max"
        case let .number(n): return jsNumber(n)
        }
    }

    /// The weight typed, or nil when nothing usable was typed (keep what was there). 0 is bodyweight; a comma
    /// keypad's "62,5" works.
    static func typedWeight(_ text: String) -> Weight?? {
        let typed = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard let w = Double(typed), w.isFinite, w >= 0 else { return nil }
        let clamped = (min(w, 2000) * 100).rounded() / 100
        return .some(clamped == 0 ? nil : .number(clamped))
    }

    /// The reps typed, 1 to 100, or nil to keep what was there.
    static func typedReps(_ text: String) -> Int? {
        guard let r = Int(text.trimmingCharacters(in: .whitespaces)), (1...100).contains(r) else { return nil }
        return r
    }
}

/// The number pad has no Return key: this bar above it carries the action, where the thumb already is.
private struct KeypadBar: ViewModifier {
    let title: String
    let action: () -> Void

    func body(content: Content) -> some View {
        content.toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button(title, action: action)
                    .font(.headline)
                    .fontDesign(.rounded)
            }
        }
    }
}

extension View {
    fileprivate func keypadBar(_ title: String, action: @escaping () -> Void) -> some View {
        modifier(KeypadBar(title: title, action: action))
    }
}

/// Type the weight on the number pad. Empty keeps the weight as it was; 0 means bodyweight. With `logAfter`
/// (Log set tapped on a lift with no weight yet), Done also logs the set.
struct WeightEntrySheet: View {
    var logAfter = false
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var focused: Bool
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 180

    var body: some View {
        NavigationStack {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                NumberField(label: "Weight", text: $text, start: NumberField.weightText(model.draft.weight),
                            size: 56, onSubmit: save)
                    .focused($focused)
                Text(model.draft.pair ? "\(model.prefs.units) each" : model.prefs.units)
                    .font(.title3.weight(.semibold))
                    .fixedSize()
            }
            .padding(.horizontal, 20)
            .frame(maxHeight: .infinity)
            .toolbar {
                // The whole stack, for a machine maxed out: logged as "max".
                ToolbarItem(placement: .cancellationAction) {
                    MaxButton(selected: model.draft.weight == .max, compact: true) {
                        withAnimation(Theme.quick) { model.setMax() }
                        dismiss()
                    }
                }
            }
            .navigationTitle("Weight")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(logAfter ? "Log set" : "Done", systemImage: "checkmark", action: save)
                }
            }
            .keypadBar(logAfter ? "Log set" : "Done", action: save)
        }
        .presentationDetents([.height(height)])
        .onAppear { focused = true }
    }

    private func save() {
        // 0 means bodyweight, only for an exercise that can be done that way.
        if let weight = NumberField.typedWeight(text), weight != nil || model.bodyweightOK {
            withAnimation(Theme.quick) { model.draft.weight = weight }
        }
        if logAfter, !model.needsWeight {
            let first = model.today.setCount == 0
            withAnimation(Theme.spring) { model.logDraft() }
            if first, model.prefs.restTimer { RestNotifications.requestPermission() }
        }
        dismiss()
    }
}

/// Type the reps on the number pad, the same way as the weight.
struct RepsEntrySheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var focused: Bool
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 180

    var body: some View {
        NavigationStack {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                NumberField(label: "Reps", text: $text, start: "\(model.draft.reps)", decimal: false,
                            size: 56, onSubmit: save)
                    .focused($focused)
                Text("reps")
                    .font(.title3.weight(.semibold))
                    .fixedSize()
            }
            .padding(.horizontal, 20)
            .frame(maxHeight: .infinity)
            .navigationTitle("Reps")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark", action: save)
                }
            }
            .keypadBar("Done", action: save)
        }
        .presentationDetents([.height(height)])
        .onAppear { focused = true }
    }

    private func save() {
        if let reps = NumberField.typedReps(text) {
            withAnimation(Theme.quick) { model.draft.reps = reps }
        }
        dismiss()
    }
}

/// "Max": the weight is the whole stack (a machine maxed out), written "max" in the log and shown as "Max".
/// Solid when it is the weight now.
struct MaxButton: View {
    var selected: Bool
    /// In a toolbar, which gives it its own glass.
    var compact = false
    let action: () -> Void

    var body: some View {
        if compact {
            Button(action: action) {
                Label("Max", systemImage: selected ? "checkmark" : "arrow.up.to.line")
                    .labelStyle(.titleAndIcon)
                    .fontWeight(.semibold)
            }
            .accessibilityHint("Logs the whole stack")
        } else {
            Button(action: action) {
                Label("Max", systemImage: selected ? "checkmark" : "arrow.up.to.line")
                    .foregroundStyle(selected ? Theme.onText : Theme.text)
            }
            .buttonStyle(MaxCapsuleStyle(selected: selected))
            .accessibilityHint("Logs the whole stack")
            .accessibilityAddTraits(selected ? .isSelected : [])
        }
    }
}

/// A glass capsule like `.glassCapsule`, tinted solid when selected (`Glass.choice`).
private struct MaxCapsuleStyle: ButtonStyle {
    let selected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .fontDesign(.rounded)
            .lineLimit(1)
            .padding(.horizontal, 16)
            .frame(minHeight: Theme.tap)
            .contentShape(Capsule())
            .glassEffect(.choice(selected: selected), in: Capsule())
            .sensoryFeedback(.impact(weight: .light), trigger: configuration.isPressed) { old, new in !old && new }
    }
}

/// A logged set to fix, from tapping its row.
struct SetEdit: Identifiable {
    let index: Int
    let set: SetInput
    var id: Int { index }
}

/// Fix a set already logged: type the weight and reps, or delete it (asked first). The sets after it stay as
/// they are.
struct SetEditSheet: View {
    let index: Int
    let original: SetInput
    /// Typing 0 makes it bodyweight only when the exercise can be done without weight.
    var allowsBodyweight = true
    /// The set's note now, and where a changed note goes. No note field when `onNote` is nil.
    var note: String? = nil
    var onNote: ((String) -> Void)? = nil
    /// The fixed set, or nil to delete it.
    let onSave: (SetInput?) -> Void
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var weight = ""
    @State private var reps = ""
    @State private var confirmingDelete = false
    @State private var noteText = ""
    /// Max (the whole stack) was tapped.
    @State private var useMax = false
    @FocusState private var field: Field?
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 260

    private enum Field { case weight, reps, note }

    var body: some View {
        NavigationStack {
            VStack(spacing: Theme.group) {
                HStack(spacing: Theme.group) {
                    box(label: original.pair ? "\(model.prefs.units) each" : model.prefs.units, focus: .weight) {
                        NumberField(label: "Weight", text: $weight, start: NumberField.weightText(original.weight),
                                    onSubmit: { field = .reps })
                            .focused($field, equals: .weight)
                    }
                    box(label: "reps", focus: .reps) {
                        NumberField(label: "Reps", text: $reps, start: "\(original.reps)", decimal: false,
                                    onSubmit: save)
                            .focused($field, equals: .reps)
                    }
                }
                if onNote != nil {
                    TextField("Note for this set", text: $noteText, axis: .vertical)
                        .font(.body)
                        .lineLimit(1...3)
                        .focused($field, equals: .note)
                        .submitLabel(.done)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(Theme.tile, in: Theme.squircleSmall)
                }
                GlassEffectContainer(spacing: Theme.group) {
                    HStack(spacing: Theme.group) {
                        // Saves straight away with the reps as typed, like Done.
                        MaxButton(selected: original.weight == .max) {
                            useMax = true
                            save()
                        }
                        Button("Delete set", systemImage: "trash", role: .destructive) {
                            confirmingDelete = true
                        }
                        .buttonStyle(.glassCapsule)
                    }
                }
            }
            .padding(.horizontal, 20)
            .frame(maxHeight: .infinity, alignment: .top)
            .navigationTitle("Set \(index + 1)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", systemImage: "checkmark", action: save)
                }
            }
            // Weight first, then Next to the reps, then Save.
            .keypadBar(field == .weight ? "Next" : "Save") {
                if field == .weight { field = .reps } else { save() }
            }
            .cardCover(isPresented: $confirmingDelete) {
                ConfirmCard(title: "Delete set \(index + 1)?",
                            message: Format.set(original, units: model.prefs.units),
                            confirmTitle: "Delete set", confirm: {
                    confirmingDelete = false
                    withAnimation(Theme.spring) { onSave(nil) }
                    dismiss()
                }, cancel: { confirmingDelete = false })
            }
        }
        .presentationDetents([.height(onNote == nil ? height : height + 70)])
        .onAppear {
            noteText = note ?? ""
            field = .weight
        }
    }

    /// A tile with a small label over the number; tapping anywhere in it focuses the number.
    private func box(label: String, focus: Field, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(label)
                .font(.footnote.weight(.bold))
                .textCase(.uppercase)
                .accessibilityHidden(true)
            content()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .background(Theme.tile, in: Theme.squircleSmall)
        .contentShape(Theme.squircleSmall)
        .onTapGesture { field = focus }
    }

    private func save() {
        var set = original
        if useMax {
            set.weight = .max
        } else if let w = NumberField.typedWeight(weight), w != nil || allowsBodyweight {
            set.weight = w
        }
        if let r = NumberField.typedReps(reps) { set.reps = r }
        if set != original {
            withAnimation(Theme.spring) { onSave(set) }
        }
        if let onNote, cleanNote(noteText) != cleanNote(note ?? "") { onNote(noteText) }
        dismiss()
    }
}

// MARK: - Note

/// One note for the workout, kept in the log as a "Note: ..." line.
struct NoteSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            TextEditor(text: $text)
                .font(.body)
                .focused($focused)
                .scrollContentBackground(.hidden)
                .padding(12)
                .background(Theme.tile, in: Theme.squircle)
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
                .navigationTitle("Note")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done", systemImage: "checkmark") {
                            withAnimation(Theme.spring) { model.saveNote(text) }
                            dismiss()
                        }
                    }
                }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .presentationSizing(.form)
        .onAppear {
            text = model.note ?? ""
            focused = true
        }
    }
}

/// A note on one exercise or one set, kept in brackets on its line in the log. Empty removes it.
struct TextNoteSheet: View {
    let title: String
    let initial: String
    let onSave: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            TextField("Note", text: $text, axis: .vertical)
                .font(.body)
                .lineLimit(3...8)
                .focused($focused)
                .padding(16)
                .background(Theme.tile, in: Theme.squircle)
                .padding(.horizontal, 20)
                .frame(maxHeight: .infinity, alignment: .top)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", systemImage: "xmark") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done", systemImage: "checkmark") {
                            if text != initial { onSave(text) }
                            dismiss()
                        }
                    }
                }
        }
        .presentationDetents([.medium])
        .presentationSizing(.form)
        .onAppear {
            text = initial
            focused = true
        }
    }
}

/// "Delete Bench?": the app's own question, not a system alert. Yes is the solid button at the bottom, in thumb
/// reach; Cancel and a swipe down leave everything as it was.
struct DeleteExerciseSheet: View {
    let name: String
    let sets: Int
    let onConfirm: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: Theme.group) {
            Image(systemName: "trash")
                .font(.title2.weight(.semibold))
                .frame(width: 56, height: 56)
                .background(Theme.tile, in: Circle())
                .padding(.top, 24)
                .accessibilityHidden(true)
            Text("Delete \(name)?")
                .font(.title2.bold())
                .fontDesign(.rounded)
                .multilineTextAlignment(.center)
            Text(sets == 0 ? "It comes off today's workout."
                 : "\(Format.setCount(sets)) from today will be deleted.")
                .font(.body)
                .multilineTextAlignment(.center)
            Spacer(minLength: Theme.group)
            GlassEffectContainer(spacing: Theme.group) {
                VStack(spacing: Theme.group) {
                    Button("Yes, delete") {
                        onConfirm()
                        dismiss()
                    }
                    .buttonStyle(.primary)
                    Button("Cancel") { dismiss() }
                        .buttonStyle(.glassCapsule)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
        .presentationDetents([.height(340)])
        .presentationDragIndicator(.visible)
    }
}

/// What the workout title opens. Every row says what it does.
private struct WorkoutOptionsSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Binding var renaming: Bool
    @Binding var newDay: String
    @Binding var namingSession: Bool
    @Binding var sessionName: String
    @Binding var showSettings: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Effort", selection: Binding(
                        get: { model.todayEffort },
                        set: { model.changeEffort($0) }
                    )) {
                        ForEach(Effort.allCases, id: \.self) { effort in
                            Text(effort.title).tag(effort)
                        }
                    }
                    .pickerStyle(.menu)
                    Text("Full uses your normal weights. Maintain holds them. Light drops them.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Toggle(isOn: Binding(
                        get: { model.apartment },
                        set: { model.setApartment($0) }
                    )) {
                        labeled("Apartment gym", "A smaller room, with the exercises that fit in it")
                    }
                    Toggle(isOn: Binding(
                        get: { model.prefs.restTimer },
                        set: { on in
                            if on { RestNotifications.requestPermission() }
                            model.setRestTimer(on)
                        }
                    )) {
                        labeled("Rest timer", "Starts when you log a set, and buzzes when it ends")
                    }
                } header: {
                    Text("This workout")
                }

                Section {
                    Button {
                        newDay = model.today.day ?? ""
                        dismiss()
                        renaming = true
                    } label: {
                        labeled("Rename workout", "The name at the top, such as Push or Legs")
                    }
                    Button {
                        sessionName = ""
                        dismiss()
                        namingSession = true
                    } label: {
                        labeled("Start another session today", "Keeps this workout and starts a separate one")
                    }
                } header: {
                    Text("Change the day")
                }

                Section {
                    Button {
                        dismiss()
                        showSettings = true
                    } label: {
                        labeled("Settings", "Units, import, warm-ups, and the rest length")
                    }
                }
            }
            .navigationTitle(model.today.day ?? "Workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func labeled(_ title: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .foregroundStyle(Theme.text)
            Text(subtitle)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 2)
    }
}

/// The exercise chart, drawn by the root above the tab bar. A card inside the workout's own
/// navigation stack never appeared, even as a plain overlay.
struct WorkoutProgressCard: View {
    let name: String
    let onClose: () -> Void
    @EnvironmentObject private var model: AppModel

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                Color.black.opacity(0.55)
                    .ignoresSafeArea()
                    .onTapGesture { onClose() }
                    .accessibilityLabel("Close")
                    .accessibilityAddTraits(.isButton)
                VStack(spacing: 0) {
                    HStack {
                        Spacer(minLength: 0)
                        Button(action: onClose) {
                            Image(systemName: "xmark")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(.secondary)
                                .frame(width: Theme.tap, height: Theme.tap)
                                .background(Theme.tile, in: Circle())
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Close progress")
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    let key = exerciseKey(name, model.settings.aliases)
                    NavigationStack {
                        ExerciseDetail(
                            key: key,
                            name: name,
                            points: progressPoints(model.doc, model.settings, key, model.now),
                            recent: recentSessions(model.doc, model.settings, key, model.now, limit: 10),
                            reps: repsPoints(model.doc, model.settings, key, model.now),
                            firstDate: entryDates(model.doc, model.now).first
                        )
                        .toolbar(.hidden, for: .navigationBar)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: min(680, geo.size.height * 0.88))
                .background(Theme.background, in: RoundedRectangle(cornerRadius: 36, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 36, style: .continuous)
                        .strokeBorder(Color.secondary.opacity(0.25), lineWidth: 1)
                }
                .clipShape(RoundedRectangle(cornerRadius: 36, style: .continuous))
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
            }
        }
        .ignoresSafeArea()
    }
}
