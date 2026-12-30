import SwiftUI

/// A tab page's own top bar (History, Progress, Settings): the page title, the page's buttons and its search,
/// floating over the content with no band behind it. Once content scrolls up under it, `TopGlass` blurs it in a
/// gradient under the status bar and the buttons (Henry, build 23). At the top it reads as the page always
/// has. Scrolling down, the title goes up and away with the content (plain text, no border: Henry, build 20), the
/// search field itself draws in to its magnifying glass and rises beside the buttons, which slide aside for it. One
/// shape all the way, nothing fades (`FoldingSearch`). Back at the top it all comes back the same way.
///
/// Put it on the page with `.pageBar { compact in PageBar(...) }` on the page's ScrollView.
struct PageBar<Buttons: View, Search: View>: View {
    let title: String
    let compact: Bool
    /// What the magnifying glass opens (shown only while compact). Nil: the page has no search.
    var openSearch: PageSearch?
    /// Search has text in it: the magnifying glass shows it, so a filtered list is never a surprise.
    var searching = false
    @ViewBuilder var buttons: () -> Buttons
    @ViewBuilder var search: () -> Search
    @Environment(\.unfoldPageBar) private var unfold

    var body: some View {
        VStack(alignment: .leading, spacing: SearchFold.gap) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.largeTitle.bold()).fontDesign(.rounded)
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    // Only on the narrowest phones with every button showing; it never shrinks on scroll.
                    .minimumScaleFactor(0.7)
                    .frame(minHeight: 52)
                    // Scrolls away with the page, like the content under it. The edge it goes behind stays where
                    // it is, just under the clock: the title is never see-through as a whole.
                    .modifier(RidesWithPage())
                    .mask {
                        VStack(spacing: 0) {
                            LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                                .frame(height: 14)
                            Color.black
                        }
                        .padding(.top, -12)
                        .padding([.horizontal, .bottom], -20)
                    }
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                // They slide aside as they are. With a width that grew beside them, the whole row was laid out again
                // for every frame.
                buttons().modifier(SlidesAside(on: openSearch != nil))
            }
            // The room the folded search rises into. It is drawn by the search itself (`FoldingSearch`); this only takes
            // the touch.
            .overlay(alignment: .trailing) {
                if let openSearch {
                    Button {
                        openSearch.goToTop()
                        unfold(openSearch.focus)
                    } label: {
                        Color.clear.frame(width: SearchFold.size, height: SearchFold.size).contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Search")
                    .accessibilityHint("Goes to the top and opens the search")
                    .accessibilityHidden(!compact)
                    .allowsHitTesting(compact)
                }
            }
            // The title and up to four buttons share one row: at the largest text sizes the title was cut to "Prog...".
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            // Kept in the layout while compact, so the bar's height never changes and the content under it never jumps.
            // Touches there go through to the list.
            search()
                .environment(\.searchFolded, compact)
                .environment(\.searchHasWords, searching)
                .allowsHitTesting(!compact)
                .accessibilityHidden(compact)
        }
    }
}

extension PageBar where Search == EmptyView {
    init(title: String, compact: Bool, @ViewBuilder buttons: @escaping () -> Buttons) {
        self.init(title: title, compact: compact, openSearch: nil, buttons: buttons, search: { EmptyView() })
    }
}

extension PageBar where Buttons == EmptyView, Search == EmptyView {
    init(title: String, compact: Bool) {
        self.init(title: title, compact: compact, openSearch: nil, buttons: { EmptyView() }, search: { EmptyView() })
    }
}

/// Scrolled down past this, a page's bar goes compact: once the title has left, so the buttons never slide over it.
private let pageBarThreshold: CGFloat = 36

/// Floats `bar` over the top of a ScrollView: the content starts under it and scrolls beneath it, blurred in a
/// gradient by `TopGlass` (no system scroll-edge fade). `bar` is told whether the page is scrolled down.
private struct PageBarScroll<Bar: View>: ViewModifier {
    /// How far the page's edges are from the list's, where the list itself is narrower than the page.
    let margin: CGFloat
    /// See `TopGlass.blurs`.
    let half: Bool
    let bar: (Bool) -> Bar
    /// Read by the views over the page only, never here: a change here updates the ScrollView itself, and updated in
    /// the middle of its bounce at the top (the bar unfolds just then, with an animation) the page hung back.
    @State private var place = PagePlace()
    @State private var room: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// `landed`: once it is there, unless it was turned round on the way.
    private func fold(_ down: Bool, landed: (@MainActor () -> Void)? = nil) {
        guard down != place.compact else { return }
        withAnimation(reduceMotion ? nil : SearchFold.motion) { place.compact = down }
        place.glide.go(folded: down, atOnce: reduceMotion, landed: landed)
    }

