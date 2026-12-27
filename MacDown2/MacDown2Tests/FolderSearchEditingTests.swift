import AppKit
import EditorCore
import FileCore
import Foundation
@testable import MacDown2
import Testing
import TextSearch
import Workspace

@MainActor
struct FolderSearchEditingTests {
    private func orderFrontWithoutAnimation(_ window: NSWindow?) {
        window?.animationBehavior = .none
        window?.makeKeyAndOrderFront(nil)
    }

    @Test func aCompositionBeginningDuringReplaceProtectsTheCleanFileAndBlocksDeferredReveal() async throws {
        let coordinator = FolderSearchTestSupport.makeCoordinator()
        let tree = try FolderReplaceModelTests.TempTree(["composition.md": "needle here"])
        let url = tree.root.appendingPathComponent("composition.md")
        await coordinator.openDocument(at: url)
        defer { coordinator.controllers.forEach { $0.close() } }
        let controller = try #require(coordinator.controllerForDocument(url: url))
        let tabID = try #require(controller.model.tabStore.tabID(forFileURL: url))
        let editor = try #require(controller.editorStore.existingSystem(for: tabID.uuidString))
        orderFrontWithoutAnimation(controller.window)
        #expect(!coordinator.hasUnsavedOpenDocument(at: url))

        let model = await FolderReplaceModelTests().searchedModel(tree, query: "needle")
        model.replacement = "ignored"
        var checks = 0
        model.hasUnsavedOpenDocument = { location in
            checks += 1
            if checks == 2 {
                editor.textView.setMarkedText("に", selectedRange: NSRange(location: 1, length: 0),
                                              replacementRange: NSRange(location: 9, length: 0))
            }
            return controller.folderSearchModel.hasUnsavedOpenDocument(location)
        }
        model.requestReplace()
        try model.confirmReplace(#require(model.replaceConfirmation).id)
        await model.replaceTask?.value
        #expect(checks == 2)
        #expect(controller.model.activeDocument?.state == .clean)
        #expect(editor.textView.hasMarkedText())
        #expect(try tree.read("composition.md") == "needle here")
        #expect(model.replaceSummary?.replacedFiles == 0)
        #expect(model.replaceSummary?.skipped.first?.outcome == .skippedOpenDocumentWithUnsavedChanges)

        let selection = editor.selectedRange
        coordinator.pendingFolderSearchReveals[tabID] = PendingFolderSearchReveal(
            generation: coordinator.folderSearchRequestGate.begin(),
            navigationRevision: coordinator.folderSearchNavigationRevision,
            range: NSRange(location: 0, length: 6),
            controllerID: ObjectIdentifier(controller)
        )
        coordinator.folderSearchEditorLayoutChanged(tabID: tabID.uuidString)
        #expect(coordinator.pendingFolderSearchReveals[tabID] == nil)
        #expect(editor.selectedRange == selection)
        #expect(editor.textView.hasMarkedText())
        editor.textView.unmarkText()
    }

    @Test func aNewerJSONFormatWinsOverADeferredReveal() async throws {
        let coordinator = FolderSearchTestSupport.makeCoordinator()
        let original = #"{"b":"cat","a":"cat"}"#
        let tree = try FolderReplaceModelTests.TempTree(["notes.json": original])
        let url = tree.root.appendingPathComponent("notes.json")
        await coordinator.openDocument(at: url)
        defer { coordinator.controllers.forEach { $0.close() } }
        let controller = try #require(coordinator.controllerForDocument(url: url))
        let tabID = try #require(controller.model.tabStore.tabID(forFileURL: url))
        let editor = try #require(controller.editorStore.existingSystem(for: tabID.uuidString))
        orderFrontWithoutAnimation(controller.window)
        let target = try #require(FolderRevealTarget(controller: controller, tabID: tabID))
        editor.textView.setSelectedRange(NSRange(location: original.utf16.count, length: 0))
        let command = JSONFormattingCommand.start(sortKeys: true) {
            controller.model.activeDocument.map { ($0, editor) }
        }
        let pending = try #require(command)
        #expect(await pending.value)
        #expect(editor.text != original)
        let afterFormat = editor.selectedRange
        #expect(!target.isCurrent(in: controller, for: tabID))
        coordinator.pendingFolderSearchReveals[tabID] = PendingFolderSearchReveal(
            generation: coordinator.folderSearchRequestGate.begin(),
            navigationRevision: coordinator.folderSearchNavigationRevision,
            range: NSRange(location: 6, length: 3),
            controllerID: ObjectIdentifier(controller),
            target: target
        )
        coordinator.folderSearchEditorLayoutChanged(tabID: tabID.uuidString)
        #expect(coordinator.pendingFolderSearchReveals[tabID] == nil)
        #expect(editor.selectedRange == afterFormat)
        editor.undoManager.undo()
        #expect(editor.text.utf8.elementsEqual(original.utf8))
    }
}
