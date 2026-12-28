import AppKit
import EditorCore
import FileCore
import Foundation
@testable import MacDown2
import MarkdownEngine
import Testing
import Workspace

extension SessionViewStateRoundTripTests {
    enum Opening: CaseIterable, Sendable {
        case split, paged, editorOnly, previewOnly, roundTrip, previewMoved, previewReload, previewReparse
        case hiddenMultiSelection, previewQuit, previewQuitNewerDraft

        var relaunches: Bool {
            self == .previewQuit || self == .previewQuitNewerDraft
        }

        var readsInPreview: Bool {
            self == .previewMoved || reloadsInPreview || self == .previewReparse
        }

        var reloadsInPreview: Bool {
            self == .previewReload || self == .hiddenMultiSelection || relaunches
        }

        var layout: PreviewLayoutMode {
            switch self {
            case .split, .paged, .roundTrip, .hiddenMultiSelection: .split(fraction: 0.5)
            case .editorOnly: .editorOnly
            case .previewOnly, .previewMoved, .previewReload, .previewReparse, .previewQuit,
                 .previewQuitNewerDraft: .previewOnly
            }
        }
    }

    /// Restore through the same coordinator that consumes the saved tab.
    /// Only the cases testing an explicit later move send a Preview gesture.
    @Test(arguments: Opening.allCases)
    func splitPreviewRestoresTheEditorsVisibleSection(opening: Opening) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let paged = opening == .paged
        let headingCount = paged ? 640 : 120
        let source = (0 ..< headingCount).map { String(format: "## Section %04d\r\n\r\n", $0) }.joined()
        let url = directory.appendingPathComponent("sections.md")
        try Data(source.utf8).write(to: url)
        let recovery = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
        let sessions = MemorySessionStore()
        let coordinator = makeCoordinator(sessions: sessions, recovery: recovery)
        let selection = (source as NSString).range(of: paged ? "Section 0160" : "Section 0040")
        let tab = try WorkspaceTab(
            document: FileDocument(fileURL: url, recoveryBuffer: recovery).load(),
            cursorPosition: selection.location, selectionLength: selection.length,
            scrollOffset: paged ? 6600 : 1500, previewLayout: opening.layout
        )
        let mounted = try present(tab, in: coordinator)
        defer { MathPreviewLiveSourceTests.dispose(mounted.fixture) }
        let controller = mounted.fixture.controller
        let window = mounted.window
        let editor = try #require(controller.editorStore.existingSystem(for: tab.id.uuidString))
        try await preparePanes(in: mounted, editor: editor, opening: opening)
        if opening.relaunches {
            #expect(editor.textView.window == nil)
            let expectedOffset = 80 * ("## Section 0000\r\n\r\n" as NSString).length
            #expect(editor.viewportSnapshot().topVisibleUTF16Offset == expectedOffset)
            #expect(await coordinator.saveSessionResult().persisted)
            let reopened = try decodeSavedTabs(sessions, id: tab.id)
            window.orderOut(nil)
            var draft: String?
            if opening == .previewQuitNewerDraft {
                // A newer payload can arrive for this lifetime before
                // another session is published. Every line start is unchanged.
                let changed = source.replacingOccurrences(of: "Section 0007", with: "Section 9907") + "Note\r\n"
                try await recovery.save(
                    content: changed, for: tab.document.id, version: 21, epoch: tab.document.recoveryEpoch
                )
                draft = changed
            }
            try await checkPreviewAfterRelaunch(
                sessions: reopened, recovery: recovery, selection: selection, draft: draft
            )
        } else {
            try await checkFirstSplit(in: mounted, editor: editor, opening: opening, paged: paged)
        }
        #expect(editor.selectedRange == selection)
        let expected = opening.reloadsInPreview ? source + "Note\r\n" : source
        #expect(editor.textView.string.utf8.elementsEqual(expected.utf8))
        #expect(try Data(contentsOf: url) == Data(expected.utf8))
    }

    private func checkFirstSplit(
        in mounted: HeadingNativeHarness.Mounted, editor: EditorTextSystem, opening: Opening, paged: Bool
    ) async throws {
        let minimum = opening.readsInPreview ? 77 : (paged ? 96 : 12)
        try await requireAlignedViewport(in: mounted, editor: editor, minimum: minimum)
        if paged {
            try await verifyRestyledViewport(in: mounted, editor: editor, minimum: minimum)
        }
        if opening.readsInPreview {
            // Both panes can agree on the wrong section. The Preview
            // gesture selected section 80 before the editor was mounted.
            #expect(editor.topVisibleUTF16Offset / ("## Section 0000\r\n\r\n" as NSString).length == 80)
        }
    }

    func present(
        _ tab: WorkspaceTab, in coordinator: WindowCoordinator, background: Bool = false,
        backgroundFrame: NSRect? = nil
    ) throws -> HeadingNativeHarness.Mounted {
        if background {
            let owner = coordinator.makeRestoredController(tab: tab, background: true)
            if let backgroundFrame {
                let window = try #require(owner.window)
                window.setFrame(backgroundFrame, display: false)
            }
            coordinator.controllers.append(owner)
            coordinator.applyRestoredState(controller: owner, tab: tab)
            let system = try #require(owner.editorStore.existingSystem(for: tab.id.uuidString))
            #expect(system.textView.window == nil)
            return try fixture(in: coordinator, tab: tab, restored: owner, presented: owner.window)
        }
        let (restored, presented) = coordinator.restore(tabs: [tab])
        return try fixture(in: coordinator, tab: tab, restored: restored, presented: presented)
    }

    func relaunch(in coordinator: WindowCoordinator) async throws -> HeadingNativeHarness.Mounted {
        await coordinator.restoreSession(createsUntitledWhenEmpty: false)
        let controller = try #require(coordinator.controllers.first)
        let tab = try #require(controller.model.tabStore.activeTab)
        #expect(tab.previewLayout == .previewOnly)
        #expect(coordinator.controllers.count == 1)
        return try fixture(in: coordinator, tab: tab, restored: controller, presented: controller.window)
    }

    private func fixture(
        in coordinator: WindowCoordinator, tab: WorkspaceTab,
        restored: WindowController?, presented: NSWindow?
    ) throws -> HeadingNativeHarness.Mounted {
        let controller = try #require(restored)
        let fixture = TextFilterCoordinatorTests.Fixture(
            coordinator: coordinator,
            controller: controller,
            tabID: tab.id
        )
        var presentedSuccessfully = false
        defer {
            if !presentedSuccessfully {
                MathPreviewLiveSourceTests.dispose(fixture)
            }
        }
        let window = try #require(presented)
        NSApp.activate()
        coordinator.activate(controller: controller, activeID: tab.id)
        window.makeKey()
        try #require(NSApp.keyWindow === window)
        let content = try #require(window.contentView)
        presentedSuccessfully = true
        return HeadingNativeHarness.Mounted(
            fixture: fixture, window: window, content: content, source: tab.document.text
        )
    }

    private func decodeSavedTabs(_ sessions: MemorySessionStore, id: UUID) throws -> MemorySessionStore {
        let bytes = try JSONEncoder().encode(#require(sessions.session))
        let admission = WorkspaceSessionAdmission.decode(bytes)
        #expect(admission.permitsPublication)
        let decoded = try #require(admission.session)
        #expect(bytes.range(of: Data("previewSourceOffset".utf8)) == nil)
        #expect(sessions.workspaceState.previewReadingPositions[id]?.line == 161)
        let reopened = MemorySessionStore()
        reopened.workspaceState.previewReadingPositions = sessions.workspaceState.previewReadingPositions
        reopened.session = decoded
        return reopened
    }

    private func checkPreviewAfterRelaunch(
        sessions: MemorySessionStore, recovery: RecoveryBuffer, selection: NSRange, draft: String?
    ) async throws {
        let coordinator = makeCoordinator(sessions: sessions, recovery: recovery)
        let mounted = try await relaunch(in: coordinator)
        defer { MathPreviewLiveSourceTests.dispose(mounted.fixture) }
        let controller = mounted.fixture.controller
        let tab = try #require(controller.model.tabStore.activeTab)
        let editor = try #require(controller.editorStore.existingSystem(for: tab.id.uuidString))
        if let draft {
            #expect(tab.document.text.utf8.elementsEqual(draft.utf8))
            #expect(tab.document.state == .dirty)
            try await requireAlignedViewport(in: mounted, editor: editor, minimum: -1, previewSection: 0)
            #expect(controller.markdownPreviewNavigation.restoringTabID == nil)
            #expect(editor.viewportSnapshot().topVisibleUTF16Offset == nil)
            #expect(editor.selectedRange == selection)
            return
        }
        // Require the first actual Preview to reach the saved line before any
        // editor layout, input, mode change or corrective wheel event.
        try await requireAlignedViewport(in: mounted, editor: editor, minimum: 77, previewSection: 80)
        #expect(editor.textView.window == nil)
        #expect(editor.selectedRange == selection)
        controller.model.tabStore.setPreviewLayout(.split(fraction: 0.5), for: tab.id)
        try await requireAlignedViewport(in: mounted, editor: editor, minimum: 77)
        #expect(editor.topVisibleUTF16Offset / ("## Section 0000\r\n\r\n" as NSString).length == 80)
        #expect(editor.selectedRange == selection)
        try await checkLaterReading(in: mounted, editor: editor, sessions: sessions)
        #expect(editor.selectedRange == selection)
    }

    private func checkLaterReading(
        in mounted: HeadingNativeHarness.Mounted, editor: EditorTextSystem, sessions: MemorySessionStore
    ) async throws {
        let controller = mounted.fixture.controller
        let coordinator = mounted.fixture.coordinator
        let id = mounted.fixture.tabID
        controller.model.tabStore.setPreviewLayout(.previewOnly, for: id)
        try await HeadingNativeHarness.wait(in: mounted, stage: "second detach") {
            editor.isDetachedFromEditorView && editor.textView.window == nil
        }
        try await requireAlignedViewport(in: mounted, editor: editor, minimum: 77, previewSection: 80)
        #expect(await coordinator.saveSessionResult().persisted)
        #expect(sessions.workspaceState.previewReadingPositions[id]?.line == 161)
        let scroll = try #require(controller.markdownPreviewNavigation.mounted?.scroll)
        scroll.queueHeadingJump(toLine: 41, animated: false) { true }
        try await requireAlignedViewport(in: mounted, editor: editor, minimum: 18, previewSection: 20)
        #expect(editor.viewportSnapshot().topVisibleUTF16Offset == 20 * ("## Section 0000\r\n\r\n" as NSString).length)
        sessions.session = nil
        sessions.refusesSaves = true
        #expect(await coordinator.saveSessionResult().persisted == false)
        #expect(sessions.workspaceState.previewReadingPositions[id]?.line == 161)
        sessions.refusesSaves = false
        #expect(await coordinator.saveSessionResult().persisted)
        #expect(sessions.workspaceState.previewReadingPositions[id]?.line == 41)
        scroll.queueHeadingJump(toLine: 87, animated: false) { false }
        try await HeadingNativeHarness.wait(in: mounted, stage: "rejected heading") {
            scroll.headingJumpID == nil && !scroll.isJumping
        }
        #expect(await coordinator.saveSessionResult().persisted)
        #expect(sessions.workspaceState.previewReadingPositions[id]?.line == 41)
        coordinator.afterSessionRecoveryPersisted = {
            scroll.previewVisibleBlockDidChange(index: 62, offsetWithinBlock: 0)
        }
        defer { coordinator.afterSessionRecoveryPersisted = nil }
        #expect(await coordinator.saveSessionResult().persisted)
        #expect(sessions.workspaceState.previewReadingPositions[id]?.line == 125)
    }
}

