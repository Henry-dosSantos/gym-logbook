import DossierCore
import DossierLink
import SwiftUI

/// One card over the workout. A single cover, so SwiftUI is never asked to present several at once.
private enum WorkoutCover: Identifiable {
    case options, picker, rest, note, rename, session, calculator
    case edit(SetEdit)
    case wheel(WheelTarget)
    case editName(String)
    case mergeNames(String, String)
    case switchExercise(String)
    case writeNote(NoteTarget)
    case notDone(String)
    case restLength(String)

    var id: String {
        switch self {
        case .options: return "options"
        case .picker: return "picker"
        case .rest: return "rest"
        case .note: return "note"
        case .rename: return "rename"
        case .session: return "session"
        case .calculator: return "calculator"
        case .edit(let edit): return "edit-\(edit.id)"
        case .wheel(let target): return "wheel-\(target.id)"
        case .editName(let name): return "name-\(name)"
        case .mergeNames(let from, let into): return "merge-\(from)\n\(into)"
        case .switchExercise(let name): return "switch-\(name)"
        case .writeNote(let target): return "write-\(target.id)"
        case .notDone(let name): return "notDone-\(name)"
        case .restLength(let name): return "restLength-\(name)"
        }
    }

    var tall: Bool {
        switch self {
        case .picker, .rest, .switchExercise: return true
        default: return false
        }
    }
}

/// Which card is up. A class of its own, read only by `CoverHost`: held in the workout's own state, every card that opened
/// or closed had the whole page behind it worked out again first, and the card waited for that.
@MainActor @Observable private final class WorkoutCovers {
    var up: WorkoutCover?
}

private struct CoverHost: ViewModifier {
    @Bindable var covers: WorkoutCovers
    let opens: () -> Void
    /// The card that was open when iOS closed the app.
    let before: () -> WorkoutCover?
    let card: (WorkoutCover) -> AnyView

    func body(content: Content) -> some View {
        content
            .cardCover(item: $covers.up, tall: { $0.tall }, swipeAnywhere: { $0.id != "calculator" }, card: card)
            .onChange(of: covers.up?.id) { _, new in if new != nil { opens() } }
            .comesBack(on: .workout) { if covers.up == nil, let card = before() { covers.up = card } }
    }
}

/// The workout: one exercise at a time, the next set already filled in. Most sets are one tap on Log set.
/// Once you have done as many sets as last time, the big button turns into the next exercise.
struct WorkoutView: View {
    @EnvironmentObject private var model: AppModel
    /// Finish was tapped: the root shows the summary and finishes the workout, and this view goes away.
    let onFinish: () -> Void

