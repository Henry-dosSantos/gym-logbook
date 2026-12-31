import DossierCore
import SwiftUI

/// One workout's sets of an exercise under its chart: the day, then the sets as Today's pills, a personal best in orange.
struct SessionPills: View {
    /// "Dec 2, 2026".
    let title: String
    /// "Push · Light", at the right of the day.
    let detail: String?
    let warmups: [SetInput]
    let sets: [SetInput]
    let units: String
    /// The set that beat every earlier workout's best (recordStars).
    let best: Int?
    /// The RPE on each set, after its reps. Empty with RPE off.
    let rpes: [Double?]
    let showsOneRM: Bool
    /// What was written about the exercise that day, then about single sets.
    var note: String? = nil
    var setNotes: [RecentSession.SetNote] = []

    /// The best estimate of the workout, once, in place of one on every set.
    private var oneRM: String? {
        guard showsOneRM else { return nil }
        return sets.compactMap(shownOneRM).max().map { "Est. 1RM \(jsNumber($0.rounded())) \(units)" }
    }

    /// The pills don't say the unit. Bodyweight has none.
    private var side: String? {
        let weighed = (sets + warmups).contains { if case .number = $0.weight { true } else { false } }
        let parts = [detail, weighed ? units : nil].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " \u{00B7} ")
    }

    private func text(_ i: Int) -> String {
        let rpe = rpes.indices.contains(i) ? rpes[i].map { " " + AdvancedFormat.rpe($0) } : nil
        return Format.short(sets[i], after: rpe ?? "")
    }

    private var spoken: String {
        ([Format.spokenDate(title), detail?.replacingOccurrences(of: " \u{00B7} ", with: ", ")].compactMap { $0 }
         + warmups.map { "Warm-up, " + Format.set($0, units: units) }
         + sets.indices.map { i in
             Format.set(sets[i], units: units) + (rpes.indices.contains(i) ? rpes[i].map { ", RPE " + RPE.label($0) } ?? "" : "")
                 + (i == best ? ", personal best" : "")
         } + [oneRM, note.map { "Note: " + $0 }].compactMap { $0 }
         + setNotes.map { "Note on \(Format.set($0.set, units: units)): \($0.note)" }).joined(separator: ", ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) { header }
                VStack(alignment: .leading, spacing: 2) { header }
            }
            PillFlow(spacing: 6) {
                ForEach(warmups.indices, id: \.self) { i in
                    SetPill(text: "W " + Format.short(warmups[i]), dim: true, roomy: false)
                }
                ForEach(sets.indices, id: \.self) { i in
                    SetPill(text: text(i), best: i == best, roomy: false)
                }
            }
            if let oneRM {
                Text(oneRM).font(.subheadline.weight(.medium)).monospacedDigit().foregroundStyle(Theme.mid)
            }
            if note != nil || !setNotes.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    if let note { Text(note) }
                    ForEach(setNotes.indices, id: \.self) { i in
                        Text("\(Text(Format.short(setNotes[i].set)).fontWeight(.bold).monospacedDigit())  \(setNotes[i].note)")
                    }
                }
                .font(.subheadline)
                .foregroundStyle(Theme.text)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
            }
        }
        .changes(with: units)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    @ViewBuilder private var header: some View {
        Text(title).font(.headline).fixedSize()
        if let side {
            Spacer(minLength: 0)
            Text(side).font(.subheadline.weight(.medium)).foregroundStyle(Theme.mid).fixedSize()
        }
    }
}

/// The sets of one exercise as pills to edit: tap one to fix it, + adds one. Warm-ups stand on rows of their own above
/// the sets. Edit workout and a missed day share it.
struct EditPills: View {
    var warmups: [SetInput] = []
    let sets: [SetInput]
    let units: String
    /// The set that beat every earlier workout's best (recordStars).
    var best: Int? = nil
    /// The RPE on each set, after its reps. Empty with RPE off.
    var rpes: [Double?] = []
    var showsOneRM = false
    /// The set's place, and whether it is a warm-up.
    let onTap: (Int, Bool) -> Void
    /// The set's place, and the drop's on that set.
    var onDrop: (Int, Int) -> Void = { _, _ in }
    let onAdd: () -> Void
    @State private var names = RowNames()

