import AppKit
@testable import EditorCore
import Foundation
import SwiftUI
import Testing

/// EPIC-22 Slice 2a — exercises `EditorView.makeNSView`/`dismantleNSView`
/// through the REAL SwiftUI `NSViewRepresentable` path (via
/// `NSHostingView`), not the lighter
/// `EditingAssistIntegrationSupport.makeSystem`/`makeCoordinator` helper
/// every other suite in this file uses.
///
/// This distinction is not academic: an earlier version of the
/// undo/redo-triggered gutter redraw registered its `NotificationCenter`
/// observer against `system.undoManager` evaluated inside `makeNSView`,
/// before the view had a window -- at which point it resolves to a
/// throwaway fallback manager, never the real one the window later
/// installs. Every OTHER test in this package mounts a bare
/// `EditorTextSystem`/`Coordinator` directly and never calls `makeNSView`
/// at all, so none of them could have caught that this specific
/// registration never actually fires in production. This suite exists
/// specifically to close that gap.
@MainActor
@Suite("EditorView real makeNSView path", .serialized)
struct EditorViewRealMountTests {
    private typealias Support = EditorViewRealMountSupport

    @Test func attachmentCallbackRunsAfterSameSizeWindowAttachment() async throws {
        let store = EditorTextSystemStore()
        let identity = UUID().uuidString
        let signals = AsyncStream<Void>.makeStream()
        let mounted = Support.mount(
            initialText: "text",
            store: store,
            identity: identity,
            onLayoutChange: {
                guard let system = store.existingSystem(for: identity),
                      system.textView.window != nil,
                      !system.textView.bounds.isEmpty
                else { return }
                signals.continuation.yield(())
            }
        )
        defer { Support.close(mounted) }
        let scrollView = try #require(Support.findScrollView(in: mounted.hostingView))
        #expect(scrollView.window === mounted.window)
        #expect(scrollView.bounds.size == CGSize(width: 400, height: 300))
        #expect(await Support.waitForSignal(signals.stream))
    }

    @Test func zeroSizeAttachmentCanReportUsableLayoutAfterWindowResize() async throws {
        let store = EditorTextSystemStore()
        let identity = UUID().uuidString
        let signals = AsyncStream<Void>.makeStream()
        let resizedSignals = AsyncStream<Void>.makeStream()
        var waitingForResize = false
        let mounted = Support.mount(
            initialText: "text",
            store: store,
            identity: identity,
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
            onLayoutChange: {
                guard let system = store.existingSystem(for: identity),
                      system.textView.window != nil,
                      !system.textView.bounds.isEmpty
                else { return }
                if waitingForResize {
                    resizedSignals.continuation.yield(())
                } else {
                    signals.continuation.yield(())
                }
            }
        )
        defer { Support.close(mounted) }
        let scrollView = try #require(Support.findScrollView(in: mounted.hostingView))
        #expect(await Support.waitForSignal(signals.stream))
        mounted.hostingView.frame = NSRect(x: 0, y: 0, width: 0, height: 0)
        mounted.hostingView.layoutSubtreeIfNeeded()
        #expect(mounted.hostingView.bounds.isEmpty)

        waitingForResize = true
        mounted.window.setContentSize(NSSize(width: 400, height: 300))
        mounted.hostingView.frame = NSRect(x: 0, y: 0, width: 400, height: 300)
        mounted.hostingView.layoutSubtreeIfNeeded()
        #expect(await Support.waitForSignal(resizedSignals.stream))
        #expect(scrollView.window === mounted.window)
        #expect(scrollView.bounds.width > 0)
        #expect(scrollView.bounds.height > 0)
    }

    /// `makeNSView` pre-sized the text view with one `boundingRect` over the whole document, which is quadratic for
    /// CJK/emoji text: an 80 KB document froze the main thread for seconds when its tab opened.
    @Test func openingALargeCJKDocumentDoesNotFreezeTheMainThread() {
        let paragraph = String(repeating: "日本語のテキスト🙂", count: 40)
        let text = (0 ..< 80).map { _ in paragraph }.joined(separator: "\n")
        let start = ContinuousClock.now

        let mounted = Support.mount(initialText: text)
        defer { mounted.window.orderOut(nil) }

        #expect(ContinuousClock.now - start < .seconds(1))
    }

