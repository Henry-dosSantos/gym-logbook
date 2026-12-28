import DossierCore
import QuartzCore
import SwiftUI
import UIKit

// MARK: - What it points at

/// Marks where a control is on screen. A real view, so its place is right in the middle of a slide, a scroll or a push.
final class CoachMarkView: UIView {
    private static let shown = NSHashTable<CoachMarkView>.weakObjects()
    private static var count = 0

    var mark = CoachMark.start
    var radius: CGFloat = 0
    /// Two pages carry the same mark while one slides out for the other: the newer one is the one to point at.
    private var stamp = 0

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { Self.shown.remove(self); return }
        Self.count += 1
        stamp = Self.count
        Self.shown.add(self)
    }

    static func find(_ mark: CoachMark) -> CoachMarkView? {
        shown.allObjects
            .filter { $0.mark == mark && $0.window != nil && $0.bounds.width > 1 && $0.bounds.height > 1 && !$0.isCovered }
            .max { $0.stamp < $1.stamp }
    }

    /// On a page built ahead behind the one on screen (the new Workout page, before it slides in).
    private var isCovered: Bool {
        var up = superview
        while let view = up {
            if view.isHidden || view.accessibilityElementsHidden { return true }
            up = view.superview
        }
        return false
    }
}

private struct CoachMarkAnchor: UIViewRepresentable {
    let mark: CoachMark
    let radius: CGFloat

    func makeUIView(context: Context) -> CoachMarkView {
        let view = CoachMarkView()
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        updateUIView(view, context: context)
        return view
    }

    func updateUIView(_ view: CoachMarkView, context: Context) {
        view.mark = mark
        view.radius = radius
    }
}

private struct CoachMarked: ViewModifier {
    let mark: CoachMark?
    let radius: CGFloat

    func body(content: Content) -> some View {
        content.background {
            // Only on the sample's screens: the app itself carries no markers.
            if let mark, Walkthrough.shared.sample != nil { CoachMarkAnchor(mark: mark, radius: radius) }
        }
    }
}

extension View {
    /// Lets the walkthrough point at this control. `radius` is the control's own corner radius. Nil marks nothing.
    func coachMark(_ mark: CoachMark?, radius: CGFloat = Theme.radiusSmall) -> some View {
        modifier(CoachMarked(mark: mark, radius: radius))
    }
}

// MARK: - The walkthrough

/// The guided walkthrough: the real app on a made-up history, one highlighted control at a time, each step done by the
/// user. It is the app's own screens, not drawings, so it can never go out of date.
///
/// Someone new does one short workout and is then ready for their own. Everything else is a list of short topics after it,
/// to pick from or leave; it is also what Settings opens on.
///
/// The history is a second `AppModel` that lives only in memory (`AppModel.isSample`). The user's own model, log and
/// settings are untouched the whole time; closing the app partway simply drops the sample.
@MainActor
@Observable final class Walkthrough {
    static let shared = Walkthrough()

    /// The big cards: at the start, the list of topics, what there is outside the app, and the end, which asks for feedback.
    enum Card: Equatable { case welcome, topics, beyond, done }

    private enum Phase {
        /// Nothing highlighted: a card is up, or it is closing down.
        case idle
        /// Waiting for the step's control to be on screen and still.
        case seeking
        /// The control is highlighted and the step explained.
        case showing
        /// Done: the app has the screen for a moment.
        case leaving
    }

    private enum Entry {
        case step(CoachStep)
        case card(Card)
    }

    // What the app and the overlay draw from.

    /// The walkthrough is on screen.
    private(set) var isRunning = false
    /// It has run since the app opened.
    private(set) var hasRun = false
    /// The made-up history the app shows instead of the user's own. Nil outside the walkthrough and on its first card.
    private(set) var sample: AppModel?
    private(set) var card: Card?
    /// It is up, not waiting below the screen's edge. It is there a moment before and after, so it slides as one piece.
    private(set) var cardUp = false
    /// The app behind is dimmed for a card: from the first one until none follows.
    private(set) var cardDim = false
    /// The step being explained, and where its control is. The bubble is up while this is set.
    private(set) var step: CoachStep?
    private(set) var focus = CGRect.zero
    /// The part of it that takes touches.
    private(set) var touch = CGRect.zero
    /// The part of that the dot shows the gesture on.
    private(set) var dot = CGRect.zero
    /// Next is offered (always for a step that only shows something; after a while for one that waits).
    private(set) var offersNext = false
    /// The user's own finger is at it: the dot that shows the gesture stays out of the way.
    private(set) var handsOn = false
    /// The class kinds the user takes, or picked on the first card.
    var classes: Set<CardioActivity> = []
    /// Whether the first card asks for them: not after a setup that did.
    private(set) var asksClasses = true
    /// Setup's last page asked for the tutorial and said what it is: the first card would only say it again.
    @ObservationIgnored var invited = false
    /// The user has not been through it yet: it opens with the practice workout, and Skip there leaves for good.
    private(set) var firstTime = true
    /// The topics done since it was opened.
    private(set) var finished: Set<Topic> = []
    /// The topics on the list. Classes only for those who take them.
    var topics: [Topic] {
        Topic.allCases.filter {
            switch $0 {
            case .basics: return !firstTime
            case .classes: return !classes.isEmpty
            default: return true
            }
        }
    }
    /// The highlight as drawn, stepped once a frame.
    private(set) var hole = CGRect.zero
    private(set) var holeRadius: CGFloat = 0
    private(set) var dim: Double = 0
    private(set) var size = CGSize.zero
    private(set) var insets = UIEdgeInsets.zero
    /// How much of the topic is done.
    var progress: Double { steps.isEmpty ? 0 : Double(index) / Double(steps.count) }

