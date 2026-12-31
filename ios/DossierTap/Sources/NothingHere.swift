import SwiftUI

/// What stands where a list, chart or page has nothing to show: what is missing, what to do about it, and a button when
/// there is something to tap. One look for all of them, laid out as Apple's `ContentUnavailableView` is, which can't
/// be used itself: it fills whatever holds it, and most of these stand in a list that goes on scrolling.
struct NothingHere<Action: View>: View {
    let symbol: String
    let title: String
    var words: String?
    @ViewBuilder var action: Action

    var body: some View {
        VStack(spacing: 16) {
            VStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.largeTitle.weight(.medium))
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    .foregroundStyle(Theme.mid)
                    .padding(.bottom, 4)
                    .accessibilityHidden(true)
                // As wide as they can be: the words change with every letter of a search, and must not be cut on the way.
                Text(title)
                    .font(.title3.weight(.semibold))
                    .fontDesign(.rounded)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
                if let words {
                    Text(words)
                        .font(.subheadline)
                        .foregroundStyle(Theme.mid)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity)
                }
            }
            .accessibilityElement(children: .combine)
            action
        }
        .multilineTextAlignment(.center)
        .foregroundStyle(Theme.text)
        .padding(.horizontal, Theme.inset)
        .padding(.vertical, 28)
        .frame(maxWidth: .infinity)
    }
}

extension NothingHere where Action == EmptyView {
    init(symbol: String, title: String, words: String? = nil) {
        self.init(symbol: symbol, title: title, words: words) { EmptyView() }
    }

    /// A search that found nothing. It names what was typed, so a slip of the thumb is seen at once.
    static func search(_ typed: String, words: String = "Check the spelling, or try part of the name.") -> Self {
        NothingHere(symbol: "magnifyingglass", title: Self.noResults(typed), words: words)
    }
}

extension NothingHere {
    static func noResults(_ typed: String) -> String {
        "No results for \u{201C}\(typed.trimmingCharacters(in: .whitespacesAndNewlines))\u{201D}"
    }
}

/// An exercise done once: its first point, and where the next one goes. A chart of a single day had only a dot at its
/// edge, between two dates that were the same. The way there is a drawing and says no weight: nothing is foretold.
struct FirstPointPlot: View {
    var body: some View {
        Canvas { context, size in
            let start = CGPoint(x: size.width * 0.12, y: size.height * 0.68)
            let end = CGPoint(x: size.width * 0.88, y: size.height * 0.34)
            for part in [0.34, 0.68] {
                var rule = Path()
                rule.move(to: CGPoint(x: 0, y: size.height * part))
                rule.addLine(to: CGPoint(x: size.width, y: size.height * part))
                context.stroke(rule, with: .color(Theme.line(0.12, strong: 0.4)), lineWidth: 1)
            }
            var way = Path()
            way.move(to: start)
            way.addCurve(to: end, control1: CGPoint(x: size.width * 0.42, y: start.y), control2: CGPoint(x: size.width * 0.58, y: end.y))
            context.stroke(way, with: .color(Theme.mid), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [1, 7]))
            func circle(_ point: CGPoint, _ radius: CGFloat) -> Path {
                Path(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2))
            }
            context.fill(circle(start, 11), with: .color(Theme.accent.opacity(0.3)))
            context.fill(circle(start, 8), with: .color(Theme.background))
            context.fill(circle(start, 5), with: .color(Theme.accent))
            context.fill(circle(end, 8), with: .color(Theme.background))
            context.stroke(circle(end, 6), with: .color(Theme.mid), lineWidth: 2)
        }
        .accessibilityHidden(true)
    }
}
