import DossierCore
import SwiftUI

/// Which workouts Today offers, in what order: the one place to take a name off the list, put it back, add any name,
/// rename it and undo a merge. Opened from the end of the name list on Today and from Settings > Schedule. The log is
/// never touched by the list itself; a rename says what it changes first.
struct DayListCard: View {
    @EnvironmentObject private var model: AppModel
    @CloseCard private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var adding = false
    @State private var newName = ""
    @State private var renaming: Row?
    /// Reordering from the handle: the row held, where it would land, and how far the finger has moved.
    @State private var lifted: String?
    @State private var dropIndex = 0
    @State private var dragStart: CGFloat = 0
    @State private var dragTranslation: CGFloat = 0
    /// Saves the new order, once the row let go has glided to its place (`ReorderDrop`).
    @State private var drop: (() -> Void)?
    /// Counts saved drops: each one is drawn with no animation.
    @State private var landed = 0
    @State private var rowFrames: [String: CGRect] = [:]
    /// A renamed workout keeps the row it had: its new key -> the id of that row.
    @State private var rowIDs: [String: String] = [:]

    /// A workout on the list, one taken off it, or the title between the two. All in one list, so a row glides from one
    /// part to the other.
    private struct Row: Identifiable, Equatable {
        let id: String
        let name: String
        var listed = true
        var isTitle = false
    }

    private static let spacing: CGFloat = 8

    private func rowID(_ name: String) -> String {
        let key = normalizeDay(name).key ?? name
        return rowIDs[key] ?? key
    }