    /// The user turned Shake to report off: the last card says where to turn it on.
    var shakeIsOff: Bool { own?.prefs.shakeToReport == false }

    // Its own workings.

    @ObservationIgnored private var own: AppModel?
    @ObservationIgnored private weak var main: UIWindow?
    @ObservationIgnored private var window: CoachWindow?
    /// Everything the walkthrough draws.
    @ObservationIgnored private weak var overlay: UIView?
    /// The overlay is faded out, or on its way there.
    @ObservationIgnored private var faded = false
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var topic = Topic.basics
    @ObservationIgnored private var steps: [Entry] = []
    @ObservationIgnored private var index = 0
    @ObservationIgnored private var phase = Phase.idle
    @ObservationIgnored private var since: CFTimeInterval = 0
    @ObservationIgnored private var now: CFTimeInterval = 0
    @ObservationIgnored private var before = Before()
    @ObservationIgnored private(set) var signals: Set<CoachSignal> = []
    @ObservationIgnored private var ending = false
    /// Runs once the walkthrough is off the screen.
    @ObservationIgnored private var whenClosed: (@MainActor () -> Void)?
    /// Frames until the card laid out below the edge comes up.
    @ObservationIgnored private var rising = 0
    @ObservationIgnored private var late = 0

    @ObservationIgnored private var edges = Glide()
    /// Where the highlight is headed: a control, or past the screen's edges (`open`).
    @ObservationIgnored private var goal = CGRect.zero
    @ObservationIgnored private var goalRadius: CGFloat = 0
    @ObservationIgnored private var goalDim: Double = 0
    /// The highlight has arrived and follows its control exactly.
    @ObservationIgnored private var arrived = false
    /// A control is highlighted. False for a step that couldn't find its own.
    @ObservationIgnored private var pointing = false
    @ObservationIgnored private var lastSeen: (frame: CGRect, since: CFTimeInterval)?
    @ObservationIgnored private var lostSince: CFTimeInterval?
    @ObservationIgnored private var strayedSince: CFTimeInterval?
    /// The control's new place, and since when it has been still there.
    @ObservationIgnored private var settling: (frame: CGRect, since: CFTimeInterval)?
    @ObservationIgnored private var touchedAt: CFTimeInterval = 0
    @ObservationIgnored private var scrolled = false
    /// The page on its way to a control the highlight already set off for, and where it stops.
    @ObservationIgnored private var scrolling: (page: UIScrollView, y: CGFloat)?
    @ObservationIgnored private weak var tabBar: UITabBar?

    // MARK: Start and end