extension SessionViewStateRoundTripTests {
    private func preparePanes(
        in mounted: HeadingNativeHarness.Mounted, editor: EditorTextSystem, opening: Opening
    ) async throws {
        let controller = mounted.fixture.controller
        let id = mounted.fixture.tabID
        if opening == .roundTrip || opening == .hiddenMultiSelection {
            try await requireAlignedViewport(in: mounted, editor: editor, minimum: 12)
            if opening == .hiddenMultiSelection {
                let primary = (mounted.source as NSString).range(of: "Section 0040")
                editor.selectionSet = EditorSelectionSet(ranges: [NSRange(location: 0, length: 2), primary],
                                                         primaryIndex: 1)
            }
            let offset = editor.scrollOffset
            controller.model.tabStore.setPreviewLayout(.previewOnly, for: id)
            try await HeadingNativeHarness.wait(in: mounted, stage: "hidden editor") {
                editor.isDetachedFromEditorView && editor.textView.window == nil
            }
            #expect(abs(editor.scrollOffset - offset) < 1)
        }
        guard opening != .split, opening != .paged else { return }
        try await HeadingNativeHarness.wait(in: mounted, stage: "initial single pane") {
            let parsed = controller.parseStore.session(for: id.uuidString).publishedText
            guard parsed?.utf8.elementsEqual(mounted.source.utf8) == true else { return false }
            if opening == .editorOnly {
                return editor.scrollOffset > 0 && editor.topVisibleUTF16Offset > 0
            }
            return controller.markdownPreviewNavigation.mounted?.scroll.map.entries.isEmpty == false
        }
        if opening.readsInPreview {
            let session = try #require(controller.parseStore.existingSession(for: id.uuidString))
            if opening == .previewReparse {
                session.textDidChange(mounted.source)
                #expect(session.isParsing)
            }
            let scroll = try #require(controller.markdownPreviewNavigation.mounted?.scroll)
            // The normal app exercises the actual wheel. Start this test at
            // the accepted Preview gesture, after the first map and without
            // an attached editor, and wait for the normal consumer.
            scroll.previewVisibleBlockDidChange(index: 80, offsetWithinBlock: 0)
            #expect(scroll.targetSourceLine == 161)
            try await HeadingNativeHarness.wait(in: mounted, stage: "Preview reading position") {
                scroll.targetSourceLine == nil
            }
            let target = 80 * "## Section 0000\r\n\r\n".utf16.count
            #expect(editor.viewportSnapshot().topVisibleUTF16Offset == target)
            if opening.reloadsInPreview {
                try await reloadInHiddenEditor(mounted, editor: editor, opening: opening)
            }
            try await HeadingNativeHarness.wait(in: mounted, stage: "settled parser") {
                !session.isParsing && session.publishedText?.utf8.elementsEqual(editor.textView.string.utf8) == true
            }
        }
        guard !opening.relaunches else { return }
        controller.model.tabStore.setPreviewLayout(.split(fraction: 0.5), for: id)
    }

