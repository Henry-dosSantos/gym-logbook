import DossierCore
import SwiftUI
import UIKit

/// The shared note as a workout, before it is added: its name, its day and every exercise with its sets. Drawn like the
/// app's own cards (CardBar, the finished workout's tiles), whose code is too much for an extension.
struct ShareCard: View {
    let units: String
    let load: () async -> String
    let close: () -> Void
    let done: () -> Void

    /// Nil until the note is here.
    @State private var note: SharedNote?
    @State private var reading: NoteReading?
    @State private var days: [NoteDay] = []
    /// Asked once: a note of years takes a while to go through.
    @State private var hasWorkout = false
    @State private var failed = false
    @State private var saved = false

    var body: some View {
        ScrollView {
            // Years of workouts can be in one note: only those on screen are drawn.
            LazyVStack(alignment: .leading, spacing: 28) {
                if hasWorkout {
                    ForEach(Array(days.enumerated()), id: \.offset) { index, day in
                        workout(day, undated: reading?.undated == index)
                    }
                    Text("Dossier adds it when you next open it.")
                        .font(.subheadline)
                        .foregroundStyle(ShareLook.mid)
                } else if let note {
                    nothing(note.text)
                }
                if failed {
                    Text("This could not be handed to Dossier. Copy the note, then in Dossier open Settings, Your log, Import.")
                        .font(.body.weight(.semibold))
                }
            }
            .frame(maxWidth: 640, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 32)
            .frame(maxWidth: .infinity)
            .fixedSize(horizontal: false, vertical: true)
        }
        .scrollIndicators(.hidden)
        .safeAreaInset(edge: .top, spacing: 0) { bar }
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        .tint(.primary)
        .sensoryFeedback(.success, trigger: saved) { _, now in now }
        .task {
            let text = await load()
            show(SharedNote(text: text, shared: Date(), style: NoteStyle(units: units, locale: .current)))
        }
    }

    private func show(_ new: SharedNote) {
        let read = new.read()
        note = new
        reading = read
        hasWorkout = read.hasWorkout
        days = read.days(new.shared)
    }

    private func add() {
        guard let note, !saved else { return }
        do {
            try note.save()
            saved = true
            done()
        } catch { failed = true }
    }

    // MARK: Pieces

    private var bar: some View {
        ZStack {
            Text("Add workout")
                .font(.headline)
                .fontDesign(.rounded)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 116)
                .frame(maxWidth: .infinity, minHeight: 44)
                .accessibilityAddTraits(.isHeader)
            HStack {
                Button(action: close) { Image(systemName: "xmark") }
                    .buttonStyle(ShareCircle())
                    .accessibilityLabel("Cancel")
                Spacer(minLength: 0)
                Button(action: add) {
                    Label("Done", systemImage: "checkmark").font(.subheadline.weight(.bold))
                }
                .buttonStyle(ShareDone())
                .disabled(!hasWorkout)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 8)
        .background(Color(uiColor: .systemGroupedBackground))
    }