    /// Opens on the first card, or on the list of topics for someone who has been through it, over the user's own app.
    /// Nothing changes until something is picked.
    func begin(_ model: AppModel) {
        guard !isRunning, !model.isSample,
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                  .first(where: { $0.keyWindow != nil }), let main = scene.keyWindow else { return }
        isRunning = true
        hasRun = true
        ending = false
        own = model
        self.main = main
        classes = model.classesTaken
        firstTime = !model.prefs.tutorialSeen
        asksClasses = model.prefs.classes == nil
        finished = []
        let invited = self.invited && firstTime
        self.invited = false
        steps = []
        index = 0
        phase = .idle
        now = 0
        since = CACurrentMediaTime()

        let window = CoachWindow(windowScene: scene)
        window.windowLevel = .normal + 1
        window.backgroundColor = .clear
        window.overrideUserInterfaceStyle = main.traitCollection.userInterfaceStyle
        let host = UIHostingController(rootView: CoachOverlay().tint(Theme.text).background { KeepsFullRate() })
        host.view.backgroundColor = .clear
        // Drawn in the window's own coordinates, the ones the highlighted controls are measured in.
        host.safeAreaRegions = []
        window.rootViewController = host
        window.isHidden = false
        self.window = window
        overlay = host.view
        faded = false
        measure()
        jump(to: opened, radius: 60, dim: 0)

        let link = CADisplayLink(target: Ticker { [weak self] in self?.tick($0) }, selector: #selector(Ticker.fire(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link

        // Once the window is up.
        DispatchQueue.main.async {
            guard self.isRunning, !self.ending else { return }
            if invited { self.open(.basics) } else { self.raise(self.firstTime ? .welcome : .topics) }
        }
    }

    /// Start on the first card, or a topic on the list: once the card is out of the way, the topic opens.
    func choose(_ next: Topic) {
        guard isRunning, !ending, cardUp, card == .welcome || card == .topics else { return }
        lower(for: next == .beyond ? .beyond : nil) { self.open(next) }
    }

    /// Each topic has a sample of its own, so none depends on what was done, or left undone, in another. The app goes over
    /// to it under a picture of the screen.
    private func open(_ next: Topic) {
        guard let own else { return }
        topic = next
        index = 0
        if next == .beyond {
            steps = [.card(.beyond)]
            enter()
            return
        }
        let kinds = CardioActivity.allCases.filter { classes.contains($0) }
        let sample = Self.sample(for: next, like: own.prefs, classes: kinds)
        steps = Self.steps(next, sample, classes: kinds).map(Entry.step)
        self.sample?.skipRest()
        swap(to: sample)
        enter()
    }

    /// The last step of a topic is done: back to the list of them, over the sample.
    private func wrapUp() {
        finished.insert(topic)
        // The practice workout is all that has to be seen: closing the app from here on doesn't bring it back.
        own?.finishTutorial()
        showTopics()
    }

    private func showTopics() {
        clear()
        phase = .idle
        since = now
        raise(.topics)
    }

    /// The main button of a card. The last one comes up over the user's own app, so closing it only has to slide it away.
    func closeCard() {
        guard isRunning, !ending, cardUp else { return }
        switch card {
        case .beyond:
            lower(for: .topics) {
                self.index += 1
                self.enter()
            }
        case .topics where sample != nil:
            lower(for: .done) {
                self.own?.finishTutorial()
                self.goBack(to: .today)
                self.after(0.5) {
                    self.since = self.now
                    self.raise(.done)
                }
            }
        default: end()
        }
    }

    /// Skip under a step. Someone new wants to get to their own workout: it ends the tutorial. Anywhere else it goes back
    /// to the list.
    func skip() {
        guard isRunning, !ending else { return }
        if skipEnds { end(); return }
        guard phase == .showing else { return }
        phase = .idle
        since = now
        fade()
        after(0.25) {
            guard !self.ending else { return }
            self.sample?.classToLog = nil
            self.showTopics()
        }
    }

    var skipEnds: Bool { firstTime && topic == .basics }

    /// A tap anywhere goes on from a step that only shows something, once there was time to see it come up.
    func tapped() {
        guard phase == .showing, step?.waits == false, now - since > 0.7 else { return }
        next()
    }

    /// Slides a card up from the bottom edge: a few frames laid out below it first, so it comes up as one piece.
    private func raise(_ next: Card) {
        cardUp = false
        card = next
        rising = 5
        late = 0
    }

    private func rise(_ gap: CFTimeInterval) {
        guard rising > 0 else { return }
        // Only frames that come on time count: a slide started under work that holds frames up is seen half done.
        if gap > 0.028, late < 8 { late += 1; return }
        rising -= 1
        // By now what was faded out is really gone.
        if rising == 2 { unfade() }
        guard rising == 0, card != nil, !ending else { return }
        withAnimation(Theme.motion(CardMotion.open)) {
            cardUp = true
            cardDim = true
        }
    }

    /// Slides the card away, and only then goes on: the app's own work would hold the slide up. `next` keeps the
    /// dimming for the card that follows.
    private func lower(for next: Card? = nil, then: @escaping @MainActor () -> Void) {
        withAnimation(Theme.motion(CardMotion.close)) {
            cardUp = false
            cardDim = next != nil
        }
        after(0.32) {
            self.card = nil
            then()
        }
    }

    private func after(_ seconds: Double, _ run: @escaping @MainActor () -> Void) {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            if self.isRunning { run() }
        }
    }

