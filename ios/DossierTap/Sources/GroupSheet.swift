import DossierCore
import SwiftUI

/// Group other exercises into this one ("WP weighted pull ups" and "Wide weighted pull ups" as one), or take a
/// grouped name back out. The log is not rewritten: grouping only tells the app the names are the same exercise.
struct GroupSheet: View {
    /// The exercise being combined into the selected destination.
    let name: String

    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var picked: Set<String> = []
    @State private var query = ""

    private var members: [String] { groupMembers(model.settings, name) }

    /// Every other exercise, the likeliest matches (most words in common with this one, then same body part)
    /// first, filtered by the search as it is typed.
    private var candidates: [ExerciseSummary] {
        let own = model.key(name)
        let words = Set(normName(name).split(separator: " ").map(String.init).filter { $0.count > 2 })
        let part = bodyPart(name)
        func score(_ other: String) -> Int {
            let shared = Set(normName(other).split(separator: " ").map(String.init)).intersection(words).count
            return shared * 2 + (bodyPart(other) == part ? 1 : 0)
        }
        let search = normName(query).split(separator: " ").map(String.init)
        return exerciseList(model.doc, model.settings.aliases)
            .filter { $0.key != own }
            .filter { ex in search.allSatisfy { normName(ex.name).contains($0) } }
            .map { ($0, score($0.name)) }
            .stableSorted { $0.1 > $1.1 }
            .map { $0.0 }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.section) {
                    Text("Choose the exercise name to keep. Both histories will appear on its chart. Your log stays as you wrote it, and you can separate them any time.")
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                    if !members.isEmpty { groupedTile }
                    searchField
                    candidateTile
                }
                .padding(.horizontal, Theme.margin)
                .padding(.bottom, 100)
            }
            .scrollDismissesKeyboard(.immediately)
        }
        .safeAreaInset(edge: .bottom) {
            if !picked.isEmpty {
                Button("Combine into \(picked.first ?? "")", systemImage: "arrow.triangle.merge") {
                    guard let destination = picked.first else { return }
                    model.groupExercises(primary: destination, others: [name])
                    Haptics.success()
                    dismiss()
                }
                .buttonStyle(.primary)
                .padding(.horizontal, Theme.margin)
                .padding(.bottom, 8)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : Theme.spring, value: picked.isEmpty)
        .background(Theme.background)
        .presentationDetents([.large])
    }

    private var header: some View {
        HStack {
            Button("Close") { dismiss() }
                .buttonStyle(.glassCapsule)
            Spacer()
            VStack(spacing: 2) {
                Text("Combine into…").font(.subheadline.weight(.semibold))
                Text(name).font(.headline).lineLimit(1)
            }
            Spacer()
            Color.clear.frame(width: 70, height: 1)
        }
        .padding(.horizontal, Theme.margin)
        .padding(.top, 16)
        .padding(.bottom, 12)
    }

    private var groupedTile: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("In this group").font(.title3.bold()).padding(.leading, 4)
            VStack(spacing: 0) {
                ForEach(Array(members.enumerated()), id: \.element) { i, member in
                    if i > 0 { Divider().padding(.leading, 18) }
                    HStack {
                        Text(properName(member)).font(.body.weight(.semibold))
                        Spacer()
                        Button("Ungroup") {
                            withAnimation(reduceMotion ? nil : Theme.snappy) { model.ungroupExercise(member) }
                        }
                        .buttonStyle(.glassCapsule)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
                }
            }
            .background(Theme.tile, in: Theme.squircle)
        }
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").font(.body.weight(.semibold))
            TextField("Search exercises", text: $query)
                .font(.body.weight(.semibold))
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: Theme.tap)
        .glassEffect(.regular, in: Capsule())
    }

    @ViewBuilder
    private var candidateTile: some View {
        let list = candidates
        if list.isEmpty {
            Text("No other exercises match")
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
                .background(Theme.tile, in: Theme.squircle)
        } else {
            VStack(spacing: 0) {
                ForEach(Array(list.enumerated()), id: \.element.key) { i, ex in
                    if i > 0 { Divider().padding(.leading, 18) }
                    let on = picked.contains(ex.name)
                    Button {
                        picked = on ? [] : [ex.name]
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(ex.name).font(.body.weight(.semibold)).lineLimit(1)
                                Text(ex.sessions == 1 ? "1 session" : "\(ex.sessions) sessions")
                                    .font(.subheadline.weight(.semibold))
                            }
                            Spacer()
                            Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                .font(.title2)
                                .contentTransition(.symbolEffect(.replace))
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, minHeight: Theme.tap)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.fluid)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .background(Theme.tile, in: Theme.squircle)
            .sensoryFeedback(.selection, trigger: picked)
        }
    }
}