    private func workout(_ day: NoteDay, undated: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(day.name ?? "Workout")
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                if undated { pickDay(day.day) } else {
                    Text(ShareLook.words(day.day)).font(.title3).foregroundStyle(ShareLook.mid)
                }
            }
            .padding(.bottom, 4)
            ForEach(Array(day.rows.enumerated()), id: \.offset) { _, row in tile(row) }
        }
    }

    /// The note says no day: today, or one before it.
    private func pickDay(_ day: DayDate) -> some View {
        let today = DayDate(note?.shared ?? Date())
        return VStack(alignment: .leading, spacing: 8) {
            Text("The note has no date").font(.subheadline).foregroundStyle(ShareLook.mid)
            HStack(spacing: 12) {
                Button { move(day, by: -1) } label: { Image(systemName: "chevron.left") }
                    .accessibilityLabel("Day before")
                Text(day == today ? "Today" : ShareLook.words(day))
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                Button { move(day, by: 1) } label: { Image(systemName: "chevron.right") }
                    .disabled(day >= today)
                    .accessibilityLabel("Day after")
            }
            .buttonStyle(ShareCircle())
        }
    }

    private func move(_ day: DayDate, by days: Int) {
        guard var new = note else { return }
        new.day = day.adding(days: days)
        show(new)
    }

    @ViewBuilder private func tile(_ row: NoteDay.Row) -> some View {
        switch row {
        case let .exercise(name, sets, notes):
            ShareTile {
                Text(name).font(.title3.weight(.semibold))
                Pills {
                    ForEach(Array(sets.enumerated()), id: \.offset) { _, set in
                        Text(set)
                            .font(.body.weight(.medium).monospacedDigit())
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(Color.primary.opacity(0.1)))
                    }
                }
                ForEach(Array(notes.enumerated()), id: \.offset) { _, note in
                    Text(note).font(.subheadline).foregroundStyle(ShareLook.mid)
                }
            }
        case let .cardio(name, detail):
            ShareTile {
                Text(name).font(.title3.weight(.semibold))
                Text(detail).font(.body).foregroundStyle(ShareLook.mid)
            }
        case let .note(text):
            // Not sets as far as Dossier can tell. It stays in the workout as it is.
            ShareTile {
                Text("Kept as a note").font(.subheadline.weight(.semibold)).foregroundStyle(ShareLook.mid)
                Text(text).font(.body)
            }
        }
    }

    private func nothing(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("No sets found")
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
            Text("Write a workout with its exercises and sets, such as:")
                .font(.title3)
                .foregroundStyle(ShareLook.mid)
            ShareTile {
                Text("Push 3/14\nBench 185x5, 185x4\nIncline DB 60s x 10, 9").font(.body.weight(.medium))
            }
            if !text.isEmpty {
                Text("The note you shared").font(.title3).foregroundStyle(ShareLook.mid).padding(.top, 12)
                ShareTile { Text(text.prefix(600)).font(.body) }
            }
        }
    }
}

// MARK: - Look

private enum ShareLook {
    /// The app's Theme.mid.
    static let mid = Color.primary.opacity(0.72)

    /// "Saturday, March 14", with the year when it is not this one.
    static func words(_ day: DayDate) -> String {
        let calendar = Calendar.log
        guard let date = calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day)) else { return "" }
        let style = Date.FormatStyle.dateTime.weekday(.wide).month(.wide).day()
        return date.formatted(day.year == DayDate(Date()).year ? style : style.year())
    }
}

private struct ShareTile<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Color(uiColor: .secondarySystemGroupedBackground)))
    }
}

/// The app's own press (Sources/Theme.swift, GlassPress and PressScale): a button swells by a few points, whatever its
/// size, and springs back.
private struct SharePress: ViewModifier {
    let isPressed: Bool
    @State private var side = Side()

    private final class Side { var length: CGFloat = 0 }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { max($0.size.width, $0.size.height) } action: { side.length = $0 }
            .scaleEffect(isPressed && !reduceMotion ? 1 + (side.length > 0 ? min(0.06, 6 / side.length) : 0.035) : 1)
            .brightness(isPressed ? 0.06 : 0)
            .animation(isPressed ? .spring(duration: 0.16, bounce: 0) : .spring(response: 0.34, dampingFraction: 0.72),
                       value: isPressed)
    }
}

private struct ShareCircle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            // Out of use it keeps its circle and loses the arrow, so nothing on the line is faint.
            .foregroundStyle(enabled ? Color.primary : Color.clear)
            .frame(width: 44, height: 44)
            .contentShape(Circle())
            .glassEffect(.regular, in: Circle())
            .modifier(SharePress(isPressed: configuration.isPressed))
    }
}

private struct ShareDone: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(enabled ? Color(uiColor: .systemBackground) : ShareLook.mid)
            .padding(.horizontal, 20)
            .frame(minHeight: 44)
            .background(Capsule().fill(enabled ? Color.primary : Color(uiColor: .secondarySystemGroupedBackground)))
            .contentShape(Capsule())
            .modifier(SharePress(isPressed: configuration.isPressed))
    }
}

/// Set pills beside each other, on as many lines as they need.
private struct Pills: Layout {
    private let gap: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let placed = place(subviews, in: proposal.width ?? .infinity)
        return CGSize(width: placed.map(\.maxX).max() ?? 0, height: placed.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, place(subviews, in: bounds.width)) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    private func place(_ subviews: Subviews, in width: CGFloat) -> [CGRect] {
        var frames: [CGRect] = []
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0
        for view in subviews {
            let ideal = view.sizeThatFits(.unspecified)
            // One wider than the card takes a line of its own and wraps in it.
            let size = ideal.width <= width ? ideal : view.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0, x + size.width > width {
                x = 0
                y += line + gap
                line = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + gap
            line = max(line, size.height)
        }
        return frames
    }
}