    func requireAlignedViewport(
        in mounted: HeadingNativeHarness.Mounted, editor: EditorTextSystem, minimum: Int, previewSection: Int? = nil
    ) async throws {
        let window = mounted.window
        let rowLength = ("## Section 0000\r\n\r\n" as NSString).length
        var matchedSince: ContinuousClock.Instant?
        var matchedSection: Int?
        var lastPosition = "no rendered Preview"
        let deadline = ContinuousClock.now.advanced(by: .seconds(10))
        while ContinuousClock.now < deadline {
            mounted.content.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            // A hidden editor keeps its anchor until the next mount. In
            // Split, let both restore passes finish before asking macOS
            // for the rendered heading. The previous layout can agree
            // with a provisional editor line while both are moving.
            if previewSection == nil, editor.isRestoringReadingPosition || editor.textView.window !== window {
                lastPosition = "waiting for the restored editor"
                matchedSince = nil
            } else if let preview = LargeMarkdownPreviewAppTests.previewScrollIfPresent(in: mounted, editor: editor) {
                let section = previewSection ?? (editor.topVisibleUTF16Offset / rowLength)
                // The first heading can be clipped. Read the next one from
                // the rendered viewport, never the estimated height of remote pages.
                let marker = String(format: "Section %04d", section + 1)
                let clip = preview.contentView
                let frame = window.convertToScreen(clip.convert(clip.bounds, to: nil))
                let label = HeadingNativeHarness.renderedViewportTextFrame(
                    marker,
                    in: preview,
                    diagnostic: matchedSince == nil
                )
                let distance = frame.maxY - (label?.midY ?? -.infinity)
                lastPosition = "expected section \(section), \(marker) at \(distance), origin \(clip.bounds.minY)"
                if section > minimum, (0 ... 140).contains(distance) {
                    if matchedSection != section {
                        matchedSince = nil
                    }
                    matchedSection = section
                    let start = matchedSince ?? .now
                    matchedSince = start
                    if start.duration(to: .now) >= .milliseconds(350) {
                        print("Restored split Preview \(lastPosition)")
                        return
                    }
                } else {
                    matchedSince = nil
                }
            } else {
                matchedSince = nil
            }
            try await Task.sleep(for: .milliseconds(60))
        }
        Issue.record("Restored Preview did not reach the expected section. \(lastPosition)")
    }

