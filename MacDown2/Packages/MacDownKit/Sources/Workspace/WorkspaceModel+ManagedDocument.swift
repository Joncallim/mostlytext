import FileCore
import Foundation

public extension WorkspaceModel {
    /// Production new-document path. It observes the durable recovery ledger
    /// before publishing the untitled lifetime, unlike the synchronous
    /// compatibility helper retained for pure state tests and previews.
    ///
    /// `encoding` seeds the new document's `FileEncodingMetadata` — the App
    /// target passes the Formats pane's preference here; every other caller
    /// (tests, the synchronous `newDocument()`) keeps today's UTF-8 default.
    @discardableResult
    func newManagedDocument(
        encoding: FileEncodingMetadata = .utf8Default,
        presentWindow: (@MainActor () -> Void)? = nil,
        shouldPublish: @escaping @MainActor () -> Bool = { true }
    ) async -> Bool {
        isCreatingDocument = true
        defer { isCreatingDocument = false }
        do {
            let buffer = tabStore.recoveryBuffer
            let document: FileDocument
            if let presentWindow {
                // Prepare this exact lifetime while AppKit lays out the tab.
                // Never block the main actor on the durable ledger.
                let request = Task.detached(priority: .userInitiated) {
                    try await FileDocument.create(encoding: encoding, recoveryBuffer: buffer)
                }
                presentWindow()
                document = try await request.value
            } else {
                document = try await FileDocument.create(encoding: encoding, recoveryBuffer: buffer)
            }
            await onManagedDocumentLifetimePrepared?()
            guard !Task.isCancelled, shouldPublish() else { return false }
            tabStore.newTab(document: document)
            lastError = nil
            return true
        } catch {
            lastError = .recoveryCleanupRequired(URL(fileURLWithPath: "Recovery"))
            return false
        }
    }
}
