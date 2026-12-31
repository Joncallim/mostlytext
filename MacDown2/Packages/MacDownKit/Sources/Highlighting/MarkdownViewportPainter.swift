import AppKit
import EditorCore
import Neon
import RangeState

/// Applies only the current mounted Markdown viewport through Neon's public
/// TextKit 2 styler. Parsing and storage ownership stay with the session.
@MainActor
final class MarkdownViewportPainter {
    private let textSystem: EditorTextSystem
    private let session: MarkdownViewportSession
    private let immediate = ImmediateValidation()
    private let styler: TextSystemStyler<TextViewSystemInterface>
    private var scrollObserver: NSObjectProtocol?
    private(set) var refreshScheduled = false
    private var editedRange: NSRange?
    private(set) var jumpTicket: MarkdownParseAuthority.Ticket?
    private var editTicket: MarkdownParseAuthority.Ticket?
    /// Keep the active clip tall enough between the plain and styled
    /// redraw. Only the final pass can correct a displaced caret.
    private var pendingInsertion: EditorRedrawAnchor?
    private var pendingCoverage: (viewport: MarkdownViewportSession.PaintViewport, anchor: EditorRedrawAnchor?)?
    var hasPendingCoverageCheck: Bool {
        pendingCoverage != nil
    }

    /// The app test host can observe the published viewport without
    /// linking the parser's token representation into its own bundle.
    var hasSettledVisibleTokens: Bool {
        !hasPendingCoverageCheck && !session.visibleTokens().isEmpty
    }

    private var needsViewportRedraw = false
    private var isActive = true
    private var lastPaintedRange: NSRange?
    /// Validation requests issued for mounted, unmarked viewports. The
    /// measurement still waits for actual attributes and display afterward.
    private(set) var validationPassCount = 0

    init(textSystem: EditorTextSystem, session: MarkdownViewportSession,
         attributes: @escaping TokenAttributeProvider) {
        self.textSystem = textSystem
        self.session = session
        let interface = TextViewSystemInterface(textView: textSystem.textView, attributeProvider: attributes)
        let provider = TokenProvider(syncValue: { [weak session, immediate] range in
            let measured = immediate.take(for: range)
            return session?.application(for: range, measured: measured) ?? .noChange
        }, mainActorAsyncValue: { [weak session] range in
            session?.application(for: range) ?? .noChange
        })
        styler = TextSystemStyler(textSystem: interface, tokenProvider: provider)
    }

    func begin() {
        guard isActive else { return }
        attachScrollObserverIfNeeded()
        scheduleRefresh()
    }

    /// `newRange` is post-edit geometry. The styler's validator needs the old
    /// range; updating that state is safe inside the storage delegate, while
    /// applying rendering attributes is deferred until it returns.
    func didEdit(newRange: NSRange, delta: Int) {
        guard isActive else { return }
        pendingInsertion = nil
        jumpTicket = nil
        editTicket = session.paintTicket
        let postLength = textSystem.textView.textStorage?.length ?? 0
        let (oldLength, overflow) = newRange.length.subtractingReportingOverflow(delta)
        guard !overflow, oldLength >= 0,
              newRange.location != NSNotFound, newRange.location >= 0,
              newRange.length >= 0, newRange.location <= postLength,
              newRange.length <= postLength - newRange.location
        else { invalidateMalformedEdit(postLength: postLength); return }
        if let lastPaintedRange {
            // TextKit moves rendering attributes with the edited text. Keep
            // the cleanup authority aligned with those attributes even when
            // the viewport scrolls away before the deferred repaint runs.
            guard let updated = Self.rangeAfterEdit(
                lastPaintedRange, editedAt: newRange.location,
                oldLength: oldLength, newLength: newRange.length,
                postLength: postLength
            ) else { invalidateMalformedEdit(postLength: postLength); return }
            self.lastPaintedRange = updated
        }
        editedRange = textSystem.isPerformingProgrammaticTextUpdate || textSystem.isApplyingMultiRangeTransaction
            ? nil : newRange
        // The session already owns the deferred plain paint and the
        // finished parse. A second request here can invalidate TextKit's
        // layout just before a ready result repaints the same paragraphs.
        styler.didChangeContent(in: NSRange(location: newRange.location, length: oldLength), delta: delta)
    }

