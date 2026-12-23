import SwiftUI
import UIKit

/// The app's own card over a dimmed screen: a full-screen cover with a clear background and a card at the
/// bottom, the same idea as the plan card. Not a system sheet.
///
/// The card slides up when it opens and slides away when it closes, whichever way it is closed (the grabber, a
/// tap outside, a button on the card, or the owner clearing its state): `closing` comes from the owner, which
/// keeps the cover up until the slide has finished.
struct CardStage<Card: View>: View {
    var tall = false
    /// How dark the screen behind gets. Nil: 0.72 in Dark; lighter in Light, where the clock above a tall card is
    /// black and could hardly be read on the dark gray.
    var backdropOpacity: Double?
    @Environment(\.colorScheme) private var scheme
    /// The owner is closing the card: slide it away.
    var closing = false
    /// False for a card with its own scrolling or scrubbing: only its top edge drags it away then.
    var swipeAnywhere = true
    /// False for a screen with unsaved edits (Edit workout, a plan): only its own buttons close it, so a drag or a
    /// stray tap can't skip its Discard changes? question. The grabber is hidden.
    var dragToClose = true
    /// A tall card that stops short of the top of the screen by this much, so the page shows dimmed above it: a
    /// very large card rather than a whole screen (the plan editor).
    var topGap: CGFloat = 0
    let onDismiss: () -> Void
    /// Closes the card and runs this once it is gone (`dismiss { … }`).
    var onDismissThen: (@escaping () -> Void) -> Void = { $0() }
    /// The card has landed: the page behind it can change unseen.
    var onOpened: () -> Void = {}
    /// The slide away begins now.
    var onLeaving: () -> Void = {}
    /// The slide away has finished: the owner can take the cover down.
    var onClosed: () -> Void = {}
    @ViewBuilder var card: () -> Card
    @State private var visible = false
    /// The card opens the keypad as it appears (`ridesKeyboard()`): the two rise together.
    @State private var rides = false
    @State private var cardHeight: CGFloat = 0
    /// The card lays itself out around the crease (`spansFold()`), so it gets both halves.
    @State private var spans = false
    /// The card's page moves for its keypad by itself (`movesForKeypad()`): nothing is held for it here.
    @State private var movesItself = false
    /// The slide away, run here inside the cover. Animated from the owner's side (`closing` changing in its
    /// transaction), nothing moved: the change didn't carry an animation into the cover, and the owner's completion
    /// fired at once with nothing animating, so the cover came down in one frame and the card just vanished.
    @State private var leaving = false
    /// How far the finger has pulled the card down. A drag that closes the card leaves it there, and the slide away
    /// starts from where the finger let go. One value for both: with a drag offset that reset itself and a copy of it
    /// for the slide, the slide found nothing to move and the card vanished as the finger lifted.
    @State private var pull: CGFloat = 0
    /// A finger is on the card. Also ends when the system takes the touch away, which the drag's own end never tells.
    @GestureState private var dragging = false
    /// The drag that just ended closes the card.
    @State private var letGo = false
    /// How fast the finger was going then, points a second.
    @State private var speed: CGFloat = 0
    /// The whole screen's height, a keypad included.
    @State private var screenHeight: CGFloat = 700
    /// How far above the bottom of the screen the card stands: on the keypad, on the crease of a half-open Duo, or on
    /// the home indicator's strip.
    @State private var stands: CGFloat = 0
    /// Where it stood as it began to leave, kept until it is gone: the keypad gives its room back in one frame, and
    /// the card dropped by the keypad's height, stood there while the keypad started down, and only then slid away.
    @State private var held: CGFloat?
    /// Where the finger was when the card began to follow it.
    @State private var grip = CardGrip()
    /// The card's say on a drag or a tap outside closing it (`cardCloseGuard`): a card with unsaved edits asks first.
    @State private var closeGuard = CardCloseGuard()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.verticalSizeClass) private var vSize

    private var shown: Bool { visible && !leaving }

    /// How far below its place the card waits off screen. One that rises with the keypad waits just under the edge:
    /// from any further down it ran late and came out over the keypad only once the keypad had landed.
    private func hiddenOffset(_ geo: GeometryProxy, _ insets: EdgeInsets) -> CGFloat {
        // The whole screen's height: it doesn't change as the keypad leaves, half way through the slide.
        guard !leaving else { return geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom + 60 }
        guard rides, cardHeight > 0 else { return geo.size.height + 60 }
        return cardHeight + insets.bottom + 60
    }
    /// iPad or a foldable's open screen (regular both ways): a tall card floats in the middle with all four corners
    /// rounded, like Apple's sheets there, instead of running the full height of a big screen. Short cards stay on
    /// the bottom edge, where they sit on the keypad. Same views either way, so opening or closing a foldable with a
    /// card up keeps what is typed in it.
    private var floats: Bool { tall && hSize == .regular && vSize == .regular }
    /// What the keypad under a tall card gave back as the card began to leave. The card runs on down through it and only
    /// its contents keep their place: left as room under the card, it was a hole as high as the keypad, with the page
    /// moving in it and the card cut off straight above.
    private func strip(_ geo: GeometryProxy, _ insets: EdgeInsets) -> CGFloat {
        guard tall, !floats, !movesItself, insets.bottom == 0, let held else { return 0 }
        return max(0, held - geo.safeAreaInsets.bottom)
    }
    /// A form uses the width of its content. On an active fold keep a single
    /// task on one usable surface, including when the keyboard is present.
    private func cardInsets(_ geo: GeometryProxy) -> EdgeInsets {
        let size = geo.size
        var insets = EdgeInsets()
        switch Fold.of(geo) {
        case .vertical(let fold) where !spans && max(fold.minX, size.width - fold.maxX) >= 340:
            if fold.minX >= size.width - fold.maxX {
                insets.trailing = max(0, size.width - fold.minX)
            } else {
                insets.leading = max(0, fold.maxX)
            }
        case .horizontal(let fold) where !spans && fold.minY >= 330:
            if size.height - fold.maxY >= 360 {
                insets.top = max(0, fold.maxY)
            } else {
                insets.bottom = max(0, size.height - fold.minY)
            }
        default:
            let gap = geo.safeAreaInsets.trailing - geo.safeAreaInsets.leading
            if size.width - abs(gap) >= 640 {
                insets.leading = max(0, gap)
                insets.trailing = max(0, -gap)
            }
        }
        // A tall card down to the bottom of the screen: `strip`.
        if let held, !tall || floats || insets.bottom > 0 {
            insets.bottom = max(insets.bottom, held - geo.safeAreaInsets.bottom)
        }
        return insets
    }

    var body: some View {
        GeometryReader { geo in
            let insets = cardInsets(geo)
            let height = geo.size.height - insets.top - insets.bottom
            let width = geo.size.width - insets.leading - insets.trailing
            let short = height < 700
            let screen = geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom
            ZStack(alignment: floats ? .center : .bottom) {
                // Lightens with the card, by the same distance as the card's offset below. By the whole screen's height:
                // the room above a number pad alone grows as the pad leaves, and the page dimmed again with it.
                Color.black.opacity(shown ? (backdropOpacity ?? (scheme == .dark ? 0.72 : 0.4))
                                        * (1 - min(1, pull / max(screen, 1))) : 0)
                    .ignoresSafeArea()
                    .onTapGesture { if dragToClose, closeGuard.allows() { onDismiss() } }
                    .accessibilityLabel("Close")
                    .accessibilityAddTraits(.isButton)
                VStack(spacing: 0) {
                    if tall {
                        grabber
                            .opacity(dragToClose ? 1 : 0)
                            .frame(maxWidth: .infinity, minHeight: floats && short ? 26 : 42)
                            .background {
                                UnevenRoundedRectangle(topLeadingRadius: Theme.radiusLarge, topTrailingRadius: Theme.radiusLarge)
                                    .fill(Theme.background)
                            }
                            .contentShape(Rectangle())
                            .gesture(dismissDrag, isEnabled: dragToClose)
                    }
                    // A tall card is a whole screen: always opaque, down to the bottom edge, whatever it holds.
                    card()
                        .background {
                            if tall {
                                UnevenRoundedRectangle(bottomLeadingRadius: floats ? 26 : 0,
                                                       bottomTrailingRadius: floats ? 26 : 0)
                                    .fill(Theme.background)
                                    .ignoresSafeArea(edges: floats ? [] : .bottom)
                            }
                        }
                        // Close and Done buttons inside the card slide it away too (see `CloseCard`).
                        .environment(\.cardClose, CardCloseAction(run: onDismiss, then: onDismissThen))
                        .environment(\.cardCloseGuard, closeGuard)
                        .environment(\.cardTall, tall)
                        // On a table only the half above the crease is the card's, and the keypad is under it.
                        .environment(\.cardShort,
                                     screen < 720 || (!spans && Fold.of(geo).above != nil))
                }
                // Floating on an iPad, the card needs the hairline the short cards have and a shadow, or its edge is
                // lost against the page behind.
                .overlay {
                    if floats {
                        RoundedRectangle(cornerRadius: 26, style: .continuous)
                            .strokeBorder(Theme.text.opacity(0.16), lineWidth: 1)
                            .allowsHitTesting(false)
                    }
                }
                .background {
                    if floats {
                        RoundedRectangle(cornerRadius: 26, style: .continuous)
                            .fill(Theme.background)
                            .shadow(color: .black.opacity(0.35), radius: 30, y: 12)
                    }
                }
                .safeAreaPadding(.bottom, strip(geo, insets))
                // On an open iPhone Duo down to just under the page's own buttons, or their lower edge shows as a line.
                .frame(maxWidth: floats ? min(780, max(0, width - 24)) : 640,
                       maxHeight: tall ? max(0, floats ? min(height - (short ? 16 : 64), 900) : height - topGap) : nil,
                       alignment: .bottom)
                // A short card carries the grabber on itself, in its top padding.
                .overlay(alignment: .top) {
                    if !tall {
                        grabber
                            .frame(maxWidth: .infinity, minHeight: 20)
                            .contentShape(Rectangle())
                            .gesture(dismissDrag)
                    }
                }
                .simultaneousGesture(dismissDrag, isEnabled: !tall && swipeAnywhere && dragToClose)
                .opacity(shown || !reduceMotion ? 1 : 0)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { cardHeight = $0 }
                // The card moves as one piece: a text in it with an animation of its own (the bar loader's sum) took
                // its place on the page by that one, ahead of the card.
                .geometryGroup()
                .offset(y: shown ? pull : (reduceMotion ? 0 : hiddenOffset(geo, insets)))
                .frame(maxWidth: .infinity, alignment: .bottom)
                .padding(insets)
            }
        }
        .onGeometryChange(for: CGFloat.self) { geo in
            geo.safeAreaInsets.bottom + cardInsets(geo).bottom
        } action: { stands = $0 }
        .onGeometryChange(for: CGFloat.self) { geo in
            geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom
        } action: { screenHeight = $0 }
        .onChange(of: closing, initial: true) { _, now in
            if now {
                guard held == nil else { return }
                held = stands
                // On the next turn: put away from inside this update, the keypad moved without its animation.
                DispatchQueue.main.async {
                    // Reopened in between.
                    guard held != nil, !leaving else { return }
                    // Put the keypad away as the slide starts, so it slides down with the card. Left up, it stayed
                    // until the cover came down and then vanished in one frame.
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    // That, and what the button changed on the page behind (a saved set in a long log), can hold up
                    // the next frame. A slide started before it ran on unseen meanwhile: the card was gone when the
                    // frame came.
                    CalmFrame.run { leave() }
                }
            } else if held != nil {
                // Reopened while sliding away: back where it belongs.
                letGo = false
                speed = 0
                withAnimation(reduceMotion ? .easeOut(duration: 0.15) : CardMotion.open) {
                    leaving = false
                    held = nil
                    pull = 0
                }
            }
        }
        .onChange(of: dragging) { _, on in
            guard !on else { return }
            // The touch was taken away mid-drag (a call, a system gesture): the card goes back up. A drag that ended by
            // itself has decided by the next turn.
            DispatchQueue.main.async { if !dragging, !letGo { springBack() } }
        }
        .onPreferenceChange(CardRidesKeyboard.self) { rides = $0 }
        .onPreferenceChange(CardSpansFold.self) { spans = $0 }
        .onPreferenceChange(CardMovesForKeypad.self) { movesItself = $0 }
        .onAppear {
            // One turn of the run loop first, so the card's `ridesKeyboard()` has been read. The card is still off
            // screen until then.
            DispatchQueue.main.async {
                guard rides, !reduceMotion else {
                    // What the card builds as it appears is drawn first, off screen. A whole page (the finish summary)
                    // stopped the slide half way while it was laid out.
                    CalmFrame.run { open(reduceMotion ? .easeOut(duration: 0.15) : tall ? CardMotion.openTall : CardMotion.open) }
                    return
                }
                // The keypad says when it starts (below). None comes with a hardware keyboard: the card opens alone.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { open(CardMotion.open) }
            }
        }
        // Started before the keypad was ready, the screen dimmed, stood still while the keypad loaded, and the card
        // came after it. Started with it, the keypad, the card on it and the dimming move as one.
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { note in
            let end = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect ?? .zero
            if !reduceMotion, end.height > 0 { open(CardMotion.keypad) }
        }
    }

    private func leave() {
        // Reopened in between.
        guard held != nil, !leaving else { return }
        onLeaving()
        withAnimation(reduceMotion ? .easeOut(duration: 0.15)
                                   : letGo ? CardMotion.letGo(at: speed, over: screenHeight + 60 - pull)
                                   : CardMotion.close) {
            leaving = true
        } completion: {
            if leaving { onClosed() }
        }
    }

    private func open(_ animation: Animation) {
        guard !visible else { return }
        withAnimation(animation) { visible = true } completion: { onOpened() }
    }

    private var grabber: some View {
        Capsule()
            .fill(Theme.mid)
            .frame(width: 36, height: 5)
            .accessibilityLabel("Dismiss")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onDismiss() }
            .accessibilityHidden(!dragToClose)
    }

    private var dismissDrag: some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .updating($dragging) { _, on, _ in on = true }
            .onChanged { value in
                guard !letGo else { return }
                // In a transaction of its own. In the gesture's, the system tracks the card's speed from one touch to
                // the next and hands it to the animation after it: two touches in one frame made it ten times the
                // finger's, and a flicked card was off the screen in one frame.
                withTransaction(Transaction()) { pull = grip.follow(value) }
            }
            .onEnded { value in
                guard !letGo else { return }
                let travel = value.translation.height
                let flick = travel >= 38 && value.velocity.height > 520
                // Unsaved edits: the card springs back and asks (its Discard changes? card) instead of closing.
                guard !closing, grip.holds, travel >= 84 || flick, closeGuard.allows() else { return springBack() }
                letGo = true
                speed = value.velocity.height
                onDismiss()
            }
    }

    private func springBack() {
        guard pull > 0 else { return }
        withAnimation(.smooth(duration: 0.24)) { pull = 0 }
    }
}

