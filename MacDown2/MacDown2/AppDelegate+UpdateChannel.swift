extension AppDelegate {
    func startUpdateChannelIfPermitted() {
        guard !Self.launchArguments.contains("-UITesting"), !SingleTestInstanceGuard.isRunningUnderXCTest else {
            return
        }
        updateChannel.startIfConfigured()
    }
}

/// Every task that can order a document window during launch must settle
/// before Sparkle presents its one-time choice. Never delay document work.
@MainActor
final class UpdateLaunchOrder {
    private var pending = 0
    private var start: (@MainActor () -> Void)?
    private var started = false
    var quitPending = false {
        didSet { startWhenReady() }
    }

    /// Finder can deliver further requests during restoration or even
    /// while the user is deciding whether to cancel Quit.
    @discardableResult
    func include(_ open: Task<Void, Never>) -> Task<Void, Never> {
        guard !started else { return open }
        pending += 1
        return Task { @MainActor in
            await open.value
            pending -= 1
            startWhenReady()
        }
    }

    @discardableResult
    func schedule(in coordinator: WindowCoordinator, start: @escaping @MainActor () -> Void)
        -> Task<Void, Never>? {
        guard !started, self.start == nil else { return nil }
        self.start = start
        return include(Task { @MainActor in
            await coordinator.awaitLaunchRestore()
            for task in Array(coordinator.pendingNewDocumentTasks.values) {
                await task.value
            }
        })
    }

    private func startWhenReady() {
        guard pending == 0, !quitPending, let start else { return }
        started = true
        self.start = nil
        start()
    }
}
