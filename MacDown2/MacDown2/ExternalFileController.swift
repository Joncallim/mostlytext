import Combine
import EditorCore
import FileCore
import Foundation
import Observation
import Workspace

/// Owns live external-file monitoring for one native document window.
///
/// The monitor only emits immutable observations. This main-actor controller
/// is the sole bridge from those observations to the workspace and editor.
@MainActor
@Observable
final class ExternalFileController {
    enum Notice: Equatable {
        case none
        case reloaded
        case moved(URL)
        case conflict
        case unavailable(FileBackingIssue)
        case monitorFailed(String)
        case recoveryCleanup(URL)
    }

    // Internal solely for the same-module persistence extension; the type is
    // app-internal and no public API exposes this state.
    var notice: Notice = .none
    var latestExternalSnapshot: FileSnapshot?

    @ObservationIgnored let monitor: DocumentFileMonitor
    @ObservationIgnored weak var model: WorkspaceModel?
    @ObservationIgnored private let editorStore: EditorTextSystemStore
    @ObservationIgnored private let initialEditorIdentity: String?
    @ObservationIgnored private var firstTab: UUID?
    @ObservationIgnored let recoveryExecutor: any RecoveryActionExecuting
    @ObservationIgnored weak var coordinator: WindowCoordinator?
    @ObservationIgnored weak var owner: WindowController?
    @ObservationIgnored var boundURL: URL?
    @ObservationIgnored var compositionRefresh: AnyCancellable?
    @ObservationIgnored var noticeTask: Task<Void, Never>?
    @ObservationIgnored var bindTask: Task<Void, Never>?
    @ObservationIgnored var bindRetryTask: Task<Void, Never>?
    @ObservationIgnored var baselineUpdateTask: Task<Void, Never>?
    @ObservationIgnored var baselineUpdateSequence: UInt = 0
    @ObservationIgnored var bindRetryAttempt = 0
    @ObservationIgnored var recoveryTail: Task<Void, Never>?
    @ObservationIgnored var recoveryRetryAction: RecoveryAction?
    @ObservationIgnored var preparingMoveGeneration: UInt?
    @ObservationIgnored var sidebarMove: (binding: UInt, epoch: UUID)?
    var deferredMoveGeneration: UInt?
    @ObservationIgnored var awaitingMoveReadGeneration: UInt?
    @ObservationIgnored var pendingMove: PendingMove?
    @ObservationIgnored var moveRollback: MoveRollback?
    @ObservationIgnored var unpublishedCleanMove: CleanMoveReceipt?
    @ObservationIgnored var pendingClose: PendingClose?
    @ObservationIgnored var onInitialMoveRecoveryPrepared: (@MainActor () async -> Void)?
    @ObservationIgnored var lifecycleGeneration: UInt = 0
    @ObservationIgnored var disposed = false
    /// Test seam: an edit after rebinding, before the move returns to the conflict command.
    @ObservationIgnored var afterMovePublication: (@MainActor () -> Void)?
    /// Test seam: runs right after the recovery cleanup of a Use-Disk-Version reload returns, before it revalidates.
    @ObservationIgnored var afterUseExternalRecoveryCleanup: (@MainActor () async -> Void)?
    /// Test seam: models a document transition while a conflict's fresh disk snapshot is awaited.
    @ObservationIgnored var afterConflictSnapshot: (@MainActor (DocumentFileObservation) async -> Void)?
    /// Test seam: how a failed watcher bind waits before retrying (production: a real exponential sleep).
    @ObservationIgnored var bindRetrySleep: @MainActor (Duration) async throws
        -> Void = { try await Task.sleep(for: $0) }
    @ObservationIgnored var beforeBaselineUpdate: (@MainActor () async -> Void)?
    @ObservationIgnored var beforeInitialMonitorBind: (@MainActor () async -> Void)?
    /// Test seam: runs after every monitor observation context has been fully handled (applied or dropped as stale).
    @ObservationIgnored var afterObservationContextHandled: (@MainActor (DocumentFileObservationContext) -> Void)?

    init(
        model: WorkspaceModel,
        editorStore: EditorTextSystemStore,
        identity: String?,
        coordinator: WindowCoordinator? = nil,
        monitor: DocumentFileMonitor = DocumentFileMonitor(),
        recoveryExecutor: any RecoveryActionExecuting = DefaultRecoveryActionExecutor()
    ) {
        self.model = model
        self.editorStore = editorStore
        initialEditorIdentity = identity
        firstTab = model.tabStore.activeTabID
        self.coordinator = coordinator
        self.monitor = monitor
        self.recoveryExecutor = recoveryExecutor
    }

    func attach(owner: WindowController) {
        self.owner = owner
    }

    func handle(_ observation: DocumentFileObservation) {
        handle(observation, generation: lifecycleGeneration)
    }