/// Runs something on the first frame that comes on time, so an animation doesn't start under work that holds up the
/// frames after it. One or two frames on a phone with nothing to do; after a few late ones it goes ahead anyway.
final class CalmFrame: NSObject {
    private let then: () -> Void
    private var last = CACurrentMediaTime()
    private var late = 0

    static func run(_ then: @escaping () -> Void) {
        // The display link keeps its target until it is stopped.
        CADisplayLink(target: CalmFrame(then), selector: #selector(frame)).add(to: .main, forMode: .common)
    }

    private init(_ then: @escaping () -> Void) { self.then = then }

    @objc private func frame(_ link: CADisplayLink) {
        let now = CACurrentMediaTime()
        defer { last = now }
        if now - last > 0.028, late < 5 { late += 1; return }
        link.invalidate()
        then()
    }
}

/// The keypad on screen, whoever brought it up.
enum Keypad {
    /// Puts the keypad away and runs `then` once it is gone: for a card that opens over a field being typed in. Left to
    /// the system, the field gets the keypad back as that card closes, and when both close (Delete set, Discard changes)
    /// it flashed over the page behind. Opened while the keypad was still leaving, the card stood too high and dropped.
    static func away(then: @escaping () -> Void) { KeypadWatch.shared.away(then) }

    /// Before the first keypad.
    static func watch() { _ = KeypadWatch.shared }
}

private final class KeypadWatch: NSObject {
    static let shared = KeypadWatch()
    /// On screen, on its way down included.
    private var up = false
    private var waiting: (() -> Void)?