    @Test func fullLifecycleThroughRealSwiftUIMountingEditUndoRedoAndDismantle() throws {
        let store = EditorTextSystemStore()
        let identity = UUID().uuidString

        // Captured BEFORE mounting. The undo manager is the tab's own and keeps
        // its identity through mounting (it used to switch to the WINDOW's
        // manager, which every tab of a window shares).
        let systemBeforeMount = store.system(for: identity, initialText: "a", configuration: .default)
        let preMountUndoManagerIdentity = ObjectIdentifier(systemBeforeMount.undoManager)

        let mounted = Support.mount(initialText: "a", store: store, identity: identity)
        defer { mounted.window.orderOut(nil) }

        let scrollView = try #require(Support.findScrollView(in: mounted.hostingView), "makeNSView did not run")
        let gutter = try #require(scrollView.verticalRulerView as? EditorGutterView)

        let system = store.system(for: identity, initialText: "a", configuration: .default)
        #expect(
            preMountUndoManagerIdentity == ObjectIdentifier(system.undoManager),
            "the tab's undo manager must keep its identity once mounted in a real window"
        )
        #expect(system.textView.undoManager === system.undoManager)

        assertUndoRedoDrivesGutter(system: system, gutter: gutter, document: mounted.document)
        try assertDismantleLeavesNoObserver(scrollView: scrollView, system: system)
    }

    /// Edit past a digit boundary, then undo/redo, asserting the gutter
    /// tracks each direction without any extra prompting.
    private func assertUndoRedoDrivesGutter(system: EditorTextSystem, gutter: EditorGutterView,
                                            document: Support.Document) {
        let grownText = (1 ... 200).map { "line \($0)" }.joined(separator: "\n")
        system.textView.insertText(
            grownText,
            replacementRange: NSRange(location: 0, length: (system.text as NSString).length)
        )
        #expect(document.text == grownText)
        #expect(system.undoManager.canUndo)
        let thicknessAfterGrowing = gutter.ruleThickness

        system.undoManager.undo()
        #expect(document.text == "a")
        #expect(system.text == document.text)
        #expect(system.undoManager.canRedo)
        #expect(
            gutter.ruleThickness < thicknessAfterGrowing,
            "gutter did not shrink after undo through the real makeNSView-mounted path"
        )

        // Redo must grow it back too -- proving the fix isn't
        // one-directional (e.g. an observer that only happens to fire once).
        system.undoManager.redo()
        #expect(document.text == grownText)
        #expect(system.text == document.text)
        #expect(
            gutter.ruleThickness == thicknessAfterGrowing,
            "gutter did not grow back after redo through the real makeNSView-mounted path"
        )
    }

    enum Action: CaseIterable {
        case undo, redo, typing
    }

    @Test("Adopting a replacement before the next render resizes the ruler immediately", arguments: Action.allCases)
    func replacementBeforeRender(_ action: Action) throws {
        let grows = action == .redo
        let mounted = Support.mount(initialText: "a")
        defer { Support.close(mounted) }
        let system = try #require(mounted.store.existingSystem(for: mounted.identity))
        let scroll = try #require(Support.findScrollView(in: mounted.hostingView))
        let gutter = try #require(scroll.verticalRulerView as? EditorGutterView)
        let small = gutter.ruleThickness
        let lines = (1 ... 200).map { "line \($0)" }.joined(separator: "\n")
        system.textView.insertText(lines, replacementRange: NSRange(location: 0, length: 1))
        try #require(mounted.document.text == lines)
        let large = gutter.ruleThickness
        try #require(large > small)
        if grows {
            system.undoManager.undo()
            try #require(system.undoManager.canRedo)
            try #require(gutter.ruleThickness == small)
        }
        // The new model has arrived but SwiftUI has not pushed it yet.
        let next = grows ? "new \(lines)" : "new"
        mounted.document.text = next
        switch action {
        case .undo: system.undoManager.undo()
        case .redo: system.undoManager.redo()
        case .typing: system.textView.insertText("z", replacementRange: NSRange(location: 1, length: 0))
        }
        #expect(system.text == next)
        #expect(mounted.document.text == next)
        #expect(!system.undoManager.canRedo)
        #expect(!system.undoManager.canUndo)
        #expect(system.lineIndex.lineCount == (grows ? 200 : 1))
        #expect(gutter.ruleThickness == (grows ? large : small))
    }

    /// Dispatch through the representable protocol and give any leaked
    /// observers a live ruler. Nil references alone would mask a callback.
    private func assertDismantleLeavesNoObserver(
        scrollView: NSScrollView,
        system: EditorTextSystem
    ) throws {
        let coordinator = try #require(
            system.textView.delegate as? EditorView.Coordinator,
            "expected the real Coordinator to still be the text view's delegate before dismantle"
        )

        Support.dismantleThroughTheProtocol(EditorView.self, scrollView, coordinator)

        #expect(coordinator.gutterView == nil, "dismantleNSView did not clear the coordinator's gutterView")

        try #require(coordinator.system === system)
        try #require(system.lineIndex.lineCount == 200)
        let scratchScrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        let scratchGutter = EditorGutterView(scrollView: scratchScrollView, system: system)
        coordinator.gutterView = scratchGutter
        let thicknessBeforeSyntheticNotifications = scratchGutter.ruleThickness
        // The detached editor no longer has an editing delegate. Set the
        // text directly so the index really crosses a digit boundary.
        system.setText("a")
        try #require(system.lineIndex.lineCount == 1)
        try #require(scratchGutter.ruleThickness == thicknessBeforeSyntheticNotifications)

        NotificationCenter.default.post(name: .NSUndoManagerDidUndoChange, object: system.undoManager)
        NotificationCenter.default.post(name: .NSUndoManagerDidRedoChange, object: system.undoManager)

        #expect(scratchGutter.ruleThickness == thicknessBeforeSyntheticNotifications)
        scratchGutter.updateThickness()
        #expect(scratchGutter.ruleThickness < thicknessBeforeSyntheticNotifications)
    }

    @Test func gutterResizesAfterAModelTextPushAcrossADigitBoundaryGrowing() throws {
        let mounted = Support.mount(initialText: "a")
        defer { mounted.window.orderOut(nil) }

        let scrollView = try #require(Support.findScrollView(in: mounted.hostingView), "makeNSView did not run")
        let gutter = try #require(scrollView.verticalRulerView as? EditorGutterView)
        let thicknessBefore = gutter.ruleThickness
        let lineCountBefore = mounted.store.system(
            for: mounted.identity,
            initialText: "",
            configuration: .default
        ).lineIndex.lineCount

        // 9 -> 100 lines, through the BINDING (a model-driven change, e.g.
        // a document reload), not through `textView.insertText` -- this
        // goes through `updateNSView`'s `system.setText(text)` path, which
        // bypasses the incremental delegate hooks entirely.
        Support.pushModelText((1 ... 100).map { "line \($0)" }.joined(separator: "\n"), into: mounted)

        let system = mounted.store.system(for: mounted.identity, initialText: "", configuration: .default)
        #expect(system.lineIndex.lineCount == 100)
        #expect(system.lineIndex.lineCount > lineCountBefore)
        #expect(
            gutter.ruleThickness > thicknessBefore,
            "gutter did not resize after a growing model text push crossing a digit boundary"
        )
    }

    @Test func gutterResizesAfterAModelTextPushAcrossADigitBoundaryShrinking() throws {
        let mounted = Support.mount(initialText: (1 ... 100).map { "line \($0)" }.joined(separator: "\n"))
        defer { mounted.window.orderOut(nil) }

        let scrollView = try #require(Support.findScrollView(in: mounted.hostingView), "makeNSView did not run")
        let gutter = try #require(scrollView.verticalRulerView as? EditorGutterView)
        gutter.updateThickness()
        let thicknessBefore = gutter.ruleThickness

        // 100 -> 9 lines, the mirror direction: shrinking must update the
        // ruler immediately too, not just growing.
        Support.pushModelText((1 ... 9).map { "line \($0)" }.joined(separator: "\n"), into: mounted)

        let system = mounted.store.system(for: mounted.identity, initialText: "", configuration: .default)
        #expect(system.lineIndex.lineCount == 9)
        #expect(
            gutter.ruleThickness < thicknessBefore,
            "gutter did not shrink after a shrinking model text push crossing a digit boundary"
        )
    }

    @Test func gutterExposesBasicAccessibilityMetadataWithoutPerLineChildren() throws {
        let mounted = Support.mount(initialText: (1 ... 50).map { "line \($0)" }.joined(separator: "\n"))
        defer { mounted.window.orderOut(nil) }

        let scrollView = try #require(Support.findScrollView(in: mounted.hostingView), "makeNSView did not run")
        let gutter = try #require(scrollView.verticalRulerView as? EditorGutterView)

        #expect(gutter.isAccessibilityElement())
        #expect(gutter.accessibilityIdentifier() == "editorGutter")
        #expect(!(gutter.accessibilityLabel() ?? "").isEmpty)
        // A single accessibility element for the whole ruler -- VoiceOver
        // must not be asked to traverse one child per visible line.
        #expect((gutter.accessibilityChildren() ?? []).isEmpty)
    }

    @Test func anOlderMountsTeardownDoesNotDetachANewerMount() {
        let system = EditingAssistIntegrationSupport.makeSystem(text: "text")
        let older = EditingAssistIntegrationSupport.makeCoordinator(system: system)
        let olderScroll = NSScrollView(frame: .zero)
        system.scrollView = olderScroll

        let newer = EditingAssistIntegrationSupport.makeCoordinator(system: system)
        let newerScroll = NSScrollView(frame: .zero)
        system.scrollView = newerScroll
        system.textView.delegate = newer

        Support.dismantleThroughTheProtocol(EditorView.self, olderScroll, older)

        #expect(system.textView.delegate === newer)
        #expect(system.scrollView === newerScroll)
    }

    @Test func theCurrentMountsTeardownDetachesTheSharedTextViewAndScrollView() {
        let system = EditingAssistIntegrationSupport.makeSystem(text: "text")
        let coordinator = EditingAssistIntegrationSupport.makeCoordinator(system: system)
        let scroll = NSScrollView(frame: .zero)
        system.scrollView = scroll

        Support.dismantleThroughTheProtocol(EditorView.self, scroll, coordinator)

        #expect(system.textView.delegate == nil)
        #expect(system.scrollView == nil)
    }
}

