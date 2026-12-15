import DossierCore
import SwiftUI
import UIKit

/// The one screen: the whole log as plain text, with the suggestion bar riding above the keyboard.
struct EditorScreen: View {
    @EnvironmentObject private var log: LogModel
    @State private var acceptGhost: (@MainActor () -> Void)?
    @State private var editor = EditorHandle()
    @State private var sheet: TabBar.Tab?

    var body: some View {
        LogEditor(log: log, editor: editor, acceptGhost: $acceptGhost)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                // The suggestion bar rides above the keyboard; with the keyboard down the tab bar takes over.
                if log.isEditing {
                    SuggestionBar(suggestion: log.suggestion, saveError: log.saveError) { acceptGhost?() }
                }
            }
            .overlay(alignment: .bottom) {
                GeometryReader { geo in
                    VStack {
                        Spacer()
                        if let saveError = log.saveError {
                            Text(saveError)
                                .font(Theme.monoFont(13))
                                .foregroundStyle(Theme.secondary)
                                .padding(.horizontal, 20)
                                .padding(.bottom, 8)
                        }
                        TabBar(flagCount: log.flagCount, perform: perform)
                            .padding(.horizontal, 12)
                            // As on the web: a little into the home indicator's area, at least 6 pt from the edge.
                            .padding(.bottom, max(6, geo.safeAreaInsets.bottom - 24))
                    }
                    .frame(maxWidth: .infinity)
                    .ignoresSafeArea(edges: .bottom)
                }
                .ignoresSafeArea(.keyboard)
                .opacity(log.isEditing ? 0 : 1)
                .allowsHitTesting(!log.isEditing)
                .animation(Theme.ease(0.22), value: log.isEditing)
            }
            .background(Theme.background)
            .sheet(item: $sheet, onDismiss: sheetClosed) { tab in
                if tab == .lint {
                    LintPanel(editor: editor) { line in
                        editAfterClose = line
                        sheet = nil
                    }
                } else if tab == .dashboard {
                    DashboardView(doc: log.doc, aliases: log.settings.aliases)
                } else {
                    SettingsView()
                }
            }
            // Tapping into the log means editing it: an open sheet gets out of the way, as on the web.
            .onChange(of: log.isEditing) { _, editing in
                if editing { sheet = nil }
            }
    }

    @State private var editAfterClose: Int?

    private func sheetClosed() {
        editor.clearFocus()
        if let line = editAfterClose {
            editAfterClose = nil
            editor.edit(line: line)
        }
    }

    /// Runs a bar button. A copy or paste that worked gets the check; an empty one gets a note.
    private func perform(_ tab: TabBar.Tab) -> TabBar.Outcome {
        switch tab {
        case .dashboard, .lint, .settings:
            sheet = tab
            return .sheet
        case .copyDay:
            guard let text = log.todayEntryText() else { return .note("Nothing to copy") }
            UIPasteboard.general.string = text
            return .done
        case .copyAll:
            UIPasteboard.general.string = log.text
            log.saveNow()
            return .done
        case .paste:
            // iOS asks the first time whether Dossier may paste from other apps.
            guard let text = UIPasteboard.general.string, !text.isEmpty else { return .note("Nothing to paste") }
            editor.paste(text)
            log.saveNow()
            return .done
        }
    }
}

/// Lets the bar act on the text view: Paste inserts at the cursor through UIKit, so Undo removes it.
@MainActor
final class EditorHandle {
    weak var view: UITextView?
    /// Set once the log has had the keyboard this launch. Before that, the cursor sits at the start of the log
    /// only because nothing has placed it, so Paste adds to the end instead.
    var hasFocused = false

    func paste(_ text: String) {
        guard let view else { return }
        var text = text.replacingOccurrences(of: "\r\n", with: "\n")
        if !hasFocused {
            let end = view.endOfDocument
            view.selectedTextRange = view.textRange(from: end, to: end)
            // Added to the end, the paste starts on a line of its own rather than joining the last line.
            if let last = view.text.last, last != "\n", text.first != "\n" { text = "\n" + text }
        }
        guard let range = view.selectedTextRange else { return }
        view.replace(range, withText: text)
        // Make sure the model sees the change even if UIKit does not report this programmatic edit.
        view.delegate?.textViewDidChange?(view)
        view.scrollRangeToVisible(view.selectedRange)
    }