    /// The one card over this workout.
    @State private var covers = WorkoutCovers()
    /// Set here, read only by `CoverHost`.
    private var cover: WorkoutCover? {
        get { covers.up }
        nonmutating set { covers.up = newValue }
    }
    /// The place button and its choices: read only by the two of them (see `MenuState`).
    @State private var placeState = MenuState<Bool>()
    @State private var placePick = MenuPick<Place>()
    @State private var effortPick = MenuPick<Effort>()
    /// How far the page is scrolled, as far as the top bar cares. Read only inside a `Follows`.
    @State private var bar = BarPlace()
    private var barCompact: Bool { bar.down && bar.on == model.current }
    /// The top bar going compact and back. No bounce: it starts in the middle of a flick, and swinging past its place on
    /// top of that read as rattling.
    private var barMotion: Animation? { reduceMotion ? nil : .smooth(duration: 0.28) }
    /// The ring and the time left take this much of the top bar.
    @ScaledMetric(relativeTo: .subheadline) private var barLeast: CGFloat = 90
    /// The top bar's width: a small iPhone (375 pt) has room for a shorter workout name than the others.
    @State private var barWidth: CGFloat = ScreenPicture.window?.bounds.width ?? 0
    /// The page is regular but too narrow for two columns, and not creased (see `columns`).
    @State private var slim = false
    /// A short phone (iPhone SE): a cardio's tiles are lower, so Log stands above the tab bar.
    @State private var lowPage = false
    /// The exercise whose note from last time is open, where it is folded away (see `NoteSpot`).
    @State private var noteOpen: String?
    @State private var bookFold: BookFold?
    @State private var titleWidth: CGFloat = 0
    @State private var newDay = ""
    @State private var sessionName = ""
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var scrollPosition = ScrollPosition()
    /// The exercise is about to change behind the picker's card: at once, with the page at its top.
    @State private var pickedBehindCard = false
    /// The warm-up whose options card is up (opened by holding its row).
    @State private var warmupOptions: Int?
    @State private var menuSources = MenuSources()
    /// The warm-up just deleted, for Undo.
    @State private var deletedWarmup: DeletedWarmup?
    @State private var warmupNames = RowNames()
    /// The ramp just filled in, for Undo and to say where it came from.
    @State private var filledRamp: FilledRamp?
    /// Where a hold-and-drag on the weight or reps started.
    @State private var weightDragStart: Double = 0
    @State private var repsDragStart: Double = 8
    /// The time the tile had when it was held; nil for reps.
    @State private var timeDragStart: SetMeasure?
    /// Which way the name last moved, so the slide comes from that side.
    @State private var way = PageWay()
    /// The exercise's name under a finger, and how wide its line is with the buttons.
    @State private var liftSlide = LiftSlide()
    @State private var headerWidth: CGFloat = 360
    /// The rep range steppers are open under "To beat".
    @State private var rangeOpen = false
    @State private var rangePlace = RangePlace()
    /// Room under the page while the range opens or closes and the page glides with it (see `openRange`).
    @State private var rangeRoom: CGFloat = 0
    /// The last taps on Undo, and where it stands.
    @State private var undos = UndoTaps()
    /// The page is at least this tall: scrolled down, it got shorter with each Undo and slid down under the finger.
    @State private var undoLeast: CGFloat?
    @Environment(AppRoute.self) private var route
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Namespace for the primary workout controls.
    @Namespace private var glass
    /// The exercise name was held: a red trash stands where the calculator and chart sit.
    @State private var trashShown = false
    /// The exercise just deleted, for Undo.
    @State private var deletedExercise: DeletedExercise?
    /// A set deleted from its card.
    @State private var deletedSet: Deletion?
    @State private var leavingCards = LeavingCards()
    /// The exercise just switched for another, for Undo.
    @State private var switchedExercise: SwitchedExercise?
    /// The whole workout just switched for another, for Undo.
    @State private var switchedWorkout: SwitchedWorkout?
    /// The exercise whose sets were just logged in one go, for Undo.
    @State private var loggedAll: LoggedAll?
    /// The supersets a dropped card is gliding into. "Superset with" at the top comes and goes with the glide: changed
    /// once the drop was saved, it moved the whole list a second time.
    @State private var droppedSupersets: [[String]]?
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.verticalSizeClass) private var vSize
    @Environment(\.barsOnSide) private var barsOnSide

    private var screen: ScreenSize { ScreenSize(horizontal: hSize, vertical: vSize) }

    // The parts of the page stand in `AnyView`: with every part's full type inside the page's own, working that type out
    // overran the iPhone's 1 MB main-thread stack as a workout opened (the simulator's 8 MB stack hid it), as Settings
    // did in build 23. Keep them.
    var body: some View {
        AnyView(content)
            // Start the iCloud backup (once; it does nothing without the iCloud capability) and the Health link.
            .task {
                HealthSync.shared.attach(model)
                await CloudSync.shared.attach(model)
            }
            // The spring the buttons, the card and the list under it ride on: with a quicker one for some of them, the
            // pills were in place before the card had closed around them.
            .animation(reduceMotion ? nil : Theme.spring, value: model.warmupMode)
            .animation(reduceMotion ? nil : Theme.spring, value: model.warmupEditing)
    }

    private var page: some View {
        Group {
            if columns {
                AnyView(twoColumns)
            } else {
                AnyView(oneColumn)
            }
        }
        .onGeometryChange(for: Bool.self) { page in
            !screen.pairs(in: page)
        } action: { slim = $0 }
        .onGeometryChange(for: Bool.self) { page in
            page.size.height + page.safeAreaInsets.top + page.safeAreaInsets.bottom < 700
        } action: { lowPage = $0 }
        .onGeometryChange(for: BookFold?.self) { page in
            Fold.of(page).crease.map { BookFold(crease: $0.minX, center: page.size.width / 2) }
        } action: { bookFold = $0 }
        .overlay(alignment: .top) { placeDrop }
        .overlay(alignment: .bottom) { undoBar }
        // Before the app saves on its way out: a delete never waits for longer than the app is on screen.
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            leavingCards.finish()
            placePick.finish()
            effortPick.finish()
        }
        .onDisappear {
            leavingCards.finish()
            placePick.finish()
            effortPick.finish()
        }
        .animation(reduceMotion ? nil : Theme.spring, value: shownDelete?.id)
        .animation(reduceMotion ? nil : Theme.spring, value: shownSwitch?.id)
        .animation(reduceMotion ? nil : Theme.spring, value: shownWorkoutSwitch?.id)
        .animation(reduceMotion ? nil : Theme.spring, value: shownSetDelete?.id)
        // One Undo at a time: the latest.
        .onChange(of: model.supersetUndo?.id) { _, new in
            if new != nil { deletedExercise = nil; switchedExercise = nil; switchedWorkout = nil; loggedAll = nil; deletedSet = nil }
        }
    }

    private var barredPage: some View {
        AnyView(page)
            // iPhone: the app's own top bar, so its items can morph and glide as the screen scrolls (see `morphBar`).
            // No band behind it: the glass items float over the content, and once content scrolls under them,
            // `TopGlass` blurs it in a gradient under the status bar and the bar (Henry, build 23).
            .safeAreaInset(edge: .top, spacing: 0) {
                if usesMorphBar {
                    Follows { AnyView(morphBar) }
                        .background(alignment: .top) { Follows { TopGlass(amount: bar.covers ? 1 : 0, cover: 48) } }
                }
            }
            // The system bar holds only Note and Finish then, and stands them on the side: the row above keeps the top.
            .ignoresSafeArea(.container, edges: buttonsOnSide ? .top : [])
            .toolbarVisibility(usesMorphBar && !buttonsOnSide ? .hidden : .automatic, for: .navigationBar)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { barItems }
    }

    private var coveredPage: some View {
        AnyView(barredPage)
            .modifier(CoverHost(covers: covers, opens: hideTrash, before: cardBefore) { AnyView(coverBody($0)) })
    }

    private var content: some View {
        AnyView(coveredPage)
            .sensoryFeedback(.impact(weight: .light), trigger: model.today.setCount) { (old: Int, new: Int) -> Bool in new < old }
            .onChange(of: model.today.setCount) { old, new in
                guard new > old else { return }
                if newestIsBest { Haptics.personalBest() } else { Haptics.setLogged() }
            }
            .onChange(of: model.dropCount) { old, new in if new > old { Haptics.setLogged() } }
            .onAppear { Haptics.prepareWorkout() }
            // A light tick at 3, 2, 1 and three beats when the rest is over.
            // One before that with ten seconds to go. Not when −15 or the ring takes the rest there.
            .sensoryFeedback(.impact(weight: .light), trigger: model.restRemaining) { (old: Int, new: Int) -> Bool in
                (new >= 1 && new <= 3 && new < old) || (new == restHeadsUp && old == new + 1 && model.prefs.restHeadsUp)
            }
            .onChange(of: model.restFinished) { Haptics.restOver() }
    }

    /// The set just logged earned the star. In a superset the screen has already moved on to the next exercise.
    private var newestIsBest: Bool {
        guard let name = model.arrivedFrom ?? model.current,
              let sets = model.today.exercises.first(where: { $0.key == model.key(name) })?.sets, !sets.isEmpty else { return false }
        return model.recordIndex(entry: model.currentEntry, name) == sets.count - 1
    }

    @ToolbarContentBuilder
    private var barItems: some ToolbarContent {
        if !buttonsOnSide {
            ToolbarItem(placement: .principal) {
                HStack(spacing: 6) {
                    Button {
                        cover = .options
                    } label: {
                        Text(titleText)
                            .font(.headline)
                            .foregroundStyle(Theme.text)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .wordReach()
                    }
                    .accessibilityLabel("Workout options")
                    .accessibilityValue(titleText)
                    .accessibilityHint("Opens the list of changes for this workout")
                    placeMenu
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { titleWidth = $0 }
                // The bar centres this on the page: half open as a book, room at its end moves it off the crease.
                .padding(.trailing, bookFold.map { 2 * max(0, $0.center + titleWidth / 2 + 12 - $0.crease) } ?? 0)
            }
            if model.prefs.restTimer, model.restEnds != nil {
                ToolbarItem(placement: .topBarLeading) { restCapsule }
            } else if let over = restOver {
                ToolbarItem(placement: .topBarLeading) {
                    RestOverText(since: over)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .background(Theme.restOverFill, in: Capsule())
                }
                .sharedBackgroundVisibility(.hidden)
            } else {
                // Today's date in the corner the rest timer uses, while no rest runs.
                ToolbarItem(placement: .topBarLeading) {
                    Text(model.sessionDate.date().formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.mid)
                        .fixedSize()
                        .padding(.leading, 4)
                }
                .sharedBackgroundVisibility(.hidden)
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            // Icon only, so a long day title keeps its room.
            Button { cover = .note } label: {
                Label { Text("Note") } icon: { NoteIcon(written: model.shownNote != nil) }
                    .labelStyle(.iconOnly)
            }
            .accessibilityLabel(model.shownNote == nil ? "Add note" : "Edit note")
        }
        // Its own glass, apart from Note, so the two never read as one control.
        ToolbarSpacer(.fixed, placement: .topBarTrailing)
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                finish()
            } label: {
                Label { Text("Finish") } icon: { FinishIcon(ready: model.nothingLeftToLog) }
                    .labelStyle(.titleAndIcon)
                    .fontWeight(.bold)
                    .foregroundStyle(Theme.onText)
            }
            .buttonStyle(.glassProminent)
            .tint(Theme.text)
            .coachMark(.finish, radius: 22)
            .accessibilityLabel("Finish workout")
        }
    }

    // MARK: Layouts

    /// A short phone (iPhone SE) with text larger than usual: the name, the numbers and the gaps give up some height,
    /// or Log set reached in under the tab bar.
    private var snug: Bool { lowPage && !columns && typeSize > .large }

    /// The same with the RPE row on: one row more, so a long name gives up more and stays off a third line.
    private var crowded: Bool { snug && model.prefs.rpeOn && !model.warmupMode }

    /// Where the plan's note and last time's stand: under the name. A short phone has no point to spare above Log set, so there a
    /// very short one shares the line with "Set 2 of 3 · Exercise 2 of 5", and a longer one opens from a word on it.
    private enum NoteSpot { case underName, onCount, folded, underLog }

    private var noteSpot: NoteSpot {
        guard lowPage, !columns else { return .underName }
        // The count's line holds a cardio's last numbers.
        if model.current.flatMap(cardioSpec) != nil { return .underName }
        guard showsCount else { return .underLog }
        // The weight picked last time has the line; the note opens from its icon, and one opened there stays open once
        // the first set is logged.
        if model.weightReason?.isPicked == true || noteOpen != nil && noteOpen == model.current { return .folded }
        let notes = model.current.map(model.liftNotes) ?? []
        let short = notes.count <= 1 && (notes.first?.text.count ?? 0) <= 14
        return short && typeSize <= .large ? .onCount : .folded
    }

    /// Why the first set opens at the weight it does. On a short phone last time's note comes before a raise.
    private var shownReason: AppModel.WeightReason? {
        guard let reason = model.weightReason, !model.warmupMode, let name = model.current else { return nil }
        return lowPage && !columns && !reason.isPicked && !model.liftNotes(name).isEmpty ? nil : reason
    }

    private func reasonLine(_ text: String, _ symbol: String) -> some View {
        Text("\(Image(systemName: symbol)) \(text)").fontWeight(.semibold).monospacedDigit().fixedSize()
    }

    /// Beside "Exercise 2 of 5": why the weight is what it is, until the first set. On a short phone also last time's
    /// note, or a cardio's last numbers.
    @ViewBuilder
    private var besideCount: some View {
        if let name = model.current, let reason = shownReason {
            let symbol = reason.isPicked ? "bookmark.fill" : "chart.line.uptrend.xyaxis"
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                // One line, never taller than the count's: smaller, then shorter, where it has no room.
                ViewThatFits(in: .horizontal) {
                    reasonLine(reason.text, symbol)
                    reasonLine(reason.text, symbol).font(.footnote)
                    reasonLine(reason.short, symbol)
                    reasonLine(reason.short, symbol).font(.footnote)
                    // Large text on a small phone: the count leaves room for no word at all.
                    Image(systemName: symbol).fontWeight(.semibold)
                }
                .foregroundStyle(Theme.accentInk)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(reason.text)
                if noteSpot == .folded, !model.liftNotes(name).isEmpty { noteToggle(name, wordless: true) }
            }
            .id("reason-\(reason.isPicked)-" + name)
            .transition(Theme.transition(.push(way)))
        } else if lowPage, !columns, let name = model.current {
            Group {
                if cardioSpec(name) != nil {
                    if typeSize <= .xLarge, let last = model.lastBout(name, before: model.currentEntry) {
                        Text("Last: \(last.entry.summary)")
                            .foregroundStyle(Theme.mid).monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }
                } else if let note = model.liftNotes(name).first {
                    let mark = Text(Image(systemName: "note.text")).foregroundStyle(Theme.finished)
                    if noteSpot == .onCount {
                        Text("\(mark) \(note.text)")
                            .lineLimit(1).minimumScaleFactor(0.75)
                            .accessibilityLabel(note.spoken)
                    } else {
                        noteToggle(name, wordless: typeSize > .xLarge)
                    }
                }
            }
            .id("beside-" + name)
            .transition(Theme.transition(.push(way)))
        }
    }

    /// Opens last time's note under the count. `wordless`: its icon alone, beside the picked weight.
    private func noteToggle(_ name: String, wordless: Bool = false) -> some View {
        let open = noteOpen == name
        let mark = Text(Image(systemName: "note.text")).foregroundStyle(Theme.finished)
        return Button {
            withAnimation(Theme.spring) { noteOpen = open ? nil : name }
        } label: {
            HStack(spacing: 6) {
                // Large text: the whole of it ran off the screen after the count.
                (wordless ? mark : Text("\(mark) Note")).fontWeight(.semibold)
                Image(systemName: "chevron.down").font(.caption.weight(.semibold))
                    .rotationEffect(.degrees(open ? 180 : 0))
            }
            .foregroundStyle(Theme.finished)
            .fixedSize()
            // As tall to a finger as any button, on a line no taller than its words.
            .padding(12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.press)
        .padding(-12)
        // Without the icon's own name in front.
        .accessibilityLabel(model.planNote(name) == nil ? "Last time’s note" : "Your plan’s note")
        .accessibilityHint(open ? "Closes it" : "Opens it")
    }

    /// What the plan says on this exercise, and what was written on it the last time it was done.
    @ViewBuilder
    private var lastNote: some View {
        if let name = model.current, case let notes = model.liftNotes(name), !notes.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(notes, id: \.planned) { note in
                    let mark = Text("\(Image(systemName: "note.text")) \(note.planned ? "Plan" : "Last time")")
                        .fontWeight(.semibold).foregroundStyle(Theme.finished)
                    Text("\(mark)  \(note.text)")
                        .font(.subheadline)
                        .foregroundStyle(Theme.text)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityLabel(note.spoken)
                }
            }
                .id("note-" + name)
                .transition(noteSpot == .folded ? Theme.unfold : Theme.transition(.push(way)))
        }
    }

    private var pageGap: CGFloat { crowded ? 4 : snug ? 7 : lowPage ? Theme.group : Theme.block }

    /// Compact width, portrait: the name, then the weight and reps with Log set toward the middle,
    /// and the sets below that.
    private var oneColumn: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: pageGap) {
                VStack(alignment: .leading, spacing: 4) {
                    AnyView(pager)
                    if noteSpot == .underName || noteSpot == .folded && noteOpen == model.current { AnyView(lastNote) }
                }
                .modifier(KeepsHeight(on: supersetPage))
                if let name = model.current, cardioSpec(name) != nil {
                    cardioLogger(name)
                        .id(name)
                        .transition(Theme.transition(.turn(way)))
                    cardioArrival
                } else if model.current != nil {
                    // From a lift to cardio the page turns with the name above it.
                    Group {
                        AnyView(tiles)
                            .modifier(RangeSpot { rangePlace.tiles = $0.minY })
                            // The digits at their usual size and the lower steppers, as on a short side-by-side page.
                            .environment(\.loggingHeight, crowded ? 465 : snug ? 470 : nil)
                        rpeRow
                        lastTime
                        // Over the warm-ups or the list that close up to where Undo was.
                        AnyView(bottomArea).zIndex(1)
                    }
                    .transition(Theme.transition(.turn(way)))
                    if noteSpot == .underLog { AnyView(lastNote) }
                }
                if model.current != nil { todaysSets }
                saveProblem
                doneToday
                extras
                if !emptyWorkout { addExercise }
            }
            .padding(.horizontal, screen.margin)
            .padding(.top, 4)
            .padding(.bottom, Theme.block)
            .modifier(RangePage(place: rangePlace, room: rangeRoom))
            .frame(minHeight: undoLeast, alignment: .top)
        }
        .modifier(RangeScroll(place: rangePlace))
        // An empty workout (nothing on screen, nothing to start): one full-width Add exercise at the bottom.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if model.current == nil {
                GlassEffectContainer(spacing: Theme.near) { actions }
                    .padding(.horizontal, screen.margin)
                    .padding(.bottom, Theme.block)
                    .transition(Theme.rise)
            }
        }
        .animation(reduceMotion ? nil : Theme.spring, value: model.current == nil)
        .animation(Theme.spring, value: model.saveBlocked)
        .scrollPosition($scrollPosition)
        .onScrollPhaseChange { _, phase in
            if phase != .idle { hideTrash() }
            // The way to the top was stopped by a finger: the bar is compact for this exercise too.
            if phase == .idle, bar.down, bar.on != model.current {
                withAnimation(barMotion) { bar.on = model.current }
            }
            // Scrolled to where the page reaches by itself again.
            if phase == .idle, undoLeast != nil, rangePlace.y + rangePlace.height <= rangePlace.end { undoLeast = nil }
        }
        // No system fade at the top edge: `TopGlass` does it, behind the bar's glass items.
        .scrollEdgeEffectHidden(true, for: .top)
        // Content under the top bar: the glass fades in behind it (a bool, so scrolling doesn't redraw this screen).
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 2 } action: { _, under in
            guard under != bar.covers else { return }
            withAnimation(Theme.fade) { bar.covers = under }
        }
        // Past the logging area, the top bar goes compact; back at the top it returns. Between the two it stays as it is:
        // with one line for both, a page that came to rest there (the rep range opening moves it that far) turned the bar
        // round and round.
        .onScrollGeometryChange(for: BarZone.self) { BarZone($0.contentOffset.y + $0.contentInsets.top) } action: { _, zone in
            guard zone != .between else { return }
            let down = zone == .down
            guard down != bar.down else { return }
            withAnimation(barMotion) {
                bar.down = down
                bar.on = model.current
            }
        }
        .onChange(of: model.current) { _, new in
            // Undo went back to the exercise before: the page stays where it is, and Undo with it.
            if undos.wentBack(to: new) {
                if bar.down { bar.on = new }
                return
            }
            undoLeast = nil
            withAnimation(reduceMotion || pickedBehindCard ? nil : Theme.snappy) { scrollPosition.scrollTo(edge: .top) }
            pickedBehindCard = false
        }
        .onReceive(NotificationCenter.default.publisher(for: .repeatTab)) { event in
            guard event.object as? String == AppTab.workout.rawValue else { return }
            withAnimation(reduceMotion ? nil : .smooth(duration: 0.32)) { scrollPosition.scrollTo(edge: .top) }
        }
    }

    /// Keep the logging sequence together. Looking through today's exercises
    /// should never move the weight controls or the button that commits a set.
    private var twoColumns: some View {
        GeometryReader { geo in
            let stacked = geo.size.height > geo.size.width
            PairedPanes(share: 0.52) {
                loggingPane(stacked: stacked).paneInset()
            } secondary: {
                sessionPane(stacked: stacked).paneInset()
            }
            .padding(.horizontal, 10)
        }
    }

    private func loggingPane(stacked: Bool) -> some View {
        GeometryReader { room in
            let compact = room.size.height < 490
            ScrollView {
                VStack(alignment: .leading, spacing: compact ? 7 : Theme.group) {
                    AnyView(pager).modifier(KeepsHeight(on: supersetPage))
                    if let name = model.current, cardioSpec(name) != nil {
                        cardioLogger(name).id(name)
                        cardioArrival
                    } else {
                        if model.current != nil {
                            // Grow the digits into the available height. Keep both steppers
                            // and the warm-up actions visible on short pages.
                            AnyView(tiles)
                                .modifier(RangeSpot { rangePlace.tiles = $0.minY })
                                .environment(\.loggingHeight, room.size.height)
                            rpeRow
                            lastTime
                        }
                        if !stacked {
                            // Straight under the steppers, so it stays where it is when Warm-up goes after the
                            // first set. Nothing on screen yet: the button waits at the bottom.
                            if model.current == nil { Spacer(minLength: 0) }
                            AnyView(bottomArea).zIndex(1)
                        }
                    }
                }
                .frame(minHeight: room.size.height, alignment: .top)
                .modifier(RangePage(place: rangePlace, room: rangeRoom))
            }
            .modifier(RangeScroll(place: rangePlace))
            .softEdges()
            .scrollBounceBehavior(.basedOnSize)
            .scrollPosition($scrollPosition)
            .onScrollPhaseChange { _, phase in if phase != .idle { hideTrash() } }
            .onChange(of: model.current) { _, new in
                guard !undos.wentBack(to: new) else { return }
                withAnimation(reduceMotion ? nil : Theme.snappy) { scrollPosition.scrollTo(edge: .top) }
            }
            .onReceive(NotificationCenter.default.publisher(for: .repeatTab)) { event in
                if event.object as? String == AppTab.workout.rawValue {
                    withAnimation(reduceMotion ? nil : Theme.snappy) { scrollPosition.scrollTo(edge: .top) }
                }
            }
        }
    }

    private func sessionPane(stacked: Bool) -> some View {
        VStack(spacing: Theme.group) {
            // In a tabletop pose the numbers face the user and the buttons sit on the lower surface, just beyond the
            // fold. Above the list, not in it: Log set never scrolls away.
            if stacked && model.current.flatMap(cardioSpec) == nil { AnyView(bottomArea).zIndex(1) }
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.group) {
                    // The logging side fits its page to the point, so the note stands on this one.
                    AnyView(lastNote)
                    todaysSets
                    saveProblem
                    doneToday
                    if !emptyWorkout { addExercise }
                    if !model.upcomingPlan.isEmpty { upNextCard }
                }
            }
            .softEdges()
            .animation(Theme.spring, value: model.saveBlocked)
            .scrollBounceBehavior(.basedOnSize)
            .returnToTop(on: .workout)
        }
    }

    /// Half open as a book: where the crease starts, and the middle of the page.
    private struct BookFold: Equatable { let crease, center: CGFloat }

    /// The list owns its scroll view, so suggestions can use their natural height.
    private var upNextCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Up next").font(.headline).padding(.bottom, Theme.group)
            ForEach(model.upcomingPlan) { item in
                Button {
                    withAnimation(Theme.spring) { model.addToToday([item.name]) }
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: Theme.group) {
                        Text(item.name)
                            .font(.body.weight(.semibold))
                            .multilineTextAlignment(.leading)
                            .lineLimit(4).minimumScaleFactor(0.8)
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
                    .frame(minHeight: Theme.tap)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.row(felt: true))
                .transition(Theme.unfold)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .lightsRows(in: Theme.squircle)
        .background(Theme.tile, in: Theme.squircle)
        .transition(Theme.unfold)
    }

    /// Nothing on screen and nothing to start next: the primary button is Add exercise, so the small capsule
    /// would only repeat it.
    private var emptyWorkout: Bool { model.current == nil && model.workoutNextName == nil }

    /// Under the list: what this day also has now and then, one tap each. Never in the list until it is done.
    @ViewBuilder
    private var extras: some View {
        let names = model.listExtras
        if !emptyWorkout, !names.isEmpty {
            PillFlow(spacing: 8, centered: true) {
                ForEach(names, id: \.self) { name in
                    Button {
                        withAnimation(reduceMotion ? nil : Theme.snappy) {
                            model.addToToday([name])
                            scrollPosition.scrollTo(edge: .top)
                        }
                    } label: {
                        Label(name, systemImage: "plus")
                    }
                    .buttonStyle(.extra).felt()
                    .accessibilityLabel("Add \(name)")
                    .accessibilityHint("Often part of this workout")
                    .transition(Theme.grow())
                }
            }
            .transition(Theme.unfold)
        }
    }

    /// Another exercise, from your list, the catalog or a new name.
    private var addExercise: some View {
        Button {
            cover = .picker
        } label: {
            Label("Add exercise", systemImage: "plus")
        }
        .buttonStyle(.glassCapsule)
        .frame(maxWidth: .infinity)
        .transition(Theme.grow())
    }

    @ViewBuilder
    private var noteCard: some View {
        if let note = model.shownNote {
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
            .buttonStyle(.press)
            .transition(Theme.unfold)
            .accessibilityLabel("Note: \(note)")
            .accessibilityHint("Edit the note")
        }
    }

    /// The action buttons, in one glass container so they render together and morph as they come and go.
    private var bottomArea: some View {
        GlassEffectContainer(spacing: Theme.near) {
            actions
        }
        .animation(undos.pace, value: model.currentDone)
        .animation(undos.pace, value: model.warmupMode)
        .animation(undos.pace, value: model.dropMode)
        .coordinateSpace(.named(UndoTaps.space))
        .overlay(alignment: .topLeading) { UndoGuard(taps: undos, shown: showsUndo) }
    }

    // MARK: Undo

    /// Undo stands right under the main button, whatever is logged. On the newest set's row it moved up with every tap,
    /// so the next tap met the pencil or a set. Before the first set it takes back the one a superset moved on from.
    private var showsUndo: Bool { model.current != nil && !model.warmupMode && (!model.currentSets.isEmpty || model.arrivedFrom != nil) }

    private func undoSet() {
        undos.tapped()
        let page = model.current
        if let forward = model.dropPageForward() { way.forward = forward }
        if !columns, rangePlace.y > 1 { undoLeast = max(undoLeast ?? 0, rangePlace.y + rangePlace.height) }
        withAnimation(reduceMotion ? nil : undos.pace) { model.undo() }
        if model.current != page { undos.back = model.current }
    }

    /// Drop set, or back out of it. Nothing under it moves, so a second tap in the same place takes the first one back.
    private func toggleDrop() {
        guard model.dropMode || model.canDrop else { return }
        undos.tapped(guarding: false)
        let page = model.current
        if let forward = model.dropPageForward() { way.forward = forward }
        if !columns, rangePlace.y > 1 { undoLeast = max(undoLeast ?? 0, rangePlace.y + rangePlace.height) }
        withAnimation(reduceMotion ? nil : undos.pace) { if model.dropMode { model.leaveDrop() } else { model.beginDrop() } }
        if model.current != page { undos.back = model.current }
    }

    /// `wordless`: its arrow alone, for large text beside One more and Undo.
    private func dropButton(wordless: Bool) -> some View {
        Button(action: toggleDrop) {
            HStack(spacing: 6) {
                Image(systemName: "arrow.down")
                if !wordless { Text("Drop set").lineLimit(1).minimumScaleFactor(0.8) }
            }
            .font(.subheadline.weight(.semibold)).fontDesign(.rounded)
            .padding(.horizontal, 14)
            .frame(minHeight: Theme.tap)
            .picked(model.dropMode, in: Capsule(), off: Theme.tile)
            .contentShape(Capsule())
        }
        .buttonStyle(.press)
        .coachMark(.drop, radius: Theme.tap / 2)
        .accessibilityLabel("Drop set")
        .accessibilityHint(model.dropMode ? "Back to the next set" : "Less weight right away, logged with the last set")
        .accessibilityAddTraits(model.dropMode ? .isSelected : [])
    }

    private var undoButton: some View {
        Button(action: undoSet) {
            HStack(spacing: 6) {
                Image(systemName: "arrow.uturn.backward")
                Text("Undo")
            }
            .font(.subheadline.weight(.semibold)).fontDesign(.rounded)
            .foregroundStyle(Theme.text)
            .fixedSize()
            .padding(.horizontal, 18)
            .frame(minHeight: Theme.tap)
            .background(Theme.tile, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.press)
        .accessibilityLabel(model.dropMode ? "Undo drop set" : "Undo last set")
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(UndoTaps.space)) } action: { undos.spot = $0 }
    }

    /// A superset moved on to a cardio, which has no main button to stand under.
    @ViewBuilder
    private var cardioArrival: some View {
        if model.arrivedFrom != nil {
            HStack { Spacer(minLength: 0); undoButton }.transition(Theme.unfold)
        }
    }

    /// The exercises of a superset share the height of the tallest name, so Log set and Undo stay where they are from one
    /// to the next. Nil outside a superset, and while warming up: its longer title is only there for that.
    private var supersetPage: String? {
        guard !model.warmupMode, let name = model.current else { return nil }
        let group = superset(of: name)
        return group.count > 1 ? group.map(model.key).sorted().joined(separator: "|") + (noteOpen ?? "") : nil
    }

    /// What stands between the name and Undo keeps its tallest height while the exercise is on screen: "Next: Romanian
    /// Deadlift" can take a line more than "Log set".
    private var steadyPage: String? {
        guard !model.warmupMode, let name = model.current else { return nil }
        return supersetPage ?? model.key(name)
    }

    // MARK: Navigation

    /// "Push", "Push \u{00B7} Light": the place is the icon beside it, so it isn't repeated in words.
    private var titleText: String {
        var parts = [model.today.day ?? "Workout"]
        if model.todayEffort != .full { parts.append(model.todayEffort.title) }
        return parts.joined(separator: " \u{00B7} ")
    }

    /// Where this workout is, as an icon beside its name. Tapping it brings the places
    /// out under the top bar; picking one retags the whole workout, never one exercise.
    private var placeMenu: some View { PlaceButton(model: model, state: placeState, pick: placePick) }

    /// The places. Over the left half when half open as a book, clear of the crease.
    private var placeDrop: some View {
        PlaceChoices(model: model, state: placeState, pick: placePick, shift: bookFold.map { $0.crease / 2 - $0.center } ?? 0,
                     width: bookFold?.crease)
    }

    @ViewBuilder
    private func coverBody(_ item: WorkoutCover) -> some View {
        switch item {
        case .calculator:
            let set = model.displaySet(model.draft)
            OneRMCalculator(startWeight: set.weight?.value, startReps: set.reps, unit: model.liftUnit, overWorkout: true)
                .environmentObject(model)
        case .options:
            WorkoutOptionsSheet(cover: Bindable(covers).up, newDay: $newDay, sessionName: $sessionName, effortPick: effortPick,
                                switchTo: switchWorkout)
                .environmentObject(model)
        case .picker:
            ExercisePicker(willShow: { pickedBehindCard = !columns }, onDelete: deleteExercise)
                .environmentObject(model)
        case .edit(let edit):
            SetEditSheet(index: edit.index, original: model.displaySet(edit.set), allowsBodyweight: model.bodyweightOK, displayUnit: model.liftUnit,
                         allowsMax: model.current.map(offersMax) ?? true,
                         note: edit.drop == nil ? model.currentExercise?.setNote(edit.index) : nil,
                         onNote: edit.drop != nil ? nil : { model.setSetNote(at: edit.index, $0) },
                         rpe: edit.drop == nil ? model.currentExercise?.rpe(edit.index) : nil,
                         onRPE: model.prefs.rpeOn && edit.drop == nil ? { model.setSetRPE(at: edit.index, $0) } : nil,
                         drop: edit.drop,
                         keptAs: model.current.map {
                             KeptSet.Spot(host: .workout, name: $0, index: edit.index, drop: edit.drop, set: edit.set.plain)
                         },
                         platesFor: loadsPlates(model.current) ? model.current : nil,
                         offersBand: model.current.map { offersBand(model.settings, $0) } ?? false,
                         onSwitch: edit.drop != nil ? nil : {
                guard let name = model.current, let entry = model.currentEntry else { return }
                model.makeWarmup(entry: entry, name, at: edit.index)
            }) { set in
                var revised = set
                if let set {
                    revised?.weight = set.weight == model.displayWeight(edit.set.weight) ? edit.set.weight : model.logWeight(set.weight)
                }
                let change = {
                    if let drop = edit.drop {
                        guard let name = model.current, let entry = model.currentEntry else { return }
                        model.editDrop(entry: entry, name, at: edit.index, drop, to: revised)
                    } else {
                        model.editSet(at: edit.index, to: revised)
                    }
                }
                guard set == nil else { return change() }
                deletedSet = model.deletionForUndo(Deletion.set(edit.index, drop: edit.drop), change)
                deletedExercise = nil
                switchedExercise = nil
                loggedAll = nil
            }
            .environmentObject(model)
        case .wheel(let target):
            Group {
                switch target {
                case .weight, .weightThenLog:
                    if model.showsBand { BandEntryCard(logAfter: target == .weightThenLog) }
                    else { WeightEntrySheet(logAfter: target == .weightThenLog) }
                case .reps: RepsEntrySheet()
                }
            }
            .environmentObject(model)
        case .rest:
            RestTimerSheet().environmentObject(model)
        case .note:
            NoteSheet().environmentObject(model)
        case .editName(let name):
            EditNameCard(name: name) { editName(name, to: $0) }.environmentObject(model)
        case .mergeNames(let from, let into):
            ClosesCard { dismiss in
                ConfirmCard(title: "Merge \(from) into \(into)?",
                            message: mergeMessage,
                            confirmTitle: "Merge",
                            confirm: { dismiss { withAnimation(Theme.spring) { model.renameWithUndo(from, to: into, merged: true) } } },
                            cancel: { dismiss() })
            }
        case .switchExercise(let name):
            ClosesCard { dismiss in
                ExercisePicker(onPick: { pick in dismiss { switchExercise(name, to: pick) } }, dismissesOnPick: false,
                               offersCardio: !model.hasLogged(name), insteadOf: name)
            }
            .environmentObject(model)
        case .writeNote(let target):
            TextNoteSheet(title: target.title, initial: target.initial,
                          nextTime: target.exercise.flatMap { model.nextTime($0) }, onPick: { weight in
                guard let name = target.exercise else { return }
                withAnimation(Theme.spring) { model.setNextTime(name, weight) }
            }) { text in
                withAnimation(Theme.spring) {
                    switch target {
                    case let .exercise(name, _): model.setExerciseNote(name, text)
                    case let .set(index, _): model.setSetNote(at: index, text)
                    }
                }
            }
        case .notDone(let name):
            NotDoneCard(name: name, initial: model.notDoneToday[model.key(name)] ?? "") { reason in
                withAnimation(reduceMotion ? nil : Theme.spring) { model.setNotDone(name, reason: reason) }
            }
        case .restLength(let name):
            RestLengthCard(name: name, seconds: model.workingRest(name), usual: model.usualRest(name)) { model.setRest(name, $0) }
        case .rename:
            ClosesCard { dismiss in
                PromptCard(title: "Rename workout", placeholder: "Name", text: $newDay, actionTitle: "Rename",
                           suggestions: model.workoutNames, action: {
                    let day = newDay.trimmingCharacters(in: .whitespaces)
                    dismiss { if !day.isEmpty { withAnimation(Theme.spring) { model.rename(day) } } }
                }, cancel: { dismiss() })
            }
        case .session:
            ClosesCard { dismiss in
                PromptCard(title: "Add another workout today", message: "A separate workout, same day.",
                           placeholder: "Abs, Arms, Cardio\u{2026}", text: $sessionName, actionTitle: "Start",
                           suggestions: model.workoutNames, onPick: { day in
                    dismiss { withAnimation(Theme.spring) { model.begin(day, newSession: true) } }
                }, action: {
                    let day = sessionName.trimmingCharacters(in: .whitespaces)
                    dismiss { if !day.isEmpty { withAnimation(Theme.spring) { model.begin(day, newSession: true) } } }
                }, cancel: { dismiss() })
            }
        }
    }

    /// The card with something typed on it when iOS closed the app, while its exercise is on screen and its set is as it was.
    private func cardBefore() -> WorkoutCover? {
        guard !model.isSample, model.inWorkout else { return nil }
        let lift = model.current.map(model.key)
        if let spot = Unsaved.value(.set, as: KeptSet.self)?.spot, spot.host == .workout {
            guard lift == model.key(spot.name), model.currentSets.indices.contains(spot.index) else { return nil }
            var set = model.currentSets[spot.index]
            if let drop = spot.drop {
                guard set.drops.indices.contains(drop) else { return nil }
                set = set.drops[drop]
            }
            return set.plain == spot.set ? .edit(SetEdit(index: spot.index, set: set, drop: spot.drop)) : nil
        }
        switch Unsaved.value(.card, as: KeptCard.self) {
        case let .weight(name, thenLogs, _)?:
            return name == lift && !model.showsBand ? .wheel(thenLogs ? .weightThenLog : .weight) : nil
        case let .band(name, thenLogs, _, _)?:
            return name == lift && model.showsBand ? .wheel(thenLogs ? .weightThenLog : .weight) : nil
        case let .reps(name, timed, _)?:
            return name == lift && timed == (model.draft.measure != nil) ? .wheel(.reps) : nil
        case .note?: return .note
        case let .liftNote(name, _, _)?:
            let exercise = model.today.exercises.first { $0.key == model.key(name) }
            return exercise != nil || model.workoutSteps.contains { model.key($0.name) == model.key(name) }
                ? .writeNote(.exercise(name, exercise?.note)) : nil
        case let .notDone(name, _)?: return .notDone(name)
        case .oneRM?: return .calculator
        case nil: break
        }
        if Unsaved.has(Unsaved.prompt("Rename workout")) {
            newDay = model.today.day ?? ""
            return .rename
        }
        if Unsaved.has(Unsaved.prompt("Add another workout today")) { return .session }
        return Unsaved.value(Unsaved.prompt("Rename exercise"), as: KeptName.self)?.about.map { .editName($0) }
    }

    /// No "are you sure": finishing is never final, Continue workout on Today goes straight back in.
    private func finish() {
        leavingCards.finish()
        placePick.finish()
        effortPick.finish()
        onFinish()
    }

    /// The first logged set of the day asks for the rest notification, not the moment the workout opens.
    private func logSet() {
        leavingCards.finish()
        undos.tapped(guarding: false)
        let first = model.today.setCount == 0
        // A superset turns the page to the next exercise of the round: slide the way it goes.
        if let forward = model.pageAfterLog() { way.forward = forward }
        withAnimation(reduceMotion ? nil : undos.pace) { model.logDraft() }
        if first, model.prefs.restTimer, model.prefs.restNotify, !model.isSample { RestNotifications.requestPermission() }
    }

    /// One column draws its own bar; two columns (landscape, iPad, a foldable's inner screen) keep the system toolbar.
    private var usesMorphBar: Bool { !columns }

    /// A closed iPhone Duo: Note and Finish stand under the clock, where the system puts an open Duo's, and the row
    /// keeps its width for the timer and the workout name.
    private var buttonsOnSide: Bool { usesMorphBar && barsOnSide }

    /// Use the phone sequence in narrow windows, and keep active folds clear.
    private var columns: Bool { screen.short || (screen.wide && !slim) }

    /// The top bar: rest timer (or today's date), the workout name with its place, Note and Finish, each in its
    /// own glass. Scrolled down, in one motion the timer drops its time (the date shrinks to the day), the name
    /// takes its own glass border, and everything glides to the left. Back at the top it all morphs back.
    ///
    /// One number takes the whole row there and back (`BarMorph`): every width, gap and letter size below is worked out
    /// from it in each frame. With words and icons put in and taken out instead, the row stopped halfway when the tools'
    /// glass came in: for a third of a second the orange stood in a pill half as wide again, and the chart lay over Note.
    private var morphBar: some View {
        let facts = BarFacts(name: nameFit, overWords: roomForOverWords, shortDate: shortDate)
        // Worked out once, not in each frame: Finish looks through the whole workout for what is left.
        let buttons = barButtons
        return BarMorph(open: barCompact ? 0 : 1, tools: barHoldsTools ? 1 : 0) { open, tools in
            GlassEffectContainer(spacing: 8) {
                BarRow(open: open, tools: BarToolsSize.size(tools)) {
                    barLeading(facts, open: open, tools: tools)
                    barTitle(facts.name, open: open, tools: tools)
                    barTools(tools)
                    if !buttonsOnSide { buttons }
                }
            }
        }
        // Date, name, place and two buttons share one row: larger than this the date ran off the screen's edge.
        .dynamicTypeSize(...DynamicTypeSize.large)
        .padding(.horizontal, screen.margin)
        .padding(.vertical, 6)
        // The width the page offers, whatever the row asks for. Measured from the row itself, a name on its way back to
        // the top widened the bar, the bar then chose the wider wording for a larger phone, and the page stayed too wide.
        .frame(minWidth: 0, maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { barWidth = $0 }
        // A rest that runs out ends on its own, with no tap to animate it: the timer morphs back into the date.
        .animation(Theme.spring, value: model.restEnds == nil)
        .animation(Theme.spring, value: model.restOverSince)
    }

    /// The calculator and chart, together in one glass, for when their place beside the name has scrolled away. Always in
    /// the row, with no size at the top of the page, and growing out of the workout name's end as one piece. Put in as
    /// the page scrolled, the glass came first and empty, and its icons flew after it from wherever a hard flick had
    /// already taken the name.
    private func barTools(_ tools: CGFloat) -> some View {
        let on = barHoldsTools, name = model.current ?? ""
        return HStack(spacing: 0) {
            calculatorButton(name, inBar: true)
            chartButton(name, inBar: true)
        }
        .fixedSize()
        .modifier(BarToolsSize(share: tools))
        .allowsHitTesting(on)
        .accessibilityHidden(!on)
    }

    /// Note and Finish, each in its own glass.
    @ViewBuilder private var barButtons: some View {
        Button { cover = .note } label: {
            NoteIcon(written: model.shownNote != nil)
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.text)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.press)
        .glassEffect(.regular.interactive(), in: Circle())
        .accessibilityLabel(model.shownNote == nil ? "Add note" : "Edit note")
        .largeWhenHeld(model.shownNote == nil ? "Add note" : "Edit note", model.shownNote == nil ? "square.and.pencil" : "pencil.line")
        // Until then Log set is the one solid button on the page.
        let ready = model.nothingLeftToLog
        Button {
            finish()
        } label: {
            FinishIcon(ready: ready)
                .font(.body.weight(.semibold))
                .foregroundStyle(ready ? Theme.onText : Theme.text)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.press)
        .glassEffect(ready ? .regular.tint(Theme.text).interactive() : .regular.interactive(), in: Circle())
        .animation(reduceMotion ? nil : Theme.snappy, value: ready)
        .coachMark(.finish, radius: 22)
        .accessibilityLabel("Finish workout")
        .largeWhenHeld("Finish workout", "flag.checkered")
    }

    /// Rest running: the ring and the time left; compact, the ring alone. Otherwise today's date; compact, the day. One
    /// pill of glass for both, and one gives way to the other in it.
    private func barLeading(_ facts: BarFacts, open: CGFloat, tools: CGFloat) -> some View {
        let resting = model.prefs.restTimer && model.restEnds != nil
        let over = resting ? nil : restOver
        let date = model.sessionDate.date()
        return Button { cover = .rest } label: {
            ZStack {
                if resting {
                    barRest(open).transition(Theme.change)
                } else if let over {
                    // The compact bar beside the tools has little room (some 50 pt for the name on a small phone), so the
                    // time takes no more than the ring, whatever the name is. With a wider one the name got smaller, or
                    // broke into two lines, the moment a rest ran out.
                    let small = smallTime ? tools : 0
                    RestOverText(since: over, words: facts.overWords ? open : 0,
                                 size: between(barSize(.subheadline), barSize(.caption1), small))
                        .padding(.horizontal, between(between(10, 5, small), 14, open))
                        .frame(minHeight: 44)
                        // Larger than its words: the pill is still closing in from the ring's width as it goes, a little
                        // smaller by the moment.
                        .background { Theme.restOverFill.padding(.horizontal, -80).padding(.vertical, -20) }
                        .transition(Theme.change)
                } else {
                    barDate(date, short: facts.shortDate, open: open).transition(Theme.change)
                }
            }
            .foregroundStyle(Theme.text)
            // As wide with the time after a rest as with the ring, so the name beside it keeps its lines.
            // Never past 90: the bar's text stops growing at the usual size, and a wider pill cut "Push" to "P" beside it.
            .frame(minWidth: between(44, min(barLeast, 90), open), minHeight: 44)
            // Beside a long workout name the time was cut off at both ends.
            .fixedSize(horizontal: true, vertical: false)
            .clipShape(Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.press)
        .allowsHitTesting(resting)
        .glassEffect(.regular.interactive(), in: Capsule())
        .coachMark(resting ? .rest : nil, radius: 22)
        .accessibilityLabel(resting ? "Rest timer" : over != nil ? "Rest over" : date.formatted(date: .complete, time: .omitted))
        .accessibilityValue(resting ? "\(RestFormat.spoken(model.restRemaining)) left" : "")
        .accessibilityHint(resting ? "Opens the timer" : "")
        .largeWhenHeld(resting ? "\(RestFormat.clock(model.restRemaining)) left" : over != nil ? "Rest over" : date.formatted(date: .abbreviated, time: .omitted),
                       resting || over != nil ? "timer" : "calendar")
        .accessibilityRemoveTraits(resting ? [] : .isButton)
    }

    /// Counting on after a rest, until the next set is logged.
    private var restOver: Date? { model.prefs.restTimer ? model.restOverSince : nil }

    /// "Rest over" stands before the time only at the top of the page, and where the name keeps its size beside it.
    private var roomForOverWords: Bool {
        !longTitle && barWords(titleText, .headline) * 0.92 <= nameRoom(beside: overWordsWidth)
    }

    private var overWordsWidth: CGFloat { barWords("Rest over", .subheadline) + 6 + barWords("+0:00", .subheadline) + 30 }

    private func barRest(_ open: CGFloat) -> some View {
        HStack(spacing: 0) {
            RestRing(size: 16, lineWidth: 2.5, track: Theme.text.opacity(0.3))
            DrawsOut(share: open, from: .leading) {
                Text(RestFormat.clock(model.restRemaining))
                    .font(.subheadline.weight(.semibold))
                    .fontDesign(.rounded)
                    .monospacedDigit()
                    .contentTransition(.digits("\(model.restRemaining)"))
                    .animation(Theme.snappy, value: model.restRemaining)
                    .fixedSize()
                    .padding(.leading, 8)
            }
            .clipped()
            .opacity(barSeen(open))
        }
        .padding(.horizontal, between(14, 16, open))
        .frame(minHeight: 44)
    }

    private func barDate(_ date: Date, short: Bool, open: CGFloat) -> some View {
        // A workout name that needs it takes the weekday's room.
        let words = date.formatted(short ? Self.monthDay : Self.weekdayMonthDay)
        let day = "\(model.sessionDate.day)"
        return HStack(alignment: .firstTextBaseline, spacing: 0) {
            if words.hasSuffix(" " + day) {
                // The number stays, and "Fri, Dec" draws out from under it as the page comes back to its top. Rolled over
                // each other, the two dates stood cut in half on top of one another all the way.
                DrawsOut(share: open, from: .trailing) {
                    Text(words.dropLast(day.count + 1) + "\u{00A0}").fixedSize()
                }
                .clipped()
                .opacity(barSeen(open))
                Text(day)
                DrawsOut(share: 1 - open, from: .leading) { ordinalMark(model.sessionDate.day).fixedSize() }
                    .clipped()
                    .opacity(barSeen(1 - open))
            } else {
                // The day comes first here ("31 Dec"): one closes as the other opens, side by side.
                DrawsOut(share: open, from: .leading) { Text(words).fixedSize() }
                    .clipped()
                    .opacity(barSeen(open))
                DrawsOut(share: 1 - open, from: .leading) {
                    Text("\(day)\(ordinalMark(model.sessionDate.day))").fixedSize()
                }
                .clipped()
                .opacity(barSeen(1 - open))
            }
        }
        .font(.subheadline.weight(.semibold))
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, between(8, 14, open))
        .frame(minHeight: 44)
    }

    /// A workout name that needs more room in the top bar than "Push" or "Full body" does. The closed iPhone Duo has
    /// that room: its buttons stand at the side.
    private var longTitle: Bool { titleText.count > (barWidth < 380 || typeSize > .large ? 9 : 18) && !screen.wide && !buttonsOnSide }

    /// The st/nd/rd/th of "20th", raised small. After a letter of no width, so it stands on the number's own line.
    private func ordinalMark(_ day: Int) -> Text {
        let suffix: String
        switch (day % 10, day % 100) {
        case (_, 11...13): suffix = "th"
        case (1, _): suffix = "st"
        case (2, _): suffix = "nd"
        case (3, _): suffix = "rd"
        default: suffix = "th"
        }
        return Text("\u{200B}\(Text(suffix).font(.caption2.weight(.semibold)).baselineOffset(6))")
    }

    /// The time after a rest gets smaller in the compact bar, where the two buttons share its row.
    private var smallTime: Bool { !buttonsOnSide }
    private var smallPhone: Bool { barWidth < 380 && !buttonsOnSide }

    private var nameInset: CGFloat { longTitle ? (barWidth < 380 ? 8 : 11) : 14 }

    private static let monthDay = Date.FormatStyle.dateTime.month(.abbreviated).day()
    private static let weekdayMonthDay = Date.FormatStyle.dateTime.weekday(.abbreviated).month(.abbreviated).day()

    private var barButtonsRoom: CGFloat { buttonsOnSide ? 0 : 104 }

    /// How wide `text` is in the bar, where words stop growing at the usual size.
    private func barWords(_ text: String, _ style: UIFont.TextStyle) -> CGFloat {
        BarNameFit.width(text, barSize(style))
    }

    private func barSize(_ style: UIFont.TextStyle) -> CGFloat {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(min(typeSize, .large)))
        return UIFont.preferredFont(forTextStyle: style, compatibleWith: traits).pointSize
    }

    /// The date without its weekday: beside a long name, on a small phone, and beside any name that would have to get
    /// smaller for "Thu". "Push" stood on a small phone at half its size.
    private var shortDate: Bool {
        if longTitle || smallPhone { return true }
        let date = barWords(model.sessionDate.date().formatted(Self.weekdayMonthDay), .subheadline) + 28
        return barWords(titleText, .headline) > nameRoom(beside: date)
    }

    /// What the top of the page leaves the name next to a pill this wide: without the gaps, the place icon and its gap.
    private func nameRoom(beside pill: CGFloat) -> CGFloat {
        barWidth - 2 * screen.margin - max(90, pill) - barButtonsRoom - 24 - 50 - 8
    }

    /// The name's lines and its two sizes, for the room this bar leaves it at the top of the page and scrolled down.
    private var nameFit: BarNameFit {
        func width(_ text: String) -> CGFloat { barWords(text, .subheadline) }
        let category = UIContentSizeCategory(min(typeSize, .large))
        let row = barWidth - 2 * screen.margin, over = restOver != nil, tiny = longTitle && barWidth < 380
        // The widest thing the pill at the start of the row shows, so a rest that starts or ends leaves the name alone.
        let date = model.sessionDate.date().formatted(shortDate ? Self.monthDay : Self.weekdayMonthDay)
        // The words "Rest over" stand only at the top of the page, but the bar may be on its way there.
        let long = max(width(date) + 28, over && roomForOverWords ? overWordsWidth : 0)
        let short: CGFloat = over && !smallTime ? 68 : 50
        return BarNameFit.of(titleText, category: category, tiny: tiny,
                             full: nameRoom(beside: long),
                             // The gaps, the calculator and chart. The name's own glass is in it.
                             small: row - short - barButtonsRoom - 108 - 4, inset: nameInset)
    }

    /// The workout name and its place icon; compact, the two get a glass border of their own.
    private func barTitle(_ fit: BarNameFit, open: CGFloat, tools: CGFloat) -> some View {
        // The place icon steps aside for the calculator and chart; back at the top it returns.
        let place = 1 - tools
        return HStack(spacing: 0) {
            Button { cover = .options } label: {
                // A long name goes over two or three lines, never "...". One word gets smaller instead.
                BarName(lines: fit.lines, size: between(fit.full, fit.small, tools))
                    .foregroundStyle(Theme.text)
                    .rolls(fit.lines, alignment: .center)
            }
            .buttonStyle(FluidButtonStyle(haptic: false, word: true))
            .accessibilityLabel("Workout options")
            .accessibilityValue(titleText)
            .accessibilityHint("Opens the list of changes for this workout")
            .largeWhenHeld(titleText, "dumbbell")
            // Put in and taken out only where it has no width, so the row never jumps by it.
            if place > 0 {
                placeMenu
                    .scaleEffect(between(0.6, 1, place))
                    .opacity(barSeen(place))
                    .frame(width: Theme.tap * place)
                    .padding(.leading, 6 * place)
                    .allowsHitTesting(!barHoldsTools)
                    .accessibilityHidden(barHoldsTools)
            }
        }
        .padding(.leading, fit.inset * (1 - open))
        .padding(.trailing, fit.inset * tools)
        .frame(minHeight: 44)
        .glassEffect(barCompact ? .regular.interactive() : .identity, in: Capsule())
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
                    .contentTransition(.digits("\(model.restRemaining)"))
                    .animation(Theme.snappy, value: model.restRemaining)
            }
            .foregroundStyle(Theme.text)
        }
        .coachMark(.rest, radius: 22)
        .accessibilityLabel("Rest timer")
        .accessibilityValue("\(RestFormat.spoken(model.restRemaining)) left")
        .accessibilityHint("Opens the timer")
    }

    private func cardioLogger(_ name: String) -> some View {
        let logged = model.todayCardio.filter { model.key($0.name) == model.key(name) }
        let finishes = model.nothingLeftToLog
        return VStack(spacing: 12) {
            if let last = logged.last {
                // From the top: Undo stays where it is when the line beside it gets longer or shorter.
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Label(logged.count == 1 ? "Logged" : "\(logged.count) logged", systemImage: "checkmark.circle.fill")
                            .font(.headline)
                        Text(last.summary).font(.subheadline)
                    }
                    Spacer()
                    Button("Undo") {
                        undos.tapped()
                        withAnimation(reduceMotion ? nil : undos.pace) { model.undoCardio(named: name) }
                    }
                        .buttonStyle(.glassCapsule).felt()
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(UndoTaps.space)) } action: { undos.spot = $0 }
                        .accessibilityLabel("Undo last cardio")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .transition(Theme.unfold)
            }
            CardioForm(name: name, standalone: false, logged: !logged.isEmpty, tight: lowPage,
                       skipTo: finishes ? nil : model.workoutNextName, onSkip: { turnPage(forward: true) },
                       onFinish: finishes ? { finishFromPage() } : nil,
                       last: model.lastBout(name, before: model.currentEntry) ?? model.lastBout(name), timed: !model.isSample,
                       saysLast: !lowPage || columns || typeSize > .xLarge || model.workoutSteps.count < 2,
                       host: .workout, session: model.sessionID) { entry in
                undos.tapped(guarding: false)
                withAnimation(reduceMotion ? nil : undos.pace) { model.logCardio(entry) }
            }
        }
        .coordinateSpace(.named(UndoTaps.space))
        .overlay(alignment: .topLeading) { UndoGuard(taps: undos, shown: !logged.isEmpty) }
        .onChange(of: finishes, initial: true) { _, now in if now { undos.finishCame() } }
    }

    /// The exercise name. Swipe sideways to move through today's workout.
    private var pager: some View {
        VStack(alignment: .leading, spacing: 2) {
            header
            if showsCount, let index = model.workoutIndex {
                let line = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                                                        : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 10))
                line {
                    count(index)
                    // In a place of its own that starts after the count: as the exercise changed, the old line and the
                    // new one ran across "Exercise 2 of 6".
                    AnyView(ZStack(alignment: .leadingFirstTextBaseline) { besideCount }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .clipShape(AfterCount()))
                }
                .font(.subheadline)
                // Moves as one line when the name above takes more or fewer lines: the count was torn apart, its number
                // left behind.
                .geometryGroup()
                .transition(Theme.unfold)
            }
            if let name = model.current {
                let partners = superset(of: name).filter { model.key($0) != model.key(name) }
                if !partners.isEmpty {
                    // Which exercise Log set moves on to, so the round is never a surprise.
                    Label {
                        Text("Superset with \(partners.formatted(.list(type: .and)))")
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "link")
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.text)
                    .id("superset-" + name)
                    .transition(Theme.transition(.push(way)))
                }
            }
        }
    }

    /// "Set 2 of 3 · Exercise 5 of 5". Each half says what it counts ("6 of 6" alone was read as sets) and changes by
    /// itself. The largest text sizes: a line for each, on a screen both together are wider than.
    private func count(_ index: Int) -> some View {
        let tall = typeSize.isAccessibilitySize
        let halves = tall ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                          : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 0))
        let set = setWords, steps = model.workoutSteps.count
        return halves {
            if let set {
                // Only the digit changes from set to set.
                Text(set)
                    .fontWeight(.semibold)
                    .foregroundStyle(Theme.text)
                    .rolls(set)
                    .fixedSize(horizontal: !tall, vertical: true)
            }
            if steps > 1 {
                let exercise = (set == nil || tall ? "" : " \u{00B7} ") + "Exercise \(index + 1) of \(steps)"
                Text(exercise)
                    .foregroundStyle(Theme.mid)
                    .rolls(exercise)
                    .fixedSize(horizontal: !tall, vertical: true)
            }
        }
        .monospacedDigit()
        .animation(reduceMotion ? nil : Theme.snappy, value: index)
        .animation(reduceMotion ? nil : undos.pace, value: set)
        .accessibilityHidden(true)
    }

    /// The set on the tiles, out of the plan's or last time's number of sets. One past that has no total, and while the
    /// main button leads to the next exercise there is no next set to count. Nil for cardio.
    private var setWords: String? {
        guard let name = model.current, cardioSpec(name) == nil else { return nil }
        if model.warmupMode { return "Warm-up \((model.warmupEditing ?? model.currentWarmups.count) + 1)" }
        let done = model.currentSets.count, target = model.target
        if let drop = model.dropNumber { return "Set \(done), drop \(drop)" }
        if case .next = mainAction { return "\(Format.setCount(done)) done" }
        return done < target ? "Set \(done + 1) of \(target)" : "Set \(done + 1)"
    }

    /// Cardio that is the whole workout has nothing to count.
    private var showsCount: Bool { model.workoutSteps.count > 1 || setWords != nil }

    /// The superset `name` is in, or will be in once the drop under way is saved.
    private func superset(of name: String) -> [String] {
        guard let droppedSupersets else { return model.superset(of: name) }
        return droppedSupersets.first { $0.contains { model.key($0) == model.key(name) } } ?? []
    }

    /// Only a sideways drag on the name turns the page; an upright one scrolls. Taps share the same band with swipes.
    private func liftSwipe(_ now: LiftName) -> LiftSwipe {
        LiftSwipe(slide: liftSlide, now: now, beside: {
            (model.workoutName(forward: false).map(properName), model.workoutName(forward: true).map(properName))
        }, turn: { turnPage(forward: $0) })
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .center, spacing: 4) {
                if let name = model.current {
                    let now = LiftName(name: name, prefix: namePrefix)
                    liftNames(now)
                        // The name owns touches (at least 44 pt tall and 88 pt wide) plus a band just past its
                        // last letter, so a swipe that starts a little right of the name still changes exercise.
                        // Further right belongs to the tab pager, so a swipe there changes tabs.
                        .frame(minWidth: Theme.tap * 2, minHeight: Theme.tap, alignment: .leading)
                        .padding(.vertical, 4)
                        .padding(.trailing, Self.nameSwipeReach)
                        .coachMark(.exercise)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            guard !HoldGate.justHeld else { return }
                            if trashShown { hideTrash() } else { cover = .picker }
                        }
                        // Hold still: the trash pops in beside the name (a moving finger still swipes or scrolls).
                        .gesture(HoldToDrag(minimumDuration: 0.4, coordinateSpace: .local, began: { _ in
                            guard cardioSpec(name) == nil else { return }
                            withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.62)) {
                                trashShown = true
                            }
                        }, changed: { _ in }, ended: { _ in }))
                        .scaleEffect(trashShown ? 0.97 : 1, anchor: .leading)
                        .gesture(liftSwipe(now))
                        // With nothing to go to on either side, a swipe here changes tabs too.
                        .reservesHorizontalDrag(model.workoutName(forward: true) != nil || model.workoutName(forward: false) != nil)
                        // Takes back the band's room in the layout: the name wraps where it did, and the buttons
                        // beside it (drawn above) keep their taps.
                        .padding(.trailing, -Self.nameSwipeReach)
                        .transition(Theme.transition(.push(way)))
                        // One element, also while two names share the line.
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(namePrefix + name)
                        .accessibilityAddTraits([.isHeader, .isButton])
                        .accessibilityAction { if trashShown { hideTrash() } else { cover = .picker } }
                        .accessibilityHint("Tap to change exercise or swipe for the next or previous exercise")
                        .accessibilityIdentifier("workout.exercise")
                        // Where it is in today's workout ("Set 2 of 3, Exercise 2 of 5"), read with the swipe up/down hint.
                        .accessibilityValue(placeInWorkout)
                        .accessibilityAction(named: "Delete \(name) from today") { trash(name) }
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
                    .buttonStyle(.press)
                }

                if let name = model.current, cardioSpec(name) == nil {
                    Follows { headerTools(name) }
                }
            }

        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: {
            headerWidth = $0
            liftSlide.span = $0
        }
        .animation(reduceMotion ? nil : Theme.spring, value: model.current)
        .sensoryFeedback(.impact(weight: .medium), trigger: trashShown) { _, new in new }
        // The trash goes away by itself: another exercise, a card opening, or a few seconds untouched.
        .onChange(of: model.current) { _, _ in hideTrash() }
        .task(id: trashShown) {
            guard trashShown else { return }
            try? await Task.sleep(for: .seconds(5))
            hideTrash()
        }
    }

    /// Where the calculator and chart sit beside the name. They scroll with it, and stand in the top bar (`barTools`) once
    /// they have gone under it. Growing out of nothing here as the page came back to its top, they made a second set of
    /// buttons in motion beside the ones shrinking in the bar. After a hold, a red trash stands in their place.
    private func headerTools(_ name: String) -> some View {
        ZStack(alignment: .trailing) {
            HStack(spacing: 0) {
                if !tilesOpenCalculator { calculatorButton(name, inBar: false).transition(Theme.grow(.trailing)) }
                chartButton(name, inBar: false)
            }
            .grown(!trashShown, .trailing)
            .allowsHitTesting(!trashShown)
            .accessibilityHidden(barHoldsTools)
            if trashShown {
                Button { trash(name) } label: {
                    Image(systemName: "trash.fill")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(Color.red, in: Circle())
                        .shadow(color: .black.opacity(0.3), radius: 6, y: 2)
                        .frame(width: Theme.tap, height: Theme.tap)
                        .contentShape(Circle())
                }
                .buttonStyle(.press)
                .transition(Theme.grow())
                .accessibilityLabel("Delete \(name) from today")
            }
        }
        .frame(width: toolsWidth, height: Theme.tap, alignment: .trailing)
    }

    /// The room beside the name. The name is cut where it begins, so both go by this.
    private var toolsWidth: CGFloat { tilesOpenCalculator ? Theme.tap : Theme.tap * 2 }

    /// Est. 1RM under the tiles opens the calculator, so a button for it beside the name only takes room from the name.
    /// The same through warm-ups, so the name keeps its lines. In the top bar the button stays: Est. 1RM has scrolled away.
    private var tilesOpenCalculator: Bool {
        model.current.map(model.showsOneRM) == true && model.draft.measure == nil
    }

    private func calculatorButton(_ name: String, inBar: Bool) -> some View {
        Button { cover = .calculator } label: {
            toolIcon(inBar: inBar) { CalculatorGlyph() }
        }
        .buttonStyle(.press)
        .accessibilityLabel("1RM calculator")
        .accessibilityHint("Opens the calculator with the weight and reps on the tiles")
    }

    private func chartButton(_ name: String, inBar: Bool) -> some View {
        Button { route.progressExercise = name } label: {
            toolIcon(inBar: inBar) {
                Image(systemName: "chart.line.uptrend.xyaxis").font(.system(size: 15, weight: .semibold))
            }
        }
        .buttonStyle(.press)
        .accessibilityLabel("Progress for \(name)")
    }

    /// Beside the name each icon stands on a disc, like Note above it; in the bar the two share one glass, so they have none.
    private func toolIcon(inBar: Bool, @ViewBuilder _ icon: () -> some View) -> some View {
        icon()
            .foregroundStyle(Theme.text)
            .frame(width: 40, height: 40)
            .background {
                if !inBar { Circle().fill(Theme.tile) }
            }
            .frame(width: inBar ? 40 : Theme.tap, height: Theme.tap)
            .contentShape(Circle())
    }

    /// iPhone, scrolled down, on a lifting exercise: the calculator and chart are in the top bar.
    private var barHoldsTools: Bool {
        usesMorphBar && barCompact && model.current.map { cardioSpec($0) == nil } == true
    }

    private func hideTrash() {
        guard trashShown else { return }
        withAnimation(reduceMotion ? nil : Theme.snappy) { trashShown = false }
    }

    /// Nothing is asked: Undo brings back all of it.
    private func trash(_ name: String) {
        hideTrash()
        deleteExercise(name)
    }

    private var shownSetDelete: Deletion? { deletedSet.flatMap { model.canUndo($0) ? $0 : nil } }

    /// The exercise just deleted, while its Undo would still put it back: any other change to the log ends it.
    private var shownDelete: DeletedExercise? { deletedExercise.flatMap { model.canUndoDelete($0) ? $0 : nil } }

    private var shownLogAll: LoggedAll? { loggedAll.flatMap { model.canUndoLogAll($0) ? $0 : nil } }

    /// Every set left of an exercise, from its menu in the list.
    private func logAll(_ name: String, _ sets: [SetInput]) {
        leavingCards.finish()
        withAnimation(reduceMotion ? nil : Theme.spring) {
            guard let logged = model.logAll(name, sets) else { return }
            deletedExercise = nil
            switchedExercise = nil
            deletedSet = nil
            loggedAll = logged
        }
    }

    private var shownSwitch: SwitchedExercise? { switchedExercise.flatMap { model.canUndoSwitch($0) ? $0 : nil } }

    private var shownWorkoutSwitch: SwitchedWorkout? { switchedWorkout.flatMap { model.canUndoSwitch($0) ? $0 : nil } }

    private func switchWorkout(to name: String) {
        // A place just picked belongs to the workout before the switch too: Undo comes after it.
        placePick.finish()
        effortPick.finish()
        withAnimation(reduceMotion ? nil : Theme.spring) {
            guard let switched = model.switchWorkout(to: name) else { return }
            deletedExercise = nil
            deletedSet = nil
            switchedExercise = nil
            loggedAll = nil
            switchedWorkout = switched
        }
    }

    /// Edit name: renames, or asks first when the new name is another exercise you have (the two would become one).
    private func editName(_ name: String, to typed: String) {
        let new = properName(cleanExerciseName(typed))
        guard !new.isEmpty else { return }
        let k = model.key(new)
        if k != model.key(name), let other = (model.next + model.allNames).first(where: { model.key($0) == k }) {
            cover = .mergeNames(name, other)
        } else {
            withAnimation(reduceMotion ? nil : Theme.spring) { model.renameWithUndo(name, to: new, merged: false) }
        }
    }

    private func deleteExercise(_ name: String) {
        let key = model.key(name)
        guard !leavingCards.keys.contains(key) else { return }
        // The list closes first. The rest takes several frames and waits for that.
        let time = reduceMotion ? 0 : 0.24
        leavingCards.delete(key, after: time + 0.02, moving: reduceMotion ? nil : .smooth(duration: time),
                            back: reduceMotion ? nil : Theme.spring) {
            withAnimation(Theme.spring) {
                guard let deleted = model.deleteExerciseForUndo(name) else { return false }
                deletedExercise = deleted
                deletedSet = nil
                switchedExercise = nil
                return true
            }
        }
    }

    private func switchExercise(_ name: String, to pick: String) {
        withAnimation(reduceMotion ? nil : Theme.spring) {
            guard let switched = model.switchExercise(name, to: pick) else { return }
            deletedExercise = nil
            deletedSet = nil
            switchedExercise = switched
        }
    }

    /// "Bench deleted" or "Superset made" with Undo, along the bottom for a few seconds. Under the list, a superset's
    /// Undo came in behind the tab bar.
    private var undoBar: some View {
        ZStack(alignment: .bottom) {
            if let deleted = shownDelete {
                UndoBar(text: "\(deleted.name) deleted", icon: "trash", label: "Undo delete \(deleted.name)", id: deleted.id,
                        seconds: 10, margin: screen.margin) {
                    withAnimation(reduceMotion ? nil : Theme.spring) {
                        leavingCards.keys.remove(model.key(deleted.name))
                        model.undoDeleteExercise(deleted)
                        deletedExercise = nil
                    }
                } dismiss: { id in
                    if deletedExercise?.id == id { deletedExercise = nil }
                }
                .transition(Theme.grow(.bottom))
            } else if let deleted = shownSetDelete {
                DeletionUndoBar(deleted: deleted, margin: screen.margin) { deletedSet = nil }
                    .transition(Theme.grow(.bottom))
            } else if let switched = shownSwitch {
                UndoBar(text: "Switched to \(switched.to)", icon: "arrow.left.arrow.right",
                        label: "Undo, back to \(switched.from)", id: switched.id, seconds: 10, margin: screen.margin) {
                    withAnimation(reduceMotion ? nil : Theme.spring) {
                        model.undoSwitch(switched)
                        switchedExercise = nil
                    }
                } dismiss: { id in
                    if switchedExercise?.id == id { switchedExercise = nil }
                }
                .transition(Theme.grow(.bottom))
            } else if let switched = shownWorkoutSwitch {
                UndoBar(text: "Switched to \(switched.to)", icon: "arrow.left.arrow.right",
                        label: "Undo, back to the workout before", id: switched.id, seconds: 10, margin: screen.margin) {
                    withAnimation(reduceMotion ? nil : Theme.spring) {
                        model.undoSwitch(switched)
                        switchedWorkout = nil
                    }
                } dismiss: { id in
                    if switchedWorkout?.id == id { switchedWorkout = nil }
                }
                .transition(Theme.grow(.bottom))
            } else if let logged = shownLogAll {
                UndoBar(text: "\(logged.name): \(Format.setCount(logged.count)) logged", icon: "checkmark",
                        label: "Undo, \(logged.name) as it was", id: logged.id, seconds: 10, margin: screen.margin) {
                    withAnimation(reduceMotion ? nil : Theme.spring) {
                        model.undoLogAll(logged)
                        loggedAll = nil
                    }
                } dismiss: { id in
                    if loggedAll?.id == id { loggedAll = nil }
                }
                .transition(Theme.grow(.bottom))
            } else if let renamed = model.shownRenameUndo {
                RenameUndoBar(renamed: renamed, margin: screen.margin).transition(Theme.grow(.bottom))
            } else if let change = model.supersetUndo {
                UndoBar(text: change.title, icon: "link", label: "Undo \(change.title.lowercased())", id: change.id,
                        seconds: 10, margin: screen.margin) {
                    withAnimation(reduceMotion ? nil : Theme.snappy) { model.undoSuperset() }
                } dismiss: { model.clearSupersetUndo($0) }
                // Out of the tab bar under it.
                .transition(Theme.grow(.bottom))
            }
        }
        // No bounce: it comes in under a list that has just come to rest.
        .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: model.supersetUndo?.id)
    }

    /// How far right of the exercise name a sideways swipe still changes exercise instead of tabs.
    private static let nameSwipeReach: CGFloat = 32

    /// The name showing, and under a finger the one beside it.
    private func liftNames(_ now: LiftName) -> some View {
        LiftNames(slide: liftSlide, now: now, span: headerWidth,
                  room: max(0, headerWidth - (cardioSpec(now.name) == nil ? toolsWidth + 8 : 0))) { lift in
            headerName(lift)
                .font((crowded ? lift.name.count > 26 ? Font.title3 : .title2 : snug ? .title : .largeTitle).bold().leading(.tight))
                .fontDesign(.rounded)
                .multilineTextAlignment(.leading)
                .lineLimit(3).minimumScaleFactor(0.6)
                .fixedSize(horizontal: false, vertical: true)
                // "WARM-UP - " comes and goes: the whole name changes, since its lines break elsewhere.
                .rolls(lift.prefix)
                // Changed without a swipe (Skip, the list), it is pushed out by the next one.
                .id(lift.name)
                .transition(Theme.transition(.push(way)))
        }
    }

    /// The exercise name; in warm-up mode "WARM-UP - Bench Press", the prefix in the warm-up colour.
    private func headerName(_ lift: LiftName) -> Text {
        guard !lift.prefix.isEmpty else { return Text(lift.name) }
        return Text("\(Text(lift.prefix).foregroundStyle(Theme.accentInk))\(lift.name)")
    }

    private var namePrefix: String {
        guard model.warmupMode else { return "" }
        return model.warmupEditing == nil ? "WARM\u{2011}UP\u{00A0}- " : "EDIT WARM\u{2011}UP\u{00A0}- "
    }

    private var placeInWorkout: String {
        guard let i = model.workoutIndex else { return "" }
        let steps = model.workoutSteps.count
        return [setWords, steps > 1 ? "Exercise \(i + 1) of \(steps)" : nil].compactMap { $0 }.joined(separator: ", ")
    }

    /// There is an exercise after this one. The one skipped stays in the list, to come back to.
    private var canSkip: Bool { model.current != nil && model.workoutNextName != nil }

    private func turnPage(forward: Bool) {
        way.forward = forward
        withAnimation(reduceMotion ? nil : Theme.spring) { model.pageWorkout(forward: forward) }
    }

    /// What the same set was last time, with the rep range card under it. The card brings its own gap, so nothing jumps
    /// as it starts to open.
    private var lastTime: some View {
        VStack(alignment: .leading, spacing: 0) {
            lastRow.modifier(KeepsHeight(on: steadyPage))
            if rangeOpen, !model.warmupMode, let name = model.current, model.draft.measure == nil {
                AnyView(rangeCard(name))
                    .modifier(RangeFold(place: rangePlace, gap: rangeGap))
                    .transition(Theme.unfold)
            }
        }
    }

    /// What the same set was last time, the number to lift against.
    @ViewBuilder
    private var lastRow: some View {
        let number = model.currentSets.count + 1
        let last = model.last
        let before = last.flatMap { number <= $0.sets.count ? $0.sets[number - 1] : nil }
        // At another weight than last time's, a set at that weight is the one to compare with, once there is one.
        let best = before.flatMap { model.bestHere(than: $0) }
        let previous = (best ?? before).map(shortSet)
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) :
            AnyLayout(HStackLayout(alignment: .lastTextBaseline, spacing: 8))
        layout {
            // The same words in each case, so they change in place. "To beat" is one line: the tiles above already
            // are this time, so only the number to beat is shown.
            let warmup = (model.warmupEditing ?? model.currentWarmups.count) + 1
            let from = model.droppedFrom
            comparison(from != nil ? "Dropped from" : model.warmupMode ? "Warm-up \(warmup):" : previous == nil ? "Set \(number)"
                           : best.map { "Best at \(jsNumber(model.displayWeight($0.weight)?.value ?? 0))" } ?? "To beat",
                       model.warmupMode ? (model.needsWeight ? model.draft.repsPhrase : shortSet(model.draft)) : from.map(shortSet) ?? previous ?? "First time",
                       is: from == nil && !model.warmupMode && best != nil ? "best" : nil, .lead)
            // What stands beside it takes over in place too: a line runs across from one to the next.
            if model.warmupMode {
                if let editing = model.warmupEditing {
                    // Changing a warm-up that was really a working set: one tap makes it set 1.
                    Button {
                        makeWorking(editing, leaving: true)
                    } label: {
                        VStack(spacing: 5) {
                            Text("Not a warm-up?").font(.subheadline.weight(.medium))
                            Text("Make set 1")
                                .font(.headline)
                                .modifier(TapPill())
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.fluid)
                    .transition(Theme.change)
                    .accessibilityLabel("Make this warm-up a regular set")
                } else {
                    comparison("Then set \(number):", model.workingSet.map(shortSet) ?? "—")
                        .transition(Theme.change)
                }
            }
            if !model.warmupMode, let deleted = deletedHere, deleted.fromTiles {
                Button { undoWarmupDelete() } label: {
                    VStack(spacing: 5) {
                        Text("Warm-up deleted").font(.subheadline.weight(.medium))
                        Text("Undo")
                            .font(.headline)
                            .modifier(TapPill())
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.fluid)
                .transition(Theme.change)
                .accessibilityLabel("Undo delete warm-up")
            } else if !model.warmupMode, let name = model.current, model.draft.measure == nil {
                // The rep range, changed right here: tap to open its steppers under this row.
                let range = model.repRange(name)
                Button {
                    if rangePlace.opens { closeRange() } else { openRange() }
                } label: {
                    VStack(spacing: 5) {
                        Text("Range").font(.footnote.weight(.medium)).foregroundStyle(Theme.mid)
                        Text("\(range.lowerBound)\u{2013}\(range.upperBound)")
                            .font(.subheadline.weight(.semibold))
                            .modifier(TapPill())
                            .contentTransition(.digits("\(range.lowerBound)\u{2013}\(range.upperBound)"))
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.press)
                .transition(Theme.change)
                .accessibilityLabel("Rep range, \(range.lowerBound) to \(range.upperBound) reps")
                .accessibilityHint(rangeOpen ? "Hide" : "Change the rep range")
            }
            if model.prefs.oneRMOn && !model.warmupMode && !model.currentAssisted && model.draft.measure == nil {
                // The estimate for the set on the tiles, moving with every change to the weight or reps.
                // Tap it for the calculator, filled in with this set.
                let set = model.displaySet(model.draft)
                Button { cover = .calculator } label: {
                    comparison(set.reps == 1 ? "1RM" : "Est. 1RM",
                               // Tired from the set before it, a drop says nothing about a one-rep max.
                               model.needsWeight || model.dropMode ? "\u{2014}" : shownOneRM(set).map { "\(jsNumber($0.rounded())) \(model.liftUnit)" } ?? "\u{2014}", .quiet)
                        .animation(reduceMotion ? nil : Theme.quick, value: model.draft)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.press)
                .transition(Theme.change)
                .accessibilityHint("Opens the 1RM calculator")
            }
        }
        .foregroundStyle(Theme.text)
        .monospacedDigit()
        .modifier(RangeSpot { rangePlace.row = $0.maxY })
        .background(alignment: .top) {
            // How tall the card will be, for `openRange`: never seen.
            if !rangeOpen, !model.warmupMode, let name = model.current {
                rangeCard(name)
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { rangePlace.card = $0 }
                    .hidden()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }

    /// Between the row with the range in it and the card, like every other gap on the page.
    private var rangeGap: CGFloat { pageGap }

    /// Opens the rep range under its row. Where the card would stand behind the tab bar (a long name on a small iPhone),
    /// the page moves up with it until the weight and reps are right under the top bar, so both show.
    private func openRange() {
        let place = rangePlace
        place.turn += 1
        place.opens = true
        // Half closed: it turns round where it is.
        guard !place.moves else { return moveRange() }
        let full = rangeGap + place.card
        let bottom = place.row + full + 8
        let target = min(max(0, place.tiles - 8), max(0, place.end + full - place.height)).rounded(.down)
        let fits = place.tiles >= place.y - 1 && bottom <= place.y + place.height
        let glides = !fits && place.height > 0 && abs(target - place.y) > 1
        let start = max(0, place.y)
        place.home = glides ? start : nil
        place.on = model.current
        place.full = full
        place.grown = 0
        // The card is laid out first, still closed, and so is the room for the page to move up in: a page that all fits
        // the screen can't be scrolled, and one scrolled to an edge would hold on to that edge as it grows.
        rangeOpen = true
        if glides {
            rangeRoom = full
            scrollPosition.scrollTo(y: start)
        }
        let turn = place.turn
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(34))
            guard place.turn == turn else { return }
            place.glide(from: start, to: glides ? target : start)
            moveRange()
        }
    }

    /// Closes the rep range; a page that moved up for it glides back.
    private func closeRange() {
        let place = rangePlace
        place.turn += 1
        place.opens = false
        guard !place.moves else { return moveRange() }
        let full = rangeGap + place.card
        let now = place.y
        // Back to where it was, or as far as the shorter page reaches.
        var home = max(0, place.end - (place.grown ?? full) - place.height)
        if place.on == model.current, let before = place.home { home = min(home, before) }
        place.full = full
        if place.grown == nil { place.grown = full }
        if now > home + 1 {
            rangeRoom = full
            place.glide(from: home.rounded(), to: now)
        } else {
            place.glide(from: now, to: now)
        }
        moveRange()
    }

    private func moveRange() {
        let shown = model.current
        rangePlace.move(at: reduceMotion, while: { model.current == shown }) { open in
            rangeRoom = 0
            if !open {
                rangeOpen = false
                rangePlace.home = nil
            }
        }
    }

    private func rangeCard(_ name: String) -> some View {
        // "Weight to add" in Settings, in the unit this exercise is shown in.
        let step = jsNumber(model.scale(for: name).shown(exerciseRule(model.settings, model.key(name), units: model.prefs.logUnit).increment))
        return VStack(alignment: .leading, spacing: 8) {
            // What the range does, in one line, so the steppers below make sense.
            Text("The reps you aim for on each set. When a set hits the top two workouts in a row, \(model.currentAssisted ? "the help goes down" : "it goes up") \(step) \(model.unit(name)) next time.")
                .font(.footnote)
                .foregroundStyle(Theme.mid)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
            RepRangeSteppers(name: name)
        }
        .padding(.horizontal, 16)
        .background(Theme.tile, in: Theme.squircleSmall)
    }

    /// How much a number under the tiles stands out: the set to beat leads, what stands beside it is quiet.
    private enum Standing { case lead, plain, quiet }

    /// `kind`: labels that say the same about another weight, and only roll their digits.
    private func comparison(_ label: String, _ value: String, is kind: String? = nil, _ standing: Standing = .plain) -> some View {
        VStack(spacing: standing == .lead ? 2 : 5) {
            Text(label).font(standing == .quiet ? .footnote.weight(.medium) : .subheadline.weight(.medium))
                .foregroundStyle(standing == .quiet ? Theme.mid : Theme.text)
                .contentTransition(.digits(label))
                .minimumScaleFactor(0.9)
            Text(value).font(standing == .lead ? .title2.bold() : standing == .quiet ? .subheadline.weight(.semibold) : .headline)
                // Another weight or unit for the same set rolls its digits.
                .contentTransition(.digits(value))
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.9)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        // Another set takes over whole.
        .id(kind ?? label)
        .transition(Theme.change)
    }

    /// Use the available width to include the unit in the comparison.
    private func shortSet(_ set: SetInput) -> String {
        if screen.wide { return Format.set(model.displaySet(set), units: model.liftUnit) }
        let times = " \u{00D7} "
        switch model.displayWeight(set.weight) {
        case let .number(n): return "\(jsNumber(n))\(times)\(set.repsText)"
        case .max: return "Max\(times)\(set.repsText)"
        case let .band(band): return "\(band.title)\(times)\(set.repsText)"
        case nil: return set.repsPhrase
        }
    }

    // MARK: Numbers

    /// RPE switch on: the RPE for the set about to be logged. Not in warm-up mode.
    @ViewBuilder
    private var rpeRow: some View {
        if model.prefs.rpeOn && !model.warmupMode {
            RPEStrip(selection: $model.draftRPE, target: model.current.flatMap(model.targetRPE))
                .dynamicTypeSize(...(snug ? DynamicTypeSize.large : .accessibility5))
                // Its room stays, so Drop set and Undo are where they were. The rating is the set's.
                .grown(!model.dropMode)
                .allowsHitTesting(!model.dropMode)
                .accessibilityHidden(model.dropMode)
                .transition(Theme.unfold)
        }
    }

    /// Both tiles at the height their contents need: no stretching to fill the screen.
    private var tiles: some View {
        HStack(spacing: Theme.near) {
            ValueTile(
                label: model.showsBand ? "Band" : model.draft.pair ? "\(model.liftUnit) each" : model.liftUnit,
                // A lift with no weight yet shows a dash, not a "0" that reads like a real value.
                value: model.needsWeight ? "\u{2013}" : Format.weight(model.displayWeight(model.draft.weight)),
                numeric: model.displayWeight(model.draft.weight)?.value ?? 0,
                labelAction: nil,
                tap: { cover = .wheel(.weight) },
                minus: { withAnimation(Theme.quick) { model.weightDown() } },
                plus: { withAnimation(Theme.quick) { model.weightUp() } },
                noun: model.showsBand ? "band" : "weight",
                spoken: spokenWeight,
                tapHint: model.showsBand ? "Choose the band’s color and thickness" : "Type the weight, or change its unit",
                dragBegin: {
                    guard let start = model.dragWeightStart else { return false }
                    weightDragStart = start
                    return true
                },
                dragApply: { steps in withAnimation(Theme.quick) { model.dragWeight(from: weightDragStart, steps: steps) } },
                tint: model.warmupMode ? Theme.warmup.opacity(0.16) : nil,
                platesAction: loadsPlates(model.current) && !model.draft.pair && !model.showsBand ? { cover = .wheel(.weight) } : nil,
                band: model.draftBand
            )
            let time = model.draft.measure
            ValueTile(
                label: time?.face.unit ?? "reps",
                value: model.draft.failure ? "Fail" : time?.face.value ?? model.draft.countText,
                numeric: model.draft.failure ? 0 : time?.value ?? model.draft.count,
                labelAction: nil,
                tap: { cover = .wheel(.reps) },
                minus: { withAnimation(Theme.quick) { model.repsDown() } },
                plus: { withAnimation(Theme.quick) { model.repsUp() } },
                noun: time?.noun ?? "reps",
                spoken: model.draft.repsPhrase,
                tapHint: time == nil ? "Type the reps, choose Failure, or count time" : "Type the \(time?.noun ?? "time"), or count reps",
                dragBegin: {
                    repsDragStart = max(model.draft.count, 1)
                    timeDragStart = model.draft.measure
                    return true
                },
                dragApply: { steps in
                    withAnimation(Theme.quick) { model.dragReps(from: repsDragStart, measure: timeDragStart, steps: steps) }
                },
                tint: model.warmupMode ? Theme.warmup.opacity(0.16) : nil
            )
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// "135 lb", "60 lb each", "Max", "Bodyweight": the weight tile's value for VoiceOver.
    private var spokenWeight: String {
        switch model.displayWeight(model.draft.weight) {
        case nil: return model.showsBand ? "No band chosen" : model.bodyweightOK ? "Bodyweight" : "No weight yet"
        case .max: return "Max"
        case let .band(band): return band.phrase
        case let .number(n): return "\(jsNumber(n)) \(model.liftUnit)\(model.draft.pair ? " each" : "")"
        }
    }

    // MARK: Sets so far

    /// Under the sets it is about, never over the top bar.
    @ViewBuilder
    private var saveProblem: some View {
        if model.saveBlocked != nil {
            SaveProblemCard()
                .padding(.horizontal, Theme.inset).padding(.vertical, Theme.block)
                .background(Theme.tile, in: Theme.squircle)
                .transition(Theme.unfold)
        }
    }

    @ViewBuilder
    private var todaysSets: some View {
        let sets = model.currentSets
        let warmups = warmupRows
        let undoable = undoOnTitle
            || shownRamp != nil
        if !sets.isEmpty || !warmups.isEmpty || undoable, let name = model.current {
            let exercise = model.currentExercise
            // The note button stands on the newest set, unless its row is full (RPE, 1RM, large text).
            let onRow = !sets.isEmpty && !columns && !model.prefs.rpeOn && !model.showsOneRM(name) && typeSize <= .xLarge
            VStack(alignment: .leading, spacing: 4) {
                if !onRow, columns || !sets.isEmpty { HStack {
                    // Beside the logging side it needs to say whose sets these are.
                    if columns {
                        Text(name).font(.headline).lineLimit(4).minimumScaleFactor(0.8).rolls(name).padding(.leading, 6)
                    } else {
                        lastSession
                    }
                    Spacer(minLength: 0)
                    // A note on the exercise itself (sets get theirs from tapping the set).
                    if !sets.isEmpty {
                        Button {
                            cover = .writeNote(.exercise(name, exercise?.note))
                        } label: {
                            NoteIcon(written: exercise?.note != nil)
                        }
                        .buttonStyle(GlassCircleStyle())
                        .transition(Theme.grow(.trailing))
                        .accessibilityLabel(exercise?.note == nil ? "Add a note to \(name)" : "Edit the note on \(name)")
                    }
                } }
                // The plan's own stands under the exercise's name already.
                if let note = exercise?.note, !sameNote(note, model.planNote(name)) {
                    Button {
                        cover = .writeNote(.exercise(name, note))
                    } label: {
                        Text(note)
                            .font(.body)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, onRow ? 6 : 0)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.press)
                    .transition(Theme.unfold)
                    .accessibilityLabel("Note: \(note)")
                    .accessibilityHint("Edit the note")
                }
                if !warmups.isEmpty || undoable { AnyView(warmupPills(warmups)).transition(Theme.unfold) }
                SetRows(sets: sets.map(model.displaySet), units: model.liftUnit, notes: exercise?.setNotes ?? [], onTap: { i in
                    // A row on its way out still takes taps: its set is gone, and its place may be another set's.
                    let now = model.currentSets
                    guard model.current == name, now.indices.contains(i), now[i] == sets[i] else { return }
                    cover = .edit(SetEdit(index: i, set: sets[i]))
                }, onDrop: { i, drop in
                    let now = model.currentSets
                    guard model.current == name, now.indices.contains(i), now[i] == sets[i], sets[i].drops.indices.contains(drop) else { return }
                    cover = .edit(SetEdit(index: i, set: sets[i].drops[drop], drop: drop))
                }, highlightCurrent: true, recordIndex: model.recordIndex(entry: model.currentEntry, model.current ?? ""),
                        rpes: model.prefs.rpeOn ? exercise?.rpes ?? [] : [], showsOneRM: model.showsOneRM(name),
                        gains: model.gains(name, sets),
                        newest: onRow ? AnyView(newestSetNote(name, hasNote: exercise?.note != nil)) : nil)
            }
            // The newest row's shape follows the card's corners, 8 pt inside them.
            .padding(.horizontal, onRow ? 16 : 12)
            .padding(.vertical, onRow ? 8 : 12)
            .foregroundStyle(Theme.text)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.tile, in: Theme.squircle)
            // As one piece: a row that came in while the card moved stood at its end place, over the suggestion above.
            .geometryGroup()
            .transition(Theme.unfold)
        }
    }

    /// Beside the note button: the sets of last time, which "+90 lb" on a row is measured against.
    private var lastSession: some View {
        let last = model.last
        let title = last.map { "Last time \u{00B7} \(Format.date($0.date))" } ?? "First time"
        let sets = last?.sets.map(model.displaySet) ?? []
        // A set never breaks over two lines, only between sets.
        let short = sets.map { Format.short($0).replacingOccurrences(of: " ", with: "\u{00A0}") }.joined(separator: ", ")
        let top = Text(title).foregroundStyle(Theme.mid)
        let words = title + short
        // One text, as `rolls` wants it.
        return (short.isEmpty ? top : Text("\(top)\n\(Text(short).fontWeight(.semibold))"))
            .font(.subheadline)
            .monospacedDigit()
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .rolls(words)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(last.map {
                (["Last time, " + Format.spokenDate(Format.date($0.date))]
                    + sets.map { Format.set($0, units: model.liftUnit) }).joined(separator: ", ")
            } ?? title)
    }

    /// On the newest set's row: a note on the exercise (a set gets its own from tapping it).
    private func newestSetNote(_ name: String, hasNote: Bool) -> some View {
        Button {
            cover = .writeNote(.exercise(name, model.currentExercise?.note))
        } label: {
            NoteIcon(written: hasNote)
                .font(.body.weight(.semibold))
                .frame(width: 40, height: Theme.tap)
                .contentShape(Rectangle())
        }
        .buttonStyle(.press)
        .accessibilityLabel(hasNote ? "Edit the note on \(name)" : "Add a note to \(name)")
        .foregroundStyle(Theme.text)
    }

    private var warmupRows: [(index: Int, set: SetInput)] {
        model.currentWarmups.enumerated().map { ($0.offset, $0.element) }
    }

    /// Warm-up mode: same screen, warm-up colour, the button logs warm-ups. No sheet.
    private func enterWarmupMode() {
        withAnimation(reduceMotion ? nil : Theme.spring) { model.setWarmupMode(true) }
    }

    private func logWarmupFromTiles() {
        if model.needsWeight { cover = .wheel(.weight); return }
        withAnimation(Theme.spring) { _ = model.logWarmupDraft() }
    }

    /// The warm-ups as one row of pills. Tap one to change it; hold it for the menu, which can delete it (with Undo).
    /// Pills are identified by position in today's warm-ups of this exercise, so the right one changes even when several
    /// have the same weight and reps.
    private func warmupPills(_ rows: [(index: Int, set: SetInput)]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // Undo takes the title's line over, right above the pill just touched: a row of its own under the pills moved
            // the page, and could end up behind the tab bar.
            ZStack(alignment: .leading) {
                if undoOnTitle {
                    HStack(spacing: 8) {
                        Text(deletedHere?.message ?? "").font(.subheadline)
                        Spacer(minLength: 8)
                        titleButton("Undo", action: undoWarmupDelete)
                    }
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .transition(Theme.change)
                    .accessibilityElement(children: .contain)
                } else if !rows.isEmpty {
                    HStack(spacing: 8) {
                        Text("Warm-ups").font(.subheadline.bold()).foregroundStyle(Theme.accentInk)
                            .accessibilityHidden(true)
                        if rows.contains(where: { $0.set.weight?.value != nil }) {
                            Text(model.liftUnit).font(.subheadline).foregroundStyle(Theme.mid)
                                .rolls(model.liftUnit)
                                .accessibilityHidden(true)
                        }
                        Spacer(minLength: 8)
                        // One button in one place: Undo right after a fill, then a way to take the warm-ups out later.
                        let undoes = shownRamp != nil
                        titleButton(undoes ? "Undo" : rows.count == 1 ? "Delete" : "Delete all") {
                            if undoes { undoFillRamp() } else { deleteAllWarmups() }
                        }
                        .accessibilityLabel(undoes ? "Undo the warm-up ramp" : rows.count == 1 ? "Delete warm-up" : "Delete all warm-ups")
                    }
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .transition(Theme.change)
                    .accessibilityElement(children: .contain)
                }
            }
            .frame(minHeight: undoOnTitle || !rows.isEmpty ? 28 : 0)
            .padding(.top, undoOnTitle || !rows.isEmpty ? 6 : 0)
            .padding(.bottom, undoOnTitle && rows.isEmpty ? 6 : 0)
            // Over the pills, for the part of the button that reaches past its line.
            .zIndex(1)
            if !rows.isEmpty {
                // The pills' own 44 points to tap make the space between the rows.
                PillFlow(spacing: 6, rowSpacing: 0) {
                    ForEach(warmupNames.rows(rows, in: model.current ?? "", by: { "\($0.set)" })) { item in warmupPill(item.value) }
                    // The suggested sets are in: another one starts here.
                    if model.currentSets.isEmpty, !model.warmupMode, model.rampToFill.isEmpty || deletedHere?.rampWaits == true {
                        Button(action: enterWarmupMode) {
                            Image(systemName: "plus")
                                .font(.subheadline.weight(.semibold))
                                .frame(width: 44, height: 32)
                                .background(Theme.text.opacity(0.1), in: Capsule())
                                .frame(minHeight: Theme.tap)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.press)
                        .accessibilityLabel("Add a warm-up")
                        .accessibilityIdentifier("Warm-up")
                        .transition(Theme.grow())
                    }
                }
                .transition(Theme.unfold)
            }
            if let filled = shownRamp {
                // Where the ramp came from, so the learning is plain: change a warm-up and next time follows it.
                Text(filled.message)
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 2).padding(.bottom, 6)
                    .transition(Theme.unfold)
            }
        }
        .animation(reduceMotion ? nil : Theme.spring, value: rows.map(\.set))
        .animation(reduceMotion ? nil : Theme.spring, value: model.warmupMode)
        .animation(reduceMotion ? nil : Theme.spring, value: deletedWarmup?.id)
        .animation(reduceMotion ? nil : Theme.spring, value: shownRamp?.id)
        .optionsMenu(item: Binding<WarmupPick?>(get: {
            warmupOptions.flatMap { i in rows.first { $0.index == i }.map { WarmupPick(index: i, set: $0.set) } }
        }, set: { if $0 == nil { warmupOptions = nil } }), sources: menuSources) { row in
            let index = row.index
            return OptionsMenu(title: "Warm-up", message: Format.set(model.displaySet(row.set), units: model.liftUnit), options: [
                MenuOption(title: "Edit warm-up", systemImage: "pencil") {
                    withAnimation(reduceMotion ? nil : Theme.spring) {
                        model.beginEditingWarmup(index)
                        scrollPosition.scrollTo(edge: .top)
                    }
                },
                MenuOption(title: "Make regular set", systemImage: "arrow.left.arrow.right") { makeWorking(index) },
                MenuOption(title: "Delete warm-up", systemImage: "trash", destructive: true) { deleteWarmup(index, row.set) },
            ])
        }
    }

    /// The button at the end of the warm-ups' title line. 44 points to tap in a line of 28: 10 above it and 6 below, which
    /// is the room over the pills, so it never covers one.
    private func titleButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1).minimumScaleFactor(0.8)
                .rolls(title, alignment: .trailing)
                .frame(minWidth: Theme.tap, minHeight: 28, alignment: .trailing)
                .padding(.top, 10).padding(.bottom, 6)
                .contentShape(Rectangle())
        }
        .buttonStyle(.press)
        .padding(.top, -10).padding(.bottom, -6)
    }

    private func warmupPill(_ row: (index: Int, set: SetInput)) -> some View {
        let set = model.displaySet(row.set)
        let short = Format.short(set)
        let editing = model.warmupEditing == row.index
        return Button {
            guard !HoldGate.justHeld else { return }
            withAnimation(reduceMotion ? nil : Theme.spring) {
                model.beginEditingWarmup(row.index)
                scrollPosition.scrollTo(edge: .top)
            }
        } label: {
            Text(short)
                .font(.subheadline.weight(.medium).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .rolls(short, alignment: .center)
                .padding(.horizontal, 12)
                .frame(minHeight: 32)
                .background(Theme.text.opacity(0.1), in: Capsule())
                // The one on the tiles above. Drawn in and out by its width: put in and taken away, the line faded.
                .overlay { Capsule().strokeBorder(Theme.warmup, lineWidth: editing ? 2 : 0) }
                .frame(minWidth: Theme.tap, minHeight: Theme.tap)
                .contentShape(Rectangle())
        }
        .buttonStyle(.press)
        .accessibilityLabel("Warm-up, \(Format.set(set, units: model.liftUnit))")
        .accessibilityHint("Edit this warm-up. Hold for more.")
        .accessibilityAddTraits(editing ? .isSelected : [])
        // Hold still: Edit, Make regular set and Delete in a menu that grows out of the pill.
        .holdForOptions { warmupOptions = row.index }
        .menuSource(row.index, in: menuSources)
        .accessibilityAction(named: "Make regular set") { makeWorking(row.index) }
        .accessibilityAction(named: "Delete warm-up") { deleteWarmup(row.index, row.set) }
        // Into its own left end, so the next pill closes up behind it and never slides over it.
        .transition(Theme.grow(.leading))
    }

    /// A warm-up that was really a working set: it becomes set 1.
    /// `leaving`: from changing that warm-up on the tiles, so warm-up mode ends with it.
    private func makeWorking(_ index: Int, leaving: Bool = false) {
        guard let name = model.current, let entry = model.currentEntry else { return }
        withAnimation(reduceMotion ? nil : Theme.spring) {
            model.makeWorkingSet(entry: entry, name, warmup: index)
            if leaving { model.setWarmupMode(false) }
        }
    }

    /// `leaving`: from changing that warm-up on the tiles, which is over with it.
    private func deleteWarmup(_ index: Int, _ set: SetInput, leaving: Bool = false) {
        guard let name = model.current else { return }
        // Animated here, not only on the rows, so the tile and everything under it close up with them.
        let deleted = DeletedWarmup(name: name, index: index, sets: [set],
                                    rampWaits: model.warmupMode || model.rampToFill.isEmpty, fromTiles: leaving)
        withAnimation(Theme.spring) {
            // The numbers of the warm-up being changed go too: back to where it was tapped.
            if leaving { model.setWarmupMode(false) } else { model.stopEditingWarmup() }
            model.deleteWarmup(index, of: name)
            deletedWarmup = deleted
        }
        offerUndo(deleted, seconds: 6)
    }

    /// Every warm-up of the exercise on screen, filled in or typed. A tap by mistake costs nothing: Undo takes the
    /// button's place.
    private func deleteAllWarmups() {
        guard let name = model.current, !model.currentWarmups.isEmpty else { return }
        let deleted = DeletedWarmup(name: name, index: 0, sets: model.currentWarmups,
                                    rampWaits: model.warmupMode || model.rampToFill.isEmpty, fromTiles: false)
        withAnimation(reduceMotion ? nil : Theme.spring) {
            // The one being changed goes too: back to where it was tapped.
            model.stopEditingWarmup()
            model.deleteWarmups(of: name)
            filledRamp = nil
            deletedWarmup = deleted
        }
        offerUndo(deleted, seconds: 10)
    }

    /// Undo stays for a few seconds, then the title is back, and the suggestion if it waited.
    private func offerUndo(_ deleted: DeletedWarmup, seconds: Double) {
        AccessibilityNotification.Announcement("\(deleted.message). Undo is available.").post()
        DispatchQueue.main.asyncAfter(deadline: .now() + Spoken.stays(seconds)) {
            if deletedWarmup?.id == deleted.id { withAnimation(Theme.spring) { deletedWarmup = nil } }
        }
    }

    /// The warm-up just deleted from the exercise on screen, while Undo stands.
    private var deletedHere: DeletedWarmup? { deletedWarmup.flatMap { $0.name == model.current ? $0 : nil } }

    /// Undo stands on the pills' title line, unless the warm-up was deleted from the tiles: the pills may be below the
    /// screen's edge there, and Undo stands in the row under the tiles.
    private var undoOnTitle: Bool { deletedHere.map { !$0.fromTiles } ?? false }

    private func undoWarmupDelete() {
        guard let deleted = deletedWarmup else { return }
        withAnimation(Theme.spring) {
            deletedWarmup = nil
            model.restoreWarmups(deleted.sets, of: deleted.name, at: deleted.index)
        }
    }

    // MARK: Warm-up ramp

    /// Before the first set: the warm-ups Dossier would do, shown before anything is tapped, with one button that logs
    /// them all and one for typing your own. Learned from the warm-ups typed before; the first time, a suggestion.
    private func rampCard(_ sets: [SetInput], learned: Bool) -> some View {
        let started = !model.currentWarmups.isEmpty
        let source = (learned ? "Learned" : "Suggested") + " \u{00B7} \(model.liftUnit)"
        return VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) { rampTitle(started); Text(source).fixedSize().foregroundStyle(Theme.mid) }
                VStack(alignment: .leading, spacing: 2) { rampTitle(started); Text(source).foregroundStyle(Theme.mid) }
            }
            .font(.subheadline)
            PillFlow(spacing: 6) {
                ForEach(Array(sets.enumerated()), id: \.offset) { _, set in
                    let short = Format.short(set)
                    Text(short)
                        .font(.subheadline.weight(.medium).monospacedDigit())
                        .contentTransition(.digits(short))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 30)
                        .overlay { Capsule().strokeBorder(Theme.mid, lineWidth: 1) }
                        .transition(Theme.grow())
                }
            }
            .animation(reduceMotion ? nil : Theme.spring, value: sets)
            HStack(spacing: Theme.near) {
                Button { enterWarmupMode() } label: { rampAction("Do my own") }
                    .buttonStyle(.press)
                    .accessibilityHint("Type the warm-ups yourself")
                    .accessibilityIdentifier("Warm-up")
                Button(action: fillRamp) { rampAction(fillWords(sets.count)) }
                    .buttonStyle(.press)
                    .coachMark(.fillRamp)
                    .accessibilityValue(sets.map { Format.set($0, units: model.liftUnit) }.joined(separator: ", "))
                    .accessibilityHint(learned ? "Logs them. Learned from the warm-ups you typed before"
                                       : "Logs them. The warm-ups you change are what the next suggestion learns from")
                    .accessibilityIdentifier("Fill warm-up ramp")
            }
        }
        .foregroundStyle(Theme.text)
        .padding(.horizontal, Theme.inset).padding(.vertical, Theme.block)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.tile, in: Theme.squircle)
    }

    /// A lift never done before: the last set of the closest one, to start from.
    private func closestCard(_ closest: Substitute) -> some View {
        let set = Format.short(model.displaySet(closest.last)), date = closest.day.date()
        let thisYear = Calendar.log.isDate(date, equalTo: model.now, toGranularity: .year)
        let day = date.formatted(thisYear ? .dateTime.month(.abbreviated).day() : .dateTime.month(.abbreviated).day().year())
        let name = properName(closest.name)
        return HStack(spacing: Theme.group) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Closest you\u{2019}ve done").font(.subheadline).foregroundStyle(Theme.mid)
                Text(name).font(.headline).multilineTextAlignment(.leading)
                Text("\(set), \(day)").font(.subheadline.weight(.medium).monospacedDigit())
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            Button {
                withAnimation(reduceMotion ? nil : Theme.spring) { model.useClosest() }
            } label: {
                Text("Use it")
                    .font(.subheadline.weight(.semibold))
                    .fixedSize()
                    .padding(.horizontal, 18)
                    .frame(minHeight: Theme.tap)
                    .background(Theme.text.opacity(0.1), in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.fluid)
            .accessibilityLabel("Use \(set) from \(name)")
        }
        .foregroundStyle(Theme.text)
        .padding(.horizontal, Theme.inset).padding(.vertical, Theme.block)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.tile, in: Theme.squircle)
    }

    private func rampTitle(_ started: Bool) -> some View {
        Text(started ? "Still to warm up" : "Warm up first?").fontWeight(.semibold).fixedSize()
    }

    private func fillWords(_ count: Int) -> String {
        !model.currentWarmups.isEmpty ? "Fill the rest" : count == 1 ? "Fill it in" : "Fill all \(count)"
    }

    /// A button on the tile, a shade lighter than it.
    private func rampAction(_ title: String) -> some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .rolls(title, alignment: .center)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: Theme.tap)
            .background(Theme.text.opacity(0.1), in: Capsule())
            .contentShape(Capsule())
    }

    /// While typing them one at a time, the rest of the ramp still goes in with one tap.
    @ViewBuilder
    private var rampButton: some View {
        let sets = model.rampToFill
        if !sets.isEmpty, let ramp = model.currentRamp {
            Button(action: fillRamp) {
                Text(fillWords(sets.count))
                    .font(.subheadline.weight(.semibold))
                    .rolls(fillWords(sets.count), alignment: .center)
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .frame(maxWidth: .infinity, minHeight: Theme.secondHeight)
                    .background(Theme.tile, in: RoundedRectangle(cornerRadius: Theme.radiusSecond, style: .continuous))
                    .contentShape(RoundedRectangle(cornerRadius: Theme.radiusSecond, style: .continuous))
            }
            .buttonStyle(.press)
            .accessibilityValue(sets.map { Format.set($0, units: model.liftUnit) }.joined(separator: ", "))
            .accessibilityHint(ramp.learned ? "Learned from the warm-ups you typed before"
                               : "A suggestion. The warm-ups you change are what it learns from")
            .accessibilityIdentifier("Fill warm-up ramp")
            .transition(Theme.change)
        }
    }

    private func fillRamp() {
        guard let name = model.current, let ramp = model.currentRamp else { return }
        let added = withAnimation(reduceMotion ? nil : Theme.spring) { model.fillRamp() }
        guard added > 0 else { return }
        let filled = FilledRamp(name: name, count: added, source: ramp.source, warmups: model.currentWarmups)
        withAnimation(reduceMotion ? nil : Theme.spring) {
            deletedWarmup = nil
            filledRamp = filled
        }
        AccessibilityNotification.Announcement("\(added) warm-ups filled in. Undo is available.").post()
        // Undo stays for ten seconds, then "Delete all" takes its place.
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
            if filledRamp?.id == filled.id { withAnimation(Theme.spring) { filledRamp = nil } }
        }
    }

    /// The ramp just filled in, while its Undo would take back exactly that: any other warm-up change ends it.
    private var shownRamp: FilledRamp? {
        filledRamp.flatMap { $0.name == model.current && $0.warmups == model.currentWarmups ? $0 : nil }
    }

    private func undoFillRamp() {
        guard let filled = shownRamp else { return }
        withAnimation(reduceMotion ? nil : Theme.spring) {
            filledRamp = nil
            model.unfillRamp(filled.count)
        }
    }

    /// "Workout", the workout's note right under it, then today's exercises. The note keeps its place under the title
    /// with one exercise or none, when there is no list yet.
    @ViewBuilder
    private var doneToday: some View {
        let listed = model.workoutSteps.count > 1
        if listed || model.shownNote != nil {
            Text("Workout").font(.title3.bold()).padding(.top, 8)
                .transition(Theme.unfold)
        }
        noteCard
        if listed {
            WorkoutList(onNote: { cover = .writeNote(.exercise($0, $1)) },
                        // At once, sets logged or not: Undo brings back all of it.
                        onDelete: deleteExercise,
                        onRename: { cover = .editName($0) },
                        onSwitch: { cover = .switchExercise($0) },
                        onRest: { cover = .restLength($0) },
                        onLogAll: logAll,
                        onNotDone: { name, asks in
                            if asks { cover = .notDone(name) } else {
                                withAnimation(reduceMotion ? nil : Theme.spring) { model.setNotDone(name, reason: nil) }
                            }
                        },
                        onRegroup: { droppedSupersets = $0 }, leaving: leavingCards) { name in
                withAnimation(reduceMotion ? nil : Theme.snappy) {
                    if model.current.map(model.key) != model.key(name) { model.select(name) }
                    scrollPosition.scrollTo(edge: .top)
                }
            }
            .transition(Theme.unfold)
            // Over the note above it and Add exercise below it, so a card dragged past either end stays on top.
            .zIndex(1)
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
            .frame(maxWidth: .infinity, minHeight: Theme.secondHeight)
            .background(Theme.tile, in: RoundedRectangle(cornerRadius: Theme.radiusSecond, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: Theme.radiusSecond, style: .continuous))
    }

    /// What the main button does now. One button whatever it says: its words change and it grows, shrinks or takes
    /// the warm-up colour. As one button for each it was drawn twice while they changed over.
    private enum MainAction: Equatable {
        case start(String?), logWarmup(editing: Bool), next(String), logSet, logDrop, finish
    }

    private var mainAction: MainAction {
        if model.current == nil { return .start(model.workoutNextName) }
        if model.warmupMode { return .logWarmup(editing: model.warmupEditing != nil) }
        if model.dropMode { return .logDrop }
        // Before Next: with every exercise done, there is none to go on to wherever the list is left.
        if model.nothingLeftToLog { return .finish }
        if model.currentDone, let next = model.workoutNextName { return .next(next) }
        return .logSet
    }

    private func press(_ action: MainAction) {
        switch action {
        case .start(nil): cover = .picker
        case .start, .next: turnPage(forward: true)
        case .logWarmup: logWarmupFromTiles()
        // A lift with no weight yet: ask for it, then log the set as soon as it is typed.
        case .logSet: if model.needsWeight { cover = .wheel(.weightThenLog) } else { logSet() }
        case .logDrop: logSet()
        case .finish: finishFromPage()
        }
    }

    private func words(_ action: MainAction) -> String {
        switch action {
        case .start(let next): return next.map { "Start \($0)" } ?? "Add exercise"
        case .logWarmup(let editing): return editing ? "Save warm-up" : "Log warm-up"
        case .next(let name): return "Next: \(name)"
        case .logSet: return "Log set"
        case .logDrop: return "Log drop"
        case .finish: return "Finish workout"
        }
    }

    /// Finish on the page comes up where Log set (or Next) was just tapped: a tap still going on there is not meant for it.
    private func finishFromPage() {
        guard undos.finishIsMeant() else { return }
        finish()
    }

    private var oneMoreSet: some View {
        Button {
            // On its way out, as Drop set takes its place, it still takes taps.
            guard !model.dropMode else { return }
            if model.needsWeight { cover = .wheel(.weightThenLog) } else { logSet() }
        } label: {
            Text("One more")
                .font(.subheadline.weight(.semibold)).fontDesign(.rounded)
                .foregroundStyle(Theme.text)
                .lineLimit(1).minimumScaleFactor(0.8)
                .padding(.horizontal, 16)
                .frame(minHeight: Theme.tap)
                // On the app's tile like Warm-up in the same place, not glass: beside Log set's, glass was
                // gone at once as Undo took this away, and before that it melted into Log set.
                .background(Theme.tile, in: Capsule())
                .contentShape(Capsule())
        }
        // No press tap: the saved set already plays the success haptic (one haptic per set).
        .buttonStyle(.press)
        .accessibilityLabel("One more set")
    }

    private var actions: some View {
        let main = mainAction
        let logs = main == .logSet
        let warmsUp = model.current != nil && model.warmupMode
        // Warm-ups come before the first real set: once one is logged, Undo takes their place. The next exercise brings
        // them back.
        let warming = model.currentSets.isEmpty
        let saves = logs || main == .logDrop
        // Not beside "Next", which goes to the same place, or while a logged warm-up is being changed.
        let skips = logs || main == .logWarmup(editing: false)
        // This exercise has its sets, so another one is the small button.
        let hasAll = if case .next = main { true } else { main == .finish }
        return VStack(spacing: Theme.near) {
            HStack(spacing: Theme.near) {
                Button { press(main) } label: {
                    Text(words(main)).rolls(words(main), alignment: .center)
                }
                // No press tap on Log set: the saved set already plays the success haptic (one haptic per set).
                .buttonStyle(PrimaryButtonStyle(haptic: saves ? nil : .impact(weight: .medium),
                                                tint: warmsUp ? Theme.warmup : Theme.text,
                                                ink: warmsUp ? Theme.onAccent : Theme.onText))
                .felt()
                .coachMark(logs ? .logSet : nil, radius: Theme.radiusButton)
                .accessibilityActions {
                    if logs { Button("Log as warm-up") { enterWarmupMode() } }
                }
                if canSkip, skips { Color.clear.frame(width: Theme.actionHeight, height: Theme.actionHeight) }
            }
            // Over the room kept for it, and there all along: taken out of the page, its glass was gone in one frame.
            .overlay(alignment: .trailing) {
                if canSkip {
                    // Draws in to its own edge as the main button takes its room, so the two never meet.
                    AnyView(SkipExerciseButton(next: model.workoutNextName) { turnPage(forward: true) }
                        .grown(skips, .trailing)
                        .allowsHitTesting(skips)
                        .accessibilityHidden(!skips))
                        .transition(Theme.grow(.trailing))
                }
            }
            .modifier(KeepsHeight(on: steadyPage))
            if showsUndo {
                HStack(spacing: Theme.near) {
                    if hasAll { oneMoreSet.transition(Theme.grow(.leading)) }
                    if model.dropMode || model.canDrop {
                        dropButton(wordless: typeSize > .xLarge && main != .logDrop && main != .logSet)
                            .transition(Theme.grow(.leading))
                    }
                    Spacer(minLength: 0)
                    undoButton
                }
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .zIndex(1)
                .transition(Theme.grow(.trailing))
            }
            if logs, let closest = model.closestLift {
                AnyView(closestCard(closest))
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .transition(Theme.unfold)
            }
            if warmsUp {
                // Warm-up mode: the same two buttons in the same places, in the warm-up colour.
                HStack(spacing: Theme.near) {
                    // Typing them one at a time can still be finished with one tap.
                    if let editing = model.warmupEditing {
                        Button {
                            guard model.currentWarmups.indices.contains(editing) else { return }
                            deleteWarmup(editing, model.currentWarmups[editing], leaving: true)
                        } label: {
                            secondaryAction("Delete", symbol: "trash")
                        }
                        .buttonStyle(.press)
                        .accessibilityLabel("Delete warm-up")
                        .transition(Theme.change)
                    } else {
                        rampButton
                    }
                    Button {
                        withAnimation(reduceMotion ? nil : Theme.spring) { model.setWarmupMode(false) }
                    } label: {
                        secondaryAction(model.warmupEditing == nil ? "Done warming up" : "Cancel edit",
                                        symbol: model.warmupEditing == nil ? "checkmark" : "xmark")
                    }
                    .buttonStyle(.press)
                    .accessibilityLabel(model.warmupEditing == nil ? "Done warming up" : "Cancel edit")
                }
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .animation(reduceMotion ? nil : Theme.spring, value: model.rampToFill.isEmpty)
                // In the place of the suggestion, which goes the same way.
                .transition(Theme.change)
            } else if hasAll, !showsUndo {
                oneMoreSet.transition(Theme.grow())
            } else if logs, warming, deletedHere?.rampWaits == true {
                // The suggestion opens here once Undo has gone.
                EmptyView()
            } else if logs, warming, !model.rampToFill.isEmpty, let ramp = model.currentRamp {
                AnyView(rampCard(model.rampToFill, learned: ramp.learned))
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .transition(Theme.change)
            } else if logs, warming, model.currentWarmups.isEmpty {
                // Nothing to suggest (no weight yet, or bodyweight).
                Button { enterWarmupMode() } label: {
                    secondaryAction("Warm-up", symbol: "flame")
                }
                .buttonStyle(.press)
                .accessibilityLabel("Warm-up")
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .transition(Theme.change)
            }
        }
        .animation(reduceMotion ? nil : undos.pace, value: model.currentSets.isEmpty)
        .onChange(of: main == .finish, initial: true) { _, now in if now { undos.finishCame() } }
    }
}

