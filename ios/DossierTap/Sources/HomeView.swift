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

            if model.apartment {
                Label("Apartment gym", systemImage: "house.fill")
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .padding(.top, 6)
                    .transition(.opacity)
            }

            Spacer(minLength: 24)

            if model.today.started {
                FinishedCard()
            } else {
                startButtons
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .animation(Theme.spring, value: model.apartment)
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
            Button {
                withAnimation(Theme.spring) { model.start(first.name) }
            } label: {
                Text(first.name)
                    .font(Theme.number(46))
            }
            .buttonStyle(PrimaryButtonStyle(height: 168))

            EffortPicker()
                .padding(.top, 14)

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

extension Effort {
    var title: String {
        switch self {
        case .full: return "Full"
        case .maintain: return "Maintain"
        case .light: return "Light"
        }
    }
}

/// Full / Maintain / Light: three equal glass segments with a highlight that slides to the chosen one.
private struct EffortPicker: View {
    @EnvironmentObject private var model: AppModel
    @Namespace private var highlight

    var body: some View {
        VStack(spacing: 10) {
            GlassEffectContainer(spacing: 0) {
                HStack(spacing: 0) {
                    ForEach(Effort.allCases, id: \.self) { effort in
                        segment(effort)
                    }
                }
                .padding(4)
                .glassEffect(.regular, in: Theme.squircle)
            }
            // Only when the app chose the mode for you (a long break, a BJJ day): that is why it differs.
            if let reason = model.effortReason {
                Text(reason)
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .transition(.opacity)
            }
        }
        .animation(Theme.spring, value: model.effort)
        .sensoryFeedback(.selection, trigger: model.effort)
    }

    private func segment(_ effort: Effort) -> some View {
        let selected = model.effort == effort
        let shape = RoundedRectangle(cornerRadius: Theme.radius - 4, style: .continuous)
        return Button {
            withAnimation(Theme.spring) { model.chooseEffort(effort) }
        } label: {
            Text(effort.title)
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.text)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background {
                    if selected {
                        shape
                            .fill(Theme.text.opacity(0.16))
                            .matchedGeometryEffect(id: "highlight", in: highlight)
                    }
                }
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// "Wednesday", in the style of the Fitness and Weather headers.
struct DateHeader: View {
    var body: some View {
        TimelineView(.everyMinute) { context in
            Text(context.date.formatted(.dateTime.weekday(.wide)))
                .font(.system(size: 40, weight: .bold, design: .rounded))
        }
    }
}

/// Shown after Finish: what today added up to.
private struct FinishedCard: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                // Matches the finish reward: a small green disc with a white check.
                Circle()
                    .fill(Theme.reward)
                    .frame(width: 22, height: 22)
                    .overlay {
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .heavy))
                            .foregroundStyle(.white)
                    }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Done")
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
                        Text(Format.setCount(ex.sets.count))
                            .font(.body.monospacedDigit())
                            .lineLimit(1)
                    }
                }
            }
            .padding(18)
            .background(Theme.tile, in: Theme.squircle)

            if let note = model.note {
                Text(note)
                    .font(.system(size: 17))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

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
    /// The number behind `value`, so digits roll in the right direction.
    var number: Double?

    private var transition: ContentTransition {
        number.map { ContentTransition.numericText(value: $0) } ?? .numericText()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value)
                .font(Theme.number(34))
                .monospacedDigit()
                .contentTransition(transition)
            Text(label)
                .font(.footnote.weight(.semibold))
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

    /// "290 lb for 4 reps", "60 lb each for 10 reps", "Max for 6 reps", "10 reps", "315 lb for 1 rep".
    static func set(_ s: SetInput, units: String = "lb") -> String {
        let reps = s.reps == 1 ? "1 rep" : "\(s.reps) reps"
        switch s.weight {
        case nil: return reps
        case .max: return "Max for \(reps)"
        case let .number(n): return "\(jsNumber(n)) \(units)\(s.pair ? " each" : "") for \(reps)"
        }
    }

    /// "3 sets".
    static func setCount(_ n: Int) -> String { n == 1 ? "1 set" : "\(n) sets" }
}