    func handle(_ observation: DocumentFileObservation, generation: UInt) {
        Task { @MainActor [weak self] in
            await self?.apply(observation, generation: generation)
        }
    }

    func handle(_ context: DocumentFileObservationContext) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { afterObservationContextHandled?(context) }
            let currentRequest = await monitor.currentRequestGeneration()
            guard context.bindingGeneration == lifecycleGeneration,
                  context.expectedURL.standardizedFileURL == boundURL?.standardizedFileURL,
                  context.requestGeneration == currentRequest else { return }
            await apply(context.observation, generation: context.bindingGeneration)
        }
    }

    private func apply(_ observation: DocumentFileObservation, generation: UInt) async {
        guard generation == lifecycleGeneration else { return }
        guard !disposed, ownsActiveTab, let model, let document = model.activeDocument else { return }
        // A Save As publishes its destination before the window controller
        // rebinds this watcher. An already queued observation still describes
        // the former URL; never apply it to the new destination during that
        // handoff.
        guard activeDocumentMatchesBoundURL(document) else { return }
        if let sidebarMove, sidebarMove.binding == generation, sidebarMove.epoch == document.recoveryEpoch {
            // The sidebar owns this exact rename. Re-read the surviving
            // binding on exit instead of applying an intermediate state.
            return
        }

        guard await applyObservedFileState(observation, to: document, model: model) else { return }
        if case .monitorFailed = notice {
            notice = .none
        }
    }

    private func applyObservedFileState(
        _ observation: DocumentFileObservation,
        to document: FileDocument,
        model: WorkspaceModel
    ) async -> Bool {
        switch observation {
        case let .available(snapshot):
            guard snapshot.revision.url.standardizedFileURL == boundURL else { return false }
            consumeDeferredMoveRead()
            if await recoverReturnedSourceIfNeeded(snapshot.revision.url, in: model) {
                return false
            }
            applyAvailable(snapshot, to: document, model: model)
            return true
        case let .moved(snapshot):
            await applyMove(snapshot, to: document, model: model)
            return true
        case let .missing(url):
            guard url.standardizedFileURL == boundURL else { return false }
            consumeDeferredMoveRead()
            applyUnavailable(.missingOrMoved, to: document, model: model)
            return true
        case let .unavailable(url, issue):
            guard url.standardizedFileURL == boundURL else { return false }
            consumeDeferredMoveRead()
            applyUnavailable(issue, to: document, model: model)
            return true
        }
    }

    func handleMonitorHealth(_ health: DocumentFileMonitorHealth, generation: UInt) {
        guard generation == lifecycleGeneration, !disposed else { return }
        switch health {
        case .healthy:
            if case .monitorFailed = notice {
                notice = .none
            }
        case .failed:
            notice = .monitorFailed("The file watcher stopped. Retry to resume monitoring.")
        }
    }

    /// Apply one completed Undo or Redo from this window. A transition in
    /// flight still owns its recovery data, so keep the ordinary dirty path
    /// until its own reconciliation can decide what was committed.
    func applyHistory(_ text: String, from source: ObjectIdentifier) {
        guard !disposed, let model, let tab = model.tabStore.activeTab,
              let editor = editorStore.existingSystem(for: tab.id.uuidString),
              ObjectIdentifier(editor) == source else { return }
        let document = tab.document
        let canReconcile = ownsActiveTab && boundEditor === editor
            && !model.saveRequiresWindow && !isComposing && pendingClose == nil
            && recoveryRetryAction == nil && pendingMove == nil && moveRollback == nil
            && unpublishedCleanMove == nil && sidebarMove == nil && !isPreparingObservedMove
            && awaitingMoveReadGeneration == nil && deferredMoveGeneration == nil
        let replacement = canReconcile ? document.replayingHistory(text: text) : document.edited(text: text)
        model.tabStore.updateActiveDocument { _ in replacement }
        if replacement.state == .clean {
            removeRecovery(for: replacement)
            coordinator?.scheduleSaveSession()
        }
    }

    func dispose() {
        guard !disposed else { return }
        disposed = true
        compositionRefresh = nil
        lifecycleGeneration &+= 1
        bindTask?.cancel()
        bindRetryTask?.cancel()
        baselineUpdateSequence &+= 1
        baselineUpdateTask?.cancel()
        baselineUpdateTask = nil
        noticeTask?.cancel()
        noticeTask = nil
        latestExternalSnapshot = nil
        pendingMove = nil
        moveRollback = nil
        unpublishedCleanMove = nil
        pendingClose = nil
        boundURL = nil
        bindTask = Task { [monitor] in await monitor.cancel() }
    }

    private func applyAvailable(_ snapshot: FileSnapshot, to document: FileDocument, model: WorkspaceModel) {
        let reconciliation = document.reconcilingExternalSnapshot(snapshot)
        let replacement = reconciliation.document
        // A late initial read can repeat the draft's exact baseline while
        // Save As owns the edit. Replacing the draft would invalidate that
        // request. Identical bytes in a new revision still count as a change.
        let repeatsBaseline = reconciliation.disposition == .metadataAdvanced &&
            document.state == .dirty && document.backingState == .available &&
            document.pendingExternalRevision == nil && document.lastKnownRevision == snapshot.revision &&
            model.isSaveAsReserved(for: document)
        guard reconciliation.disposition != .noChange, !repeatsBaseline else {
            retireResolvedDecision(for: document)
            return
        }
        let textChanged = !replacement.text.isExactlyEqual(to: document.text)
        if textChanged, deferReloadForComposition() {
            return
        }
        model.tabStore.updateActiveDocument { _ in replacement }
        updateMonitorRevision(from: replacement)

        retireResolvedDecision(for: replacement)
        switch reconciliation.disposition {
        case .reloaded, .localNowMatchesDisk:
            if textChanged {
                replaceEditorText(with: replacement.text)
                showTransient(.reloaded)
            }
            removeRecovery(for: replacement)
        case .conflicted, .conflictUpdated:
            latestExternalSnapshot = snapshot
            persistRecovery(for: replacement)
            noticeTask?.cancel()
            notice = .conflict
        case .conflictClearedToDirty, .metadataAdvanced, .noChange:
            if replacement.state == .clean {
                removeRecovery(for: replacement)
            }
        case .backingUnavailable:
            break
        }
        coordinator?.scheduleSaveSession()
    }

    func applyUnavailable(_ issue: FileBackingIssue, to document: FileDocument, model: WorkspaceModel) {
        let replacement = document.markingBackingUnavailable(issue)
        model.tabStore.updateActiveDocument { _ in replacement }
        latestExternalSnapshot = nil
        persistRecovery(for: replacement)
        noticeTask?.cancel()
        notice = .unavailable(issue)
        coordinator?.scheduleSaveSession()
    }

    /// New windows may precede recovery admission. Pin the first identity
    /// synchronously, before another selection can coalesce with its publication.
    func admitFirstTab(_ id: UUID?) {
        if !disposed, firstTab == nil {
            firstTab = id
        }
    }

    var ownsActiveTab: Bool {
        firstTab == model?.tabStore.activeTabID
    }

    var boundEditor: EditorTextSystem? {
        guard let editorIdentity = initialEditorIdentity ?? firstTab?.uuidString else { return nil }
        return editorStore.existingSystem(for: editorIdentity)
    }

    /// Save As through a recovery notice can publish outside the File menu.
    /// A tab switch must not retire this document's pending recovery work.
    func followPublishedDestination() {
        guard !disposed, let tab = model?.tabStore.activeTab, let url = tab.document.fileURL,
              url != boundURL, tab.id == firstTab, url.standardizedFileURL != boundURL else { return }
        synchronize(with: tab.document)
    }

    func replaceEditorText(with text: String) {
        guard let system = boundEditor else { return }
        system.replaceTextFromExternal(text, preserving: system.requestedOrVisiblePosition(), clearUndo: true)
    }
}

