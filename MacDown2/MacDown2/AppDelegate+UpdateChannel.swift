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
    private var opens: [Task<Void, Never>] = []
    private var start: (@MainActor () -> Void)?
    private var settled = false
    var quitPending = false {
        didSet { startWhenReady() }
    }

    func include(_ open: Task<Void, Never>) {
        if !settled {
            opens.append(open)
        }
    }

    @discardableResult
    func schedule(in coordinator: WindowCoordinator, start: @escaping @MainActor () -> Void)
        -> Task<Void, Never>? {
        guard !settled, self.start == nil else { return nil }
        self.start = start
        return Task { @MainActor in
            await coordinator.awaitLaunchRestore()
            for task in Array(coordinator.pendingNewDocumentTasks.values) {
                await task.value
            }
            // Finder can deliver further requests during the restore or a read.
            while let open = opens.popLast() {
                await open.value
            }
            settled = true
            startWhenReady()
        }
    }

    private func startWhenReady() {
        guard settled, !quitPending, let start else { return }
        self.start = nil
        start()
    }
}