    override private init() {
        super.init()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(shows(_:)), name: UIResponder.keyboardWillShowNotification, object: nil)
        center.addObserver(self, selector: #selector(gone), name: UIResponder.keyboardDidHideNotification, object: nil)
    }

    func away(_ then: @escaping () -> Void) {
        guard waiting == nil else { waiting = then; return }
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        guard up else { return then() }
        waiting = then
        // Whatever becomes of the keypad, the card opens.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.run() }
    }

    @objc private func shows(_ note: Notification) {
        // On a fold or a turn iOS says so with no height: only a height is a keypad.
        let end = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect ?? .zero
        if end.height > 0 { up = true }
    }

    @objc private func gone() {
        up = false
        run()
    }

    private func run() {
        let now = waiting
        waiting = nil
        now?()
    }
}

/// How far a drag has pulled the card down.
///
/// The card follows only once the drag goes more down than sideways (a sideways one is a text cursor), and from
/// there it keeps following: a thumb swings in an arc, and a drag that turned a little sideways used to drop the
/// card back to the top in one frame. The pull counts from that point, so the card never jumps to the finger.
private final class CardGrip {
    private var start = CGPoint.zero
    /// The finger's travel when the card took hold; nil while it hasn't. A new touch starts over, so a drag the
    /// system cancelled leaves nothing behind.
    private var from: CGFloat?
    var holds: Bool { from != nil }

