import AppKit
import EditorCore
import Foundation
import Neon
import SwiftTreeSitterLayer

/// The parser/cache lifetime behind one mounted large-Markdown editor.
///
/// The storage gate calls `didEdit` for every actual character mutation.
/// A paired parse may start off the main actor immediately. Display and
/// publication require the same storage generation after editing. This type
/// does not paint or replace the existing large-file fallback by itself.
@MainActor
final class MarkdownViewportSession {
    typealias SnapshotParser = @Sendable (String, GrammarRegistry) async throws -> LanguageLayerTreeSnapshot

    private struct LocalParseWork: Sendable {
        let ticket: MarkdownParseAuthority.Ticket
        let window: MarkdownSectionCache.Window
        let content: String
        let delta: Int
        let expectedLength: Int
    }

    /// Optional measurement seam. Request time precedes queue admission, so
    /// request-to-resolution includes any queue wait and the physical parse.
    enum TimingEvent: Equatable {
        case storageEdit
        case parseRequested
        case parseResolved
        case published
    }

    var onTimingEvent: ((TimingEvent, UInt64) -> Void)?

    private let textSystem: EditorTextSystem
    private let registry: GrammarRegistry
    private let parseSnapshot: SnapshotParser
    private weak var boundStorage: NSTextStorage?
    private let authority = MarkdownParseAuthority()
    private let pairing = MarkdownEditPairing<MarkdownSectionCache.Window>()
    private var cache: MarkdownSectionCache?
    private var cacheMatchesStorage = false
    private let cacheRetirement = BoundedMarkdownCacheRetirement.shared
    private var parseTask: Task<Void, Never>?
    private var isActive = true

    enum Publication {
        case invalidated
        case parsed
    }

    var onPublication: ((Publication) -> Void)?
    private(set) var selectedWindowCount = 0
    private(set) var matchedWindowCount = 0
    private(set) var unpairedWindowCount = 0
    private(set) var historyEditAdmissionCount = 0
    private(set) var localParseCount = 0
    private(set) var fullParseCount = 0

    init(textSystem: EditorTextSystem, registry: GrammarRegistry,
         parseSnapshot: @escaping SnapshotParser = { source, registry in
             try await MarkdownViewportParseQueue.shared.snapshot(source: source, registry: registry)
         }) {
        self.textSystem = textSystem
        self.registry = registry
        self.parseSnapshot = parseSnapshot
        boundStorage = textSystem.textView.textStorage
    }

    func begin() {
        guard isActive else { return }
        authority.invalidatePresentation()
        guard let ticket = authority.ticket() else { return }
        parseTask?.cancel()
        retireCache()
        cacheMatchesStorage = false
        onPublication?(.invalidated)
        startFullParse(ticket: ticket)
    }

    /// `oldSource` belongs to mutable TextKit storage and is used only in this
    /// call. The pairing object retains only the selected bounded window's
    /// owned content so TextKit's widened paragraph range can be verified.
    func prepare(range: NSRange, replacement: String, oldSource: NSString) {
        guard isActive else { return }
        pairing.prepare(range: range, replacement: replacement, oldSource: oldSource,
                        verificationRange: { $0.old }, select: { source, edit, replacement in
                            guard cacheMatchesStorage, let cache,
                                  let visible = boundedViewport()
                            else { return nil }
                            let selected = cache.select(
                                source: source,
                                edit: edit,
                                replacement: replacement,
                                visible: visible
                            ) ?? cache.selectStructuralHeading(
                                source: source,
                                edit: edit,
                                replacement: replacement,
                                visible: visible
                            )
                            if selected != nil {
                                selectedWindowCount &+= 1
                            }
                            return selected
                        })
    }

