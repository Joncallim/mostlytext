import FileTree
import Foundation
import TextSearch

/// Window-local access, search and index lifetime for one folder (EPIC-22 §6.15).
extension WindowController {
    /// Only the current access directory's first ready snapshot unlocks Quick Open.
    /// A root change revokes the publication markers before its first await.
    var currentQuickOpenOrigin: QuickOpenOrigin? {
        let request = workspaceRootRequestGeneration
        guard !isClosed,
              workspaceTreeRootAppliedGeneration == request,
              lastWorkspaceIndexRefreshGeneration == request,
              let lexicalRoot = fileTreeModel.root,
              fileTreeModel.selectedRootIsCurrent,
              let accessRoot = fileTreeModel.rootAccessURL,
              lastWorkspaceIndexRefreshRoot == accessRoot
        else { return nil }
        return QuickOpenOrigin(generation: request, lexicalRoot: lexicalRoot, accessRoot: accessRoot)
    }

    /// Lets Replace in Folder (Slice 7c) ask the coordinator whether any
    /// window holds unsaved edits for a file it is about to rewrite.
    func installFolderSearchHooks() {
        folderSearchModel.hasUnsavedOpenDocument = { [weak coordinator] url in
            coordinator?.hasUnsavedOpenDocument(at: url) ?? false
        }
        folderSearchModel.fileWasRewritten = { [weak coordinator] rewrite in
            coordinator?.recentFileDocuments.noteWrite(rewrite)
        }
        fileTreeModel.onDidMutate = { [weak self] in
            Task { await self?.refreshWorkspaceIndex() }
        }
    }

    /// Activation can reuse a recent result or let the opening scan finish.
    /// Real changes always request a fresh snapshot, superseding older walks.
    func refreshWorkspaceIndex(minInterval: TimeInterval = 0) async {
        let request = workspaceRootRequestGeneration
        guard !isClosed, !Task.isCancelled, workspaceTreeRootAppliedGeneration == request,
              let root = fileTreeModel.rootAccessURL
        else { return }
        guard fileTreeModel.selectedRootIsCurrent else {
            invalidateWorkspaceIndex()
            return
        }
        if workspaceEventRoot != root {
            stopWorkspaceEvents()
            _ = startWorkspaceEvents(paths: [root.path], root: root, request: request)
        }
        if minInterval > 0, openingIndexTask != nil {
            return
        }
        if minInterval > 0, lastWorkspaceIndexRefreshGeneration == request,
           lastWorkspaceIndexRefreshRoot == root,
           let last = lastWorkspaceIndexRefresh, Date().timeIntervalSince(last) < minInterval {
            return
        }
        workspaceIndexBuildGeneration &+= 1
        let build = workspaceIndexBuildGeneration
        guard let indexState = await rebuildWorkspaceIndexWithMonitoring(root: root, request: request, build: build),
              ownsWorkspaceIndexBuild(root: root, request: request, build: build)
        else { return }
        folderSearchModel.indexState = indexState
        if case .ready = indexState {
            lastWorkspaceIndexRefresh = Date()
            lastWorkspaceIndexRefreshRoot = root
            lastWorkspaceIndexRefreshGeneration = request
        } else if case .building = indexState {
            return
        } else {
            // A failed walk drops the index snapshot. Do not let an older
            // success keep activation inside the throttle window and strand
            // the now-empty index until another forced refresh.
            lastWorkspaceIndexRefresh = nil
            lastWorkspaceIndexRefreshRoot = nil
            lastWorkspaceIndexRefreshGeneration = nil
        }
        if (pendingFolderSearchRootGeneration == request && pendingFolderSearchRoot == root)
            || folderSearchModel.root != root {
            folderSearchModel.setRoot(root, lexicalRoot: fileTreeModel.root)
            pendingFolderSearchRoot = nil
            pendingFolderSearchRootGeneration = nil
        } else {
            folderSearchModel.indexDidRefresh(root: root)
        }
        if let panel = coordinator?.quickOpen, panel.originController === self {
            panel.indexDidRefresh()
        }
    }

