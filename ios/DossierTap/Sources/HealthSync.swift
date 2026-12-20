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

/// Writes each finished workout to Apple Health. The only thing read back is heart rate, for cardio and classes, and
/// only once that switch is on. Off until turned on
/// in Settings, which asks for permission. The log is never touched: Health gets a copy of the start and end time
/// and nothing flows back.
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

    // MARK: Heart rate (read)

    /// The Settings switch for reading heart rate into cardio and class bouts. Off by default.
    static let heartRateKey = "watchHeartRate"

    /// Heart rate is left out of 1.0 (Henry, 2026-12-20): no Settings switch, no Health read, and the read purpose
    /// string is out of project.yml. To bring it back, set this to true and put NSHealthShareUsageDescription back.
    static let heartRateAvailable = false

    var heartRateOn: Bool {
        Self.heartRateAvailable && UserDefaults.standard.bool(forKey: Self.heartRateKey) && HKHealthStore.isHealthDataAvailable()
    }

    /// Turning it on asks to read heart rate the first time. iOS never says whether reading was allowed (a no
    /// looks the same as no data), so a denied read simply finds nothing.
    func setHeartRate(_ on: Bool) async {
        guard on, Self.heartRateAvailable, HKHealthStore.isHealthDataAvailable() else {
            UserDefaults.standard.set(false, forKey: Self.heartRateKey)
            objectWillChange.send()
            return
        }
        do {
            try await store.requestAuthorization(toShare: [], read: [HKQuantityType(.heartRate)])
        } catch {
            lastError = "Couldn’t ask for Health access."
        }
        UserDefaults.standard.set(true, forKey: Self.heartRateKey)
        objectWillChange.send()
    }

    /// Average and highest heart rate between two times, from every source Health has (an Apple Watch is the usual
    /// one). Nil when there are no samples: no watch worn, reading not allowed, or the window is in the future.
    func heartRate(from start: Date, to end: Date) async -> (avg: Int, max: Int)? {
        guard heartRateOn, start < end else { return nil }
        let type = HKQuantityType(.heartRate)
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: [])
        return await withCheckedContinuation { done in
            let query = HKStatisticsQuery(quantityType: type, quantitySamplePredicate: predicate,
                                          options: [.discreteAverage, .discreteMax]) { _, stats, _ in
                let bpm = HKUnit.count().unitDivided(by: .minute())
                guard let avg = stats?.averageQuantity()?.doubleValue(for: bpm),
                      let top = stats?.maximumQuantity()?.doubleValue(for: bpm) else {
                    done.resume(returning: nil)
                    return
                }
                done.resume(returning: (Int(avg.rounded()), Int(top.rounded())))
            }
            store.execute(query)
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
