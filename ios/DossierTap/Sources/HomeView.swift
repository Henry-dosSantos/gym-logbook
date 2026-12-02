import DossierCore
import SwiftUI

/// Before a workout: one big button for the day the app thinks you are doing, the other days beside it.
/// After Finish: today's summary and a way back in.
struct HomeView: View {
    @EnvironmentObject private var model: AppModel
    @State private var naming = false
    @State private var newDay = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            DateHeader()
                .padding(.top, 8)

            Spacer(minLength: 24)

            if model.today.started {
                FinishedCard()
            } else {
                startButtons
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .alert("New day", isPresented: $naming) {
            TextField("Name", text: $newDay)
            Button("Start") {
                let day = newDay.trimmingCharacters(in: .whitespaces)
                if !day.isEmpty { withAnimation(Theme.spring) { model.start(day) } }
                newDay = ""
            }
            Button("Cancel", role: .cancel) { newDay = "" }
        } message: {
            Text("Upper, Arms, Full body…")
        }
    }

    @ViewBuilder
    private var startButtons: some View {
        let choices = model.choices
        if let first = choices.first {
            Text("Today")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.bottom, 10)

            Button {
                withAnimation(Theme.spring) { model.start(first.name) }
            } label: {
                VStack(spacing: 6) {
                    Text(first.name)
                        .font(Theme.number(46))
                    if let last = first.last {
                        Text("Last \(Format.date(last)) · \(first.exerciseCount) exercises")
                            .font(.subheadline.weight(.medium))
                            .opacity(0.6)
                    } else {
                        Text("Tap to start")
                            .font(.subheadline.weight(.medium))
                            .opacity(0.6)
                    }
                }
            }
            .buttonStyle(PrimaryButtonStyle(height: 168))
            .sensoryFeedback(.impact(weight: .medium), trigger: model.today.started)

            GlassEffectContainer(spacing: 10) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
                          spacing: 10) {
                    ForEach(choices.dropFirst(), id: \.key) { choice in
                        Button(choice.name) {
                            withAnimation(Theme.spring) { model.start(choice.name) }
                        }
                        .buttonStyle(GlassSquircleStyle(height: 64))
                    }
                    Button {
                        naming = true
                    } label: {
                        Label("Other", systemImage: "plus")
                    }
                    .buttonStyle(GlassSquircleStyle(height: 64))
                }
            }
            .padding(.top, 10)
        }
    }
}

/// "Wednesday" over "December 2", in the style of the Fitness and Weather headers.
struct DateHeader: View {
    var body: some View {
        TimelineView(.everyMinute) { context in
            VStack(alignment: .leading, spacing: 2) {
                Text(context.date.formatted(.dateTime.weekday(.wide)))
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                Text(context.date.formatted(.dateTime.month(.wide).day()))
                    .font(.title3.weight(.medium))
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// Shown after Finish: what today added up to.
private struct FinishedCard: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Done", systemImage: "checkmark.circle.fill")
                .font(.headline)
                .foregroundStyle(.secondary)
            Text(model.today.day ?? "Workout")
                .font(Theme.number(46))
            HStack(spacing: 28) {
                Stat(value: "\(model.today.exercises.count)", label: "Exercises")
                Stat(value: "\(model.today.setCount)", label: "Sets")
            }
            VStack(alignment: .leading, spacing: 8) {
                ForEach(model.today.exercises, id: \.key) { ex in
                    HStack(alignment: .firstTextBaseline) {
                        Text(ex.name).font(.body.weight(.medium))
                        Spacer()
                        Text(Format.sets(ex.sets))
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .padding(18)
            .background(Theme.tile, in: Theme.squircle)

            Button {
                withAnimation(Theme.spring) { model.resume() }
            } label: {
                Label("Keep going", systemImage: "arrow.uturn.backward")
            }
            .buttonStyle(.glassSquircle)
        }
    }
}

struct Stat: View {
    let value: String
    let label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value)
                .font(Theme.number(34))
                .monospacedDigit()
                .contentTransition(.numericText())
            Text(label)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
        }
    }
}

enum Format {
    /// "11/28" -> "Nov 28".
    static func date(_ md: String) -> String {
        let parts = md.split(separator: "/").compactMap { Int($0) }
        guard parts.count == 2, (1...12).contains(parts[0]) else { return md }
        return Calendar.current.shortMonthSymbols[parts[0] - 1] + " \(parts[1])"
    }

    static func weight(_ w: Weight?) -> String {
        switch w {
        case nil: return "BW"
        case .max: return "Max"
        case let .number(n): return jsNumber(n)
        }
    }

    /// "135 × 8".
    static func set(_ s: SetInput) -> String {
        s.weight == nil ? "\(s.reps) reps" : "\(weight(s.weight)) × \(s.reps)"
    }

    /// "135×8  135×8  135×6".
    static func sets(_ sets: [SetInput]) -> String {
        sets.map { $0.weight == nil ? "\($0.reps)" : "\(weight($0.weight))×\($0.reps)" }
            .joined(separator: "  ")
    }
}