    func follow(_ drag: DragGesture.Value) -> CGFloat {
        if drag.startLocation != start {
            start = drag.startLocation
            from = nil
        }
        let down = drag.translation.height
        if from == nil {
            guard down > abs(drag.translation.width) else { return 0 }
            from = down
        }
        return max(0, down - (from ?? 0))
    }
}

/// Set by a card that must ask before a drag or a tap outside closes it. `allows()` runs the card's check, which
/// shows its own question and answers false when there is something to lose.
final class CardCloseGuard {
    var check: (() -> Bool)?
    func allows() -> Bool { check?() ?? true }
}

private struct CardCloseGuardKey: EnvironmentKey {
    static let defaultValue: CardCloseGuard? = nil
}

extension EnvironmentValues {
    var cardCloseGuard: CardCloseGuard? {
        get { self[CardCloseGuardKey.self] }
        set { self[CardCloseGuardKey.self] = newValue }
    }
}

private struct CardCloseGuardSetter: ViewModifier {
    @Environment(\.cardCloseGuard) private var closeGuard
    let check: () -> Bool
    func body(content: Content) -> some View {
        content.onAppear { closeGuard?.check = check }
    }
}

extension View {
    /// A drag down or a tap outside asks `check` first; false keeps the card up (the check shows its own question).
    /// The card's own Close and Cancel buttons are not affected.
    func cardCloseGuard(_ check: @escaping () -> Bool) -> some View {
        modifier(CardCloseGuardSetter(check: check))
    }
}

extension View {
    /// A page with no text field of its own: a keypad is only ever a card's, over it. Making room for that one, the
    /// page behind shrank its numbers and moved in one frame, and again as the card closed.
    func staysPutBehindCards() -> some View { ignoresSafeArea(.keyboard, edges: .bottom) }
}

extension EnvironmentValues {
    /// The screen a card is on is short (an iPhone Duo closed is 678 pt, less than any other iPhone the app runs
    /// on once the keypad is up): a card that stands on the keypad takes its smaller form. The whole screen's
    /// height, so it doesn't change as the keypad comes and goes.
    @Entry var cardShort = false
    /// Inside a tall card: a page there begins under the card's grabber, not at the top of the screen.
    @Entry var cardTall = false
}

/// Closes the card a view sits in by sliding it away, the same as the grabber does.
struct CardCloseAction {
    let run: () -> Void
    let then: (@escaping () -> Void) -> Void
}

/// What a card changes on the page behind it, run once: when the card is gone, or before if it can't wait.
private final class CardChange {
    private var work: (() -> Void)?
    init(_ work: @escaping () -> Void) { self.work = work }
    func run() {
        let now = work
        work = nil
        now?()
    }
}

private struct CardCloseKey: EnvironmentKey {
    static let defaultValue: CardCloseAction? = nil
}

extension EnvironmentValues {
    /// Set by the card a view sits in; nil outside a card (and reset inside a system sheet).
    var cardClose: CardCloseAction? {
        get { self[CardCloseKey.self] }
        set { self[CardCloseKey.self] = newValue }
    }
}

/// What a card's Close, Done or Cancel button calls: `@CloseCard private var dismiss`, then `dismiss()`.
///
/// The system's `dismiss` takes the card's full-screen cover down at once, with no slide (the cover is presented
/// without the system's animation so the card's own slide is what's seen). In a card this runs the card's own
/// close instead, so it slides away; anywhere else it is the system's dismiss.
@propertyWrapper
struct CloseCard: DynamicProperty {
    @Environment(\.dismiss) private var system
    @Environment(\.cardClose) private var card

    var wrappedValue: Action { Action(card: card, system: system) }

    struct Action {
        let card: CardCloseAction?
        let system: DismissAction

        func callAsFunction() {
            if let card { card.run() } else { system() }
        }

