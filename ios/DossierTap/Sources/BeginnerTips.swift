import DossierCore
import SwiftUI

/// Lifting basics for brand new lifters, grouped by subject (`beginnerTips` in core). Opens once after the
/// walkthrough when the brand new lifter preset is picked, then from the small tips button on Today, and from
/// Settings > Beginner tips at any time.
struct BeginnerTipsView: View {
    /// "Start lifting" the first time. Nil when opened again: a card with its X.
    var doneTitle: String?
    let onDone: () -> Void

    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.dynamicTypeSize) private var typeSize

    private var margin: CGFloat { hSize == .regular ? 32 : Theme.margin }
    private var columnWidth: CGFloat { hSize == .regular ? 760 : .infinity }

    var body: some View {
        VStack(spacing: 0) {
            if doneTitle == nil {
                CardBar(title: "Lifting basics", close: onDone)
                    .padding(.horizontal, margin)
                    .padding(.top, 20)
                    .padding(.bottom, 8)
            }
            tips
        }
        .background(Theme.background)
    }

    private var tips: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.section) {
                VStack(alignment: .leading, spacing: 6) {
                    if doneTitle != nil {
                        Text("Lifting basics")
                            .font(.largeTitle.bold())
                            .fontDesign(.rounded)
                            .accessibilityAddTraits(.isHeader)
                    }
                    Text("Short notes from the person who built Dossier. Turn the tips button off any time in Settings.")
                        .font(.body)
                }
                let columns = hSize == .regular && !typeSize.isAccessibilitySize
                    ? GridItem(.adaptive(minimum: 320), spacing: 16, alignment: .top)
                    : GridItem(.flexible())
                LazyVGrid(columns: [columns], spacing: 16) {
                    ForEach(beginnerTips, id: \.title) { section in
                        TipSectionView(section: section)
                    }
                }
            }
            .frame(maxWidth: columnWidth, alignment: .leading)
            .padding(.horizontal, margin)
            .padding(.top, doneTitle == nil ? Theme.group : Theme.section)
            .padding(.bottom, Theme.group)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom) {
            if let doneTitle {
                Button(doneTitle, action: onDone)
                    .buttonStyle(.primary)
                    .frame(maxWidth: columnWidth)
                    .padding(.horizontal, margin)
                    .padding(.bottom, 8)
            }
        }
    }
}

private struct TipSectionView: View {
    let section: TipSection

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.group) {
            Label(section.title, systemImage: section.symbol)
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 14) {
                ForEach(section.tips, id: \.self) { tip in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Circle().fill(Theme.text).frame(width: 5, height: 5)
                            .alignmentGuide(.firstTextBaseline) { $0[.bottom] + 5 }
                            .accessibilityHidden(true)
                        Text(tip)
                            .font(.body)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.tile, in: Theme.squircle)
        }
    }
}

/// The small button on Today for brand new lifters: a lightbulb beside the workout name that opens the lifting
/// basics. Shown while Settings > Beginner tips is on.
struct BeginnerTipsButton: View {
    @State private var open = false

    var body: some View {
        Button { open = true } label: {
            Image(systemName: "lightbulb")
                .font(.body.weight(.semibold))
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .foregroundStyle(Theme.text)
                .frame(width: Theme.tap, height: Theme.tap)
                .background(Theme.tile, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.fluid)
        .accessibilityLabel("Lifting tips")
        .cardCover(isPresented: $open, tall: true) {
            BeginnerTipsView(onDone: { open = false })
        }
    }
}
