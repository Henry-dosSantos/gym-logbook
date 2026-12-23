import SwiftUI

/// A small drawing of a workout on Today in one of its two layouts, with sample sets, so Settings can show
/// Sets in a line and Set by set side by side without going to Home.
struct FinishedLayoutPreview: View {
    let layout: String

    /// Weight and reps per set. Pills use Home's short form, rows the full "185 lb for 8 reps".
    private static let sample: [(name: String, sets: [(Int, Int)])] = [
        ("Bench press", [(185, 8), (185, 8), (185, 6)]),
        ("Incline DB", [(60, 10), (60, 9)]),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Push")
                .font(.system(size: 10, weight: .bold))
                .padding(.bottom, 4)
            if layout == FinishedLayout.rows { rows } else { line }
        }
        .foregroundStyle(Theme.text)
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 146, alignment: .topLeading)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: Theme.radiusSmall, style: .continuous))
        .accessibilityHidden(true)
    }

    /// Sets in a line: the exercise, then its sets as pills.
    private var line: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Self.sample, id: \.name) { exercise in
                Divider()
                Text(exercise.name)
                    .font(.system(size: 9, weight: .semibold))
                    .lineLimit(1)
                    .padding(.top, 6)
                HStack(spacing: 3) {
                    ForEach(Array(exercise.sets.enumerated()), id: \.offset) { _, set in
                        Text(verbatim: "\(set.0) × \(set.1)")
                            .font(.system(size: 8, weight: .medium).monospacedDigit())
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .padding(.horizontal, 4).padding(.vertical, 2)
                            .background(Theme.text.opacity(0.1), in: Capsule())
                    }
                }
                .padding(.top, 4)
                .padding(.bottom, 7)
            }
        }
    }

    /// Set by set: a numbered line per set.
    private var rows: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Self.sample, id: \.name) { exercise in
                Divider()
                Text(exercise.name)
                    .font(.system(size: 9, weight: .semibold))
                    .lineLimit(1)
                    .padding(.top, 5)
                    .padding(.bottom, 2)
                ForEach(Array(exercise.sets.enumerated()), id: \.offset) { index, set in
                    HStack(spacing: 5) {
                        Text("\(index + 1)")
                            .font(.system(size: 7, weight: .bold))
                            .frame(width: 12, height: 12)
                            .background(Theme.text.opacity(0.12), in: Circle())
                        Text(verbatim: "\(set.0) lb for \(set.1) reps").font(.system(size: 8).monospacedDigit()).lineLimit(1)
                    }
                    .padding(.bottom, 2)
                }
            }
        }
    }
}
