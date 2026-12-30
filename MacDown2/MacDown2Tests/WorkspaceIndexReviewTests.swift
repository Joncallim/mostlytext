import AppKit
import Foundation
@testable import MacDown2
import Testing
import TextSearch

extension WorkspaceIndexRefreshBehaviorTests {
    @Test func expandingMonitoringRetiresAccessWithoutExpandingTheWriteSet() async throws {
        let root = try tempRoot([])
        let outside = try tempRoot([])
        defer {
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.removeItem(at: outside)
        }
        for name in ["a", "b"] {
            try Data("needle".utf8).write(to: root.appendingPathComponent(name + ".md"))
        }
        let fixture = try await makeController(root: root)
        defer { fixture.retire() }
        let controller = fixture.controller
        let search = controller.folderSearchModel
        search.query = "needle"
        try await waitForSearch(search, paths: ["a.md", "b.md"])
        search.isReplaceVisible = true
        search.setIncluded(false, path: "a.md")
        search.requestReplace()
        let review = try #require(search.replaceConfirmation)

        try Data("needle".utf8).write(to: root.appendingPathComponent("c.md"))
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("link"), withDestinationURL: outside)
        await controller.refreshWorkspaceIndex()
        try await waitForSearch(search, paths: ["a.md", "b.md", "c.md"])
        #expect(controller.workspaceEventPaths.count > 1)
        #expect(search.publicationRoot !== review.authority)
        #expect(!search.isConfirmingReplace)
        #expect(search.includedResults.map(\.relativePath) == ["b.md"])
        search.confirmReplace(review.id)
        #expect(!search.isReplacing)

        try FileManager.default.removeItem(at: root.appendingPathComponent("link"))
        await controller.refreshWorkspaceIndex()
        try await waitForSearch(search, paths: ["a.md", "b.md", "c.md"])
        #expect(controller.workspaceEventPaths.count == 1)
        #expect(search.includedResults.map(\.relativePath) == ["b.md"])
    }

    @Test func heldWalkCannotGrantAccessAfterRootLoss() async throws {
        let root = try tempRoot(["old.md"])
        let moved = root.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
        defer {
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.removeItem(at: moved)
        }
        let gate = IndexWalkGate()
        let probe = IndexWalkProbe(heldRoot: root, gatesByWalk: [2: gate])
        let events = ManualWorkspaceEvents()
        let fixture = try await makeController(root: root, index: probe.makeIndex(), eventSource: events)
        defer { fixture.retire() }
        let controller = fixture.controller
        let search = controller.folderSearchModel
        let pending = Task { await controller.refreshWorkspaceIndex() }
        defer { gate.release() }
        try #require(await gate.waitUntilBlocked())
        let generation = controller.workspaceIndexBuildGeneration
        events.emit(.rootChanged)
        for _ in 0 ..< 200 where !events.wasCancelled {
            try await Task.sleep(for: .milliseconds(1))
        }
        try #require(events.wasCancelled)
        #expect(controller.workspaceIndexBuildGeneration != generation)
        // Keep the delayed activation out of this test. Only the old walk
        // may complete after the stream has revoked its access.
        controller.workspaceEventDebounceTask?.cancel()
        try FileManager.default.moveItem(at: root, to: moved)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("needle".utf8).write(to: root.appendingPathComponent("other.md"))
        gate.release()
        await pending.value
        #expect(controller.currentQuickOpenOrigin == nil)
        #expect(controller.lastWorkspaceIndexRefreshGeneration == nil)
        #expect(controller.workspaceEventSource == nil)
        #expect(search.indexState == .empty)
        #expect(search.root == nil)
        #expect(search.publicationRoot == nil)
    }
}

