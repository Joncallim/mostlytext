import AppKit
import AppSettings
import EditorCore
import FileCore
import Foundation
import Highlighting
@testable import MacDown2
import SwiftUI
import Testing
import Themes
import Workspace

extension SessionViewStateRoundTripTests {
    @Test func firstLineSurvivesTwoLaunchesWithAnOlderPixelFallback() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = (0 ..< 100).map { String(format: "## Section %04d\r\n\r\n", $0) }.joined()
        let url = directory.appendingPathComponent("top.md")
        try Data(source.utf8).write(to: url)
        let recovery = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
        let document = try FileDocument(fileURL: url, recoveryBuffer: recovery).load()
        let id = UUID()
        let record = TabRecord(
            id: id, fileURL: url, documentRecoveryEpoch: document.recoveryEpoch,
            cursorPosition: 410, selectionLength: 2, scrollOffset: 1500,
            previewLayout: .previewOnly, baseSHA256: document.baselineSHA256
        )
        var sessions = MemorySessionStore()
        sessions.session = WorkspaceSession(tabs: [record], activeTabID: id)
        sessions.workspaceState.previewReadingPositions[id] = try PreviewReadingPosition(
            recoveryEpoch: document.recoveryEpoch, sourceSHA256: #require(document.baselineSHA256), line: 1
        )
        for showEditor in [false, true] {
            let coordinator = makeCoordinator(sessions: sessions, recovery: recovery)
            let mounted = try await relaunch(in: coordinator)
            defer { MathPreviewLiveSourceTests.dispose(mounted.fixture) }
            let controller = mounted.fixture.controller
            let editor = try #require(controller.editorStore.existingSystem(for: id.uuidString))
            try await requireAlignedViewport(in: mounted, editor: editor, minimum: -1, previewSection: 0)
            #expect(editor.viewportSnapshot().topVisibleUTF16Offset == 0)
            if showEditor {
                controller.model.tabStore.setPreviewLayout(.split(fraction: 0.5), for: id)
                try await requireAlignedViewport(in: mounted, editor: editor, minimum: -1)
                #expect(editor.topVisibleUTF16Offset == 0)
                #expect(editor.selectedRange == NSRange(location: 410, length: 2))
            } else {
                await coordinator.cancelAndDrainScheduledSessionSaveForTermination()
                try #require(await coordinator.saveSessionResult().persisted)
                #expect(sessions.workspaceState.previewReadingPositions[id]?.line == 1)
                let next = MemorySessionStore()
                next.session = sessions.session
                next.workspaceState.previewReadingPositions = sessions.workspaceState.previewReadingPositions
                sessions = next
            }
        }
        #expect(try Data(contentsOf: url) == Data(source.utf8))
    }

    @Test func optionalReadingPositionsCannotExhaustInstallationAdmission() throws {
        let app = "app.mostlytext.tests.app.\(UUID().uuidString)"
        let workspace = "app.mostlytext.tests.workspace.\(UUID().uuidString)"
        let publisher = try InstallationPreferencesPublisher(applicationDomain: app, workspaceDomain: workspace)
        let defaults = try #require(UserDefaults(suiteName: workspace))
        defer {
            defaults.removePersistentDomain(forName: workspace)
            defaults.removePersistentDomain(forName: workspace + ".reading")
        }
        var store = try #require(WorkspaceStateStore(workspaceDomain: workspace))
        store.sidebarVisible = false
        let initial = try publisher.snapshot().digests
        let hint = PreviewReadingPosition(
            recoveryEpoch: UUID(),
            sourceSHA256: String(repeating: "0", count: 64),
            line: 2
        )
        let hints = Dictionary(uniqueKeysWithValues: (0 ..< 4600).map { _ in (UUID(), hint) })
        store.previewReadingPositions = hints
        #expect(store.previewReadingPositions == hints)
        let after = try publisher.snapshot().digests
        #expect(after == initial)
        let reading = try #require(UserDefaults(suiteName: workspace + ".reading"))
        reading.set(Data(repeating: 0, count: 1_048_577), forKey: "previewReadingPositionsV1")
        #expect(store.previewReadingPositions.isEmpty)
        #expect(try publisher.snapshot().digests == initial)
        #expect(!store.sidebarVisible)
        defaults.set(Data(repeating: 0, count: 1_048_577), forKey: "unknown")
        #expect(throws: LegacyPreferenceSnapshotError.tooLarge) { try publisher.snapshot() }
    }
}

