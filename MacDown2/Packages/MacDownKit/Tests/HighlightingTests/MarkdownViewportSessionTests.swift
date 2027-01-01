import AppKit
@testable import EditorCore
import Foundation
@testable import Highlighting
import SwiftUI
import Testing

@MainActor
@Suite("Mounted Markdown viewport session", .serialized)
struct MarkdownViewportSessionTests {
    @Test func storageDefersLayoutForEligibleUnpairedEdits() async throws {
        let system = EditorTextSystem(identity: UUID().uuidString, initialText: "# Heading\n\nbody\n",
                                      configuration: .default)
        let scroll = ViewportReadCounter(frame: .zero)
        system.scrollView = scroll
        let session = MarkdownViewportSession(textSystem: system, registry: GrammarRegistry())
        let storage = try #require(system.textView.textStorage)
        let gate = HighlightingStorageGate()
        gate.install(on: storage)
        defer { session.tearDown(); gate.uninstall(from: storage) }
        var reads: [Int] = []
        gate.didProcessCharacterEditWithGeometry = { range, delta, _ in
            let before = scroll.reads
            session.didEdit(range: range, delta: delta, postSource: storage.mutableString)
            reads.append(scroll.reads - before)
        }
        session.begin()
        await session.waitForPendingParse()

        // Even a rejected proposal must not be retried as an unpaired edit.
        let insertion = NSRange(location: 12, length: 0)
        session.prepare(range: insertion, replacement: "x", oldSource: storage.mutableString)
        storage.replaceCharacters(in: insertion, with: "x")
        // The pending parse cannot yet have published a current cache.
        storage.replaceCharacters(in: insertion, with: "y")
        #expect(reads == [0, 0])
        await session.waitForPendingParse()

        // Even an eligible, unpaired edit must leave TextKit's edit
        // transaction before resolving its real viewport.
        let before = scroll.reads
        storage.replaceCharacters(in: insertion, with: "z")
        #expect(reads == [0, 0, 0])
        await session.waitForPendingParse()
        #expect(scroll.reads > before)
        #expect(storage.string == "# Heading\n\nbzyxody\n")
    }

    @Test func parseBeginsWhileTheMainActorIsOccupied() async {
        let system = EditorTextSystem(identity: UUID().uuidString, initialText: "# Heading\n\nbody\n",
                                      configuration: .default)
        let entered = DispatchSemaphore(value: 0)
        let session = MarkdownViewportSession(textSystem: system, registry: GrammarRegistry()) { source, registry in
            entered.signal()
            return try MarkdownSectionParser.snapshot(source: source, registry: registry)
        }
        defer { session.tearDown() }

        session.begin()
        let startedOffActor = Self.waitWhileMainActorIsOccupied(entered)
        await session.waitForPendingParse()
        #expect(startedOffActor, "A bounded parse must start while TextKit occupies the main actor")
        #expect(system.textView.string == "# Heading\n\nbody\n")
    }