    /// Clears away everything the walkthrough draws: the highlight opens up until it is past the screen's edges, taking
    /// the dimming and the bubble with it. Not by SwiftUI: the app is often busy opening its next screen right
    /// then, and the bubble hung over that until it was done.
    private func fade() {
        guard let overlay, !faded else { return }
        faded = true
        // Touches go past it from now on.
        overlay.isUserInteractionEnabled = false
        if Theme.reduceMotion {
            UIView.animate(withDuration: 0.14, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]) { overlay.alpha = 0 }
        } else {
            GiveWay.open(overlay, from: CGPoint(x: hole.midX, y: hole.midY), duration: 0.2)
        }
    }

    /// Faded out: the last step goes, unseen.
    private func clear() {
        guard faded else { return }
        step = nil
        offersNext = false
        jump(to: opened, radius: 60, dim: 0)
    }

    private func unfade() {
        guard faded, let overlay else { return }
        faded = false
        overlay.layer.removeAllAnimations()
        overlay.alpha = 1
        overlay.isUserInteractionEnabled = true
        GiveWay.restore(overlay)
    }

    /// Next on a step: done for the user where there was something to do.
    func next() {
        guard phase == .showing, let step, let sample else { return }
        if step.waits, let perform = step.perform {
            withAnimation(Theme.spring) { perform(sample) }
        }
        leave()
    }

    /// Back to the user's own app, exactly as it was.
    func end() {
        guard isRunning, !ending else { return }
        // A card on its way in or out is left to get there first.
        guard card == nil || cardUp else { after(0.4) { self.end() }; return }
        ending = true
        phase = .idle
        own?.finishTutorial()
        if card != nil {
            lower { self.leaveSample() }
        } else {
            fade()
            after(0.22) {
                self.clear()
                self.leaveSample()
            }
        }
    }

    private func leaveSample() {
        guard sample != nil else { close(); return }
        goBack()
        after(0.6) { self.close() }
    }

    /// The app shows the user's own log again.
    private func goBack(to tab: AppTab? = nil) {
        guard let sample else { return }
        sample.skipRest()
        if let tab { own?.route.tab = tab }
        // The clock may have passed midnight in here.
        own?.wakeIfDayChanged()
        swap(to: nil)
    }

    private func close() {
        link?.invalidate()
        link = nil
        window?.isHidden = true
        window = nil
        step = nil
        card = nil
        cardUp = false
        cardDim = false
        handsOn = false
        own = nil
        steps = []
        ending = false
        isRunning = false
        let next = whenClosed
        whenClosed = nil
        next?()
    }

    /// The last card asks for a shake, so one made right there opens the report, once the card is out of its way.
    /// Anywhere else in the walkthrough the report would open unseen, under the walkthrough's window, so none does.
    func makeWay(_ open: @escaping @MainActor () -> Void) {
        guard isRunning else { open(); return }
        guard card == .done, cardUp, !ending else { return }
        whenClosed = open
        end()
    }

    /// Something the user did, told by the screen it happened on.
    func note(_ signal: CoachSignal) {
        if isRunning { signals.insert(signal) }
    }

    /// Touches reach the app only on the highlighted control, and only when the step asks for something.
    func lets(_ point: CGPoint) -> Bool {
        guard phase == .showing, step?.waits == true, card == nil, !ending, pointing, touch.contains(point) else { return false }
        touchedAt = now
        return true
    }

    /// Shows `model` (nil: the user's own) under a picture of the screen, which slides off once the new one is laid out.
    private func swap(to model: AppModel?) {
        guard let main, let picture = main.snapshotView(afterScreenUpdates: false) else {
            sample = model
            return
        }
        picture.isUserInteractionEnabled = false
        main.addSubview(picture)
        // A card still open belongs to the screens that are going.
        if main.rootViewController?.presentedViewController != nil {
            main.rootViewController?.dismiss(animated: false)
        }
        sample = model
        main.bringSubviewToFront(picture)
        if Theme.reduceMotion {
            AppearanceFade.fade(picture, 0.35, delay: 0.2)
        } else {
            AppearanceFade.slideOff(picture, delay: 0.2)
        }
    }

    // MARK: From step to step

    /// Goes to the entry at `index`: its card, or looks for its control.
    private func enter() {
        guard steps.indices.contains(index) else { wrapUp(); return }
        clear()
        signals = []
        lastSeen = nil
        lostSince = nil
        strayedSince = nil
        settling = nil
        touchedAt = 0
        scrolled = false
        scrolling = nil
        offersNext = false
        // The first step can come before the first frame.
        since = now == 0 ? CACurrentMediaTime() : now
        switch steps[index] {
        case .card(let next):
            phase = .idle
            raise(next)
        case .step(let next):
            phase = .seeking
            if let sample { next.prepare?(sample) }
        }
    }

    private func leave() {
        guard case .step(let done)? = steps.indices.contains(index) ? steps[index] : nil else { return }
        phase = .leaving
        since = now
        var glides = false
        if steps.indices.contains(index + 1), case .step(let next) = steps[index + 1] { glides = next.glides }
        guard glides, done.pause <= 0.5 else { fade(); return }
        withAnimation(Theme.motion(.easeOut(duration: 0.18))) {
            step = nil
            offersNext = false
        }
    }

    private func tick(_ frame: CADisplayLink) {
        let gap = frame.targetTimestamp - (now == 0 ? frame.timestamp : now)
        let elapsed = min(0.05, max(0.001, gap))
        now = frame.targetTimestamp
        measure()
        switch phase {
        case .idle:
            rise(gap)
            // Never a screen that takes no touches with nothing on it: whatever went wrong, the user gets the app back.
            if cardUp || ending { since = now } else if now - since > 6 { ending = true; card = nil; leaveSample() }
        case .seeking: seek()
        case .showing: follow()
        case .leaving:
            if case .step(let done) = steps[index], now - since >= done.pause {
                index += 1
                enter()
            }
        }
        glide(elapsed)
    }

    /// One of the app's own cards is over the page, or still sliding away.
    var coverUp: Bool { main?.rootViewController?.presentedViewController != nil }

    private func measure() {
        guard let window else { return }
        if window.bounds.size != size { size = window.bounds.size }
        if window.safeAreaInsets != insets { insets = window.safeAreaInsets }
    }

    /// The control has to be there and still before anything points at it.
    private func seek() {
        guard case .step(let next) = steps[index], let sample else { return }
        keepTab(next, sample)
        if next.unless?() == true { index += 1; enter(); return }
        guard let found = locate(next.target, anywhere: !scrolled) else {
            lastSeen = nil
            if next.optional, now - since > 1.5 { index += 1; enter(); return }
            // Never stuck: with nothing to point at, the step still says its piece and Next goes on.
            if now - since > 4 { show(next, sample, at: nil) }
            return
        }
        // The highlight is still up: it sets off right away for where its control will stand, with the page scrolling
        // there at the same time.
        if next.glides, !faded {
            if scrolling == nil, let view = found.view, bringIntoView(view, found.frame) { return }
            aim(found, ahead: scrolling.map { $0.y - $0.page.contentOffset.y } ?? 0)
        }
        if let seen = lastSeen, Self.near(seen.frame, found.frame, 0.6) {
            guard now - seen.since > 0.12, now - since > 0.2 else { return }
        } else {
            lastSeen = (found.frame, now)
            return
        }
        if !scrolled, let view = found.view {
            scrolled = true
            if bringIntoView(view, found.frame) || !onScreen(found.frame) { lastSeen = nil; return }
        }
        show(next, sample, at: found)
    }

    private func show(_ next: CoachStep, _ sample: AppModel, at found: Found?) {
        phase = .showing
        since = now
        signals = []
        unfade()
        before = Before(weight: sample.draft.weight, sets: sample.today.setCount, exercise: sample.current,
                        history: sample.history.count)
        pointing = found != nil
        if let found {
            aim(found)
            goalDim = 1
        } else {
            open()
            goalDim = 0.8
        }
        // Set before the bubble comes in, so it opens where it belongs.
        focus = found == nil ? CGRect(x: size.width / 2, y: size.height * 0.4, width: 0, height: 0) : goal
        touch = reach(next.touches)
        dot = next.dot == nil ? touch : reach(next.dot)
        withAnimation(Theme.spring) {
            step = next
            offersNext = !next.waits || found == nil || UIAccessibility.isVoiceOverRunning
        }
        AccessibilityNotification.Announcement("\(next.title). \(next.text)").post()
    }

    private func follow() {
        guard case .step(let current) = steps[index], let sample else { return }
        if current.waits, current.done?(sample, before) == true {
            Haptics.lightTap()
            leave()
            return
        }
        keepTab(current, sample)
        if let found = locate(current.target) {
            lostSince = nil
            aim(found)
            let reached = reach(current.touches)
            if reached != touch { touch = reached }
            let dotted = current.dot == nil ? reached : reach(current.dot)
            if dotted != dot { dot = dotted }
            // The bubble moves only when the control really has, and once it is still: not with a press, nor out and
            // back with a chart that makes room for a moment.
            if Self.near(focus, goal, 14) {
                settling = nil
            } else if let there = settling, Self.near(there.frame, goal, 1) {
                if now - there.since > 0.3 {
                    settling = nil
                    withAnimation(Theme.spring) { focus = goal }
                }
            } else {
                settling = (goal, now)
            }
        } else if pointing {
            // Gone (a swipe back out of the chart): point at it again once it is back, or at the way there.
            if let lost = lostSince {
                if now - lost > 0.6 { retrace(current) }
            } else {
                lostSince = now
            }
        }
        let busy = touchedAt > 0 && now - touchedAt < 5
        if busy != handsOn { withAnimation(Theme.motion(.easeOut(duration: 0.15))) { handsOn = busy } }
        if !offersNext, now - since > 8, current.perform != nil {
            withAnimation(Theme.spring) { offersNext = true }
        }
    }

    /// A part of the highlight, with a little slack around it. All of it without one.
    private func reach(_ part: CoachMark?) -> CGRect {
        guard let part, let view = CoachMarkView.find(part), let frame = Self.frame(of: view) else { return goal }
        return frame.insetBy(dx: -6, dy: -6)
    }

    /// The control on screen went away before the step was done: back to the step that opens it, when its own control
    /// is showing, else wait for this one again.
    private func retrace(_ current: CoachStep) {
        if let earlier = steps[..<index].lastIndex(where: { entry in
            if case .step(let s) = entry, s.id == "lift" { return locate(s.target) != nil }
            return false
        }), current.tab == .progress {
            index = earlier
        }
        phase = .idle
        since = now
        fade()
        after(0.25) { if !self.ending { self.enter() } }
    }

    /// VoiceOver, or anything else that isn't a touch, can still change tabs: come back.
    private func keepTab(_ step: CoachStep, _ sample: AppModel) {
        guard sample.route.tab != step.tab, step.target != .tab(sample.route.tab) else { strayedSince = nil; return }
        guard let strayed = strayedSince else { strayedSince = now; return }
        guard now - strayed > 0.6 else { return }
        strayedSince = nil
        if step.tab != .workout || sample.sessionActive { sample.route.tab = step.tab }
    }

    // MARK: Finding a control

    private struct Found {
        let frame: CGRect
        let radius: CGFloat
        /// Its marker, for scrolling to it. Nil for a tab.
        var view: UIView?
    }

    /// `anywhere`: also one further up or down a page that is on screen, which can be scrolled to.
    private func locate(_ target: CoachStep.Target, anywhere: Bool = false) -> Found? {
        switch target {
        case .marks(let marks):
            let views = marks.compactMap(CoachMarkView.find)
            let frames = views.compactMap(Self.frame)
            if marks == [.finish], views.isEmpty { return barButton("Finish") }
            guard views.count == marks.count, frames.count == marks.count, let view = views.first else { return nil }
            let frame = frames.dropFirst().reduce(frames[0]) { $0.union($1) }
            if !onScreen(frame) {
                guard anywhere, frame.minX < size.width, frame.maxX > 0, let page = Self.page(of: view).flatMap(Self.frame),
                      page.intersection(CGRect(origin: .zero, size: size)).height > size.height / 2 else { return nil }
            }
            return Found(frame: frame, radius: view.radius, view: view)
        case .tab(let tab):
            return tabFrame(tab)
        }
    }

    private func onScreen(_ frame: CGRect) -> Bool { frame.intersects(CGRect(origin: .zero, size: size)) }

    /// Where a view is on screen this very frame, animations included.
    private static func frame(of view: UIView) -> CGRect? {
        guard let window = view.window else { return nil }
        guard let layer = view.layer.presentation(), let root = window.layer.presentation() else {
            return view.convert(view.bounds, to: nil)
        }
        return layer.convert(layer.bounds, to: root)
    }

    private static func near(_ a: CGRect, _ b: CGRect, _ slack: CGFloat) -> Bool {
        abs(a.minX - b.minX) < slack && abs(a.minY - b.minY) < slack
            && abs(a.maxX - b.maxX) < slack && abs(a.maxY - b.maxY) < slack
    }

    /// A button in the system's bar, which UIKit draws itself: the marker behind it is gone. Finish on an iPhone Duo.
    /// Known by its item's title; its accessibility label is only there while something like VoiceOver is on.
    private func barButton(_ title: String) -> Found? {
        guard let main, let root = main.rootViewController else { return nil }
        var pages = [root]
        var place: CGRect?
        while place == nil, let page = pages.popLast() {
            pages += page.children
            if let shown = page.presentedViewController, shown.presentingViewController === page { pages.append(shown) }
            guard page.viewIfLoaded?.window === main else { continue }
            let items = page.navigationItem.trailingItemGroups.flatMap(\.barButtonItems)
            place = items.first { $0.title == title || $0.style == .prominent }?.frame(in: main)
        }
        guard let place, !place.isNull, !place.isEmpty else { return nil }
        // The button there, and the glass around it.
        var button: UIView?
        Self.walk(main) { view in
            guard button == nil, view is UIControl, !view.isHidden else { return }
            if Self.near(view.convert(view.bounds, to: main), place, 2) { button = view }
        }
        guard var whole = button else {
            let frame = place.insetBy(dx: -5, dy: -5)
            return onScreen(frame) ? Found(frame: frame, radius: min(frame.width, frame.height) / 2) : nil
        }
        while let up = whole.superview, up.bounds.width >= whole.bounds.width, up.bounds.height >= whole.bounds.height,
              max(up.bounds.width, up.bounds.height) <= 64 { whole = up }
        guard let frame = Self.frame(of: whole), onScreen(frame) else { return nil }
        return Found(frame: frame, radius: min(frame.width, frame.height) / 2)
    }

    /// A tab's button. UIKit has no public way to ask for it, so: the bar's view that carries the item's identifier,
    /// else the one around its title, else its even share of the bar.
    private func tabFrame(_ tab: AppTab) -> Found? {
        if tabBar?.window == nil { tabBar = main.flatMap { Self.first(UITabBar.self, in: $0) } }
        guard let bar = tabBar, bar.window != nil, !bar.isHidden, let items = bar.items,
              let place = items.firstIndex(where: { $0.accessibilityIdentifier == "tab.\(tab.rawValue)" }),
              let whole = Self.frame(of: bar) else { return nil }
        let id = items[place].accessibilityIdentifier
        let title = items[place].title
        if whole.height > whole.width { return uprightTab(id: id, title: title) }
        var button: UIView?
        var label: UIView?
        Self.walk(bar) { view in
            guard view !== bar, !view.isHidden, view.alpha > 0.01, view.bounds.width > 20 else { return }
            if view.accessibilityIdentifier == id, view.bounds.width > (button?.bounds.width ?? 0) { button = view }
            if let text = view as? UILabel, text.text == title, label == nil { label = text }
        }
        if button == nil {
            // The item's button is the title's nearest ancestor tall enough to hold the icon too.
            var up = label?.superview
            while let view = up, view !== bar {
                if view.bounds.height >= 36, view.bounds.width < whole.width * 0.6 { button = view; break }
                up = view.superview
            }
        }
        if let button, let frame = Self.frame(of: button) {
            return Found(frame: frame, radius: min(frame.width, frame.height) / 2)
        }
        let share = whole.width / CGFloat(items.count)
        let frame = CGRect(x: whole.minX + share * CGFloat(place), y: whole.minY, width: share, height: min(whole.height, 56))
        return Found(frame: frame, radius: 26)
    }

    /// An iPhone Duo's tabs stand at the side. The bar is as high as the screen then, and the buttons are not in it but in
    /// a strip beside it.
    private func uprightTab(id: String?, title: String?) -> Found? {
        guard let main else { return nil }
        func fits(_ view: UIView) -> Bool {
            (30...90).contains(view.bounds.width) && (30...90).contains(view.bounds.height)
        }
        var named: UIView?
        var titled: UIView?
        Self.walk(main) { view in
            if named == nil, id != nil, view.accessibilityIdentifier == id, fits(view) { named = view }
            if titled == nil, let text = view as? UILabel, text.text == title {
                var up = text.superview
                while let around = up, !fits(around), around.bounds.width < 90 { up = around.superview }
                if let up, fits(up) { titled = up }
            }
        }
        guard let button = named ?? titled, let frame = Self.frame(of: button), onScreen(frame) else { return nil }
        return Found(frame: frame, radius: min(frame.width, frame.height) / 2)
    }

    private static func walk(_ view: UIView, _ visit: (UIView) -> Void) {
        visit(view)
        for child in view.subviews { walk(child, visit) }
    }

    private static func first<V: UIView>(_ type: V.Type, in view: UIView) -> V? {
        if let found = view as? V { return found }
        for child in view.subviews {
            if let found = first(type, in: child) { return found }
        }
        return nil
    }

    /// The page a control is on, if it scrolls up and down: not a strip of tiles that goes sideways.
    private static func page(of view: UIView) -> UIScrollView? {
        var up = view.superview
        while let ancestor = up {
            if let scroll = ancestor as? UIScrollView, scroll.isScrollEnabled {
                let inset = scroll.adjustedContentInset
                if scroll.contentSize.height + inset.top + inset.bottom > scroll.bounds.height + 1 { return scroll }
            }
            up = ancestor.superview
        }
        return nil
    }

    /// Scrolls the page so the control stands clear of the bars, a little above the middle; one too tall for that starts
    /// right under the top bar. False when it already does.
    private func bringIntoView(_ view: UIView, _ frame: CGRect) -> Bool {
        guard let scroll = Self.page(of: view) else { return false }
        let top = insets.top + 52
        let bottom = size.height - max(insets.bottom, 24) - 64
        guard frame.minY < top || frame.maxY > bottom else { return false }
        let inset = scroll.adjustedContentInset
        let most = max(-inset.top, scroll.contentSize.height - scroll.bounds.height + inset.bottom)
        let wanted = scroll.contentOffset.y
            + (frame.height < bottom - top ? max(frame.midY - (top + bottom) * 0.45, frame.maxY - bottom) : frame.minY - top)
        let y = min(most, max(-inset.top, wanted))
        guard abs(y - scroll.contentOffset.y) > 1 else { return false }
        scrolling = (scroll, y)
        scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: y), animated: !Theme.reduceMotion)
        return true
    }

    // MARK: The highlight

    /// Past every edge of the screen: nothing is dimmed.
    private var opened: CGRect { CGRect(origin: .zero, size: size).insetBy(dx: -40, dy: -40) }

    /// `ahead`: how far the page still has to scroll under the control.
    private func aim(_ found: Found, ahead: CGFloat = 0) {
        let pad: CGFloat = 6
        goal = found.frame.offsetBy(dx: 0, dy: -ahead).insetBy(dx: -pad, dy: -pad)
        goalRadius = min(found.radius + pad, min(goal.width, goal.height) / 2)
    }

    /// Opens the highlight up until the whole screen is clear.
    private func open() {
        goal = opened
        goalRadius = 60
        goalDim = 0
        arrived = false
    }

    private func jump(to rect: CGRect, radius: CGFloat, dim: Double) {
        goal = rect
        goalRadius = radius
        goalDim = dim
        edges.jump(to: Self.values(rect, radius))
        edges.jump(dim: dim)
        hole = rect
        holeRadius = radius
        self.dim = dim
        arrived = true
    }

    private static func values(_ rect: CGRect, _ radius: CGFloat) -> [CGFloat] {
        [rect.minX, rect.minY, rect.maxX, rect.maxY, radius]
    }

    private func glide(_ elapsed: CFTimeInterval) {
        let wanted = Self.values(goal, goalRadius)
        // A control that jumps to a new place is caught up with; one that moves is followed exactly.
        if arrived, !Self.near(goal, hole, 24) { arrived = false }
        if arrived || Theme.reduceMotion {
            edges.jump(to: wanted)
        } else {
            edges.step(to: wanted, elapsed, response: 0.4)
            if Self.near(goal, edges.rect, 0.4) { arrived = true }
        }
        edges.step(dim: goalDim, elapsed, response: 0.32)
        // Only what changed is told to the overlay, so a still highlight draws nothing.
        if edges.rect != hole { hole = edges.rect }
        if edges.radius != holeRadius { holeRadius = edges.radius }
        if edges.dim != dim { dim = edges.dim }
    }
}