extension SessionViewStateRoundTripTests {
    @Test(arguments: [4, 34, 54, 60])
    func restoredUnwrappedSplitShowsTheFirstEditedHeading(position: Int) async throws {
        try await checkUnwrappedHeading(position: position)
    }

    @Test func unwrappedColumnSurvivesTilingBothScrollbars() async throws {
        // Restore into a narrow window before it first gets focus. Widening
        // the document then moves both scrollbars into the clip's insets.
        try await checkUnwrappedHeading(position: 60, narrow: true)
    }

    private func checkUnwrappedHeading(position: Int, narrow: Bool = false) async throws {
        let domain = "app.mostlytext.tests.unwrapped.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: domain))
        defer { defaults.removePersistentDomain(forName: domain) }
        let settings = AppSettingsModel(store: UserDefaultsAppSettingsStore(defaults: defaults))
        settings.editor.wrapsLines = false
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let lead = position == 4 ? "## a" : "## a" + String(repeating: "x", count: 60)
        let source = lead + LargeMarkdownPreviewAppTests.source().dropFirst(3)
        let url = directory.appendingPathComponent("unwrapped.md")
        try Data(source.utf8).write(to: url)
        let recovery = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
        let sessions = MemorySessionStore()
        sessions.workspaceState.sidebarVisible = true
        sessions.workspaceState.sidebarSectionExpanded = ["outline": true]
        let coordinator = makeCoordinator(sessions: sessions, recovery: recovery, settings: settings)
        let tab = try WorkspaceTab(
            document: FileDocument(fileURL: url, recoveryBuffer: recovery).load(),
            cursorPosition: position, selectionLength: 0,
            scrollOffset: position >= 54 ? 0 : 0.1, previewLayout: .split(fraction: 0.5)
        )
        let mounted = try present(
            tab, in: coordinator, background: position == 60,
            backgroundFrame: narrow ? NSRect(x: 0, y: 110, width: 780, height: 501) : nil
        )
        defer { MathPreviewLiveSourceTests.dispose(mounted.fixture) }
        let window = mounted.window
        window.setFrame(NSRect(origin: window.frame.origin, size: NSSize(width: 780, height: 553)), display: true)
        let editor = try #require(mounted.fixture.controller.editorStore.existingSystem(for: tab.id.uuidString))
        if narrow {
            let scroll = try #require(editor.textView.enclosingScrollView)
            scroll.scrollerStyle = .legacy
        }
        try #require(window.makeFirstResponder(editor.textView))
        try await checkFirstInsertion(position, mounted: mounted, editor: editor)
        let view = editor.textView
        view.insertText("b", replacementRange: NSRange(location: NSNotFound, length: 0))
        try await checkFirstInsertion(position + 1, mounted: mounted, editor: editor)
        let expected = source.prefix(position) + "b" + source.dropFirst(position)
        #expect(editor.text.utf8.elementsEqual(expected.utf8))
        #expect(mounted.fixture.controller.model.activeDocument?.text == String(expected))
        #expect(try Data(contentsOf: url) == Data(source.utf8))
    }