    // MARK: Lint

    /// The UTF-16 range of line `n` (1-based) in the text view, without its line break.
    private func lineRange(_ n: Int) -> NSRange? {
        guard let view else { return nil }
        let ns = view.text as NSString
        var start = 0
        for _ in 1..<max(n, 1) {
            let r = ns.range(of: "\n", range: NSRange(location: start, length: ns.length - start))
            if r.location == NSNotFound { return nil }
            start = r.location + 1
        }
        let end = ns.range(of: "\n", range: NSRange(location: start, length: ns.length - start))
        return NSRange(location: start, length: (end.location == NSNotFound ? ns.length : end.location) - start)
    }

    /// Replaces line `n` with `text` as one edit, so a single Undo brings the old line back.
    func replaceLine(_ n: Int, with text: String) {
        guard let view, let range = lineRange(n),
              let start = view.position(from: view.beginningOfDocument, offset: range.location),
              let end = view.position(from: start, offset: range.length),
              let textRange = view.textRange(from: start, to: end) else { return }
        view.replace(textRange, withText: text)
        view.delegate?.textViewDidChange?(view)
    }

    /// Highlights line `n` and scrolls it near the top of the log with a few lines of context above it, so it
    /// shows above the Lint panel. Only display attributes change: the text, and Undo, are untouched.
    func focusLine(_ n: Int) {
        guard let view, let range = lineRange(n) else { return }
        clearFocus()
        let storage = view.textStorage
        storage.addAttributes([.backgroundColor: Theme.uiFocus, .foregroundColor: UIColor.white], range: range)
        view.layoutIfNeeded()
        guard let start = view.position(from: view.beginningOfDocument, offset: range.location),
              let textRange = view.textRange(from: start, to: start) else { return }
        let caret = view.firstRect(for: textRange)
        guard caret.minY.isFinite else { return }
        let maxY = max(0, view.contentSize.height - view.bounds.height + view.adjustedContentInset.bottom)
        let y = min(max(caret.minY - 112, -view.adjustedContentInset.top), maxY)
        view.setContentOffset(CGPoint(x: 0, y: y), animated: true)
    }

    /// Removes the Lint highlight.
    func clearFocus() {
        guard let view else { return }
        let all = NSRange(location: 0, length: view.textStorage.length)
        view.textStorage.removeAttribute(.backgroundColor, range: all)
        view.textStorage.addAttribute(.foregroundColor, value: Theme.uiText, range: all)
    }

    /// Puts the cursor at the end of line `n` and brings up the keyboard (Lint's Edit).
    func edit(line n: Int) {
        guard let view, let range = lineRange(n) else { return }
        view.becomeFirstResponder()
        view.selectedRange = NSRange(location: range.location + range.length, length: 0)
        view.scrollRangeToVisible(view.selectedRange)
    }
}