/// The round button beside Log set: on to the next exercise without logging.
struct SkipExerciseButton: View {
    let next: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "forward.end.fill").font(.title3.weight(.semibold))
        }
        .buttonStyle(GlassCircleStyle(size: Theme.actionHeight)).felt()
        .accessibilityLabel("Skip exercise")
        .accessibilityValue(next.map { "Next: \($0)" } ?? "")
        .accessibilityIdentifier("workout.skip")
    }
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

    /// Nil for a set's note.
    var exercise: String? {
        if case let .exercise(name, _) = self { return name }
        return nil
    }

    var initial: String {
        switch self {
        case let .exercise(_, note), let .set(_, note): return note ?? ""
        }
    }
}

// MARK: - Number tile

extension EnvironmentValues {
    /// Nil outside the side-by-side workout. Phone tiles retain their original dimensions.
    @Entry var loggingHeight: CGFloat? = nil
}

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
    /// The words on the label when it is a button, what it does, for VoiceOver, and its colour.
    var switchTitle: String? = nil
    var labelHint = ""
    var labelFill: Color = Theme.tile
    /// Hold and drag the number: capture the start (false = not now), then show the value n steps from it.
    var dragBegin: (() -> Bool)? = nil
    var dragApply: ((Int) -> Void)? = nil
    /// The tile's colour when not the usual one (warm-up mode).
    var tint: Color? = nil
    /// A barbell button beside the unit that opens the Weight card with the bar loader. None when nil.
    var platesAction: (() -> Void)? = nil
    /// The band in place of the number.
    var band: Band? = nil

    /// The giant number: 80% of its 76 pt row (about 60 pt), scaled with Dynamic Type.
    @ScaledMetric(relativeTo: .largeTitle) private var numberSize: CGFloat = 96
    @ScaledMetric(relativeTo: .largeTitle) private var numberHeight: CGFloat = 76
    @Environment(\.loggingHeight) private var loggingHeight

    private var digitHeight: CGFloat {
        guard let loggingHeight else { return numberHeight }
        return numberHeight * min(1.55, max(0.8, (loggingHeight - 385) / 100))
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 5) {
                if let labelAction {
                    Button(action: labelAction) {
                        Text(switchTitle ?? label)
                            .font(.subheadline.weight(.semibold))
                            .rolls(switchTitle ?? label, alignment: .center)
                            .padding(.horizontal, 14)
                            .frame(minHeight: Theme.tap)
                            .contentTransition(.digits(switchTitle ?? label))
                            .contentShape(Capsule())
                            .background(labelFill, in: Capsule())
                    }
                    .buttonStyle(.press)
                    .transition(Theme.grow())
                    .accessibilityLabel(switchTitle ?? label)
                    .accessibilityHint(labelHint)
                } else {
                    // Just the words: the unit is changed on the Weight card (`WeightSwitches`), away from stray taps.
                    // Small letters, "reps" as "lb".
                    Text(label)
                        .rolls(label, alignment: .center)
                }
                if let platesAction {
                    Button(action: platesAction) {
                        BarbellGlyph()
                            .frame(width: 20, height: 20)
                            .frame(minWidth: Theme.tap, minHeight: Theme.tap)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.press)
                    .transition(Theme.grow())
                    .accessibilityLabel("Plates")
                    .accessibilityHint("Shows the plates to load for this weight")
                }
            }
            .font(.footnote.weight(.bold))
            .foregroundStyle(Theme.text)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .frame(minHeight: Theme.tap)
            .padding(.top, 4)

            GeometryReader { geo in
                // The lift that ends a hold-and-drag is not a tap: the number is already set, so no keypad.
                Button { if !DragAdjust.justHeld { tap() } } label: {
                    ZStack {
                        if let band {
                            BandFace(band: band, height: geo.size.height).transition(Theme.grow())
                        } else {
                            Text(value)
                                // Each digit as wide as it is: at this size equal widths left holes around every 1 (115).
                                .font(Theme.number(min(numberSize, geo.size.height * 0.8)))
                                .contentTransition(.numericText(value: numeric))
                                .lineLimit(1)
                                .minimumScaleFactor(0.4)
                                // The whole room: a ZStack lays words out a second time in their own rounded width,
                                // which can cut them short.
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .transition(Theme.grow())
                        }
                    }
                        // 64.41 kg ran up against the tile's edge.
                        .padding(.horizontal, 12)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.press)
                // Hold, then drag up or down to change it: a tick per step, the same as the warm-up numbers.
                .dragAdjust(enabled: dragBegin != nil, haptic: true,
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
            .frame(height: digitHeight)

            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    step("minus", minus)
                    step("plus", plus)
                }
            }
            // The signs cannot shrink: larger, they pushed the two tiles past the screen's margins.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .padding([.horizontal, .bottom], 10)
        }
        .frame(maxWidth: .infinity)
        .background(tint ?? Theme.tile, in: Theme.squircleLarge)
        .coachMark(noun == "weight" ? .weight : nil, radius: Theme.radiusLarge)
    }

    private func step(_ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
        }
        // No press haptic: the draft's selection tick already fires once per value, and holding repeats it.
        .buttonStyle(GlassSquircleStyle(height: (loggingHeight ?? 500) < 490 ? 48 : 58, radius: Theme.radiusInLarge, haptic: nil))
        // Tap: one step. Hold: repeat, faster the longer it's held (no haptic: the value already ticks).
        .holdToRepeat(haptic: false, action)
        .accessibilityLabel(noun == "band" ? (symbol == "plus" ? "Thicker band" : "Thinner band")
                            : "\(symbol == "plus" ? "Increase" : "Decrease") \(noun)")
    }
}

