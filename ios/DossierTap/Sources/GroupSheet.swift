import DossierCore
import SwiftUI

/// Group other exercises into this one ("WP weighted pull ups" and "Wide weighted pull ups" as one), or take a
/// grouped name back out. The log is not rewritten: grouping only tells the app the names are the same exercise.
/// Henry's rule: the exercise the card was opened from keeps its name (it is the parent); the ones picked here,
/// any number at once, go into it.
struct GroupSheet: View {
    /// The exercise the others are combined into. Its name is the one kept.
    let name: String

    @EnvironmentObject private var model: AppModel
    @CloseCard private var dismiss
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
                    Text("Pick every exercise that is really \(name). Their sessions join this chart under this name. Your log stays as you wrote it, and you can separate them any time.")
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                    if !members.isEmpty { groupedTile.transition(Theme.unfold) }
                    searchField
                    candidateTile
                }
                .padding(.horizontal, Theme.margin)
                .padding(.bottom, 100)
                .animation(reduceMotion ? nil : Theme.snappy, value: query)
            }
            .scrollDismissesKeyboard(.immediately)
        }
        .safeAreaInset(edge: .bottom) {
            if !picked.isEmpty {
                Button(picked.count == 1 ? "Combine 1 into \(name)" : "Combine \(picked.count) into \(name)",
                       systemImage: "arrow.triangle.merge") {
                    // Every pick, also ones a search has since hidden.
                    let children = picked.sorted()
                    guard !children.isEmpty else { return }
                    model.groupExercises(primary: name, others: children)
                    Haptics.success()
                    dismiss()
                }
                .contentTransition(.numericText())
                .buttonStyle(.primary)
                .padding(.horizontal, Theme.margin)
                .padding(.bottom, 8)
                .transition(Theme.rise)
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
                Text("Combine into").font(.subheadline.weight(.semibold))
                Text(name).font(.headline).multilineTextAlignment(.center).lineLimit(4).minimumScaleFactor(0.8)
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
                    VStack(spacing: 0) {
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
                    .transition(Theme.unfold)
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
                    .buttonStyle(.press)
                    .accessibilityLabel("Clear search")
                    .transition(Theme.transition(.scale))
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: Theme.tap)
        .glassEffect(.regular, in: Capsule())
    }

    @ViewBuilder
    private var candidateTile: some View {
        let list = candidates
        VStack(spacing: 0) {
            if list.isEmpty {
                Text("No other exercises match")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
                    .slidesOver(fill: Theme.tile)
            }
            ForEach(Array(list.enumerated()), id: \.element.key) { i, ex in
                VStack(spacing: 0) {
                    if i > 0 { Divider().padding(.leading, 18) }
                    let on = picked.contains(ex.name)
                    Button {
                        withAnimation(reduceMotion ? nil : Theme.snappy) {
                            if on { picked.remove(ex.name) } else { picked.insert(ex.name) }
                        }
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(ex.name).font(.body.weight(.semibold)).multilineTextAlignment(.leading).lineLimit(4).minimumScaleFactor(0.8)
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
                .slidesOver(fill: Theme.tile)
            }
        }
        .background(Theme.tile)
        .clipShape(Theme.squircle)
        .sensoryFeedback(.selection, trigger: picked)
    }
}
