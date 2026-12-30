import AppKit
import EditorCore
import Neon
import Observation

/// Bounded mounted Markdown owner. The production store opts in; callers that
/// build this highlighter directly retain their explicit opt-in choice.
extension NeonSyntaxHighlighter {
    /// The hosted Release qualification covers 1,048,804 UTF-8 bytes of
    /// ordinary Markdown. Keep larger sources on the established reduced
    /// fallback until their parse and memory budgets are measured.
    static let viewportMaxUTF16Units = 1_100_000

    /// The window may request highlighting before SwiftUI mounts its editor.
    /// Its later mounted request reuses the cached highlighter, so admission
    /// must be retried there rather than leaving a large document reduced.
    func resumeViewportIfMounted() {
        guard !isTornDown, viewportModeEnabled, state.isReduced,
              viewportSession == nil,
              let policy = policyProvider(languageID),
              documentLength > policy.reduceAboveUTF16Units,
              documentLength <= Self.viewportMaxUTF16Units,
              startViewport()
        else { return }
        setMode(.visibleOnly(.documentTooLarge(limitUTF16Units: policy.reduceAboveUTF16Units)))
    }

    @discardableResult
    func startViewport() -> Bool {
        guard !isTornDown, viewportModeEnabled, languageID == "markdown",
              documentLength <= Self.viewportMaxUTF16Units,
              viewportSession == nil,
              textSystem.preEditObserver == nil,
              textSystem.textView.enclosingScrollView != nil,
              let storage = textSystem.textView.textStorage
        else { return false }

        generation &+= 1
        let builtGeneration = generation
        let session = MarkdownViewportSession(textSystem: textSystem, registry: registry)
        let painter = MarkdownViewportPainter(textSystem: textSystem, session: session) { [weak self] token in
            guard let self, generation == builtGeneration else { return [:] }
            let style = currentTheme.style(for: token.name)
            var attributes: [NSAttributedString.Key: Any] = [
                .foregroundColor: (style?.color ?? currentTheme.chrome.foreground).nsColor,
            ]
            if let style {
                attributes[.font] = styledFont(bold: style.bold, italic: style.italic)
                if style.underline {
                    attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
                }
            }
            return attributes
        }
        viewportSession = session
        viewportPainter = painter
        session.onPublication = { [weak painter] in painter?.refreshAfterPublication($0) }
        // After returning to cached lines TextKit can retain plain glyphs even
        // with the correct rendering attributes. Redraw just the final viewport.
        textSystem.caretJumpSettledObserver = { [weak painter] in
            painter?.scheduleRefresh(redrawVisibleText: true)
        }
        textSystem.preEditObserver = { [weak session] range, replacement, source in
            session?.prepare(range: range, replacement: replacement, oldSource: source)
        }
        textSystem.compositionEndedObserver = { [weak session, weak painter] in
            session?.begin()
            painter?.scheduleRefresh()
        }
        gate.didProcessCharacterEditWithGeometry = { [weak self, weak storage] range, delta, postEditLength in
            self?.didEditViewport(range: range, delta: delta, postEditLength: postEditLength, storage: storage)
        }
        session.begin()
        painter.begin()
        return true
    }

    @discardableResult
    func stopViewport() -> Bool {
        guard let session = viewportSession, let painter = viewportPainter else { return false }
        generation &+= 1
        gate.didProcessCharacterEditWithGeometry = nil
        textSystem.preEditObserver = nil
        textSystem.compositionEndedObserver = nil
        textSystem.caretJumpSettledObserver = nil
        session.tearDown()
        painter.tearDown()
        viewportSession = nil
        viewportPainter = nil
        return true
    }

    private func didEditViewport(range: NSRange, delta: Int, postEditLength: Int, storage: NSTextStorage?) {
        if postEditLength > Self.viewportMaxUTF16Units {
            guard stopViewport() else { return }
            let limit = policyProvider(languageID)?.reduceAboveUTF16Units
                ?? HighlightingSizePolicy.markdown.reduceAboveUTF16Units
            let clearGeneration = generation
            setMode(.reduced(.documentTooLarge(limitUTF16Units: limit)))
            DispatchQueue.main.async { [weak self, weak storage] in
                guard let storage else { return }
                self?.clearRetiredViewport(in: storage, generation: clearGeneration)
            }
            return
        }
        guard let storage else { return }
        viewportSession?.didEdit(range: range, delta: delta, postSource: storage.mutableString)
        viewportPainter?.didEdit(newRange: range, delta: delta)
    }

    /// Switching to plain text can change the mode without installing a
    /// successor. Only the retired writer's generation may finish its clear.
    private func clearRetiredViewport(in storage: NSTextStorage, generation expected: UInt64) {
        let view = textSystem.textView
        func stillRetired() -> Bool {
            !isTornDown && generation == expected && viewportSession == nil &&
                highlighter == nil && view.textStorage === storage
        }
        guard stillRetired() else { return }
        clearHighlighterPresentation()
        let visible = view.hasMarkedText() ? nil : textSystem.highlightViewport(limit: MarkdownSectionCache.windowLimit)
        guard stillRetired() else { return }
        if view.hasMarkedText() {
            // The clear spares marked ranges. Retry once composition settles,
            // independently of the retired session's detached callbacks.
            let settled: @MainActor @Sendable () -> Void = { [weak self, weak storage] in
                guard let storage else { return }
                self?.clearRetiredViewport(in: storage, generation: expected)
            }
            withObservationTracking {
                _ = textSystem.composition.settlement
            } onChange: {
                DispatchQueue.main.async(execute: settled)
            }
            return
        }

        // Dropping rendering attributes can leave cached lines on screen.
        // Republish only the visible slice, outside the character edit.
        guard let visible, visible.location >= 0, visible.location <= storage.length,
              visible.length <= storage.length - visible.location else { return }
        storage.beginEditing()
        storage.edited(.editedAttributes, range: visible, changeInLength: 0)
        storage.endEditing()
    }
}