/// A value to tap in the row under the tiles: in a pill, as a set is. The pill takes no height, so its words stay level
/// with the ones beside it.
private struct TapPill: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 12)
            .background { Capsule().fill(Theme.text.opacity(0.1)).padding(.vertical, -3) }
    }
}

// MARK: - Wheel and keypad

enum WheelTarget: String, Identifiable {
    /// `weightThenLog`: Log set was tapped on a lift with no weight; Done types it and logs the set.
    case weight, weightThenLog, reps
    var id: String { rawValue }
}

/// Type the weight on the number pad. Empty keeps the weight as it was; 0 means bodyweight. With `logAfter`
/// (Log set tapped on a lift with no weight yet), the button also logs the set. A short card with the pad as its lower
/// part, so the number and the keys are read together.
struct WeightEntrySheet: View {
    var logAfter = false

    @EnvironmentObject private var model: AppModel
    @CloseCard private var dismiss
    @Environment(\.cardShort) private var short
    @Environment(\.cardScreen) private var screen
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Nil until something is typed or picked: the weight as it is, in whichever unit it is shown.
    @State private var edited: NumberEntry?
    @State private var bar = LoadedBar()

    /// The whole stack, for a machine or cable maxed out. Not offered on barbell, dumbbell or bodyweight lifts.
    private var showsMax: Bool { model.draft.weight == .max || (model.current.map(offersMax) ?? false) }

