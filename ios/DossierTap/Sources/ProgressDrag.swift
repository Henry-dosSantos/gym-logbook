import DossierCore
import SwiftUI
import UIKit

// An exercise held and dragged on Progress: onto the pin or the dotted box to pin it, or into another muscle group, on
// the group itself or on the tray of all of them that comes up at the bottom.

/// Where a dragged exercise can be let go.
enum ProgressDrop: Hashable {
    case pinButton, pinBox, group(String), newGroup

    var pins: Bool { self == .pinButton || self == .pinBox }
}

/// A change to the groups that can be taken back.
struct GroupChange: Identifiable {
    let id = UUID()
    let text: String
    let icon: String
    let before: ProgressOrganization
}

/// The exercise under the finger. A class of its own, read only by the small views here: in the page's state, every step
/// of the finger had the whole list worked out and drawn again.
@MainActor @Observable final class ProgressDrag {
    /// Held, and dragged once the finger has moved.
    private(set) var item: ExerciseProgress?
    private(set) var dragging = false
    /// Carried upward: the dotted box is open at the top of the list.
    private(set) var rising = false
    private(set) var point: CGPoint = .zero
    private(set) var target: ProgressDrop?
    /// The last change, while its Undo is up.
    var change: GroupChange?

    /// The group the row stood in. Nil in a search's results.
    @ObservationIgnored private(set) var source: String?
    /// The groups it can go to.
    @ObservationIgnored private(set) var groups: [String] = []
    @ObservationIgnored private var start: CGPoint = .zero
    /// Far enough from where it was picked up to mean a group: the tray can come up right under the finger.
    @ObservationIgnored private var armed = false

    // Where things stand, in the "progress" space. Looked up as the finger moves, never observed: the pin button slides
    // aside for the folded search, and each frame of that would be news.
    @ObservationIgnored var pinButton: CGRect = .zero
    @ObservationIgnored var pinBox: CGRect = .zero
    @ObservationIgnored var tray: CGRect = .zero
    @ObservationIgnored var chips: [ProgressDrop: CGRect] = [:]
    /// The groups in the list scroll, so theirs is asked of the views themselves, and only during a drag.
    @ObservationIgnored fileprivate weak var page: UIView?
    fileprivate let tiles = NSMapTable<NSString, UIView>(keyOptions: .copyIn, valueOptions: .weakMemory)

    func hold(_ item: ExerciseProgress, in group: String?, at point: CGPoint) {
        self.item = item
        source = group
        start = point
        self.point = point
        armed = false
    }

    /// Whether moving there turns the hold into a drag.
    func leaves(at point: CGPoint) -> Bool { item != nil && !dragging && distance(point) > 12 }

    func lift(to groups: [String]) {
        self.groups = groups
        dragging = true
    }

    func move(to point: CGPoint) {
        guard dragging else { return }
        self.point = point
        // Back down near where it started, the box closes again.
        let rise = start.y - point.y
        if !rising, rise > 28 { rising = true } else if rising, rise < 8 { rising = false }
        if distance(point) > 40 { armed = true }
        let now = aim()
        if now != target { target = now }
    }

    /// Let go, or taken away by the system. What was held, where it came from and where it goes.
    func end() -> (item: ExerciseProgress, source: String?, target: ProgressDrop?)? {
        guard let item else { return nil }
        let drop = (item, source, target)
        self.item = nil
        dragging = false
        rising = false
        target = nil
        return drop
    }

    private func distance(_ point: CGPoint) -> CGFloat { hypot(point.x - start.x, point.y - start.y) }

    private func aim() -> ProgressDrop? {
        // With some slack around it: the finger hides the button.
        if pinButton.insetBy(dx: -22, dy: -22).contains(point) { return .pinButton }
        // In the box, or anywhere above its bottom edge (it is the whole top).
        if rising, pinBox != .zero, point.y <= pinBox.maxY + 14 { return .pinBox }
        guard armed else { return nil }
        if tray.contains(point) {
            return (groups.map { ProgressDrop.group($0) } + [.newGroup]).first {
                // Up to the middle of the gaps between them.
                chips[$0]?.insetBy(dx: -4, dy: -4).contains(point) ?? false
            }
        }
        guard let page else { return nil }
        return groups.first { name in
            guard let tile = tiles.object(forKey: name as NSString), tile.window != nil else { return false }
            return tile.bounds.contains(page.convert(point, to: tile))
        }.map { .group($0) }
    }
}

// MARK: - Where the page and its groups stand

private struct DragMark: UIViewRepresentable {
    let keep: (UIView) -> Void

    func makeUIView(context: Context) -> UIView {
        let mark = UIView()
        mark.isUserInteractionEnabled = false
        keep(mark)
        return mark
    }

    func updateUIView(_ mark: UIView, context: Context) { keep(mark) }
}

extension View {
    /// The page the exercises are dragged on: the same place and size as the "progress" space.
    func dragPage(_ drag: ProgressDrag) -> some View {
        background { DragMark { drag.page = $0 }.accessibilityHidden(true) }
    }

