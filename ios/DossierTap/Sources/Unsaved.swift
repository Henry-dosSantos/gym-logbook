import DossierCore
import DossierStore
import SwiftUI
import UIKit

/// What is being filled in and not saved yet, for when iOS closes the app behind another one (Henry, 2026-12-28). Each card
/// hands over what stands on it as the app is left, and takes it away as it closes, saved or not. Opened again, the app
/// goes back to the card, and it stands as it did. Nothing here saves or logs anything: only the card's own buttons do.
@MainActor enum Unsaved {
    enum Slot: String {
        /// A past day being filled in, and Edit workout (with the log as it was when that opened, for its X).
        case pastDay, editWorkout, editOriginal
        /// A set being changed, and any other card over the workout.
        case set, card
        case goal, cardio, hold
        /// A number typed over the cardio card.
        case number
    }

    /// Filled in over more than a day; anything else is only wanted on the day it was typed.
    private static let lasting: Set<String> = [Slot.pastDay.rawValue]
    private static let file = "unsaved"
    private static let store = try? TextStore.applicationSupport()
    private static var loaded: UnsavedBook?

    private static var book: UnsavedBook {
        get {
            if let loaded { return loaded }
            // Not before the iPhone's first unlock, when nothing can be read: what is there would be written over.
            guard let store, !store.isLocked(file) else { return UnsavedBook() }
            var read = store.loadJSON(file, as: UnsavedBook.self).value ?? UnsavedBook()
            // Until 4 am the day before still counts, as for a workout.
            read.clear(before: UnsavedBook.cutoff(at: Date()), lasting: lasting)
            loaded = read
            return read
        }
        set {
            guard loaded != nil, let store else { return }
            loaded = newValue
            // A few hundred bytes, and only as the app is left or a card closes. Failed, there is just nothing to come back to.
            if newValue.isEmpty {
                try? FileManager.default.removeItem(at: store.url(for: file, ext: "json"))
            } else {
                try? store.saveJSON(file, newValue)
            }
        }
    }

    /// The walkthrough's cards are not the user's own.
    private static var isOff: Bool { Walkthrough.shared.sample != nil }

    static func has(_ slot: Slot) -> Bool { has(slot.rawValue) }
    static func value<Value: Decodable>(_ slot: Slot, as type: Value.Type = Value.self) -> Value? { value(slot.rawValue) }
    static func keep<Value: Encodable>(_ slot: Slot, _ value: Value?) { keep(slot.rawValue, value) }
    static func drop(_ slot: Slot) { keep(slot.rawValue, String?.none) }

    static func has(_ slot: String) -> Bool { !isOff && book.has(slot) }

    static func value<Value: Decodable>(_ slot: String, as type: Value.Type = Value.self) -> Value? {
        has(slot) ? book.value(slot) : nil
    }

    /// Nil: nothing on it that isn't saved.
    static func keep<Value: Encodable>(_ slot: String, _ value: Value?) {
        guard !isOff else { return }
        var next = book
        if value.map({ next.keep(slot, $0, on: DayDate(Date())) }) ?? next.drop(slot) { book = next }
    }

    /// Something is typed on a card that stands over the workout.
    static var isOverWorkout: Bool {
        has(.card) || has(prompt("Rename workout")) || has(prompt("Add another workout today")) || value(prompt("Rename exercise"), as: KeptName.self)?.about != nil  // not the exercise list's own
            || value(.set, as: KeptSet.self)?.spot.host == .workout || value(.cardio, as: KeptCardio.self)?.host == .workout
    }

    /// The slot of a card that asks for a name, by its title.
    static func prompt(_ title: String) -> String { "name." + title }

    /// A card stands still: another one can come up over it, or the page under it move.
    static func settled() async {
        await LaunchGate.opened()
        try? await Task.sleep(for: .milliseconds(450))
    }
}

/// Which set a card is changing, and what was typed on it.
struct KeptSet: Codable, Equatable {
    enum Host: String, Codable { case workout, pastDay, editWorkout }

    struct Spot: Codable, Equatable {
        let host: Host
        let name: String
        let index: Int
        var warmup = false
        var drop: Int?
        /// As the log or the plan has it.
        let set: SetInput
    }

    struct Typed: Codable, Equatable {
        var weight: String?
        var reps: String?
        var note: String?
        var rpe: Double?
        var changedRPE = false
        var band: Bool?
        var color: String?
        var thickness: String?
        var flipped = false
    }

    let spot: Spot
    let typed: Typed
}

/// What is typed on one of the cards over the workout, a name aside. `lift`: the exercise it is for, by key.
enum KeptCard: Codable, Equatable {
    case weight(lift: String, thenLogs: Bool, text: String)
    case reps(lift: String, timed: Bool, text: String)
    case band(lift: String, thenLogs: Bool, color: String?, thickness: String?)
    case note(String)
    case liftNote(name: String, text: String, next: Double?)
    case notDone(name: String, why: String)
    case oneRM(weight: String, reps: String)
}