    /// Called from `HighlightingStorageGate.didProcessCharacterEditWithGeometry`.
    /// Only pairing and a bounded new-window copy happen within the storage
    /// delegate; parsing and publication are deferred.
    func didEdit(range: NSRange, delta: Int, postSource: NSString) {
        guard isActive else { return }
        emitTiming(.storageEdit)
        authority.noteStorageEdit()
        parseTask?.cancel()
        parseTask = nil
        let wasCurrent = cacheMatchesStorage
        cacheMatchesStorage = false
        let hadPreEdit = pairing.hadPreEdit
        let match = pairing.complete(editedRange: range, delta: delta, postSource: postSource)
        if match != nil {
            matchedWindowCount &+= 1
        }
        guard let ticket = authority.ticket() else { return }
        Task { @MainActor [weak self] in
            guard let self, authority.admits(ticket), !cacheMatchesStorage else { return }
            onPublication?(.invalidated)
        }
        if let window = match?.candidate, cache != nil,
           window.new.location >= 0,
           window.new.location <= postSource.length,
           window.new.length <= postSource.length - window.new.location {
            let content = postSource.substring(with: window.new)
            startLocalParse(ticket: ticket, window: window, content: content,
                            delta: delta, expectedLength: postSource.length)
            return
        }

        scheduleUnpairedOrFullParse(ticket: ticket, range: range, delta: delta, length: postSource.length,
                                    mayUseCache: !hadPreEdit && wasCurrent && cache != nil)
    }

    private func scheduleUnpairedOrFullParse(ticket: MarkdownParseAuthority.Ticket, range: NSRange,
                                             delta: Int, length: Int, mayUseCache: Bool) {
        // Undo state is only available now. Layout reads must wait for processEditing to finish.
        let probe = mayUseCache ? historyEditProbe(editedRange: range, postLength: length) : nil
        if !mayUseCache {
            retireCache()
        }
        parseTask = Task { @MainActor [weak self] in
            guard let self, authority.admits(ticket) else { return }
            let visible = mayUseCache ? (probe ?? boundedViewport()) : nil
            // Layout can synchronously edit, replace, or detach the owner.
            // Reacquire the storage instead of retaining its mutable string.
            guard authority.admits(ticket), let storage = boundStorage,
                  textSystem.textView.textStorage === storage, storage.length == length
            else { return }
            if let visible, let window = cache?.selectUnpairedPostEdit(
                postSource: storage.mutableString, editedRange: range, delta: delta, visible: visible
            ) {
                unpairedWindowCount &+= 1
                if probe != nil {
                    historyEditAdmissionCount &+= 1
                }
                startLocalParse(
                    ticket: ticket,
                    window: window,
                    content: storage.mutableString.substring(with: window.new),
                    delta: delta,
                    expectedLength: length
                )
            } else {
                retireCache()
                startFullParse(ticket: ticket)
            }
        }
    }

    private func retireCache() {
        guard let cache else { return }
        self.cache = nil
        cacheRetirement.retire(cache)
    }

    func invalidatePresentation() {
        guard isActive else { return }
        authority.invalidatePresentation()
        parseTask?.cancel()
        parseTask = nil
        if !cacheMatchesStorage, let ticket = authority.ticket() {
            startFullParse(ticket: ticket)
        }
        onPublication?(.invalidated)
    }

    func tearDown() {
        guard isActive else { return }
        isActive = false
        authority.tearDown()
        pairing.discard()
        parseTask?.cancel()
        parseTask = nil
        retireCache()
        cacheMatchesStorage = false
        onPublication = nil
        onTimingEvent = nil
    }

    func visibleTokens(in requested: NSRange? = nil) -> [Token] {
        guard cacheMatchesStorage, let viewport = paintViewport(), let range = viewport.range else { return [] }
        return application(for: requested ?? range, measured: viewport).tokens
    }

    /// A deterministic test seam. The task may first schedule a replacement
    /// parse after an unsupported edit, so observe that second task too.
    func waitForPendingParse() async {
        for _ in 0 ..< 3 {
            let task = parseTask
            await task?.value
            if cacheMatchesStorage || task == nil {
                return
            }
            await Task.yield()
        }
    }

    var pendingParseForTesting: Task<Void, Never>? {
        parseTask
    }