    private func isDown(_ page: ScrollGeometry) -> Bool {
        // A page that can't stay scrolled that far (a search with one result) only stretches: its bar stays open.
        let end = page.contentSize.height + page.contentInsets.top + page.contentInsets.bottom - page.bounds.height
        return end > pageBarThreshold && page.contentOffset.y + page.contentInsets.top > pageBarThreshold
    }

    func body(content: Content) -> some View {
        content
            .safeAreaPadding(.top, room)
            .scrollEdgeEffectHidden(true, for: .top)
            .onScrollGeometryChange(for: CGFloat.self) {
                // Only the first stretch matters (the title is gone by then); capped so deep scrolling stays quiet.
                min(max(0, $0.contentOffset.y + $0.contentInsets.top), 80)
            } action: { _, y in
                place.scrolled = y
            }
            .onScrollGeometryChange(for: Bool.self) { isDown($0) } action: { _, down in
                if !down { place.opening = false }
                if !place.opening { fold(down) }
            }
            // A finger that stops the glide to the top, or takes the page elsewhere, gets the bar that belongs there.
            .onScrollPhaseChange { _, phase, page in
                guard place.opening, phase != .animating else { return }
                place.opening = false
                fold(isDown(page.geometry))
            }
            // Outside the padding, so the bar sits at the true top and the padding only moves the content.
            .overlay(alignment: .top) {
                // Under the bar: fades in over the first stretch of scrolling, as content reaches the status bar.
                // Covers the row of buttons (the title is gone by then); the search left in the layout is not covered.
                // Out to the page's edges: as wide as a narrower list only, it stood there as a block.
                PlacedGlass(place: place) { TopGlass(amount: $0, cover: 44, blurs: !half) }
                    .padding(.horizontal, -margin)
            }
            .overlay(alignment: .top) {
                PlacedBar(place: place, bar: bar)
                    .environment(\.pagePlace, place)
                    .environment(\.searchGlide, place.glide)
                    .environment(\.unfoldPageBar) { landed in
                        place.opening = true
                        fold(false, landed: landed)
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                        // Settle on whole points: sub-point wobble here would nudge the content mid-bounce.
                        let next = (height + 12).rounded()
                        if abs(next - room) >= 1 { room = next }
                    }
            }
    }
}

/// Where a page is.
@MainActor @Observable final class PagePlace {
    /// The bar's search on its way in or out of its magnifying glass.
    let glide = SearchGlide()
    /// Scrolled down far enough for the bar to fold.
    var compact = false
    /// How far it is scrolled down, from 0 at the top. Only the first stretch.
    var scrolled: CGFloat = 0
    /// The magnifying glass was tapped: the bar opens at once and stays open while the page glides back to its top.
    @ObservationIgnored var opening = false
}

private struct PlacedBar<Bar: View>: View {
    let place: PagePlace
    let bar: (Bool) -> Bar
    var body: some View { bar(place.compact) }
}

private struct PlacedGlass: View {
    let place: PagePlace
    let glass: (Double) -> TopGlass

    var body: some View {
        // In steps: four blurs redrawn a few times and no more as the page comes to its top.
        let amount = (min(1, Double(place.scrolled) / 24) * 12).rounded() / 12
        glass(amount)
            .animation(nil, value: amount)
    }
}

/// The title goes up with the page's first stretch, point for point: never with the animation of the bar that folds or
/// unfolds at the same moment, or it trailed behind the page.
private struct RidesWithPage: ViewModifier {
    @Environment(\.pagePlace) private var place

    func body(content: Content) -> some View {
        let scrolled = place?.scrolled ?? 0
        content.offset(y: -scrolled).animation(nil, value: scrolled)
    }
}