    private var showsBandButton: Bool { model.current.map { offersBand(model.settings, $0) } ?? false }

    /// The weight in the field before anything is typed.
    private var start: String { NumberField.weightText(model.displayWeight(model.draft.weight)) }
    private var entry: Binding<NumberEntry> {
        Binding(get: { edited ?? NumberEntry(start) }, set: { edited = $0 })
    }

    /// The weight as typed so far, for the bar loader; what the set had until a key is pressed.
    private var typed: Double? {
        let text = entry.wrappedValue.text
        if let w = NumberField.typedWeight(text) { return w?.value }
        return text.isEmpty ? nil : model.displayWeight(model.draft.weight)?.value
    }

    private func put(_ weight: Double) { entry.wrappedValue.put(jsNumber(weight)) }

    /// The largest drawing of the plates that leaves the card and its pad on the screen.
    private func plates(beside pills: Bool) -> BarLoader.Fit {
        if short { return showsBandButton || pills ? .row : .short }
        return .most(beside: 181 + (pills ? 56 : 0) + (showsBandButton ? 56 : 0), screen: screen, large: typeSize > .xLarge)
    }

    /// The bar, for a barbell lift.
    private var loading: BarLoading? {
        guard let name = model.current, loadsPlates(name), !model.draft.pair else { return nil }
        return BarLoading(bar: bar, model: model, name: name, weightUnit: model.liftUnit, weight: { typed }, change: put)
    }