extension ExternalFileController {
    struct OperationContext: Sendable {
        let documentID: String
        let fileURL: URL?
        let generation: UInt
        let mutationGeneration: UInt
        let text: String
        let state: FileDocumentState
        let pendingRevision: FileRevision?
        let recoveryEpoch: UUID
        let lastKnownRevision: FileRevision?
        let backingState: FileBackingState
        let encoding: FileEncodingMetadata

        init(document: FileDocument, generation: UInt) {
            documentID = document.id
            fileURL = document.fileURL?.standardizedFileURL
            self.generation = generation
            mutationGeneration = document.mutationGeneration
            text = document.text
            state = document.state
            pendingRevision = document.pendingExternalRevision
            recoveryEpoch = document.recoveryEpoch
            lastKnownRevision = document.lastKnownRevision
            backingState = document.backingState
            encoding = document.encoding
        }
    }

    func isBindingCurrent(generation: UInt, url: URL) -> Bool {
        !disposed && lifecycleGeneration == generation && boundURL == url
    }

    private func activeDocumentMatchesBoundURL(_ document: FileDocument) -> Bool {
        document.fileURL?.standardizedFileURL == boundURL
    }

    func isCurrent(_ context: OperationContext, in model: WorkspaceModel) -> Bool {
        guard lifecycleGeneration == context.generation,
              let document = model.activeDocument
        else { return false }
        return document.id == context.documentID
            && document.fileURL?.standardizedFileURL == context.fileURL
            && document.mutationGeneration == context.mutationGeneration
            && document.text.isExactlyEqual(to: context.text)
            && document.state == context.state
            && document.pendingExternalRevision == context.pendingRevision
            && document.recoveryEpoch == context.recoveryEpoch
            && document.lastKnownRevision == context.lastKnownRevision
            && document.backingState == context.backingState
            && document.encoding == context.encoding
    }
}