/// UITextView wrapped for SwiftUI. Everything that could change the text by itself is off (autocorrect, smart
/// quotes and dashes, spell checking): the text is the source of truth and the app never rewrites it.
struct LogEditor: UIViewRepresentable {
    let log: LogModel
    let editor: EditorHandle
    @Binding var acceptGhost: (@MainActor () -> Void)?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.delegate = context.coordinator
        view.backgroundColor = Theme.uiBackground
        view.textColor = Theme.uiText
        view.tintColor = Theme.uiText
        let font = Theme.editorFont(compatibleWith: view.traitCollection)
        view.font = font
        view.adjustsFontForContentSizeCategory = true
        view.autocorrectionType = .no
        view.autocapitalizationType = .sentences
        view.spellCheckingType = .no
        view.smartQuotesType = .no
        view.smartDashesType = .no
        view.smartInsertDeleteType = .no
        view.inlinePredictionType = .no
        view.keyboardAppearance = .dark
        view.alwaysBounceVertical = true
        view.keyboardDismissMode = .interactive
        view.textContainerInset = UIEdgeInsets(top: 8, left: 20, bottom: 104, right: 20)
        let attrs = Coordinator.attributes(font: font)
        view.typingAttributes = attrs
        view.attributedText = NSAttributedString(string: log.text, attributes: attrs)
        context.coordinator.view = view
        editor.view = view
        let coordinator = context.coordinator
        Task { @MainActor [weak coordinator] in
            // Set after this update pass: SwiftUI state must not change while a view is being made.
            acceptGhost = { [weak coordinator] in coordinator?.accept() }
        }
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        // The text view owns the text while editing. Dynamic Type still has to reach the face and the ghost.
        _ = dynamicTypeSize
        context.coordinator.applyDynamicType()
    }

    func makeCoordinator() -> Coordinator { Coordinator(log: log, editor: editor) }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate {
        static func attributes(font: UIFont) -> [NSAttributedString.Key: Any] {
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineHeightMultiple = Theme.lineHeightMultiple
            return [.font: font, .foregroundColor: Theme.uiText, .paragraphStyle: paragraph]
        }

        let log: LogModel
        let editor: EditorHandle
        weak var view: UITextView?
        private var accepting = false

        init(log: LogModel, editor: EditorHandle) {
            self.log = log
            self.editor = editor
        }

        // Called as the text view takes focus, before the keyboard rises, so the bar hides first, as on the web.
        func textViewDidBeginEditing(_ view: UITextView) {
            editor.hasFocused = true
            log.isEditing = true
            updateGhost()
        }

        func textViewDidEndEditing(_ view: UITextView) {
            log.isEditing = false
            updateGhost()
        }

        // MARK: Ghost text

        /// The suggestion, drawn faintly after the end of the cursor's line as on the web (a CSS ::after there).
        /// It is a label laid over the text view, never part of the text: putting it in the text broke long-press
        /// Paste on the web. VoiceOver reads the suggestion from the bar above the keyboard instead.
        private lazy var ghostLabel: UILabel = {
            let label = UILabel()
            label.isUserInteractionEnabled = false
            label.isAccessibilityElement = false
            label.numberOfLines = 1
            return label
        }()

        func updateGhost() {
            guard let view else { return }
            guard view.isFirstResponder, view.markedTextRange == nil, view.selectedRange.length == 0,
                  let ghost = log.suggestion.ghost, !ghost.text.contains("\n") else {
                ghostLabel.isHidden = true
                return
            }
            if ghostLabel.superview !== view { view.addSubview(ghostLabel) }
            let ns = view.text as NSString
            let caret = min(view.selectedRange.location, ns.length)
            let next = ns.range(of: "\n", range: NSRange(location: caret, length: ns.length - caret))
            let lineEnd = next.location == NSNotFound ? ns.length : next.location
            guard let end = view.position(from: view.beginningOfDocument, offset: lineEnd) else {
                ghostLabel.isHidden = true
                return
            }
            let rect = view.caretRect(for: end)
            let font = view.font ?? Theme.editorFont(compatibleWith: view.traitCollection)
            ghostLabel.attributedText = NSAttributedString(
                string: ghost.text,
                attributes: [.font: font, .foregroundColor: Theme.uiGhost]
            )
            ghostLabel.sizeToFit()
            // Bottom-aligned with the caret, so the ghost sits on the line's baseline.
            // Starts where the next character would, so it never looks like a space was typed.
            ghostLabel.frame.origin = CGPoint(x: rect.minX, y: rect.maxY - ghostLabel.bounds.height)
            ghostLabel.isHidden = false
        }

        private func cursor(_ view: UITextView) -> (head: Int, empty: Bool) {
            let r = view.selectedRange
            return (r.location + r.length, r.length == 0)
        }

        func textViewDidChange(_ view: UITextView) {
            let c = cursor(view)
            log.textDidChange(view.text, cursor: c.head, selectionEmpty: c.empty)
            updateGhost()
        }

        func textViewDidChangeSelection(_ view: UITextView) {
            let c = cursor(view)
            log.selectionDidChange(cursor: c.head, selectionEmpty: c.empty)
            updateGhost()
        }

        /// Enter accepts the ghost (else breaks the line), Space accepts ghosts marked `space`, and Backspace on
        /// an empty line hides the ghost: the same keys as the web editor.
        func textView(_ view: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            if accepting || view.markedTextRange != nil || range.length > 1 { return true }
            let ghost = log.suggestion.ghost
            if range.length == 0, let ghost {
                if text == "\n" || (text == " " && ghost.space) {
                    accept()
                    return false
                }
            }
            if text.isEmpty && range.length == 1 {
                let caret = range.location + 1
                let ns = view.text as NSString
                let line = ns.lineRange(for: NSRange(location: caret, length: 0))
                let lineText = ns.substring(with: line).trimmingCharacters(in: .newlines)
                if lineText.isEmpty && log.dismissGhost(lineIsEmpty: true) {
                    updateGhost()
                    return false
                }
            }
            return true
        }

        /// Matches the text view's face to the user's body size. Default size stays 17 pt.
        func applyDynamicType() {
            guard let view else { return }
            let font = Theme.editorFont(compatibleWith: view.traitCollection)
            guard view.font?.fontName != font.fontName || view.font?.pointSize != font.pointSize else { return }
            view.font = font
            view.typingAttributes = Self.attributes(font: font)
            if view.textStorage.length > 0 {
                view.textStorage.addAttribute(.font, value: font, range: NSRange(location: 0, length: view.textStorage.length))
            }
            updateGhost()
        }

        /// Inserts the ghost at the cursor as if typed, so Undo removes it in one step.
        func accept() {
            guard let view, let ghost = log.suggestion.ghost, view.selectedRange.length == 0 else { return }
            let start = view.selectedRange.location
            accepting = true
            view.insertText(ghost.text)
            accepting = false
            Haptics.tap()
            flashAccepted(NSRange(location: start, length: (ghost.text as NSString).length))
        }

        /// The web's .cm-accepted: the accepted text starts at the ghost's faintness and comes up to full white
        /// over 120 ms. Display attributes only; the text and Undo are untouched.
        private func flashAccepted(_ range: NSRange) {
            guard let view, !UIAccessibility.isReduceMotionEnabled,
                  NSMaxRange(range) <= view.textStorage.length else { return }
            let storage = view.textStorage
            storage.addAttribute(.foregroundColor, value: Theme.uiGhost, range: range)
            Task { @MainActor [weak view] in
                try? await Task.sleep(for: .milliseconds(60))
                guard let view, NSMaxRange(range) <= view.textStorage.length else { return }
                view.textStorage.addAttribute(.foregroundColor, value: Theme.uiText.withAlphaComponent(0.65), range: range)
                try? await Task.sleep(for: .milliseconds(60))
                guard NSMaxRange(range) <= view.textStorage.length else { return }
                view.textStorage.addAttribute(.foregroundColor, value: Theme.uiText, range: range)
            }
        }
    }
}

/// Above the keyboard: the last two sessions of the exercise on this line. The suggestion itself is drawn
/// inline after the line; with VoiceOver on it shows here too, as a button, since the inline one is not read.
struct SuggestionBar: View {
    let suggestion: Suggestion
    let saveError: String?
    let accept: () -> Void

    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    private var ghost: Ghost? { voiceOver ? suggestion.ghost : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let saveError {
                Text(saveError).foregroundStyle(Theme.text)
            }
            if let ghost {
                Button(action: accept) {
                    Text(ghost.text)
                        .foregroundStyle(Theme.ghost)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Accept suggestion \(ghost.text)")
            }
            ForEach(Array(suggestion.strip.enumerated()), id: \.offset) { _, item in
                HStack(spacing: 12) {
                    Text(item.date).foregroundStyle(Theme.secondary)
                    Text(item.sets).foregroundStyle(Theme.text)
                }
            }
        }
        .font(Theme.monoFont(13))
        .lineLimit(1)
        .padding(.horizontal, 20)
        .padding(.vertical, ghost == nil && suggestion.strip.isEmpty && saveError == nil ? 0 : 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) {
            if ghost != nil || !suggestion.strip.isEmpty { Theme.hairline.frame(height: 0.5) }
        }
    }
}
