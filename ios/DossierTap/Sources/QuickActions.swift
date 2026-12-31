import DossierCore
import UIKit

/// What holding the app's icon on the Home Screen offers: today's workout by name or the one going on, cardio with the
/// last bout, History and Progress. Written with the widgets (`WidgetPublisher`), so it is right when the app is left.
/// Each type is a `dossier://` link's host (`AppRoute.open`). iOS shows four at the most.
@MainActor
enum QuickActions {
    private static var last: [UIApplicationShortcutItem]?

    static func publish(_ model: AppModel) {
        // Before setup there is nothing to open but setup.
        let items = model.prefs.setupDone && !model.isSample ? items(model) : []
        guard items != last else { return }
        last = items
        UIApplication.shared.shortcutItems = items
    }

    private static func items(_ model: AppModel) -> [UIApplicationShortcutItem] {
        [workout(model),
         item("cardio", "Log cardio", lastCardio(model), "waveform.path.ecg"),
         item("history", "History", nil, "calendar"),
         item("progress", "Progress", nil, "chart.line.uptrend.xyaxis")]
    }

    private static func item(_ type: String, _ title: String, _ subtitle: String?, _ symbol: String) -> UIApplicationShortcutItem {
        UIApplicationShortcutItem(type: type, localizedTitle: title, localizedSubtitle: subtitle,
                                  icon: UIApplicationShortcutIcon(systemImageName: symbol))
    }

    /// It stays as it is written until the app runs again, maybe days later. So a day that is over or has no workout
    /// is not named: its words would be wrong the next morning, while Start still starts what comes next. A workout not
    /// done yet is still the next one then.
    private static func workout(_ model: AppModel) -> UIApplicationShortcutItem {
        let symbol = "figure.strengthtraining.traditional"
        if model.sessionActive {
            return item("start", "Back to \(model.today.day ?? "workout")", going(model), symbol)
        }
        guard model.logProblem == nil, !model.workoutFinished, !model.todayRest, let day = model.selectedChoice else {
            return item("start", "Start workout", nil, symbol)
        }
        let plan = model.plan(for: day)
        if isActivityDay(day.name), plan.isEmpty {
            return classActivity(day.name).map { item("start", "Log \(day.name)", nil, CardioSymbol.symbol($0.title)) }
                ?? item("start", "Start workout", nil, symbol)
        }
        let names = shortList(plan.map { properName($0.name) })
        return item("start", "Start \(day.name)", names.isEmpty ? nil : names, symbol)
    }

    /// "Bench, set 2", or what comes next once the exercise on screen is done.
    private static func going(_ model: AppModel) -> String? {
        guard let current = model.current else { return nil }
        if model.currentDone {
            return model.workoutNextName.map { "Next: \(properName($0))" }.flatMap { $0.count <= 32 ? $0 : "Next exercise" }
        }
        let name = properName(current)
        guard cardioSpec(current) == nil else { return name }
        let set = "set \(model.currentSets.count + 1)"
        return name.count <= 24 ? "\(name), \(set)" : set.prefix(1).uppercased() + set.dropFirst()
    }

    /// "Last: walk, 10 min".
    private static func lastCardio(_ model: AppModel) -> String? {
        for day in model.history.reversed().prefix(400) {
            guard let bout = model.cardio(on: day.entry).last(where: { !$0.activity.isClass }) else { continue }
            return "Last: \(bout.sport ?? bout.activity.title.lowercased()), \(jsNumber(bout.minutes.rounded())) min"
        }
        return nil
    }
}