    /// A refresh can outlive the opening task. Retain every in-flight
    /// walk until its actor call returns so invalidation can stop it too.
    private func scanWorkspace(root: URL, request: UInt, build: UInt) async {
        let scan = Task { @MainActor [weak self, workspaceFileIndex] in
            guard !Task.isCancelled,
                  self?.ownsWorkspaceIndexBuild(root: root, request: request, build: build) == true else { return }
            await workspaceFileIndex.rebuild(root: root)
        }
        workspaceIndexScans[build] = scan
        defer { workspaceIndexScans[build] = nil }
        await withTaskCancellationHandler {
            await scan.value
        } onCancel: {
            scan.cancel()
        }
    }

    private func rebuildWorkspaceIndexWithMonitoring(root: URL, request: UInt, build: UInt) async
        -> WorkspaceFileIndex.State? {
        var monitoringRescans = 0
        while true {
            folderSearchModel.indexState = .building
            await scanWorkspace(root: root, request: request, build: build)
            guard ownsWorkspaceIndexBuild(root: root, request: request, build: build) else { return nil }
            // A cancelled request can return before starting a walk. Its old
            // snapshot can never establish freshness for the selected folder.
            guard !Task.isCancelled else {
                retireWorkspaceResults(keepingReview: true)
                return nil
            }
            let monitoring = await workspaceFileIndex.monitoringSnapshot()
            guard ownsWorkspaceIndexBuild(root: root, request: request, build: build) else { return nil }
            guard case .ready = monitoring.state else {
                if workspaceEventPaths != [root.path] {
                    stopWorkspaceEvents()
                    _ = startWorkspaceEvents(paths: [root.path], root: root, request: request)
                }
                return monitoring.state
            }
            let paths = [root.path] + monitoring.externalWatchPaths
            guard workspaceEventPaths != paths else { return monitoring.state }
            stopWorkspaceEvents()
            guard startWorkspaceEvents(paths: paths, root: root, request: request) else { return monitoring.state }
            // The target could change after the walk but before the expanded
            // stream starts. Keep old rows inert and scan once under the new
            // coverage before publishing an actionable result.
            retireWorkspaceResults(keepingReview: true)
            monitoringRescans += 1
            if monitoringRescans < 3 {
                continue
            }
            scheduleWorkspaceMonitoringRetry(root: root, request: request)
            return nil
        }
    }

    private func ownsWorkspaceIndexBuild(root: URL, request: UInt, build: UInt) -> Bool {
        guard !isClosed, workspaceRootRequestGeneration == request,
              workspaceIndexBuildGeneration == build, fileTreeModel.rootAccessURL == root else { return false }
        guard fileTreeModel.selectedRootIsCurrent else {
            invalidateWorkspaceIndex()
            return false
        }
        return true
    }

    /// Reserve a root request at the user's choice, before an unstructured
    /// task can start out of order. This also retires old search actions in
    /// the dispatch-to-task gap.
    @discardableResult
    func enqueueFileTreeRoot(_ url: URL?, accessURL: URL? = nil) -> Task<Void, Never> {
        let selection = SelectedFolder(url, accessURL: accessURL)
        let request = beginFileTreeRootRequest(selection)
        let association = model.folderAssociationRevision
        return Task { @MainActor [weak self] in
            guard let self, !isClosed,
                  workspaceRootRequestGeneration == request,
                  model.folderAssociationRevision == association,
                  model.folderURL?.standardizedFileURL == url?.standardizedFileURL
            else { return }
            await applyFileTreeRoot(selection, request: request) {
                self.model.folderAssociationRevision == association
            }
            if workspaceRootRequestGeneration == request, !isClosed,
               model.folderAssociationRevision == association, !selection.isCurrent {
                model.setFolderRoot(nil)
            }
        }
    }

    /// Publish the selected file before its new tab finishes indexing.
    /// Only a new controller has no earlier search snapshot to retire.
    func bindOpeningFolder(_ selection: SelectedFolder, whileCurrent: @escaping @MainActor () -> Bool) async -> UInt? {
        guard workspaceRootRequestGeneration == 0 else { return nil }
        let request = beginFileTreeRootRequest(selection)
        await applyFileTreeRoot(selection, request: request, deferIndex: true, shouldContinue: whileCurrent)
        guard currentOpeningFolder(request) else { return nil }
        return request
    }

