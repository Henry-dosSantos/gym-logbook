import DossierCore
import SwiftUI

/// One card over the workout. A single cover, so SwiftUI is never asked to present several at once.
private enum WorkoutCover: Identifiable {
    case settings, options, picker, rest, note, rename, session, finish
    case edit(SetEdit)
    case wheel(WheelTarget)
    case deleteExercise(ExerciseRef)
    case writeNote(NoteTarget)

    var id: String {
        switch self {
        case .settings: return "settings"
        case .options: return "options"
        case .picker: return "picker"
        case .rest: return "rest"
        case .note: return "note"
        case .rename: return "rename"
        case .session: return "session"
        case .finish: return "finish"
        case .edit(let edit): return "edit-\(edit.id)"
        case .wheel(let target): return "wheel-\(target.id)"
        case .deleteExercise(let ref): return "delete-\(ref.id)"
        case .writeNote(let target): return "write-\(target.id)"
        }
    }

    var tall: Bool {
        switch self {
        case .settings, .options, .picker, .rest: return true
        default: return false
        }
    }
}

/// The workout: one exercise at a time, the next set already filled in. Most sets are one tap on Log set.
/// Once you have done as many sets as last time, the big button turns into the next exercise.
struct WorkoutView: View {
    @EnvironmentObject private var model: AppModel
    /// Finish was tapped: the root shows the summary (this view goes away once the workout is finished).
    let onFinish: () -> Void

