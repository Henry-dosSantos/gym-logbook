import Combine
import CoreSpotlight
import DossierCore
import Foundation

/// The exercises in the iPhone's own search: "Best 315 lb × 1 · Last 295 lb × 3, Dec 19". A tap opens the exercise's chart
/// (`AppRoute.openFound`). It stays on this iPhone, and holds no notes and no health data.
@MainActor
final class PhoneSearch {
    static let shared = PhoneSearch()

    private struct Item: Codable, Equatable {
        let name: String
        let words: String
    }

    private static let domain = "exercises"
    /// What the iPhone was last given, by exercise. Kept, so one that is gone since is taken out of the search.
    private static let savedKey = "phoneSearch.items"
    private var watching: AnyCancellable?
    /// The log and the settings the last round was made from.
    private var seen: String?
    private var work: Task<Void, Never>?

    func attach(_ model: AppModel) {
        guard watching == nil, !model.isSample, CSSearchableIndex.isIndexingAvailable() else { return }
        // Every logged set changes the log: once things have been quiet for a while is soon enough.
        watching = model.objectWillChange
            .debounce(for: .seconds(5), scheduler: DispatchQueue.main)
            .sink { [weak self, weak model] _ in
                guard let model else { return }
                self?.update(model)
            }
        LaunchGate.whenCalm {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self, weak model] in
                guard let model else { return }
                self?.update(model)
            }
        }
    }

    /// Reads the log away from the main thread and hands over what changed.
    func update(_ model: AppModel) {
        guard !model.hasUnreadFiles else { return }
        let doc = model.doc, settings = model.settings, now = model.now, log = model.prefs.logUnit
        // The app's own units, as the exercise is logged in, not the Progress switch's.
        let units = model.prefs.exerciseUnits, plain = model.prefs.units, hidden = model.hidden
        let state = [model.persistedText, log, plain, "\(units.sorted { $0.key < $1.key })", "\(hidden.sorted())",
                     "\(settings.aliases.sorted { $0.key < $1.key })", now.dayAndYear].joined(separator: "\n")
        guard state != seen else { return }
        seen = state
        let before = work
        // All of them once a launch: an iPhone set up from a backup has the app's settings and an empty search.
        let all = before == nil
        work = Task.detached(priority: .utility) {
            await before?.value
            var items: [String: Item] = [:]
            for fact in exerciseFacts(doc, settings, now) where !hidden.contains(fact.key) {
                let unit = units[fact.key] ?? plain
                items[fact.key] = Item(name: fact.name, words: Self.words(fact, WeightScale(from: log, to: unit), unit))
            }
            await Self.give(items, all: all)
        }
    }

    nonisolated private static func words(_ fact: ExerciseFact, _ scale: WeightScale, _ unit: String) -> String {
        func text(_ set: SetInput) -> String {
            let set = scale.set(set)
            return Format.weight(set, units: unit).map { "\($0) \u{00D7} \(set.countText)" } ?? set.repsPhrase
        }
        let day = fact.lastDate?.dayAndYear
        let last = fact.last.map { "Last \(text($0))" + (day.map { ", \($0)" } ?? "") } ?? day.map { "Last done \($0)" }
        return [fact.best.map { "Best \(text($0))" }, last].compactMap { $0 }.joined(separator: " \u{00B7} ")
    }

    nonisolated private static func give(_ items: [String: Item], all: Bool) async {
        let index = CSSearchableIndex.default()
        let defaults = UserDefaults.standard
        let old = defaults.data(forKey: savedKey).flatMap { try? JSONDecoder().decode([String: Item].self, from: $0) } ?? [:]
        guard all || items != old else { return }
        let gone = old.keys.filter { items[$0] == nil }
        let changed = items.filter { all || old[$0.key] != $0.value }.map { key, item in
            let look = CSSearchableItemAttributeSet(contentType: .content)
            look.title = item.name
            look.contentDescription = item.words
            look.keywords = ["exercise", "workout", "gym"]
            let found = CSSearchableItem(uniqueIdentifier: key, domainIdentifier: domain, attributeSet: look)
            // An exercise not done for a month would leave the search.
            found.expirationDate = .distantFuture
            return found
        }
        do {
            if !gone.isEmpty { try await index.deleteSearchableItems(withIdentifiers: gone) }
            if !changed.isEmpty { try await index.indexSearchableItems(changed) }
            defaults.set(try JSONEncoder().encode(items), forKey: savedKey)
        } catch {
            // Nothing is remembered as given: the next change, or the next launch, tries again.
        }
    }
}