    /// What the pills leave out, for beside the exercise's name: "lb", "lb each"; nil with no weight to name.
    static func unit(_ sets: [SetInput], units: String) -> String? {
        let weighed = sets.filter { $0.weight?.value != nil }
        guard !weighed.isEmpty else { return nil }
        return weighed.allSatisfy(\.pair) ? "\(units) each" : units
    }

    private func rpe(_ i: Int) -> Double? { rpes.indices.contains(i) ? rpes[i] : nil }

    private var oneRM: String? {
        guard showsOneRM else { return nil }
        return sets.compactMap(shownOneRM).max().map { "Est. 1RM \(jsNumber($0.rounded())) \(units)" }
    }

    var body: some View {
        // Each pill is 44 points to tap, and that makes the space between the rows.
        VStack(alignment: .leading, spacing: 0) {
            if !warmups.isEmpty {
                PillFlow(spacing: 6, rowSpacing: 0) {
                    ForEach(names.rows(warmups, in: "warmups", by: { "\($0)" })) { row in
                        pill("W " + Format.short(row.value), dim: true) { onTap(row.index, true) }
                            .accessibilityLabel("Warm-up \(row.index + 1), \(Format.set(row.value, units: units))")
                            .accessibilityHint("Edit this warm-up or make it a regular set")
                    }
                }
                .transition(Theme.unfold)
            }
            PillFlow(spacing: 6, rowSpacing: 0) {
                ForEach(names.rows(sets, in: "sets", by: { "\($0.plain)" })) { row in
                    let i = row.index
                    pill(Format.short(row.value.plain) + (rpe(i).map { " " + AdvancedFormat.rpe($0) } ?? ""), best: i == best) {
                        onTap(i, false)
                    }
                    .accessibilityLabel("Set \(i + 1), \(Format.set(row.value.plain, units: units))"
                                        + (i == best ? ", personal record" : "")
                                        + (rpe(i).map { ", RPE " + RPE.label($0) } ?? ""))
                    .accessibilityHint("Edit this set")
                    // Right behind their set, in gray, each to change or delete by itself.
                    ForEach(names.rows(row.value.drops, in: "drops-\(row.id)", by: { "\($0)" })) { drop in
                        pill(Format.drop(drop.value), dim: true) { onDrop(i, drop.index) }
                            .accessibilityLabel("Set \(i + 1), drop \(drop.index + 1), \(Format.set(drop.value, units: units))")
                            .accessibilityHint("Edit this drop")
                    }
                }
                Button(action: onAdd) {
                    Image(systemName: "plus")
                        .font(.body.weight(.semibold))
                        .frame(width: 38, height: 38)
                        .overlay { Circle().strokeBorder(Theme.mid, lineWidth: 1) }
                        .frame(minWidth: Theme.tap, minHeight: Theme.tap, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.press)
                .accessibilityLabel("Add set")
            }
            if let oneRM {
                Text(oneRM).font(.subheadline.weight(.medium)).monospacedDigit().foregroundStyle(Theme.mid)
                    .padding(.vertical, 6)
                    .rolls(oneRM)
                    .transition(Theme.unfold)
            }
        }
        .foregroundStyle(Theme.text)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func pill(_ text: String, dim: Bool = false, best: Bool = false, tap: @escaping () -> Void) -> some View {
        Button {
            guard !HoldGate.justHeld else { return }
            tap()
        } label: {
            SetPill(text: text, dim: dim, planned: dim, best: best, roomy: true, changes: true)
                .frame(minWidth: Theme.tap, minHeight: Theme.tap)
                .contentShape(Rectangle())
        }
        .buttonStyle(.press)
        // Into its own left end, so the next pill closes up behind it and never slides over it.
        .transition(Theme.grow(.leading))
    }
}

enum SetTable {
    /// "Push · Light · Apartment"; nil when there is nothing to say.
    static func detail(day: String?, tags: DayTags) -> String? {
        var parts: [String] = []
        if let day, !day.isEmpty { parts.append(day) }
        if tags.effort != .full { parts.append(tags.effort.title) }
        if tags.place != .gym { parts.append(tags.place.title) }
        return parts.isEmpty ? nil : parts.joined(separator: " \u{00B7} ")
    }
}

private enum SetPart: LayoutValueKey {
    case row, mark, button
    static let defaultValue = SetPart.row
}

/// The rows under each other, with the mark behind the last one and the button at its end. Those two stay the same views
/// from set to set and are only put elsewhere, so they turn round from where they are. Matched from row to row, they
/// jumped to the end of their way first when Undo came while they were still on it.
private struct SetStack: Layout {
    private func row(_ width: CGFloat?) -> ProposedViewSize { ProposedViewSize(width: width, height: nil) }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.filter { $0[SetPart.self] == .row }.map { $0.sizeThatFits(row(proposal.width)) }
        return CGSize(width: sizes.map(\.width).max() ?? 0, height: sizes.reduce(0) { $0 + $1.height })
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var last = CGRect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: 0)
        for view in subviews where view[SetPart.self] == .row {
            let height = view.sizeThatFits(row(bounds.width)).height
            last = CGRect(x: bounds.minX, y: last.maxY, width: bounds.width, height: height)
            view.place(at: last.origin, proposal: row(bounds.width))
        }
        for view in subviews {
            switch view[SetPart.self] {
            case .row: break
            case .mark:
                let mark = last.insetBy(dx: -8, dy: 0)
                view.place(at: mark.origin, proposal: ProposedViewSize(mark.size))
            case .button:
                view.place(at: CGPoint(x: last.maxX, y: last.minY), anchor: .topTrailing, proposal: .unspecified)
            }
        }
    }
}