extension EnvironmentValues {
    /// Where a `.pageBar` page is.
    @Entry var pagePlace: PagePlace? = nil
    /// Opens a compact `PageBar` before the page is back at its top, then runs what it is given.
    @Entry var unfoldPageBar: @MainActor (@escaping @MainActor () -> Void) -> Void = { _ in }
    /// How far the bar's search is folded. Nil: it doesn't fold.
    @Entry var searchGlide: SearchGlide? = nil
    /// Whether the bar's search is folded into its magnifying glass (set by `PageBar`).
    @Entry var searchFolded = false
    /// Whether the folded search has words in it (or filters on): its magnifying glass gets a dot.
    @Entry var searchHasWords = false
}

extension View {
    /// On a tab page's ScrollView: floats the page's `PageBar` over the content (see `PageBar`).
    /// `margin`: the padding around the ScrollView, if it has any. `half`: one half of an open page.
    func pageBar<Bar: View>(margin: CGFloat = 0, half: Bool = false,
                            @ViewBuilder _ bar: @escaping (_ compact: Bool) -> Bar) -> some View {
        modifier(PageBarScroll(margin: margin, half: half, bar: bar))
    }

    /// A page with its own search field: the keyboard goes away the moment a finger scrolls the page.
    func scrollingEndsSearch(_ focused: FocusState<Bool>.Binding) -> some View {
        scrollDismissesKeyboard(.interactively)
            .onScrollPhaseChange { _, phase in
                if phase == .interacting, focused.wrappedValue { focused.wrappedValue = false }
            }
    }

    /// On a tab page's ScrollView with no bar of its own (Today): what scrolls up under the clock blurs and fades like
    /// on the other pages, instead of running through it. `margin`: the padding around the ScrollView.
    func clearsClock(margin: CGFloat = 0) -> some View { modifier(ClearsClock(margin: margin)) }

    /// A pushed page or sheet: the title in a glass border of its own, and no dark fade behind the top bar. What
    /// scrolls up under the bar blurs and fades like on the tab pages (`TopGlass`). `blurs`: false when only part of
    /// the page scrolls, so the still part is left alone. `half`: one half of an open page.
    func pageTitle(_ title: String, blurs: Bool = true, half: Bool = false) -> some View {
        modifier(PageTitle(title: title, blurs: blurs, half: half))
    }
}

private struct ClearsClock: ViewModifier {
    let margin: CGFloat
    /// Read by the blur only, as in `PageBarScroll`: kept here, the last points of a glide to the top updated the
    /// ScrollView and the navigation bar's title under it, and the page jumped.
    @State private var place = PagePlace()

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: CGFloat.self) {
                min(24, max(0, $0.contentOffset.y + $0.contentInsets.top))
            } action: { _, y in
                place.scrolled = y
            }
            .overlay(alignment: .top) {
                PlacedGlass(place: place) { TopGlass(amount: $0, cover: 10) }
                    .padding(.horizontal, -margin)
            }
    }
}

private struct PageTitle: ViewModifier {
    let title: String
    let blurs: Bool
    let half: Bool
    /// Read by the blur only, as in `PageBarScroll`: kept here, the last points of a glide to the top updated the
    /// ScrollView and the navigation bar's title under it, and the page jumped.
    @State private var place = PagePlace()
    @Environment(\.cardTall) private var cardTall

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: CGFloat.self) {
                min(24, max(0, $0.contentOffset.y + $0.contentInsets.top))
            } action: { _, y in
                place.scrolled = y
            }
            .overlay(alignment: .top) {
                PlacedGlass(place: place) { amount in
                    TopGlass(amount: blurs ? amount : 0, cover: 0, buttonsAbove: 54, blurs: !half && !cardTall, inCard: cardTall)
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .scrollEdgeEffectHidden(true, for: .top)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    // A long exercise name takes two smaller lines: on one it was cut off.
                    Text(title)
                        .font(PageTitleFont.font(title))
                        .multilineTextAlignment(.center)
                        .lineLimit(PageTitleFont.lines(title))
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(Theme.text)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                        .glassEffect(.regular, in: Capsule())
                        .accessibilityAddTraits(.isHeader)
                }
                .sharedBackgroundVisibility(.hidden)
            }
    }
}

/// How a pushed page writes its title: a long one on two smaller lines.
enum PageTitleFont {
    private static func long(_ title: String) -> Bool { title.count > 24 }
    static func font(_ title: String) -> Font { long(title) ? .footnote.weight(.semibold) : .headline }
    static func lines(_ title: String) -> Int { long(title) ? 2 : 1 }
}