    /// A group in the list. It lights up with an exercise over it.
    func dropsInto(_ group: String, _ drag: ProgressDrag) -> some View {
        modifier(DropTile(group: group, drag: drag))
    }

    /// A row of the list: lit while its actions are open or it is held, dim while it is dragged.
    func draggedRow(_ key: String, lit: Bool, _ drag: ProgressDrag) -> some View {
        modifier(DraggedRow(key: key, lit: lit, drag: drag))
    }
}

private struct DropTile: ViewModifier {
    let group: String
    let drag: ProgressDrag

    func body(content: Content) -> some View {
        let over = drag.target == .group(group)
        content
            .background { DragMark { drag.tiles.setObject($0, forKey: group as NSString) }.accessibilityHidden(true) }
            .overlay {
                Theme.squircleSmall.fill(Theme.text.opacity(over ? 0.14 : 0)).allowsHitTesting(false)
            }
            .scaleEffect(over && !Theme.reduceMotion ? 1.02 : 1)
            .animation(Theme.quick, value: over)
    }
}

private struct DraggedRow: ViewModifier {
    let key: String
    let lit: Bool
    let drag: ProgressDrag

    func body(content: Content) -> some View {
        let held = drag.item?.key == key
        content
            .background(lit || held ? Theme.text.opacity(0.08) : .clear)
            // The actions travel with their row when another row's close above it.
            .geometryGroup()
            .opacity(held && drag.dragging ? 0.45 : 1)
    }
}

// MARK: - Places to let go

/// Top right on Progress. A tap opens the list of exercises to pin. While an exercise is being dragged it is a place to
/// drop it too, dashed like the box at the top of the list: it is in reach however far the list is scrolled. It keeps its
/// size: the box has the words, and with them here as well the title was cut to "Progr…".
struct ProgressPinButton: View {
    let drag: ProgressDrag
    let pins: [String]
    let open: () -> Void

    var body: some View {
        let dragged = drag.dragging ? drag.item : nil
        let unpin = dragged.map { pins.contains($0.key) } ?? false
        let over = drag.target == .pinButton
        Button(action: open) {
            Image(systemName: dragged == nil ? "pin" : unpin ? "pin.slash.fill" : "pin.fill")
                .contentTransition(.symbolEffect(.replace))
                .font(.subheadline.weight(.semibold))
                .frame(minWidth: 46, minHeight: 46)
                .modifier(ChipStyle(active: over))
                .animation(Theme.quick, value: over)
                .overlay {
                    if dragged != nil && !over {
                        Capsule().strokeBorder(Theme.text, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                            .transition(Theme.uncover(.leading))
                    }
                }
        }
        .buttonStyle(.fluid)
        .scaleEffect(over && !Theme.reduceMotion ? 1.2 : 1)
        .animation(Theme.reduceMotion ? nil : Theme.spring, value: over)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("progress")) } action: { drag.pinButton = $0 }
        .accessibilityLabel("Pin exercises")
    }
}

/// Opens at the top of the list once a held exercise is carried upward: drop it in to pin it. It sits over the list (not
/// in it), so nothing under the finger shifts while it opens.
struct PinDropBox: View {
    let drag: ProgressDrag
    let pins: [String]

    var body: some View {
        ZStack(alignment: .top) {
            if let item = drag.item, drag.dragging, drag.rising {
                box(unpin: pins.contains(item.key), over: drag.target == .pinBox)
                    .transition(Theme.grow(.top))
            }
        }
        .animation(Theme.reduceMotion ? nil : Theme.spring, value: drag.rising)
        .animation(Theme.reduceMotion ? nil : Theme.spring, value: drag.target == .pinBox)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func box(unpin: Bool, over: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return HStack(spacing: 8) {
            Image(systemName: unpin ? "pin.slash.fill" : "pin.fill")
                .contentTransition(.symbolEffect(.replace))
            Text(over ? (unpin ? "Release to unpin" : "Release to pin") : (unpin ? "Drop to unpin" : "Drop to pin"))
                .rolls(over, alignment: .center)
        }
        .font(.headline)
        .foregroundStyle(Theme.text)
        .frame(maxWidth: .infinity, minHeight: 72)
        .background(Theme.text.opacity(over ? 0.14 : 0.04), in: shape)
        .overlay {
            shape.strokeBorder(Theme.text, style: StrokeStyle(lineWidth: over ? 2.5 : 1.5, dash: over ? [] : [7, 6]))
        }
        .scaleEffect(over && !Theme.reduceMotion ? 1.03 : 1)
        .padding(.bottom, 10)
        .background(Theme.background)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("progress")) } action: { drag.pinBox = $0 }
    }
}

/// Every group the dragged exercise can go to, and a new one, in reach of the thumb: the group it is for is often far
/// down the list. It comes up from under the bottom edge, over the list, so nothing under the finger shifts.
struct GroupTray: View {
    let drag: ProgressDrag

