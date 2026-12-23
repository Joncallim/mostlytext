import AppKit
import EditorCore
import FileCore
import Foundation
@testable import MacDown2
import Testing
import Workspace

@Suite("Folder matches stay with the text that was searched", .serialized)
@MainActor
struct FolderSearchMatchLifetimeTests {
    private let original = "needle first\r\n👋🏾 last needle"
    private let initial = NSRange(location: 2, length: 2)

    private func result(
        in controller: WindowController, root: URL, wholeWords: Bool = false
    ) async throws -> (FolderSearchOrigin, NSRange) {
        await controller.setFileTreeRoot(root)
        controller.window?.animationBehavior = .none
        controller.window?.makeKeyAndOrderFront(nil)
        let model = controller.folderSearchModel
        model.scope.options.isWholeWord = wholeWords
        model.query = "needle"
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while model.presentedResults.isEmpty, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        let row = try #require(model.presentedResults.first)
        let range = try #require(model.matchRange(in: row, at: 1))
        let origin = FolderSearchOrigin(
            controller: controller, generation: controller.workspaceRootRequestGeneration,
            lexicalRoot: row.lexicalRoot, accessRoot: row.accessRoot, presentedResult: row
        )
        return (origin, range)
    }

    @Test(arguments: ["same-length", "prefix", "append", "earlier", "word-boundary"])
    func clickingAHitInAnEditedDocumentValidatesTheActualRange(_ change: String) async throws {
        let coordinator = FolderSearchTestSupport.makeCoordinator()
        let tree = try FolderSearchModelTests.TempTree(["result.md": original])
        defer { coordinator.controllers.forEach { $0.window?.close() } }
        let url = tree.root.appendingPathComponent("result.md")
        await coordinator.openDocument(at: url, folderRoot: tree.root, folderAccessURL: tree.root)
        let controller = try #require(coordinator.controllerForDocument(url: url))
        let (origin, range) = try await result(
            in: controller, root: tree.root, wholeWords: change == "word-boundary"
        )
        let tab = try #require(controller.model.tabStore.activeTabID)
        let editor = try #require(controller.editorStore.existingSystem(for: tab.uuidString))
        try #require(editor.textView.window === controller.window)
        let live = switch change {
        case "prefix": "prefix " + original
        case "append": original + " more"
        case "earlier": original.replacingOccurrences(of: " first", with: "needle")
        case "word-boundary": original.replacingOccurrences(of: "last ", with: "lastx")
        default: String(original.dropLast(6)) + "planet"
        }
        editor.textView.insertText(live, replacementRange: .init(location: 0, length: original.utf16.count))
        editor.selectedRange = initial
        let doc = try #require(controller.model.activeDocument)
        try #require(doc.state == .dirty && doc.text.isExactlyEqual(to: live))
        try #require(origin.isCurrent)
        await coordinator.openFolderSearchResult(
            relativePath: "result.md", root: origin.lexicalRoot,
            folderAccessURL: origin.accessRoot, range: range, origin: origin
        )
        coordinator.folderSearchEditorLayoutChanged(tabID: tab.uuidString)
        let stillMatches = change == "append" || change == "earlier"
        #expect(editor.selectedRange == (stillMatches ? range : initial))
        #expect(editor.text.isExactlyEqual(to: live))
        #expect(controller.model.activeDocument?.mutationGeneration == doc.mutationGeneration)
        #expect(controller.model.activeDocument?.state == .dirty)
        #expect(coordinator.controllers.count == 1)
        #expect(coordinator.pendingFolderSearchReveals[tab] == nil)
        #expect(try Data(contentsOf: url) == Data(original.utf8))
    }

    @MainActor
    private final class EditOnOpen: NSObject {
        let file: URL
        let coordinator: WindowCoordinator
        let value: String
        let selection: NSRange
        var applied = false

        init(_ coordinator: WindowCoordinator, file: URL, value: String, selection: NSRange) {
            self.coordinator = coordinator
            self.file = file
            self.value = value
            self.selection = selection
        }