        /// Closes the card, then runs `change`: what it does to the page behind is seen there. Run as the card left, it
        /// held up the frames of the slide (the log is worked out again and the page laid out for its animation): the
        /// card stood still after the tap and was gone in two or three steps.
        func callAsFunction(then change: @escaping () -> Void) {
            if let card { card.then(change) } else { change(); system() }
        }
    }
}

/// For a card made in its owner's body, where `@CloseCard` would be the owner's own: hands it the card's close.
struct ClosesCard<Content: View>: View {
    @CloseCard private var dismiss
    @ViewBuilder let content: (CloseCard.Action) -> Content
    var body: some View { content(dismiss) }
}

extension View {
    /// For a system sheet presented from inside a card: its own `dismiss` closes the sheet, not the card under it.
    func outsideCard() -> some View {
        environment(\.cardClose, nil)
    }
}

/// How every card moves: one curve in, one curve out.
/// Set by a card that brings up the keypad as it opens (the number pads, the notes): see `CardStage`.
struct CardRidesKeyboard: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

/// Set by a card that keeps clear of a half-open Duo's crease by itself: see `CardStage`.
struct CardSpansFold: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

/// Set by a tall card whose page takes no room from the keypad's safe area: see `CardStage`.
struct CardMovesForKeypad: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

extension View {
    /// This tall card's page makes room for the keypad by itself.
    func movesForKeypad(_ on: Bool = true) -> some View { preference(key: CardMovesForKeypad.self, value: on) }

    /// This card uses both halves of a half-open Duo, with its own gap on the crease, instead of one half.
    func spansFold(_ on: Bool = true) -> some View { preference(key: CardSpansFold.self, value: on) }

    /// This card focuses a text field as it opens, so it waits for the keypad and rises with it.
    func ridesKeyboard() -> some View { preference(key: CardRidesKeyboard.self, value: true) }
}

enum CardMotion {
    static let open = Animation.spring(duration: 0.38, bounce: 0.08)
    /// A tall card has the whole screen to cross: at the short cards' pace it came up in a few big steps, and it has no
    /// room to spring past its place.
    static let openTall = Animation.smooth(duration: 0.46)
    /// The keypad's own curve.
    static let keypad = Animation.smooth(duration: 0.34)
    static let close = Animation.smooth(duration: 0.26)

    /// `close` for a card let go at `speed` with `distance` still to go: it goes on at the finger's speed and gathers
    /// pace. A curve, because a spring takes over whatever speed the system has tracked.
    static func letGo(at speed: CGFloat, over distance: CGFloat) -> Animation {
        let duration = 0.26
        // The curve's slope at its start, where 1 is the whole distance in the whole time.
        let slope = min(1, max(0, speed) * duration / max(distance, 200))
        return .timingCurve(0.3, 0.3 * slope, 0.4, 1, duration: duration)
    }
}

/// Presents a card and owns its closing. The cover itself appears and disappears without the system's
/// animation; the card's own slide is what is seen. However the card is closed (`dismiss()`, the owner clearing
/// its state, the grabber, a tap outside) the cover stays up until the slide away has finished.
private struct CardCoverModifier<Item, Card: View>: ViewModifier {
    /// What the owner wants shown now; nil for nothing.
    let item: Item?
    let id: AnyHashable?
    let tall: (Item) -> Bool
    var backdropOpacity: Double?
    /// False for a card that scrolls: only its top edge drags it away.
    var swipeAnywhere: (Item) -> Bool = { _ in true }
    var dragToClose = true
    var topGap: CGFloat = 0
    var onOpened: () -> Void = {}
    /// The page makes no room for a keypad while the card is up (`pageStays`).
    var pageStays = false
    /// Clears the owner's state.
    let clear: () -> Void
    @ViewBuilder let card: (Item) -> Card

    /// What is on screen: kept through the slide away, after the owner's state is already cleared.
    @State private var shown: Item?
    @State private var shownID: AnyHashable?
    @State private var presented = false
    @State private var closing = false
    /// Counts closings, so a late fallback from an earlier one can't cut a later slide short.
    @State private var closings = 0
    /// What the card that is closing changes once it is gone.
    @State private var change: CardChange?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.cardModel) private var cardModel

    func body(content: Content) -> some View {
        content
            .ignoresSafeArea(pageStays && presented ? .keyboard : [], edges: .bottom)
            .fullScreenCover(isPresented: Binding(get: { presented && duoModel == nil }, set: { if !$0 { close() } })) {
                stage.presentationBackground(.clear)
            }
            .background {
                if let duoModel { DuoCover(cover: presented ? stage : nil, model: duoModel, gone: close) }
            }
            .transaction(value: presented) { $0.disablesAnimations = true }
            .onChange(of: id, initial: true) { _, new in sync(new) }
            // Leaving the app right after Save: saved now, not when the slide is over.
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
                change?.run()
            }
    }

    /// Set on an iPhone Duo, where `DuoCover` presents the card.
    private var duoModel: AppModel? { DuoCoverHost.needed ? cardModel : nil }

    @ViewBuilder private var stage: some View {
        if let value = item ?? shown {
            CardStage(tall: tall(value), backdropOpacity: backdropOpacity, closing: closing,
                      swipeAnywhere: swipeAnywhere(value), dragToClose: dragToClose, topGap: topGap, onDismiss: close,
                      onDismissThen: close(then:), onOpened: onOpened, onLeaving: { fallback(after: 0.8) }, onClosed: finishClosing) {
                card(value)
                    .id(shownID)
                    .transition(.opacity)
            }
        }
    }

    /// The owner's state changed.
    private func sync(_ new: AnyHashable?) {
        if let new, let item {
            if presented {
                // One card to the next (or reopened while sliding away): swap in place.
                change?.run()
                change = nil
                withAnimation(reduceMotion ? nil : Theme.snappy) {
                    shown = item
                    shownID = new
                    closing = false
                }
            } else {
                change = nil
                shown = item
                shownID = new
                closing = false
                presented = true
            }
        } else if presented, !closing {
            slideAway()
        }
    }

    /// Closed from the card: the grabber, a tap outside, or `dismiss()`.
    private func close() {
        guard presented, !closing else { return }
        slideAway()
        clear()
    }

    /// As above, with a change to the page behind for when the card is gone.
    private func close(then work: @escaping () -> Void) {
        // One each time it is open: a second tap on Save changes nothing. A card already on its way still saves.
        guard presented, change == nil else { return }
        let change = CardChange(work)
        self.change = change
        close()
        // Whatever becomes of the card, what it saves is saved.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { change.run() }
    }

    /// The card slides itself away (`CardStage` sees `closing`) and calls `finishClosing` when it is off screen.
    private func slideAway() {
        closing = true
        fallback(after: 2)
    }

    /// In case the card never gets to run its slide (the cover is already going): don't leave it up. Counted again
    /// from when the slide begins: while the app is busy with what the card changed, it cut the slide off.
    private func fallback(after seconds: TimeInterval) {
        closings += 1
        let this = closings
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { if closings == this { finishClosing() } }
    }

    private func finishClosing() {
        // Reopened while it was sliding: leave it up.
        // `closing` and `shown` stay as they are until the next opening, so the card cannot flash back in
        // the frame the cover goes away.
        guard closing, presented else { return }
        presented = false
        if let change { CalmFrame.run { change.run() } }
    }
}

