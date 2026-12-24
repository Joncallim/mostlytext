import Foundation

/// The existing session writer owns both structural changes and later
/// selections. An edit must never postpone a new window's first save.
struct SessionEditRefresh {
    // Preserve a first publication deadline across a stale capture or
    // a cleanup barrier. Only verified publication or an uncertain
    // competing handoff can retire that priority.
    var structuralChange = false
    var requested = false
    // A waiting timer can yield to an explicit publication. Once it
    // starts capturing, it must finish validation or be cancelled.
    var waiting = false
    var explicitWriters = 0
}

extension WindowCoordinator {
    private func owns(_ controller: WindowController) -> Bool {
        !controller.isClosed && controllers.contains { $0 === controller }
    }

    /// Hidden windows must not schedule writes before admission.
    func scheduleSaveSession(for controller: WindowController) {
        guard owns(controller) else { return }
        scheduleSaveSession()
    }

    /// A structural change invalidates older captures immediately.
    func scheduleSaveSession() {
        sessionPublicationOrder.invalidateCapturedSnapshots()
        saveTask?.cancel()
        guard !terminationSaveInProgress else { return }
        editRefresh.structuralChange = true
        armSessionSave()
    }

    /// A delayed observation may describe the generation an explicit
    /// save has already captured. Let the writer validate it as usual.
    func requestSessionRefresh(for controller: WindowController) {
        guard owns(controller), !terminationSaveInProgress else { return }
        editRefresh.requested = true
        resumeSessionRefresh(restartDelay: true)
    }

    func resumeSessionRefresh(restartDelay: Bool = false) {
        guard editRefresh.requested, !terminationSaveInProgress, editRefresh.explicitWriters == 0 else { return }
        if let task = saveTask, !task.isCancelled {
            // Leave structural deadlines and in-flight writes alone.
            guard restartDelay, editRefresh.waiting, !editRefresh.structuralChange else { return }
            task.cancel()
            saveTask = nil
            editRefresh.waiting = false
        }
        guard !controllers.contains(where: \.model.hasPendingRecoveryCleanup) else { return }
        armSessionSave()
    }

    private func armSessionSave() {
        editRefresh.waiting = true
        saveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard let self, !Task.isCancelled else { return }
            editRefresh.waiting = false
            // Neither type of deadline can take either explicit
            // attempt. A verified save satisfies both kinds of work.
            if editRefresh.explicitWriters > 0 {
                editRefresh.requested = true
                saveTask = nil
                return
            }
            // A new request during recovery needs one later snapshot if
            // this one is rejected. Recovery failures must not start a loop.
            editRefresh.requested = false
            let result = await saveSessionResult(isAutosave: true)
            guard !Task.isCancelled else { return }
            saveTask = nil
            // Even a single paste in a newly opened draft may have
            // been blocked by cleanup in another window.
            if case .pendingRecoveryCleanup = result {
                editRefresh.requested = true
            }
            resumeSessionRefresh()
        }
    }

    /// Called synchronously with a verified publication, or when an
    /// uncertain stdin handoff disallows any older pending write.
    func retireSessionRefresh() {
        editRefresh.structuralChange = false
        editRefresh.requested = false
        if editRefresh.waiting {
            saveTask?.cancel()
            saveTask = nil
            editRefresh.waiting = false
        }
    }
}