    var body: some View {
        let last = model.lastWeights, loading = loading
        SheetCard(title: "Weight", padUp: true, onCancel: { dismiss() }, onConfirm: save) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                NumberField(label: "Weight", entry: entry.wrappedValue, active: !bar.typing, size: 56)
                WeightSwitches(unit: model.liftUnit, pair: model.currentSupportsEach ? model.draft.pair : nil,
                               switchUnit: switchUnit) {
                    withAnimation(Theme.quick) { model.togglePair() }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .background(Theme.tile, in: Theme.squircleSmall)
            .contentShape(Theme.squircleSmall)
            .onTapGesture { retype() }
            // One weight alone is the one already in the field.
            if last.count > 1 {
                LastWeights(weights: last, typed: typed) { weight in
                    if bar.typing { bar.typeWeight() }
                    put(weight)
                }
                // In all and in each hand have their own last weights.
                .transition(Theme.unfold)
            }
            if let loading {
                BarLoader(loading: loading, fit: plates(beside: last.count > 1))
            }
            if showsBandButton {
                // Once the card is away: it would turn into the Band card on its way down.
                BandButton(title: "Use band", selected: false, hint: "Logs this exercise with a band") {
                    dismiss { withAnimation(Theme.quick) { model.setUsesBand(true) } }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } pad: {
            NumberPad(entry: entry, max: showsMax ? NumberPad.MaxKey(selected: model.draft.weight == .max) {
                withAnimation(Theme.quick) { model.setMax() }
                dismiss()
            } : nil, plates: loading, confirm: .init(title: logAfter ? "Log set" : "Done",
                ok: NumberField.takes(weight: entry.wrappedValue, bodyweight: model.bodyweightOK), action: save))
        }
        .onAppear {
            guard edited == nil, case let .weight(lift, _, text)? = Unsaved.value(.card, as: KeptCard.self),
                  lift == model.current.map(model.key) else { return }
            edited = NumberEntry(start, typed: text)
        }
        .keepsUnsaved(.card, kept)
    }

    private var kept: KeptCard? {
        guard let lift = model.current, let text = edited?.text, text != start else { return nil }
        return .weight(lift: model.key(lift), thenLogs: logAfter, text: text)
    }

    /// The number is tapped: the keys are its own again, and the next one replaces it.
    private func retype() {
        bar.typeWeight()
        entry.wrappedValue.select()
    }

    /// The weight as it was turns into the other unit; a number typed here stays as typed.
    private func switchUnit() {
        if entry.wrappedValue.text == start { edited = nil }
        withAnimation(Theme.quick) { model.toggleLiftUnit() }
    }

    private func save() {
        // 0 means bodyweight, only for an exercise that can be done that way.
        if let weight = NumberField.typedWeight(entry.wrappedValue.text), weight != nil || model.bodyweightOK {
            withAnimation(Theme.quick) { if weight != model.displayWeight(model.draft.weight) { model.draft.weight = model.logWeight(weight) } }
        }

        if logAfter, !model.needsWeight {
            let first = model.today.setCount == 0
            dismiss {
                withAnimation(Theme.spring) { model.logDraft() }
                if first, model.prefs.restTimer, model.prefs.restNotify, !model.isSample { RestNotifications.requestPermission() }
            }
        } else {
            dismiss()
        }
    }
}

/// The Weight card for the exercise on screen when it is done with a band. With `logAfter` its button logs the set too.
private struct BandEntryCard: View {
    var logAfter = false
    @EnvironmentObject private var model: AppModel

    var body: some View {
        BandCard(band: model.draftBand, confirmTitle: logAfter ? "Log set" : "Done",
                 workout: model.current.map { (model.key($0), logAfter) },
                 useWeight: { model.setUsesBand(false) }) { band in
            withAnimation(Theme.quick) { model.setBand(band) }
            guard logAfter else { return }
            let first = model.today.setCount == 0
            withAnimation(Theme.spring) { model.logDraft() }
            if first, model.prefs.restTimer, model.prefs.restNotify, !model.isSample { RestNotifications.requestPermission() }
        }
    }
}

/// Beside the number on a Weight card: pounds or kilograms and, for dumbbells, the weight in each hand or in all.
/// They act at once, like Max, and hold for the exercise.
struct WeightSwitches: View {
    let unit: String
    /// Nil when the exercise is never done with one in each hand.
    let pair: Bool?
    let switchUnit: () -> Void
    let switchPair: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            SwitchPill(words: unit, action: switchUnit)
                .accessibilityLabel("Switch between pounds and kilograms")
                .accessibilityValue(unit)
            if let pair {
                SwitchPill(words: pair ? "Each" : "Total", action: switchPair)
                    .accessibilityLabel(pair ? "Each" : "Total")
                    .accessibilityHint("Switches between the total weight and the weight in each hand")
            }
        }
        // The number keeps its size, and gets what is left of the line.
        .fixedSize()
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}

/// A word with two arrows: a tap turns it into the other one.
private struct SwitchPill: View {
    let words: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(words).rolls(words, alignment: .center)
                Image(systemName: "arrow.left.arrow.right").font(.caption2.weight(.semibold))
            }
            .font(.subheadline.weight(.semibold))
            .fontDesign(.rounded)
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 10)
            .frame(minHeight: Theme.tap)
            .background(Theme.text.opacity(0.1), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.press)
    }
}

/// Beside the number on a Reps or Time card: what the exercise is counted by. It acts at once and holds for the exercise.
struct CountSwitch: View {
    let timed: Bool
    let action: () -> Void

    var body: some View {
        SwitchPill(words: timed ? "Time" : "Reps", action: action)
            .fixedSize()
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .accessibilityLabel(timed ? "Counts time" : "Counts reps")
            .accessibilityHint(timed ? "Switches this exercise to reps" : "Switches this exercise to time")
    }
}

/// The last different weights of the exercise, newest first: a tap puts one in the field. Solid when it is the number
/// there now. Always in fifths, so two of them are not two wide bars.
private struct LastWeights: View {
    let weights: [Double]
    let typed: Double?
    let pick: (Double) -> Void

    var body: some View {
        HStack(spacing: 8) {
            // By place: in the other unit the same five pills stay and their numbers change.
            ForEach(Array(weights.enumerated()), id: \.offset) { _, weight in
                let on = weight == typed
                Button { pick(weight) } label: {
                    Text(jsNumber(weight)).monospacedDigit().rolls(jsNumber(weight), alignment: .center)
                }
                    .buttonStyle(MaxCapsuleStyle(selected: on, fills: true))
                    .accessibilityHint("Puts this weight in")
                    .accessibilityAddTraits(on ? .isSelected : [])
            }
            ForEach(weights.count..<max(5, weights.count), id: \.self) { _ in
                Color.clear.frame(maxWidth: .infinity).frame(height: 1).accessibilityHidden(true)
            }
        }
        .animation(Theme.quick, value: typed)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Last weights")
    }
}

/// Type the reps or the time on the number pad, the same way as the weight, and pick which of them the exercise counts.
struct RepsEntrySheet: View {
    @EnvironmentObject private var model: AppModel
    @CloseCard private var dismiss
    @State private var edited: NumberEntry?

    private var start: String { model.draft.failure ? "" : measure?.face.value ?? model.draft.countText }
    private var entry: Binding<NumberEntry> {
        Binding(get: { edited ?? NumberEntry(start) }, set: { edited = $0 })
    }

    private var measure: SetMeasure? { model.draft.measure }
    /// What stands behind the number: a time typed with a colon is in minutes.
    private var unit: String { measure.map { $0.unit(typed: entry.wrappedValue.text) } ?? "reps" }

    var body: some View {
        SheetCard(title: measure?.noun.capitalized ?? "Reps", padUp: true, onCancel: { dismiss() }, onConfirm: save) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                NumberField(label: measure?.noun.capitalized ?? "Reps", entry: entry.wrappedValue, size: 56)
                if measure != nil {
                    Text(unit)
                        .font(.title3.weight(.semibold))
                        .rolls(unit)
                        .fixedSize()
                        .transition(Theme.grow(.trailing))
                }
                // A distance, from a plan that repeats a carry, stays one.
                if let name = model.current, measure == nil || model.draft.seconds != nil {
                    CountSwitch(timed: measure != nil) {
                        withAnimation(Theme.snappy) {
                            // A number typed for the one is not one for the other.
                            edited = nil
                            model.setUsesTime(name, measure == nil)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .background(Theme.tile, in: Theme.squircleSmall)
            .contentShape(Theme.squircleSmall)
            .onTapGesture { entry.wrappedValue.select() }
            if measure == nil {
                HStack {
                    // Taken to failure without counting: logged as "failure" in place of the reps.
                    FailureButton(selected: model.draft.failure) {
                        withAnimation(Theme.quick) { model.toggleFailure() }
                        dismiss()
                    }
                    Spacer(minLength: 0)
                }
                .transition(Theme.unfold)
            }
        } pad: {
            NumberPad(entry: entry, mark: measure?.mark,
                      confirm: .init(title: "Done", ok: NumberField.takes(count: entry.wrappedValue, measure), action: save))
        }
        .onAppear {
            guard edited == nil, case let .reps(lift, timed, text)? = Unsaved.value(.card, as: KeptCard.self),
                  lift == model.current.map(model.key), timed == (measure != nil) else { return }
            edited = NumberEntry(start, typed: text)
        }
        .keepsUnsaved(.card, kept)
    }

    private var kept: KeptCard? {
        guard let lift = model.current, let text = edited?.text, text != start else { return nil }
        return .reps(lift: model.key(lift), timed: measure != nil, text: text)
    }

    private func save() {
        if let measure {
            if let typed = measure.typed(entry.wrappedValue.text) { withAnimation(Theme.quick) { model.draft.measure = typed } }
        } else if let reps = NumberField.typedReps(entry.wrappedValue.text) {
            withAnimation(Theme.quick) {
                model.draft.failure = false
                model.draft.count = reps
            }
        }
        dismiss()
    }
}

/// "Failure": the set went to failure without a count, written "failure" in place of the reps ("95-failure").
/// Solid when the set is to failure now. Any exercise.
struct FailureButton: View {
    var selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            PillLabel(title: "Failure", selected: selected)
        }
        .buttonStyle(MaxCapsuleStyle(selected: selected))
        .accessibilityHint("Logs the set as taken to failure, without a rep count")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// "Warm-up" on a logged set: solid when the set is a warm-up. Tapping moves it to the other side.
struct WarmupButton: View {
    var selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            PillLabel(title: "Warm-up", selected: selected)
        }
        .buttonStyle(MaxCapsuleStyle(selected: selected))
        .accessibilityHint(selected ? "Makes this warm-up a regular set" : "Makes this set a warm-up")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// "Max": the weight is the whole stack (a machine maxed out), written "max" in the log and shown as "Max".
/// Solid when it is the weight now.
struct MaxButton: View {
    var selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            PillLabel(title: "Max", selected: selected)
        }
        .buttonStyle(MaxCapsuleStyle(selected: selected))
        .accessibilityHint("Logs the whole stack")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// "Use band", "Use weight", or "Band" on a logged set: solid when that is how it is.
struct BandButton: View {
    let title: String
    var selected: Bool
    let hint: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            PillLabel(title: title, selected: selected)
        }
        .buttonStyle(MaxCapsuleStyle(selected: selected))
        .accessibilityHint(hint)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A pill's words, with a checkmark only when it is on. No icon otherwise, so Max, Failure, Warm-up and Delete
/// fit one row whole on every phone (Henry, 2026-12-20: never cut a label off with "...").
private struct PillLabel: View {
    let title: String
    let selected: Bool

    var body: some View {
        HStack(spacing: 6) {
            if selected { Image(systemName: "checkmark").transition(Theme.grow()) }
            Text(title)
        }
    }
}

/// A glass capsule like `.glassCapsule`, tinted solid when selected (`Glass.choice`).
private struct MaxCapsuleStyle: ButtonStyle {
    let selected: Bool
    /// As wide as its place in a row of them, with larger words.
    var fills = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font((fills ? Font.body : .subheadline).weight(.semibold))
            .fontDesign(.rounded)
            .lineLimit(1)
            .minimumScaleFactor(0.65)
            .padding(.horizontal, fills ? 6 : 14)
            .frame(maxWidth: fills ? .infinity : nil, minHeight: Theme.tap)
            .contentShape(Capsule())
            .picked(selected, in: Capsule())
            .modifier(GlassPress(isPressed: configuration.isPressed))
            .sensoryFeedback(.impact(weight: .light), trigger: configuration.isPressed) { old, new in !old && new }
    }
}

/// A logged set to fix, from tapping its row.
struct SetEdit: Identifiable {
    let index: Int
    let set: SetInput
    /// `set` is this drop of the set at `index`.
    var drop: Int?
    var id: String { "\(index)" + (drop.map { "-\($0)" } ?? "") }
}

/// Fix a set already logged: type the weight and reps, or delete it (asked first). The sets after it stay as
/// they are. A short card: the numbers, then Max and Delete set under them, nearest the keys of its number pad.
struct SetEditSheet: View {
    let index: Int
    let original: SetInput
    /// Typing 0 makes it bodyweight only when the exercise can be done without weight.
    var allowsBodyweight = true
    var displayUnit: String? = nil
    /// Max is for machines and cables (`offersMax`). A set already logged as Max always shows it.
    var allowsMax = true
    /// The set's note now, and where a changed note goes. No note field when `onNote` is nil.
    var note: String? = nil
    var onNote: ((String) -> Void)? = nil
    /// The set's RPE now, and where a changed one goes. No RPE row when `onRPE` is nil (RPE off).
    var rpe: Double? = nil
    var onRPE: ((Double?) -> Void)? = nil
    /// The set is a warm-up (title and Delete say so, and the Warm-up pill shows selected).
    var isWarmup = false
    /// It is this drop of set `index`, not the set.
    var drop: Int? = nil
    /// Where the set is, for what is typed here to come back after iOS closed the app.
    var keptAs: KeptSet.Spot? = nil
    /// The exercise, for the bar loader of the weight being typed (barbell lifts); nil for none.
    var platesFor: String? = nil
    /// The exercise can be done with a band: a pill in Max's place turns the weight into one.
    var offersBand = false
    /// Moves the set to the other side: a working set becomes a warm-up, a warm-up becomes set 1. Runs after any
    /// typed change is saved. No Warm-up pill when nil.
    var onSwitch: (() -> Void)? = nil
    /// Adds a drop to the set, after any typed change is saved. No Drop set pill when nil.
    var onDrop: (() -> Void)? = nil
    /// The fixed set, or nil to delete it.
    let onSave: (SetInput?) -> Void
    @EnvironmentObject private var model: AppModel
    @CloseCard private var dismiss
    @Environment(\.cardShort) private var short
    @Environment(\.cardScreen) private var screen
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Nil until something is typed: the set as it was.
    @State private var weightEdited: NumberEntry?
    @State private var repsEdited: NumberEntry?
    @State private var bar = LoadedBar()
    @State private var noteText = ""
    @State private var rpeValue: Double?
    /// Max (the whole stack) was tapped.
    @State private var useMax = false
    /// The band in the weight's place; nil goes by the set as it was.
    @State private var bandPicked: Bool?
    @State private var bandColor: BandColor?
    @State private var bandThickness: BandThickness?
    /// Failure was tapped: the set is to failure, or (when it already was) back to the typed count.
    @State private var flipFailure = false
    /// Counted by time in place of reps, or the other way round. Only this set.
    @State private var flipped = false
    /// Warm-up was tapped: save, then move the set to the other side.
    @State private var switching = false
    /// Drop set was tapped: save, then add one.
    @State private var dropping = false
    /// The box the pad types into. Nil: no pad, for the band or while the note is written on the system's keyboard.
    @State private var field: Field? = .weight
    @FocusState private var noting: Bool

    private enum Field { case weight, reps }

    private var weight: Binding<NumberEntry> {
        Binding(get: { weightEdited ?? NumberEntry(NumberField.weightText(original.weight)) }, set: { weightEdited = $0 })
    }
    private var repsStart: String { flipped || original.failure ? "" : original.measure?.face.value ?? original.countText }
    private var reps: Binding<NumberEntry> {
        Binding(get: { repsEdited ?? NumberEntry(repsStart) }, set: { repsEdited = $0 })
    }

    /// What stands on the card and isn't saved.
    private var kept: KeptSet? {
        guard let keptAs else { return nil }
        var typed = KeptSet.Typed()
        typed.weight = weightEdited.flatMap { $0.text == NumberField.weightText(original.weight) ? nil : $0.text }
        typed.reps = repsEdited.flatMap { $0.text == repsStart ? nil : $0.text }
        typed.note = noteText == (note ?? "") ? nil : noteText
        if rpeValue != rpe { (typed.rpe, typed.changedRPE) = (rpeValue, true) }
        typed.band = bandPicked
        if bandColor != originalBand?.color || bandThickness != originalBand?.thickness {
            (typed.color, typed.thickness) = (bandColor?.rawValue, bandThickness?.rawValue)
        }
        typed.flipped = flipped
        return typed == KeptSet.Typed() ? nil : KeptSet(spot: keptAs, typed: typed)
    }

    private func comeBack() {
        guard let keptAs, let kept = Unsaved.value(.set, as: KeptSet.self), kept.spot == keptAs else { return }
        let typed = kept.typed
        flipped = typed.flipped
        if let text = typed.weight { weightEdited = NumberEntry(NumberField.weightText(original.weight), typed: text) }
        if let text = typed.reps {
            repsEdited = NumberEntry(repsStart, typed: text)
            if typed.weight == nil { field = .reps }
        }
        if let text = typed.note { noteText = text }
        if typed.changedRPE { rpeValue = typed.rpe }
        if let band = typed.band {
            bandPicked = band
            field = band ? nil : .weight
        }
        if typed.color != nil || typed.thickness != nil {
            (bandColor, bandThickness) = (typed.color.flatMap(BandColor.init), typed.thickness.flatMap(BandThickness.init))
        }
    }

    /// What the set counts now: its time or distance, nil for reps. Turned over by the switch in its box.
    private var measured: SetMeasure? { flipped ? (original.measure == nil ? .seconds(0) : nil) : original.measure }
    /// "reps", "sec", "min" or "m", as the number reads.
    private var countLabel: String { measured.map { $0.unit(typed: reps.wrappedValue.text) } ?? "reps" }

    private var originalBand: Band? {
        if case let .band(band)? = original.weight { return band }
        return nil
    }
    private var withBand: Bool { bandPicked ?? (originalBand != nil) }

    private var loading: BarLoading? {
        guard let platesFor, !withBand, !original.pair else { return nil }
        return BarLoading(bar: bar, model: model, name: platesFor, weightUnit: displayUnit ?? model.prefs.units, weight: {
            let text = weight.wrappedValue.text
            if let typed = NumberField.typedWeight(text) { return typed?.value }
            return text.isEmpty ? nil : original.weight?.value
        }, change: { weight.wrappedValue.put(jsNumber($0)) })
    }

    /// The largest drawing of the plates that leaves the card and its pad on the screen.
    private var platesFit: BarLoader.Fit {
        if short { return .row }
        return .most(beside: 255 + (onNote != nil ? 58 : 0) + (onRPE != nil ? 56 : 0), screen: screen, large: typeSize > .xLarge)
    }

