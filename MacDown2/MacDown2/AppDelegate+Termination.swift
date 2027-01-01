import AppKit

extension AppDelegate {
    func applicationDidBecomeActive(_: Notification) {
        // A document can become key before AppKit publishes either
        // window on NSApp. Resolve the live target again on return.
        if normalLaunchReady {
            coordinator.updateKeyModel()
        }
        textFilterMenu.refresh()
    }

    func applicationWillTerminate(_: Notification) {
        commandServer?.stop()
        textFilterMenu.stop()
        themeCatalog?.cancel()
    }

    func applicationShouldTerminate(_: NSApplication) -> NSApplication.TerminateReply {
        guard normalLaunchReady else {
            return startup.canQuitWithoutSession ? .terminateNow : .terminateCancel
        }
        updateLaunchOrder.quitPending = true
        coordinator.commandReceiver?.suspendAdmission()
        Task { @MainActor in
            let result = await coordinator.saveSessionForTermination()
            let terminate = coordinator.handleTerminationSessionResult(result)
            if terminate {
                await finishCommandRequestsForTermination()
                await themeCatalog.shutdown()
            } else {
                coordinator.commandReceiver?.resumeAdmission()
                updateLaunchOrder.quitPending = false
            }
            NSApp.reply(toApplicationShouldTerminate: terminate)
        }
        return .terminateLater
    }
}
