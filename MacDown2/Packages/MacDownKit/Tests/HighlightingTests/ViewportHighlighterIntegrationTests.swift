import AppKit
@testable import EditorCore
import Foundation
@testable import Highlighting
import SwiftUI
import Testing
import Themes

@MainActor
@Suite("Mounted viewport highlighter integration", .serialized)
// swiftlint:disable:next type_body_length
struct ViewportHighlighterIntegrationTests {
    @Test func nonMarkdownReducedModeDoesNotScheduleViewportRetry() {
        let initial = String(repeating: "x", count: 9000)
        let system = EditorTextSystem(identity: UUID().uuidString, initialText: initial, configuration: .default)
        let highlighter = NeonSyntaxHighlighter(
            textSystem: system, languageID: "swift", theme: BundledThemes.light,
            registry: GrammarRegistry(), sizePolicy: { _ in .markdown }, enableViewport: true
        )
        defer { highlighter.tearDown() }
        #expect(highlighter.state.isReduced)
        system.textView.insertText("y", replacementRange: NSRange(location: 100, length: 0))
        #expect(highlighter.state.isReduced)
        #expect(highlighter.restoreTask == nil)
        #expect(highlighter.viewportSession == nil)
    }

    @Test func cachedReducedHighlighterAdmitsViewportAfterEditorMount() async throws {
        let initial = "# Heading\n\n" + String(repeating: "plain words\n", count: 1000)
        let identity = UUID().uuidString
        let system = EditorTextSystem(identity: identity, initialText: initial, configuration: .default)
        let syntaxStore = SyntaxHighlightStore()
        let highlighter = try #require(
            syntaxStore.highlighter(
                for: identity, textSystem: system, languageID: "markdown", theme: BundledThemes.light
            ) as? NeonSyntaxHighlighter
        )
        #expect(highlighter.state.isReduced)
        #expect(!highlighter.state.isVisibleOnly)
        #expect(highlighter.viewportSession == nil)

        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 500, height: 250))
        scroll.documentView = system.textView
        let window = NSWindow(contentRect: scroll.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = scroll
        defer { syntaxStore.evictAll(); window.orderOut(nil); window.close() }
        let cached = try #require(
            syntaxStore.highlighter(
                for: identity, textSystem: system, languageID: "markdown", theme: BundledThemes.light
            ) as? NeonSyntaxHighlighter
        )
        #expect(cached === highlighter)
        #expect(cached.state.isVisibleOnly)
        #expect(syntaxStore.state(for: identity)?.isVisibleOnly == true)
        #expect(system.preEditObserver != nil)
        let session = try #require(cached.viewportSession)
        await session.waitForPendingParse()
        #expect(session.fullParseCount == 1)
        #expect(system.textView.string == initial)
    }

    @Test(.timeLimit(.minutes(2)))
    func publicationNotifiesTextKitOfBoundedPresentationChanges() async throws {
        let source = "###Marker\n\n" + String(repeating: "## Section\n\nplain words\n\n", count: 500)
        let model = ViewportIntegrationSourceBox(source)
        let identity = UUID().uuidString
        let store = EditorTextSystemStore()
        let host = NSHostingView(rootView: EditorView(
            text: Binding(get: { model.text }, set: { model.text = $0 }),
            identity: identity, configuration: .default, store: store
        ))
        let bounds = NSRect(x: 0, y: 0, width: 500, height: 250)
        let window = NSWindow(contentRect: bounds, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        host.frame = bounds
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        let syntaxStore = SyntaxHighlightStore()
        defer { syntaxStore.evictAll(); window.orderOut(nil); window.close(); store.evictAll() }
        host.layoutSubtreeIfNeeded()
        let system = try #require(store.existingSystem(for: identity))
        let view = system.textView
        let scroll = try #require(view.enclosingScrollView)
        scroll.frame = host.bounds
        view.frame = NSRect(x: 0, y: 0, width: 500, height: 20000)
        scroll.layoutSubtreeIfNeeded()
        let insertion = NSRange(location: 3, length: 0)
        system.scrollToVisible(utf16Range: insertion)
        try #require(system.visibleUTF16Range?.location == 0)
        let storage = try #require(view.textStorage)
        let highlighter = try #require(syntaxStore.highlighter(
            for: identity, textSystem: system, languageID: "markdown", theme: BundledThemes.light
        ) as? NeonSyntaxHighlighter)
        let session = try #require(highlighter.viewportSession)
        await session.waitForPendingParse()
        let edited = (source as NSString).replacingCharacters(in: insertion, with: " ")
        let marker = (edited as NSString).range(of: "### Marker")
        let readback = PresentationNotificationReadback()
        let observer = readback.observe(storage)
        defer { NotificationCenter.default.removeObserver(observer) }
        view.setSelectedRange(insertion)
        view.insertText(" ", replacementRange: insertion)
        await session.waitForPendingParse()
        for _ in 0 ..< 100 where readback.ranges.isEmpty {
            await Task.yield()
        }

        let visible = try #require(system.visibleUTF16Range)
        #expect(readback.ranges.contains { NSIntersectionRange($0, marker) == marker })
        #expect(readback.ranges.allSatisfy { $0.length <= visible.length && NSMaxRange($0) <= storage.length })
        #expect(storage.string == edited)
        #expect(model.text == edited)
        #expect(view.selectedRange() == NSRange(location: 4, length: 0))
    }

    @Test(.timeLimit(.minutes(2)))
    // swiftlint:disable:next function_body_length
    func compositionEndRebuildsCurrentViewportBeforePainting() async throws {
        let original = "# Heading\n\nalphatarget beta\n\n"
            + String(repeating: "## Section\n\nplain words\n\n", count: 500)
        let model = ViewportIntegrationSourceBox(original)
        let identity = UUID().uuidString
        let store = EditorTextSystemStore()
        let host = NSHostingView(rootView: EditorView(
            text: Binding(get: { model.text }, set: { model.text = $0 }),
            identity: identity, configuration: .default, store: store
        ))
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 500, height: 250),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        host.frame = NSRect(x: 0, y: 0, width: 500, height: 250)
        window.contentView = host
        defer { window.orderOut(nil); window.close(); store.evictAll() }
        host.layoutSubtreeIfNeeded()
        let system = try #require(store.existingSystem(for: identity))
        let scroll = try #require(system.textView.enclosingScrollView)
        scroll.frame = host.bounds
        system.textView.frame = NSRect(x: 0, y: 0, width: 500, height: 20000)
        scroll.layoutSubtreeIfNeeded()
        let word = (original as NSString).range(of: "alphatarget")
        system.textView.setSelectedRange(NSRange(location: word.location + 5, length: 0))
        system.scrollToVisible(utf16Range: word)
        let syntaxStore = SyntaxHighlightStore()
        let highlighter = try #require(
            syntaxStore.highlighter(
                for: identity, textSystem: system, languageID: "markdown", theme: BundledThemes.light
            ) as? NeonSyntaxHighlighter
        )
        defer { syntaxStore.evictAll() }
        let session = try #require(highlighter.viewportSession)
        let painter = try #require(highlighter.viewportPainter)
        await session.waitForPendingParse()

        system.textView.setMarkedText("に", selectedRange: NSRange(location: 1, length: 0),
                                      replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(system.textView.hasMarkedText())
        await session.waitForPendingParse()
        let beforeUnmarkParse = session.fullParseCount
        painter.paintVisible()
        let beforeUnmarkValidation = painter.validationPassCount
        system.textView.unmarkText()
        #expect(!system.textView.hasMarkedText())
        await session.waitForPendingParse()
        #expect(session.fullParseCount > beforeUnmarkParse, "IME end requires a fresh parse without didChange")
        #expect(model.text == system.textView.string)
        let visible = try #require(system.visibleUTF16Range)
        let source = system.textView.string
        let snapshot = try MarkdownSectionParser.snapshot(source: source, registry: GrammarRegistry())
        let oracle = try MarkdownSectionCache(source: source, snapshot: snapshot)
        #expect(try session.visibleTokens() == oracle.tokens(in: visible))
        for _ in 0 ..< 100 where painter.validationPassCount == beforeUnmarkValidation {
            await Task.yield()
        }
        #expect(painter.validationPassCount > beforeUnmarkValidation, "IME end must schedule a mounted validation")
        #expect(hasRenderedColour(system.textView))
        syntaxStore.evict(identity)
        #expect(system.compositionEndedObserver == nil)
    }

    @Test(.timeLimit(.minutes(2)))
    func crossingViewportAdmissionReturnsToReducedAndCanRestore() async throws {
        let initial = "# Heading\n\n" + String(repeating: "plain words\n", count: 1000)
        let identity = UUID().uuidString
        let system = EditorTextSystem(identity: identity, initialText: initial, configuration: .default)
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 500, height: 250))
        scroll.documentView = system.textView
        let window = NSWindow(contentRect: scroll.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = scroll
        let syntaxStore = SyntaxHighlightStore()
        defer { syntaxStore.evictAll(); window.orderOut(nil); window.close() }
        let highlighter = try #require(
            syntaxStore.highlighter(
                for: identity, textSystem: system, languageID: "markdown", theme: BundledThemes.light
            ) as? NeonSyntaxHighlighter
        )
        #expect(highlighter.state.isVisibleOnly)
        let append = String(repeating: "x", count: NeonSyntaxHighlighter.viewportMaxUTF16Units)
        system.textView.insertText(append, replacementRange: NSRange(location: (initial as NSString).length, length: 0))
        #expect(highlighter.state.isReduced)
        #expect(!highlighter.state.isVisibleOnly)
        #expect(highlighter.viewportSession == nil)
        #expect(system.preEditObserver == nil)
        #expect(system.textView.string == initial + append)

        syntaxStore.evict(identity)
        let reopened = try #require(
            syntaxStore.highlighter(
                for: identity, textSystem: system, languageID: "markdown", theme: BundledThemes.light
            ) as? NeonSyntaxHighlighter
        )
        #expect(reopened.state.isReduced)
        #expect(reopened.viewportSession == nil)
        reopened.restoreSleep = { _ in }
        system.textView.insertText("", replacementRange: NSRange(
            location: (initial as NSString).length, length: append.utf16.count
        ))
        await reopened.restoreTask?.value
        #expect(reopened.state.isVisibleOnly)
        #expect(reopened.viewportSession != nil)
        #expect(system.textView.string == initial)
    }

    @Test func closeDuringDeferredThresholdTransitionCannotResurrectOwner() async throws {
        let initial = "# Heading\n\n" + String(repeating: "plain words\n", count: 400)
        let system = EditorTextSystem(identity: UUID().uuidString, initialText: initial, configuration: .default)
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 500, height: 250))
        scroll.documentView = system.textView
        let window = NSWindow(contentRect: scroll.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = scroll
        defer { window.orderOut(nil); window.close() }
        let storage = try #require(system.textView.textStorage)
        let highlighter = NeonSyntaxHighlighter(
            textSystem: system, languageID: "markdown", theme: BundledThemes.light,
            registry: GrammarRegistry(), enableViewport: true
        )
        #expect(highlighter.state.mode == .full)
        system.textView.insertText(String(repeating: "more words\n", count: 500),
                                   replacementRange: NSRange(location: 20, length: 0))
        #expect(highlighter.state.isReduced)
        highlighter.tearDown()
        try? await Task.sleep(for: .milliseconds(100))
        #expect(highlighter.isTornDown)
        #expect(highlighter.viewportSession == nil)
        #expect(system.preEditObserver == nil)
        #expect(storage.delegate == nil)
    }

    @Test(.timeLimit(.minutes(2)))
    // swiftlint:disable:next function_body_length
    func largeMarkdownEditsThemeAndLanguageSwitchKeepOneOwner() async throws {
        let original = "# Heading\n\nalphatarget beta\n\n"
            + Array(repeating: "## Section\n\npadding paragraph\n\n", count: 500).joined()
        let model = ViewportIntegrationSourceBox(original)
        let identity = UUID().uuidString
        let store = EditorTextSystemStore()
        let host = NSHostingView(rootView: EditorView(
            text: Binding(get: { model.text }, set: { model.text = $0 }),
            identity: identity, configuration: .default, store: store
        ))
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 500, height: 250),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        host.frame = NSRect(x: 0, y: 0, width: 500, height: 250)
        window.contentView = host
        defer { window.orderOut(nil); window.close(); store.evictAll() }
        host.layoutSubtreeIfNeeded()
        let system = try #require(store.existingSystem(for: identity))
        let scroll = try #require(system.textView.enclosingScrollView)
        scroll.frame = host.bounds
        system.textView.frame = NSRect(x: 0, y: 0, width: 500, height: 20000)
        scroll.layoutSubtreeIfNeeded()
        let word = (original as NSString).range(of: "alphatarget")
        system.textView.setSelectedRange(NSRange(location: word.location, length: 0))
        system.scrollToVisible(utf16Range: word)

        let syntaxStore = SyntaxHighlightStore()
        let highlighter = try #require(
            syntaxStore.highlighter(
                for: identity, textSystem: system, languageID: "markdown", theme: BundledThemes.light
            ) as? NeonSyntaxHighlighter
        )
        defer { syntaxStore.evictAll() }
        #expect(highlighter.state.isVisibleOnly)
        #expect(syntaxStore.state(for: identity)?.isVisibleOnly == true)
        #expect(highlighter.highlighter == nil)
        let session = try #require(highlighter.viewportSession)
        await session.waitForPendingParse()
        highlighter.viewportPainter?.paintVisible()
        #expect(hasRenderedColour(system.textView))

        let painter = try #require(highlighter.viewportPainter)
        let publication = try #require(session.onPublication)
        let storage = try #require(system.textView.textStorage)
        let readback = PresentationNotificationReadback()
        let observer = readback.observe(storage)
        defer { NotificationCenter.default.removeObserver(observer) }
        var validationDeltas: [Int] = []
        var notificationDeltas: [Int] = []
        session.onPublication = { reason in
            let pass = painter.validationPassCount
            let count = readback.ranges.count
            publication(reason)
            guard case .parsed = reason else { return }
            validationDeltas.append(painter.validationPassCount - pass)
            notificationDeltas.append(readback.ranges.count - count)
        }
        system.textView.insertText("X", replacementRange: NSRange(location: word.location + 5, length: 0))
        await session.waitForPendingParse()
        session.onPublication = publication
        #expect(validationDeltas == [1])
        #expect(notificationDeltas == [1])
        #expect(session.localParseCount == 1)
        #expect(model.text.contains("alphaXtarget"))
        #expect(highlighter.state.isVisibleOnly)
        let beforeStructuralEdit = session.fullParseCount
        system.textView.insertText("\n", replacementRange: NSRange(location: word.location + 6, length: 0))
        await session.waitForPendingParse()
        #expect(session.fullParseCount == beforeStructuralEdit + 1)
        #expect(model.text.contains("alphaX\ntarget"))
        #expect(highlighter.state.isVisibleOnly)
        highlighter.applyTheme(BundledThemes.dark)
        highlighter.viewportPainter?.paintVisible()
        #expect(hasRenderedColour(system.textView))
        highlighter.applyFont(NSFont.monospacedSystemFont(ofSize: 17, weight: .regular))
        highlighter.viewportPainter?.paintVisible()
        #expect(hasRenderedColour(system.textView))
        let fullParses = session.fullParseCount
        highlighter.invalidateAll()
        await session.waitForPendingParse()
        #expect(session.fullParseCount == fullParses + 1)
        highlighter.viewportPainter?.paintVisible()
        #expect(hasRenderedColour(system.textView))

        highlighter.setLanguage(nil)
        #expect(highlighter.state.mode == .plain)
        #expect(highlighter.viewportSession == nil)
        #expect(system.preEditObserver == nil)
        #expect(system.caretJumpSettledObserver == nil)
        #expect(session.visibleTokens().isEmpty)
        #expect(!hasRenderedColour(system.textView))

        highlighter.setLanguage("markdown")
        #expect(highlighter.state.isVisibleOnly)
        #expect(highlighter.viewportSession !== session)
        #expect(system.caretJumpSettledObserver != nil)
        syntaxStore.evict(identity)
        #expect(highlighter.viewportSession == nil)
        #expect(system.preEditObserver == nil)
        #expect(system.caretJumpSettledObserver == nil)
        #expect(syntaxStore.state(for: identity) == nil)
        #expect(system.textView.string == model.text)
    }

    private func hasRenderedColour(_ textView: NSTextView) -> Bool {
        guard let layout = textView.textLayoutManager,
              let content = layout.textContentManager
        else { return false }
        let origin = content.documentRange.location
        var found = false
        layout.enumerateRenderingAttributes(from: origin, reverse: false) { _, attributes, _ in
            found = attributes[.foregroundColor] is NSColor
            return !found
        }
        return found
    }
}

@MainActor
private final class ViewportIntegrationSourceBox {
    var text: String

    init(_ text: String) {
        self.text = text
    }
}

@MainActor
final class PresentationNotificationReadback {
    private(set) var ranges: [NSRange] = []

    func observe(_ storage: NSTextStorage) -> NSObjectProtocol {
        NotificationCenter.default.addObserver(
            forName: NSTextStorage.didProcessEditingNotification, object: storage, queue: nil
        ) { [weak self] notification in
            // NSTextStorage delivers this synchronously on the editor's main thread.
            nonisolated(unsafe) let editedStorage = notification.object as? NSTextStorage
            MainActor.assumeIsolated {
                guard let editedStorage, editedStorage.editedMask == .editedAttributes else { return }
                self?.ranges.append(editedStorage.editedRange)
            }
        }
    }
}
