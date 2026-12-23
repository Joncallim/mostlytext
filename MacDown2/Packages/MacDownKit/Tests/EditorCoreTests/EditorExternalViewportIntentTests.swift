import AppKit
@testable import EditorCore
import Testing

@MainActor
@Suite("External reload viewport intent")
struct EditorExternalViewportIntentTests {
    enum Navigation: CaseIterable, Sendable {
        case offset, scroll, reveal, selection, multipleSelection
    }

    enum Reload: CaseIterable, Sendable {
        case beforeLayout, afterLayout, removedAnchor
    }

    private func pendingReload(_ reload: Reload = .beforeLayout) throws -> (EditorTextSystem, NSScrollView) {
        let line = "A line that makes the editor scroll.\n"
        let text = String(repeating: line, count: 160)
        let system = EditorTextSystem(identity: UUID().uuidString, initialText: text, configuration: .default)
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 420, height: 180))
        scroll.documentView = system.textView
        system.scrollView = scroll
        system.textView.frame = scroll.bounds
        system.syncFrameHeightToContent()
        system.scrollOffset = 1000
        let viewport = system.viewportSnapshot()
        let top = try #require(viewport.topVisibleUTF16Offset)
        let replacement = reload == .removedAnchor ? String(repeating: line, count: 24) : text
        system.replaceTextFromExternal(replacement, preserving: viewport, clearUndo: true)
        system.frameSyncTask?.cancel()
        if reload == .removedAnchor {
            try #require(top > replacement.utf16.count)
            // The new file still scrolls, so a stale offset could move it.
            system.syncFrameHeightToContent()
            try #require(system.textView.frame.height > scroll.contentView.bounds.height)
        }
        return (system, scroll)
    }

    @Test("new navigation supersedes either reload pass", arguments: Navigation.allCases, Reload.allCases)
    func navigationSupersedesReload(navigation: Navigation, reload: Reload) throws {
        let (system, scroll) = try pendingReload(reload)
        defer { withExtendedLifetime(scroll) {} }
        if reload == .afterLayout {
            system.syncFrameHeightToContent()
            #expect(system.applyPendingExternalViewport())
        }
        let range = NSRange(location: 5, length: 0)
        switch navigation {
        case .offset: system.scrollOffset = 40
        case .scroll: system.scrollToVisible(utf16Range: range)
        case .reveal: system.revealSelection(utf16Range: range, flash: false)
        case .selection: system.selectedRange = range
        case .multipleSelection: system.selectionSet = EditorSelectionSet(single: range)
        }
        let newOffset = system.scrollOffset
        for _ in 0 ..< 2 {
            #expect(!system.applyPendingExternalViewport())
            system.applyPendingScrollOffset()
            #expect(system.scrollOffset == newOffset)
        }
        #expect(system.pendingExternalViewport == nil)
        #expect(system.pendingExternalViewportRevision == nil)
        #expect(system.pendingScrollOffset == nil)
    }

    @Test("a removed source anchor still restores a clamped offset without new input")
    func removedAnchorFallsBackToTheClip() throws {
        let (system, scroll) = try pendingReload(.removedAnchor)
        defer { withExtendedLifetime(scroll) {} }
        let offset = try #require(system.pendingScrollOffset)
        let maxY = system.textView.frame.height - scroll.contentView.bounds.height
        try #require(offset > maxY && maxY > 0)
        #expect(system.pendingExternalViewport?.topVisibleUTF16Offset == nil)
        #expect(system.pendingExternalViewport?.topVisibleFragmentOffset == nil)
        #expect(!system.applyPendingExternalViewport())
        system.applyPendingScrollOffset()
        #expect(abs(system.scrollOffset - maxY) <= 1)
        #expect(system.pendingScrollOffset == nil)
    }

    @Test("only changed native selections revoke the reload")
    func changedSelectionSupersedesReload() throws {
        let (system, scroll) = try pendingReload()
        defer { withExtendedLifetime(scroll) {} }
        let coordinator = EditingAssistIntegrationSupport.makeCoordinator(system: system)
        let notification = Notification(name: NSTextView.didChangeSelectionNotification, object: system.textView)
        coordinator.textViewDidChangeSelection(notification)
        system.frameSyncTask?.cancel()
        #expect(system.pendingExternalViewport != nil)
        system.textView.setSelectedRange(NSRange(location: 5, length: 0))
        coordinator.textViewDidChangeSelection(notification)
        system.frameSyncTask?.cancel()
        #expect(!system.applyPendingExternalViewport())
        #expect(system.pendingScrollOffset == nil)
    }

    @Test("user live scroll revokes reload; layout and stale scroll views do not")
    func userScrollSupersedesReload() throws {
        let (system, scroll) = try pendingReload()
        let coordinator = EditingAssistIntegrationSupport.makeCoordinator(system: system)
        coordinator.scrollViewDidScroll(Notification(
            name: NSView.boundsDidChangeNotification,
            object: scroll.contentView
        ))
        coordinator.editorLayoutDidChange(Notification(
            name: NSView.frameDidChangeNotification,
            object: system.textView
        ))
        coordinator.userDidScroll(Notification(name: NSScrollView.didLiveScrollNotification, object: NSScrollView()))
        #expect(system.pendingExternalViewport != nil)
        coordinator.userDidScroll(Notification(name: NSScrollView.didLiveScrollNotification, object: scroll))
        #expect(!system.applyPendingExternalViewport())
        #expect(system.pendingScrollOffset == nil)
    }

    @Test("cancelling a layout-free reload clears only its own raw fallback")
    func rawOffsetOwnership() {
        let system = EditorTextSystem(identity: UUID().uuidString, initialText: "old", configuration: .default)
        system.replaceTextFromExternal(
            "new",
            preserving: .init(selectedRange: .init(location: 0, length: 0), scrollOffset: 100),
            clearUndo: true
        )
        system.frameSyncTask?.cancel()
        system.cancelPendingExternalViewport()
        #expect(system.pendingScrollOffset == nil)
        system.scrollOffset = 42
        system.cancelPendingExternalViewport()
        #expect(system.pendingScrollOffset == 42)
    }
}
