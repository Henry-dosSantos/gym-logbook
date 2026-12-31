import DossierCore
import SwiftUI

/// Settings > Places: every place once, with all that can be done with it. Holding (or tapping) one opens its options:
/// rename it, pick its icon, save or forget where it is, take it off the list. The gym always stays. Taking one off changes nothing in
/// the log; a rename says how many workouts it renames first.
struct PlacesList: View {
    @EnvironmentObject private var model: AppModel
    @State private var adding = false
    @State private var newName = ""
    @State private var renaming: Place?
    /// The place whose icon is being picked.
    @State private var dressing: Place?
    /// The place whose options are open.
    @State private var chosen: Place?
    @State private var menuSources = MenuSources()
    /// A place that has a spot already, asked about before the spot moves or is forgotten: it can only be saved again there.
    @State private var moving: Place?
    @State private var losing: Losing?
    /// The place whose button was tapped last: what went wrong is said there.
    @State private var asked: Place?
    /// A renamed place keeps the row it had: its new key -> the id of that row.
    @State private var rowIDs: [String: String] = [:]
    private var finder: PlaceFinder { .shared }

    /// A place on the list, one taken off it, or the title between the two. All in one list, so a row glides from one
    /// part to the other.
    private struct Row: Identifiable {
        let id: String
        var place: Place?
        var listed = true
    }

    private struct Losing: Identifiable {
        let place: Place
        let removes: Bool
        var id: String { place.key }
    }

    private func rowID(_ place: Place) -> String { rowIDs[place.key] ?? place.key }

    /// Where a place is only matters while the place switches by itself, and can't be saved without the permission.
    private var savesSpots: Bool { finder.isOn && !finder.isDenied }

    var body: some View {
        let removed = model.prefs.placeList.removable(logged: model.loggedPlaces).filter { !model.places.contains($0) }
        let rows = model.places.map { Row(id: rowID($0), place: $0) }
            + (removed.isEmpty ? [] : [Row(id: "removed title")])
            + removed.map { Row(id: rowID($0), place: $0, listed: false) }
        VStack(alignment: .leading, spacing: 8) {
            PlaceSwitchCard().padding(.bottom, 12)
            ForEach(rows) { row in
                if let place = row.place {
                    placeRow(place, listed: row.listed).transition(Self.aside)
                } else {
                    Text("Removed").font(.headline).padding(.horizontal, Theme.inset).padding(.top, 12)
                        .accessibilityAddTraits(.isHeader)
                        .transition(Self.aside)
                }
            }
            Button("Add a place", systemImage: "plus") { adding = true }
                .buttonStyle(.primary)
                .padding(.top, 8)
            SettingBlurb("Hold a place to rename it, change its icon, remove it or change anything else about it.")
                .padding(.horizontal, Theme.inset)
                .padding(.top, 8)
            SettingBlurb("Choose a place with the button beside the workout’s name. One you choose yourself stays for the day. Barbell and dumbbell sets near the same weight count everywhere, the rest stay separate. Removing a place keeps its workouts as they are.")
                .padding(.horizontal, Theme.inset)
        }
        .animation(Theme.spring, value: finder.trouble)
        .animation(Theme.spring, value: finder.isDenied)
        .animation(Theme.spring, value: finder.finding)
        .optionsMenu(item: $chosen, sources: menuSources) { options($0) }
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
        .cardCover(item: $dressing, tall: true) { PlaceIconCard(place: $0).environmentObject(model) }
        .cardCover(item: $moving) { place in
            ClosesCard { dismiss in
                ConfirmCard(title: "Move \(place.title) to where you are now?", confirmTitle: "I\u{2019}m here now",
                            confirm: { dismiss { save(place) } }, cancel: { dismiss() })
            }
        }
        .cardCover(item: $losing) { ask in
            ClosesCard { dismiss in
                ConfirmCard(title: ask.removes ? "Remove \(ask.place.title)?" : "Forget where \(ask.place.title) is?",
                            message: (ask.removes ? "Where it is will be forgotten too. " : "") + "To save the spot again, you have to be there.",
                            confirmTitle: ask.removes ? "Remove" : "Forget", confirm: {
                    dismiss {
                        if ask.removes { remove(ask.place) } else { withAnimation(Theme.spring) { finder.forget(ask.place) } }
                    }
                }, cancel: { dismiss() })
            }
        }
    }