    private func checkFirstInsertion(
        _ position: Int, mounted: HeadingNativeHarness.Mounted, editor: EditorTextSystem
    ) async throws {
        let view = editor.textView
        let window = mounted.window
        let expected = NSRange(location: position, length: 0)
        let scroll = try #require(view.enclosingScrollView)
        let clip = scroll.contentView
        let gutter = try #require(scroll.verticalRulerView)
        let deadline = ContinuousClock.now + .seconds(12)
        var ready: ContinuousClock.Instant?
        var previewMounted = false
        while ContinuousClock.now < deadline {
            mounted.content.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            let pane = LargeMarkdownPreviewAppTests.previewScrollIfPresent(in: mounted, editor: editor)
            previewMounted = pane != nil
            if let preview = pane,
               preview.documentView?.bounds.height ?? 0 > preview.contentView.bounds.height,
               !editor.isRestoringReadingPosition {
                let start = ready ?? .now
                ready = start
                if start.duration(to: .now) > .milliseconds(400) {
                    break
                }
            } else {
                ready = nil
            }
            try await Task.sleep(for: .milliseconds(40))
        }
        let settled = try #require(
            ready,
            "Offset \(position), Preview \(previewMounted), restoring \(editor.isRestoringReadingPosition)"
        )
        try #require(settled.duration(to: .now) >= .milliseconds(400))
        #expect(view.isHorizontallyResizable)
        #expect(editor.selectedRange == expected)
        let bounds = clip.bounds
        let visible = window.convertToScreen(clip.convert(bounds, to: nil))
        let insertion = view.firstRect(forCharacterRange: expected, actualRange: nil)
        let ruler = window.convertToScreen(gutter.convert(gutter.bounds, to: nil))
        try #require(scroll.rulersVisible && !gutter.isHidden && ruler.width > 0)
        let left = max(visible.minX, ruler.maxX)
        let right = visible.maxX - max(0, clip.contentInsets.right)
        // Screen y increases upward. Require a point inside the clear area.
        let bottom = visible.minY + max(0, clip.contentInsets.bottom)
        let top = visible.maxY - max(0, clip.contentInsets.top)
        print("Unwrapped insertion \(position) clip \(bounds) visible \(visible) caret \(insertion) " +
            "ruler \(ruler) insets \(clip.contentInsets) document \(scroll.documentVisibleRect)")
        #expect(ruler.minY < insertion.midY && insertion.midY < ruler.maxY)
        #expect(insertion.height > 0)
        #expect(bottom < insertion.midY && insertion.midY < top)
        #expect(left <= insertion.minX && insertion.minX < right)
        #expect(editor.topVisibleUTF16Offset == 0)
    }
}

extension SessionViewStateRoundTripTests {
    /// Deliver the knob action to the mounted scroll view without a
    /// mouse tracking loop or a dependence on the system scroller style.
    private final class ReadingScroller: NSScroller {
        override var hitPart: NSScroller.Part {
            .knob
        }
    }

    enum ReadingAction: CaseIterable {
        case startHighlighter, startMarkdown, nearEnd, nearEndTiled, wheel, scrollbar, keyboard
        case wheelBetween, scrollbarBetween, keyboardBetween

        var between: Bool {
            self == .wheelBetween || self == .scrollbarBetween || self == .keyboardBetween
        }
    }

    @Test("Late Markdown styles respect the restored paragraph and later navigation", arguments: ReadingAction.allCases)
    func readingBeforeMarkdownStyles(action: ReadingAction) async throws {
        let identity = UUID().uuidString
        let source = (0 ..< 120).map { String(format: "## Section %04d\r\n\r\n", $0) }.joined()
        let selection = (source as NSString).range(of: "Section 0040")
        let line = (action == .nearEnd || action == .nearEndTiled) ? 104 : 80
        let target = (source as NSString).range(of: String(format: "## Section %04d", line)).location
        var config = EditorConfiguration.default
        config.scrollsPastEnd = false
        let store = EditorTextSystemStore()
        let editor = store.system(for: identity, initialText: source, configuration: config)
        editor.selectedRange = selection
        editor.scrollOffset = 1500
        editor.rememberPreviewPosition(line: line * 2 + 1, utf16Offset: target, sourceLength: source.utf16.count)
        let colors = SyntaxHighlightStore(registry: GrammarRegistry())
        if action != .startHighlighter {
            _ = colors.highlighter(for: identity, textSystem: editor, languageID: nil, theme: BundledThemes.light)
        }
        var reports: [Int] = []
        let host = NSHostingView(rootView: EditorView(
            text: .constant(source), identity: identity, configuration: config, store: store,
            onScrollChange: { reports.append($0) }
        ))
        defer {
            colors.evictAll()
            store.evictAll()
        }
        try await withReadingWindow(host: host, action: action, editor: editor) { window in
            try #require(!editor.isRestoringReadingPosition)
            try #require(editor.topVisibleUTF16Offset == target)
            try #require(reports.last == target)
            var position: CGFloat?
            for dark in [false, true] {
                if dark == action.between {
                    position = try await navigateBeforeStyling(action, editor: editor, window: window)
                }
                let theme = dark ? BundledThemes.dark : BundledThemes.light
                if dark {
                    colors.applyThemeToAll(theme)
                } else {
                    _ = colors.highlighter(for: identity, textSystem: editor, languageID: "markdown", theme: theme)
                }
                try await requireMarkdownStyles(
                    in: editor, window: window, target: target, theme: theme, tile: action == .nearEndTiled
                )
                try await settleReadingWindow(window, editor)
                expectReadingPosition(editor, at: position, restored: target, lastReport: reports.last)
            }
        }
        #expect(editor.selectedRange == selection)
        #expect(editor.text.utf8.elementsEqual(source.utf8))
    }