    var body: some View {
        let loading = loading
        SheetCard(title: "\(isWarmup ? "Warm-up" : "Set") \(index + 1)" + (drop.map { ", drop \($0 + 1)" } ?? ""), padUp: field != nil, onCancel: { dismiss() }, onConfirm: save) {
            HStack(spacing: Theme.group) {
                if !withBand {
                    box(label: original.pair ? "\((displayUnit ?? model.prefs.units)) each" : (displayUnit ?? model.prefs.units), focus: .weight) {
                        NumberField(label: "Weight", entry: weight.wrappedValue, active: field == .weight && !bar.typing)
                    }
                    .transition(Theme.grow(.leading))
                }
                // A carry's distance stays one.
                box(label: countLabel, focus: .reps, turn: original.measure != nil && original.seconds == nil ? nil : {
                    withAnimation(Theme.snappy) {
                        repsEdited = nil
                        flipped.toggle()
                    }
                    showPad(.reps)
                }) {
                    NumberField(label: measured?.noun.capitalized ?? "Reps", entry: reps.wrappedValue, active: field == .reps)
                }
            }
            // On a short screen there is no room for the band above the pad: it is back once the pad is away.
            if withBand, !(short && (field != nil || noting)) {
                BandPicker(color: $bandColor, thickness: $bandThickness, compact: true)
                    .transition(Theme.unfold)
            }
            // On a short screen the loader is one row, and gives its place to the RPE row when that is on: the
            // pills under it have to stay above the pad.
            if let loading, !(short && onRPE != nil) {
                BarLoader(loading: loading, fit: platesFit)
            }
            if onRPE != nil {
                RPEStrip(selection: $rpeValue)
            }
            if onNote != nil {
                TextField("Note for this set", text: $noteText, axis: .vertical)
                    .font(.body)
                    .lineLimit(1...3)
                    .focused($noting)
                    .noteTyping($noteText) { noting = false }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .tapsInto($noting)
                    .background(Theme.tile, in: Theme.squircleSmall)
            }
            if onDrop != nil {
                Button {
                    dropping = true
                    save()
                } label: {
                    Label("Add a drop set", systemImage: "arrow.down")
                }
                .buttonStyle(.glassCapsule).felt()
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .accessibilityHint("Adds one under this set, to change after")
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            GlassEffectContainer(spacing: Theme.group) {
                // Four pills don't fit a small phone: Delete drops its word first.
                ViewThatFits(in: .horizontal) {
                    pills(deleteWord: true)
                    pills(deleteWord: false)
                }
                // One row above the pad: larger, Failure and Warm-up ended in dots on a small iPhone, or came out
                // smaller than Max beside them.
                .dynamicTypeSize(...DynamicTypeSize.large)
            }
        } pad: {
            // Kept as it was while it goes away.
            NumberPad(entry: field == .reps ? reps : weight, mark: field == .reps ? measured?.mark : .point,
                      plates: field == .reps ? nil : loading, confirm: .init(title: "Done", ok: weightOK && repsOK, action: save))
        }
        .onAppear {
            noteText = note ?? ""
            rpeValue = rpe
            bandColor = originalBand?.color
            bandThickness = originalBand?.thickness
            // A band is picked, not typed: no pad until the reps are tapped.
            if originalBand != nil { field = nil }
            comeBack()
        }
        .modifier(KeepsSet(isOn: keptAs != nil, kept: kept))
        // The note is written on the system's keyboard, which takes the pad's place. A tap on it may have come before the
        // pad was gone; the two are never up together.
        .onChange(of: noting) { _, now in if now { showPad(nil) } }
        // A plate or a bar's own weight belongs to the weight.
        .onChange(of: bar.building || bar.typing) { _, now in if now { showPad(.weight) } }
    }

    private var weightOK: Bool { withBand || NumberField.takes(weight: weight.wrappedValue, bodyweight: allowsBodyweight) }
    private var repsOK: Bool { NumberField.takes(count: reps.wrappedValue, measured) }

    private func showPad(_ next: Field?) {
        // Left with a number that can't be used, a box goes back to the one it had, in sight.
        if next != .weight, !weightOK { weightEdited = nil }
        if next != .reps, !repsOK { repsEdited = nil }
        if next == nil { bar.typeWeight() } else { noting = false }
        withAnimation(CardMotion.pad) { field = next }
    }

    private var kind: String { drop != nil ? "Drop" : isWarmup ? "Warm-up" : "Set" }

    /// Max, Failure and Warm-up save straight away with the numbers as typed, like Save.
    private func pills(deleteWord: Bool) -> some View {
        HStack(spacing: Theme.group) {
            if offersBand || originalBand != nil {
                BandButton(title: "Band", selected: withBand, hint: "Switches between a band and a weight") {
                    let on = !withBand
                    withAnimation(Theme.snappy) { bandPicked = on }
                    showPad(on ? nil : .weight)
                }
            } else if allowsMax || original.weight == .max {
                MaxButton(selected: original.weight == .max) {
                    useMax = true
                    save()
                }
            }
            if measured == nil {
                FailureButton(selected: original.failure) {
                    flipFailure = true
                    save()
                }
                .transition(Theme.grow())
            }
            if onSwitch != nil {
                WarmupButton(selected: isWarmup) {
                    switching = true
                    save()
                }
            }
            Spacer(minLength: 0)
            Button(role: .destructive) {
                // Nothing is asked: every page with this card has Undo.
                dismiss { withAnimation(Theme.motion(Theme.spring)) { onSave(nil) } }
            } label: {
                if deleteWord {
                    Label("Delete \(kind.lowercased())", systemImage: "trash")
                } else {
                    Image(systemName: "trash")
                }
            }
            .buttonStyle(.glassCapsule)
            .accessibilityLabel("Delete \(kind.lowercased())")
        }
    }

    /// A tile with a small label over the number; tapping anywhere in it focuses the number.
    /// `turn`: the label is a button that counts the set by time, or by reps again.
    private func box(label: String, focus: Field, turn: (() -> Void)? = nil, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            let words = Text(label)
                .font(.footnote.weight(.bold))
                .textCase(.uppercase)
            if let turn {
                Button(action: turn) {
                    HStack(spacing: 4) {
                        words.rolls(label, alignment: .center)
                        Image(systemName: "arrow.left.arrow.right").font(.caption2.weight(.semibold))
                    }
                    .padding(.leading, 12)
                    // The whole height a finger needs, without making this box taller than the one beside it.
                    .padding(.vertical, 14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.press)
                .padding(.vertical, -14)
                .accessibilityLabel(measured == nil ? "Counts reps" : "Counts time")
                .accessibilityHint(measured == nil ? "Counts this set by time" : "Counts this set by reps")
            } else {
                words.accessibilityHidden(true)
            }
            content()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .background(Theme.tile, in: Theme.squircleSmall)
        .modifier(TypingRing(on: field == focus))
        .contentShape(Theme.squircleSmall)
        .onTapGesture {
            bar.typeWeight()
            if focus == .weight { weight.wrappedValue.select() } else { reps.wrappedValue.select() }
            showPad(focus)
        }
    }

    private func save() {
        var set = original
        if useMax {
            set.weight = .max
        } else if withBand {
            if let band = Band(color: bandColor, thickness: bandThickness) {
                set.weight = .band(band)
                set.pair = false
            }
        } else if let w = NumberField.typedWeight(weight.wrappedValue.text), w != nil || allowsBodyweight {
            set.weight = w
        }
        if let measured {
            // Turned over and left empty: the set stays as it was.
            if let typed = measured.typed(reps.wrappedValue.text) {
                set = SetInput(weight: set.weight, pair: set.pair, measure: typed)
            }
        } else if let r = NumberField.typedReps(reps.wrappedValue.text) {
            set.count = r
            set.failure = false
        }
        if flipFailure {
            set.failure = !original.failure
            if !set.failure { set.count = max(set.count, 1) }
        }
        var changes: [() -> Void] = []
        if set != original { changes.append { [set] in onSave(set) } }
        if let onNote, cleanNote(noteText) != cleanNote(note ?? "") { changes.append { [noteText] in onNote(noteText) } }
        if let onRPE, rpeValue != rpe { changes.append { [rpeValue] in onRPE(rpeValue) } }
        if switching, let onSwitch { changes.append(onSwitch) }
        if dropping, let onDrop { changes.append(onDrop) }
        guard !changes.isEmpty else { return dismiss() }
        dismiss { for change in changes { withAnimation(Theme.spring) { change() } } }
    }
}

// MARK: - Note

private extension AppModel.LiftNote {
    var spoken: String { (planned ? "Note from your plan: " : "Note from last time: ") + text }
}

/// One note for the workout, kept in the log as a "Note: ..." line.
struct NoteSheet: View {
    /// What to do with the words once the card is gone, in place of saving them here.
    var onSave: ((String) -> Void)?
    @EnvironmentObject private var model: AppModel
    private var saved: String { model.waitingNote ?? model.shownNote ?? "" }
    @CloseCard private var dismiss
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        SheetCard(title: "Note", onCancel: { dismiss() }, onConfirm: save) {
            TextField("Note for this workout", text: $text, axis: .vertical)
                .font(.body)
                .lineLimit(4...8)
                .focused($focused)
                .noteTyping($text, done: save)
                .padding(16)
                .tapsInto($focused)
                .background(Theme.tile, in: Theme.squircle)
        }
        .onAppear {
            text = saved
            if onSave == nil, case let .note(typed)? = Unsaved.value(.card, as: KeptCard.self) { text = typed }
        }
        .modifier(KeepsCard(isOn: onSave == nil, kept: text == saved ? nil : .note(text)))
        .opensKeypad($focused)
        .ridesKeyboard()
    }

    private func save() {
        dismiss { [text] in
            if let onSave { onSave(text) } else { withAnimation(Theme.spring) { model.saveNote(text) } }
        }
    }
}

/// A note on one exercise or one set, kept in brackets on its line in the log. Empty removes it.
struct TextNoteSheet: View {
    /// The exercise's name or "Set 2".
    let title: String
    let initial: String
    /// The weights to pick from for the next time; nil where there is none to pick (a set's note, cardio, a band).
    var nextTime: AppModel.NextTime?
    var onPick: (Double?) -> Void = { _ in }
    let onSave: (String) -> Void
    @CloseCard private var dismiss
    @State private var text = ""
    @FocusState private var focused: Bool
    /// The weight picked here, as shown.
    @State private var picked: Double?
    /// The weight has a field of its own under the pills.
    @State private var typing = false
    @State private var typed = NumberEntry()
    /// The number pad is up for it, in place of the system's keyboard.
    @State private var padUp = false

    var body: some View {
        SheetCard(title: "Note", padUp: padUp, onCancel: { dismiss() }, onConfirm: save) {
            // The name on its own line: an exercise name is too long for the title between the two buttons.
            Text(title)
                .font(.title3.bold())
                .fontDesign(.rounded)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            TextField("Note", text: $text, axis: .vertical)
                .font(.body)
                // The weights under it need their room above the keyboard.
                .lineLimit(nextTime == nil ? 3...8 : 2...5)
                .focused($focused)
                .noteTyping($text, done: save)
                .padding(16)
                .tapsInto($focused)
                .background(Theme.tile, in: Theme.squircle)
            if let nextTime { weights(nextTime) }
        } pad: {
            NumberPad(entry: $typed, confirm: .init(title: "Done", action: save))
        }
        .onChange(of: focused) { _, now in if now, padUp { withAnimation(CardMotion.pad) { padUp = false } } }
        .onAppear {
            text = initial
            picked = nextTime?.picked
            guard case let .liftNote(name, typed, next)? = Unsaved.value(.card, as: KeptCard.self), name == title else { return }
            text = typed
            if nextTime != nil { picked = next }
        }
        .keepsUnsaved(.card, text == initial && picked == nextTime?.picked ? nil : KeptCard.liftNote(name: title, text: text, next: picked))
        .opensKeypad($focused)
        .ridesKeyboard()
    }

    private func save() {
        dismiss { [text, picked] in
            if text != initial { onSave(text) }
            if let nextTime, picked != nextTime.picked { onPick(picked) }
        }
    }

    /// The number pad for the weight, as the keyboard leaves.
    private func typeOnPad() {
        focused = false
        typed.select()
        withAnimation(CardMotion.pad) { padUp = true }
    }

    /// "Next time": today's weight and two steps on, one tap each, or any other typed. The lit one, tapped, is taken back.
    private func weights(_ next: AppModel.NextTime) -> some View {
        // A typed one stands on the keyboard's own pill.
        let own = picked.flatMap { weight in next.weights.contains { abs($0 - weight) < 0.01 } ? nil : weight }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Next time").font(.headline).fontDesign(.rounded)
                Spacer(minLength: 8)
                Text(next.unit).font(.subheadline.weight(.medium)).foregroundStyle(Theme.mid)
            }
            HStack(spacing: 8) {
                ForEach(Array(next.weights.enumerated()), id: \.offset) { _, weight in
                    let on = picked.map { abs($0 - weight) < 0.01 } ?? false
                    Button { pick(on ? nil : weight) } label: {
                        Text(jsNumber(weight)).monospacedDigit()
                    }
                    .buttonStyle(MaxCapsuleStyle(selected: on, fills: true))
                    .accessibilityLabel("\(jsNumber(weight)) \(next.unit) next time")
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
                Button { if typing { pick(nil) } else { typeWeight() } } label: {
                    ZStack {
                        if let own, !typing {
                            Text(jsNumber(own)).monospacedDigit().transition(Theme.grow())
                        } else {
                            Image(systemName: "keyboard").transition(Theme.grow())
                        }
                    }
                }
                .buttonStyle(MaxCapsuleStyle(selected: typing || own != nil, fills: true))
                .accessibilityLabel(own.map { "\(jsNumber($0)) \(next.unit) next time" } ?? "Type a weight")
            }
            if typing {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    NumberField(label: "Weight next time", entry: typed, active: padUp, size: 34)
                    Text(next.unit).font(.title3.weight(.semibold)).fixedSize()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
                .background(Theme.tile, in: Theme.squircleSmall)
                .contentShape(Theme.squircleSmall)
                .onTapGesture { typeOnPad() }
                .onChange(of: typed.text) { _, now in
                    // Emptied, or 0: no weight picked.
                    picked = NumberField.typedWeight(now)?.flatMap(\.value)
                }
                .transition(Theme.unfold)
            }
        }
        .animation(Theme.quick, value: picked)
    }

    private func pick(_ weight: Double?) {
        withAnimation(Theme.quick) {
            picked = weight
            typing = false
        }
        guard padUp else { return }
        withAnimation(CardMotion.pad) { padUp = false }
        focused = true
    }

    private func typeWeight() {
        typed = NumberEntry(picked.map(jsNumber) ?? "")
        withAnimation(CardMotion.pad) { typing = true }
        typeOnPad()
    }
}

/// "Couldn't do it": why, in one tap or in your own words, or not at all.
private struct NotDoneCard: View {
    let name: String
    let initial: String
    let onSave: (String) -> Void
    @CloseCard private var dismiss
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        SheetCard(title: "Couldn\u{2019}t do it", onCancel: { dismiss() }, onConfirm: save) {
            Text(properName(name))
                .font(.title3.bold())
                .fontDesign(.rounded)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            TextField("Why, if you like", text: $text, axis: .vertical)
                .font(.body)
                .lineLimit(2...5)
                .focused($focused)
                .noteTyping($text, done: save)
                .padding(16)
                .tapsInto($focused)
                .background(Theme.tile, in: Theme.squircle)
            PillFlow(spacing: 8) {
                ForEach(NotDone.reasons, id: \.self) { reason in
                    let on = text == reason
                    Button { withAnimation(Theme.quick) { text = on ? "" : reason } } label: { Text(reason) }
                        .buttonStyle(MaxCapsuleStyle(selected: on))
                        .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
        .onAppear {
            text = initial
            if case let .notDone(kept, why)? = Unsaved.value(.card, as: KeptCard.self), kept == name { text = why }
        }
        .keepsUnsaved(.card, text == initial ? nil : KeptCard.notDone(name: name, why: text))
        .opensKeypad($focused)
        .ridesKeyboard()
    }

    private func save() { dismiss { [text] in onSave(text) } }
}

/// A held card's Rename. What is typed stays in here: kept by the workout, every letter worked the whole page out again.
private struct EditNameCard: View {
    let name: String
    let save: (String) -> Void
    @EnvironmentObject private var model: AppModel
    @State private var text: String
    @CloseCard private var dismiss

    init(name: String, save: @escaping (String) -> Void) {
        self.name = name
        self.save = save
        _text = State(initialValue: name)
    }

    var body: some View {
        PromptCard(title: "Rename exercise", message: "Every set logged under this name moves with it.",
                   placeholder: "Name", text: $text, actionTitle: "Rename",
                   suggestions: text.isEmpty ? [] : (model.next + model.allNames + exerciseCatalog).filter {
                       model.key($0) != model.key(name)
                   }, about: name, action: {
            let typed = text
            dismiss { save(typed) }
        }, cancel: { dismiss() })
    }
}

private struct PlaceButton: View {
    @ObservedObject var model: AppModel
    let state: MenuState<Bool>
    let pick: MenuPick<Place>

    var body: some View {
        let isOpen = state.open != nil, shown = pick.value ?? model.place
        Button {
            state.open = state.open == nil ? true : nil
        } label: {
            SymbolWheel(symbols: model.places.map(model.symbol), index: model.places.firstIndex(of: shown) ?? 0,
                        size: 22)
                .font(.subheadline.weight(.semibold))
                .frame(width: 32, height: 32)
                // In here, not on the page: every layer on the page's own type is stack the phone needs to build it.
                // The icon alone, so the ring stays clear of the name beside it.
                .coachMark(.place, radius: 16)
                .fills(isOpen, off: .clear)
                .animation(MenuMotion.button(isOpen, calm: true), value: isOpen)
                .frame(width: Theme.tap, height: Theme.tap)
                .contentShape(Circle())
        }
        .buttonStyle(.press)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { state.frame = $0 }
        .accessibilityLabel("Place, \(shown.title)")
        .accessibilityHint("Shows the places to choose from for this whole workout")
    }
}

/// Where the page is, for the top bar: open at the top, compact further down, and in between as it was.
private enum BarZone: Equatable {
    case top, between, down
    init(_ y: CGFloat) { self = y > 64 ? .down : y < 36 ? .top : .between }
}

/// Where the workout page is scrolled to, for its top bar. A class of its own: in the page's state, each change worked out
/// all of the page again in the middle of a flick.
@MainActor @Observable private final class BarPlace {
    /// Past the logging area: the bar's items morph small and glide to the left.
    var down = false
    /// The exercise the page was scrolled down on. Another one takes the page to its top, so the bar opens up with the
    /// change itself: a moment later, buttons new to the bar flew out of it across the new name.
    var on: String?
    /// Content is under the bar: `TopGlass` shows behind it.
    var covers = false
}

/// Where the weight and reps, the row under them and the rep range card stand on the workout page, and how far it is
/// scrolled. And what opens and closes the card: one number, stepped once a frame, sets the card's height, and the page is
/// scrolled by the height the card really has (`FoldRuler`). Animated each by itself, they ran on two clocks, and Log set
/// under the card shook up and down by the difference. Set side by side, the scroll landed at once and the height some
/// frames one frame later. Only `grown` is observed, by the card alone.
@MainActor @Observable private final class RangePlace: NSObject {
    static let space = "rangePage"
    /// The top of the weight and reps, the bottom of the row with the range in it, and the card's height.
    @ObservationIgnored var tiles: CGFloat = 0
    @ObservationIgnored var row: CGFloat = 0
    @ObservationIgnored var card: CGFloat = 0
    /// The page: what stands right under the top bar, how much shows between the bars, and where it ends.
    @ObservationIgnored var y: CGFloat = 0
    @ObservationIgnored var height: CGFloat = 0
    @ObservationIgnored var end: CGFloat = 0
    /// Where the page was before it moved up for the card, and the exercise that was on it.
    @ObservationIgnored var home: CGFloat?
    @ObservationIgnored var on: String?
    @ObservationIgnored var turn = 0
    /// The card is open, or on its way there.
    @ObservationIgnored var opens = false
    /// The room the open card takes, its gap included.
    @ObservationIgnored var full: CGFloat = 0
    /// The room it takes now. Nil when it stands open and has the height it needs.
    var grown: CGFloat?

    /// Something in the page, to find its scroll view by.
    @ObservationIgnored weak var mark: UIView?
    @ObservationIgnored private weak var page: UIScrollView?
    /// The page's offset with the card closed, and how much further it is with the card open.
    @ObservationIgnored private var closed: CGFloat = 0
    @ObservationIgnored private var shift: CGFloat = 0
    /// 0 closed, 1 open.
    @ObservationIgnored private var share: CGFloat = 0
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var last: CFTimeInterval?
    @ObservationIgnored private var time: TimeInterval = 0
    @ObservationIgnored private var start: CGFloat = 0
    @ObservationIgnored private var speed: CGFloat = 0
    @ObservationIgnored private var pace: CGFloat = 0
    @ObservationIgnored private var stays: () -> Bool = { true }
    @ObservationIgnored private var done: (Bool) -> Void = { _ in }
    private static let spring = Spring(duration: 0.34, bounce: 0)

    var moves: Bool { link != nil }

    /// Where the page stands with the card closed and with it open. The same for both: the page stays where it is.
    func glide(from: CGFloat, to: CGFloat) {
        page = nil
        shift = 0
        guard from != to else { return }
        var next = mark?.superview
        while let view = next, page == nil {
            page = view as? UIScrollView
            next = view.superview
        }
        guard let page else { return }
        closed = page.contentOffset.y - y + from
        shift = to - from
    }

    /// Goes to open or closed from wherever it is, at the speed it has.
    func move(at once: Bool, while stays: @escaping () -> Bool, done: @escaping (Bool) -> Void) {
        self.stays = stays
        self.done = done
        if link == nil {
            share = opens ? 0 : min(1, (grown ?? full) / max(1, full))
            pace = 0
        }
        speed = pace
        start = share
        time = 0
        if once || share == (opens ? 1 : 0) {
            share = opens ? 1 : 0
            return finish()
        }
        guard link == nil else { return }
        last = nil
        let link = CADisplayLink(target: self, selector: #selector(step(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func step(_ link: CADisplayLink) {
        // A late frame holds it up, and never makes it jump.
        time += min(link.targetTimestamp - (last ?? link.timestamp), 1 / 30)
        last = link.targetTimestamp
        let goal: CGFloat = opens ? 1 : 0, way = goal - start
        // `speed` is the one it turned round with; `pace` the one it has now.
        share = min(1, max(0, start + Self.spring.value(target: way, initialVelocity: speed, time: time)))
        pace = Self.spring.velocity(target: way, initialVelocity: speed, time: time)
        if abs(goal - share) * max(full, abs(shift)) < 0.3 {
            share = goal
            finish()
        } else {
            place()
        }
    }

    private func finish() {
        link?.invalidate()
        link = nil
        if opens {
            withTransaction(Transaction(animation: nil)) { grown = nil }
        } else {
            place()
        }
        // The card goes, and the room under the page, once the last height is on screen.
        let turn = self.turn
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(50))
            guard self.turn == turn, self.link == nil else { return }
            self.follow(self.opens ? self.full : 0)
            self.page = nil
            self.done(self.opens)
        }
    }

    private func place() {
        let pixel = max(1, mark?.traitCollection.displayScale ?? 2)
        let room = min(full, max(0, (full * share * pixel).rounded() / pixel))
        withTransaction(Transaction(animation: nil)) { grown = room }
    }

    /// The card is this high on screen, in the frame being drawn: the page goes with it.
    func follow(_ height: CGFloat) {
        guard let page else { return }
        // Another exercise, or a finger on the page: it goes where they take it.
        guard stays(), !page.isDragging, !page.isDecelerating else { return self.page = nil }
        let pixel = max(1, page.traitCollection.displayScale)
        let y = closed + (shift * min(1, max(0, height / max(1, full))) * pixel).rounded() / pixel
        if page.contentOffset.y != y { page.contentOffset.y = y }
    }
}

/// The card as far as it has opened: cut off at its lower edge, with round corners all the way, over the gap above it.
private struct RangeFold: ViewModifier {
    let place: RangePlace
    let gap: CGFloat
    func body(content: Content) -> some View {
        let grown = place.grown
        // The gap opens in step with the card.
        let above = grown.map { gap * min(1, $0 / max(1, place.full)) } ?? gap
        FoldLayout(grown: grown, above: above) { content }
            .background { FoldRuler(place: place) }
            .clipShape(BelowGap(gap: above, cuts: grown != nil))
    }
}

private struct FoldLayout: Layout {
    let grown: CGFloat?
    let above: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let card = subviews.first else { return .zero }
        let size = card.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: size.width, height: grown ?? above + size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: CGPoint(x: bounds.minX, y: bounds.minY + above),
                              proposal: ProposedViewSize(width: bounds.width, height: nil))
    }
}

private struct BelowGap: Shape {
    let gap: CGFloat
    /// Standing open, nothing is cut: a pressed button may swell past the edge.
    let cuts: Bool
    func path(in rect: CGRect) -> Path {
        guard cuts else { return Path(rect.insetBy(dx: -400, dy: -400)) }
        return Theme.squircleSmall.path(in: CGRect(x: rect.minX, y: rect.minY + gap, width: rect.width,
                                                   height: max(0, rect.height - gap)))
    }
}

/// As high as the card with its gap. It is laid out in the very frame that draws a new height, whichever that is, so the
/// scroll set from it can't come a frame before or after what stands under the card.
private struct FoldRuler: UIViewRepresentable {
    let place: RangePlace

    final class Ruler: UIView {
        weak var place: RangePlace?
        override func layoutSubviews() {
            super.layoutSubviews()
            place?.follow(bounds.height)
        }
    }

    func makeUIView(context: Context) -> Ruler {
        let view = Ruler()
        view.isUserInteractionEnabled = false
        view.place = place
        return view
    }
    func updateUIView(_ view: Ruler, context: Context) { view.place = place }
}

/// An empty view in the page, for `RangePlace.glide`.
private struct RangeMark: UIViewRepresentable {
    let place: RangePlace
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        place.mark = view
        return view
    }
    func updateUIView(_ view: UIView, context: Context) { place.mark = view }
}

/// Tells where a part of the page stands in it.
private struct RangeSpot: ViewModifier {
    let found: (CGRect) -> Void
    func body(content: Content) -> some View {
        content.onGeometryChange(for: CGRect.self) { spot in
            spot.frame(in: .named(RangePlace.space))
        } action: { found($0) }
    }
}

private struct RangePage: ViewModifier {
    let place: RangePlace
    let room: CGFloat
    func body(content: Content) -> some View {
        content
            .coordinateSpace(.named(RangePlace.space))
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { place.end = $0 }
            .background { RangeMark(place: place) }
            .padding(.bottom, room)
    }
}

private struct RangeScroll: ViewModifier {
    let place: RangePlace
    func body(content: Content) -> some View {
        content.onScrollGeometryChange(for: CGRect.self) { page in
            CGRect(x: 0, y: page.contentOffset.y + page.contentInsets.top, width: 0,
                   height: page.containerSize.height - page.contentInsets.top - page.contentInsets.bottom)
        } action: { _, now in
            place.y = now.minY
            place.height = now.height
        }
    }
}

/// Taps on Undo, Log set and Drop set while logging. Not observed but for `guards`, so a tap draws nothing by itself.
@MainActor @Observable private final class UndoTaps {
    static let space = "undoTaps"
    /// Where Undo stands, in the buttons.
    @ObservationIgnored var spot = CGRect.zero
    /// The exercise Undo has just gone back to.
    @ObservationIgnored var back: String?
    @ObservationIgnored private var last: TimeInterval = 0
    @ObservationIgnored private var hurried = false
    @ObservationIgnored private var over: Task<Void, Never>?
    /// A tap was just made: until a moment without one, its place takes touches and does nothing with them.
    private(set) var guards = false