    var body: some View {
        let list = model.dayList
        let rows = list.names.map { Row(id: rowID($0), name: $0) }
            + (list.removed.isEmpty ? [] : [Row(id: "title", name: "Removed", isTitle: true)])
            + list.removed.map { Row(id: rowID($0), name: $0, listed: false) }
        let ids = list.names.map { rowID($0) }
        return VStack(spacing: 0) {
            header
            ScrollViewReader { page in
                ScrollView {
                    VStack(alignment: .leading, spacing: Self.spacing) {
                        ForEach(rows) { row in
                            if row.isTitle {
                                title(row.name).transition(Self.aside)
                            } else {
                                dayRow(row, ids, only: ids.count == 1)
                                    .offset(y: dragOffset(row.id, ids))
                                    .scaleEffect(lifted == row.id && drop == nil ? 1.02 : 1)
                                    .shadow(color: .black.opacity(lifted == row.id && drop == nil ? 0.25 : 0), radius: 12, y: 4)
                                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("dayRows")) } action: {
                                        rowFrames[row.id] = $0
                                    }
                                    .transition(Self.aside)
                                    .zIndex(lifted == row.id ? 1 : 0)
                            }
                        }
                        if !model.prefs.dayMerges.isEmpty { merges }
                    }
                    .transaction(value: landed) { $0.animation = nil }
                    .padding(.horizontal, Theme.margin)
                    .padding(.vertical, Theme.group)
                    .coordinateSpace(name: "dayRows")
                }
                .softEdges()
                .scrollBounceBehavior(.basedOnSize)
                .cardCover(isPresented: $adding) {
                    ClosesCard { dismiss in
                        PromptCard(title: "Add a workout", placeholder: "Arms, Boxing, Swimming\u{2026}", text: $newName,
                                   actionTitle: "Add", suggestions: model.daysToAdd,
                                   onPick: { name in dismiss { add(name, page) } },
                                   action: {
                            let name = newName
                            dismiss { add(name, page) }
                        }, cancel: { dismiss() })
                    }
                }
            }
            Button("Add a workout", systemImage: "plus") { adding = true }
                .buttonStyle(.primary)
                .padding(.horizontal, Theme.margin)
                .padding(.top, 8)
                .padding(.bottom, 12)
        }
        .background(Theme.background)
        .cardCover(item: $renaming) { row in
            ClosesCard { dismiss in
                RenameDayCard(name: row.name) { new in dismiss { if let new { rename(row, to: new) } } }
            }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: lifted) { _, new in new != nil }
        .sensoryFeedback(.selection, trigger: dropIndex)
    }

    /// Rows come from the side and leave by it, whole: nothing fades.
    /// Without the bounce of what closes up around them: over that way it carried a row past the edge of the screen.
    private static var aside: AnyTransition { Theme.transition(.offset(x: -900).animation(.smooth(duration: 0.4))) }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            Text("Your workouts").font(.title2.bold()).fontDesign(.rounded)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            Button("Done") { dismiss() }
                .buttonStyle(.glassCapsule)
        }
        .padding(.horizontal, Theme.margin)
        .padding(.top, 20)
        .padding(.bottom, 8)
    }

    private func title(_ text: String) -> some View {
        Text(text).font(.headline).padding(.horizontal, 4).padding(.top, 12)
            .accessibilityAddTraits(.isHeader)
    }

    // MARK: Rows

    private func dayRow(_ row: Row, _ ids: [String], only: Bool) -> some View {
        HStack(spacing: 4) {
            Button {
                withAnimation(Theme.spring) {
                    model.changeDayList { if row.listed { $0.remove(row.name) } else { $0.add(row.name) } }
                }
            } label: {
                Image(systemName: row.listed ? "minus" : "plus").contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(GlassCircleStyle(size: 36))
            .frame(width: Theme.tap, height: Theme.tap)
            .contentShape(Rectangle())
            // Today always has a workout to start.
            .disabled(row.listed && only)
            .accessibilityLabel(row.listed ? "Remove \(row.name)" : "Put \(row.name) back")
            Button { renaming = row } label: {
                HStack(spacing: 8) {
                    Text(row.name).font(.body.weight(.semibold))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .rolls(row.name)
                    if row.listed { Image(systemName: "pencil").font(.footnote.weight(.semibold)).transition(Theme.grow()) }
                    Spacer(minLength: 0)
                }
                .foregroundStyle(Theme.text)
                .padding(.vertical, 8)
                .frame(minHeight: 56)
                .contentShape(Rectangle())
            }
            .buttonStyle(.press)
            .disabled(!row.listed)
            .accessibilityLabel(row.listed ? "Rename \(row.name)" : row.name)
            if row.listed {
                // Drags after a very short touch-down, so a finger already moving scrolls the list instead.
                Image(systemName: "line.3.horizontal").font(.title3)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .frame(width: Theme.tap, height: Theme.tap).contentShape(Rectangle())
                    .gesture(HoldToDrag(minimumDuration: 0.15, scrollsOver: rowSpan(ids), coordinateSpace: .named("dayRows"),
                                        began: { beginDrag(row.id, ids, at: $0.y) },
                                        changed: { moveDrag(row.id, ids, to: $0.y) },
                                        ended: { endDrag(row, ids, cancelled: $0) }))
                    .accessibilityElement()
                    .accessibilityLabel("Move \(row.name)")
                    .accessibilityAction(named: "Move up") { step(row, ids, by: -1) }
                    .accessibilityAction(named: "Move down") { step(row, ids, by: 1) }
                    .transition(Theme.transition(.scale(scale: 0.01)))
            }
        }
        .padding(.horizontal, 6)
        .background(Theme.tile, in: Theme.squircleSmall)
    }

    /// Names that were merged into another, newest first, each to take apart again.
    private var merges: some View {
        VStack(alignment: .leading, spacing: Self.spacing) {
            title("Merged")
            ForEach(model.prefs.dayMerges.reversed()) { merge in
                HStack(spacing: 8) {
                    Text("\(merge.from) \u{2192} \(merge.into)").font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel("\(merge.from) merged into \(merge.into)")
                    Button("Unmerge") { withAnimation(Theme.spring) { model.unmerge(merge) } }
                        .buttonStyle(.glassCapsule)
                }
                .padding(.leading, 16)
                .padding(.trailing, 6)
                .padding(.vertical, 6)
                .background(Theme.tile, in: Theme.squircleSmall)
                .transition(Self.aside)
            }
        }
        .transition(Self.aside)
    }

    // MARK: Changes

    private func add(_ typed: String, _ page: ScrollViewProxy) {
        let name = cleanDayName(typed)
        guard !name.isEmpty else { return }
        withAnimation(Theme.spring) { model.changeDayList { $0.add(name) } }
        withAnimation(Theme.spring) { page.scrollTo(rowID(name)) }
    }

    private func rename(_ row: Row, to new: String) {
        // A new name keeps its row; one already in use takes this workout in, and the row leaves.
        if let key = normalizeDay(cleanDayName(new)).key, !model.isDayName(new), !model.dayList.contains(new) {
            rowIDs[key] = row.id
        }
        withAnimation(Theme.spring) { _ = model.renameListedDay(row.name, to: new) }
    }

    private func step(_ row: Row, _ ids: [String], by way: Int) {
        guard let from = ids.firstIndex(of: row.id), ids.indices.contains(from + way) else { return }
        withAnimation(Theme.spring) { model.changeDayList { $0.move(row.name, to: from + way) } }
    }

    // MARK: Reorder from the handle

    private func dragOffset(_ id: String, _ ids: [String]) -> CGFloat {
        guard let lifted, let from = ids.firstIndex(of: lifted), let i = ids.firstIndex(of: id),
              let height = rowFrames[lifted]?.height else { return 0 }
        if lifted == id { return dragTranslation }
        if i > from && i <= dropIndex { return -height - Self.spacing }
        if i < from && i >= dropIndex { return height + Self.spacing }
        return 0
    }

    /// From the first listed row to the last: how far carrying one scrolls the page.
    private func rowSpan(_ ids: [String]) -> ClosedRange<CGFloat>? {
        let shown = ids.compactMap { rowFrames[$0] }
        guard let top = shown.map(\.minY).min(), let bottom = shown.map(\.maxY).max() else { return nil }
        return top...bottom
    }

    private func beginDrag(_ id: String, _ ids: [String], at y: CGFloat) {
        guard lifted == nil, let from = ids.firstIndex(of: id) else { return }
        withAnimation(reduceMotion ? nil : Theme.quick) { lifted = id }
        dropIndex = from
        dragStart = y
        dragTranslation = 0
    }

    private func moveDrag(_ id: String, _ ids: [String], to y: CGFloat) {
        guard lifted == id, drop == nil, let from = ids.firstIndex(of: id), let frame = rowFrames[id] else { return }
        dragTranslation = y - dragStart
        let mids = ids.map { Double(rowFrames[$0]?.midY ?? .infinity) }
        guard mids.allSatisfy(\.isFinite) else { return }
        let next = reorderDestination(mids: mids, from: from, current: dropIndex, center: Double(frame.midY + dragTranslation))
        if next != dropIndex {
            withAnimation(reduceMotion ? nil : Theme.snappy) { dropIndex = next }
        }
    }

    private func endDrag(_ row: Row, _ ids: [String], cancelled: Bool) {
        guard lifted == row.id, drop == nil, let from = ids.firstIndex(of: row.id) else { return }
        let place = cancelled ? from : dropIndex
        withAnimation(ReorderDrop.glide) {
            drop = {
                if place != from { model.changeDayList { $0.move(row.name, to: place) } }
                lifted = nil
                dragTranslation = 0
                landed += 1
            }
            dropIndex = place
            dragTranslation = ReorderDrop.pull(from: from, to: place, heights: ids.map { rowFrames[$0]?.height ?? 0 },
                                               spacing: Self.spacing)
        } completion: {
            guard let save = drop else { return }
            save()
            drop = nil
        }
    }
}

/// Asks for a workout's new name. `done` gets nil for Cancel and for a name left as it was.
struct RenameDayCard: View {
    let name: String
    let done: (String?) -> Void
    @EnvironmentObject private var model: AppModel
    @State private var text: String

    init(name: String, done: @escaping (String?) -> Void) {
        self.name = name
        self.done = done
        _text = State(initialValue: name)
    }

    var body: some View {
        let key = normalizeDay(name).key
        PromptCard(title: "Rename \(name)",
                   message: model.doc.entries.contains { $0.dayKey == key }
                       ? "Every \(name) workout in your log gets the new name." : nil,
                   placeholder: "Name", text: $text, actionTitle: "Rename",
                   suggestions: model.workoutNames.filter { normalizeDay($0).key != key }, action: {
            let new = text.trimmingCharacters(in: .whitespaces)
            done(new.isEmpty || new == name ? nil : new)
        }, cancel: { done(nil) })
    }
}
