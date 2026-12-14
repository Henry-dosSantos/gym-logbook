import DossierCore
import SwiftUI

/// Add or pick the exercise, on its own screen. Adding is the main thing: a name field at the top, focused when the
/// screen opens, with Add beside it, and a gentle "Did you mean" under it when a new name looks like a typo of one
/// you have. Under that, the same text filters your exercises (up next first) or a catalogue of common ones.
/// Long-press one of yours to rename it; the exercise on screen has its own Rename. A name from the catalogue or
/// typed by hand that matches one of yours (case and spacing aside) is logged under yours.
struct ExercisePicker: View {
    /// When set (planning a day on the calendar), a pick goes here instead of onto the workout screen.
    var onPick: ((String) -> Void)? = nil
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var tab: Tab = .yours
    @State private var renamingFrom: String?
    @State private var renameText = ""
    @FocusState private var searching: Bool

    private enum Tab { case yours, catalogue }

    private var query: String { search.trimmingCharacters(in: .whitespaces).lowercased() }
    private func matches(_ name: String) -> Bool { query.isEmpty || name.lowercased().contains(query) }

    private var suggested: [String] { model.next.filter(matches) }

    /// Apartment mode: exercises done in apartment sessions, minus what is already under Up next.
    private var atApartment: [String] {
        guard model.apartment else { return [] }
        let shown = Set(suggested.map { model.key($0) })
        return model.apartmentNames.filter { !shown.contains(model.key($0)) && matches($0) }
    }

    private var rest: [String] {
        let shown = Set((suggested + atApartment).map { model.key($0) })
        return model.allNames.filter { !shown.contains(model.key($0)) && matches($0) }
    }

    /// Every name you have, for "Did you mean" and to fold catalogue names into yours.
    private var yourNames: [String] { model.next + model.allNames }

    private var catalogue: [String] { exerciseCatalogue.filter(matches) }

    /// The typed name when it is new: not one of yours, not in the catalogue.
    private var newName: String? {
        let name = cleanExerciseName(search)
        guard !name.isEmpty else { return nil }
        let k = model.key(name)
        let known = yourNames + exerciseCatalogue
        return known.contains(where: { model.key($0) == k }) ? nil : name
    }

