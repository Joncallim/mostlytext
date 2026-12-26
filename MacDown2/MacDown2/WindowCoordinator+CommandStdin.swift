import AppKit
import CommandBridge
import FileCore
import Foundation
import Workspace

/// Only this admission may include its hidden controller in a session.
/// Publishing and binding complete on the same main-actor turn.
@MainActor
struct StdinPublication {
    let controller: WindowController
    let admission: CommandOpeningAdmission
    let show: @MainActor () -> Void

    func canPublish(in coordinator: WindowCoordinator) -> Bool {
        admission.canContinue && !coordinator.terminationSaveInProgress && !controller.isClosed
            && coordinator.commandStdinStages.contains { $0 === controller }
    }

    func finish() -> Bool {
        guard admission.bind(.stdin, lifetime: controller.commandDocumentLifetime) else { return false }
        show()
        return true
    }
}

extension WindowCoordinator {
    /// Export protection and recovery callbacks must see hidden drafts too.
    /// Session writers use only their own explicitly admitted stage.
    var sessionControllers: [WindowController] {
        controllers + commandStdinStages
    }

    /// An already scheduled autosave may wake after a rejected pipe and
    /// start a fresh snapshot. Stop that timer if publication was uncertain
    /// and another session is now present. A refusal that changed nothing
    /// must still let the visible windows save. Later edits own new timers.
    func publishCommandSession(_ attempted: WorkspaceSession) -> Bool {
        let pending = saveTask
        let previous = pending != nil || editRefresh.requested ? sessionStore.inspectSession() : nil
        if sessionStore.saveSessionVerified(attempted) {
            return true
        }
        let current = sessionStore.inspectSession()
        if Self.sameSession(.readable(attempted), current) {
            return true
        }
        if let previous, !Self.sameSession(previous, current) {
            pending?.cancel()
            retireSessionRefresh()
        }
        return false
    }

    /// Include exact Unicode bytes as well as every tab lifetime.
    private static func sameSession(_ lhs: WorkspaceSessionAdmission, _ rhs: WorkspaceSessionAdmission) -> Bool {
        if case .absent = lhs, case .absent = rhs {
            return true
        }
        guard case let .readable(attempted) = lhs,
              case let .readable(observed) = rhs, observed == attempted else { return false }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard let expected = try? encoder.encode(attempted), let actual = try? encoder.encode(observed) else {
            return false
        }
        return expected == actual
    }

    func admitCommandStdin(_ bytes: Data, admission: CommandOpeningAdmission) async -> Bool {
        var succeeded = false
        await commandStdinAdmissions.run(key: "stdin") { [self] in
            succeeded = await performCommandStdinAdmission(bytes, admission: admission)
        }
        return succeeded
    }

    private func performCommandStdinAdmission(_ bytes: Data, admission: CommandOpeningAdmission) async -> Bool {
        guard admission.canContinue, !terminationSaveInProgress else { return false }
        let keyWindow = controllers.first(where: { $0.window === NSApp.keyWindow })?.window
        let document: FileCore.FileDocument
        do {
            document = try await CommandStdinDocumentFactory.prepare(bytes, recoveryBuffer: recoveryBuffer)
        } catch { return false }
        guard admission.canContinue, !terminationSaveInProgress else { return false }
        let model = makeWindowModel()
        model.tabStore.newTab(document: document)
        let controller = makeWindowController(model: model)
        let excludedFromWindowMenu = controller.window?.isExcludedFromWindowsMenu ?? false
        controller.window?.isExcludedFromWindowsMenu = true
        commandStdinStages.append(controller)
        // This invalidates an in-flight visible snapshot. If admission
        // fails without changing the session, let the existing writer
        // take one fresh snapshot. A waiting timer has not captured yet.
        // Publication or a competing file retires this request.
        if saveTask?.isCancelled == false, !editRefresh.waiting {
            editRefresh.requested = true
        }
        sessionPublicationOrder.invalidateCapturedSnapshots()
        defer {
            if commandStdinStages.contains(where: { $0 === controller }) {
                commandStdinStages.removeAll { $0 === controller }
                sessionPublicationOrder.invalidateCapturedSnapshots()
                controller.window?.close()
            }
        }
        let publication = StdinPublication(controller: controller, admission: admission) { [self] in
            commandStdinStages.removeAll { $0 === controller }
            controller.window?.isExcludedFromWindowsMenu = excludedFromWindowMenu
            addController(controller, addingAsTab: true, keyWindow: keyWindow, useAmbientWindow: false)
        }
        return await saveSessionResult(stdin: publication).persisted
    }
}