    /// Rows come from the side and leave by it, whole, like those of Your workouts.
    private static var aside: AnyTransition { Theme.transition(.offset(x: -900).animation(.smooth(duration: 0.32))) }

    // MARK: A place

    private func placeRow(_ place: Place, listed: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            // A long name, or large text, takes the line for itself.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    nameButton(place, listed: listed, oneLine: true)
                    button(place, listed: listed)
                }
                VStack(alignment: .leading, spacing: 8) {
                    nameButton(place, listed: listed, oneLine: false)
                    button(place, listed: listed)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if listed, savesSpots { notes(place) }
        }
        .padding(.horizontal, Theme.inset)
        .padding(.vertical, 8)
        .frame(minHeight: 64)
        .lightsRows(in: Theme.squircle)
        .background(Theme.tile, in: Theme.squircle)
        .contentShape(Theme.squircle)
        .holdForOptions { chosen = place }
        .menuSource(place.id, in: menuSources)
    }

    /// The icon, the name and whether its spot is saved. A tap opens the same options as holding the row.
    private func nameButton(_ place: Place, listed: Bool, oneLine: Bool) -> some View {
        Button {
            guard !HoldGate.justHeld else { return }
            chosen = place
        } label: {
            HStack(spacing: Theme.group) {
                FittedSymbol(name: model.symbol(place), size: 32).font(.body.weight(.semibold))
                    .contentTransition(.symbolEffect(.replace))
                    // Kept to its room: grown with the text, it touched the name.
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(place.title).font(.body.weight(.semibold))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: oneLine, vertical: true)
                        .rolls(place.title)
                    if listed, savesSpots {
                        let state = finder.finding == place ? "Finding you" : finder.isSet(place) ? "Set" : "Not set"
                        Text(state).font(.footnote).foregroundStyle(Theme.mid).rolls(state).transition(Theme.unfold)
                    }
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(Theme.text)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.row)
        .accessibilityHint("Opens what you can change about this place.")
    }

    @ViewBuilder private func button(_ place: Place, listed: Bool) -> some View {
        if !listed {
            Button("Put back") {
                guard !HoldGate.justHeld else { return }
                putBack(place)
            }
            .buttonStyle(.glassCapsule).felt()
            .fixedSize()
            .accessibilityLabel("Put \(place.title) back")
            .transition(Theme.grow(.trailing))
        } else if savesSpots {
            let title = finder.isSet(place) ? "Change" : "I\u{2019}m here now"
            Button {
                guard !HoldGate.justHeld else { return }
                hereNow(place)
            } label: {
                Text(title).rolls(title, alignment: .center)
            }
            .buttonStyle(.glassCapsule).felt()
            .fixedSize()
            .disabled(finder.finding != nil)
            .accessibilityLabel(finder.isSet(place) ? "Change where \(place.title) is" : "I\u{2019}m at \(place.title) now")
            .transition(Theme.grow(.trailing))
        }
    }

    /// What is wrong with the place's spot, or went wrong saving it.
    @ViewBuilder private func notes(_ place: Place) -> some View {
        if let twin = finder.twin(of: place, in: model.places) {
            Text("\(twin.title) is saved at the same spot, so Dossier can\u{2019}t tell the two apart.")
                .font(.footnote.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .transition(Theme.unfold)
        }
        if asked == place, let trouble = finder.trouble, trouble != .denied {
            VStack(alignment: .leading, spacing: 8) {
                Text(trouble == .rough
                     ? "Precise Location is off for Dossier, and the rough one covers miles. Turn it on in iPhone Settings."
                     : "The iPhone couldn\u{2019}t say where you are. Try again, outside or near a window.")
                    .font(.footnote.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                if trouble == .rough { PhoneSettingsButton() }
            }
            .transition(Theme.unfold)
        }
    }

    private func options(_ place: Place) -> OptionsMenu {
        guard model.places.contains(place) else {
            return OptionsMenu(title: place.title, options: [
                MenuOption(title: "Put back", systemImage: "plus") { putBack(place) },
            ])
        }
        // Its spot is about to be saved under this name.
        guard finder.finding != place else {
            return OptionsMenu(title: place.title, message: "Finding where you are. Try again in a moment.", options: [])
        }
        // The workout under way keeps its place on the list until it is over.
        let training = model.today.started && place == model.place
        var list: [MenuOption] = []
        if savesSpots, finder.finding == nil {
            list.append(MenuOption(title: "I\u{2019}m here now", systemImage: "location") { hereNow(place) })
        }
        if place != .gym { list.append(MenuOption(title: "Rename", systemImage: "pencil") { renaming = place }) }
        list.append(MenuOption(title: "Change icon", systemImage: "square.grid.2x2") { dressing = place })
        if finder.isSet(place) {
            list.append(MenuOption(title: "Forget where it is", systemImage: "location.slash") {
                losing = Losing(place: place, removes: false)
            })
        }
        if place != .gym, !training {
            list.append(MenuOption(title: "Remove", systemImage: "minus.circle", destructive: true) {
                if finder.isSet(place) { losing = Losing(place: place, removes: true) } else { remove(place) }
            })
        }
        return OptionsMenu(title: place.title,
                           message: place == .gym ? "The gym keeps its name and always stays on the list."
                               : training ? "You\u{2019}re training here. It can be removed after this workout." : nil,
                           options: list)
    }

    // MARK: Changes

    /// Saves where the phone is as this place's spot; asks first when that moves one.
    private func hereNow(_ place: Place) {
        asked = place
        if finder.isSet(place) { moving = place } else { save(place) }
    }

    private func save(_ place: Place) { Task { await finder.set(place) } }

    private func putBack(_ place: Place) { withAnimation(Theme.spring) { model.addPlace(place) } }

    /// Its spot goes with it: nothing is kept about where a place is once it is off the list.
    private func remove(_ place: Place) {
        withAnimation(Theme.spring) {
            model.removePlace(place)
            finder.forget(place)
        }
    }

    private func rename(_ place: Place, to new: Place) {
        rowIDs[new.key] = rowID(place)
        finder.rename(place, to: new)
        withAnimation(Theme.spring) { model.renamePlace(place, to: new) }
    }
}

/// Every icon a place can have, with a search. A tap takes it and closes the card; the row behind changes once it is gone.
/// Icons are drawn in the app's own colours, like everywhere else: there is no colour to pick.
private struct PlaceIconCard: View {
    let place: Place
    @EnvironmentObject private var model: AppModel
    @CloseCard private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var search = ""

    var body: some View {
        let icons = PlaceIcon.matching(search), current = model.symbol(place)
        VStack(spacing: 0) {
            VStack(spacing: Theme.group) {
                CardBar(title: place.title, over: "Icon for", close: { dismiss() })
                searchField
            }
            .padding(.horizontal, Theme.margin)
            .padding(.top, 16)
            .padding(.bottom, 4)
            ScrollView {
                VStack(spacing: 0) {
                    if icons.isEmpty {
                        NothingHere.search(search, words: "Try a simpler word, like pool or tree.")
                            .transition(Theme.unfold)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 48, maximum: 72), spacing: 8)], spacing: 12) {
                        ForEach(icons) { icon in
                            cell(icon, on: icon.symbol == current).transition(Theme.grow())
                        }
                    }
                }
                .padding(.horizontal, Theme.margin)
                .padding(.top, Theme.group)
                .padding(.bottom, 40)
                .animation(reduceMotion ? nil : Theme.snappy, value: icons.map(\.symbol))
            }
            .softEdges()
            .scrollDismissesKeyboard(.immediately)
        }
        .background(Theme.background)
    }

    private func cell(_ icon: PlaceIcon, on: Bool) -> some View {
        Button {
            Haptics.lightTap()
            dismiss { withAnimation(Theme.spring) { model.setSymbol(icon.symbol, of: place) } }
        } label: {
            FittedSymbol(name: icon.symbol, size: 28)
                .font(.body.weight(.semibold))
                // Kept to its circle.
                .dynamicTypeSize(...DynamicTypeSize.large)
                .foregroundStyle(on ? Theme.onText : Theme.text)
                .frame(width: 48, height: 48)
                .background(on ? Theme.text : Theme.tile, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.press)
        .accessibilityLabel(icon.name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").font(.body.weight(.semibold))
            TextField("Search icons", text: $search)
                .font(.body.weight(.semibold))
                .searchTyping()
            if !search.isEmpty {
                ClearButton(text: $search)
            }
        }
        .animation(reduceMotion ? nil : Theme.snappy, value: search.isEmpty)
        .padding(.leading, 16)
        .padding(.trailing, 12)
        .frame(minHeight: 48)
        .background(Theme.tile, in: Capsule())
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
                   message: taken.map { "You already have \($0). Choose another name." }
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