/// What a page's magnifying glass opens: the page glides to its top as the field opens, then the keyboard comes. Not at
/// once: iOS builds the first keyboard on the main thread, and the page and the field stood still for as long, then
/// jumped.
struct PageSearch {
    let tab: AppTab
    /// Asks for the keyboard. Once the field is open.
    let focus: @MainActor () -> Void

    @MainActor func goToTop() { NotificationCenter.default.post(name: .repeatTab, object: tab.rawValue) }
}

// MARK: - The search that folds into its magnifying glass

/// The path of a search field between its place under the title and the magnifying glass in the row above. It is one
/// shape throughout: it draws in toward its trailing end while the words slide out behind that edge, then rises into the
/// room the buttons made. The two overlap in time, but it is narrow enough before it rises to never cross a button.
enum SearchFold {
    /// The magnifying glass, across.
    static let size: CGFloat = Theme.tap
    /// Between the row of buttons and the field under it.
    static let gap: CGFloat = Theme.block
    /// The field's words stand over those of the cards under it; folded, its symbol goes this much further to stand in
    /// the middle of the circle.
    static let inset: CGFloat = Theme.inset
    private static let aside: CGFloat = inset - 12
    /// How far the symbol and words are ahead of the field's leading edge.
    static func ahead(_ fold: CGFloat) -> CGFloat { narrow(fold) * aside }
    /// For what comes and goes with the field. The field itself goes by `SearchGlide`.
    static var motion: Animation { Theme.motion(.smooth(duration: 0.34)) ?? Theme.fade }

    /// 0 to 1 over a part of the way, soft at both ends.
    private static func part(_ fold: CGFloat, _ from: CGFloat, _ to: CGFloat) -> CGFloat {
        let t = min(1, max(0, (fold - from) / (to - from)))
        return t * t * (3 - 2 * t)
    }
    /// Soft at both ends, over the whole way.
    static func ease(_ fold: CGFloat) -> CGFloat { part(fold, 0, 1) }
    /// How far it has drawn in: done at 0.7.
    static func narrow(_ fold: CGFloat) -> CGFloat { part(fold, 0, 0.7) }
    /// How far it has risen: from 0.45.
    static func rise(_ fold: CGFloat) -> CGFloat { part(fold, 0.45, 1) }
    /// How far a page that makes room for the field has closed up again. Always less than the field has risen: the page
    /// is ahead of it as it comes down, and after it as it goes up, or the two ran into each other, one tile on another
    /// of the same color.
    static func closed(_ fold: CGFloat) -> CGFloat { part(fold, 0.5, 1) }

    /// From the middle of a field this tall to the middle of the row of buttons: the row's half, and the gap under it.
    static func lift(_ height: CGFloat) -> CGFloat { 26 + gap + height / 2 }

    /// The field's outline, in the field's own room. `past`: what stands after it in its row (Filters), which it
    /// covers on its way.
    static func outline(_ fold: CGFloat, in size: CGSize, past: CGFloat) -> CGRect {
        let n = narrow(fold), end = min(size.height, Self.size)
        let leading = n * (size.width + past - end), trailing = size.width + n * past
        let height = size.height + n * (end - size.height)
        return CGRect(x: leading, y: (size.height - height) / 2, width: trailing - leading, height: height)
    }
}

/// Takes a search field into its magnifying glass and back out, one step for each frame of the screen.
///
/// A SwiftUI animation of a number of our own (`fold`) leaves the rate to iOS, and at 60 frames a second the field's far
/// edge moved up to 50 points between two of them. A display link can ask for 120, and does so only while the field moves. Only `fold` is observed, by the few small views that draw with it: read in a page's own body, the page
/// would be worked out again for every frame.
@MainActor @Observable final class SearchGlide: NSObject {
    /// 0: the field stands open. 1: it is its magnifying glass.
    private(set) var fold: CGFloat = 0
    @ObservationIgnored private var folded: Bool
    @ObservationIgnored private let seconds: Double
    @ObservationIgnored private var landed: (@MainActor () -> Void)?
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var last: CFTimeInterval?
    /// Folds a second. Below 0 it opens.
    @ObservationIgnored private var speed: Double = 0

    init(folded: Bool = false, seconds: Double = 0.36) {
        self.folded = folded
        self.seconds = seconds
        super.init()
        if folded { fold = 1 }
    }