extension EnvironmentValues {
    /// The model of the screen a card opens from, for the cards UIKit presents (`DuoCover`): they get nothing from the
    /// page by themselves.
    @Entry var cardModel: AppModel?
}

extension View {
    /// What the app's root, each tab and each card UIKit presents hand to the views in them.
    func gives(_ model: AppModel) -> some View {
        environmentObject(model).environment(model.route).environment(\.cardModel, model)
    }
}

/// A card's clear cover, presented by UIKit, on an iPhone Duo only. In SwiftUI's own full-screen cover iOS gives every
/// text field an empty bar over the keypad, and with one there an open Duo takes the keypad off the screen in one frame
/// as the card closes, where every other iPhone slides it away. Measured: gone after 0.04 s, 0.4 s presented like this.
private struct DuoCover<Cover: View>: UIViewRepresentable {
    /// Nil while the card is closed.
    let cover: Cover?
    let model: AppModel
    /// The cover was taken down from outside (the walkthrough changes the app's screens).
    let gone: () -> Void

    func makeUIView(context: Context) -> DuoCoverAnchor {
        let anchor = DuoCoverAnchor()
        anchor.isUserInteractionEnabled = false
        anchor.isAccessibilityElement = false
        return anchor
    }

    func updateUIView(_ anchor: DuoCoverAnchor, context: Context) {
        anchor.gone = gone
        guard let cover else { return anchor.lower() }
        // A SwiftUI cover takes these over from the page.
        let root = AnyView(cover
            .gives(model)
            .tint(Theme.text)
            .scrollIndicators(.hidden, axes: .vertical)
            .scrollEdgeEffectHidden(true, for: .top)
            .environment(\.barsOnSide, context.environment.barsOnSide)
            .dynamicTypeSize(context.environment.dynamicTypeSize))
        // With the animation the page changes with: one card giving way to the next fades over.
        withTransaction(context.transaction) {
            anchor.raise(root, look: context.environment.colorScheme == .dark ? .dark : .light)
        }
    }

    static func dismantleUIView(_ anchor: DuoCoverAnchor, coordinator: ()) { anchor.lower() }
}

private final class DuoCoverHost: UIHostingController<AnyView> {
    var gone: (() -> Void)?

    /// Open or closed, a Duo's screens are far less tall for their width than any other iPhone's.
    @MainActor static var needed: Bool {
        if let known { return known }
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        guard UIDevice.current.userInterfaceIdiom == .phone, let size = scene?.screen.bounds.size else { return false }
        let duo = max(size.width, size.height) < 1.6 * min(size.width, size.height)
        known = duo
        return duo
    }
    @MainActor private static var known: Bool?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed { gone?() }
    }
}

/// Stands behind the page a card opens from: its controller presents the card.
private final class DuoCoverAnchor: UIView {
    var gone: () -> Void = {}
    private var host: DuoCoverHost?

    func raise(_ root: AnyView, look: UIUserInterfaceStyle) {
        if let host {
            host.rootView = root
            if host.overrideUserInterfaceStyle != look { host.overrideUserInterfaceStyle = look }
            return
        }
        let host = DuoCoverHost(rootView: root)
        host.modalPresentationStyle = .overFullScreen
        host.overrideUserInterfaceStyle = look
        host.gone = { [weak self] in self?.gone() }
        self.host = host
        present(host)
    }

    func lower() {
        guard let host else { return }
        self.host = nil
        host.gone = nil
        // Not in the middle of the page's own update.
        DispatchQueue.main.async { host.presentingViewController?.dismiss(animated: false) }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil, let host, host.presentingViewController == nil { present(host) }
    }

    /// Tried again each frame while the page can't yet: the card before this one is still coming down.
    private func present(_ next: DuoCoverHost, tries: Int = 120) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.host === next, next.presentingViewController == nil, self.window != nil else { return }
            if let page = self.page, page.presentedViewController == nil { page.present(next, animated: false) }
            guard next.presentingViewController == nil else { return }
            guard tries > 0 else { return self.gone() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.016) { [weak self] in self?.present(next, tries: tries - 1) }
        }
    }

    private var page: UIViewController? {
        var responder: UIResponder? = self
        while let now = responder {
            if let controller = now as? UIViewController { return controller }
            responder = now.next
        }
        return nil
    }
}

