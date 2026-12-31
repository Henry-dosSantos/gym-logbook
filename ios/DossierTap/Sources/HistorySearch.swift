import DossierCore
import SwiftUI

/// Search in History. At rest it is only the round magnifying glass beside the title, and History under it is as it
/// always was. A tap grows the glass into the field, and the month makes room for it; the first letter brings the
/// results up over the month. X puts everything back as it was, the month and how far it was scrolled included.
@MainActor @Observable final class HistorySearchState {
    var isOpen = false
    /// Opened on a page that was scrolled down, where the title is gone: the field takes the title's row, and nothing
    /// under it has to move.
    var inRow = false
    var query = ""
    /// The field has finished opening: the system's own text field takes the place of its words, and the keyboard comes.
    /// Made on the tap, and carried along on the way, it held up the first frames.
    private(set) var typing = false
    /// The field on its way out of its glass and back.
    let glide = SearchGlide(folded: true)
    /// The page is scrolled down (its bar's own word for it).
    @ObservationIgnored var compact = false

    var hasWords: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    /// In an animated change, for what comes and goes with the field.
    func open(atOnce: Bool) {
        guard !isOpen else { return }
        // Still on its way back: it opens where it was.
        if glide.fold == 1 { inRow = compact }
        isOpen = true
        glide.go(folded: false, atOnce: atOnce) { [weak self] in self?.typing = true }
    }

    func close(atOnce: Bool) {
        isOpen = false
        typing = false
        glide.go(folded: true, atOnce: atOnce)
    }
}

/// Where the search stands on the page, in the page bar's own measures: a title row of 52, a gap, the field.
private enum SearchPlace {
    static let row: CGFloat = 52
    static let gap: CGFloat = SearchFold.gap
    static let under: CGFloat = 8
}

struct HistorySearch: View {
    let state: HistorySearchState
    /// The page's margin at the sides, and over its title.
    let margin: CGFloat
    let top: CGFloat
    /// Beside the day (iPad, an open iPhone Duo): the results stay up as days are picked.
    var stays = false
    let pick: (DayDate, Int) -> Void

    @PageModel private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focused: Bool
    @State private var field = CGSize(width: 300, height: SearchFold.size)
    @State private var index: HistoryIndex?
    /// The search whose exercises are all shown, past the first few.
    @State private var allFor: String?

    private var motion: Animation { reduceMotion ? Theme.fade : SearchFold.motion }
    private var results: Bool { state.isOpen && state.hasWords }

    var body: some View {
        ZStack(alignment: .top) {
            if state.isOpen && !state.hasWords {
                // The month still shows: touching it, by tap or scroll, is going back to it.
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { close() }
                    .simultaneousGesture(DragGesture(minimumDistance: 12).onChanged { _ in if state.isOpen { close() } })
                    .accessibilityHidden(true)
            }
            if results {
                resultsPage
                    .geometryGroup()
                    .transition(Theme.transition(.offset(y: 1000)).animation(SearchResults.motion))
                    .zIndex(1)
            }
            bar
                .padding(.horizontal, margin)
                .padding(.top, top + SearchPlace.row + SearchPlace.gap)
                .zIndex(2)
            if stays {
                // The title scrolls with the month there, and its row with it: the glass stays.
                HistorySearchGlass(state: state)
                    .padding(.top, top + (SearchPlace.row - SearchFold.size) / 2)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .zIndex(3)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onReceive(NotificationCenter.default.publisher(for: .repeatTab)) { event in
            if event.object as? String == AppTab.history.rawValue, state.isOpen { close() }
        }
        .task(id: IndexKey(open: state.isOpen, log: model.text)) { await read() }
    }

    // MARK: The field

    private var bar: some View {
        @Bindable var state = state
        return HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").fontWeight(.semibold).accessibilityHidden(true)
                // Only its words while closed or on its way: the system's own field, folded away beside the glass, was
                // still there for VoiceOver, half off the screen.
                if state.typing {
                    TextField("Search", text: $state.query, prompt: Text("Search").foregroundStyle(Theme.mid))
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .focused($focused)
                        .submitLabel(.search)
                        .onSubmit { focused = false }
                        // With words still in it from the last time, their results are what was wanted, not the keyboard.
                        .onAppear { if !state.hasWords { focused = true } }
                        .accessibilityLabel("Search exercises, workouts and notes")
                        .transition(.identity)
                } else {
                    // Too long for the field, they run out of it as they do in the system's own.
                    Text(" ")
                        .frame(maxWidth: .infinity)
                        .overlay(alignment: .leading) {
                            Text(state.query.isEmpty ? "Search" : state.query)
                                .foregroundStyle(state.query.isEmpty ? Theme.mid : Theme.text)
                                .fixedSize()
                        }
                        .clipped()
                        .transition(.identity)
                }
            }
            .padding(.horizontal, SearchFold.inset)
            .frame(minHeight: SearchFold.size)
            .foldingSearch(past: SearchFold.size + 8, stays: state.inRow)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { field = $0 }
            .zIndex(1)
            Button { clear() } label: {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .frame(width: SearchFold.size, height: SearchFold.size)
                    .background(Theme.tile, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.press)
            .foldsBehindSearch(field, gap: 8, stays: state.inRow)
            .accessibilityLabel("Close search")
        }
        .foregroundStyle(Theme.text)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .environment(\.searchFolded, !state.isOpen)
        .environment(\.searchGlide, state.glide)
        .allowsHitTesting(state.isOpen)
        // On the field and its X. On the whole search it brought the hidden field back for VoiceOver, right over the glass.
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape) { if state.isOpen { clear() } }
        .accessibilityHidden(!state.isOpen)
    }

