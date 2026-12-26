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

/// Writes each finished workout to Apple Health, and reads the walks, runs and rides an Apple Watch recorded so the
/// Cardio card can offer them. Two switches in Settings, both off until turned on there (or on the Cardio card), which
/// asks for permission. Health gets the kind of workout, its name, start, end and number of sets. Nothing read goes into
/// the log until Add is tapped, and it never goes to iCloud (`logForICloud`). Settings > Apple Health says exactly this,
/// so change its words with what is done here.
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

    /// The switch for reading. On its own: whether Health really lets the app read, iOS never says.
    static let readsKey = "healthReadsCardio"
    /// What the Watch recorded in the last week, newest first, whether or not it is in the log.
    @Published private(set) var recorded: [RecordedBout] = []
    var reads: Bool { UserDefaults.standard.bool(forKey: Self.readsKey) }

    private let store = HKHealthStore()
    private var attached = false

    var enabled: Bool { UserDefaults.standard.bool(forKey: Self.enabledKey) }

    /// Called from the root views' `.task`; safe to call more than once.
    func attach(_ model: AppModel) {
        guard !model.isSample else { return }
        refreshStatus()
        guard !attached else { return }
        attached = true
        // Ahead of the Cardio card, so it opens with them in place.
        Task { await refreshRecorded() }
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

    /// Turning it on asks for permission the first time.
    func setReads(_ on: Bool) async {
        if on {
            guard HKHealthStore.isHealthDataAvailable() else {
                status = .unavailable
                return
            }
            let types: Set<HKObjectType> = [HKObjectType.workoutType(), HKQuantityType(.distanceWalkingRunning),
                                            HKQuantityType(.distanceCycling), HKQuantityType(.distanceRowing)]
            do {
                try await store.requestAuthorization(toShare: [], read: types)
            } catch {
                lastError = "Couldn’t ask for Health access."
                return
            }
            lastError = nil
        }
        UserDefaults.standard.set(on, forKey: Self.readsKey)
        await refreshRecorded()
    }

    /// Reads the last week again: on launch, on coming back to the app and as the Cardio card opens.
    func refreshRecorded() async {
        guard reads, HKHealthStore.isHealthDataAvailable() else {
            if !recorded.isEmpty { recorded = [] }
            return
        }
        let since = Calendar.current.date(byAdding: .day, value: -7, to: .now) ?? .now
        let query = HKSampleQueryDescriptor(
            predicates: [.workout(HKQuery.predicateForSamples(withStart: since, end: nil))],
            sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)], limit: 60)
        // A locked iPhone keeps Health shut: what was read before stays.
        guard let found = try? await query.result(for: store) else { return }
        let bouts = found.compactMap(Self.bout)
        if bouts != recorded { recorded = bouts }
    }

    /// Nil for anything but cardio recorded on an Apple Watch: not what this app or another one on the iPhone wrote.
    private nonisolated static func bout(_ workout: HKWorkout) -> RecordedBout? {
        guard workout.sourceRevision.productType?.hasPrefix("Watch") == true, workout.duration >= 60 else { return nil }
        // `outdoor`: where it was done when the Watch doesn't say.
        let kind: (activity: CardioActivity, distance: HKQuantityTypeIdentifier?, outdoor: Bool)
        switch workout.workoutActivityType {
        case .walking, .hiking: kind = (.walk, .distanceWalkingRunning, true)
        case .running: kind = (.jog, .distanceWalkingRunning, true)
        case .cycling: kind = (.cycling, .distanceCycling, true)
        case .rowing: kind = (.row, .distanceRowing, false)
        case .stairClimbing, .stairs: kind = (.stairClimber, nil, false)
        case .elliptical: kind = (.elliptical, nil, false)
        case .mixedCardio: kind = (.other, nil, false)
        default: return nil
        }
        let indoor = workout.metadata?[HKMetadataKeyIndoorWorkout] as? Bool ?? !kind.outdoor
        let meters = kind.distance.flatMap { workout.statistics(for: HKQuantityType($0))?.sumQuantity()?.doubleValue(for: .meter()) }
        return RecordedBout(id: workout.uuid.uuidString, start: workout.startDate, activity: kind.activity,
                            place: indoor ? .indoor : .outdoor, minutes: workout.duration / 60, meters: meters)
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
