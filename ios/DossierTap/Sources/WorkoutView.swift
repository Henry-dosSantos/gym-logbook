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
    @State private var restSheet = false
    @State private var noteSheet = false
    @State private var showSettings = false
    /// The warm-ups under the exercise's sets: hidden until expanded.
    @State private var showWarmups = false
    /// A warm-up set tapped, waiting for the delete confirm.
    @State private var deletingWarmup: Int?
    /// Finish was tapped while the exercise on screen is part-way through: asked once before finishing.
    @State private var confirmingFinish = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
            // The rest timer is on by default: ask for the notification it ends with (iOS asks only once).
            .onAppear { if model.prefs.restTimer { RestNotifications.requestPermission() } }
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
        .safeAreaInset(edge: .bottom) {
            // Two columns keep the action area at the bottom of the right-hand column.
            if !screen.columns {
                bottomArea
                    .padding(.horizontal, screen.margin)
                    .padding(.bottom, 8)
            }
        }
        .navigationTitle(titleText)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarTitleMenu { dayMenu }
        .toolbar {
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
        .confirmationDialog(finishTitle, isPresented: $confirmingFinish, titleVisibility: .visible) {
            Button("Finish workout") { finish() }
            Button("Keep going", role: .cancel) {}
        } message: {
            Text(finishMessage)
        }
        .sheet(isPresented: $showSettings) {
            SettingsScreen()
                .environmentObject(model)
        }
        .fullScreenCover(isPresented: $picking) {
            ExercisePicker()
                .environmentObject(model)
        }
        .sheet(item: $editing) { edit in
            SetEditSheet(index: edit.index, original: edit.set, allowsBodyweight: model.bodyweightOK) { set in
                model.editSet(at: edit.index, to: set)
            }
            .environmentObject(model)
        }
        .sheet(item: $wheel) { target in
            Group {
                switch target {
                case .weight: WeightEntrySheet()
                case .weightThenLog: WeightEntrySheet(logAfter: true)
                case .reps: RepsEntrySheet()
                }
            }
            .environmentObject(model)
        }
        .sheet(isPresented: $restSheet) {
            RestTimerSheet()
                .environmentObject(model)
        }
        .sheet(isPresented: $noteSheet) {
            NoteSheet()
                .environmentObject(model)
        }
        .alert("Rename day", isPresented: $renaming) {
            TextField("Name", text: $newDay)
            Button("Save") {
                let day = newDay.trimmingCharacters(in: .whitespaces)
                if !day.isEmpty { model.rename(day) }
            }
            Button("Cancel", role: .cancel) {}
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
        .sensoryFeedback(.impact(weight: .light), trigger: picking) { _, new in new }
        .sensoryFeedback(.impact(weight: .light), trigger: wheel) { _, new in new != nil }
        .sensoryFeedback(.impact(weight: .light), trigger: noteSheet) { _, new in new }
        .sensoryFeedback(.warning, trigger: confirmingFinish) { _, new in new }
        // A gentle tap when the "Tough day?" banner springs in.
        .sensoryFeedback(.impact(weight: .light), trigger: model.showLightPrompt) { _, new in new }
    }

    // MARK: Layouts

    /// Compact width, portrait: header, last time, the tiles at their own height, the sets. Scrolls when it does
    /// not fit.
    private var oneColumn: some View {
        FillOrScroll { _ in
            VStack(alignment: .leading, spacing: Theme.section) {
                header
                if model.current != nil {
                    lastTime
                    tiles
                    todaysSets
                }
                doneToday
                noteCard
                addExercise
            }
            .padding(.horizontal, screen.margin)
            .padding(.top, 8)
            .padding(.bottom, Theme.section)
        }
    }

    /// Wide or short: the exercise, last time and the large tiles on the left; the sets, today's list, the
    /// note, the Tough day banner and the action area on the right, the buttons at its bottom.
    private var twoColumns: some View {
        GeometryReader { geo in
            HStack(alignment: .top, spacing: Theme.group) {
                FillOrScroll { _ in
                    VStack(alignment: .leading, spacing: Theme.section) {
                        header
                        if model.current != nil {
                            lastTime
                            tiles
                        }
                    }
                    .padding(.leading, screen.margin)
                    .padding(.top, 8)
                    .padding(.bottom, Theme.group)
                }
                .frame(width: (geo.size.width - Theme.group) * 0.56)

                VStack(spacing: Theme.group) {
                    FillOrScroll { fill in
                        VStack(alignment: .leading, spacing: Theme.section) {
                            todaysSets
                            doneToday
                            noteCard
                            addExercise
                            if !model.upNextPlan.isEmpty {
                                upNextCard(fill: fill)
                            }
                        }
                        .padding(.top, 8)
                    }
                    .frame(maxHeight: .infinity)
                    bottomArea
                        .padding(.bottom, 8)
                }
                .padding(.trailing, screen.margin)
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

    private var finishTitle: String { "Finish \(model.today.day ?? "workout")?" }

    private var finishMessage: String {
        if model.today.setCount == 0 { return "Nothing is logged yet today." }
        let name = model.current ?? "This exercise"
        return "\(name) has \(model.currentSets.count) of \(model.target) sets."
    }

    /// Tap the title: effort, Apartment, rest timer, rename, settings.
    @ViewBuilder
    private var dayMenu: some View {
        ForEach(Effort.allCases, id: \.self) { effort in
            Button {
                withAnimation(Theme.spring) { model.changeEffort(effort) }
            } label: {
                if model.todayEffort == effort {
                    Label(effort.title, systemImage: "checkmark")
                } else {
                    Text(effort.title)
                }
            }
        }
        Divider()
        Button {
            withAnimation(Theme.spring) { model.setApartment(!model.apartment) }
        } label: {
            if model.apartment {
                Label("Apartment", systemImage: "checkmark")
            } else {
                Text("Apartment")
            }
        }
        Button {
            withAnimation(Theme.spring) { model.setRestTimer(!model.prefs.restTimer) }
            if !model.prefs.restTimer { return }
            RestNotifications.requestPermission()
        } label: {
            if model.prefs.restTimer {
                Label("Rest timer", systemImage: "checkmark")
            } else {
                Text("Rest timer")
            }
        }
        Button("Rename day", systemImage: "pencil") {
            newDay = model.today.day ?? ""
            renaming = true
        }
        Divider()
        Button("Settings", systemImage: "gearshape") { showSettings = true }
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

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                picking = true
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(model.current ?? "Choose exercise")
                        .font(.largeTitle.bold())
                        .fontDesign(.rounded)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                        .minimumScaleFactor(0.6)
                    Image(systemName: "chevron.down")
                        .font(.headline)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.fluid)
            .id(model.current)
            .transition(reduceMotion ? .opacity : .push(from: .trailing))
            .accessibilityHint("Choose another exercise")

            if model.current != nil {
                Text(setLine)
                    .font(.headline)
                    .contentTransition(.numericText(value: Double(model.currentSets.count)))
                    .animation(Theme.spring, value: model.currentSets.count)
            }
        }
    }

    /// "Set 2 of 3", or "3 sets done" once there are as many as last time.
    private var setLine: String {
        if model.currentDone { return "\(Format.setCount(model.currentSets.count)) done" }
        return "Set \(model.currentSets.count + 1) of \(model.target)"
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
            HStack(spacing: 8) {
                Image(systemName: "clock.arrow.circlepath")
                    .accessibilityHidden(true)
                Text("Last time \(text)")
                    .monospacedDigit()
            }
            .font(.subheadline.weight(.semibold))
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
                labelAction: { withAnimation(Theme.quick) { model.togglePair() } },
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
        let warmups = model.currentWarmups
        if !sets.isEmpty || !warmups.isEmpty {
            VStack(alignment: .leading, spacing: Theme.group) {
                HStack {
                    Text("Sets").font(.headline)
                    Spacer()
                    if !sets.isEmpty {
                        Button {
                            withAnimation(Theme.spring) { model.undo() }
                        } label: {
                            Image(systemName: "arrow.uturn.backward")
                        }
                        .buttonStyle(GlassCircleStyle())
                        .accessibilityLabel("Undo last set")
                    }
                }
                if !warmups.isEmpty { warmupSection(warmups) }
                SetRows(sets: sets, units: model.prefs.units) { i in
                    editing = SetEdit(index: i, set: sets[i])
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.tile, in: Theme.squircle)
        }
    }

    /// "2 warm-ups" with a chevron; expanded, the warm-up sets (tap one to delete it) and Log warm-up.
    private func warmupSection(_ warmups: [SetInput]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(Theme.snappy) { showWarmups.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Text(warmups.count == 1 ? "1 warm-up" : "\(warmups.count) warm-ups")
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.bold))
                        .rotationEffect(.degrees(showWarmups ? 180 : 0))
                        .accessibilityHidden(true)
                    Spacer()
                }
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: Theme.tap)
                .contentShape(Rectangle())
            }
            .buttonStyle(.fluid)
            .accessibilityValue(showWarmups ? "Shown" : "Hidden")
            if showWarmups {
                SetRows(sets: warmups, units: model.prefs.units) { i in deletingWarmup = i }
                    .opacity(0.7)
                Button("Log warm-up", systemImage: "plus") {
                    withAnimation(Theme.spring) { model.logWarmup() }
                }
                .buttonStyle(.glassCapsule)
                .disabled(model.needsWeight)
            }
        }
        .confirmationDialog("Delete this warm-up?",
                            isPresented: Binding(get: { deletingWarmup != nil }, set: { if !$0 { deletingWarmup = nil } }),
                            titleVisibility: .visible) {
            Button("Delete warm-up", role: .destructive) {
                if let i = deletingWarmup { withAnimation(Theme.spring) { model.deleteWarmup(i) } }
                deletingWarmup = nil
            }
            Button("Cancel", role: .cancel) { deletingWarmup = nil }
        }
    }

    /// The other exercises done today; tap one to go back to it.
    @ViewBuilder
    private var doneToday: some View {
        let others = model.today.exercises.filter { $0.name != model.current }
        if !others.isEmpty {
            VStack(alignment: .leading, spacing: Theme.group) {
                Text("Today")
                    .font(.headline)
                ForEach(others, id: \.key) { ex in
                    Button {
                        withAnimation(Theme.spring) { model.select(ex.name) }
                    } label: {
                        HStack(alignment: .firstTextBaseline) {
                            Text(ex.name).font(.body.weight(.semibold))
                            Spacer()
                            Text(Format.setCount(ex.sets.count))
                                .font(.body)
                                .monospacedDigit()
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 16)
                        .frame(minHeight: 54)
                        .background(Theme.tile, in: Theme.squircleSmall)
                        .contentShape(Theme.squircleSmall)
                    }
                    .buttonStyle(.fluid)
                }
            }
        }
    }

    // MARK: Actions

    /// Log set and Next swap places once the exercise has as many sets as last time. One dominant button; the
    /// small glass capsule under it is the alternative. The primary always carries the glass id "primary" and the
    /// capsule "secondary", so when one becomes the other (Log set to Next, Skip to to One more set) the glass
    /// morphs in place instead of cross-fading.
    @ViewBuilder
    private var actions: some View {
        let nextName = model.next.first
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
                    if model.needsWeight { wheel = .weightThenLog } else { withAnimation(Theme.spring) { model.logDraft() } }
                }
                .buttonStyle(.glassCapsule)
                .glassEffectID("secondary", in: glass)
            } else {
                Button {
                    // A lift with no weight yet: ask for it, then log the set as soon as it is typed.
                    if model.needsWeight { wheel = .weightThenLog } else { withAnimation(Theme.spring) { model.logDraft() } }
                } label: {
                    Text("Log set")
                }
                .buttonStyle(.primary)
                .glassEffectID("primary", in: glass)
                // Long-press: log it as a warm-up instead (kept out of the counts, shown only when expanded).
                .contextMenu {
                    if !model.needsWeight {
                        Button("Log as warm-up", systemImage: "flame") {
                            withAnimation(Theme.spring) {
                                model.logWarmup()
                                showWarmups = false
                            }
                        }
                    }
                }
                .accessibilityAction(named: "Log as warm-up") {
                    if !model.needsWeight { withAnimation(Theme.spring) { model.logWarmup() } }
                }

                if let nextName {
                    Button {
                        withAnimation(Theme.spring) { model.goNext() }
                    } label: {
                        Text("Skip to \(nextName)")
                    }
                    .buttonStyle(.glassCapsule)
                    .glassEffectID("secondary", in: glass)
                }
            }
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

    /// The giant number: 80% of its 76 pt row (about 60 pt), scaled with Dynamic Type.
    @ScaledMetric(relativeTo: .largeTitle) private var numberSize: CGFloat = 96
    @ScaledMetric(relativeTo: .largeTitle) private var numberHeight: CGFloat = 76

    var body: some View {
        VStack(spacing: 6) {
            Group {
                if let labelAction {
                    // A swap icon so it reads as a switch, not a caption: the only way to log a dumbbell pair.
                    Button(action: labelAction) {
                        HStack(spacing: 4) {
                            Text(label)
                            Image(systemName: "arrow.left.arrow.right")
                                .font(.caption2.weight(.bold))
                                .accessibilityHidden(true)
                        }
                        .padding(.horizontal, 12)
                        .frame(minHeight: Theme.tap)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(label)
                    .accessibilityHint("Switches between one weight and a pair of dumbbells")
                } else {
                    Text(label)
                }
            }
            .font(.footnote.weight(.bold))
            .textCase(.uppercase)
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
            withAnimation(Theme.spring) { model.logDraft() }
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
    /// The fixed set, or nil to delete it.
    let onSave: (SetInput?) -> Void
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var weight = ""
    @State private var reps = ""
    @State private var confirmingDelete = false
    @FocusState private var field: Field?
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 260

    private enum Field { case weight, reps }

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
                Button("Delete set", systemImage: "trash", role: .destructive) {
                    confirmingDelete = true
                }
                .buttonStyle(.glassCapsule)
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
            .confirmationDialog("Delete set \(index + 1)?", isPresented: $confirmingDelete,
                                titleVisibility: .visible) {
                Button("Delete set", role: .destructive) {
                    withAnimation(Theme.spring) { onSave(nil) }
                    dismiss()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(Format.set(original, units: model.prefs.units))
            }
        }
        .presentationDetents([.height(height)])
        .onAppear { field = .weight }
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
        if let w = NumberField.typedWeight(weight), w != nil || allowsBodyweight { set.weight = w }
        if let r = NumberField.typedReps(reps) { set.reps = r }
        if set != original {
            withAnimation(Theme.spring) { onSave(set) }
        }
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
