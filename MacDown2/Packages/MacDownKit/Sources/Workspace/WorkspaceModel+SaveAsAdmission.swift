import FileCore
import Foundation

public extension WorkspaceModel {
    /// Callers that already own a particular window present a sheet there
    /// and pass its captured destination and original document directly.
    func saveAs() async {
        guard let document = tabStore.activeDocument else {
            lastError = .noActiveDocument
            return
        }
        guard let admission = reserveSaveAs(for: document) else { return }
        defer { finishSaveAs(admission) }
        guard await prepareSaveAsPicker(for: document, admission: admission) else { return }
        guard let choice = await panel.chooseSaveDestination(
            defaultName: Self.defaultSaveAsName(for: document),
            format: document.format
        )
        else { return }
        await saveAs(to: choice, expecting: document, admission: admission)
    }

    /// Saves `expected` — the document the caller began Save As *for*,
    /// captured before it presented its panel — to an already-chosen
    /// `url`. The caller owns the panel and its originating window; Workspace
    /// receives only the chosen URL and the expected document.
    /// The active document can be replaced or switched under the panel.
    /// Check its captured lifetime before writing to the chosen destination.
    func saveAs(to url: URL, expecting expected: FileDocument, admission existing: SaveAsAdmission? = nil) async {
        await saveAs(to: SaveAsDestination.capture(url), expecting: expected, admission: existing)
    }

    func saveAs(
        to choice: Result<SaveAsDestination, FileStoreError>,
        expecting expected: FileDocument,
        admission existing: SaveAsAdmission? = nil
    ) async {
        guard isCurrent(expected) else { return }
        let ownsAdmission = existing == nil
        guard let admission = existing ?? reserveSaveAs(for: expected) else { return }
        defer {
            if ownsAdmission {
                finishSaveAs(admission)
            }
        }
        guard ownsSaveAs(admission, for: expected) else { return }
        do {
            let destination = try choice.get()
            let url = destination.url
            guard await finishPriorPublication(for: expected),
                  isAdmittedSaveAsCurrent(admission, for: expected) else { return }
            guard isOpenInAnotherWindow?(url) != true else {
                lastError = .destinationOpenInAnotherWindow(name: url.lastPathComponent)
                return
            }
            let release = try beginSaveAsDestination?(url)
            defer { release?() }
            noteSaveSnapshot(of: expected)
            let baseline = try await Task.detached(priority: .userInitiated) {
                try destination.baseline(for: expected)
            }.value
            guard documentLifetimeIsOpen(with: expected), ownsSaveAs(admission, for: expected) else { return }
            await publishSaveAs(expected, to: url, destinationBaseline: baseline, admission: admission)
        } catch {
            guard ownsSaveAs(admission, for: expected), documentLifetimeIsOpen(with: expected) else { return }
            lastError = saveFailure(error, for: expected, request: .saveAs)
        }
    }

    /// Default filename for `saveAs()` and for callers presenting their own panel.
    static func defaultSaveAsName(for document: FileDocument) -> String {
        let stem = String(localized: "Untitled", bundle: .module)
        return document.fileURL?.lastPathComponent ?? "\(stem).\(document.format.extensions.first ?? "md")"
    }

    /// A retained tab must publish its renewed identity before starting
    /// another handoff. Keep Retry visible on refusal and never ask for a
    /// destination the workspace already knows it cannot use.
    func prepareSaveAsPicker(for document: FileDocument, admission: SaveAsAdmission) async -> Bool {
        guard isAdmittedSaveAsCurrent(admission, for: document) else { return false }
        if awaitsCloseRenewal(document) {
            await retryRecoveryCleanup()
        }
        return isAdmittedSaveAsCurrent(admission, for: document) && !awaitsCloseRenewal(document)
    }

    /// Opaque admission for one document's Save As panel and publication.
    /// The app reserves this synchronously at command dispatch, before it
    /// starts any async work that could admit a second panel.
    struct SaveAsAdmission: Sendable {
        fileprivate let lifetime: SavingDocumentLifetime
        fileprivate let id: UUID
    }

    func reserveSaveAs(for document: FileDocument) -> SaveAsAdmission? {
        guard isCurrent(document) else { return nil }
        let lifetime = SavingDocumentLifetime(document)
        guard saveAsAdmissions[lifetime] == nil else { return nil }
        let admission = SaveAsAdmission(lifetime: lifetime, id: UUID())
        saveAsAdmissions[lifetime] = admission.id
        return admission
    }

    func finishSaveAs(_ admission: SaveAsAdmission) {
        guard saveAsAdmissions[admission.lifetime] == admission.id else { return }
        saveAsAdmissions = saveAsAdmissions.filter { $0.value != admission.id }
    }

    /// A queued file observation may concern the document with an open
    /// sheet. This lookup cannot authorize a write or replace the token.
    func isSaveAsReserved(for document: FileDocument) -> Bool {
        saveAsAdmissions[SavingDocumentLifetime(document)] != nil && isCurrent(document)
    }

    func isAdmittedSaveAsCurrent(_ admission: SaveAsAdmission, for document: FileDocument) -> Bool {
        ownsSaveAs(admission, for: document) && isCurrent(document)
    }
}

extension WorkspaceModel {
    func includeSaveAsLifetime(_ document: FileDocument, in admission: SaveAsAdmission) -> Bool {
        guard saveAsAdmissions[admission.lifetime] == admission.id else { return false }
        let lifetime = SavingDocumentLifetime(document)
        guard saveAsAdmissions[lifetime] == nil || saveAsAdmissions[lifetime] == admission.id else { return false }
        saveAsAdmissions[lifetime] = admission.id
        return true
    }

    func ownsSaveAs(_ admission: SaveAsAdmission, for document: FileDocument) -> Bool {
        let lifetime = SavingDocumentLifetime(document)
        return admission.lifetime == lifetime && saveAsAdmissions[lifetime] == admission.id
    }
}