/// Follows a value without ever jumping, whatever happens to where it is headed: a spring with no bounce, worked out
/// exactly for each frame so a dropped frame changes nothing.
private struct Glide {
    private var value: [CGFloat] = [0, 0, 0, 0, 0]
    private var speed: [CGFloat] = [0, 0, 0, 0, 0]
    private(set) var dim: Double = 0
    private var dimSpeed: Double = 0

    var rect: CGRect { CGRect(x: value[0], y: value[1], width: value[2] - value[0], height: value[3] - value[1]) }
    var radius: CGFloat { max(0, value[4]) }

    mutating func jump(to target: [CGFloat]) {
        value = target
        speed = [0, 0, 0, 0, 0]
    }

    mutating func jump(dim target: Double) {
        dim = target
        dimSpeed = 0
    }

    mutating func step(to target: [CGFloat], _ elapsed: Double, response: Double) {
        for i in value.indices {
            let (x, v) = Self.move(Double(value[i]), Double(speed[i]), Double(target[i]), elapsed, response)
            value[i] = x
            speed[i] = v
        }
    }

    mutating func step(dim target: Double, _ elapsed: Double, response: Double) {
        guard dim != target else { return }
        (dim, dimSpeed) = Self.move(dim, dimSpeed, target, elapsed, response)
        if abs(dim - target) < 0.002 { jump(dim: target) }
    }

    private static func move(_ x: Double, _ v: Double, _ target: Double, _ t: Double, _ response: Double) -> (Double, Double) {
        let w = 2 * Double.pi / response
        let away = x - target
        let c = v + w * away
        let fade = exp(-w * t)
        return (target + (away + c * t) * fade, (v - w * c * t) * fade)
    }
}

/// `CADisplayLink` wants an Objective-C target, and holds on to it.
private final class Ticker: NSObject {
    private let run: (CADisplayLink) -> Void
    init(_ run: @escaping (CADisplayLink) -> Void) { self.run = run }
    @objc func fire(_ link: CADisplayLink) { run(link) }
}

/// The walkthrough's own window, over everything the app shows, cards included. It takes every touch except on the
/// highlighted control, which goes to the app as if nothing were above it.
private final class CoachWindow: UIWindow {
    override var canBecomeKey: Bool { false }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if Walkthrough.shared.lets(point) { return nil }
        return super.hitTest(point, with: event) ?? self
    }
}
