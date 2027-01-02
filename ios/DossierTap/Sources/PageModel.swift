import Combine
import SwiftUI

// Today, History, Progress and Settings stay alive while another tab is on screen. Listening to the model themselves,
// each of them was drawn again for every set logged on the Workout tab: Progress alone took 14 ms, longer than a frame,
// before the tap showed anything (recorded on an iPhone 16 Pro, build 35).
//
// Their views use `@PageModel` in place of `@EnvironmentObject`. It reads the same model, and hears of its changes
// through the page: at once while the page is on screen, and once nothing moves while it isn't. tools/UICheck/rules.py
// finds a view on one of these pages that listens to the model directly.

/// Whether a page is on screen, and what it has yet to hear of.
@MainActor @Observable final class PageLife {
    /// Goes up for the page to be drawn again.
    private(set) var news = 0
    @ObservationIgnored private var shown: Bool
    @ObservationIgnored private var behind = false
    @ObservationIgnored private var changes: AnyCancellable?
    @ObservationIgnored private var wait: Timer?

    init(_ model: AppModel, shown: Bool) {
        self.shown = shown
        changes = model.objectWillChange.sink { [weak self] in
            MainActor.assumeIsolated { self?.changed() }
        }
    }

    /// Has yet to be drawn with what changed.
    var isBehind: Bool { behind }

    /// Differs once the page would look different.
    var mark: Int { behind ? news + 1 : news }

    func show(_ on: Bool) {
        shown = on
        if on { catchUp() }
    }

    private func changed() {
        // Within the tap's own animation, as the model's change is.
        if shown { news &+= 1; return }
        behind = true
        wait(1.2)
    }

    /// The last time a page out of sight was drawn.
    private static var lastTurn: TimeInterval = 0

    /// Catches up in `time`, or once nobody has touched the screen for a moment. One page at a time: all of them at once
    /// took up to 100 ms, and one such block landed on the next Log set (recorded on an iPhone 16 Pro, build 36).
    private func wait(_ time: TimeInterval) {
        wait?.invalidate()
        // In the default mode only: never under a finger that scrolls, nor while a list still runs on.
        wait = Timer.scheduledTimer(withTimeInterval: time, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let now = ProcessInfo.processInfo.systemUptime
                if now - FullRate.lastTouch < 1.2 { return self.wait(0.4) }
                if now - Self.lastTurn < 0.1 { return self.wait(0.12) }
                self.catchUp()
                Self.lastTurn = ProcessInfo.processInfo.systemUptime
            }
        }
    }

    /// The page as it now is, without playing what changed while nobody saw it.
    private func catchUp() {
        wait?.invalidate()
        wait = nil
        guard behind else { return }
        behind = false
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { news &+= 1 }
    }

    /// For what is always on screen when it is there at all (a card).
    static func always(_ model: AppModel) -> PageLife {
        if let life = open.object(forKey: model) { return life }
        let life = PageLife(model, shown: true)
        open.setObject(life, forKey: model)
        return life
    }

    private static let open = NSMapTable<AppModel, PageLife>.weakToStrongObjects()
}

extension EnvironmentValues {
    @Entry fileprivate var pageModel: AppModel? = nil
    @Entry fileprivate var pageLife: PageLife? = nil
}

extension View {
    /// The model for what is in here, `@PageModel` views among it. `life`: the page's own; nil on a card.
    @MainActor func sharing(_ model: AppModel, life: PageLife? = nil) -> some View {
        environmentObject(model)
            .environment(\.pageModel, model)
            .environment(\.pageLife, life ?? .always(model))
    }
}

/// The model, for a view on one of the tabs' pages (see the top of this file).
@MainActor @propertyWrapper struct PageModel: DynamicProperty {
    @Environment(\.pageModel) private var model
    @Environment(\.pageLife) private var life

    init() {}

    var wrappedValue: AppModel {
        let model = model ?? .shared
        _ = (life ?? .always(model)).news
        return model
    }

    var projectedValue: ObservedObject<AppModel>.Wrapper { ObservedObject(wrappedValue: wrappedValue).projectedValue }
}
