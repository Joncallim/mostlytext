import AppKit
import Observation
import Workspace

/// Observe identity and revision without retaining any document text.
struct DirtyEditorGeneration: Equatable {
    let tabID: UUID
    let documentID: String
    let epoch: UUID
    let generation: UInt

    init?(_ tab: WorkspaceTab) {
        let document = tab.document
        guard document.state == .dirty || document.state == .conflict else { return nil }
        tabID = tab.id
        documentID = document.id
        epoch = document.recoveryEpoch
        generation = document.mutationGeneration
    }
}

extension WindowController {
    func applyWindowTitle(_ title: String, url: URL?, edited: Bool) {
        window?.title = title
        if let documentWindow = window as? DocumentWindow {
            documentWindow.documentRepresentedURL = url
        } else {
            window?.representedURL = url
        }
        window?.isDocumentEdited = edited
    }

    func startObservingActiveDocument() {
        // Observation fires once. Rearm after the mutation is published on the
        // main actor, without retaining the window across an idle suspension.
        // The former continuation-based observer could not be cancelled when
        // its source never changed; the later timer woke every open window.
        guard !isClosed else { return }
        withObservationTracking {
            _ = model.tabStore.activeDocument
            _ = model.tabStore.activeTab?.syntaxFormat
            _ = model.hasPendingRecoveryCleanup
            if externalFileController.deferredMoveGeneration != nil {
                _ = model.canChangeFileIdentity
            }
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, !self.isClosed else { return }
                externalFileController.followPublishedDestination()
                externalFileController.refreshDeferredMove(in: model)
                updateTitleAndEditedState()
                // A cleanup retry can release another window's pending edit.
                coordinator?.resumeSessionRefresh()
                startObservingActiveDocument()
            }
        }
    }
}