    private func expectReadingPosition(
        _ editor: EditorTextSystem, at position: CGFloat?, restored target: Int, lastReport: Int?
    ) {
        if let position {
            #expect(abs(editor.scrollOffset - position) < 1)
        } else {
            #expect(editor.topVisibleUTF16Offset == target)
            #expect(lastReport == target)
        }
    }

    private func withReadingWindow(
        host: NSView, action: ReadingAction, editor: EditorTextSystem, body: (NSWindow) async throws -> Void
    ) async throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 438, height: 570),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        defer {
            window.orderOut(nil)
            window.contentView = nil
            window.close()
        }
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        if action == .scrollbar || action == .scrollbarBetween {
            let scroll = try #require(editor.textView.enclosingScrollView)
            scroll.verticalScroller = ReadingScroller(frame: .zero)
        }
        try await settleReadingWindow(window, editor)
        try await body(window)
    }

    private func navigateBeforeStyling(
        _ action: ReadingAction, editor: EditorTextSystem, window: NSWindow
    ) async throws -> CGFloat? {
        let initial = editor.scrollOffset
        let scroll = try #require(editor.textView.enclosingScrollView)
        switch action {
        case .startHighlighter, .startMarkdown, .nearEnd, .nearEndTiled:
            return nil
        case .wheel, .wheelBetween:
            let wheel = try #require(CGEvent(
                scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 240, wheel2: 0, wheel3: 0
            ))
            let event = try #require(NSEvent(cgEvent: wheel))
            scroll.scrollWheel(with: event)
        case .scrollbar, .scrollbarBetween:
            let control = try #require(scroll.verticalScroller as? ReadingScroller)
            control.doubleValue = 0.25
            let move = try #require(control.action)
            try #require(control.sendAction(move, to: control.target))
        case .keyboard, .keyboardBetween:
            editor.textView.scrollPageUp(nil)
        }
        try await settleReadingWindow(window, editor)
        try #require(editor.scrollOffset < initial - 1)
        return editor.scrollOffset
    }

    private func requireMarkdownStyles(
        in editor: EditorTextSystem, window: NSWindow, target: Int, theme: Theme, tile: Bool
    ) async throws {
        let expected = try #require(theme.style(for: "markup.heading")?.color.nsColor)
        let size = editor.textView.frame.width
        let layout = try #require(editor.textView.textLayoutManager)
        let content = try #require(layout.textContentManager)
        let origin = content.documentRange.location
        let start = try #require(content.location(origin, offsetBy: target))
        var highlighted = false
        let deadline = ContinuousClock.now.advanced(by: .seconds(3))
        while ContinuousClock.now < deadline, !highlighted {
            try await Task.sleep(for: .milliseconds(10))
            window.contentView?.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            // AppKit may also finish shrinking the last page before
            // the editor gets its next turn on the main actor.
            if tile {
                layout.textViewportLayoutController.layoutViewport()
            }
            layout.enumerateRenderingAttributes(from: start, reverse: false) { _, attributes, range in
                if content.offset(from: start, to: range.location) > 15 {
                    return false
                }
                highlighted = (attributes[.foregroundColor] as? NSColor) == expected
                return !highlighted
            }
        }
        try #require(highlighted)
        #expect(editor.textView.frame.width == size)
    }
}