/// The numbers of the cardio card, where it stood.
struct KeptCardio: Codable, Equatable {
    enum Host: Codable, Equatable {
        /// Log cardio, and the light cardio of a cooldown.
        case card
        /// A class, by the workout name it was opened with.
        case classLog(String)
        case pastDay, editWorkout, workout
    }

    struct Numbers: Codable, Equatable {
        var minutes, incline, distance, rowPace, resistance, cadence, startClock: Double
        var speed, pace: Double?
        var touched: [String]
        var reach: [String: Double]
        var classType, level: String
    }

    let host: Host
    /// On the Workout tab: which workout.
    var session: String?
    let name: String
    let numbers: Numbers
}

/// A name typed on a card that asks for one. `about`: what it is for, where several have the same card.
struct KeptName: Codable, Equatable {
    var about: String?
    let text: String
}

struct KeptHold: Codable, Equatable {
    let name: String
    let seconds: Double
    let sets: Int
}

/// A number typed over the cardio card: which one (`about`), and the text.
struct KeptNumber: Codable, Equatable {
    let about: String
    let text: String
}

/// Edit workout as it stood. The changes made there are in the log already; what goes is its X and a name half typed.
struct KeptEdit: Codable {
    let entry: Int
    let date: DayDate
    let opened: Date
    let marks: AppModel.WorkoutMarks?
    let moved: Bool
    /// The workout's name while it is being typed.
    let name: String?
    /// The log as it was left. Changed since, by the Watch say, X could take that out with it: then it stays closed.
    let log: UInt64

    static func mark(_ log: String) -> UInt64 {
        // A class's heart rate can come in at any time, and is no change of the user's.
        CardioEntry.withoutHeartRate(log).utf8.reduce(14_695_981_039_346_656_037) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
    }

    /// The one that was open when iOS closed the app, while its workout is still where it was.
    @MainActor static func before(_ model: AppModel) -> KeptEdit? {
        guard let kept = Unsaved.value(.editWorkout, as: KeptEdit.self), Unsaved.has(.editOriginal), !model.isStaged,
              model.history.first(where: { $0.entry == kept.entry })?.date == kept.date, mark(model.text) == kept.log else { return nil }
        return kept
    }
}

/// The goal card. `key`: the exercise.
struct KeptGoal: Codable, Equatable {
    let key, name: String
    var weight: Double
    var reps, most: Int
    var repsOf: RepsOf?
    var mode: GoalMode
    var date: Date
}

private struct ComesBack: ViewModifier {
    @Environment(AppRoute.self) private var route
    let tab: AppTab
    let work: () -> Void

    func body(content: Content) -> some View {
        content.task(id: route.tab == tab) {
            guard route.tab == tab else { return }
            await Unsaved.settled()
            guard !Task.isCancelled, route.tab == tab, !CardStack.isUp else { return }
            work()
        }
    }
}

private struct KeepsUnsaved<Value: Encodable>: ViewModifier {
    let slot: String
    let value: () -> Value?
    let stays: Bool

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
                Unsaved.keep(slot, value())
            }
            .onDisappear {
                // Closed by hand. Torn down behind another app, it is still wanted.
                guard !stays, UIApplication.shared.applicationState != .background else { return }
                Unsaved.keep(slot, Value?.none)
            }
    }
}

/// For a card the workout shares with other screens, which don't keep it.
struct KeepsCard: ViewModifier {
    let isOn: Bool
    let kept: KeptCard?
    @ViewBuilder func body(content: Content) -> some View {
        if isOn { content.keepsUnsaved(.card, kept) } else { content }
    }
}

struct KeepsSet: ViewModifier {
    let isOn: Bool
    let kept: KeptSet?
    @ViewBuilder func body(content: Content) -> some View {
        if isOn { content.keepsUnsaved(.set, kept) } else { content }
    }
}

extension View {
    /// Opens what was open on this tab when iOS closed the app, each time the tab stands still with no card over it.
    func comesBack(on tab: AppTab, _ work: @escaping () -> Void) -> some View { modifier(ComesBack(tab: tab, work: work)) }

    /// Keeps what stands on this card in case iOS closes the app; nil while there is nothing to lose. It is let go of as the
    /// card closes, saved or not. `stays`: part of a page, which also goes when another tab is picked.
    func keepsUnsaved<Value: Encodable>(_ slot: Unsaved.Slot, stays: Bool = false,
                                        _ value: @escaping @autoclosure () -> Value?) -> some View {
        modifier(KeepsUnsaved(slot: slot.rawValue, value: value, stays: stays))
    }

    func keepsUnsaved<Value: Encodable>(_ slot: String, _ value: @escaping @autoclosure () -> Value?) -> some View {
        modifier(KeepsUnsaved(slot: slot, value: value, stays: false))
    }
}