    /// The words stay for the next time: from one note's day to the next is two taps.
    private func close() {
        focused = false
        withAnimation(motion) { state.close(atOnce: reduceMotion) }
    }

    private func clear() {
        focused = false
        withAnimation(motion) {
            state.close(atOnce: reduceMotion)
            state.query = ""
        }
    }

    private struct IndexKey: Equatable { let open: Bool, log: String }

    /// Reads the log for the search as it opens, away from the main thread, and again when the log changes.
    private func read() async {
        guard state.isOpen else { return }
        let doc = model.doc, days = model.history
        let made = await Task.detached(priority: .userInitiated) { HistoryIndex(doc, days) }.value
        if !Task.isCancelled { index = made }
    }

    // MARK: Results

    private var resultsPage: some View {
        let start = state.inRow ? 0 : top + SearchPlace.row + SearchPlace.gap / 2
        let end = top + (state.inRow ? (SearchPlace.row + field.height) / 2 : SearchPlace.row + SearchPlace.gap + field.height)
        return ScrollView {
            Group {
                if let index { list(index.matches(state.query)) }
            }
            .padding(.horizontal, margin)
            .padding(.top, 8)
            .padding(.bottom, Theme.section)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
        .scrollingEndsSearch($focused)
        .softEdges()
        .padding(.top, end + SearchPlace.under - start)
        .background(Theme.background)
        .padding(.top, start)
    }

    @ViewBuilder
    private func list(_ found: HistoryMatches) -> some View {
        if found.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Nothing found").font(.headline)
                Text("Try part of an exercise, a workout or a word from a note.")
                    .font(.subheadline).foregroundStyle(Theme.mid)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 4)
            .accessibilityElement(children: .combine)
        } else {
            // The notes are far down when a letter matches a hundred exercises: the first few, then the rest on a tap.
            let few = 5
            let whole = allFor == state.query || found.exercises.count <= few + 1
            let exercises = whole ? found.exercises : Array(found.exercises.prefix(few))
            VStack(alignment: .leading, spacing: 20) {
                if !exercises.isEmpty {
                    section("Exercises") {
                        ForEach(exercises) { row($0, first: $0.id == exercises.first?.id) }
                        if !whole {
                            Button {
                                focused = false
                                withAnimation(reduceMotion ? nil : Theme.spring) { allFor = state.query }
                            } label: {
                                HStack {
                                    Text("\(found.exercises.count - few) more").font(.body.weight(.semibold))
                                    Spacer(minLength: 8)
                                    Image(systemName: "chevron.down").font(.footnote.weight(.semibold))
                                }
                                .frame(minHeight: Theme.row)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.row)
                            .overlay(alignment: .top) { Divider() }
                            .transition(Theme.unfold)
                        }
                    }
                }
                if !found.workouts.isEmpty {
                    section("Workouts") {
                        ForEach(found.workouts) { row($0, first: $0.id == found.workouts.first?.id) }
                    }
                }
                if !found.notes.isEmpty {
                    section("Notes") {
                        ForEach(found.notes) { note($0, first: $0.id == found.notes.first?.id) }
                    }
                }
            }
        }
    }

    private func section<Rows: View>(_ title: String, @ViewBuilder rows: () -> Rows) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline).padding(.horizontal, Theme.inset).accessibilityAddTraits(.isHeader)
            LazyVStack(alignment: .leading, spacing: 0, content: rows)
                .padding(.horizontal, Theme.inset)
                .padding(.vertical, 4)
                .lightsRows(in: Theme.squircle)
                .background(Theme.tile, in: Theme.squircle)
                .clipShape(Theme.squircle)
        }
    }

    private func row(_ item: HistoryMatches.Name, first: Bool) -> some View {
        Button { go(item.last, item.entry) } label: {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    named(item).fixedSize()
                    Spacer(minLength: 0)
                    side(date(item.last))
                }
                HStack(spacing: 12) {
                    named(item)
                    Spacer(minLength: 0)
                    side(date(item.last))
                }
            }
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.row)
        .overlay(alignment: .top) { if !first { Divider() } }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("\(item.name), \(times(item)), last \(spoken(item.last))")
        .accessibilityHint("Opens that day")
    }

    private func named(_ item: HistoryMatches.Name) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(lit(item.name)).font(.body.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
            Text(times(item)).font(.subheadline).foregroundStyle(Theme.mid)
        }
        .multilineTextAlignment(.leading)
    }

    private func note(_ item: HistoryMatches.Note, first: Bool) -> some View {
        Button { go(item.day, item.entry) } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(date(item.day)).font(.body.weight(.semibold)).fixedSize()
                    Spacer(minLength: 0)
                    side(item.dayName ?? "Workout")
                }
                if let exercise = item.exercise {
                    Text(exercise).font(.subheadline).foregroundStyle(Theme.mid)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(lit(item.text)).font(.subheadline).fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.leading)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.row)
        .overlay(alignment: .top) { if !first { Divider() } }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel([spoken(item.day), item.dayName, item.exercise, item.text].compactMap { $0 }.joined(separator: ", "))
        .accessibilityHint("Opens that day")
    }

    /// What stands at the end of a row.
    private func side(_ text: String) -> some View {
        Text(text).font(.subheadline).multilineTextAlignment(.trailing).foregroundStyle(Theme.mid)
    }

    private func go(_ day: DayDate, _ entry: Int) {
        focused = false
        pick(day, entry)
        if !stays { close() }
    }

    // MARK: Words

    /// The text with what was searched for in orange.
    private func lit(_ text: String) -> AttributedString {
        var out = AttributedString()
        var from = text.startIndex
        for hit in searchHits(state.query, in: text) {
            out += AttributedString(String(text[from..<hit.lowerBound]))
            var word = AttributedString(String(text[hit]))
            word.foregroundColor = Theme.finished
            out += word
            from = hit.upperBound
        }
        out += AttributedString(String(text[from...]))
        return out
    }

    private func times(_ item: HistoryMatches.Name) -> String {
        item.workouts == 1 ? "1 workout" : "\(item.workouts) workouts"
    }

    /// "Oct 4", and "Aug 13, 2024" for another year.
    private func date(_ day: DayDate) -> String {
        let style = Date.FormatStyle.dateTime.month(.abbreviated).day()
        return day.date().formatted(day.year == model.todayDate.year ? style : style.year())
    }

    private func spoken(_ day: DayDate) -> String {
        day.date().formatted(.dateTime.month(.wide).day().year())
    }
}

