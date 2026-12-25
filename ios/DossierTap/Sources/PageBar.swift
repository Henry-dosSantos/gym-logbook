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
    /// Tapping the magnifying glass (shown only while compact). Nil: the page has no search.
    var openSearch: (@MainActor () -> Void)?
    /// Search has text in it: the magnifying glass shows it, so a filtered list is never a surprise.
    var searching = false
    @ViewBuilder var buttons: () -> Buttons
    @ViewBuilder var search: () -> Search
    @Environment(\.unfoldPageBar) private var unfold
    /// The title's width at the top of the page.
    @State private var titleWidth: CGFloat?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Text(title)
                        .font(.largeTitle.bold()).fontDesign(.rounded)
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                        // Only on the narrowest phones with every button showing; it never shrinks on scroll.
                        .minimumScaleFactor(0.7)
                        .frame(minHeight: 52)
                        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                            if !compact { titleWidth = width.rounded(.up) }
                        }
                        // Compact, the magnifying glass takes its room: it keeps the width it had at the top and leaves
                        // the row, or Progress was cut to "Progr..." on its way out.
                        .frame(width: compact ? titleWidth : nil, alignment: .leading)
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
                        .frame(width: compact ? 0 : nil, alignment: .leading)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    buttons()
                    // The room the folded search rises into. It is drawn by the search itself (`FoldingSearch`); this only
                    // takes the touch.
                    if let openSearch {
                        Button {
                            unfold()
                            openSearch()
                        } label: {
                            Color.clear.frame(width: SearchFold.size, height: SearchFold.size).contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Search")
                        .accessibilityHint("Goes to the top and opens the search")
                        .accessibilityHidden(!compact)
                        .allowsHitTesting(compact)
                        .frame(width: compact ? SearchFold.size : 0, alignment: .trailing)
                        .padding(.leading, compact ? 0 : -8)
                    }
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

    private func fold(_ down: Bool) {
        guard down != place.compact else { return }
        withAnimation(reduceMotion ? nil : SearchFold.motion) { place.compact = down }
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
                    .environment(\.unfoldPageBar) {
                        place.opening = true
                        fold(false)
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
@Observable final class PagePlace {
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
    /// Opens a compact `PageBar` before the page is back at its top.
    @Entry var unfoldPageBar: @MainActor () -> Void = {}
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
    @Environment(\.chartFlies) private var flies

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
                        .fliesTo(.name, size: PageTitleFont.size(title), style: PageTitleFont.style(title))
                        .foregroundStyle(Theme.text)
                        // The bar's own room does not hand this down.
                        .environment(\.chartFlies, flies)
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
    static func style(_ title: String) -> Font.TextStyle { long(title) ? .footnote : .headline }
    /// In points, at the usual text size.
    static func size(_ title: String) -> CGFloat { long(title) ? 13 : 17 }
}

enum PageSearch {
    /// The magnifying glass: the page glides to `tab`'s top as the field opens, then the keyboard comes. Not at once:
    /// iOS builds the first keyboard on the main thread, and the page and the field stood still for as long, then jumped.
    @MainActor static func open(_ tab: AppTab, focus: @escaping @MainActor () -> Void) {
        NotificationCenter.default.post(name: .repeatTab, object: tab.rawValue)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { focus() }
    }
}

// MARK: - The search that folds into its magnifying glass

/// The path of a search field between its place under the title and the magnifying glass in the row above. It is one
/// shape throughout: it draws in toward its trailing end while the words slide out behind that edge, then rises into the
/// room the buttons made. The two overlap in time, but it is narrow enough before it rises to never cross a button.
enum SearchFold {
    /// The magnifying glass, across.
    static let size: CGFloat = 48
    /// No bounce: the field ends exactly on its place.
    static var motion: Animation { Theme.motion(.smooth(duration: 0.46)) ?? Theme.fade }

    /// 0 to 1 over a part of the way, soft at both ends.
    private static func part(_ fold: CGFloat, _ from: CGFloat, _ to: CGFloat) -> CGFloat {
        let t = min(1, max(0, (fold - from) / (to - from)))
        return t * t * (3 - 2 * t)
    }
    /// How far it has drawn in: done at 0.7.
    static func narrow(_ fold: CGFloat) -> CGFloat { part(fold, 0, 0.7) }
    /// How far it has risen: from 0.45.
    static func rise(_ fold: CGFloat) -> CGFloat { part(fold, 0.45, 1) }

    /// From the middle of a field this tall to the middle of the row of buttons: the row's half, and the gap under it.
    static func lift(_ height: CGFloat) -> CGFloat { 26 + 14 + height / 2 }

    /// The field's outline, in the field's own room. `past`: what stands after it in its row (Filters), which it
    /// covers on its way.
    static func outline(_ fold: CGFloat, in size: CGSize, past: CGFloat) -> CGRect {
        let n = narrow(fold), end = min(size.height, Self.size)
        let leading = n * (size.width + past - end), trailing = size.width + n * past
        let height = size.height + n * (end - size.height)
        return CGRect(x: leading, y: (size.height - height) / 2, width: trailing - leading, height: height)
    }
}

private struct FoldOutline: Shape {
    var fold: CGFloat
    let past: CGFloat
    /// Folded, this much is missing at its trailing end: the first letter would show there, after the symbol.
    var short: CGFloat = 0
    var animatableData: CGFloat { get { fold } set { fold = newValue } }

    func path(in rect: CGRect) -> Path {
        var box = SearchFold.outline(fold, in: rect.size, past: past)
        box.size.width -= SearchFold.narrow(fold) * short
        return Path(roundedRect: box, cornerRadius: min(box.width, box.height) / 2, style: .continuous)
    }
}

/// Carries the field's symbol and words along with its leading edge. Text too big for the magnifying glass's circle
/// shrinks into it.
private struct FoldWords: GeometryEffect {
    var fold: CGFloat
    let past: CGFloat
    var animatableData: CGFloat { get { fold } set { fold = newValue } }

    func effectValue(size: CGSize) -> ProjectionTransform {
        guard size.height > 0 else { return ProjectionTransform() }
        let box = SearchFold.outline(fold, in: size, past: past), scale = box.height / size.height
        return ProjectionTransform(CGAffineTransform(translationX: box.minX, y: box.minY).scaledBy(x: scale, y: scale))
    }
}

/// Up into the row of buttons. `from`: how much lower than the search this stands (Filters under it, at the largest text
/// sizes); it goes behind the search first.
private struct FoldRise: GeometryEffect {
    var fold: CGFloat
    var from: CGFloat = 0
    var height: CGFloat?
    var animatableData: CGFloat { get { fold } set { fold = newValue } }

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

    func body(content: Content) -> some View {
        let fold: CGFloat = folded ? 1 : 0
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
    @Environment(\.searchFolded) private var folded

    func body(content: Content) -> some View {
        let fold: CGFloat = folded ? 1 : 0
        content
            .clipShape(BehindOutline(fold: fold, field: field, gap: gap, below: below))
            .modifier(FoldRise(fold: stays ? 1 : fold, from: below ? field.height + gap : 0, height: field.height))
    }
}

private struct BehindOutline: Shape {
    var fold: CGFloat
    let field: CGSize
    let gap: CGFloat
    let below: Bool
    var animatableData: CGFloat { get { fold } set { fold = newValue } }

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
    static var motion: Animation { Theme.motion(.smooth(duration: 0.4)) ?? Theme.fade }
}
