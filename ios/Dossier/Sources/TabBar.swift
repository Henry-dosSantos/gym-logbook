import SwiftUI
import UIKit

/// The frosted bar at the bottom: Dashboard, Copy day, Copy all, Paste, Lint and Settings, as on the web
/// (src/ui/bar.ts). Hold a finger on it and slide: the pill follows the finger and letting go opens the button
/// under it, so a wrong tap can be corrected before it lands. Sliding well off the bar cancels.
struct TabBar: View {
    enum Tab: String, CaseIterable, Identifiable {
        case dashboard, copyDay, copyAll, paste, lint, settings

        var id: String { rawValue }

        var label: String {
            switch self {
            case .dashboard: "Dashboard"
            case .copyDay: "Copy day"
            case .copyAll: "Copy all"
            case .paste: "Paste"
            case .lint: "Lint"
            case .settings: "Settings"
            }
        }

        var accessibilityLabel: String {
            self == .copyDay ? "Copy today's workout" : label
        }

        /// SF Symbols standing in for the web's Lucide icons.
        var symbol: String {
            switch self {
            case .dashboard: "chart.xyaxis.line"
            case .copyDay: "doc.on.clipboard"
            case .copyAll: "doc.on.doc"
            case .paste: "clipboard"
            case .lint: "checklist"
            case .settings: "gearshape"
            }
        }
    }

    /// What a tap did. A sheet just opens. A copy or paste that worked gets the check. One that had nothing
    /// to do gets a short note instead of a silent button.
    enum Outcome {
        case sheet
        case done
        case note(String)
    }

    let flagCount: Int
    let perform: (Tab) -> Outcome

    @State private var pressed: Tab?
    @State private var done: Tab?
    @State private var doneTask: Task<Void, Never>?
    @State private var note: String?
    @State private var noteTask: Task<Void, Never>?
    @ScaledMetric(relativeTo: .caption2) private var barHeight: CGFloat = 56

    static let height: CGFloat = 56
    private static let slideSlop: CGFloat = 64
    private static let doneTime: Duration = .milliseconds(1200)

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width / CGFloat(Tab.allCases.count)
            ZStack(alignment: .leading) {
                if let pressed, let index = Tab.allCases.firstIndex(of: pressed) {
                    Capsule()
                        .fill(Theme.text.opacity(0.14))
                        .padding(.vertical, 4)
                        .padding(.horizontal, 4)
                        .frame(width: width)
                        .offset(x: CGFloat(index) * width)
                        .transition(.opacity)
                }
                HStack(spacing: 0) {
                    ForEach(Tab.allCases) { tab in
                        item(tab).frame(width: width, height: barHeight)
                    }
                }
            }
            .animation(Theme.ease(0.2), value: pressed)
            .contentShape(Capsule())
            .gesture(slide(tabWidth: width, barHeight: barHeight))
        }
        .frame(height: barHeight)
        .overlay(alignment: .top) {
            if let note {
                Text(note)
                    .font(Theme.monoFont(13))
                    .foregroundStyle(Theme.secondary)
                    .offset(y: -24)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: 560)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.text.opacity(0.1), lineWidth: 1))
        .environment(\.colorScheme, .dark)
    }

    private func item(_ tab: Tab) -> some View {
        VStack(spacing: 4) {
            ZStack {
                Image(systemName: done == tab ? "checkmark" : tab.symbol)
                    .font(.system(size: 19, weight: .regular))
                    .contentTransition(.opacity)
                    .frame(width: 22, height: 22)
                if tab == .lint, flagCount > 0 {
                    Text("\(flagCount)")
                        .font(Theme.monoFont(10))
                        .offset(x: 16, y: -10)
                }
            }
            Text(tab.label)
                .font(Theme.monoFont(10))
                .foregroundStyle(Theme.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .foregroundStyle(Theme.text)
        .scaleEffect(pressed == tab ? 0.92 : 1)
        .animation(pressed == tab ? .timingCurve(0.2, 0, 0, 1, duration: 0.09) : .spring(duration: 0.16, bounce: 0.4),
                   value: pressed)
        .animation(.linear(duration: 0.16), value: done)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tab == .lint && flagCount > 0 ? "Lint, \(flagCount) flags" : tab.accessibilityLabel)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { fire(tab) }
    }

    private func slide(tabWidth: CGFloat, barHeight: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                let p = value.location
                let next: Tab?
                if p.y < -Self.slideSlop || p.y > barHeight + Self.slideSlop {
                    next = nil
                } else {
                    let i = Int((p.x / tabWidth).rounded(.down))
                    next = Tab.allCases[min(max(i, 0), Tab.allCases.count - 1)]
                }
                if next != pressed {
                    // A tick for each button the finger slides onto, not for the first touch.
                    if pressed != nil, next != nil { Haptics.tap() }
                    pressed = next
                }
            }
            .onEnded { _ in
                let tab = pressed
                pressed = nil
                if let tab { fire(tab) }
            }
    }

    private func fire(_ tab: Tab) {
        switch perform(tab) {
        case .sheet:
            break
        case .done:
            Haptics.tap()
            doneTask?.cancel()
            done = tab
            doneTask = Task { @MainActor in
                try? await Task.sleep(for: Self.doneTime)
                guard !Task.isCancelled else { return }
                done = nil
            }
        case let .note(text):
            Haptics.warn()
            noteTask?.cancel()
            note = text
            UIAccessibility.post(notification: .announcement, argument: text)
            noteTask = Task { @MainActor in
                try? await Task.sleep(for: Self.doneTime)
                guard !Task.isCancelled else { return }
                note = nil
            }
        }
    }
}

enum Haptics {
    @MainActor static func tap() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    @MainActor static func warn() {
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }
}