    @Test func hiddenAnchorDoesNotFollowShorterOrReplacedText() {
        let source = "a\r\nb\r\nc"
        let editor = EditorTextSystem(identity: UUID().uuidString, initialText: source, configuration: .default)
        editor.setAwaitingEditorView(true)
        editor.selectedRange = NSRange(location: 3, length: 1)
        editor.rememberPreviewPosition(line: 3, utf16Offset: 6, sourceLength: 7)
        let snapshot = editor.viewportSnapshot()
        #expect(snapshot.topVisibleUTF16Offset == 6)
        #expect(snapshot.selectedRange == NSRange(location: 3, length: 1))
        editor.replaceTextFromExternal("a", preserving: snapshot, clearUndo: true)
        #expect(editor.viewportSnapshot().topVisibleUTF16Offset == nil)
        #expect(NSMaxRange(editor.selectedRange) <= 1)
        editor.rememberPreviewPosition(line: 3, utf16Offset: 6, sourceLength: 7)
        #expect(editor.viewportSnapshot().topVisibleUTF16Offset == nil)
        editor.setText(source)
        editor.rememberPreviewPosition(line: 3, utf16Offset: 6, sourceLength: 7)
        editor.scrollOffset = 0
        #expect(editor.viewportSnapshot().topVisibleUTF16Offset == nil)
    }

    @Test func hiddenFrameRejectsEqualLengthEditsAndAnotherEditor() async throws {
        let source = "a\r\nb\r\nc"
        let session = MarkdownParseSession()
        let parsed = try #require(await session.parseNow(source))
        let frame = try #require(PreviewResourceParsedFrame(parserIdentity: session.identity, document: parsed))
        let navigation = MarkdownPreviewNavigation()
        let editor = EditorTextSystem(identity: UUID().uuidString, initialText: source, configuration: .default)
        #expect(navigation.matchesHiddenEditor(editor, frame: frame, source: source))
        let other = EditorTextSystem(identity: editor.identity, initialText: "x\r\nb\r\nc", configuration: .default)
        #expect(!navigation.matchesHiddenEditor(other, frame: frame, source: source))
        editor.setText("a\r\nb\r\nx")
        #expect(!navigation.matchesHiddenEditor(editor, frame: frame, source: source))
    }
}
