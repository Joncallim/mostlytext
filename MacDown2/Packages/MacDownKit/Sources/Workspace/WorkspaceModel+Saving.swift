import FileCore
import Foundation

@MainActor
public extension WorkspaceModel {
    /// Result of a Save attempt that is forbidden from presenting a
    /// destination picker. The command palette uses this so its explicit
    /// origin remains authoritative even if the document becomes untitled
    /// or its backing disappears immediately before the save starts.
    enum NonPromptingSaveResult: Sendable, Equatable {
        case handled
        case requiresDestination
    }

    enum SaveDestinationPolicy {
        case promptIfNeeded
        case reportRequirement
    }

    /// Saves the active document. Untitled documents prompt for a location.
    func save() async {
        _ = await save(isRetry: false, destinationPolicy: .promptIfNeeded)
    }

    /// Saves without ever invoking this model's ambient file-panel provider.
    /// Returns `.requiresDestination` when the active document has no usable
    /// backing destination; the caller can then present its own explicitly
    /// scoped Save As UI. The policy is threaded through the metadata-conflict
    /// retry too, so no later re-check can silently fall back to an ambient
    /// panel after the caller chose the non-prompting route.
    func saveWithoutDestinationPrompt() async -> NonPromptingSaveResult {
        await save(isRetry: false, destinationPolicy: .reportRequirement)
    }

    /// Saves the active document to its own file in a different encoding
    /// ("Save with Encoding"). The document's encoding metadata changes only
    /// once the write succeeds: text the encoding cannot hold fails with
    /// `.textNotRepresentable` and leaves both the file and the document as
    /// they were. Never prompts; a document without a usable backing file
    /// reports `.requiresDestination`.
    func saveWithoutDestinationPrompt(encoding: FileEncodingMetadata) async -> NonPromptingSaveResult {
        await save(isRetry: false, destinationPolicy: .reportRequirement, encodingOverride: encoding)
    }

    /// Clears a surfaced error the user has read and chosen to ignore.
    func dismissLastError() {
        lastError = nil
    }

    /// Advisory snapshot of whether a Save *right now* needs a destination.
    /// Useful for validation/tests, but not an atomic routing boundary: a
    /// backing file can disappear immediately after this property is read.
    /// Callers that must guarantee they never prompt ambiently should use
    /// `saveWithoutDestinationPrompt()` instead.
    var requiresDestinationToSave: Bool {
        guard let document = tabStore.activeDocument else { return false }
        return document.fileURL == nil || isBackingUnavailable(document)
    }

    /// - Parameters:
    ///   - isRetry: `true` for the single automatic retry
    ///     `reconcileSaveConflict` makes after a metadata-only external change.
    ///   - destinationPolicy: whether a missing/unavailable destination may
    ///     invoke the model's ambient Save As panel or must be reported back to
    ///     an explicit-origin caller instead.
    func save(
        isRetry: Bool,
        destinationPolicy: SaveDestinationPolicy,
        encodingOverride: FileEncodingMetadata? = nil,
        target: FileDocument? = nil
    ) async -> NonPromptingSaveResult {
        await saveAttempt(
            isRetry: isRetry,
            destinationPolicy: destinationPolicy,
            encodingOverride: encodingOverride,
            target: target,
            continuingOperation: nil
        )
    }

    internal func saveAttempt(
        isRetry: Bool,
        destinationPolicy: SaveDestinationPolicy,
        encodingOverride: FileEncodingMetadata?,
        target: FileDocument?,
        continuingOperation: LogicalSaveOperationID?
    ) async -> NonPromptingSaveResult {
        guard let document = target ?? tabStore.activeDocument else {
            lastError = .noActiveDocument
            return .handled
        }
        if document.state == .conflict {
            lastError = .unresolvedExternalConflict
            return .handled
        }
        if document.fileURL == nil || isBackingUnavailable(document) {
            return await handleMissingSaveDestination(destinationPolicy, continuingOperation: continuingOperation)
        }
        guard inFlightSaveAsByDocumentID[document.id] == nil else { return .handled }

        noteSaveSnapshot(of: document)
        let context = beginSave(for: document)
        let operation = continuingOperation ?? beginSavingIndicator(for: document)
        if continuingOperation != nil {
            includeSavingLifetime(document, in: operation)
        }
        defer {
            if continuingOperation == nil {
                endSavingIndicator(operation)
            }
        }
        do {
            let result = try await documentWriter.save(document, encodingOverride: encodingOverride)
            noteRewrite(from: result.expectedRevision, to: result.document.lastKnownRevision)
            await applySuccessfulSave(
                result.document,
                originatingFrom: document,
                sourceRevision: result.sourceRevision,
                expectedRevision: result.expectedRevision,
                context: context
            )
            await documentWriter.acknowledge(result)
        } catch FileStoreError.fileChangedDuringRead {
            return await reconcileSaveConflict(
                for: document,
                context: context,
                retry: SaveConflictRetry(
                    isRetry: isRetry,
                    destinationPolicy: destinationPolicy,
                    encodingOverride: encodingOverride,
                    operation: operation
                )
            )
        } catch {
            guard shouldSurfaceSaveFailure(for: document, context: context, error: error) else { return .handled }
            lastError = saveFailure(error, for: document, request: .save(encoding: encodingOverride))
        }
        return .handled
    }