extension WorkspaceIndexRefreshBehaviorTests {
    @Test func attachedReviewFollowsOnlyItsWindowAndItsCurrentRun() async throws {
        let root = try tempRoot([])
        defer { try? FileManager.default.removeItem(at: root) }
        let first = root.appendingPathComponent("a.md")
        let second = root.appendingPathComponent("b.md")
        let original = Data([0xEF, 0xBB, 0xBF]) + Data("needle\r\n".utf8)
        try original.write(to: first)
        let fixture = try await makeController(root: root)
        defer { fixture.retire() }
        let controller = fixture.controller
        let search = controller.folderSearchModel
        search.query = "needle"
        try await waitForSearch(search, paths: ["a.md"], outcome: complete(1, matches: 1))
        search.isReplaceVisible = true
        search.replacement = "changed"
        let origin = try #require(controller.window)
        origin.orderFront(nil)
        let (other, unrelated) = separateSheet()
        defer { closeSheets(origin, other) }
        let locale = Locale(identifier: "fr")
        FolderReplaceSheet.present(for: search, in: other, locale: locale)
        #expect(!search.isConfirmingReplace)
        FolderReplaceSheet.present(for: search, in: origin, locale: locale)
        let stale = try #require(search.replaceConfirmation)
        try checkFrenchReview(on: origin)
        try original.write(to: second)
        await controller.refreshWorkspaceIndex()
        try await waitForSearch(search, paths: ["a.md", "b.md"], outcome: complete(2, matches: 2))
        try #require(!search.isConfirmingReplace)
        try await waitForDismissal(origin)
        #expect(other.attachedSheet === unrelated.window)
        try #require(search.includedResults.map(\.relativePath) == ["a.md"])
        try await dismissReview(search, in: origin, locale: locale, title: "Annuler")
        #expect(search.replaceTask == nil)
        #expect(try Data(contentsOf: first) == original)
        search.confirmReplace(stale.id)
        #expect(!search.isReplacing)
        try await dismissReview(search, in: origin, locale: locale, title: "Remplacer")
        await search.replaceTask?.value
        try await waitForSearch(search, paths: ["b.md"], outcome: complete(2, matches: 1))
        #expect(try Data(contentsOf: first) == Data([0xEF, 0xBB, 0xBF]) + Data("changed\r\n".utf8))
        #expect(try Data(contentsOf: second) == original)
        #expect(search.replaceSummary == FolderReplaceSummary(replacedMatches: 1, replacedFiles: 1, skipped: []))
        #expect(!search.isIncluded(path: "b.md"))
        #expect(!search.canReplace)
        #expect(other.attachedSheet === unrelated.window)
    }

    private func complete(_ files: Int, matches: Int) -> FolderSearchOutcome {
        .completed(filesSearched: files, filesSkipped: 0, matchCount: matches)
    }

    private func separateSheet() -> (NSWindow, NSAlert) {
        let other = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 160),
                             styleMask: [.titled], backing: .buffered, defer: false)
        other.isReleasedWhenClosed = false
        other.orderFront(nil)
        let unrelated = NSAlert()
        unrelated.messageText = "Separate window"
        unrelated.beginSheetModal(for: other)
        return (other, unrelated)
    }

    private func closeSheets(_ origin: NSWindow, _ other: NSWindow) {
        for window in [origin, other] {
            if let sheet = window.attachedSheet {
                window.endSheet(sheet)
            }
        }
        other.close()
    }

    private func checkFrenchReview(on origin: NSWindow) throws {
        let sheet = try #require(origin.attachedSheet)
        let content = try descendants(#require(sheet.contentView))
        let messages = content.compactMap { ($0 as? NSTextField)?.stringValue }
        let buttons = content.compactMap { ($0 as? NSButton)?.title }
        #expect(messages.contains { $0.hasPrefix("Cette opération réécrit") })
        #expect(buttons.contains("Remplacer"))
    }

    private func descendants(_ view: NSView) -> [NSView] {
        [view] + view.subviews.flatMap { descendants($0) }
    }

    private func waitForDismissal(_ window: NSWindow) async throws {
        for _ in 0 ..< 200 where window.attachedSheet != nil {
            try await Task.sleep(for: .milliseconds(15))
        }
        try #require(window.attachedSheet == nil)
    }

    private func dismissReview(
        _ model: FolderSearchModel, in window: NSWindow, locale: Locale, title: String
    ) async throws {
        FolderReplaceSheet.present(for: model, in: window, locale: locale)
        let content = try #require(window.attachedSheet?.contentView)
        let button = try #require(descendants(content).compactMap { $0 as? NSButton }.first { $0.title == title })
        button.performClick(nil)
        try await waitForDismissal(window)
        for _ in 0 ..< 200 where model.isConfirmingReplace {
            try await Task.sleep(for: .milliseconds(15))
        }
        try #require(!model.isConfirmingReplace)
    }
}