/// The rows alone, for a screen that draws its own header (the workout's sets).
struct SetRows: View {
    let sets: [SetInput]
    let units: String
    /// The note on each set (same order as `sets`), shown under its row; empty for none.
    var notes: [String?] = []
    /// When set, each row is a button: tap a set to fix it.
    var onTap: ((Int) -> Void)? = nil
    /// The same for a drop: its set's place, and its own on that set.
    var onDrop: ((Int, Int) -> Void)? = nil
    /// During a workout: the row of the last set logged is drawn lighter than the others.
    var highlightCurrent = false
    /// The set that set a personal record in this session (see recordStars); nil for none. Planned sets pass nil.
    var recordIndex: Int? = nil
    /// The RPE on each set (same order as `sets`), shown after its reps; empty for none. Pass it only with RPE on.
    var rpes: [Double?] = []
    /// Show each set's estimated 1RM after its weight (1RM switch on).
    var showsOneRM = false
    /// What each set gained on the same set last time (same order as `sets`), under its reps; empty for none.
    var gains: [SetGain?] = []
    /// A button at the end of the last row (a note while logging). It moves down to each new set. Every row keeps its
    /// room free, so the reps stay in one column.
    var newest: AnyView? = nil

    @ScaledMetric(relativeTo: .footnote) private var scaledCircle: CGFloat = 26
    private var circle: CGFloat { min(scaledCircle, 36) }

    /// The starred set: only a set that beat every earlier session's best (computed once for the whole log).
    private var bestIndex: Int? {
        guard let r = recordIndex, sets.indices.contains(r) else { return nil }
        return r
    }