extension EditorViewRealMountTests {
    @Test func gutterVisibleRegionStaysInsideTheEditorAfterAJumpToTheEnd() throws {
        let text = String(repeating: "line\n", count: 202)
        let mounted = Support.mount(initialText: text)
        defer { Support.close(mounted) }
        let scroll = try #require(Support.findScrollView(in: mounted.hostingView))
        let gutter = try #require(scroll.verticalRulerView as? EditorGutterView)
        let system = try #require(mounted.store.existingSystem(for: mounted.identity))
        let clip = scroll.contentView
        system.textView.selectAll(nil)
        system.textView.moveRight(nil)
        let bottom = system.textView.frame.height - clip.bounds.height
        try #require(bottom > clip.bounds.height)
        clip.scroll(to: NSPoint(x: 0, y: bottom))
        scroll.reflectScrolledClipView(clip)
        mounted.window.displayIfNeeded()

        // The ruler draws visible lines only. A standalone call to its
        // drawing method would miss AppKit's scrolling and clipping.
        #expect(system.currentLogicalLine == 203)
        #expect(!gutter.visibleRect.isEmpty)
        #expect(gutter.bounds.contains(gutter.visibleRect))
    }
}

extension EditorViewRealMountTests {
    @Test("Preview's source wins over a provisional editor frame", arguments: [0, 1500])
    func previewLineBeforeWindowAttachment(fallback: Int) async throws {
        let source = String(repeating: "## Section 0000\r\n\r\n", count: 120)
        let system = EditorTextSystem(identity: UUID().uuidString, initialText: source, configuration: .default)
        let selection = NSRange(location: 40, length: 2)
        system.selectedRange = selection
        system.scrollOffset = CGFloat(fallback)
        system.rememberPreviewPosition(line: 161, utf16Offset: 1520, sourceLength: source.utf16.count)
        try #require(system.requestedOrVisiblePosition().topVisibleUTF16Offset == 1520)
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 100, height: 80))
        defer { system.prepareForDeallocation() }
        scroll.documentView = system.textView
        system.textView.frame = scroll.bounds
        system.scrollView = scroll
        let initial = scroll.contentView.bounds.origin
        system.restoreViewportOnMount()
        await system.frameSyncTask?.value
        #expect(system.isRestoringReadingPosition)
        #expect(scroll.contentView.bounds.origin == initial)
        #expect(system.requestedOrVisiblePosition().topVisibleUTF16Offset == 1520)
        #expect(system.selectedRange == selection)
        EditorView.dismantleNSView(scroll, coordinator: EditingAssistIntegrationSupport.makeCoordinator(system: system))
        #expect(system.requestedOrVisiblePosition().topVisibleUTF16Offset == 1520)
        system.scrollView = scroll
        system.restoreViewportOnMount()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 630, height: 250),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        defer { window.orderOut(nil); window.close() }
        window.contentView = scroll
        window.orderFront(nil)
        scroll.layoutSubtreeIfNeeded()
        let coordinator = EditingAssistIntegrationSupport.makeCoordinator(system: system)
        coordinator.editorAttachmentDidChange()
        await system.frameSyncTask?.value
        #expect(!system.isRestoringReadingPosition)
        #expect(system.topVisibleUTF16Offset == 1520)
        #expect(system.selectedRange == selection)
    }
}
