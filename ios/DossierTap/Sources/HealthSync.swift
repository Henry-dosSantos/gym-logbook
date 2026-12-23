import DossierCore
import Foundation
import HealthKit
import SwiftUI

/// A finished workout, as AppModel hands it to Apple Health.
struct FinishedWorkout: Equatable {
    /// Stable per session ("2026-12/19#1"): finishing the same session again replaces its Health workout.
    let id: String
    let start: Date
    let end: Date
    /// The day name, such as "Push". Nil when the entry has none.
    let day: String?
    let setCount: Int
    /// Set when the session was cardio only: Health files it under that activity instead of strength training.
    let cardio: CardioActivity?
    let outdoor: Bool
}

/// Writes each finished workout to Apple Health and reads nothing. Off until turned on in Settings, which asks for
/// permission. The log is never touched: Health gets the kind of workout, its name, start, end and number of sets.
/// Settings > Apple Health says exactly this, so change its words with what is saved here.
///
/// Health workouts carry a sync identifier, so finishing, resuming and finishing again updates the one workout
/// instead of adding a second. Only workouts finished on this phone with a known start time are written: the log
/// has no clock times, so older workouts are not copied over.
@MainActor
final class HealthSync: ObservableObject {
    static let shared = HealthSync()

    /// The Settings switch. `@AppStorage` so it lives apart from the log file.
    static let enabledKey = "healthSync"

    enum Status: Equatable {
        case off
        case on
        /// The user said no (or later turned it off in the Health app).
        case denied
        /// No Health on this device (iPad without Health, or a restricted phone).
        case unavailable
    }

    @Published private(set) var status: Status = .off
    @Published private(set) var lastSaved: Date?
    @Published private(set) var lastError: String?

    private let store = HKHealthStore()
    private var attached = false

    var enabled: Bool { UserDefaults.standard.bool(forKey: Self.enabledKey) }

    /// Called from the root views' `.task`; safe to call more than once.
    func attach(_ model: AppModel) {
        guard !model.isSample else { return }
        refreshStatus()
        guard !attached else { return }
        attached = true
        model.onFinished = { [weak self] workout in
            guard let self, self.enabled else { return }
            Task { await self.save(workout) }
        }
    }

    /// The Settings switch. Turning it on asks for permission the first time.
    func setEnabled(_ on: Bool) async {
        guard on else {
            UserDefaults.standard.set(false, forKey: Self.enabledKey)
            refreshStatus()
            return
        }
        guard HKHealthStore.isHealthDataAvailable() else {
            status = .unavailable
            return
        }
        do {
            try await store.requestAuthorization(toShare: [HKObjectType.workoutType()], read: [])
        } catch {
            lastError = "Couldn’t ask for Health access."
        }
        UserDefaults.standard.set(true, forKey: Self.enabledKey)
        refreshStatus()
    }

    func refreshStatus() {
        guard HKHealthStore.isHealthDataAvailable() else { status = .unavailable; return }
        guard enabled else { status = .off; return }
        switch store.authorizationStatus(for: HKObjectType.workoutType()) {
        case .sharingAuthorized: status = .on
        case .sharingDenied: status = .denied
        default: status = .off
        }
    }

    private func save(_ workout: FinishedWorkout) async {
        refreshStatus()
        guard status == .on else { return }
        let config = HKWorkoutConfiguration()
        config.activityType = Self.activityType(workout.cardio)
        config.locationType = workout.outdoor ? .outdoor : .indoor
        let builder = HKWorkoutBuilder(healthStore: store, configuration: config, device: .local())
        var metadata: [String: Any] = [
            HKMetadataKeySyncIdentifier: "dossier.\(workout.id)",
            // Higher each time, so a later finish of the same session replaces the earlier one.
            HKMetadataKeySyncVersion: Int(Date().timeIntervalSince1970),
            HKMetadataKeyIndoorWorkout: !workout.outdoor,
        ]
        if let day = workout.day, !day.isEmpty { metadata["DossierDay"] = day }
        if workout.setCount > 0 { metadata["DossierSets"] = workout.setCount }
        do {
            try await builder.beginCollection(at: workout.start)
            try await builder.addMetadata(metadata)
            try await builder.endCollection(at: workout.end)
            _ = try await builder.finishWorkout()
            lastSaved = Date()
            lastError = nil
        } catch {
            builder.discardWorkout()
            lastError = "Last workout wasn’t saved to Health."
        }
    }

    private static func activityType(_ cardio: CardioActivity?) -> HKWorkoutActivityType {
        switch cardio {
        case nil: return .traditionalStrengthTraining
        case .walk: return .walking
        case .jog: return .running
        case .row: return .rowing
        case .cycling: return .cycling
        case .stairClimber: return .stairClimbing
        case .elliptical: return .elliptical
        // By name, so studio classes (Pilates, Solid Core) map once the log has them.
        case let other?:
            switch other.rawValue {
            case "pilates": return .pilates
            case "solidCore": return .coreTraining
            default: return .mixedCardio
            }
        }
    }
}