extension View {
    /// Presents `card` in the app's own bottom card.
    /// `onOpened` runs once the card has landed.
    /// `pageStays: true` on a whole page with text fields of its own and a button at its bottom: that button rose with
    /// a card's keypad, and was seen coming down again behind the closing card. (A page with no field of its own uses
    /// `staysPutBehindCards`.)
    func cardCover<Card: View>(isPresented: Binding<Bool>, tall: Bool = false, backdropOpacity: Double? = nil,
                               swipeAnywhere: Bool = true, pageStays: Bool = false, onOpened: @escaping () -> Void = {},
                               @ViewBuilder card: @escaping () -> Card) -> some View {
        modifier(CardCoverModifier<Bool, Card>(item: isPresented.wrappedValue ? true : nil,
                                               id: isPresented.wrappedValue ? AnyHashable(true) : nil,
                                               tall: { _ in tall }, backdropOpacity: backdropOpacity,
                                               swipeAnywhere: { _ in swipeAnywhere }, onOpened: onOpened, pageStays: pageStays,
                                               clear: { isPresented.wrappedValue = false }, card: { _ in card() }))
    }

    /// `swipeAnywhere: false` for a card that scrolls or scrubs: only its top edge drags it away.
    /// `dragToClose: false` for a screen whose own buttons must close it (it asks before discarding edits).
    func cardCover<Item: Identifiable, Card: View>(item: Binding<Item?>, tall: Bool = false, swipeAnywhere: Bool = true,
                                                   dragToClose: Bool = true, topGap: CGFloat = 0, pageStays: Bool = false,
                                                   @ViewBuilder card: @escaping (Item) -> Card) -> some View {
        modifier(CardCoverModifier<Item, Card>(item: item.wrappedValue, id: item.wrappedValue.map { AnyHashable($0.id) },
                                               tall: { _ in tall }, swipeAnywhere: { _ in swipeAnywhere }, dragToClose: dragToClose,
                                               topGap: topGap, pageStays: pageStays,
                                               clear: { item.wrappedValue = nil }, card: card))
    }

    /// As above, for an owner whose cards differ in height.
    func cardCover<Item: Identifiable, Card: View>(item: Binding<Item?>, tall: @escaping (Item) -> Bool,
                                                   swipeAnywhere: @escaping (Item) -> Bool = { _ in true },
                                                   @ViewBuilder card: @escaping (Item) -> Card) -> some View {
        modifier(CardCoverModifier<Item, Card>(item: item.wrappedValue, id: item.wrappedValue.map { AnyHashable($0.id) },
                                               tall: tall, swipeAnywhere: swipeAnywhere, clear: { item.wrappedValue = nil }, card: card))
    }

    /// The opaque surface every short card sits on: the background colour, a hairline so its edge reads against
    /// the dimmed screen, and the 8 pt gap to the screen's edges.
    func cardSurface() -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.radiusLarge, style: .continuous)
        return background(Theme.background, in: shape)
            .overlay { shape.strokeBorder(Theme.text.opacity(0.16), lineWidth: 1) }
            .padding(.horizontal, 8)
            .padding(.bottom, 8)
    }
}

/// A short card with a title in the middle, Cancel on the left and the confirming button on the right: what
/// the number pad cards and the note cards are built on. It is as tall as its contents, so it sits right on
/// top of the keyboard.
struct SheetCard<Content: View>: View {
    let title: String
    var confirmTitle = "Done"
    /// Nil for no Cancel button (the grabber and a tap outside still close it).
    var onCancel: (() -> Void)? = nil
    let onConfirm: () -> Void
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(spacing: Theme.group) {
            ZStack {
                Text(title)
                    .font(.headline)
                    .fontDesign(.rounded)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    // Centred between Cancel and the button. With no Cancel it starts at the left edge: centred, a long
                    // title ran up against Done with the whole left side empty.
                    .padding(.leading, onCancel == nil ? 4 : Theme.tap + 72)
                    .padding(.trailing, Theme.tap + 72)
                    .frame(maxWidth: .infinity, alignment: onCancel == nil ? .leading : .center)
                    .accessibilityAddTraits(.isHeader)
                HStack {
                    if let onCancel {
                        Button(action: onCancel) { Image(systemName: "xmark") }
                            .buttonStyle(GlassCircleStyle())
                            .accessibilityLabel("Cancel")
                    }
                    Spacer(minLength: 0)
                    Button(action: onConfirm) {
                        Label(confirmTitle, systemImage: "checkmark")
                            .font(.subheadline.weight(.bold))
                    }
                    .buttonStyle(PrimaryButtonStyle(height: Theme.tap, fullWidth: false, radius: Theme.tap / 2))
                }
            }
            // The title and its button share a line, and the card shares the screen with a keypad: larger text
            // covered the one and ran behind the other.
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            content()
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        }
        .padding(.horizontal, 20)
        .padding(.top, 22)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity)
        .cardSurface()
    }
}