    private func invalidateMalformedEdit(postLength: Int) {
        editedRange = nil
        // Fail closed for malformed geometry: a bounded whole-source cleanup
        // on the next main turn is safer than retaining an untrusted range.
        lastPaintedRange = NSRange(location: 0,
                                   length: min(max(0, postLength), NeonSyntaxHighlighter.viewportMaxUTF16Units))
        styler.invalidate(.all)
        scheduleRefresh()
    }

    /// The prior range is at most one bounded viewport; valid TextKit edit
    /// geometry keeps the result inside the current storage (at most
    /// 1,100,000 units while this painter is active). The replacement span
    /// covers inherited rendering attributes after an overlapping edit.
    static func rangeAfterEdit(_ painted: NSRange, editedAt location: Int,
                               oldLength: Int, newLength: Int, postLength: Int) -> NSRange? {
        guard painted.location >= 0, painted.length >= 0,
              location >= 0, oldLength >= 0, newLength >= 0, postLength >= 0,
              location <= postLength, newLength <= postLength - location
        else { return nil }
        let (delta, deltaOverflow) = newLength.subtractingReportingOverflow(oldLength)
        let (priorLength, priorOverflow) = postLength.subtractingReportingOverflow(delta)
        guard !deltaOverflow, !priorOverflow, priorLength >= 0,
              location <= priorLength, oldLength <= priorLength - location,
              painted.location <= priorLength, painted.length <= priorLength - painted.location
        else { return nil }
        let oldEnd = location + oldLength
        let start: Int = if painted.location <= location {
            painted.location
        } else if painted.location >= oldEnd {
            painted.location + delta
        } else {
            location
        }
        let paintedEnd = NSMaxRange(painted)
        let end: Int = if paintedEnd < location {
            paintedEnd
        } else if paintedEnd >= oldEnd {
            paintedEnd + delta
        } else {
            location + newLength
        }
        guard start >= 0, start <= end, end <= postLength else { return nil }
        return NSRange(location: start, length: end - start)
    }

    /// Resolved parses arrive on the main actor after the storage delegate
    /// has returned. Validate there, before another layout pass can draw the
    /// plain fallback. Invalidations during editing still need a deferred turn.
    func refreshAfterPublication(_ publication: MarkdownViewportSession.Publication) {
        guard isActive else { return }
        jumpTicket = nil
        switch publication {
        case .invalidated:
            // A queued redraw can measure the edit before the session's
            // plain paint request arrives. Only a different presentation
            // should retire this edit before the final colour pass.
            if editTicket != session.paintTicket {
                editedRange = nil
                pendingInsertion = nil
            }
            scheduleRefresh(redrawVisibleText: true)
        case .parsed:
            refreshScheduled = false
            needsViewportRedraw = true
            attachScrollObserverIfNeeded()
            let edit = takeEditedRange()
            let insertion = pendingInsertion
            pendingInsertion = nil
            guard let viewport = session.paintViewport(), isActive else { return }
            if viewport.range == nil {
                // Layout may be temporarily unavailable. Use the same
                // ticketed turn for one attempt, never an unbounded retry.
                needsViewportRedraw = false
                checkSettledCoverage(after: viewport, anchor: insertion)
                clearLastPaintedRange()
            } else {
                apply(viewport, checkCoverage: true, edit: edit, anchor: insertion)
            }
        }
    }

    func scheduleJumpRefresh() {
        guard isActive else { return }
        jumpTicket = session.paintTicket
        scheduleRefresh(redrawVisibleText: true)
    }

