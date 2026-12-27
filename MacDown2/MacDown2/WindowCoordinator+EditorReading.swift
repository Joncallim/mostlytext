import CryptoKit
import EditorCore
import FileCore
import Foundation
import Workspace

extension WindowCoordinator {
    /// The optional reading suite may contain a hint for a prior save
    /// or a different recovery payload in the same tab. Check text only
    /// for editors with a hint, off the main thread, before first mount.
    func prepareEditorPositions(for tabs: [WorkspaceTab]) async {
        let hints = workspaceStateStore.editorReadingPositions
        guard !hints.isEmpty else {
            restoredEditorPositions = [:]
            return
        }
        var sources: [UUID: String] = [:]
        for tab in tabs {
            guard let hint = hints[tab.id], hint.recoveryEpoch == tab.document.recoveryEpoch,
                  hint.scrollOffset == tab.scrollOffset,
                  hint.selection.location == tab.cursorPosition,
                  hint.selection.length == (tab.selectionLength ?? 0) else { continue }
            sources[tab.id] = tab.document.text
        }
        let digests = await Self.readingDigests(sources)
        restoredEditorPositions = hints.filter { digests[$0.key] == $0.value.sourceSHA256 }
    }

    /// Compute one digest at a time, without retaining copies of file
    /// contents in preferences or a second permanent cache.
    nonisolated static func readingDigests(_ sources: [UUID: String]) async -> [UUID: Data] {
        guard !sources.isEmpty else { return [:] }
        return await Task.detached(priority: .utility) {
            sources.mapValues { text in
                var digest = SHA256()
                if text.utf8.withContiguousStorageIfAvailable({ bytes in
                    digest.update(bufferPointer: UnsafeRawBufferPointer(bytes))
                }) == nil {
                    digest.update(data: Data(text.utf8))
                }
                return Data(digest.finalize())
            }
        }.value
    }

    /// Only the restored tab can claim the position. A deferred Welcome
    /// file is checked again against the fresh disk read before admission.
    func restoreEditorPosition(_ tab: WorkspaceTab, in editor: EditorTextSystem) {
        guard let hint = restoredEditorPositions.removeValue(forKey: tab.id),
              hint.recoveryEpoch == tab.document.recoveryEpoch,
              hint.scrollOffset == tab.scrollOffset, hint.selection == editor.selectedRange else { return }
        editor.restoreReadingPosition(EditorViewportSnapshot(
            selectedRange: hint.selection, scrollOffset: CGFloat(hint.scrollOffset),
            topVisibleUTF16Offset: hint.topUTF16, topVisibleFragmentOffset: CGFloat(hint.fragmentOffset)
        ))
    }
}

extension WindowController {
    /// Take all three measurements together. A scroll or selection can
    /// occur during the preceding asynchronous recovery write.
    func captureReadingPosition(in record: inout TabRecord, digest: Data?) -> EditorReadingPosition? {
        guard let tab = model.tabStore.activeTab, tab.id == record.id,
              let editor = editorStore.existingSystem(for: tab.id.uuidString) else { return nil }
        // A selection can move before composition starts during the
        // recovery write. Keep the last committed range, just as the
        // initial capture does. The writer still validates the document.
        let composing = editor.textView.hasMarkedText()
        guard composing || editor.text.isExactlyEqual(to: tab.document.text),
              let primary = editor.committedSelectionForSession else { return nil }
        record.cursorPosition = primary.location
        record.selectionLength = primary.length
        // A marked string changes the visible geometry provisionally.
        guard !composing else { return nil }
        record.scrollOffset = Double(editor.scrollOffset)
        guard let digest, tab.previewLayout?.showsEditor != false else { return nil }
        let position = editor.requestedOrVisiblePosition()
        record.scrollOffset = Double(position.scrollOffset)
        guard position.scrollOffset > 0, let top = position.topVisibleUTF16Offset,
              let distance = position.topVisibleFragmentOffset else { return nil }
        return EditorReadingPosition(
            recoveryEpoch: tab.document.recoveryEpoch, sourceSHA256: digest, selection: primary,
            scrollOffset: Double(position.scrollOffset), topUTF16: top, fragmentOffset: Double(distance)
        )
    }
}

extension WindowCoordinator {
    func prepareReadingRecords(
        _ snapshot: [ControllerTabSnapshot]
    ) async -> (records: [TabRecord], hints: [UUID: EditorReadingPosition]) {
        var sources: [UUID: String] = [:]
        for entry in snapshot {
            let id = entry.tab.record.id
            if let editor = entry.controller.editorStore.existingSystem(for: id.uuidString),
               editor.scrollOffset > 0 || editor.isRestoringReadingPosition {
                sources[id] = entry.tab.documentText
            }
        }
        let digests = sources.isEmpty ? [:] : await Self.readingDigests(sources)
        var hints: [UUID: EditorReadingPosition] = [:]
        for record in deferredWelcomeFiles?.records ?? [] {
            if let hint = restoredEditorPositions[record.id], hint.recoveryEpoch == record.documentRecoveryEpoch {
                hints[record.id] = hint
            }
        }
        let records = snapshot.map { entry in
            var record = entry.controller.recordWithCurrentFolder(entry.tab.record)
            let id = record.id
            hints[id] = entry.controller.captureReadingPosition(in: &record, digest: digests[id])
            return record
        }
        return (records, hints)
    }
}