    private func currentOpeningFolder(_ request: UInt) -> Bool {
        !isClosed && !Task.isCancelled && workspaceRootRequestGeneration == request &&
            workspaceTreeRootAppliedGeneration == request && workspaceRootSelection?.isCurrent == true &&
            fileTreeModel.selectedRootIsCurrent
    }

    func startOpeningIndex(for request: UInt) -> Bool {
        guard currentOpeningFolder(request) else { return false }
        guard pendingFolderSearchRootGeneration == request, let root = pendingFolderSearchRoot else { return true }
        let build = workspaceIndexBuildGeneration
        openingIndexTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if !Task.isCancelled {
                    openingIndexTask = nil
                }
            }
            guard !Task.isCancelled, ownsWorkspaceIndexBuild(root: root, request: request, build: build) else { return }
            await refreshWorkspaceIndex()
        }
        return true
    }

    func retireWorkspaceScans() {
        openingIndexTask?.cancel()
        openingIndexTask = nil
        for scan in workspaceIndexScans.values {
            scan.cancel()
        }
        workspaceIndexScans.removeAll()
    }

    /// Ordinary folder changes wait for the index of the actual access URL.
    /// Closing the folder clears its snapshot.
    func setFileTreeRoot(
        _ url: URL?, accessURL: URL? = nil, shouldContinue: (@MainActor () -> Bool)? = nil
    ) async {
        let selection = SelectedFolder(url, accessURL: accessURL)
        let request = beginFileTreeRootRequest(selection)
        await applyFileTreeRoot(selection, request: request, shouldContinue: shouldContinue)
    }

    private func beginFileTreeRootRequest(_ selection: SelectedFolder) -> UInt {
        retireWorkspaceScans()
        workspaceRootSelection = selection
        stopWorkspaceEvents()
        workspaceRootRequestGeneration &+= 1
        let request = workspaceRootRequestGeneration
        workspaceTreeRootAppliedGeneration = nil
        workspaceIndexBuildGeneration &+= 1
        lastWorkspaceIndexRefresh = nil
        lastWorkspaceIndexRefreshRoot = nil
        lastWorkspaceIndexRefreshGeneration = nil
        pendingFolderSearchRoot = nil
        pendingFolderSearchRootGeneration = nil
        // Revoke every prior search and replacement before suspending (#183 F19).
        // Even an identical lexical path creates a new access scope.
        coordinator?.closeQuickOpenIfOrigin(self)
        folderSearchModel.setRoot(nil)
        return request
    }

    private func abandonRootRequest(_ request: UInt) async {
        guard !isClosed, workspaceRootRequestGeneration == request else { return }
        invalidateWorkspaceIndex()
        workspaceTreeRootAppliedGeneration = nil
        pendingFolderSearchRoot = nil
        pendingFolderSearchRootGeneration = nil
        folderSearchModel.setRoot(nil)
        await fileTreeModel.setRoot(nil)
        guard !isClosed, workspaceRootRequestGeneration == request else { return }
        await workspaceFileIndex.clear()
        guard !isClosed, workspaceRootRequestGeneration == request else { return }
        // An abandoned request settles as empty. A later valid open can
        // adopt a folder without superseding a newer request in flight.
        workspaceTreeRootAppliedGeneration = request
    }

    private func applyFileTreeRoot(
        _ selection: SelectedFolder, request: UInt, deferIndex: Bool = false,
        shouldContinue: (@MainActor () -> Bool)? = nil
    ) async {
        func admitted() -> Bool {
            !isClosed && !Task.isCancelled && workspaceRootRequestGeneration == request
                && selection.isCurrent && (shouldContinue?() ?? true)
        }
        await beforeRootRebuild?()
        guard admitted() else { return await abandonRootRequest(request) }
        await fileTreeModel.setRoot(selection.root, accessURL: selection.access)
        guard admitted(), selection.root == nil || fileTreeModel.selectedRootIsCurrent
        else { return await abandonRootRequest(request) }
        workspaceTreeRootAppliedGeneration = request
        if let root = fileTreeModel.rootAccessURL {
            _ = startWorkspaceEvents(paths: [root.path], root: root, request: request)
        }
        // A panel opened during root binding must not act on the new directory.
        coordinator?.closeQuickOpenIfOrigin(self)
        guard let indexRoot = fileTreeModel.rootAccessURL else {
            await workspaceFileIndex.clear()
            guard !isClosed, workspaceRootRequestGeneration == request else { return }
            folderSearchModel.setRoot(nil)
            return
        }
        pendingFolderSearchRoot = indexRoot
        pendingFolderSearchRootGeneration = request
        if deferIndex {
            folderSearchModel.indexState = .building
            return
        }
        workspaceIndexBuildGeneration &+= 1
        let build = workspaceIndexBuildGeneration
        let result = await rebuildWorkspaceIndexWithMonitoring(root: indexRoot, request: request, build: build)
        guard admitted() else { return await abandonRootRequest(request) }
        guard let indexState = result, ownsWorkspaceIndexBuild(root: indexRoot, request: request, build: build)
        else { return }
        folderSearchModel.indexState = indexState
        if case .ready = indexState {
            lastWorkspaceIndexRefresh = Date()
            lastWorkspaceIndexRefreshRoot = indexRoot
            lastWorkspaceIndexRefreshGeneration = request
        } else if case .building = indexState {
            // The superseding same-root refresh will publish when ready.
            return
        }
        // Publishing the root can rerun a search. Its new snapshot must be available first.
        folderSearchModel.setRoot(indexRoot, lexicalRoot: fileTreeModel.root)
        pendingFolderSearchRoot = nil
        pendingFolderSearchRootGeneration = nil
    }

    func stopWorkspaceEvents() {
        workspaceEventDebounceTask?.cancel()
        workspaceEventDebounceTask = nil
        workspaceEventTask?.cancel()
        workspaceEventTask = nil
        workspaceEventSource?.cancel()
        workspaceEventSource = nil
        workspaceEventRoot = nil
        workspaceEventPaths = []
    }

    @discardableResult
    private func startWorkspaceEvents(paths: [String], root: URL, request: UInt) -> Bool {
        guard let source = try? makeWorkspaceEventSource(paths) else {
            // The key-window refresh remains a fallback when the OS cannot
            // establish the recursive stream for a selected folder.
            return false
        }
        workspaceEventSource = source
        workspaceEventRoot = root
        workspaceEventPaths = paths
        workspaceEventTask = Task { @MainActor [weak self] in
            for await event in source.events {
                guard !Task.isCancelled, let self else { return }
                observedWorkspaceEvent(event, root: root, request: request)
            }
        }
        return true
    }

    private func observedWorkspaceEvent(_ event: WorkspaceFileChange, root: URL, request: UInt) {
        guard !isClosed, workspaceRootRequestGeneration == request,
              fileTreeModel.rootAccessURL == root else { return }
        if event == .rootChanged || !fileTreeModel.selectedRootIsCurrent {
            invalidateWorkspaceIndex(keepingReview: fileTreeModel.selectedRootIsCurrent)
        }
        workspaceEventDebounceTask?.cancel()
        workspaceEventDebounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled, let self, !isClosed,
                  workspaceRootRequestGeneration == request,
                  fileTreeModel.rootAccessURL == root else { return }
            workspaceEventDebounceTask = nil
            await refreshWorkspaceIndex()
        }
    }

    private func scheduleWorkspaceMonitoringRetry(root: URL, request: UInt) {
        workspaceEventDebounceTask?.cancel()
        workspaceEventDebounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled, let self, !isClosed,
                  workspaceRootRequestGeneration == request,
                  fileTreeModel.rootAccessURL == root else { return }
            workspaceEventDebounceTask = nil
            await refreshWorkspaceIndex()
        }
    }

    /// The root stream and the tree scope can be lost independently. A
    /// suspended walk must not reattach either to a reused path. An event
    /// for an external target can leave the original selected root intact.
    func invalidateWorkspaceIndex(keepingReview: Bool = false) {
        retireWorkspaceScans()
        workspaceIndexBuildGeneration &+= 1
        stopWorkspaceEvents()
        retireWorkspaceResults(keepingReview: keepingReview)
    }

    private func retireWorkspaceResults(keepingReview: Bool) {
        lastWorkspaceIndexRefresh = nil
        lastWorkspaceIndexRefreshRoot = nil
        lastWorkspaceIndexRefreshGeneration = nil
        coordinator?.closeQuickOpenIfOrigin(self)
        folderSearchModel.rootAccessWasRevoked(keepingReview: keepingReview)
    }
}