    func scheduleRefresh(redrawVisibleText: Bool = false) {
        guard isActive else { return }
        needsViewportRedraw = needsViewportRedraw || redrawVisibleText
        guard !refreshScheduled else { return }
        refreshScheduled = true
        Task { @MainActor [weak self] in
            guard let self, refreshScheduled else { return }
            refreshScheduled = false
            guard isActive else { return }
            attachScrollObserverIfNeeded()
            paintVisible()
        }
    }

    func tearDown() {
        guard isActive else { return }
        isActive = false
        jumpTicket = nil
        pendingInsertion = nil
        pendingCoverage = nil
        styler.deactivate()
        if let scrollObserver {
            NotificationCenter.default.removeObserver(scrollObserver)
            self.scrollObserver = nil
        }
    }

    /// Only the first redraw of this edit may establish that the caret
    /// was visible. If layout is missing, no later theme or scroll owns it.
    private func takeEditedRange() -> NSRange? {
        defer { editedRange = nil }
        return editedRange
    }

    func paintVisible() {
        let edit = needsViewportRedraw ? takeEditedRange() : nil
        guard isActive, let viewport = session.paintViewport(), isActive else { return }
        apply(viewport, checkCoverage: false, edit: edit)
    }

    private func apply(_ viewport: MarkdownViewportSession.PaintViewport, checkCoverage: Bool,
                       edit: NSRange? = nil, anchor: EditorRedrawAnchor? = nil) {
        guard let visible = viewport.range else {
            clearLastPaintedRange()
            return
        }
        let needsCleanup = lastPaintedRange.map { $0 != visible } ?? false
        if needsCleanup, let previous = lastPaintedRange {
            clearPaintedOutside(previous, keeping: visible)
            guard isActive, session.ownsPaint(viewport) else { return }
        }
        styler.invalidate(.range(visible))
        // Cleanup can call back into TextKit. Let the provider remeasure in
        // that case, even when the request still has the same bounds.
        immediate.validate(needsCleanup ? nil : viewport) {
            styler.validate(.range(visible))
        }
        // A token attribute callback can change the presentation or retire the owner.
        guard isActive, session.ownsPaint(viewport) else { return }
        lastPaintedRange = visible
        validationPassCount += 1
        if needsViewportRedraw, let storage = textSystem.textView.textStorage {
            // A pending coverage check can reach this point before the
            // queued jump. Claim both requests on the actual redraw.
            let jump = jumpTicket
            jumpTicket = nil
            needsViewportRedraw = false
            // Notify TextKit about presentation only, using the same mechanism
            // as full-mode recovery but limiting it to the bounded viewport.
            // Install before notifying storage. A reentrant publication must
            // be free to replace this ticket with its newer measurement.
            var insertion = anchor
            if let edit {
                insertion = textSystem.visibleInsertion(after: edit, in: visible)
                guard isActive, session.ownsPaint(viewport) else { return }
                if !checkCoverage {
                    pendingInsertion = insertion
                }
            }
            if checkCoverage {
                checkSettledCoverage(after: viewport, anchor: insertion)
            }
            storage.beginEditing()
            storage.edited(.editedAttributes, range: visible, changeInLength: 0)
            storage.endEditing()
            if let jump, jump == session.paintTicket {
                finishJumpLayout(viewport)
            }
        }
    }

    /// The attribute edit retires the layout of the redrawn paragraphs.
    /// A point lookup at either edge can then start from a fresh estimate.
    /// Rebuild just this bounded span before returning to the jump caller.
    private func finishJumpLayout(_ viewport: MarkdownViewportSession.PaintViewport) {
        guard isActive, let visible = viewport.range, lastPaintedRange == visible,
              !textSystem.isDetachedFromEditorView, let window = textSystem.textView.window,
              session.ownsPaint(viewport) else { return }
        let content = textSystem.contentStorage
        let root = content.documentRange.location
        guard let start = content.location(root, offsetBy: visible.location),
              let end = content.location(start, offsetBy: visible.length),
              let range = NSTextRange(location: start, end: end),
              session.ownsPaint(viewport), isActive, !textSystem.isDetachedFromEditorView,
              textSystem.textView.window === window else { return }
        textSystem.layoutManager.ensureLayout(for: range)
    }

