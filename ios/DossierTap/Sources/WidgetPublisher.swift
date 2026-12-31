import Combine
import DossierCore
import DossierLink
import Foundation
import WidgetKit

/// Keeps the widgets' snapshot (`WidgetSnapshot`) in step with the model: rebuilt a second after things settle,
/// written to the App Group only when it changed, then the widgets are asked to redraw.
@MainActor
final class WidgetPublisher {
    static let shared = WidgetPublisher()

    private var watching: AnyCancellable?
    private var lastWritten: WidgetSnapshot?
    private var savedDays: [String: [String]]?
    private var lastControl: LogSetState?
    private let writer = DispatchQueue(label: "widget-snapshot", qos: .utility)

    func attach(_ model: AppModel) {
        guard watching == nil, !model.isSample else { return }
        watching = model.objectWillChange
            .debounce(for: .seconds(1), scheduler: DispatchQueue.main)
            .sink { [weak self, weak model] _ in
                LaunchGate.whenCalm {
                    guard let self, let model else { return }
                    self.publish(model, wait: false)
                }
            }
        // The first snapshot (built from the whole log, then a file write) waits until the app is on screen.
        LaunchGate.onceOpen { [weak self, weak model] in
            guard let self, let model else { return }
            self.publish(model, wait: false)
        }
    }

    /// `wait`: iOS may stop the app any moment, so the file is written before this returns. While the app is in use it
    /// is written off the main thread, where it stopped whatever was moving a second after a change.
    func publish(_ model: AppModel, wait: Bool = true) {
        publishControl(model, wait: wait)
        QuickActions.publish(model)
        var snapshot = Self.snapshot(of: model)
        // Compare without the time stamp, so an unchanged snapshot is not rewritten.
        snapshot.updated = lastWritten?.updated ?? .distantPast
        guard snapshot != lastWritten else {
            // The one before may still be on its way to the file.
            if wait { writer.sync {} }
            return
        }
        snapshot.updated = .now
        lastWritten = snapshot
        // The watch face goes by the coming days too.
        WatchLink.shared.push()
        let ready = snapshot
        let write: @Sendable () -> Void = {
            if ready.save() {
                WidgetCenter.shared.reloadAllTimelines()
            } else {
                Task { @MainActor in WidgetPublisher.shared.notWritten(ready) }
            }
        }
        if wait { writer.sync(execute: write) } else { writer.async(execute: write) }
    }

    /// The coming days for the watch face (`WatchPlan.days`). A day of a trip is "Away" there as in the widgets.
    var comingDays: [String: String]? {
        // Opened in the background by the watch, nothing has been written yet: the days from the last time are in the file.
        // Without them the watch face knew no workout after midnight.
        if lastWritten == nil, savedDays == nil { savedDays = WidgetSnapshot.load()?.unopened }
        guard let days = lastWritten?.unopened ?? savedDays else { return nil }
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: .now)
        return (1...6).reduce(into: [:]) { out, offset in
            guard let date = calendar.date(byAdding: .day, value: offset, to: start),
                  let name = days[WidgetSnapshot.dayKey(date)]?.first, name != "Unplanned" else { return }
            out[WatchPlan.dayKey(date)] = isRestDay(name) ? WatchPlan.restDay : name
        }
    }

    /// The set the Log set control would log now.
    private func publishControl(_ model: AppModel, wait: Bool) {
        let state = LogSetState(line: model.controlLine)
        guard state != lastControl else { return }
        lastControl = state
        let write: @Sendable () -> Void = {
            if state.save() { ControlCenter.shared.reloadControls(ofKind: LogSetState.kind) }
        }
        if wait { writer.sync(execute: write) } else { writer.async(execute: write) }
    }

    /// Tried again with the next change.
    private func notWritten(_ snapshot: WidgetSnapshot) {
        if lastWritten == snapshot { lastWritten = nil }
    }
}