    /// From wherever it is, and at the speed it has. `landed` runs once it is there, unless it is sent elsewhere first.
    func go(folded: Bool, atOnce: Bool = false, landed: (@MainActor () -> Void)? = nil) {
        self.folded = folded
        self.landed = landed
        if atOnce || (link == nil && fold == (folded ? 1 : 0)) { return finish() }
        guard link == nil else { return }
        speed = pace
        last = nil
        let link = CADisplayLink(target: self, selector: #selector(step(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    /// Quicker at first and slower as it arrives, `seconds` for the whole way. The parts of the way are soft at both
    /// ends themselves (`SearchFold.part`), so it starts and ends still.
    private var pace: Double {
        let left = abs((folded ? 1 : 0) - Double(fold))
        return (folded ? 1 : -1) * (0.7 + 0.6 * left) * 1.03 / seconds
    }

    @objc private func step(_ link: CADisplayLink) {
        // A late frame holds it up, and never makes it jump.
        let time = min(link.targetTimestamp - (last ?? link.timestamp), 1 / 30)
        last = link.targetTimestamp
        // Sent back on its way, it slows down and turns round in a few frames.
        let most = 2 / seconds * time / 0.06
        speed += min(most, max(-most, pace - speed))
        let next = Double(fold) + speed * time
        if folded ? next >= 1 : next <= 0 { return finish() }
        place(CGFloat(min(1, max(0, next))))
    }

    private func finish() {
        link?.invalidate()
        link = nil
        speed = 0
        place(folded ? 1 : 0)
        let then = landed
        landed = nil
        then?()
    }

    private func place(_ next: CGFloat) {
        guard next != fold else { return }
        withTransaction(Transaction(animation: nil)) { fold = next }
    }
}

/// The buttons of a `PageBar` make room for the folded search beside them.
private struct SlidesAside: ViewModifier {
    let on: Bool
    @Environment(\.searchGlide) private var glide

    func body(content: Content) -> some View {
        content.offset(x: on ? -(SearchFold.size + 8) * SearchFold.narrow(glide?.fold ?? 0) : 0)
    }
}

private struct FoldOutline: Shape {
    let fold: CGFloat
    let past: CGFloat
    /// Folded, this much is missing at its trailing end: the first letter would show there, after the symbol.
    var short: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        var box = SearchFold.outline(fold, in: rect.size, past: past)
        box.size.width -= SearchFold.narrow(fold) * short
        return Path(roundedRect: box, cornerRadius: min(box.width, box.height) / 2, style: .continuous)
    }
}

/// Carries the field's symbol and words along with its leading edge. Text too big for the magnifying glass's circle
/// shrinks into it.
private struct FoldWords: GeometryEffect {
    let fold: CGFloat
    let past: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        guard size.height > 0 else { return ProjectionTransform() }
        let box = SearchFold.outline(fold, in: size, past: past), scale = box.height / size.height
        return ProjectionTransform(CGAffineTransform(translationX: box.minX - SearchFold.ahead(fold) * scale, y: box.minY).scaledBy(x: scale, y: scale))
    }
}

/// Up into the row of buttons. `from`: how much lower than the search this stands (Filters under it, at the largest text
/// sizes); it goes behind the search first.
private struct FoldRise: GeometryEffect {
    let fold: CGFloat
    var from: CGFloat = 0
    var height: CGFloat?

    func effectValue(size: CGSize) -> ProjectionTransform {
        let up = SearchFold.rise(fold) * SearchFold.lift(height ?? size.height) + SearchFold.narrow(fold) * from
        return ProjectionTransform(CGAffineTransform(translationX: 0, y: -up))
    }
}

private struct FoldingSearch: ViewModifier {
    let past: CGFloat
    let stays: Bool
    @Environment(\.searchFolded) private var folded
    @Environment(\.searchHasWords) private var hasWords
    @Environment(\.searchGlide) private var glide

    func body(content: Content) -> some View {
        let fold = glide?.fold ?? 0
        content
            .modifier(FoldWords(fold: fold, past: past))
            .clipShape(FoldOutline(fold: fold, past: past, short: 7))
            .background(Theme.tile, in: FoldOutline(fold: fold, past: past))
            .overlay(alignment: .trailing) {
                Circle().fill(Theme.ink).frame(width: 7, height: 7)
                    .scaleEffect(folded && hasWords ? 1 : 0)
                    .offset(x: past - 9, y: -13)
            }
            .modifier(FoldRise(fold: stays ? 1 : fold))
    }
}

