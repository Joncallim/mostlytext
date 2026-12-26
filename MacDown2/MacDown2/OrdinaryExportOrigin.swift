import AppKit
import ExportService
import FileCore
import Foundation

/// The document command target is chosen before an asynchronous export panel
/// can change window focus. Only the document value is refreshed after the
/// panel; its original window and logical lifetime cannot be replaced.
@MainActor
final class OrdinaryExportOrigin {
    private weak var controller: WindowController?
    private weak var window: NSWindow?
    private let tabID: UUID
    private let documentID: String
    private let recoveryEpoch: UUID
    let publicationLease: ExportLifetimeLease
    private enum Parent {
        case pending, observing
        case observed(ExportResourceAccess.SourceDirectory?)
    }

    private var parent: Parent = .pending
    let operationID = UUID()
    let initialDocument: FileDocument

    private init(controller: WindowController, window: NSWindow, tabID: UUID, document: FileDocument) {
        self.controller = controller
        self.window = window
        self.tabID = tabID
        documentID = document.id
        recoveryEpoch = document.recoveryEpoch
        initialDocument = document
        publicationLease = controller.makeExportLifetimeLease(ordinary: true)
    }

    static func capture(controller: WindowController) -> OrdinaryExportOrigin? {
        guard !controller.isClosed, let window = controller.window,
              let tabID = controller.model.tabStore.activeTabID,
              let document = controller.model.activeDocument,
              document.format.id == "markdown"
        else { return nil }
        return OrdinaryExportOrigin(controller: controller, window: window, tabID: tabID, document: document)
    }

    /// Bind the command's folder before a sheet can remain open across a
    /// replacement. Resolving a directory on a remote volume can block.
    func prepareForPanel(
        observe: @Sendable (URL?) -> ExportResourceAccess.SourceDirectory? = { .init(observingParentOf: $0) }
    ) async throws {
        guard case .pending = parent else { throw CancellationError() }
        try Task.checkCancellation()
        let document = try documentAfterPanel()
        parent = .observing
        let directory = await Self.observeParent(of: document.fileURL, using: observe)
        try Task.checkCancellation()
        _ = try documentAfterPanel()
        parent = .observed(directory)
    }

    @concurrent
    private nonisolated static func observeParent(
        of file: URL?, using observe: @Sendable (URL?) -> ExportResourceAccess.SourceDirectory?
    ) async -> ExportResourceAccess.SourceDirectory? {
        observe(file)
    }

    func observedDirectory() throws -> ExportResourceAccess.SourceDirectory? {
        guard case let .observed(directory) = parent else { throw CancellationError() }
        return directory
    }

    var presentableWindow: NSWindow? {
        guard let controller, !controller.isClosed, let window,
              controller.window === window
        else { return nil }
        return window
    }

    func canRevealOutput(isCancelled: Bool) -> Bool {
        !isCancelled && presentableWindow != nil
    }

    /// Until the actual resource directory is held, a Save As or scope
    /// change must revoke the ordinary export just like a window close.
    func didFreezeInputs(_ snapshot: OrdinaryExportSnapshot) throws {
        _ = try documentAfterPanel()
        guard let controller, snapshot.documentID == documentID,
              snapshot.recoveryEpoch == recoveryEpoch else { throw CancellationError() }
        controller.freezeOrdinaryExportLease(publicationLease, tabID: tabID)
    }

    func documentAfterPanel() throws -> FileDocument {
        try publicationLease.checkActive()
        guard let controller, presentableWindow != nil,
              controller.model.tabStore.activeTabID == tabID,
              let document = controller.model.activeDocument,
              document.id == documentID,
              document.recoveryEpoch == recoveryEpoch,
              document.format.id == "markdown"
        else { throw CancellationError() }
        return document
    }
}

/// A sheet close or task cancellation must release its awaiting command once,
/// even if AppKit also delivers the normal panel completion callback.
@MainActor
final class OrdinaryExportPanelSession {
    let panel: NSSavePanel
    typealias Reply = Result<ExportCoordinator.AcceptedExport, Error>
    private var continuation: CheckedContinuation<Reply?, Never>?
    private var finished = false

    init(panel: NSSavePanel) {
        self.panel = panel
    }

    func install(_ continuation: CheckedContinuation<Reply?, Never>) -> Bool {
        guard !finished else {
            continuation.resume(returning: nil)
            return false
        }
        self.continuation = continuation
        return true
    }

    /// A cancelled sheet can still deliver its completion. Only the winning
    /// callback may acquire and register the approved filesystem identity.
    func finish(_ reply: @autoclosure () -> Reply?) {
        guard !finished, let waiting = continuation else { return }
        finished = true
        continuation = nil
        waiting.resume(returning: reply())
    }

    func cancel() {
        guard !finished else { return }
        finished = true
        let waiting = continuation
        continuation = nil
        waiting?.resume(returning: nil)
        panel.cancel(nil)
    }

    nonisolated func requestCancel() {
        Task { @MainActor in self.cancel() }
    }
}

@MainActor
protocol OrdinaryExportAlertWindow: AnyObject {
    var window: NSWindow { get }
}

extension NSAlert: OrdinaryExportAlertWindow {}

@MainActor
final class OrdinaryExportAlertSession {
    private let alert: any OrdinaryExportAlertWindow
    private weak var window: NSWindow?
    private var continuation: CheckedContinuation<Void, Never>?
    private var finished = false

    init(alert: any OrdinaryExportAlertWindow, window: NSWindow) {
        self.alert = alert
        self.window = window
    }

    func observeOriginClose() -> NSObjectProtocol {
        NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: window, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.cancel() }
        }
    }

    func install(_ continuation: CheckedContinuation<Void, Never>) -> Bool {
        guard !finished else {
            continuation.resume()
            return false
        }
        self.continuation = continuation
        return true
    }

    func finish() {
        guard !finished else { return }
        finished = true
        let waiting = continuation
        continuation = nil
        waiting?.resume()
    }

    func cancel() {
        finish()
        if let window, alert.window.sheetParent === window {
            window.endSheet(alert.window)
        }
    }

    nonisolated func requestCancel() {
        Task { @MainActor in self.cancel() }
    }
}
