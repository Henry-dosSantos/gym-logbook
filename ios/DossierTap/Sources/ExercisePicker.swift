import DossierCore
import SwiftUI

/// Pick the exercise: what usually comes next first, then everything else. Typing is only for a new exercise.
struct ExercisePicker: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    private var query: String { search.trimmingCharacters(in: .whitespaces).lowercased() }

    private var suggested: [String] {
        query.isEmpty ? model.next : model.next.filter { $0.lowercased().contains(query) }
    }

    /// Apartment mode: exercises done in apartment sessions, minus what is already under Up next.
    private var atApartment: [String] {
        guard model.apartment else { return [] }
        let shown = Set(suggested)
        return model.apartmentNames.filter { !shown.contains($0) && (query.isEmpty || $0.lowercased().contains(query)) }
    }

    private var rest: [String] {
        let shown = Set(suggested + atApartment)
        return model.allNames.filter { !shown.contains($0) && (query.isEmpty || $0.lowercased().contains(query)) }
    }

    private var newName: String? {
        let name = cleanExerciseName(search)
        guard !name.isEmpty else { return nil }
        let all = (model.allNames + model.next).map { $0.lowercased() }
        return all.contains(name.lowercased()) ? nil : name
    }

    var body: some View {
        NavigationStack {
            List {
                if let newName {
                    Section {
                        row(newName, icon: "plus")
                    }
                }
                if !suggested.isEmpty {
                    Section("Up next") {
                        ForEach(suggested, id: \.self) { row($0) }
                    }
                }
                if !atApartment.isEmpty {
                    Section("At the apartment") {
                        ForEach(atApartment, id: \.self) { row($0) }
                    }
                }
                if !rest.isEmpty {
                    Section("All exercises") {
                        ForEach(rest, id: \.self) { row($0) }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Find or add")
            .navigationTitle("Exercise")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
            }
            .overlay {
                if suggested.isEmpty && atApartment.isEmpty && rest.isEmpty && newName == nil {
                    ContentUnavailableView("No exercises yet", systemImage: "dumbbell",
                                           description: Text("Type a name above to add one."))
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationSizing(.form)
    }

    @ViewBuilder
    private func row(_ name: String, icon: String? = nil) -> some View {
        let gone = model.apartment && model.unavailable.contains(model.key(name))
        rowButton(name, icon: gone ? "slash.circle" : icon)
            .swipeActions(edge: .trailing) {
                if model.apartment && icon == nil {
                    Button(gone ? "Available" : "Not here") {
                        withAnimation(Theme.spring) { model.setUnavailable(name, !gone) }
                    }
                    .tint(Theme.tile)
                }
            }
    }

    private func rowButton(_ name: String, icon: String?) -> some View {
        Button {
            withAnimation(Theme.spring) { model.select(name) }
            dismiss()
        } label: {
            HStack {
                if let icon {
                    Image(systemName: icon).fontWeight(.semibold)
                }
                Text(name)
                    .font(.body.weight(.medium))
                Spacer()
                if name == model.current {
                    Image(systemName: "checkmark").fontWeight(.semibold)
                }
            }
            .foregroundStyle(Theme.text)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
    }
}