    var body: some View {
        let best = bestIndex
        // Rows are 44 pt (tap a set to fix it), so no extra spacing between them.
        SetStack {
            // One mark that moves down to the newest set, and grows over its drops.
            if highlightCurrent, !sets.isEmpty {
                RoundedRectangle(cornerRadius: Theme.radiusSmall, style: .continuous)
                    .fill(Theme.text.opacity(0.10))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .layoutValue(key: SetPart.self, value: .mark)
                    .transition(Theme.unfold)
            }
            // By what the set is, not its place: deleting set 2 slides set 3 up instead of rewriting every row.
            // Without its drops: one more under it is no other set.
            ForEach(numbered(sets, by: { "\($0.plain)" })) { numbered in
                let i = numbered.index
                let set = numbered.value
                VStack(alignment: .leading, spacing: 0) {
                    if let onTap {
                        Button { onTap(i) } label: { row(i, set, best: best).contentShape(Rectangle()) }
                            .buttonStyle(.row(in: RoundedRectangle(cornerRadius: Theme.radiusSmall, style: .continuous), out: 8))
                            .accessibilityHint("Edit this set")
                    } else {
                        row(i, set, best: best)
                    }
                    ForEach(Self.numberedDrops(set)) { drop in
                        Button { onDrop?(i, drop.index) } label: { dropLine(drop.value, best: best).contentShape(Rectangle()) }
                            .buttonStyle(.row(in: RoundedRectangle(cornerRadius: Theme.radiusSmall, style: .continuous), out: 8))
                            .allowsHitTesting(onDrop != nil)
                            .accessibilityLabel("Set \(i + 1), drop \(drop.index + 1), \(Format.set(drop.value, units: units))")
                            .accessibilityHint("Edit this drop")
                            .transition(Theme.unfold)
                    }
                }
                .transition(Theme.unfold)
            }
            // Over the row's button, not in it: a button inside another never gets its taps.
            if let newest, onTap != nil, !sets.isEmpty {
                newest
                    .layoutValue(key: SetPart.self, value: .button)
                    .transition(Theme.grow(.trailing))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func note(_ i: Int) -> String? { notes.indices.contains(i) ? notes[i] : nil }
    private func gain(_ i: Int) -> SetGain? { gains.indices.contains(i) ? gains[i] : nil }
    private func rpe(_ i: Int) -> Double? { rpes.indices.contains(i) ? rpes[i] : nil }

    private func row(_ i: Int, _ set: SetInput, best: Int?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            line(i, set, best: best)
            // The set's note, lined up with the weight.
            if let note = note(i) {
                Text(note)
                    .font(.subheadline)
                    .padding(.leading, circle + Theme.group)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .transition(Theme.unfold)
            }
        }
        // One element per row: "Set 1, 290 lb for 4 reps, best set, note: paused".
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(i, set, best: best))
    }

    /// "Set 1, 290 lb for 4 reps, personal record, RPE 8, estimated 1RM 318, note: paused".
    private func spoken(_ i: Int, _ set: SetInput, best: Int?) -> String {
        var parts = ["Set \(i + 1)", Format.set(set.plain, units: units)]
        if best == i { parts.append("personal record") }
        if let gain = gain(i) { parts.append(gain.spoken) }
        if let rpe = rpe(i) { parts.append("RPE " + RPE.label(rpe)) }
        if showsOneRM, let oneRM = AdvancedFormat.oneRM(set) { parts.append("estimated " + oneRM) }
        if let note = note(i) { parts.append("note: " + note) }
        return parts.joined(separator: ", ")
    }

    private static func numberedDrops(_ set: SetInput) -> [Numbered<SetInput>] { numbered(set.drops, by: { "\($0)" }) }

    /// A drop under its set: an arrow in the number's place, and its weight and reps in the same columns.
    private func dropLine(_ set: SetInput, best: Int?) -> some View {
        HStack(alignment: .center, spacing: 0) {
            Image(systemName: "arrow.down")
                .font(.footnote.bold())
                .frame(width: circle, height: circle)
                .padding(.trailing, Theme.group)
            Text(newest == nil ? Self.weight(set, units: units) : Self.shortWeight(set, units: units))
                .font(.body.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .layoutPriority(1)
            Spacer(minLength: 8)
            Text(Self.reps(set))
                .font(.body)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if !rpes.isEmpty { Color.clear.frame(width: 46, height: 1) }
            if newest == nil || best != nil { Color.clear.frame(width: 18, height: 1).padding(.leading, newest == nil ? 8 : 4) }
            if let newest { newest.hidden().accessibilityHidden(true).padding(.leading, 6) }
        }
        .frame(minHeight: Theme.tap)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func line(_ i: Int, _ set: SetInput, best: Int?) -> some View {
        // Circle, 12 pt, the weight right after it, then the reps and the star slot at the trailing edge.
        HStack(alignment: .center, spacing: 0) {
            Text("\(i + 1)")
                .font(.footnote.bold())
                .monospacedDigit()
                .contentTransition(.digits("\(i + 1)"))
                .foregroundStyle(Theme.text)
                .frame(width: circle, height: circle)
                .background(Theme.text.opacity(0.12), in: Circle())
                .padding(.trailing, Theme.group)
            Text(newest == nil ? Self.weight(set, units: units) : Self.shortWeight(set, units: units))
                .font(.body.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .layoutPriority(1)
            if showsOneRM, let oneRM = AdvancedFormat.oneRM(set) {
                Text(oneRM)
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .overlay(Capsule().strokeBorder(Theme.text.opacity(0.35), lineWidth: 1))
                    .padding(.leading, 8)
                    .transition(Theme.grow(.leading))
            }
            Spacer(minLength: 8)
            // Under the reps, as in the finish summary: beside them there is no room on a small iPhone.
            VStack(alignment: .trailing, spacing: 0) {
                Text(Self.reps(set))
                    .font(.body)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if let gain = gain(i) {
                    Text(gain.text)
                        .font(.footnote.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.finished)
                        .lineLimit(1)
                        .fixedSize()
                        .rolls(gain.text, alignment: .trailing)
                        .transition(Theme.unfold)
                }
            }
            if !rpes.isEmpty {
                // Its own column, so reps line up whether or not a set has an RPE.
                Text(rpe(i).map(AdvancedFormat.rpe) ?? "")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .frame(width: 46, alignment: .trailing)
            }
            // Beside the row's buttons there is only room for the star once a set has earned it.
            if newest == nil || best != nil {
                ZStack {
                    if best == i {
                        Image(systemName: "star.fill")
                            .font(.footnote)
                            .transition(Theme.grow())
                    }
                }
                .frame(width: 18, height: 18)
                .padding(.leading, newest == nil ? 8 : 4)
                .transition(Theme.grow(.trailing))
            }
            if let newest { newest.hidden().accessibilityHidden(true).padding(.leading, 6) }
        }
        .frame(minHeight: Theme.tap)
        // One line per set, weight to star: past this size it was cut or the reps broke over two lines.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    /// "290 lb", "60 lb each", "Max", "Bodyweight".
    static func weight(_ set: SetInput, units: String) -> String {
        switch set.weight {
        case nil: return "Bodyweight"
        case .max: return "Max"
        case let .band(band): return band.title
        case let .number(n): return "\(jsNumber(n)) \(units)\(set.pair ? " each" : "")"
        }
    }

    /// Beside the row's buttons a pair is "60s", as in the plan: "60 lb each" was cut off on a small iPhone.
    private static func shortWeight(_ set: SetInput, units: String) -> String {
        if set.pair, case let .number(n) = set.weight { return "\(jsNumber(n))s" }
        return weight(set, units: units)
    }

    /// "4 reps", "1 rep".
    static func reps(_ set: SetInput) -> String { set.repsPhrase }
}
