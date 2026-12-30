import Foundation

/// The existing session writer owns both structural changes and later
/// selections. An edit must never postpone a new window's first save.
struct SessionEditRefresh {
    // Preserve a first publication deadline across a stale capture or
    // a cleanup barrier. Only verified publication or an uncertain
    // competing handoff can retire that priority.
    // A timer may outlive its window, including when an explicit
    // writer defers it. Only a fresh structural request can drop
    // a window from that pending save.
    var requiredWindows: Set<UUID> = []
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
        // A close during Quit changes which windows may participate
        // even if that attempt fails and the next edit must retry.
        editRefresh.requiredWindows = Set(controllers.map(\.commandDocumentLifetime))
        guard !terminationSaveInProgress else { return }
        editRefresh.structuralChange = true
        armSessionSave()
    }

    /// A delayed observation may describe the generation an explicit
    /// save has already captured. Let the writer validate it as usual.
    func requestSessionRefresh(for controller: WindowController) {
        guard owns(controller), !terminationSaveInProgress else { return }
        editRefresh.requiredWindows.insert(controller.commandDocumentLifetime)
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

    /// Check after any launch restoration, immediately before capture.
    /// A cancelled timer no longer owns the scheduler's pending work.
    func canCaptureScheduledSession() -> Bool {
        guard !Task.isCancelled else { return false }
        let live = controllers.lazy.filter { !$0.isClosed }.map(\.commandDocumentLifetime)
        guard editRefresh.requiredWindows.isSubset(of: live) else {
            retireSessionRefresh()
            return false
        }
        return true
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

    /// Retire verified or obsolete work, including a pending write
    /// disallowed by an uncertain stdin handoff.
    func retireSessionRefresh() {
        editRefresh.requiredWindows.removeAll()
        editRefresh.structuralChange = false
        editRefresh.requested = false
        if editRefresh.waiting {
            saveTask?.cancel()
            saveTask = nil
            editRefresh.waiting = false
        }
    }
}
