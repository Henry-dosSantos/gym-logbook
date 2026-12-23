import SwiftUI

/// A tab page's own top bar (History, Progress, Settings): the page title, the page's buttons and its search,
/// floating over the content with no band behind it. Once content scrolls up under it, `TopGlass` blurs it in a
/// gradient under the status bar and the buttons (Henry, build 23). At the top it reads as the page always
/// has. Scrolling down, the title goes up and away with the content (plain text, no border: Henry, build 20), the
/// search folds into a magnifying glass beside the buttons, and the buttons stay in reach. Back at the top it all
/// comes back.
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
    /// How far the page is scrolled down (set by `.pageBar`): the title moves up by as much, fading as it goes.
    @Environment(\.pageScroll) private var scrolled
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
                        .frame(width: compact ? 0 : nil, alignment: .leading)
                        // Scrolls away with the page, like the content under it, and is gone before the status bar.
                        .offset(y: -max(0, scrolled))
                        .opacity(Double(max(0, 1 - scrolled / 36)))
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    buttons()
                    if compact, let openSearch {
                        Button(action: openSearch) {
                            Image(systemName: "magnifyingglass")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Theme.text)
                                .frame(width: 52, height: 52)
                                .overlay(alignment: .topTrailing) {
                                    if searching {
                                        Circle().fill(Theme.ink).frame(width: 7, height: 7).offset(x: -11, y: 11)
                                    }
                                }
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: Circle())
                        .transition(Theme.transition(.scale(scale: 0.4, anchor: .trailing).combined(with: .opacity)))
                        .accessibilityLabel("Search")
                        .accessibilityHint("Goes to the top and opens the search")
                    }
                }
            }
            // The title and up to four buttons share one row: at the largest text sizes the title was cut to "Prog...".
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            // Kept in the layout while compact (faded and folded toward the glass), so the bar's height never changes
            // and the content under it never jumps. Touches there go through to the list.
            search()
                .opacity(compact ? 0 : 1)
                .scaleEffect(compact ? 0.5 : 1, anchor: .topTrailing)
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

/// Scrolled down past this, a page's bar goes compact.
private let pageBarThreshold: CGFloat = 12

/// Floats `bar` over the top of a ScrollView: the content starts under it and scrolls beneath it, blurred in a
/// gradient by `TopGlass` (no system scroll-edge fade). `bar` is told whether the page is scrolled down.
private struct PageBarScroll<Bar: View>: ViewModifier {
    /// How far the page's edges are from the list's, where the list itself is narrower than the page.
    let margin: CGFloat
    /// See `TopGlass.blurs`.
    let half: Bool
    let bar: (Bool) -> Bar
    @State private var compact = false
    @State private var scrolled: CGFloat = 0
    @State private var room: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .safeAreaPadding(.top, room)
            .scrollEdgeEffectHidden(true, for: .top)
            .onScrollGeometryChange(for: CGFloat.self) {
                // Only the first stretch matters (the title is gone by then); capped so deep scrolling stays quiet.
                min(max(0, $0.contentOffset.y + $0.contentInsets.top), 120)
            } action: { _, y in
                scrolled = y
            }
            .onScrollGeometryChange(for: Bool.self) {
                $0.contentOffset.y + $0.contentInsets.top > pageBarThreshold
            } action: { _, down in
                guard down != compact else { return }
                withAnimation(reduceMotion ? nil : Theme.move) { compact = down }
            }
            // Outside the padding, so the bar sits at the true top and the padding only moves the content.
            .overlay(alignment: .top) {
                // Under the bar: fades in over the first stretch of scrolling, as content reaches the status bar.
                // Covers the row of buttons (the title is gone by then); the search left in the layout is not covered.
                // Out to the page's edges: as wide as a narrower list only, it stood there as a block.
                TopGlass(amount: Double(min(1, scrolled / 24)), cover: 44, blurs: !half)
                    .padding(.horizontal, -margin)
            }
            .overlay(alignment: .top) {
                bar(compact)
                    .environment(\.pageScroll, scrolled)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                        // Settle on whole points: sub-point wobble here would nudge the content mid-bounce.
                        let next = (height + 12).rounded()
                        if abs(next - room) >= 1 { room = next }
                    }
            }
    }
}

extension EnvironmentValues {
    /// How far a `.pageBar` page is scrolled down, from 0 at the top.
    @Entry var pageScroll: CGFloat = 0
}

extension View {
    /// On a tab page's ScrollView: floats the page's `PageBar` over the content (see `PageBar`).
    /// `margin`: the padding around the ScrollView, if it has any. `half`: one half of an open page.
    func pageBar<Bar: View>(margin: CGFloat = 0, half: Bool = false,
                            @ViewBuilder _ bar: @escaping (_ compact: Bool) -> Bar) -> some View {
        modifier(PageBarScroll(margin: margin, half: half, bar: bar))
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
    /// How much of the blur shows, in steps, so a scroll redraws it a few times and no more.
    @State private var amount = 0.0

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Double.self) {
                (min(1, max(0, Double($0.contentOffset.y + $0.contentInsets.top) / 24)) * 12).rounded() / 12
            } action: { _, now in
                amount = now
            }
            .overlay(alignment: .top) {
                TopGlass(amount: amount, cover: 10)
                    .padding(.horizontal, -margin)
            }
    }
}

private struct PageTitle: ViewModifier {
    let title: String
    let blurs: Bool
    let half: Bool
    /// How much of the blur shows, in steps, so a scroll redraws it a few times and no more.
    @State private var amount = 0.0
    @Environment(\.cardTall) private var cardTall

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Double.self) {
                (min(1, max(0, Double($0.contentOffset.y + $0.contentInsets.top) / 24)) * 12).rounded() / 12
            } action: { _, now in
                amount = now
            }
            .overlay(alignment: .top) {
                TopGlass(amount: blurs ? amount : 0, cover: 0, buttonsAbove: 54, blurs: !half && !cardTall, inCard: cardTall)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .scrollEdgeEffectHidden(true, for: .top)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    // A long exercise name takes two smaller lines: on one it was cut off.
                    Text(title)
                        .font(title.count > 24 ? .footnote.weight(.semibold) : .headline)
                        .foregroundStyle(Theme.text)
                        .multilineTextAlignment(.center)
                        .lineLimit(title.count > 24 ? 2 : 1)
                        .minimumScaleFactor(0.8)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                        .glassEffect(.regular, in: Capsule())
                        .accessibilityAddTraits(.isHeader)
                }
                .sharedBackgroundVisibility(.hidden)
            }
    }
}

enum PageSearch {
    /// The magnifying glass: back to the top of `tab`'s page, then the cursor in its search.
    @MainActor static func open(_ tab: AppTab, focus: @escaping @MainActor () -> Void) {
        NotificationCenter.default.post(name: .repeatTab, object: tab.rawValue)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { focus() }
    }
}