    @Test func explicitRestartRejectsOldParseWithoutStorageEdit() async throws {
        let source = "# Heading\n\n**bold** text\n"
        let system = EditorTextSystem(identity: UUID().uuidString, initialText: source, configuration: .default)
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 500, height: 250))
        scroll.documentView = system.textView
        let window = NSWindow(contentRect: scroll.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = scroll
        defer { window.orderOut(nil); window.close() }
        let hold = FirstParseHold()
        let session = MarkdownViewportSession(textSystem: system, registry: GrammarRegistry()) { source, registry in
            await hold.pauseFirst()
            return try await Task.detached {
                try MarkdownSectionParser.snapshot(source: source, registry: registry)
            }.value
        }
        defer { session.tearDown() }
        var publications = 0
        session.onPublication = { _ in publications += 1 }
        session.begin()
        let stale = try #require(session.pendingParseForTesting)
        await hold.untilFirstPaused()

        session.begin()
        await session.waitForPendingParse()
        let currentPublications = publications
        #expect(currentPublications >= 3)
        await hold.releaseFirst()
        await stale.value
        #expect(publications == currentPublications)
    }

    @Test(.timeLimit(.minutes(2)))
    // swiftlint:disable:next function_body_length
    func heldOldParseCannotPublishAfterStructuralEdit() async throws {
        let original = "# Heading\n\nalphatarget beta\n"
            + Array(repeating: "padding paragraph\n", count: 100).joined()
        let model = ViewportSourceBox(original)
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
        system.textView.frame = NSRect(x: 0, y: 0, width: 500, height: 3000)
        scroll.layoutSubtreeIfNeeded()
        let word = (original as NSString).range(of: "alphatarget")
        system.textView.setSelectedRange(NSRange(location: word.location, length: 0))
        system.scrollToVisible(utf16Range: word)
        let storage = try #require(system.textView.textStorage)
        let registry = GrammarRegistry()
        let hold = FirstParseHold()
        let session = MarkdownViewportSession(textSystem: system, registry: registry) { source, registry in
            await hold.pauseFirst()
            return try await Task.detached {
                try MarkdownSectionParser.snapshot(source: source, registry: registry)
            }.value
        }
        let gate = HighlightingStorageGate()
        gate.install(on: storage)
        defer { session.tearDown(); gate.uninstall(from: storage) }
        system.preEditObserver = { [weak session] range, replacement, source in
            session?.prepare(range: range, replacement: replacement, oldSource: source)
        }
        gate.didProcessCharacterEditWithGeometry = { range, delta, _ in
            session.didEdit(range: range, delta: delta, postSource: storage.mutableString)
        }

        session.begin()
        let stale = try #require(session.pendingParseForTesting)
        await hold.untilFirstPaused()
        system.textView.insertText("#", replacementRange: NSRange(location: word.location + 5, length: 0))
        await session.waitForPendingParse()
        try expectCurrentTokens(session, system: system, registry: registry)

        await hold.releaseFirst()
        await stale.value
        try expectCurrentTokens(session, system: system, registry: registry)
    }

    @Test(.timeLimit(.minutes(2)))
    // swiftlint:disable:next function_body_length
    func realEditorWordInsertionAndStructuralFallbackMatchFullParse() async throws {
        let original = "# Heading\n\nalphatarget beta\n\n**bold**\n"
            + Array(repeating: "padding paragraph\n", count: 100).joined()
            + "**tailbold**\n"
        let model = ViewportSourceBox(original)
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
        system.textView.frame = NSRect(x: 0, y: 0, width: 500, height: 3000)
        scroll.layoutSubtreeIfNeeded()
        let initialWord = (original as NSString).range(of: "alphatarget")
        system.textView.setSelectedRange(NSRange(location: initialWord.location, length: 0))
        system.scrollToVisible(utf16Range: initialWord)
        let storage = try #require(system.textView.textStorage)
        let registry = GrammarRegistry()
        let session = MarkdownViewportSession(textSystem: system, registry: registry)
        let gate = HighlightingStorageGate()
        gate.install(on: storage)
        defer { session.tearDown(); gate.uninstall(from: storage) }
        system.preEditObserver = { [weak session] range, replacement, source in
            session?.prepare(range: range, replacement: replacement, oldSource: source)
        }
        gate.didProcessCharacterEditWithGeometry = { range, delta, _ in
            session.didEdit(range: range, delta: delta, postSource: storage.mutableString)
        }

        session.begin()
        await session.waitForPendingParse()
        try expectCurrentTokens(session, system: system, registry: registry)

        let word = (model.text as NSString).range(of: "alphatarget")
        let insertion = NSRange(location: word.location + 5, length: 0)
        system.textView.insertText("X", replacementRange: insertion)
        await session.waitForPendingParse()
        #expect(model.text.contains("alphaXtarget"))
        #expect(session.localParseCount == 1)
        try expectCurrentTokens(session, system: system, registry: registry)

        system.undoManager.undo()
        await session.waitForPendingParse()
        #expect(system.textView.string.contains("alphatarget"))
        #expect(session.unpairedWindowCount == 1)
        #expect(session.localParseCount == 2)
        #expect(session.fullParseCount == 1)
        try expectCurrentTokens(session, system: system, registry: registry)

        system.undoManager.redo()
        await session.waitForPendingParse()
        #expect(system.textView.string.contains("alphaXtarget"))
        #expect(session.unpairedWindowCount == 2)
        #expect(session.localParseCount == 3)
        #expect(session.fullParseCount == 1)
        try expectCurrentTokens(session, system: system, registry: registry)

        let unchangedWord = (model.text as NSString).range(of: "alphaXtarget")
        storage.replaceCharacters(in: unchangedWord, with: "alphaXtarget")
        await session.waitForPendingParse()
        #expect(model.text.contains("alphaXtarget"))
        #expect(session.unpairedWindowCount == 3)
        #expect(session.localParseCount == 4)
        #expect(session.fullParseCount == 1)
        try expectCurrentTokens(session, system: system, registry: registry)

        let restoredWord = (model.text as NSString).range(of: "alphaXtarget")
        system.textView.insertText("", replacementRange: NSRange(location: restoredWord.location + 5, length: 1))
        await session.waitForPendingParse()
        #expect(model.text.contains("alphatarget"))
        #expect(session.localParseCount == 5)
        try expectCurrentTokens(session, system: system, registry: registry)

        let structural = (model.text as NSString).range(of: "alphatarget")
        system.textView.insertText("#", replacementRange: NSRange(location: structural.location + 5, length: 0))
        await session.waitForPendingParse()
        #expect(model.text.contains("alpha#target"))
        #expect(session.fullParseCount == 2)
        try expectCurrentTokens(session, system: system, registry: registry)

        let final = (model.text as NSString).length - 1
        system.textView.setSelectedRange(NSRange(location: final, length: 0))
        system.scrollToVisible(utf16Range: NSRange(location: final, length: 1))
        try expectCurrentTokens(session, system: system, registry: registry)
    }

    func expectCurrentTokens(_ session: MarkdownViewportSession,
                             system: EditorTextSystem, registry: GrammarRegistry) throws {
        let visible = try #require(system.visibleUTF16Range)
        let source = system.textView.string
        let snapshot = try MarkdownSectionParser.snapshot(source: source, registry: registry)
        let oracle = try MarkdownSectionCache(source: source, snapshot: snapshot)
        let expected = try oracle.tokens(in: visible)
        #expect(!expected.isEmpty)
        #expect(session.visibleTokens() == expected)
        let suffix = NSRange(location: visible.location + visible.length / 2,
                             length: visible.length - visible.length / 2)
        let expectedSuffix = try oracle.tokens(in: suffix)
        #expect(session.visibleTokens(in: suffix) == expectedSuffix)
        #expect(session.visibleTokens(in: NSRange(location: NSMaxRange(visible), length: 1)).isEmpty)
        #expect(session.visibleTokens(in: NSRange(location: NSNotFound, length: 1)).isEmpty)
        #expect(session.visibleTokens(in: NSRange(location: Int.max, length: 1)).isEmpty)
    }

    private static func waitWhileMainActorIsOccupied(_ semaphore: DispatchSemaphore) -> Bool {
        semaphore.wait(timeout: .now() + .seconds(1)) == .success
    }
}