/// The touch and the name of the closed search, in the row of the title like the buttons of the other pages. What shows
/// there is the field itself, folded into its glass (`HistorySearch`).
struct HistorySearchGlass: View {
    let state: HistorySearchState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            withAnimation(reduceMotion ? Theme.fade : SearchFold.motion) { state.open(atOnce: reduceMotion) }
        } label: {
            Color.clear.frame(width: SearchFold.size, height: SearchFold.size).contentShape(Circle())
        }
        // Never turned off while the search is open, only deaf: turned off, it stayed off after the first search (iOS 27.2,
        // filmed), and a tap on the glass picked the day under it.
        .buttonStyle(.plain)
        .accessibilityLabel("Search")
        .accessibilityHint("Finds exercises, workouts and notes")
        .accessibilityIdentifier("history.search")
    }
}

/// The month and the day under it make room for the field under the title, by the field's own clock. Read here, not by the
/// screen: opening the search would have the whole month worked out again.
struct MakesRoomForSearch: ViewModifier {
    let state: HistorySearchState

    func body(content: Content) -> some View {
        let open = state.inRow ? 0 : 1 - SearchFold.closed(state.glide.fold)
        content
            .offset(y: open * (SearchFold.size + SearchPlace.gap))
            .accessibilityHidden(state.isOpen)
    }
}
