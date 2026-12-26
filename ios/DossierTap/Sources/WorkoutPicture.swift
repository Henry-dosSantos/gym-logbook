import CoreTransferable
import DossierCore
import SwiftUI
import UniformTypeIdentifiers

/// A finished workout as one picture to send: the day, every exercise and its sets, bests in orange. It is the
/// person's own workout and nothing else: no app name, no logo (Henry), and no notes, which are private.
struct WorkoutPicture: Transferable, Sendable {
    struct Lift: Sendable {
        let name: String
        let unit: String
        let warmups: [SetInput]
        let sets: [SetInput]
        let best: Int?
    }

    struct Row: Sendable {
        let lift: Lift?
        /// Name and numbers: "Indoor Walk", "3 mph · 10 min".
        let bouts: [[String]]
    }

    let title: String
    let date: String
    /// "2 personal bests", "Goal reached".
    let highlight: String?
    let rows: [Row]

    /// Drawn only when it is sent, not each time the summary is laid out.
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { picture in try await picture.png() }
            .suggestedFileName { "\($0.title), \($0.date).png" }
    }

    private struct NotDrawn: Error {}

    @MainActor
    func png() throws -> Data {
        let renderer = ImageRenderer(content: WorkoutPictureView(picture: self))
        renderer.scale = 3
        renderer.isOpaque = true
        guard let data = renderer.uiImage?.pngData() else { throw NotDrawn() }
        return data
    }
}

/// Always dark and at one text size, whatever the phone is set to: it is read on someone else's.
private struct WorkoutPictureView: View {
    let picture: WorkoutPicture
    private let orange = LivePalette.timer
    private let soft = Color.white.opacity(0.72)

    private func weighed(_ lift: WorkoutPicture.Lift) -> Bool {
        (lift.sets + lift.warmups).contains { $0.weight?.value != nil }
    }

    /// The unit once, beside the date, when every exercise shares it, as on Today.
    private var sharedUnit: String? {
        let units = Set(picture.rows.compactMap(\.lift).filter(weighed).map(\.unit))
        return units.count == 1 ? units.first : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text([picture.date, sharedUnit].compactMap { $0 }.joined(separator: " \u{00B7} ")).font(.system(size: 17, weight: .semibold)).foregroundStyle(soft)
                    Text(picture.title).font(.system(size: 36, weight: .bold, design: .rounded))
                        .fixedSize(horizontal: false, vertical: true)
                    if let highlight = picture.highlight {
                        Text(highlight).font(.system(size: 17, weight: .bold)).foregroundStyle(orange)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 52, weight: .semibold))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.black, orange)
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(picture.rows.indices, id: \.self) { i in
                    if i > 0 { Rectangle().fill(.white.opacity(0.16)).frame(height: 1) }
                    row(picture.rows[i]).padding(.vertical, 14)
                }
            }
            .padding(.horizontal, 18)
            .background(Color(white: 0.11), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
        .padding(24)
        .frame(width: 390)
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(.white)
        .background(.black)
        .environment(\.colorScheme, .dark)
        .environment(\.dynamicTypeSize, .large)
    }

    private func row(_ row: WorkoutPicture.Row) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let lift = row.lift {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(lift.name).font(.system(size: 17, weight: .bold)).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if sharedUnit == nil, weighed(lift) {
                        Text(lift.unit).font(.system(size: 15, weight: .medium)).foregroundStyle(soft)
                    }
                }
                PillFlow(spacing: 7) {
                    ForEach(lift.warmups.indices, id: \.self) { i in
                        pill("W " + Format.short(lift.warmups[i]), ink: soft, fill: .white.opacity(0.08))
                    }
                    ForEach(lift.sets.indices, id: \.self) { i in
                        let best = i == lift.best
                        pill(Format.short(lift.sets[i]), ink: best ? orange : .white,
                             fill: best ? orange.opacity(0.16) : .white.opacity(0.13), edge: best)
                    }
                }
            }
            ForEach(row.bouts, id: \.self) { bout in
                VStack(alignment: .leading, spacing: 4) {
                    Text(bout[0]).font(.system(size: 17, weight: .bold))
                    Text(bout[1]).font(.system(size: 16, weight: .medium)).foregroundStyle(soft)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func pill(_ text: String, ink: Color, fill: Color, edge: Bool = false) -> some View {
        Text(text)
            .font(.system(size: 17, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(ink)
            .padding(.horizontal, 13).padding(.vertical, 6)
            .background(fill, in: Capsule())
            .overlay { if edge { Capsule().strokeBorder(orange, lineWidth: 1.5) } }
    }
}

extension AppModel {
    /// A past workout as a picture to send, the same one the finish summary sends. Its notes and heart rates stay on
    /// the phone. Nil with nothing logged.
    func picture(of workout: WorkoutDay) -> WorkoutPicture? {
        var bests = 0
        var rows = workout.exercises.map { exercise in
            let scale = scale(for: exercise.name)
            let best = recordIndex(entry: workout.entry, exercise.name)
            if best != nil { bests += 1 }
            return WorkoutPicture.Row(lift: WorkoutPicture.Lift(name: properName(exercise.name), unit: unit(exercise.name),
                                                                warmups: warmups(entry: workout.entry, exercise.name).map(scale.set),
                                                                sets: exercise.sets.map(scale.set), best: best), bouts: [])
        }
        rows += cardio(on: workout.entry).map { bout in
            var open = bout
            open.avgHeartRate = nil
            open.maxHeartRate = nil
            return WorkoutPicture.Row(lift: nil, bouts: [[bout.name, open.summary]])
        }
        guard !rows.isEmpty else { return nil }
        return WorkoutPicture(title: workout.dayName ?? "Workout", date: Format.shortDay(workout.date, now: todayDate),
                              highlight: bests == 0 ? nil : bests == 1 ? "1 personal best" : "\(bests) personal bests",
                              rows: rows)
    }
}

extension Format {
    /// "tomorrow", "Monday", "Jan 9" from a week on.
    static func comingDay(_ day: DayDate) -> String {
        let today = DayDate(Date())
        if day == today.adding(days: 1) { return "tomorrow" }
        return day < today.adding(days: 7) ? day.date().formatted(.dateTime.weekday(.wide)) : shortDay(day, now: today)
    }

    /// "Dec 13", and "Dec 13, 2024" in another year.
    static func shortDay(_ day: DayDate, now: DayDate) -> String {
        let style = Date.FormatStyle.dateTime.month(.abbreviated).day()
        return day.date().formatted(day.year == now.year ? style : style.year())
    }
}