extension MarkdownViewportSessionTests {
    @Test(arguments: [false, true])
    func historyWithoutLayoutRequiresAnExactProposal(mismatch: Bool) async throws {
        let system = EditorTextSystem(identity: UUID().uuidString, initialText: "# Cat\n",
                                      configuration: .default)
        let storage = try #require(system.textView.textStorage)
        let session = MarkdownViewportSession(textSystem: system, registry: GrammarRegistry())
        let gate = HighlightingStorageGate()
        gate.install(on: storage)
        defer { session.tearDown(); gate.uninstall(from: storage) }
        gate.didProcessCharacterEditWithGeometry = { range, delta, _ in
            session.didEdit(range: range, delta: delta, postSource: storage.mutableString)
        }
        session.begin()
        await session.waitForPendingParse()
        let replacement = NSRange(location: 3, length: 1)
        system.undoManager.registerUndo(withTarget: session) { current in
            current.prepare(range: replacement, replacement: "o", oldSource: storage.mutableString)
            storage.replaceCharacters(in: replacement, with: mismatch ? "u" : "o")
        }
        system.undoManager.undo()
        await session.waitForPendingParse()
        #expect(storage.string == (mismatch ? "# Cut\n" : "# Cot\n"))
        #expect(session.historyEditAdmissionCount == (mismatch ? 0 : 1))
        #expect(session.localParseCount == (mismatch ? 0 : 1))
        #expect(session.fullParseCount == (mismatch ? 2 : 1))
        #expect(session.unpairedWindowCount == 0)
        #expect(session.visibleTokens().isEmpty)
    }
}

private actor FirstParseHold {
    private var hasPaused = false
    private var entryWaiter: CheckedContinuation<Void, Never>?
    private var releaseWaiter: CheckedContinuation<Void, Never>?

    func pauseFirst() async {
        guard !hasPaused else { return }
        hasPaused = true
        entryWaiter?.resume()
        entryWaiter = nil
        await withCheckedContinuation { releaseWaiter = $0 }
    }

    func untilFirstPaused() async {
        guard !hasPaused else { return }
        await withCheckedContinuation { entryWaiter = $0 }
    }

    func releaseFirst() {
        releaseWaiter?.resume()
        releaseWaiter = nil
    }
}

@MainActor
private final class ViewportSourceBox {
    var text: String

    init(_ text: String) {
        self.text = text
    }
}

@MainActor
final class ViewportReadCounter: NSScrollView {
    private(set) var reads = 0
    var onNextRead: (() -> Void)?

    override var contentView: NSClipView {
        get {
            reads += 1
            let action = onNextRead
            onNextRead = nil
            action?()
            return super.contentView
        }
        set { super.contentView = newValue }
    }
}