        @objc func edit(_ notification: Notification) {
            guard !applied, let window = notification.object as? NSWindow,
                  let owner = coordinator.controllerForDocument(url: file), owner.window === window,
                  let tab = owner.model.tabStore.activeTabID,
                  let editor = owner.editorStore.existingSystem(for: tab.uuidString) else { return }
            applied = true
            owner.model.tabStore.updateActiveDocument { $0.updatingText(value) }
            editor.textView.string = value
            editor.selectedRange = selection
        }
    }

    @Test func newWindowEditCannotBecomeTheBaselineForAnOldHit() async throws {
        let coordinator = FolderSearchTestSupport.makeCoordinator()
        let tree = try FolderSearchModelTests.TempTree(["other.md": "other", "result.md": original])
        defer { coordinator.controllers.forEach { $0.window?.close() } }
        let other = tree.root.appendingPathComponent("other.md")
        let url = tree.root.appendingPathComponent("result.md")
        await coordinator.openDocument(at: other, folderRoot: tree.root, folderAccessURL: tree.root)
        let owner = try #require(coordinator.controllerForDocument(url: other))
        let (origin, range) = try await result(in: owner, root: tree.root)
        let live = String(original.dropLast(6)) + "planet"
        let listener = EditOnOpen(coordinator, file: url, value: live, selection: initial)
        NotificationCenter.default.addObserver(
            listener, selector: #selector(EditOnOpen.edit(_:)), name: NSWindow.didBecomeKeyNotification, object: nil
        )
        defer { NotificationCenter.default.removeObserver(listener) }
        await coordinator.openFolderSearchResult(
            relativePath: "result.md", root: origin.lexicalRoot, folderAccessURL: origin.accessRoot,
            range: range, origin: origin
        )
        try #require(listener.applied)
        let opened = try #require(coordinator.controllerForDocument(url: url))
        let tab = try #require(opened.model.tabStore.activeTabID)
        let editor = try #require(opened.editorStore.existingSystem(for: tab.uuidString))
        coordinator.folderSearchEditorLayoutChanged(tabID: tab.uuidString)
        #expect(opened.model.activeDocument?.state == .dirty)
        #expect(editor.selectedRange == initial)
        #expect(editor.text.isExactlyEqual(to: live))
        #expect(coordinator.pendingFolderSearchReveals[tab] == nil)
        #expect(try Data(contentsOf: url) == Data(original.utf8))
    }

    @Test func anInPlaceEditCannotPublishAnUnopenedStaleHit() async throws {
        let coordinator = FolderSearchTestSupport.makeCoordinator()
        let tree = try FolderSearchModelTests.TempTree(["other.md": "other", "result.md": original])
        defer { coordinator.controllers.forEach { $0.window?.close() } }
        let other = tree.root.appendingPathComponent("other.md")
        let url = tree.root.appendingPathComponent("result.md")
        await coordinator.openDocument(at: other, folderRoot: tree.root, folderAccessURL: tree.root)
        let controller = try #require(coordinator.controllerForDocument(url: other))
        let (origin, range) = try await result(in: controller, root: tree.root)
        let originalID = try #require(origin.presentedResult?.match.revision.fileObjectID)
        let revised = Data((String(original.dropLast(6)) + "planet").utf8)
        try revised.write(to: url, options: [])
        let current = try FileStore().readSnapshot(from: url)
        try #require(current.revision.fileObjectID == originalID)
        try #require(origin.isCurrent)
        await coordinator.openFolderSearchResult(
            relativePath: "result.md", root: origin.lexicalRoot,
            folderAccessURL: origin.accessRoot, range: range, origin: origin
        )
        #expect(coordinator.controllerForDocument(url: url) == nil)
        #expect(coordinator.controllers.count == 1)
        #expect(controller.model.activeDocument?.text == "other")
        #expect(coordinator.pendingFolderSearchReveals.isEmpty)
        #expect(try Data(contentsOf: url) == revised)
    }
}
