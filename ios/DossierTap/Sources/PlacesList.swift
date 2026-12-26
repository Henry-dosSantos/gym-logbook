import DossierCore
import SwiftUI

/// Settings > Places: add a place, rename it, take it off the list or put it back. The gym always stays. Taking one off
/// changes nothing in the log; a rename says how many workouts it renames first.
struct PlacesList: View {
    @EnvironmentObject private var model: AppModel
    @State private var adding = false
    @State private var newName = ""
    @State private var renaming: Place?
    /// A renamed place keeps the row it had: its new key -> the id of that row.
    @State private var rowIDs: [String: String] = [:]

    /// A place on the list, one taken off it, or the title between the two. All in one list, so a row glides from one
    /// part to the other.
    private struct Row: Identifiable {
        let id: String
        var place: Place?
        var listed = true
    }

    private func rowID(_ place: Place) -> String { rowIDs[place.key] ?? place.key }

    var body: some View {
        let removed = model.prefs.placeList.removable(logged: model.loggedPlaces).filter { !model.places.contains($0) }
        let rows = model.places.map { Row(id: rowID($0), place: $0) }
            + (removed.isEmpty ? [] : [Row(id: "removed title")])
            + removed.map { Row(id: rowID($0), place: $0, listed: false) }
        VStack(alignment: .leading, spacing: 8) {
            PlaceSwitchCard().padding(.bottom, 12)
            SettingBlurb("Pick one with the button beside the workout's name. Barbell and dumbbell sets near the same weight count everywhere, the rest stay separate. Taking a place off the list keeps its workouts as they are.")
                .padding(.horizontal, 4)
                .padding(.bottom, 4)
            ForEach(rows) { row in
                if let place = row.place {
                    placeRow(place, listed: row.listed).transition(Self.aside)
                } else {
                    Text("Removed").font(.headline).padding(.horizontal, 4).padding(.top, 12)
                        .accessibilityAddTraits(.isHeader)
                        .transition(Self.aside)
                }
            }
            Button("Add a place", systemImage: "plus") { adding = true }
                .buttonStyle(.primary)
                .padding(.top, 8)
        }
        .cardCover(isPresented: $adding) {
            ClosesCard { dismiss in
                PromptCard(title: "Add a place", placeholder: "Second gym, Work, Hotel\u{2026}", text: $newName,
                           actionTitle: "Add", limit: Place.longestName, action: {
                    let new = model.typedPlace(newName)?.place
                    dismiss { if let new { withAnimation(Theme.spring) { model.addPlace(new) } } }
                }, cancel: { dismiss() })
            }
        }
        .cardCover(item: $renaming) { place in
            ClosesCard { dismiss in
                RenamePlaceCard(place: place) { new in dismiss { if let new { rename(place, to: new) } } }
            }
        }
    }

    /// Rows come from the side and leave by it, whole, like those of Your workouts.
    private static var aside: AnyTransition { Theme.transition(.offset(x: -900).animation(.smooth(duration: 0.32))) }

    private func placeRow(_ place: Place, listed: Bool) -> some View {
        // The workout under way keeps its place on the list until it is over.
        let stays = place == .gym || (model.today.started && place == model.place)
        return HStack(spacing: 4) {
            Button {
                withAnimation(Theme.spring) { if listed { model.removePlace(place) } else { model.addPlace(place) } }
            } label: {
                Image(systemName: listed ? "minus" : "plus").contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(GlassCircleStyle(size: 36))
            .frame(width: Theme.tap, height: Theme.tap)
            .contentShape(Rectangle())
            .disabled(listed && stays)
            .opacity(listed && stays ? 0.3 : 1)
            .accessibilityLabel(listed ? "Remove \(place.title)" : "Put \(place.title) back")
            Button { renaming = place } label: {
                HStack(spacing: 8) {
                    Image(systemName: place.symbol).font(.body.weight(.semibold))
                        // Kept to its room: grown with the text, it touched the name and the minus.
                        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                        .frame(width: 32)
                    Text(place.title).font(.body.weight(.semibold))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .rolls(place.title, past: Theme.lines)
                    if listed, place != .gym {
                        Image(systemName: "pencil").font(.footnote.weight(.semibold)).transition(Theme.grow())
                    }
                    Spacer(minLength: 0)
                }
                .foregroundStyle(Theme.text)
                .padding(.vertical, 8)
                .frame(minHeight: 56)
                .contentShape(Rectangle())
            }
            .buttonStyle(.press)
            .disabled(!listed || place == .gym)
            .accessibilityLabel(listed && place != .gym ? "Rename \(place.title)" : place.title)
        }
        .padding(.horizontal, 6)
        .background(Theme.tile, in: Theme.squircleSmall)
    }

    private func rename(_ place: Place, to new: Place) {
        rowIDs[new.key] = rowID(place)
        PlaceFinder.shared.rename(place, to: new)
        withAnimation(Theme.spring) { model.renamePlace(place, to: new) }
    }
}

/// Asks for a place's new name. `done` gets nil for Cancel and for a name left as it was.
private struct RenamePlaceCard: View {
    let place: Place
    let done: (Place?) -> Void
    @EnvironmentObject private var model: AppModel
    @State private var text: String
    /// The name typed belongs to another place: said on the card, which stays open.
    @State private var taken: String?

    init(place: Place, done: @escaping (Place?) -> Void) {
        self.place = place
        self.done = done
        _text = State(initialValue: place.title)
    }

    var body: some View {
        let count = workoutCount(model.doc, at: place)
        PromptCard(title: "Rename \(place.title)",
                   message: taken.map { "You already have \($0). Pick another name." }
                       ?? (count == 0 ? nil : count == 1 ? "The workout you did there gets the new name."
                           : "The \(count) workouts you did there get the new name."),
                   placeholder: "Name", text: $text, actionTitle: "Rename",
                   // A longer name from a log can be changed without being cut.
                   limit: max(Place.longestName, place.title.count), action: {
            guard let new = model.typedPlace(text, renaming: place) else { return }
            if new.taken {
                withAnimation(Theme.snappy) { taken = new.place.title }
            } else {
                done(new.place.title == place.title ? nil : new.place)
            }
        }, cancel: { done(nil) })
    }
}