    /// The one card over this workout.
    @State private var cover: WorkoutCover?
    @State private var newDay = ""
    @State private var sessionName = ""
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var scrollPosition = ScrollPosition()
    /// The warm-up sheet: logging a new warm-up or editing one already logged.
    @State private var warmupSheet: WarmupEditor?
    /// The warm-up row whose Delete is showing (one at a time).
    @State private var openWarmup: Int?
    /// The warm-up just deleted, for Undo.
    @State private var deletedWarmup: DeletedWarmup?
    /// Where a hold-and-drag on the weight or reps started.
    @State private var weightDragStart: Double = 0
    @State private var repsDragStart = 8
    /// Which way the name last moved, so the slide comes from that side.
    @State private var pageForward = true
    @Environment(AppRoute.self) private var route
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Namespace for the primary workout controls.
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
            .sheet(item: $warmupSheet) { sheet in
                switch sheet {
                case let .new(name):
                    WarmupSheet(name: name, draft: model.draft, unit: model.liftUnit,
                                scale: model.scale(for: name), bodyweight: model.bodyweightOK,
                                rest: model.prefs.warmupSeconds)
                case let .edit(name, index, set):
                    WarmupSheet(name: name, draft: set, unit: model.unit(name),
                                scale: model.scale(for: name), bodyweight: model.bodyweightOK,
                                rest: model.prefs.warmupSeconds, editing: index)
                }
            }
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
                    cover = .options
                } label: {
                    Text(titleText)
                        .font(.headline)
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                }
                .accessibilityLabel("Workout options")
                .accessibilityHint("Opens the list of changes for this workout")
            }
            // iPhone has Today in the tab bar; iPad's Today shows either Home or this screen.
            if !AppRoute.usesWorkoutTab {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Home", systemImage: "house") {
                        withAnimation(Theme.spring) { model.leaveWorkout() }
                    }
                }
            }
            if model.prefs.restTimer, model.restEnds != nil {
                ToolbarItem(placement: .topBarLeading) { restCapsule }
            }
            ToolbarItem(placement: .topBarTrailing) {
                // Icon only, so a long day title keeps its room.
                Button { cover = .note } label: {
                    Label("Note", systemImage: model.note == nil ? "square.and.pencil" : "pencil.line")
                        .labelStyle(.iconOnly)
                }
                .accessibilityLabel(model.note == nil ? "Add note" : "Edit note")
            }
            // Its own glass, apart from Note, so the two never read as one control.
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    if finishNeedsConfirm { cover = .finish } else { finish() }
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
        .cardCover(item: $cover, tall: cover?.tall ?? false) { item in
            coverBody(item)
        }
        .sensoryFeedback(trigger: model.today.setCount) { old, new in
            new > old ? SensoryFeedback.success : SensoryFeedback.impact(weight: .light)
        }
        // A light tick at 3, 2, 1 and a success when the rest is over.
        .sensoryFeedback(.impact(weight: .light), trigger: model.restRemaining) { old, new in
            (1...3).contains(new) && new < old
        }
        .sensoryFeedback(.success, trigger: model.restFinished)
        .sensoryFeedback(.warning, trigger: cover?.id) { _, new in new == "finish" }
        // A gentle tap when the "Tough day?" banner springs in.
        .sensoryFeedback(.impact(weight: .light), trigger: model.showLightPrompt) { _, new in new }
    }

    // MARK: Layouts

    /// Compact width, portrait: the name, then the weight and reps with Log set toward the middle,
    /// and the sets below that.
    private var oneColumn: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.group) {
                pager
                if let name = model.current, cardioSpec(name) != nil {
                    cardioLogger(name)
                        .id(name)
                } else if model.current != nil {
                    tiles
                    lastTime
                    bottomArea
                }
                if model.current != nil { todaysSets }
                doneToday
                noteCard
                addExercise
            }
            .padding(.horizontal, screen.margin)
            .padding(.top, 4)
            .padding(.bottom, Theme.group)
        }
        .scrollPosition($scrollPosition)
        .onChange(of: model.current) { _, _ in
            withAnimation(reduceMotion ? nil : Theme.snappy) { scrollPosition.scrollTo(edge: .top) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .repeatTab)) { event in
            guard event.object as? String == AppTab.workout.rawValue else { return }
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.32)) { scrollPosition.scrollTo(edge: .top) }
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
                        if let name = model.current, cardioSpec(name) != nil {
                            cardioLogger(name)
                                .id(name)
                        } else if model.current != nil {
                            tiles
                            lastTime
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
                            if model.current.flatMap(cardioSpec) == nil { bottomArea }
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
                                if let set = item.set, let weight = Format.weight(model.scale(for: item.name).set(set), units: model.unit(item.name)) {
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
            cover = .picker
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
                cover = .note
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

    @ViewBuilder
    private func coverBody(_ item: WorkoutCover) -> some View {
        switch item {
        case .settings:
            SettingsScreen().environmentObject(model)
        case .options:
            WorkoutOptionsSheet(cover: $cover, newDay: $newDay, sessionName: $sessionName)
                .environmentObject(model)
        case .picker:
            ExercisePicker().environmentObject(model)
        case .edit(let edit):
            SetEditSheet(index: edit.index, original: model.displaySet(edit.set), allowsBodyweight: model.bodyweightOK, displayUnit: model.liftUnit,
                         note: model.currentExercise?.setNote(edit.index),
                         onNote: { model.setSetNote(at: edit.index, $0) }) { set in
                var revised = set
                if let set {
                    revised?.weight = set.weight == model.displayWeight(edit.set.weight) ? edit.set.weight : model.logWeight(set.weight)
                }
                model.editSet(at: edit.index, to: revised)
            }
            .environmentObject(model)
        case .wheel(let target):
            Group {
                switch target {
                case .weight: WeightEntrySheet()
                case .weightThenLog: WeightEntrySheet(logAfter: true)

                case .reps: RepsEntrySheet()
                }
            }
            .environmentObject(model)
        case .rest:
            RestTimerSheet().environmentObject(model)
        case .note:
            NoteSheet().environmentObject(model)
        case .deleteExercise(let ref):
            DeleteExerciseSheet(name: ref.name, sets: ref.sets) {
                withAnimation(Theme.spring) { model.deleteExercise(ref.name) }
            }
        case .writeNote(let target):
            TextNoteSheet(title: target.title, initial: target.initial) { text in
                withAnimation(Theme.spring) {
                    switch target {
                    case let .exercise(name, _): model.setExerciseNote(name, text)
                    case let .set(index, _): model.setSetNote(at: index, text)
                    }
                }
            }
        case .rename:
            PromptCard(title: "Rename day", placeholder: "Name", text: $newDay, actionTitle: "Save", action: {
                let day = newDay.trimmingCharacters(in: .whitespaces)
                if !day.isEmpty { model.rename(day) }
                cover = nil
            }, cancel: { cover = nil })
        case .session:
            PromptCard(title: "Add another workout today", message: "A separate workout, same day.",
                       placeholder: "Abs, Arms, Cardio\u{2026}", text: $sessionName, actionTitle: "Start", action: {
                let day = sessionName.trimmingCharacters(in: .whitespaces)
                if !day.isEmpty { withAnimation(Theme.spring) { model.startSession(day) } }
                sessionName = ""
                cover = nil
            }, cancel: { sessionName = ""; cover = nil })
        case .finish:
            ConfirmCard(title: "Finish this workout?", message: finishMessage, confirmTitle: "Finish workout",
                        confirm: { cover = nil; finish() },
                        cancel: { cover = nil })
        }
    }

    private func finish() {
        if model.finish() { onFinish() }
    }

    /// Asked only when it looks like a slip: nothing logged today, or the exercise on screen is part-way through.
    private var finishNeedsConfirm: Bool {
        let hasCardio = model.currentEntry.map { !model.cardio(on: $0).isEmpty } ?? false
        return (model.today.setCount == 0 && !hasCardio) || (1..<max(model.target, 1)).contains(model.currentSets.count)
    }

    private var finishMessage: String {
        if model.today.setCount == 0 { return model.visibleLifts.isEmpty ? "Nothing is logged yet." : "Only warm-ups are logged." }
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
            cover = .rest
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

    private func cardioLogger(_ name: String) -> some View {
        let logged = model.todayCardio.filter { model.key($0.name) == model.key(name) }
        return VStack(spacing: 12) {
            if let last = logged.last {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Label(logged.count == 1 ? "Logged" : "\(logged.count) logged", systemImage: "checkmark.circle.fill")
                            .font(.headline)
                        Text(last.summary).font(.subheadline)
                    }
                    Spacer()
                    Button("Undo") { model.undoCardio(named: name) }
                        .buttonStyle(.glassCapsule)
                        .accessibilityLabel("Undo last cardio")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            CardioForm(name: name, units: model.prefs.units, picksType: false, logged: !logged.isEmpty) {
                model.logCardio($0)
            }
        }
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
    /// Taps share the same band with swipes.
    private var pageSwipe: some Gesture {
        DragGesture(minimumDistance: 24, coordinateSpace: .local)
            .onEnded { value in
                // A touch the tab pager claimed is never also an exercise swipe.
                guard !PageGesture.ownsRecentTouch,
                      let forward = horizontalPage(dx: value.translation.width, dy: value.translation.height) else { return }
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
                        .fixedSize(horizontal: false, vertical: true)
                        // Only the visible name owns touches (at least 44 pt tall and 88 pt wide). The empty
                        // space to its right belongs to the tab pager, so a swipe there changes tabs.
                        .frame(minWidth: Theme.tap * 2, minHeight: Theme.tap, alignment: .leading)
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                        .onTapGesture { cover = .picker }
                        .simultaneousGesture(pageSwipe)
                        .reservesHorizontalDrag()
                        .id(name)
                        .transition(reduceMotion ? .opacity : .push(from: pageForward ? .trailing : .leading))
                        .accessibilityAddTraits([.isHeader, .isButton])
                        .accessibilityHint("Tap to change exercise or swipe for the next or previous exercise")
                        .accessibilityAdjustableAction { direction in
                            switch direction {
                            case .increment: turnPage(forward: true)
                            case .decrement: turnPage(forward: false)
                            default: break
                            }
                        }
                    Spacer(minLength: 0)
                } else {
                    Button {
                        cover = .picker
                    } label: {
                        Text("Choose exercise")
                            .font(.largeTitle.bold())
                            .fontDesign(.rounded)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                }

                if let name = model.current, cardioSpec(name) == nil {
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
                        cover = .deleteExercise(ExerciseRef(name: name, sets: model.currentSets.count))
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
        pageForward = forward
        withAnimation(reduceMotion ? nil : Theme.spring) { model.pageWorkout(forward: forward) }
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
        let number = model.currentSets.count + 1
        let last = model.last
        let previous = last.flatMap { number <= $0.sets.count ? shortSet($0.sets[number - 1]) : nil }
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) :
            AnyLayout(HStackLayout(alignment: .top, spacing: 8))
        layout {
            comparison("Last time, set \(number)", previous ?? "—")
            comparison("This time, set \(number)", model.needsWeight ? "\(model.draft.reps) reps" : shortSet(model.draft))
        }
        .foregroundStyle(Theme.text)
        .monospacedDigit()
    }

    private func comparison(_ label: String, _ value: String) -> some View {
        VStack(spacing: 3) {
            Text(label + ":").font(.subheadline.weight(.medium))
            Text(value).font(.headline)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    /// "275 × 3", or "12 reps" with no weight.
    private func shortSet(_ set: SetInput) -> String {
        let times = " \u{00D7} "
        switch model.displayWeight(set.weight) {
        case let .number(n): return "\(jsNumber(n))\(times)\(set.reps)"
        case .max: return "Max\(times)\(set.reps)"
        case nil: return set.reps == 1 ? "1 rep" : "\(set.reps) reps"
        }
    }

    // MARK: Numbers

    /// Both tiles at the height their contents need: no stretching to fill the screen.
    private var tiles: some View {
        HStack(spacing: Theme.group) {
            ValueTile(
                label: model.liftUnit,
                // A lift with no weight yet shows a dash, not a "0" that reads like a real value.
                value: model.needsWeight ? "\u{2013}" : Format.weight(model.displayWeight(model.draft.weight)),
                numeric: model.displayWeight(model.draft.weight)?.value ?? 0,
                labelAction: model.currentSupportsEach ? { withAnimation(Theme.quick) { model.togglePair() } } : nil,
                tap: { cover = .wheel(.weight) },
                minus: { withAnimation(Theme.quick) { model.weightDown() } },
                plus: { withAnimation(Theme.quick) { model.weightUp() } },
                noun: "weight",
                spoken: spokenWeight,
                tapHint: "Type the weight",
                switchTitle: model.currentSupportsEach ? (model.draft.pair ? "Each" : "Total") : nil,
                unitAction: model.toggleLiftUnit,
                dragBegin: {
                    guard let start = model.dragWeightStart else { return false }
                    weightDragStart = start
                    return true
                },
                dragApply: { model.dragWeight(from: weightDragStart, steps: $0) }
            )
            ValueTile(
                label: "reps",
                value: "\(model.draft.reps)",
                numeric: Double(model.draft.reps),
                labelAction: nil,
                tap: { cover = .wheel(.reps) },
                minus: { withAnimation(Theme.quick) { model.repsDown() } },
                plus: { withAnimation(Theme.quick) { model.repsUp() } },
                noun: "reps",
                spoken: model.draft.reps == 1 ? "1 rep" : "\(model.draft.reps) reps",
                tapHint: "Type the reps",
                dragBegin: { repsDragStart = model.draft.reps; return true },
                dragApply: { model.dragReps(from: repsDragStart, steps: $0) }
            )
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// "135 lb", "60 lb each", "Max", "Bodyweight": the weight tile's value for VoiceOver.
    private var spokenWeight: String {
        switch model.displayWeight(model.draft.weight) {
        case nil: return model.bodyweightOK ? "Bodyweight" : "No weight yet"
        case .max: return "Max"
        case let .number(n): return "\(jsNumber(n)) \(model.liftUnit)\(model.draft.pair ? " each" : "")"
        }
    }

    // MARK: Sets so far

    @ViewBuilder
    private var todaysSets: some View {
        let sets = model.currentSets
        let warmups = warmupRows
        let undoable = deletedWarmup != nil && deletedWarmup?.name == model.current
        if !sets.isEmpty || !warmups.isEmpty || undoable, let name = model.current {
            let exercise = model.currentExercise
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Spacer(minLength: 0)
                    if !sets.isEmpty {
                        // A note on the exercise itself (sets get theirs from tapping the set).
                        Button {
                            cover = .writeNote(.exercise(name, exercise?.note))
                        } label: {
                            Image(systemName: exercise?.note == nil ? "square.and.pencil" : "pencil.line")
                        }
                        .buttonStyle(GlassCircleStyle())
                        .accessibilityLabel(exercise?.note == nil ? "Add a note to \(name)" : "Edit the note on \(name)")
                        Button {
                            model.undo()
                        } label: {
                            Label("Undo", systemImage: "arrow.uturn.backward")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Theme.text)
                                .padding(.horizontal, 14)
                                .frame(minHeight: Theme.tap)
                                .background(Theme.text.opacity(0.10), in: Capsule())
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Undo last set")
                    }
                }
                if let note = exercise?.note {
                    Button {
                        cover = .writeNote(.exercise(name, note))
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
                if !warmups.isEmpty || undoable { warmupRowsView(warmups) }
                SetRows(sets: sets.map(model.displaySet), units: model.liftUnit, notes: exercise?.setNotes ?? [], onTap: { i in
                    cover = .edit(SetEdit(index: i, set: sets[i]))
                }, highlightCurrent: true, recordIndex: model.recordIndex(entry: model.currentEntry, model.current ?? ""))
            }
            .padding(12)
            .foregroundStyle(Theme.text)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.tile, in: Theme.squircle)
        }
    }

    private var warmupRows: [(index: Int, set: SetInput)] {
        model.currentWarmups.enumerated().map { ($0.offset, $0.element) }
    }

    private func openWarmupSheet() {
        if let name = model.current { warmupSheet = .new(name) }
    }

    /// Tap a warm-up to edit it; swipe it left to delete (with Undo). Rows are identified by position in today's
    /// warm-ups of this exercise, so the right one changes even when several have the same weight and reps.
    private func warmupRowsView(_ rows: [(index: Int, set: SetInput)]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(rows, id: \.index) { row in
                let text = Format.set(model.displaySet(row.set), units: model.liftUnit)
                SwipeToDelete(id: row.index, open: $openWarmup, deleteLabel: "Delete warm-up", onTap: {
                    guard let name = model.current else { return }
                    warmupSheet = .edit(name, row.index, row.set)
                }, onDelete: {
                    deleteWarmup(row.index, row.set)
                }) {
                    HStack(spacing: 8) {
                        Text("Warm-up").font(.subheadline.bold())
                        Text(text)
                            .font(.subheadline)
                            .foregroundStyle(Theme.text)
                            .monospacedDigit()
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(Theme.text)
                    .frame(minHeight: 44)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Warm-up, \(text)")
                .accessibilityHint("Edit this warm-up. Swipe left to delete.")
                .contextMenu {
                    Button("Edit warm-up", systemImage: "pencil") {
                        if let name = model.current { warmupSheet = .edit(name, row.index, row.set) }
                    }
                    Button("Delete warm-up", systemImage: "trash", role: .destructive) {
                        deleteWarmup(row.index, row.set)
                    }
                }
                .transition(.opacity)
            }
            if let deleted = deletedWarmup, deleted.name == model.current {
                HStack {
                    Text("Warm-up deleted").font(.subheadline)
                    Spacer()
                    Button("Undo") { undoWarmupDelete() }
                        .font(.subheadline.weight(.semibold))
                        .frame(minWidth: Theme.tap, minHeight: Theme.tap)
                }
                .transition(.opacity)
                .accessibilityElement(children: .contain)
            }
        }
        .animation(reduceMotion ? nil : Theme.snappy, value: rows.map(\.index))
        .animation(reduceMotion ? nil : Theme.snappy, value: deletedWarmup?.id)
    }

    private func deleteWarmup(_ index: Int, _ set: SetInput) {
        guard let name = model.current else { return }
        model.deleteWarmup(index, of: name)
        let deleted = DeletedWarmup(name: name, index: index, set: set)
        deletedWarmup = deleted
        AccessibilityNotification.Announcement("Warm-up deleted. Undo is available.").post()
        // Undo stays for a few seconds, then the row goes quietly.
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
            if deletedWarmup?.id == deleted.id { deletedWarmup = nil }
        }
    }

    private func undoWarmupDelete() {
        guard let deleted = deletedWarmup else { return }
        deletedWarmup = nil
        model.restoreWarmup(deleted.set, of: deleted.name, at: deleted.index)
    }

    @ViewBuilder
    private var doneToday: some View {
        if model.workoutSteps.count > 1 {
            Text("Workout").font(.title3.bold()).padding(.top, 8)
            WorkoutList(onNote: { cover = .writeNote(.exercise($0, $1)) },
                        onDelete: { cover = .deleteExercise(ExerciseRef(name: $0, sets: $1)) }) { name in
                withAnimation(reduceMotion ? nil : Theme.snappy) {
                    if model.current.map(model.key) != model.key(name) { model.select(name) }
                    scrollPosition.scrollTo(edge: .top)
                }
            }
        }
    }

    // MARK: Actions

    @ViewBuilder
    private func secondaryAction(_ title: String, symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.text)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 8).padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(Theme.tile, in: Theme.squircleSmall)
            .contentShape(Theme.squircleSmall)
    }

    @ViewBuilder
    private var actions: some View {
        let nextName = model.workoutNextName
        VStack(spacing: Theme.group) {
            if model.current == nil {
                Button {
                    if nextName != nil {
                        withAnimation(Theme.spring) { model.goNext() }
                    } else {
                        cover = .picker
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
                    if model.needsWeight { cover = .wheel(.weightThenLog) } else { logSet() }
                }
                .buttonStyle(.glassCapsule)
                .glassEffectID("secondary", in: glass)
            } else {
                Button {
                    // A lift with no weight yet: ask for it, then log the set as soon as it is typed.
                    if model.needsWeight { cover = .wheel(.weightThenLog) } else { logSet() }
                } label: {
                    Text("Log set")
                }
                .buttonStyle(.primary)
                .glassEffectID("primary", in: glass)
                .contextMenu {
                    Button("Log as warm-up", systemImage: "flame") { openWarmupSheet() }
                }
                .accessibilityAction(named: "Log as warm-up") {
                    openWarmupSheet()
                }
                Button { openWarmupSheet() } label: {
                    secondaryAction("Warm-up", symbol: "flame")
                }
                .buttonStyle(.plain)
            }
        }
    }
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
    let tap: () -> Void
    let minus: () -> Void
    let plus: () -> Void
    /// "weight" or "reps", for the stepper labels: "Increase weight".
    var noun = "value"
    /// The value as VoiceOver says it ("135 lb"); the plain value when nil.
    var spoken: String?
    /// What tapping the number does, for VoiceOver.
    var tapHint = "Type the value"
    /// When set, the label is a Total / Each switch with this title.
    var switchTitle: String? = nil
    var unitAction: (() -> Void)? = nil
    /// Hold and drag the number: capture the start (false = not now), then show the value n steps from it.
    var dragBegin: (() -> Bool)? = nil
    var dragApply: ((Int) -> Void)? = nil

    /// The giant number: 80% of its 76 pt row (about 60 pt), scaled with Dynamic Type.
    @ScaledMetric(relativeTo: .largeTitle) private var numberSize: CGFloat = 96
    @ScaledMetric(relativeTo: .largeTitle) private var numberHeight: CGFloat = 76

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 5) {
                if let unitAction {
                    Button(action: unitAction) {
                        HStack(spacing: 4) {
                            Text(label)
                            Image(systemName: "arrow.left.arrow.right").font(.caption2.bold())
                        }
                        .padding(.horizontal, 9)
                        .frame(minWidth: 48, minHeight: Theme.tap)
                        .background(Theme.text.opacity(0.1), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Switch between pounds and kilograms")
                    .accessibilityValue(label)
                }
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
                } else if unitAction == nil {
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
                // Hold, then drag up or down to change it. The draft's own tick is the per-step haptic.
                .dragAdjust(enabled: dragBegin != nil, haptic: false,
                            begin: { dragBegin?() ?? false }, apply: { dragApply?($0) })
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
        // Tap: one step. Hold: repeat, faster the longer it's held (no haptic: the value already ticks).
        .holdToRepeat(haptic: false, action)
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
                NumberField(label: "Weight", text: $text, start: NumberField.weightText(model.displayWeight(model.draft.weight)),
                            size: 56, onSubmit: save)
                    .focused($focused)
                Text(model.draft.pair ? "\(model.liftUnit) each" : model.liftUnit)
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
            withAnimation(Theme.quick) { if weight != model.displayWeight(model.draft.weight) { model.draft.weight = model.logWeight(weight) } }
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
    var displayUnit: String? = nil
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
                    box(label: original.pair ? "\((displayUnit ?? model.prefs.units)) each" : (displayUnit ?? model.prefs.units), focus: .weight) {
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
                            message: Format.set(original, units: (displayUnit ?? model.prefs.units)),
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
    @Binding var cover: WorkoutCover?
    @Binding var newDay: String
    @Binding var sessionName: String

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(model.today.day ?? "Workout")
                    .font(.title2.bold())
                    .fontDesign(.rounded)
                Spacer()
                Button("Close") { cover = nil }
                    .font(.body.weight(.semibold))
                    .frame(minHeight: Theme.tap)
            }
            Text("Effort")
                .font(.footnote.weight(.bold))
                .foregroundStyle(Theme.mid)
            ForEach(Effort.allCases, id: \.self) { effort in
                Button {
                    model.changeEffort(effort)
                } label: {
                    HStack {
                        Text(effort.title).font(.body.weight(.semibold))
                        Spacer()
                        if model.todayEffort == effort {
                            Image(systemName: "checkmark").font(.body.weight(.bold))
                        }
                    }
                    .foregroundStyle(Theme.text)
                    .frame(maxWidth: .infinity, minHeight: Theme.tap, alignment: .leading)
                }
                .buttonStyle(.plain)
            }
            Text("Normal uses your usual weights. Steady holds them. Light drops them.")
                .font(.footnote)
                .foregroundStyle(Theme.mid)
            Toggle(isOn: Binding(get: { model.apartment }, set: { model.setApartment($0) })) {
                labeled("Apartment gym", "A smaller room, with the exercises that fit in it")
            }
            Toggle(isOn: Binding(get: { model.prefs.restTimer }, set: { on in
                if on { RestNotifications.requestPermission() }
                model.setRestTimer(on)
            })) {
                labeled("Rest timer", "Starts when you log a set, and buzzes when it ends")
            }
            Button {
                newDay = model.today.day ?? ""
                cover = .rename
            } label: { labeled("Rename workout", "The name at the top, such as Push or Legs") }
            .buttonStyle(.plain)
            Button {
                sessionName = ""
                cover = .session
            } label: { labeled("Add another workout today", "Keeps this one and starts a separate one") }
            .buttonStyle(.plain)
            Button {
                cover = .settings
            } label: { labeled("Settings", "Units, import, warm-ups, and the rest length") }
            .buttonStyle(.plain)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: 36, style: .continuous))
        .padding(.horizontal, 8)
        .padding(.bottom, 8)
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
            CardStage(onDismiss: onClose) {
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
                    Text(name)
                        .font(.title2.bold())
                        .fontDesign(.rounded)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20)
                    let key = exerciseKey(name, model.settings.aliases)
                    ExerciseDetail(
                        key: key,
                        name: name,
                        points: model.chart(for: key).points,
                        recent: model.chart(for: key).history,
                        reps: model.chart(for: key).reps,
                        firstDate: model.chart(for: key).firstDate,
                        showsCombine: false
                    )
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
    }
}

extension Color {
    static let warmWell = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 49/255, green: 49/255, blue: 52/255, alpha: 1)
            : UIColor(red: 241/255, green: 241/255, blue: 245/255, alpha: 1)
    })
}

private struct WarmupSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var type
    let name: String
    let original: SetInput
    let unit: String
    let scale: WeightScale
    let bodyweight: Bool
    @State private var weight: String
    @State private var reps: String
    @State private var seconds: Int
    @State private var saved = false
    @State private var invalid = false
    @State private var invalidRest = false
    private enum Field { case weight, reps }
    @FocusState private var editingNumber: Field?
    @State private var weightSelection: TextSelection?
    @State private var repsSelection: TextSelection?

    /// The position of the warm-up being edited, or nil when logging a new one.
    let editing: Int?

    init(name: String, draft: SetInput, unit: String, scale: WeightScale, bodyweight: Bool, rest: Int,
         editing: Int? = nil) {
        self.editing = editing
        self.name = name
        original = draft
        self.unit = unit
        self.scale = scale
        self.bodyweight = bodyweight
        _weight = State(initialValue: draft.weight == nil && !bodyweight ? "" : NumberField.weightText(scale.weight(draft.weight)))
        _reps = State(initialValue: String(draft.reps))
        _seconds = State(initialValue: rest)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Label(editing == nil ? "Warm-up" : "Edit warm-up", systemImage: "flame").font(.title2.bold())
                        Text(name).font(.subheadline)
                    }
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.headline).frame(width: 44, height: 44)
                            .background(Color.warmWell, in: Circle())
                    }.accessibilityLabel(editing == nil ? "Cancel warm-up" : "Close without saving")
                }.padding(.bottom, 12)
                let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
                layout {
                    tile(unit + (original.pair ? " each" : ""), $weight, true)
                    tile("REPS", $reps, false)
                }
                // Editing a logged warm-up never touches the rest timer or its setting.
                if editing == nil {
                    WarmupDuration(seconds: $seconds, invalid: $invalidRest).frame(minHeight: 68)
                }
                if invalid { Text("Check the weight and reps.").font(.subheadline.bold()) }
            }.padding(.horizontal, 15).padding(.top, 16)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button(action: save) {
                Text(editing == nil ? "Log warm-up" : "Save changes").font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .foregroundStyle(Theme.onText).background(Theme.text, in: RoundedRectangle(cornerRadius: 20))
            }.disabled(saved || invalidRest).padding(.horizontal, 15).padding(.bottom, 8)
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.text)
        .presentationBackground(scheme == .dark ? Color(red: 32/255, green: 32/255, blue: 34/255) : Color.white)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { editingNumber = nil }
            }
        }
        .onChange(of: weight) { invalid = false }
        .onChange(of: reps) { invalid = false }
        .onChange(of: editingNumber) { _, field in
            if field == .weight { weightSelection = TextSelection(range: weight.startIndex..<weight.endIndex) }
            if field == .reps { repsSelection = TextSelection(range: reps.startIndex..<reps.endIndex) }
        }
        .presentationCornerRadius(30)
        .presentationDetents(type.isAccessibilitySize ? [.large] : [.height(editing == nil ? 362 : 294), .large])
    }

    private func tile(_ label: String, _ value: Binding<String>, _ load: Bool) -> some View {
        VStack(spacing: 4) {
            Text(label).font(.footnote.bold())
            let field: Field = load ? .weight : .reps
            TextField("–", text: value, selection: load ? $weightSelection : $repsSelection)
                .keyboardType(load ? .decimalPad : .numberPad)
                .focused($editingNumber, equals: field)
                .font(Theme.number(44)).minimumScaleFactor(0.45).multilineTextAlignment(.center)
                .frame(minHeight: 55).accessibilityLabel(load ? "Weight in \(label)" : "Reps")
                // Until it is being typed in, the number is a tap-to-type, hold-and-drag-to-adjust surface.
                .allowsHitTesting(editingNumber == field)
                .overlay {
                    if editingNumber != field {
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture { editingNumber = field }
                            .dragAdjust(begin: { beginDrag(load) }, apply: { dragTo(load, $0) })
                            .accessibilityHidden(true)
                    }
                }
            HStack(spacing: 7) {
                ForEach([-1, 1], id: \.self) { sign in
                    Button { bump(load, sign) } label: {
                        Image(systemName: sign < 0 ? "minus" : "plus").font(.title3)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(Theme.text.opacity(0.1), in: RoundedRectangle(cornerRadius: 18))
                    }
                    .holdToRepeat { bump(load, sign) }
                    .accessibilityLabel((sign < 0 ? "Decrease " : "Increase ") + (load ? "weight" : "reps"))
                }
            }
        }
        .padding(8)
        .background(Color.warmWell, in: RoundedRectangle(cornerRadius: 21))
    }

    @State private var dragStart: Double = 0

    private func beginDrag(_ load: Bool) -> Bool {
        if load {
            guard weight != "Max" else { return false }
            dragStart = Double(weight.replacingOccurrences(of: ",", with: ".")) ?? 0
        } else {
            dragStart = Double(Int(reps) ?? 1)
        }
        return true
    }

    private func dragTo(_ load: Bool, _ steps: Int) {
        if load {
            let value = dragAdjustedValue(start: dragStart, steps: steps, increment: unit == "kg" ? 2.5 : 5,
                                          lower: 0, upper: 2000)
            weight = jsNumber(value)
        } else {
            reps = String(Int(dragAdjustedValue(start: dragStart, steps: steps, increment: 1, lower: 1, upper: 100)))
        }
    }

    /// One step of a warm-up value: the exercise's unit step for weight (5 lb, 2.5 kg), one rep.
    /// A typed off-step weight snaps to the step grid, like the workout's own buttons.
    private func bump(_ load: Bool, _ sign: Int) {
        editingNumber = nil
        if load {
            let step = unit == "kg" ? 2.5 : 5
            let n = Double(weight.replacingOccurrences(of: ",", with: ".")) ?? 0
            let next = dragAdjustedValue(start: n, steps: sign, increment: step, lower: 0, upper: 2000)
            weight = jsNumber(next)
        } else {
            reps = String(max(1, min(100, (Int(reps) ?? 0) + sign)))
        }
    }

    private func save() {
        guard !saved else { return }
        let number = Double(weight.replacingOccurrences(of: ",", with: "."))
        let entered: Weight?? = weight == "Max" ? .some(.max) : NumberField.typedWeight(weight)
        guard !invalidRest, (number ?? 0) <= 2000, let load = entered, load != nil || bodyweight,
              let count = NumberField.typedReps(reps) else {
            invalid = true
            return
        }
        let set = SetInput(weight: scale.input(load, original: original.weight), pair: load != nil && original.pair, reps: count)
        if let editing {
            saved = model.editWarmup(editing, of: name, to: set)
        } else {
            saved = model.logWarmup(set, for: name, seconds: seconds)
        }
        if saved { dismiss() }
    }
}

/// What the warm-up sheet is for. Editing names the warm-up by its position among today's warm-ups of `name`.
enum WarmupEditor: Identifiable {
    case new(String)
    case edit(String, Int, SetInput)

    var id: String {
        switch self {
        case let .new(name): return "new-\(name)"
        case let .edit(name, index, _): return "edit-\(name)-\(index)"
        }
    }
}

/// A deleted warm-up, kept for Undo.
struct DeletedWarmup: Equatable {
    let id = UUID()
    let name: String
    let index: Int
    let set: SetInput
}