    /// A close name for a new one, yours before the catalogue's. Offered, never forced.
    private var didYouMean: String? {
        guard let newName else { return nil }
        return closeMatch(newName, among: yourNames + exerciseCatalogue)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Theme.section) {
                    if onPick == nil, let current = model.current, query.isEmpty {
                        currentCard(current)
                    }
                    if let didYouMean {
                        row(didYouMean, icon: "sparkles", prefix: "Did you mean ")
                    }
                    switch tab {
                    case .yours: yours
                    case .catalogue: catalogueList
                    }
                }
                .padding(.horizontal, Theme.margin)
                .padding(.top, Theme.group)
                .padding(.bottom, Theme.section)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(Theme.background)
        .onAppear { searching = true }
        .alert("Rename exercise", isPresented: Binding(
            get: { renamingFrom != nil },
            set: { if !$0 { renamingFrom = nil } }
        )) {
            TextField("Name", text: $renameText)
            Button("Save") {
                if let from = renamingFrom {
                    withAnimation(Theme.spring) { model.renameExercise(from, to: renameText) }
                }
                renamingFrom = nil
            }
            Button("Cancel", role: .cancel) { renamingFrom = nil }
        } message: {
            Text("Every set logged under this name moves with it. Using the name of another exercise joins the two.")
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(spacing: Theme.group) {
            HStack {
                Text("Exercise")
                    .font(.largeTitle.bold())
                    .fontDesign(.rounded)
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(GlassCircleStyle())
                .accessibilityLabel("Close")
            }
            searchField
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    tabButton("Yours", .yours)
                    tabButton("Catalogue", .catalogue)
                }
            }
        }
        .padding(.horizontal, Theme.margin)
        .padding(.top, Theme.group)
        .padding(.bottom, 4)
    }

    /// The name field and Add: the main action. Add takes the typed name as it is; a name you already have (case
    /// and spacing aside) goes to that exercise instead of making a second one.
    private var searchField: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "plus")
                    .fontWeight(.bold)
                    .accessibilityHidden(true)
                TextField("New exercise", text: $search)
                    .focused($searching)
                    .textInputAutocapitalization(.sentences)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .onSubmit(add)
                if !search.isEmpty {
                    Button {
                        search = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear")
                }
            }
            .font(.title3.weight(.semibold))
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 14)
            .frame(minHeight: Theme.actionHeight)
            .background(Theme.tile, in: Theme.squircleSmall)

            // Only there once there is a name to add, so it never shows greyed out.
            if !cleanExerciseName(search).isEmpty {
                Button("Add", action: add)
                    .buttonStyle(PrimaryButtonStyle(fullWidth: false))
                    .accessibilityLabel(newName.map { "Add \($0)" } ?? "Add exercise")
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(Theme.snappy, value: cleanExerciseName(search).isEmpty)
    }

    private func add() {
        let name = cleanExerciseName(search)
        if !name.isEmpty { choose(name) }
    }

    private func tabButton(_ title: String, _ value: Tab) -> some View {
        let selected = tab == value
        return Button {
            withAnimation(Theme.snappy) { tab = value }
        } label: {
            Text(title)
                .font(.headline)
                .fontDesign(.rounded)
                .foregroundStyle(selected ? Color.black : Theme.text)
                .frame(maxWidth: .infinity, minHeight: Theme.tap)
                .contentShape(Capsule())
                .glassEffect(.choice(selected: selected), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Sections

    private func currentCard(_ name: String) -> some View {
        HStack(spacing: Theme.group) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Now")
                    .font(.footnote.weight(.bold))
                    .textCase(.uppercase)
                Text(name)
                    .font(.title3.weight(.semibold))
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            Button {
                startRename(name)
            } label: {
                Label("Rename", systemImage: "pencil")
            }
            .buttonStyle(.glassCapsule)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.tile, in: Theme.squircle)
    }

    @ViewBuilder
    private var yours: some View {
        if suggested.isEmpty && atApartment.isEmpty && rest.isEmpty {
            if newName == nil {
                Text(query.isEmpty ? "No exercises yet. Type a name above and tap Add."
                                   : "None of yours match. Tap Add to make it.")
                    .font(.body)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            section("Up next", suggested)
            section("At the apartment", atApartment)
            section("All exercises", rest)
        }
    }

    @ViewBuilder
    private var catalogueList: some View {
        if catalogue.isEmpty {
            Text("Nothing in the catalogue matches.")
                .font(.body)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            let mine = Set(yourNames.map { model.key($0) })
            VStack(spacing: 8) {
                ForEach(catalogue, id: \.self) { name in
                    // Already yours: shows your spelling, logs under it.
                    let yoursToo = mine.contains(model.key(name))
                    row(yoursToo ? model.canonicalName(name) : name, icon: nil, owned: yoursToo)
                }
            }
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ names: [String]) -> some View {
        if !names.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.headline)
                ForEach(names, id: \.self) { name in
                    row(name, icon: unavailable(name) ? "slash.circle" : nil, owned: true)
                }
            }
        }
    }

    private func unavailable(_ name: String) -> Bool {
        model.apartment && model.unavailable.contains(model.key(name))
    }

    // MARK: Rows

    private func row(_ name: String, icon: String?, prefix: String = "", owned: Bool = false) -> some View {
        Button {
            choose(name)
        } label: {
            HStack(spacing: Theme.group) {
                if let icon {
                    Image(systemName: icon).fontWeight(.semibold)
                }
                Text("\(prefix)\(Text(name).fontWeight(.semibold))")
                    .font(.body)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                if onPick == nil, let current = model.current, model.key(current) == model.key(name) {
                    Image(systemName: "checkmark").fontWeight(.semibold)
                }
            }
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .background(Theme.tile, in: Theme.squircleSmall)
            .contentShape(Theme.squircleSmall)
        }
        .buttonStyle(.fluid)
        .contextMenu {
            if owned {
                Button("Rename", systemImage: "pencil") { startRename(name) }
                if model.apartment {
                    let gone = unavailable(name)
                    Button(gone ? "Available here" : "Not available here",
                           systemImage: gone ? "checkmark.circle" : "slash.circle") {
                        withAnimation(Theme.spring) { model.setUnavailable(name, !gone) }
                    }
                }
            }
        }
    }

    private func startRename(_ name: String) {
        renameText = name
        renamingFrom = name
    }

    private func choose(_ name: String) {
        let pick = model.canonicalName(name)
        guard !pick.isEmpty else { return }
        if let onPick {
            onPick(pick)
        } else {
            withAnimation(Theme.spring) { model.select(pick) }
        }
        dismiss()
    }
}
