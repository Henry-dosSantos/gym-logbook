import SwiftUI

/// First-run walkthrough. The pages are data (`TutorialStep`) so a sentence can change without a new screenshot.
/// Same three steps as the web app's `src/ui/tutorial.ts`. Skip is on every page. Reduce Motion shows the end
/// state and does not travel. Shown once, and again from Settings → How Dossier works.
struct TutorialStep: Identifiable, Equatable {
    let id: String
    let title: String
    let body: String
    let scene: TutorialScene

    static let all: [TutorialStep] = [
        TutorialStep(
            id: "log",
            title: "Just type it",
            body: "A date, the day, then one exercise a line.",
            scene: .log
        ),
        TutorialStep(
            id: "ghost",
            title: "Return accepts",
            body: "The faint text is your last session. Keep typing to ignore it.",
            scene: .ghost
        ),
        TutorialStep(
            id: "bar",
            title: "The bar",
            body: "Dashboard for the trend, Lint for a slip, Settings for the weight.",
            scene: .bar
        ),
    ]
}

enum TutorialScene: Equatable {
    case log, ghost, bar
}

@MainActor
final class TutorialGate: ObservableObject {
    static let seenKey = "dossier.tutorialSeen"

    static var seen: Bool { UserDefaults.standard.bool(forKey: seenKey) }

    @Published var presented = false

    func present() { presented = true }

    func dismiss() {
        UserDefaults.standard.set(true, forKey: Self.seenKey)
        presented = false
    }
}

struct TutorialView: View {
    let onDone: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var page = 0

    private var last: Bool { page == TutorialStep.all.count - 1 }
    private var motion: Animation? { reduceMotion ? nil : Theme.ease(0.32) }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("\(page + 1) of \(TutorialStep.all.count)")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
                Spacer()
                Button("Skip", action: onDone)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().strokeBorder(Theme.text.opacity(0.1), lineWidth: 1))
                    .accessibilityHint("Closes the introduction")
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)

            TabView(selection: $page) {
                ForEach(Array(TutorialStep.all.enumerated()), id: \.element.id) { index, step in
                    TutorialPage(step: step)
                        .tag(index)
                        .padding(.horizontal, 20)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .animation(motion, value: page)

            dots
                .padding(.bottom, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 12) {
                if page > 0 {
                    Button {
                        withAnimation(motion) { page -= 1 }
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.body.weight(.semibold))
                            .frame(width: 44, height: 50)
                    }
                    .foregroundStyle(Theme.text)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityLabel("Back")
                }
                Button(last ? "Done" : "Next") {
                    if last { onDone() } else { withAnimation(motion) { page += 1 } }
                }
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.background)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(Theme.text, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 8)
        }
        .sensoryFeedback(.selection, trigger: page)
    }

    private var dots: some View {
        HStack(spacing: 6) {
            ForEach(0..<TutorialStep.all.count, id: \.self) { i in
                Capsule()
                    .fill(Theme.text.opacity(i == page ? 1 : 0.3))
                    .frame(width: i == page ? 18 : 6, height: 6)
            }
        }
        .accessibilityHidden(true)
        .animation(motion, value: page)
    }
}

private struct TutorialPage: View {
    let step: TutorialStep

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            Spacer(minLength: 0)
            TutorialMock(scene: step.scene)
                .frame(maxWidth: .infinity)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                Text(step.title)
                    .font(.largeTitle.bold())
                    .foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(step.body)
                    .font(.title3)
                    .foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }
}

/// A drawing of the log or the bar. Built from type and symbols, not a screenshot, so it survives a layout change.
private struct TutorialMock: View {
    let scene: TutorialScene
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var ghost = false

    /// Name, SF Symbol, and whether the sentence on this page is about it.
    private static let tabs: [(name: String, symbol: String, marked: Bool)] = [
        ("Dashboard", "chart.xyaxis.line", true),
        ("Copy day", "doc.on.clipboard", false),
        ("Copy all", "doc.on.doc", false),
        ("Paste", "clipboard", false),
        ("Lint", "checklist", true),
        ("Settings", "gearshape", true),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            switch scene {
            case .log, .ghost:
                log
            case .bar:
                bar
            }
        }
        .padding(scene == .bar ? 0 : 16)
        .frame(maxWidth: scene == .bar ? .infinity : 360)
        .background {
            if scene != .bar {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Theme.sheet)
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
            }
        }
        .allowsHitTesting(false)
        .onAppear {
            guard scene == .ghost, !reduceMotion else {
                ghost = true
                return
            }
            withAnimation(.linear(duration: 0.6)) { ghost = true }
        }
    }

    private var log: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("11/23").font(Theme.monoFont(17)).foregroundStyle(Theme.date)
            Text("Push").font(Theme.monoFont(17)).foregroundStyle(Theme.text)
            HStack(spacing: 0) {
                Text("Bench-225-5/").font(Theme.monoFont(17)).foregroundStyle(Theme.text)
                if scene == .ghost {
                    Text("205-8/")
                        .font(Theme.monoFont(17))
                        .foregroundStyle(Theme.ghost)
                        .opacity(ghost ? 1 : 0)
                }
            }
            if scene == .ghost {
                HStack {
                    Spacer()
                    Text("return")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.text)
                        .padding(.horizontal, 10)
                        .frame(minWidth: 72, minHeight: 28)
                        .background(Theme.pressed, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay {
                            if !reduceMotion {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(Theme.text, lineWidth: 1.5)
                                    .opacity(ghost ? 1 : 0.35)
                            }
                        }
                }
                .padding(.top, 8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var bar: some View {
        HStack(spacing: 0) {
            ForEach(Array(Self.tabs.enumerated()), id: \.offset) { _, tab in
                VStack(spacing: 4) {
                    Image(systemName: tab.symbol).font(.system(size: 19))
                    Text(tab.name)
                        .font(Theme.monoFont(10))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .foregroundStyle(tab.marked ? Theme.text : Theme.secondary)
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 4)
        .frame(height: 56)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.text.opacity(0.1), lineWidth: 1))
    }
}