/// A short question. The confirming button is the same white primary as everywhere else.
struct ConfirmCard: View {
    let title: String
    var message: String? = nil
    let confirmTitle: String
    var cancelTitle = "Cancel"
    let confirm: () -> Void
    let cancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.title2.bold())
                .fontDesign(.rounded)
                .fixedSize(horizontal: false, vertical: true)
            if let message, !message.isEmpty {
                Text(message)
                    .font(.body)
                    .foregroundStyle(Theme.mid)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button(confirmTitle, action: confirm)
                .buttonStyle(.primary)
                .padding(.top, 4)
            // A whole button, so the full width under the confirm button takes the tap (not only the word).
            Button(cancelTitle, action: cancel)
                .buttonStyle(GlassSquircleStyle())
        }
        // "Restore" turning into "Restore paused, try again" in place.
        .animation(Theme.quick, value: title)
        .padding(20)
        .padding(.top, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
    }
}

/// A short list of choices or actions in the app's own card, where a system menu used to be. Each row is a
/// full-width tile; the current choice carries a checkmark and a destructive action is red. A row's action runs
/// as it is tapped; the owner closes the card (or swaps in the next one) by clearing or changing its state.
struct OptionsCard: View {
    struct Option: Identifiable {
        let title: String
        var systemImage: String? = nil
        var selected = false
        var destructive = false
        let action: () -> Void
        var id: String { title }
    }

    let title: String
    var message: String? = nil
    let options: [Option]
    let cancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.title2.bold())
                .fontDesign(.rounded)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let message, !message.isEmpty {
                Text(message)
                    .font(.body)
                    .foregroundStyle(Theme.mid)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // A long list scrolls inside the card; a short one is just as tall as its rows.
            ViewThatFits(in: .vertical) {
                rows
                ScrollView { rows }
                    .scrollBounceBehavior(.basedOnSize)
            }
            Button("Cancel", action: cancel)
                .buttonStyle(.press)
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: Theme.tap)
        }
        .padding(20)
        .padding(.top, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
    }

    private var rows: some View {
        VStack(spacing: 8) {
            ForEach(options) { option in
                Button(action: option.action) {
                    HStack(spacing: 12) {
                        if let symbol = option.systemImage {
                            Image(systemName: symbol)
                                .font(.body.weight(.semibold))
                                .frame(width: 24)
                        }
                        Text(option.title)
                            .font(.body.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        if option.selected {
                            Image(systemName: "checkmark")
                                .font(.body.weight(.bold))
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                    .foregroundStyle(option.destructive ? Color.red : Theme.text)
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, minHeight: Theme.tap + 8, alignment: .leading)
                    .background(Theme.tile, in: Theme.squircleSmall)
                    .contentShape(Theme.squircleSmall)
                }
                .buttonStyle(.fluid)
                .accessibilityAddTraits(option.selected ? .isSelected : [])
            }
        }
    }
}

/// A name and one button, for naming a day or renaming.
struct PromptCard: View {
    let title: String
    var message: String? = nil
    let placeholder: String
    @Binding var text: String
    let actionTitle: String
    /// Names you already have. They show under the field, narrowed as you type; tapping one fills it in.
    var suggestions: [String] = []
    /// Tapping a suggestion does this instead of filling it in (Start: starts that workout in one tap).
    var onPick: ((String) -> Void)? = nil
    let action: () -> Void
    let cancel: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Nothing typed yet: the button waits, dimmed.
    private var empty: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.title2.bold())
                .fontDesign(.rounded)
            if let message, !message.isEmpty {
                Text(message)
                    .font(.body)
                    .foregroundStyle(Theme.mid)
                    .fixedSize(horizontal: false, vertical: true)
            }
            TextField(placeholder, text: $text)
                .font(.title3.weight(.semibold))
                .textInputAutocapitalization(.words)
                .padding(16)
                .background(Theme.tile, in: Theme.squircleSmall)
            // A long list (the exercise catalog) is cut to the closest few; typing more narrows it.
            let matches = Array(PromptCard.matches(suggestions, for: text).prefix(24))
            if !matches.isEmpty {
                ScrollView(.horizontal) {
                    GlassEffectContainer(spacing: 8) {
                        HStack(spacing: 8) {
                            ForEach(matches, id: \.self) { name in
                                Button(name) {
                                    if let onPick { onPick(name) } else { text = name }
                                }
                                .buttonStyle(.glassCapsule)
                                .transition(.opacity.combined(with: .scale(scale: 0.9)))
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
                .scrollIndicators(.hidden)
                .scrollClipDisabled()
                .transition(.opacity)
            }
            Button(actionTitle, action: action)
                .buttonStyle(.primary)
                .disabled(empty)
                .opacity(empty ? 0.4 : 1)
                .animation(Theme.quick, value: empty)
            Button("Cancel", action: cancel)
                .buttonStyle(.press)
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: Theme.tap)
        }
        .padding(20)
        .padding(.top, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(reduceMotion ? nil : Theme.snappy, value: PromptCard.matches(suggestions, for: text))
        .cardSurface()
        // Empty for the next time, once the card is gone. Emptied as it closed, the name went, the button dimmed and
        // every suggestion came back while the card slid away.
        .onDisappear { text = "" }
    }

    /// Every name while the field is empty; then the ones holding what is typed (case and spaces aside), names
    /// that start with it first. The name already typed in full drops out, so the row never echoes the field.
    static func matches(_ names: [String], for typed: String) -> [String] {
        func fold(_ s: String) -> String {
            s.lowercased().filter { !$0.isWhitespace && $0 != "-" && $0 != "_" }
        }
        let q = fold(typed)
        var seen = Set<String>()
        let unique = names.filter { !fold($0).isEmpty && seen.insert(fold($0)).inserted }
        guard !q.isEmpty else { return unique }
        let hits = unique.filter { fold($0).contains(q) && fold($0) != q }
        return hits.filter { fold($0).hasPrefix(q) } + hits.filter { !fold($0).hasPrefix(q) }
    }
}