/// What stands beside the search (Filters): it closes in behind the search as that draws over it, and goes up with it.
private struct FoldBehind: ViewModifier {
    /// The search field beside it.
    let field: CGSize
    let gap: CGFloat
    /// It stands under the search, not after it.
    let below: Bool
    let stays: Bool
    @Environment(\.searchGlide) private var glide

    func body(content: Content) -> some View {
        let fold = glide?.fold ?? 0
        content
            .clipShape(BehindOutline(fold: fold, field: field, gap: gap, below: below))
            .modifier(FoldRise(fold: stays ? 1 : fold, from: below ? field.height + gap : 0, height: field.height))
    }
}

private struct BehindOutline: Shape {
    let fold: CGFloat
    let field: CGSize
    let gap: CGFloat
    let below: Bool

    func path(in rect: CGRect) -> Path {
        // At rest its own outline and whatever its press grows it by.
        guard fold > 0.001 else { return Path(rect.insetBy(dx: -20, dy: -20)) }
        // Wholly behind the search from here on.
        guard fold < 0.7 else { return Path() }
        let past = below ? 0 : gap + rect.width
        let ahead = below ? field.width - rect.width : field.width + gap
        let search = SearchFold.outline(fold, in: field, past: past)
        let leading = max(0, search.minX - ahead), end = min(rect.height, SearchFold.size)
        let height = rect.height + SearchFold.narrow(fold) * (end - rect.height)
        let box = CGRect(x: leading, y: (rect.height - height) / 2, width: max(0, rect.width - leading), height: height)
        return Path(roundedRect: box, cornerRadius: min(box.width, box.height) / 2, style: .continuous)
    }
}

extension View {
    /// The search field of a `PageBar`, without a background of its own: a capsule that folds into the bar's magnifying
    /// glass. `past`: the room taken in its row by what stands after it, the gap included.
    /// `stays`: it opens in the row of buttons itself, where its glass is, and never comes down from there.
    func foldingSearch(past: CGFloat = 0, stays: Bool = false) -> some View {
        modifier(FoldingSearch(past: past, stays: stays))
    }

    /// What stands after that field in its row, or `below` it.
    func foldsBehindSearch(_ field: CGSize, gap: CGFloat, below: Bool = false, stays: Bool = false) -> some View {
        modifier(FoldBehind(field: field, gap: gap, below: below, stays: stays))
    }
}

// MARK: - Lists that change while a search is typed

/// Stays exactly where it stood until the change around it is over (or stands there from its start).
private struct Held: ViewModifier, Animatable {
    var amount: CGFloat
    var animatableData: CGFloat { get { amount } set { amount = newValue } }
    func body(content: Content) -> some View { content.offset(y: (1 - amount) * 0.01) }
}

extension AnyTransition {
    /// Neither moves nor fades: what is around it glides over it, or off it.
    static var held: AnyTransition { .modifier(active: Held(amount: 0), identity: Held(amount: 1)) }
}

extension View {
    /// A row of a list that a search narrows. A row that goes stands still and the rows under it slide up over it; one
    /// that comes is uncovered as they slide down. `fill`: what the list stands on. `gap`: the space over each row.
    /// The list around them needs `.clipped()` (or its own shape), so that its end closes over the last ones.
    func slidesOver(gap: CGFloat = 0, fill: Color = Theme.background) -> some View {
        background { fill.padding(.top, -gap) }
            .transition(Theme.transition(.held))
    }

    /// A search's results, in place of the page's usual list: they slide up over it and, once the search is cleared, back
    /// down off it. The list under them has `.staysUnderResults()`.
    func risesOver() -> some View {
        frame(maxWidth: .infinity, alignment: .topLeading)
            .background(alignment: .top) { Theme.background.frame(height: 3000) }
            .geometryGroup()
            .zIndex(1)
            .transition(Theme.transition(.offset(y: 900)).animation(SearchResults.motion))
    }

    func staysUnderResults() -> some View {
        transition(Theme.transition(.held).animation(SearchResults.motion))
    }
}

enum SearchResults {
    static var motion: Animation { Theme.motion(.smooth(duration: 0.32)) ?? Theme.fade }
}
