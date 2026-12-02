import DossierCore
import SwiftUI

/// After Finish: a check that draws itself, today's numbers, and any new bests.
struct SummarySheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var shown = false

    var body: some View {
        let bests = newBests(model.doc, model.settings, model.now)
        VStack(spacing: 24) {
            Image(systemName: "checkmark")
                .font(.system(size: 44, weight: .bold))
                .frame(width: 104, height: 104)
                .glassEffect(.regular, in: Circle())
                .symbolEffect(.bounce, value: shown)
                .scaleEffect(shown ? 1 : 0.4)
                .opacity(shown ? 1 : 0)
                .padding(.top, 36)

            VStack(spacing: 4) {
                Text(model.today.day ?? "Workout")
                    .font(Theme.number(34))
                Text("Done")
                    .font(.title3.weight(.medium))
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 40) {
                Stat(value: "\(model.today.exercises.count)", label: "Exercises")
                Stat(value: "\(model.today.setCount)", label: "Sets")
            }

            if !bests.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("New best")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(.secondary)
                    ForEach(bests, id: \.name) { best in
                        HStack {
                            Image(systemName: "arrow.up")
                                .fontWeight(.bold)
                            Text(best.name).font(.body.weight(.semibold))
                            Spacer()
                            Text(Format.set(best.set))
                                .font(.body.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(18)
                .background(Theme.tile, in: Theme.squircle)
            }

            Spacer()

            Button("Close") { dismiss() }
                .buttonStyle(.primary)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
        .presentationDetents([.large])
        .sensoryFeedback(.success, trigger: shown)
        .onAppear {
            withAnimation(.spring(duration: 0.55, bounce: 0.45).delay(0.1)) { shown = true }
        }
    }
}
