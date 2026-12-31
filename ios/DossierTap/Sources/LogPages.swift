import DossierCore
import SwiftUI

/// The whole log as pages to read, newest first: a heading per month, then each workout with its sets, cardio in words
/// and notes. The button at the top shows the file as it is.
struct LogPages: View {
    let text: String
    @EnvironmentObject private var model: AppModel

    private enum Item: Identifiable {
        case month(Int)
        case workout(WorkoutDay)

        var id: Int {
            switch self {
            case let .month(index): -1 - index
            case let .workout(workout): workout.entry
            }
        }
    }

    private var items: [Item] {
        var out: [Item] = []
        var month: Int?
        for workout in model.history.reversed() {
            let index = workout.year * 12 + workout.month - 1
            if index != month {
                month = index
                out.append(.month(index))
            }
            out.append(.workout(workout))
        }
        return out
    }

    var body: some View {
        let items = self.items
        ScrollView {
            // Lazy: a log can hold more than a thousand workouts.
            LazyVStack(alignment: .leading, spacing: 0) {
                if items.isEmpty {
                    NothingHere(symbol: "book.closed", title: "No workouts yet", words: "Everything you log is kept here, workout by workout.")
                }
                ForEach(items) { item in
                    switch item {
                    case let .month(index): heading(index)
                    case let .workout(workout): LogWorkout(workout: workout, model: model)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .scrollIndicators(.visible, axes: .vertical)
        .background(Theme.background)
        .pageTitle("Log")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    LogFile(text: text)
                } label: {
                    Image(systemName: "chevron.left.forwardslash.chevron.right")
                }
                .accessibilityLabel("The file as it is")
            }
        }
    }

    private func heading(_ index: Int) -> some View {
        let first = DayDate(year: index / 12, month: index % 12 + 1, day: 1).date()
        return Text(first.formatted(.dateTime.month(.wide).year()))
            .font(.headline)
            .foregroundStyle(Theme.mid)
            .padding(.top, 8)
            .padding(.bottom, 14)
            .accessibilityAddTraits(.isHeader)
    }
}

/// One workout: its name and day, then a line per exercise with its sets at the right, or under a name too long for that.
private struct LogWorkout: View {
    let workout: WorkoutDay
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(workout.dayName ?? "Workout").font(.title3.bold()).fontDesign(.rounded)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Text(workout.date.date().formatted(.dateTime.weekday(.abbreviated).day()))
                    .font(.subheadline).foregroundStyle(Theme.mid).fixedSize()
            }
            .padding(.bottom, 10)
            ForEach(workout.exercises, id: \.key) { exercise in
                let row = PeekDay.Row(logged: exercise, entry: workout.entry, id: 0, model)
                line(row.name, warmups: sets(row.lines.filter { $0.number == nil }),
                     sets: sets(row.lines.filter { $0.number != nil }), notes: row.texts)
            }
            ForEach(Array(model.cardio(on: workout.entry).enumerated()), id: \.offset) { _, bout in
                line(bout.name, sets: bout.summary)
            }
            ForEach(Array(model.notDone(on: workout.entry).enumerated()), id: \.offset) { _, missed in
                line(properName(missed.name), sets: "Not done", notes: missed.reason.isEmpty ? [] : [missed.reason])
            }
            if let note = PeekDay.note(workout.entry, model) { line("Note", sets: "", notes: [note]) }
        }
        .padding(.bottom, 28)
    }

    private func sets(_ lines: [PeekDay.Line]) -> String { lines.map(\.short).joined(separator: ", ") }

    private func line(_ name: String, warmups: String = "", sets: String, notes: [String] = []) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Divider()
            VStack(alignment: .leading, spacing: 3) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 16) {
                        Text(name).font(.subheadline.weight(.semibold)).fixedSize()
                        Spacer(minLength: 0)
                        VStack(alignment: .trailing, spacing: 3) { numbers(warmups, sets) }.fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(name).font(.subheadline.weight(.semibold))
                        numbers(warmups, sets)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                // Under the sets, so a long note never moves them.
                ForEach(Array(notes.enumerated()), id: \.offset) { _, note in
                    Text(note).font(.subheadline).foregroundStyle(Theme.mid)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, 9)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func numbers(_ warmups: String, _ sets: String) -> some View {
        Group {
            if !warmups.isEmpty { Text("W \(warmups)").foregroundStyle(Theme.mid) }
            if !sets.isEmpty { Text(sets) }
        }
        .font(.subheadline.monospacedDigit())
        .multilineTextAlignment(.leading)
    }
}

/// The log file itself, as it is stored. A workout at a time: as one text, a log of years was taller than the system
/// draws, and the page stood empty on a large iPhone.
private struct LogFile: View {
    let text: String

    var body: some View {
        let parts = text.components(separatedBy: "\n\n")
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if text.isEmpty { Text("Nothing logged yet.") }
                    ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                        // With the empty line that stood between it and the next.
                        Text(part + "\n")
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .font(.system(.footnote, design: .monospaced))
                .padding(20)
            }
            .defaultScrollAnchor(.bottom)
            // The anchor goes by a guess at the heights not laid out yet, and stopped five workouts short of the end.
            // Again once the last ones are there, before the page has slid in.
            .task {
                for _ in 0..<2 {
                    reader.scrollTo(parts.count - 1, anchor: .bottom)
                    try? await Task.sleep(for: .milliseconds(34))
                }
            }
        }
        .pageTitle("File")
    }
}
