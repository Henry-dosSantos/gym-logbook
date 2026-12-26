import DossierCore
import SwiftUI

/// Adds the notes shared into Dossier (`SharedNote`) to the log.
@MainActor enum NoteInbox {
    private static var busy = false

    /// Called each time the app comes to the front. Never into a workout under way, whose exercise on screen would
    /// change under the user's hands: such a note, and one that cannot be saved, stays for the next time.
    static func takeIn(_ model: AppModel) {
        guard !busy, isReady(model), !SharedNote.waiting().isEmpty else { return }
        busy = true
        Task {
            defer { busy = false }
            await LaunchGate.calm()
            guard isReady(model) else { return }
            var latest: DayDate?
            for (file, note) in SharedNote.waiting() {
                let reading = note.read(storeIn: model.prefs.logUnit)
                do {
                    if reading.hasWorkout {
                        try model.addShared(reading.log)
                        latest = reading.days(note.shared).last?.day ?? latest
                    }
                    try FileManager.default.removeItem(at: file)
                } catch {
                    StorageProblem.saveFailed("the note you shared", error)
                    break
                }
            }
            // History opens on it: it is there, with every set, to look at or change.
            if let latest, !CardStack.isUp { model.route.openDay(latest) }
        }
    }

    private static func isReady(_ model: AppModel) -> Bool {
        !model.isSample && Walkthrough.shared.sample == nil && model.prefs.setupDone && !model.hasUnreadFiles
            && !model.sessionActive && !model.isStaged
    }
}