extension WorkspaceIndexFreshnessTests {
    @Test func cancellingARootSwitchCannotCreditEarlierRowsToTheNewFolder() async throws {
        let first = try tempRoot(["only-first.md"])
        let second = try tempRoot(["only-second.md"])
        defer {
            try? FileManager.default.removeItem(at: first)
            try? FileManager.default.removeItem(at: second)
        }
        let fixture = try makeUnrootedController(index: WorkspaceFileIndex())
        defer { fixture.retire() }
        let controller = fixture.controller
        await controller.setFileTreeRoot(first)
        try #require(await paths(controller) == ["only-first.md"])
        controller.beforeRootRebuild = {
            withUnsafeCurrentTask { $0?.cancel() }
        }
        await Task { await controller.setFileTreeRoot(second) }.value
        #expect(controller.currentQuickOpenOrigin == nil)
        #expect(controller.folderSearchModel.root == nil)
        #expect(controller.lastWorkspaceIndexRefreshGeneration == nil)
        #expect(await paths(controller).isEmpty)
        controller.beforeRootRebuild = nil
        await controller.setFileTreeRoot(second)
        #expect(controller.currentQuickOpenOrigin?.lexicalRoot == second.standardizedFileURL)
        #expect(await paths(controller) == ["only-second.md"])
    }
}

extension WorkspaceIndexRefreshBehaviorTests {
    @Test(arguments: [false, true])
    func anOverlappingScanPreservesTheReviewedWriteSet(finishScanBeforeWrite: Bool) async throws {
        let root = try tempRoot([])
        defer { try? FileManager.default.removeItem(at: root) }
        let first = root.appendingPathComponent("a.md")
        let second = root.appendingPathComponent("b.md")
        let original = Data("needle\r\n".utf8)
        try original.write(to: first)
        try original.write(to: second)
        let gate = IndexWalkGate()
        let probe = IndexWalkProbe(heldRoot: root, gatesByWalk: [2: gate])
        let fixture = try await makeController(root: root, index: probe.makeIndex())
        defer { fixture.retire() }
        let search = fixture.controller.folderSearchModel
        let both = complete(2, matches: 2)
        let remaining = complete(2, matches: 1)
        search.query = "needle"
        try await waitForSearch(search, paths: ["a.md", "b.md"], outcome: both)
        search.isReplaceVisible = true
        search.replacement = "changed"
        search.setIncluded(false, path: "b.md")
        search.requestReplace()
        let initial = try #require(search.replaceConfirmation)
        try await whileRefreshing(fixture.controller, gate: gate) {
            if !finishScanBeforeWrite {
                try await writeReviewedFile(search, initial: initial.id, refreshed: false)
                try #require(search.indexState == .building)
            }
        }
        if finishScanBeforeWrite {
            try await waitForSearch(search, paths: ["a.md", "b.md"], outcome: both)
            try #require(search.replaceConfirmation == nil)
            search.confirmReplace(initial.id)
            try #require(search.replaceTask == nil)
            search.requestReplace()
            try await writeReviewedFile(search, initial: initial.id, refreshed: true)
        }
        try await waitForSearch(search, paths: ["b.md"], outcome: remaining)
        #expect(search.indexState == .ready(count: 2))
        #expect(!search.canReplace)
        #expect(search.includedResults.isEmpty)
        #expect(search.replaceSummary == FolderReplaceSummary(replacedMatches: 1, replacedFiles: 1, skipped: []))
        #expect(try Data(contentsOf: first) == Data("changed\r\n".utf8))
        #expect(try Data(contentsOf: second) == original)
    }

    private func whileRefreshing(
        _ controller: WindowController, gate: IndexWalkGate, perform: () async throws -> Void
    ) async throws {
        let scan = Task { await controller.refreshWorkspaceIndex() }
        do {
            try #require(await gate.waitUntilBlocked())
            try #require(controller.folderSearchModel.indexState == .building)
            try await perform()
        } catch {
            gate.release()
            await scan.value
            throw error
        }
        gate.release()
        await scan.value
    }

    private func writeReviewedFile(_ search: FolderSearchModel, initial: UUID, refreshed: Bool) async throws {
        let remaining = complete(2, matches: 1)
        let current = try #require(search.replaceConfirmation)
        try #require((current.id != initial) == refreshed)
        try #require(search.includedResults.map(\.relativePath) == ["a.md"])
        search.confirmReplace(current.id)
        let write = try #require(search.replaceTask)
        await write.value
        try await waitForSearch(search, paths: ["b.md"], outcome: remaining)
        try #require(!search.isIncluded(path: "b.md"))
    }
}
