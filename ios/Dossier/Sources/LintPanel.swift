import DossierCore
import SwiftUI

/// The Lint panel, ported from the web's src/ui/lint-view.ts. It takes the bottom half of the screen and leaves
/// the log visible above it. The flag being looked at gets the visible half in large type: what is wrong, the
/// line as it is now and the suggested change. The log jumps to that line and highlights it. Fix applies the
/// change and moves on to the next flag; the arrows step through the flags; Edit closes the panel with the
/// cursor at the end of that line. The full list is below, a scroll down. Nothing changes unless you tap Fix.
struct LintPanel: View {
    @EnvironmentObject private var log: LogModel
    let editor: EditorHandle
    /// Closes the panel; with a line number, puts the cursor at the end of that line afterwards (Edit).
    let close: (_ editLine: Int?) -> Void

    @State private var current = 0

    private var flags: [LintFlag] { log.doc.flags }

    var body: some View {
        ScrollViewReader { scroller in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header.id("top")
                    if flags.isEmpty {
                        Text("Nothing to fix.")
                            .font(Theme.monoFont(15))
                            .foregroundStyle(Theme.secondary)
                            .padding(EdgeInsets(top: 24, leading: 8, bottom: 8, trailing: 8))
                    } else {
                        let flag = flags[min(current, flags.count - 1)]
                        focusCard(flag)
                            .frame(minHeight: 300, alignment: .top)
                        Text("All flags")
                            .font(Theme.monoFont(13))
                            .foregroundStyle(Theme.secondary)
                            .padding(EdgeInsets(top: 24, leading: 8, bottom: 4, trailing: 8))
                        ForEach(Array(flags.enumerated()), id: \.offset) { i, f in
                            row(f, selected: i == current) {
                                select(i)
                                withAnimation(Theme.ease(0.3)) { scroller.scrollTo("top", anchor: .top) }
                            }
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 24)
            }
        }
        .foregroundStyle(Theme.text)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.sheet)
        // The log above stays usable: tapping it closes the panel (EditorScreen) and starts editing.
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        .onAppear { show() }
    }

    private var header: some View {
        HStack {
            Text(flags.isEmpty ? "" : "\(min(current, flags.count - 1) + 1) of \(flags.count)")
                .font(Theme.monoFont(13))
                .foregroundStyle(Theme.secondary)
            Spacer()
            Button { close(nil) } label: {
                Image(systemName: "xmark").font(.system(size: 17)).frame(width: 44, height: 44)
            }
            .buttonStyle(PressScale())
            .accessibilityLabel("Close")
        }
        .padding(.leading, 8)
        .padding(.top, 12)
    }

    private func focusCard(_ flag: LintFlag) -> some View {
        let fix = log.fix(forLine: flag.line)
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Line \(flag.line)")
                    .font(Theme.monoFont(13))
                    .foregroundStyle(Theme.secondary)
                Text(flag.message)
                    .font(Theme.monoFont(17, weight: .semibold))
                    .padding(.top, 4)
                label("Now")
                Text(log.lineText(flag.line))
                    .font(Theme.monoFont(17))
                if let fix {
                    label("Change to")
                    Text(fix)
                        .font(Theme.monoFont(17))
                        .foregroundStyle(Theme.date)
                }
            }
            .lineSpacing(5)
            .fixedSize(horizontal: false, vertical: true)
            .padding(EdgeInsets(top: 4, leading: 8, bottom: 0, trailing: 8))
            .id(flag.line)
            .transition(.opacity.animation(.linear(duration: 0.16)))

            Spacer(minLength: 16)

            HStack(spacing: 8) {
                iconButton("chevron.up", "Previous") { step(-1) }
                iconButton("chevron.down", "Next") { step(1) }
                Button("Edit") { close(flag.line) }
                    .buttonStyle(LintButton(accent: false))
                Button("Fix") { apply(flag) }
                    .buttonStyle(LintButton(accent: true))
                    .disabled(fix == nil)
            }
        }
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(Theme.monoFont(13))
            .foregroundStyle(Theme.secondary)
            .padding(EdgeInsets(top: 16, leading: 0, bottom: 4, trailing: 0))
    }

    private func iconButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 17))
                .frame(width: 50, height: 50)
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.hairline, lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScale())
        .accessibilityLabel(label)
    }

    private func row(_ flag: LintFlag, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(flag.line)").foregroundStyle(Theme.secondary)
                    Text(flag.message)
                }
                .font(Theme.monoFont(13))
                Text(log.lineText(flag.line))
                    .font(Theme.monoFont(13))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
            .background(selected ? Theme.pressed : .clear, in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Actions

    private func show() {
        if flags.isEmpty {
            editor.clearFocus()
        } else {
            current = min(current, flags.count - 1)
            editor.focusLine(flags[current].line)
        }
    }

    private func select(_ i: Int) {
        current = i
        show()
    }

    private func step(_ d: Int) {
        let n = flags.count
        if n > 0 { select((current + d + n) % n) }
    }

    private func apply(_ flag: LintFlag) {
        guard let fix = log.fix(forLine: flag.line) else { return }
        editor.replaceLine(flag.line, with: fix)
        log.saveNow()
        Haptics.tap()
        // On to the next flag below the one just fixed, else back to the first.
        current = flags.firstIndex(where: { $0.line > flag.line }) ?? 0
        show()
    }
}

/// The panel's Edit and Fix buttons (the web's .btn and .btn-accept).
private struct LintButton: ButtonStyle {
    let accent: Bool
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.monoFont(15, weight: accent ? .semibold : .regular))
            .foregroundStyle(accent ? Color.black : Theme.text)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(
                accent ? Theme.text : (configuration.isPressed ? Theme.pressed : .clear),
                in: RoundedRectangle(cornerRadius: 10)
            )
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(accent ? Theme.text : Theme.hairline, lineWidth: 1))
            .opacity(isEnabled ? 1 : 0.3)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(duration: 0.16, bounce: 0.4), value: configuration.isPressed)
    }
}

/// Shrinks a little while pressed, like the web's .is-pressed.
struct PressScale: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.spring(duration: 0.16, bounce: 0.4), value: configuration.isPressed)
    }
}