    var body: some View {
        ZStack(alignment: .bottom) {
            if drag.dragging {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Move to").font(.subheadline.bold())
                    PillFlow(spacing: 8) {
                        ForEach(drag.groups, id: \.self) { TrayChip(drag: drag, drop: .group($0), title: $0) }
                        TrayChip(drag: drag, drop: .newGroup, title: "New group", icon: "plus")
                    }
                }
                .foregroundStyle(Theme.text)
                // At the largest text sizes the tray would cover the page it is dragged over.
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.background, in: Theme.squircle)
                .overlay { Theme.squircle.strokeBorder(Theme.text.opacity(0.16), lineWidth: 1) }
                .shadow(color: .black.opacity(0.3), radius: 14, y: 4)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("progress")) } action: { drag.tray = $0 }
                .padding(.bottom, 8)
                .transition(Theme.rise)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct TrayChip: View {
    let drag: ProgressDrag
    let drop: ProgressDrop
    let title: String
    var icon: String?

    var body: some View {
        let over = drag.target == drop
        HStack(spacing: 5) {
            if let icon { Image(systemName: icon) }
            Text(title).lineLimit(2).minimumScaleFactor(0.8)
        }
        .font(.subheadline.weight(.semibold))
        .padding(.horizontal, 14)
        .frame(minHeight: Theme.tap)
        .modifier(ChipStyle(active: over))
        .scaleEffect(over && !Theme.reduceMotion ? 1.1 : 1)
        .animation(Theme.quick, value: over)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("progress")) } action: { drag.chips[drop] = $0 }
    }
}

/// The held exercise's name, riding just above the finger, with the group it would go to: the finger covers that one.
struct DragChip: View {
    let drag: ProgressDrag

    private var place: String? {
        switch drag.target {
        case .group(let name): return "Move to \(name)"
        case .newGroup: return "Move to a new group"
        case .pinButton, .pinBox, nil: return nil
        }
    }

    var body: some View {
        GeometryReader { page in
            if let item = drag.item, drag.dragging {
                let point = drag.point
                let over = drag.target?.pins ?? false
                VStack(spacing: 2) {
                    Text(item.name).font(.subheadline.bold()).lineLimit(3).minimumScaleFactor(0.8)
                    if let place {
                        Text(place).font(.footnote.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.8)
                            .rolls(place, alignment: .center)
                            .transition(Theme.unfold)
                    }
                }
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.onText)
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
                .frame(minHeight: Theme.tap)
                .background(Theme.ink, in: RoundedRectangle(cornerRadius: Theme.tap / 2, style: .continuous))
                .frame(maxWidth: 260)
                .shadow(color: .black.opacity(0.35), radius: 12, y: 6)
                .scaleEffect(over && !Theme.reduceMotion ? 0.86 : 1)
                // Before its place: that follows the finger with no animation.
                .animation(Theme.reduceMotion ? nil : Theme.snappy, value: drag.target)
                // It grows upward, away from the finger.
                .fixedSize(horizontal: false, vertical: true)
                .frame(height: 0, alignment: .bottom)
                .position(x: point.x, y: point.y - 26)
                // Out of the finger's place, and back into it.
                .transition(Theme.grow(UnitPoint(x: point.x / max(1, page.size.width),
                                                 y: point.y / max(1, page.size.height))))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .sensoryFeedback(trigger: drag.target) { _, now in now == nil ? nil : .impact(weight: .medium) }
    }
}

/// What a drag, a new name or a delete did to the groups, with Undo.
struct GroupUndoBar: View {
    let drag: ProgressDrag
    let undo: (GroupChange) -> Void

    var body: some View {
        ZStack(alignment: .bottom) {
            if let change = drag.change {
                UndoBar(text: change.text, icon: change.icon, label: "Undo \(change.text)", id: change.id,
                        seconds: 5, margin: 0, undo: { undo(change) }, dismiss: { id in
                    guard drag.change?.id == id else { return }
                    withAnimation(Theme.reduceMotion ? nil : Theme.snappy) { drag.change = nil }
                })
                .transition(Theme.grow(.bottom))
            }
        }
    }
}

// MARK: - Naming a group

/// The name of a group: a new one an exercise was dropped on, or another for one the user made.
struct GroupNaming: Identifiable {
    enum Kind {
        case new(ExerciseProgress, from: String?)
        case rename(String)
    }

    let id = UUID()
    let kind: Kind
}

struct GroupNameCard: View {
    let naming: GroupNaming
    let save: (String) -> Void
    @State private var text: String
    @CloseCard private var dismiss

    init(naming: GroupNaming, save: @escaping (String) -> Void) {
        self.naming = naming
        self.save = save
        if case .rename(let name) = naming.kind { _text = State(initialValue: name) } else { _text = State(initialValue: "") }
    }

    private var words: (title: String, message: String?, action: String) {
        switch naming.kind {
        case .new(let item, _): return ("New group", "\(item.name) moves into it.", "Create")
        case .rename(let name): return ("Rename \(name)", nil, "Save")
        }
    }

    var body: some View {
        PromptCard(title: words.title, message: words.message, placeholder: "Name", text: $text, actionTitle: words.action,
                   limit: ProgressOrganization.nameLimit, action: {
            let typed = text
            dismiss { save(typed) }
        }, cancel: { dismiss() })
    }
}