    /// For what the tap just made changes. Tap after tap, whichever of them it is on, each movement is over before the
    /// next one, or they piled up and the taps had to wait. The same for all of them: with a slow one for Log set and a
    /// quick one for Undo, back and forth looked uneven.
    var pace: Animation {
        hurried && ProcessInfo.processInfo.systemUptime - last < 0.2 ? Theme.quick : Theme.spring
    }

    /// `guarding`: Undo's place, after this.
    func tapped(guarding: Bool = true) {
        let now = ProcessInfo.processInfo.systemUptime
        hurried = now - last < 0.5
        last = now
        guard guarding else { return }
        if !guards { guards = true }
        over?.cancel()
        over = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            if !Task.isCancelled { self?.guards = false }
        }
    }

    @ObservationIgnored private var finishQuiet: TimeInterval = 0

    /// Finish has taken the main button's place.
    func finishCame() { finishQuiet = ProcessInfo.processInfo.systemUptime }

    /// False for a tap that only carries on from the ones before Finish came up. Each such tap starts the wait anew.
    func finishIsMeant() -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        defer { finishQuiet = now }
        return now - finishQuiet > 0.7
    }

    func wentBack(to page: String?) -> Bool {
        defer { back = nil }
        return back != nil && back == page
    }
}

/// With nothing left to undo, the button is gone but the finger may still be tapping: whatever has come up in its place
/// (the warm-ups, "Fill all 4") is not what it means.
private struct UndoGuard: View {
    let taps: UndoTaps
    let shown: Bool

    var body: some View {
        if taps.guards, !shown {
            Color.clear
                .frame(width: taps.spot.width, height: taps.spot.height)
                .contentShape(Rectangle())
                .onTapGesture { taps.tapped() }
                .offset(x: taps.spot.minX, y: taps.spot.minY)
                .accessibilityHidden(true)
                .transition(.identity)
        }
    }
}

/// Never lower than it has been since `on` last changed. Nil: as high as what is in it.
private struct KeepsHeight: ViewModifier {
    let on: String?
    @State private var tallest: Seen?

    private struct Seen: Equatable { let on: String, type: DynamicTypeSize, size: CGSize }
    @Environment(\.dynamicTypeSize) private var typeSize

    func body(content: Content) -> some View {
        let on = on, type = typeSize
        content
            .onGeometryChange(for: Seen?.self) { page in
                on.map { Seen(on: $0, type: type, size: page.size) }
            } action: { now in
                guard let now else { return tallest = nil }
                if let seen = tallest, seen.on == now.on, seen.type == now.type, seen.size.height >= now.size.height { return }
                tallest = now
            }
            .frame(minHeight: tallest.flatMap { $0.on == on && $0.type == type ? $0.size.height : nil }, alignment: .topLeading)
    }
}

/// `low` at 0, `high` at 1.
private func between(_ low: CGFloat, _ high: CGFloat, _ share: CGFloat) -> CGFloat { low + (high - low) * share }

/// How clear something is that has this share of its room: gone before its room is, so nothing is left of it at the edge.
private func barSeen(_ share: CGFloat) -> CGFloat { min(1, max(0, (share - 0.3) / 0.7)) }

/// What the top bar needs to know that is the same in every frame of its way.
private struct BarFacts {
    let name: BarNameFit
    let overWords: Bool
    let shortDate: Bool
}

/// The top bar's way from the top of the page (`open` 1) to scrolled down (0), and whether the calculator and chart are in
/// it. Everything in the row is drawn from these two numbers, anew in each frame, and SwiftUI animates none of it by
/// itself: `transaction(value:)` takes the animation off what changes with them, and off nothing else, so a rest that
/// ends and a digit that rolls keep theirs.
private struct BarMorph<Row: View>: View, Animatable {
    var open: CGFloat
    var tools: CGFloat
    @ViewBuilder let row: (CGFloat, CGFloat) -> Row
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(open, tools) }
        set { (open, tools) = (newValue.first, newValue.second) }
    }

    var body: some View {
        let open = min(1, max(0, open)), tools = min(1, max(0, tools))
        row(open, tools)
            .transaction(value: [open, tools]) { $0.animation = nil }
    }
}

/// The timer or date, the name, the calculator and chart, then the buttons. Open, the name stands in the middle of the
/// room the others leave, and the buttons at the end; compact, all of it closes up at the start.
private struct BarRow: Layout {
    /// 1 at the top of the page, 0 scrolled down.
    let open: CGFloat
    /// How much of their size the calculator and chart have: their gap comes with them.
    let tools: CGFloat
    private static let gap: CGFloat = 8

    /// What stands before each: the gap, and its part of the free room.
    private func before(_ i: Int) -> CGFloat {
        switch i {
        case 0: 0
        case 2: Self.gap * min(1, tools)
        case 1, 3: Self.gap * (1 + open)
        default: Self.gap
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let row = sizes.enumerated().reduce(0) { $0 + before($1.offset) + $1.element.width }
        let offered = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? row
        return CGSize(width: max(row, offered), height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let row = sizes.enumerated().reduce(0) { $0 + before($1.offset) + $1.element.width }
        let side = max(0, bounds.width - row) / 2 * open
        var x = bounds.minX
        for (i, view) in subviews.enumerated() {
            x += before(i) + (i == 1 || i == 3 ? side : 0)
            view.place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading, proposal: .unspecified)
            x += sizes[i].width
        }
    }
}

/// The calculator and chart in the top bar, gone (0) or there (1). One number for how much of them shows and
/// their room in the row: each animated by itself, a flick down and straight back up turned them round at
/// different speeds.
private struct BarToolsSize: ViewModifier {
    let share: CGFloat

    /// Gone before the bar has come to rest: the last of a movement that slows down was a dot standing beside Note.
    static func size(_ share: CGFloat) -> CGFloat { max(0, (share - 0.12) / 0.88) }

    func body(content: Content) -> some View {
        let size = Self.size(share)
        // Seen only once it has most of its room, so it never lies over what stands beside it.
        let seen = min(1, max(0, 2.5 * size - 1.5))
        content
            .frame(width: 84, height: Theme.tap)
            .scaleEffect(max(0.6, size))
            .opacity(seen)
            .frame(width: 84 * size, height: Theme.tap)
            // The bar draws the glass of all its buttons together, and an opacity set around one of them does nothing:
            // hidden that way, it stood over the gym's icon and Note. Out of sight it has no glass at all.
            .glassEffect(seen > 0 ? .regular.interactive() : .identity, in: Capsule())
    }
}

/// A word that draws out from behind what stands at its `from` end, and back: its room goes from nothing (0) to its width
/// (1), and the word keeps that end in place. Clipped by whoever uses it.
struct DrawsOut: Layout {
    var share: CGFloat
    let from: HorizontalEdge
    var animatableData: CGFloat {
        get { share }
        set { share = newValue }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let word = subviews.first?.sizeThatFits(.unspecified) ?? .zero
        return CGSize(width: word.width * min(1, max(0, share)), height: word.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: CGPoint(x: from == .leading ? bounds.minX : bounds.maxX, y: bounds.minY),
                              anchor: from == .leading ? .topLeading : .topTrailing, proposal: .unspecified)
    }

    func explicitAlignment(of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize,
                           subviews: Subviews, cache: inout ()) -> CGFloat? {
        subviews.first?.dimensions(in: .unspecified)[explicit: guide]
    }
}

/// The workout name in the top bar. Its lines are the same at the top of the page and scrolled down, and only its size
/// goes from one to the other: broken anew for every width the bar had on the way, it was cut to "Upe", and the two
/// layouts faded over each other.
private struct BarName: View, Animatable {
    let lines: String
    var size: CGFloat
    var animatableData: CGFloat {
        get { size }
        set { size = newValue }
    }

    var body: some View {
        Text(lines)
            .font(.system(size: max(1, size), weight: .semibold))
            .contentTransition(.identity)
            .fixedSize()
    }
}

/// Where the workout name breaks, and how large it is in the open bar and in the compact one.
@MainActor private struct BarNameFit {
    let lines: String
    let full: CGFloat
    let small: CGFloat
    /// The room at each end of the compact bar's glass, so its round ends stay clear of the first and last line.
    let inset: CGFloat

    private struct Ask: Hashable {
        let name: String
        let category: UIContentSizeCategory
        let tiny: Bool
        let full: CGFloat
        let small: CGFloat
        let inset: CGFloat
    }

    /// The last ones worked out: the bar is drawn again every second of a rest.
    private static var known: [Ask: BarNameFit] = [:]

    static func width(_ text: String, _ size: CGFloat) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: size, weight: .semibold)]).width)
    }

    static func of(_ name: String, category: UIContentSizeCategory, tiny: Bool, full: CGFloat, small: CGFloat,
                   inset: CGFloat) -> BarNameFit {
        let ask = Ask(name: name, category: category, tiny: tiny, full: full, small: small, inset: inset)
        if let fit = known[ask] { return fit }
        let traits = UITraitCollection(preferredContentSizeCategory: category)
        func usual(_ style: UIFont.TextStyle) -> CGFloat {
            UIFont.preferredFont(forTextStyle: style, compatibleWith: traits).pointSize
        }
        let large = usual(.headline), low = usual(tiny ? .caption1 : .subheadline)
        // "Push ·" is one piece: no line starts with the dot.
        var words: [String] = []
        for word in name.split(whereSeparator: \.isWhitespace).map(String.init) {
            if word == "\u{00B7}", let last = words.popLast() { words.append(last + " " + word) } else { words.append(word) }
        }
        if words.isEmpty { words = [name] }
        var fit = BarNameFit(lines: name, full: large, small: low, inset: inset)
        // A name of many words has no room for all of them, on a small phone above all: it wants letters too small to
        // read, or a bar wider than the screen, with Finish off its edge. The last words go then, whole ones and with no
        // dots; the options the name opens show all of it, as Today and History do.
        while true {
            var best: BarNameFit?, score: CGFloat = 0
            for count in 1...min(3, words.count) {
                let lines = split(words, into: count, large)
                let compact = size(lines, upTo: low, room: small, inset: inset)
                let next = BarNameFit(lines: lines.joined(separator: "\n"), full: size(lines, upTo: large, room: full),
                                      small: compact, inset: ends(lines, compact, atLeast: inset))
                let now = min(next.full / large, next.small / low)
                // Another line only where it makes the name clearly larger.
                if best == nil || now > score * 1.08 { (best, score) = (next, now) }
            }
            if let best { fit = best }
            guard words.count > 1, min(fit.full, fit.small) < 8.5 else { break }
            words.removeLast()
            while words.count > 1, let last = words.last, ["and", "with", "&", "+", "-", "of", "for"].contains(last.lowercased()) {
                words.removeLast()
            }
            if let last = words.last, last.hasSuffix(" \u{00B7}") { words[words.count - 1] = String(last.dropLast(2)) }
        }
        if known.count > 40 { known = [:] }
        known[ask] = fit
        return fit
    }

    /// The words over `count` lines, the longest line as short as it can be.
    private static func split(_ words: [String], into count: Int, _ size: CGFloat) -> [String] {
        guard count > 1, words.count > 1 else { return [words.joined(separator: " ")] }
        var best: [String] = [], least = CGFloat.infinity
        for end in 1...(words.count - count + 1) {
            let lines = [words[..<end].joined(separator: " ")] + split(Array(words[end...]), into: count - 1, size)
            let widest = lines.map { width($0, size) }.max() ?? 0
            if widest < least { (best, least) = (lines, widest) }
        }
        return best
    }

    /// The room beside the widest line that keeps every line 3 points inside the round ends of a capsule 44 points high.
    private static func ends(_ lines: [String], _ size: CGFloat, atLeast least: CGFloat) -> CGFloat {
        let font = UIFont.systemFont(ofSize: size, weight: .semibold)
        let widths = lines.map { width($0, size) }, widest = widths.max() ?? 0
        return widths.enumerated().map { i, wide in
            let middle = (CGFloat(i) - CGFloat(lines.count - 1) / 2) * font.lineHeight
            let edge = min(22, abs(middle) + font.capHeight / 2)
            return 22 - (22 * 22 - edge * edge).squareRoot() + 3 - (widest - wide) / 2
        }.reduce(least, max).rounded(.up)
    }

    /// The largest size, up to the usual one, at which `lines` fit in `room` and in the bar's 44 points. With an `inset`
    /// the glass's round ends are in that room too.
    private static func size(_ lines: [String], upTo usual: CGFloat, room: CGFloat, inset: CGFloat? = nil) -> CGFloat {
        var size = usual
        while size > 4 {
            let height = UIFont.systemFont(ofSize: size, weight: .semibold).lineHeight * CGFloat(lines.count)
            if height <= 44, (lines.map { width($0, size) }.max() ?? 0) + (inset.map { 2 * ends(lines, size, atLeast: $0) } ?? 0) <= room { break }
            size -= 0.25
        }
        return size
    }
}

/// What reads `BarPlace` is drawn in here, so a scroll redraws this and not the page around it.
private struct Follows<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View { content() }
}

/// The place's choices: each one comes out of the button on the top bar and draws out into a capsule at its place under
/// it. Tapping outside them puts them back.
private struct PlaceChoices: View {
    @ObservedObject var model: AppModel
    let state: MenuState<Bool>
    let pick: MenuPick<Place>
    let shift: CGFloat
    /// The room beside the crease; nil: all of it.
    let width: CGFloat?

    var body: some View {
        let shown = pick.value ?? model.place
        ZStack(alignment: .top) {
            if state.open != nil {
                Color.black.opacity(0.001)
                    .contentShape(Rectangle())
                    .onTapGesture { state.open = nil }
                    .transition(.identity)
            }
            StateMenu(state: state, key: true, calm: true) {
                PillFlow(spacing: 8, centered: true) {
                    ForEach(model.places, id: \.self) { place in
                        let on = place == shown
                        Button {
                            if !on {
                                pick.pick(place) {
                                    if place != model.place { withAnimation(Theme.spring) { model.setPlace(place) } }
                                }
                            }
                            state.open = nil
                        } label: {
                            Label(place.title, systemImage: model.symbol(place))
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.5)
                                .padding(.horizontal, 14)
                                .frame(height: Theme.tap)
                                // Solid, so the workout underneath never shows through.
                                .menuCapsule(selected: on, from: .middle)
                        }
                        .buttonStyle(.press)
                        .accessibilityAddTraits(on ? .isSelected : [])
                        .menuTravels(from: CGPoint(x: state.frame.midX, y: state.frame.midY))
                    }
                }
                .padding(.top, 8)
                .padding(.horizontal, 20)
                .frame(maxWidth: width ?? .infinity)
                .offset(x: shift)
            }
        }
        .sensoryFeedback(.selection, trigger: shown)
    }
}

/// What the workout title opens: a short card with what belongs to this workout alone. The workouts it can be
/// instead, one tap each (Henry, 2027-01-02: no button and no screen of its own for that), effort as a glass choice bar, the
/// rest timer as one switch, then Rename and Add workout as two big glass buttons. The place has its own button
/// beside the title.
private struct WorkoutOptionsSheet: View {
    @EnvironmentObject private var model: AppModel
    @Binding var cover: WorkoutCover?
    @Binding var newDay: String
    @Binding var sessionName: String
    /// The card shows a pick at once, and the workout takes it on when the taps have stopped. Done at each tap, working
    /// out every set again held the card still, and the pill jumped (Henry, 2027-01-02).
    let effortPick: MenuPick<Effort>
    let switchTo: (String) -> Void
    @CloseCard private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func pick(_ new: Effort) {
        effortPick.pick(new, after: MenuMotion.settledTime) {
            if new != model.todayEffort { withAnimation(reduceMotion ? nil : Theme.snappy) { model.changeEffort(new) } }
        }
    }

    var body: some View {
        let effort = effortPick.value ?? model.todayEffort
        VStack(alignment: .leading, spacing: Theme.group) {
            CardBar(title: model.today.day ?? "Workout", close: { cover = nil })

            // The first that fits: every workout at once, or else a list that scrolls.
            ViewThatFits(in: .vertical) {
                workouts
                ScrollView { workouts }.scrollBounceBehavior(.basedOnSize)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Effort").font(.subheadline.weight(.semibold))
                ChoiceBar(options: Effort.allCases.map { ($0.title, $0) },
                          selection: Binding(get: { effort }, set: { pick($0) }),
                          symbol: { $0.symbol })
                Text(effort.line)
                    .font(.footnote)
                    .rolls(effort.line)
                    .animation(reduceMotion ? nil : Theme.quick, value: effort)
            }

            Toggle(isOn: Binding(get: { model.prefs.restTimer }, set: { on in
                if on, model.prefs.restNotify { RestNotifications.requestPermission() }
                model.setRestTimer(on)
            })) {
                Label("Rest timer", systemImage: "timer")
            }
            .font(.body.weight(.semibold))
            .toggleStyle(.dossier)
            .padding(.horizontal, 16)
            .frame(minHeight: 56)
            .background(Theme.tile, in: Theme.squircleSmall)

            HStack(spacing: 8) {
                action("Rename", "pencil") {
                    newDay = model.today.day ?? ""
                    cover = .rename
                }
                action("Add workout", "plus") {
                    sessionName = ""
                    cover = .session
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(.horizontal, 20)
        .padding(.top, 22)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity)
        .cardSurface()
    }

    /// The workouts today's can be instead, one tap each, as in History.
    private var workouts: some View {
        let now = model.today.day.flatMap { normalizeDay($0).key }
        return PillFlow(spacing: 8) {
            ForEach(model.switchNames, id: \.self) { name in
                let on = normalizeDay(name).key == now
                Button(name) { if on { cover = nil } else { dismiss { switchTo(name) } } }
                    .buttonStyle(ChoiceStyle(on: on))
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityHint(on ? "" : "Switches this workout. What you logged stays.")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// An icon over its name on a big glass squircle.
    private func action(_ title: String, _ symbol: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.body.weight(.semibold))
                Text(title).font(.footnote.weight(.semibold)).lineLimit(2).multilineTextAlignment(.center)
                    .minimumScaleFactor(0.7)
            }
        }
        .buttonStyle(GlassSquircleStyle(height: 64, radius: Theme.radiusSmall))
    }
}

/// The exercise whose chart card is up (`AppRoute.progressExercise`), for the root's card cover.
struct ProgressCardTarget: Identifiable {
    let name: String
    var id: String { name }
}

/// The exercise chart, presented by the root over the whole app like every other card (it used to be an
/// overlay of its own, which could not be opened a second time). The grabber sits on the card, the name is its
/// first line, and the card is as tall as its contents: a short history gives a short card, a long one fills
/// the screen and scrolls.
struct WorkoutProgressCard: View {
    let name: String
    @EnvironmentObject private var model: AppModel
    @CloseCard private var dismiss

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.radiusLarge, style: .continuous)
        VStack(spacing: Theme.group) {
            CardBar(title: name, closeLabel: "Close progress", close: { dismiss() })
            .padding(.horizontal, 20)
            .padding(.top, 22)
            // The first that fits: everything at its own height, or else the scrolling version, full height.
            ViewThatFits(in: .vertical) {
                detail(scrolls: false)
                detail(scrolls: true)
            }
        }
        .frame(maxWidth: .infinity)
        .background(Theme.background)
        .clipShape(shape)
        .overlay { shape.strokeBorder(Theme.edge, lineWidth: 1) }
        .padding(.horizontal, 8)
        .padding(.bottom, 8)
    }

    private func detail(scrolls: Bool) -> some View {
        let key = exerciseKey(name, model.settings.aliases)
        let chart = model.chart(for: key)
        return ExerciseDetail(key: key, name: name, points: chart.points, weighed: chart.weighed, recent: chart.history, reps: chart.reps,
                              firstDate: chart.firstDate, showsCombine: false, scrolls: scrolls)
    }
}

extension Color {
    static let warmWell = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 49/255, green: 49/255, blue: 52/255, alpha: 1)
            : UIColor(red: 241/255, green: 241/255, blue: 245/255, alpha: 1)
    })
}

/// Deleted warm-ups, one or all of an exercise's, kept for Undo.
struct DeletedWarmup: Equatable {
    let id = UUID()
    let name: String
    /// Where the first of them was.
    let index: Int
    let sets: [SetInput]
    /// The suggestion was not on screen before. It opens above the warm-ups, so it waits until Undo has gone: it pushed
    /// Undo behind the tab bar.
    let rampWaits: Bool
    /// Deleted while its weight and reps stood on the tiles.
    let fromTiles: Bool

    var message: String { sets.count == 1 ? "Warm-up deleted" : "\(sets.count) warm-ups deleted" }
}

/// A warm-up ramp just filled in, kept for Undo.
struct FilledRamp: Equatable {
    let id = UUID()
    let name: String
    let count: Int
    let source: WarmupRamp.Source
    /// The exercise's warm-ups right after the fill.
    let warmups: [SetInput]

    /// Where the ramp came from, in a line.
    var message: String {
        switch source {
        case .yours: return "Ramp from your last warm-ups."
        case let .another(exercise, _): return "Ramp shaped like your \(exercise) warm-ups."
        case .suggested: return "Suggested ramp. Change any warm-up and next time follows yours."
        }
    }
}

/// What just happened, with Undo, along the bottom for a few seconds. Slid down, it goes at once. How far it is pulled is
/// its own state, so a drag moves only this bar and never works out the workout behind it.
struct UndoBar: View {
    let text: String
    let icon: String
    let label: String
    let id: UUID
    let seconds: Double
    let margin: CGFloat
    let undo: () -> Void
    let dismiss: (UUID) -> Void
    @State private var pull: CGFloat = 0
    /// Let go on its way down.
    @State private var leaving = false
    @GestureState private var held = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Wait: Equatable { let id: UUID, held: Bool }

    var body: some View {
        HStack(spacing: 12) {
            Label {
                Text(text)
                    .lineLimit(4).minimumScaleFactor(0.8)
                    .fixedSize(horizontal: false, vertical: true)
                    // Another one before this is gone: its words take their place.
                    .rolls(text)
            } icon: {
                Image(systemName: icon).contentTransition(.symbolEffect(.replace))
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.text)
            .frame(maxWidth: .infinity, alignment: .leading)
            Button("Undo", action: undo)
                .buttonStyle(.glassCapsule).felt()
                .accessibilityLabel(label)
        }
        .padding(.leading, 18)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .frame(minHeight: 56)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .contentShape(Rectangle())
        // Before the button's own touch, so a slide can start on Undo too. A tap never moves this far.
        .highPriorityGesture(slide)
        .padding(.horizontal, margin)
        .padding(.bottom, 8)
        .geometryGroup()
        .offset(y: pull)
        .allowsHitTesting(!leaving)
        .accessibilityAction(named: "Dismiss") { dismiss(id) }
        // The time starts again once the finger is off it.
        .task(id: Wait(id: id, held: held)) {
            guard !held, !leaving else { return }
            try? await Task.sleep(for: .seconds(Spoken.stays(seconds)))
            if !Task.isCancelled { dismiss(id) }
        }
        .onChange(of: id, initial: true) { _, _ in Spoken.say("\(text). Undo is available.") }
        // The next one, before this has left: it stands in its place.
        .onChange(of: id) { _, _ in
            leaving = false
            settle()
        }
        // The system took the touch away: no end of the drag is told then.
        .onChange(of: held) { _, now in
            guard !now else { return }
            DispatchQueue.main.async { if !held, !leaving { settle() } }
        }
    }

    private var slide: some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .updating($held) { _, held, _ in held = true }
            .onChanged { value in
                guard !leaving else { return }
                let down = value.translation.height
                // In the gesture's own transaction, what follows takes over its speed (see `CardStage`).
                withTransaction(Transaction()) { pull = down > 0 ? down : rubber(down, room: 30) }
            }
            .onEnded { value in
                guard !leaving else { return }
                let speed = value.velocity.height
                guard pull > 28 && speed > -100 || pull > 6 && speed > 350 else { return settle() }
                leaving = true
                // Past the tab bar and the edge of the screen, no slower than the finger let it go.
                let end: CGFloat = 240
                let time = min(0.3, max(0.14, 1.5 * (end - pull) / max(speed, 1)))
                let gone = id
                withAnimation(reduceMotion ? nil : .easeOut(duration: time)) {
                    pull = max(end, pull)
                } completion: {
                    if leaving { dismiss(gone) }
                }
            }
    }

    private func settle() {
        guard pull != 0 else { return }
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.28)) { pull = 0 }
    }
}

/// "Set 2 deleted" with Undo. `clear`: it has gone, or was used.
struct DeletionUndoBar: View {
    let deleted: Deletion
    let margin: CGFloat
    let clear: () -> Void
    @EnvironmentObject private var model: AppModel

    var body: some View {
        UndoBar(text: deleted.title, icon: "trash", label: "Undo, \(deleted.title)", id: deleted.id, seconds: 10, margin: margin) {
            withAnimation(Theme.motion(Theme.spring)) {
                model.undo(deleted)
                clear()
            }
        } dismiss: { if $0 == deleted.id { withAnimation(Theme.motion(Theme.snappy), clear) } }
    }
}

/// A warm-up row whose options card is up.
private struct WarmupPick: Identifiable {
    let index: Int
    let set: SetInput
    var id: Int { index }
}

/// Cut off only at its start. Above, below and after it there is room, for the touch around a button in it.
private struct AfterCount: Shape {
    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX, y: rect.minY - 14, width: rect.width + 40, height: rect.height + 28))
    }
}