    private func boundedViewport() -> NSRange? {
        guard let visible = textSystem.visibleUTF16Range,
              visible.length > 0,
              visible.length <= MarkdownSectionCache.windowLimit
        else { return nil }
        return visible
    }

    /// TextKit can temporarily remove layout authority during undo/redo.
    /// This probe only selects a verified local parse; visibleTokens still
    /// requires the real viewport before any paint.
    private func historyEditProbe(editedRange: NSRange, postLength: Int) -> NSRange? {
        guard textSystem.undoManager.isUndoing || textSystem.undoManager.isRedoing,
              editedRange.location >= 0, editedRange.location < postLength
        else { return nil }
        return NSRange(location: editedRange.location, length: 1)
    }

    private func startFullParse(ticket: MarkdownParseAuthority.Ticket) {
        guard authority.admits(ticket) else { return }
        fullParseCount &+= 1
        let source = textSystem.textView.string
        let registry = registry
        let parseSnapshot = parseSnapshot
        let requestedAt = DispatchTime.now().uptimeNanoseconds
        emitTiming(.parseRequested)
        // TextKit can occupy the main actor after this callback. Begin the
        // bounded parse independently; only the ticketed publication returns.
        parseTask = Task.detached(priority: .userInitiated) { [weak self] in
            let enteredAt = DispatchTime.now().uptimeNanoseconds
            let snapshot = try? await parseSnapshot(source, registry)
            let returnedAt = DispatchTime.now().uptimeNanoseconds
            if ProcessInfo.processInfo.environment["MACDOWN_VIEWPORT_DISPLAY_BENCH"] == "1" {
                print("VIEWPORT-SESSION-PHASE kind=full utf16=\((source as NSString).length) " +
                    "task_wait_ms=\(Double(enteredAt - requestedAt) / 1_000_000) " +
                    "snapshot_ms=\(Double(returnedAt - enteredAt) / 1_000_000)")
            }
            await self?.publishFullParse(ticket: ticket, source: source, snapshot: snapshot,
                                         resolvedAt: returnedAt)
        }
    }

    private func startLocalParse(ticket: MarkdownParseAuthority.Ticket,
                                 window: MarkdownSectionCache.Window, content: String,
                                 delta: Int, expectedLength: Int) {
        localParseCount &+= 1
        let work = LocalParseWork(ticket: ticket, window: window, content: content,
                                  delta: delta, expectedLength: expectedLength)
        let registry = registry
        let parseSnapshot = parseSnapshot
        let requestedAt = DispatchTime.now().uptimeNanoseconds
        emitTiming(.parseRequested)
        // The next visible paint must not wait for a main-actor parse kickoff.
        parseTask = Task.detached(priority: .userInitiated) { [weak self] in
            let enteredAt = DispatchTime.now().uptimeNanoseconds
            let snapshot = try? await parseSnapshot(content, registry)
            let returnedAt = DispatchTime.now().uptimeNanoseconds
            if ProcessInfo.processInfo.environment["MACDOWN_VIEWPORT_DISPLAY_BENCH"] == "1" {
                print("VIEWPORT-SESSION-PHASE kind=local utf16=\((content as NSString).length) " +
                    "task_wait_ms=\(Double(enteredAt - requestedAt) / 1_000_000) " +
                    "snapshot_ms=\(Double(returnedAt - enteredAt) / 1_000_000)")
            }
            await self?.publishLocalParse(work: work, snapshot: snapshot, resolvedAt: returnedAt)
        }
    }

    private func emitTiming(_ event: TimingEvent) {
        onTimingEvent?(event, DispatchTime.now().uptimeNanoseconds)
    }
}

private extension MarkdownViewportSession {
    private func publishFullParse(ticket: MarkdownParseAuthority.Ticket, source: String,
                                  snapshot: LanguageLayerTreeSnapshot?, resolvedAt: UInt64) {
        emitPublicationWait(resolvedAt)
        emitTiming(.parseResolved)
        guard authority.admits(ticket), let snapshot,
              textSystem.textView.textStorage === boundStorage,
              textSystem.textView.textStorage?.length == (source as NSString).length
        else { return }
        cache = try? MarkdownSectionCache(source: source, snapshot: snapshot)
        cacheMatchesStorage = cache != nil
        emitTiming(.published)
        onPublication?(.parsed)
    }