    private func handleMissingSaveDestination(
        _ policy: SaveDestinationPolicy,
        continuingOperation: LogicalSaveOperationID?
    ) async -> NonPromptingSaveResult {
        // A retry that lost its destination is no longer writing. Save As
        // starts a separate operation only after the user accepts a location.
        if let continuingOperation {
            endSavingIndicator(continuingOperation)
        }
        if policy == .promptIfNeeded {
            await saveAs()
            return .handled
        }
        return .requiresDestination
    }

    internal func saveInternalForClose() async {
        guard tabStore.activeDocument != nil else { return }
        await save()
    }

    internal func publishSaveAs(
        _ document: FileDocument,
        to url: URL,
        destinationBaseline: DestinationBaseline?,
        admission: SaveAsAdmission
    ) async {
        let context = beginSave(for: document)
        inFlightSaveAsByDocumentID[document.id] = context.generation
        let operation = beginSavingIndicator(for: document)
        defer {
            endSavingIndicator(operation)
            if inFlightSaveAsByDocumentID[document.id] == context.generation {
                inFlightSaveAsByDocumentID[document.id] = nil
            }
        }
        do {
            let saved = try await documentWriter.saveAs(document, to: url, destinationBaseline: destinationBaseline)
            if let prior = destinationBaseline?.priorRevision {
                noteRewrite(from: prior, to: saved.lastKnownRevision)
            }
            await applySaveAs(saved, from: document, context: context, progress: (operation, admission))
        } catch {
            guard shouldSurfaceSaveFailure(for: document, context: context, error: error) else { return }
            lastError = saveFailure(error, for: document, request: .saveAs)
        }
    }

    private func applySaveAs(
        _ saved: FileDocument,
        from document: FileDocument,
        context: SaveContext,
        progress: (operation: LogicalSaveOperationID, admission: SaveAsAdmission)
    ) async {
        guard let replacement = saveAsReplacement(saved: saved, source: document, context: context) else { return }
        let oldID = document.id
        guard await finalizeSaveAsRecovery(replacement, source: document, context: context) else { return }
        guard let finalReplacement = await prepareSaveAsDestination(
            saved,
            source: document,
            initialReplacement: replacement,
            context: context,
            progress: progress
        ) else { return }
        // A first edit can install a redirect while the session is
        // being written even when the adopted file started clean.
        await onSaveAsDestinationSessionPublished?(document, finalReplacement)
        let acknowledged = await document.recoveryBuffer.acknowledgeMigration(
            from: document.id,
            sourceEpoch: document.recoveryEpoch,
            to: finalReplacement.id,
            destinationEpoch: finalReplacement.recoveryEpoch
        )
        guard acknowledged.isAbsent else {
            enqueueSaveAsRetry(
                .acknowledgeMigration(source: document, destination: finalReplacement),
                source: document,
                replacement: finalReplacement,
                context: context,
                phase: .retireSource
            )
            lastError = recoveryCleanupError(acknowledged)
            return
        }
        guard await retireFormerSaveAsSource(document, replacing: finalReplacement) else { return }
        latestSaveGenerationByDocumentID.removeValue(forKey: oldID)
        await documentWriter.retire(document)
        if pendingRecoveryCleanupActions.isEmpty {
            clearLastError(ifUnchangedSince: context.errorRevision)
        }
    }