    /// Undo and Redo can move the bottom TextKit fragment without changing
    /// the clip bounds. Compare once after publication. A stable layout needs
    /// no second validation, and a corrective redraw never schedules itself.
    private func checkSettledCoverage(after viewport: MarkdownViewportSession.PaintViewport,
                                      anchor: EditorRedrawAnchor?) {
        let scheduled = pendingCoverage != nil
        pendingCoverage = (viewport, anchor)
        guard !scheduled else { return }
        Task { @MainActor [weak self] in
            await Task.yield()
            guard let self, isActive, let previous = pendingCoverage else { return }
            pendingCoverage = nil
            guard var settled = session.paintViewport(after: previous.viewport), isActive else { return }
            if previous.viewport.range == nil {
                guard settled.range != nil else { return }
                needsViewportRedraw = true
                apply(settled, checkCoverage: true, anchor: previous.anchor)
                return
            }
            if let anchor = previous.anchor {
                textSystem.restoreDisplacedInsertion(anchor) {
                    isActive && session.ownsPaint(settled)
                }
                guard isActive, let current = session.paintViewport(after: settled), isActive else { return }
                settled = current
            }
            guard let visible = settled.range, visible != lastPaintedRange else { return }
            needsViewportRedraw = true
            apply(settled, checkCoverage: false)
        }
    }
}

private extension MarkdownViewportPainter {
    /// Layout can temporarily lose the mounted viewport. Remove only the
    /// previously painted bounded range so stale colour cannot survive there.
    private func clearLastPaintedRange() {
        guard let range = lastPaintedRange else { return }
        lastPaintedRange = nil
        clearPaintedRange(range)
    }

    private func clearPaintedOutside(_ previous: NSRange, keeping visible: NSRange) {
        let overlap = NSIntersectionRange(previous, visible)
        guard overlap.length > 0 else {
            clearPaintedRange(previous)
            return
        }
        if previous.location < overlap.location {
            clearPaintedRange(NSRange(location: previous.location, length: overlap.location - previous.location))
        }
        let previousEnd = NSMaxRange(previous)
        let overlapEnd = NSMaxRange(overlap)
        if overlapEnd < previousEnd {
            clearPaintedRange(NSRange(location: overlapEnd, length: previousEnd - overlapEnd))
        }
    }

    private func clearPaintedRange(_ range: NSRange) {
        guard let layout = textSystem.textView.textLayoutManager,
              let content = layout.textContentManager,
              let storage = textSystem.textView.textStorage,
              range.location < storage.length
        else { return }
        let length = min(range.length, storage.length - range.location)
        guard length > 0 else { return }
        let origin = content.documentRange.location
        guard let start = content.location(origin, offsetBy: range.location),
              let end = content.location(start, offsetBy: length),
              let textRange = NSTextRange(location: start, end: end)
        else { return }
        for key in NeonSyntaxHighlighter.highlighterAttributeKeys {
            layout.removeRenderingAttribute(key, for: textRange)
        }
    }

    private func attachScrollObserverIfNeeded() {
        guard scrollObserver == nil,
              let clip = textSystem.textView.enclosingScrollView?.contentView
        else { return }
        clip.postsBoundsChangedNotifications = true
        scrollObserver = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification, object: clip, queue: nil
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.scheduleRefresh()
            }
        }
    }

    /// Only the first synchronous callback for this exact validation can
    /// reuse its range. Delayed callbacks must consult the live viewport.
    @MainActor
    private final class ImmediateValidation {
        private var pending: MarkdownViewportSession.PaintViewport?

        func validate(_ viewport: MarkdownViewportSession.PaintViewport?, body: () -> Void) {
            pending = viewport
            defer { pending = nil }
            body()
        }

        func take(for range: NSRange) -> MarkdownViewportSession.PaintViewport? {
            defer { pending = nil }
            return pending?.range == range ? pending : nil
        }
    }
}