    private func publishLocalParse(work: LocalParseWork, snapshot: LanguageLayerTreeSnapshot?, resolvedAt: UInt64) {
        emitPublicationWait(resolvedAt)
        emitTiming(.parseResolved)
        guard authority.admits(work.ticket),
              textSystem.textView.textStorage === boundStorage,
              textSystem.textView.textStorage?.length == work.expectedLength
        else { return }
        guard let snapshot, var cache else {
            retireCache()
            startFullParse(ticket: work.ticket)
            return
        }
        do {
            try cache.replace(work.window, with: snapshot, content: work.content, delta: work.delta)
            self.cache = cache
            cacheMatchesStorage = true
            emitTiming(.published)
            onPublication?(.parsed)
        } catch {
            retireCache()
            cacheMatchesStorage = false
            startFullParse(ticket: work.ticket)
        }
    }

    private func emitPublicationWait(_ resolvedAt: UInt64) {
        guard ProcessInfo.processInfo.environment["MACDOWN_VIEWPORT_DISPLAY_BENCH"] == "1" else { return }
        let enteredAt = DispatchTime.now().uptimeNanoseconds
        print("VIEWPORT-PUBLICATION-PHASE actor_wait_ms=\(Double(enteredAt - resolvedAt) / 1_000_000)")
    }
}

extension MarkdownViewportSession {
    struct PaintViewport {
        let range: NSRange?
        fileprivate let ticket: MarkdownParseAuthority.Ticket
        fileprivate let visibleRect: NSRect
    }

    /// A missing range can still authorize cleanup. A superseded owner cannot.
    func paintViewport() -> PaintViewport? {
        guard let ticket = authority.ticket(), let storage = textSystem.textView.textStorage,
              storage === boundStorage, !textSystem.textView.hasMarkedText()
        else { return nil }
        let rect = textSystem.textView.visibleRect
        let viewport = PaintViewport(range: boundedViewport(), ticket: ticket, visibleRect: rect)
        return ownsPaint(viewport) ? viewport : nil
    }

    /// Remeasure only for the same parse and presentation. Layout itself
    /// may reenter the editor and replace the current ticket.
    func paintViewport(after previous: PaintViewport) -> PaintViewport? {
        guard authority.admits(previous.ticket), let current = paintViewport(),
              current.ticket == previous.ticket else { return nil }
        return current
    }

    func ownsPaint(_ viewport: PaintViewport) -> Bool {
        guard isActive, let storage = textSystem.textView.textStorage, storage === boundStorage,
              !textSystem.textView.hasMarkedText(), viewport.visibleRect == textSystem.textView.visibleRect,
              authority.admits(viewport.ticket)
        else { return false }
        guard let range = viewport.range else { return true }
        return range.location >= 0 && range.location <= storage.length &&
            range.length > 0 && range.length <= storage.length - range.location
    }

    /// Clip and query using the same measurement. A valid viewport with a
    /// pending parse needs plain text, but a different owner must not be touched.
    func application(for requested: NSRange, measured: PaintViewport? = nil) -> TokenApplication {
        guard let viewport = measured ?? paintViewport(), ownsPaint(viewport), let range = viewport.range,
              let storage = textSystem.textView.textStorage, requested.location != NSNotFound,
              requested.location >= 0, requested.length > 0, requested.location <= storage.length,
              requested.length <= storage.length - requested.location
        else { return .noChange }
        let clip = NSIntersectionRange(requested, range)
        guard clip.length > 0 else { return .noChange }
        let tokens = cacheMatchesStorage ? (try? cache?.tokens(in: clip)) : nil
        return TokenApplication(tokens: tokens ?? [], range: clip, action: .replace)
    }
}