    private func prepareSaveAsDestination(
        _ saved: FileDocument,
        source document: FileDocument,
        initialReplacement replacement: FileDocument,
        context: SaveContext,
        progress: (operation: LogicalSaveOperationID, admission: SaveAsAdmission)
    ) async -> FileDocument? {
        await onSaveAsRecoveryFinalized?()
        var finalReplacement = replacement
        // Edits can arrive during every recovery write, including the second.
        // Only repeat recovery. Adopt the exact persisted revision without
        // another suspension between the last comparison and the tab update.
        while true {
            guard ownsSaveAs(progress.admission, for: document),
                  let live = saveAsReplacement(saved: saved, source: document, context: context) else { return nil }
            if sameSaveAsSnapshot(live, finalReplacement) {
                break
            }
            guard await persistDestinationDraft(live, from: document) else {
                guard isLatestSave(context), documentLifetimeIsOpen(with: document) else { return nil }
                enqueueSaveAsRetry(
                    .persist(for: live), source: document, replacement: live,
                    context: context, phase: .publishDestination
                )
                lastError = .recoveryCleanupRequired(nil)
                return nil
            }
            finalReplacement = live
            onSaveAsDraftPersisted?()
        }
        guard let tabID = owningTabID(of: document) else { return nil }
        guard includeSaveAsLifetime(finalReplacement, in: progress.admission) else { return nil }
        includeSavingLifetime(finalReplacement, in: progress.operation)
        tabStore.updateDocument(inTab: tabID) { _ in finalReplacement }
        guard await publishSaveAsSession() else {
            enqueueSaveAsRetry(
                .publishSession(for: finalReplacement),
                source: document,
                replacement: finalReplacement,
                context: context,
                phase: .publishDestination
            )
            lastError = .recoveryCleanupRequired(nil)
            return nil
        }
        return finalReplacement
    }

    private func applySuccessfulSave(
        _ saved: FileDocument,
        originatingFrom document: FileDocument,
        sourceRevision: FileRevision?,
        expectedRevision: FileRevision?,
        context: SaveContext
    ) async {
        // Apply to the tab that OWNS this document lifetime, active or not: a save that completes after the user
        // switched tabs must still update its own tab's baseline, or the next save of that tab fails its conditional
        // write against the stale baseline and is misreported as an external-change conflict.
        guard let owner = tabStore.tabs.first(where: { isSameDocumentLifetime($0.document, document) }) else { return }
        let tabID = owner.id
        let current = owner.document
        if isCurrent(document, inTab: tabID), isLatestSave(context) {
            tabStore.updateDocument(inTab: tabID) { _ in saved }
            await retireRecoveryAfterCleanSave(saved, context: context)
            return
        }
        guard current.state != .conflict,
              currentReferencesAcceptedSaveInput(
                  current.lastKnownRevision,
                  sourceRevision: sourceRevision,
                  expectedRevision: expectedRevision
              )
        else { return }
        if current.text.isExactlyEqual(to: saved.text), isLatestSave(context) {
            // Undo can return to the submitted bytes with a newer recovery
            // version. Retire the live version and keep the next edit writable.
            let replacement = current.rebindingSavedDestination(from: saved)
            tabStore.updateDocument(inTab: tabID) { _ in replacement }
            await retireRecoveryAfterCleanSave(replacement, context: context)
            return
        }
        let merged = current.adoptingSavedBaseline(from: saved)
        tabStore.updateDocument(inTab: tabID) { _ in merged }
        guard await merged.persistRecovery() else {
            // A close retry can have moved these edits to a successor
            // while the old, fenced lifetime refused the write.
            guard documentLifetimeIsOpen(with: merged) else { return }
            registerPendingRecovery(.persist(for: merged))
            lastError = .recoveryCleanupRequired(nil)
            return
        }
        if isLatestSave(context) {
            clearLastError(ifUnchangedSince: context.errorRevision)
        }
    }

    /// Removes the recovery entry of a document that was just saved clean, registering a retry if removal fails.
    private func retireRecoveryAfterCleanSave(_ saved: FileDocument, context: SaveContext) async {
        let cleanup = await saved.recoveryBuffer.removeWithOutcome(
            for: saved.id,
            version: saved.mutationGeneration,
            epoch: saved.recoveryEpoch
        )
        if !cleanup.isAbsent {
            registerPendingRecovery(.remove(for: saved))
        }
        publishCleanupResult(cleanup, since: context.errorRevision)
    }

    /// A metadata retry can belong to a tab that is no longer active.
    /// Save As also needs this before it starts reading the destination baseline.
    internal func noteSaveSnapshot(of document: FileDocument) {
        if let id = owningTabID(of: document) {
            onSaveSnapshot?(id)
        }
    }

    private func beginSave(for document: FileDocument) -> SaveContext {
        nextSaveGeneration &+= 1
        let context = SaveContext(documentID: document.id, generation: nextSaveGeneration, errorRevision: errorRevision)
        latestSaveGenerationByDocumentID[document.id] = context.generation
        return context
    }
}
