import Foundation
import LocalResourceAccess
import Themes

extension ThemeCatalogModel {
    /// Capture the user's selection in the button or file-picker callback.
    /// A later menu choice must win even if the task has not started yet.
    private func startInstallation(
        _ operation: @escaping @MainActor (ThemeCatalogStore, UUID, UUID) async -> Void
    ) {
        guard canManage, let store else { return }
        isBusy = true
        problem = nil
        let token = generation
        let selection = controller.selectionGeneration
        confirmationTask = Task { [self] in
            defer { finishMutation() }
            guard generation == token, !Task.isCancelled else { return }
            await operation(store, token, selection)
        }
    }

    func importTheme(from url: URL) {
        startInstallation { [self] store, token, selectionAtStart in
            let accessing = url.startAccessingSecurityScopedResource()
            defer {
                if accessing {
                    url.stopAccessingSecurityScopedResource()
                }
            }
            let cancellation = ResourceCancellation()
            readCancellation = cancellation
            let reading = Task.detached(priority: .utility) {
                let lease = try FileLease(opening: url)
                defer { lease.close() }
                return try ContainedResourceReader.read(lease, maxBytes: ThemeFile.maximumFileBytes,
                                                        cancellation: cancellation).bytes
            }
            do {
                let data = try await withTaskCancellationHandler {
                    try await reading.value
                } onCancel: { cancellation.cancel(); reading.cancel() }
                guard generation == token, !Task.isCancelled else { return }
                let prepared = try await store.prepareImport(data)
                guard generation == token, !Task.isCancelled else { return }
                if case .conflictingIdentity = prepared.plan.situation {
                    pendingImport = prepared
                    return
                }
                let choice: ThemeImportPlan.Choice = if case .alreadyInstalled = prepared.plan.situation {
                    .useExisting
                } else {
                    .install
                }
                let result = try await store.commitImport(prepared, choice: choice)
                guard generation == token else { return }
                accept(result, select: true, selectionAtStart: selectionAtStart)
            } catch {
                if generation == token, !(error is CancellationError) {
                    problem = ThemeCatalogProblem(error: error)
                }
            }
        }
    }

    /// Consume the confirmation synchronously, before SwiftUI dismisses it.
    func resolvePendingImport(_ choice: ThemeImportPlan.Choice) {
        guard status == .ready, !isBusy, let prepared = pendingImport, let store else { return }
        pendingImport = nil
        isBusy = true
        problem = nil
        let token = generation
        let selectionAtStart = controller.selectionGeneration
        confirmationTask = Task { [self] in
            defer { finishMutation() }
            do {
                try Task.checkCancellation()
                let result = try await store.commitImport(prepared, choice: choice)
                guard generation == token else { return }
                accept(result, select: true, selectionAtStart: selectionAtStart)
            } catch {
                if generation == token, !(error is CancellationError) {
                    problem = ThemeCatalogProblem(error: error)
                }
            }
        }
    }

    func duplicate(_ theme: Theme, locale: Locale) {
        startInstallation { [self] store, token, selectionAtStart in
            do {
                var copy = theme
                copy.name = ThemePickerDisplayName.copyName(
                    for: theme, existing: Set(controller.available.map(\.name)), locale: locale
                )
                let file = try ThemeFile(theme: copy)
                let prepared = try await store.prepareImport(file.encoded())
                guard generation == token, !Task.isCancelled else { return }
                let result = try await store.commitImport(prepared, choice: .importCopy)
                guard generation == token else { return }
                accept(result, select: true, selectionAtStart: selectionAtStart)
            } catch {
                if generation == token {
                    problem = ThemeCatalogProblem(error: error)
                }
            }
        }
    }

    func prepareDeletion(_ id: UUID) async {
        guard canManage, let store else { return }
        isBusy = true
        problem = nil
        let token = generation
        defer { finishMutation() }
        do {
            let prepared = try await store.prepareDeletion(id: id)
            guard generation == token, !Task.isCancelled else { return }
            pendingDeletion = prepared
        } catch {
            if generation == token {
                problem = ThemeCatalogProblem(error: error)
            }
        }
    }

    func confirmDeletion() {
        guard status == .ready, !isBusy, let prepared = pendingDeletion, let store else { return }
        pendingDeletion = nil
        isBusy = true
        problem = nil
        let token = generation
        confirmationTask = Task { [self] in
            defer { finishMutation() }
            do {
                try Task.checkCancellation()
                let result = try await store.delete(prepared)
                guard generation == token else { return }
                accept(result, select: false, selectionAtStart: nil)
            } catch {
                if generation == token, !(error is CancellationError) {
                    problem = ThemeCatalogProblem(error: error)
                }
            }
        }
    }

    func accept(_ mutation: ThemeCatalogMutation, select: Bool, selectionAtStart: UUID?) {
        guard status != .stopped else { return }
        publish(mutation.state)
        let mutationStillCurrent = state?.catalog.revision == mutation.state.catalog.revision
        // A watcher refresh or an explicit menu choice may win the main-actor
        // turn while the store reply is in flight. Select only the still-current
        // theme values from the catalog that actually owns presentation now.
        if select, selectionAtStart == controller.selectionGeneration,
           let file = state?.catalog.customTheme(id: mutation.affectedID),
           file == mutation.state.catalog.customTheme(id: mutation.affectedID) {
            controller.select(file.theme)
            affectedThemeID = file.theme.id
        } else {
            affectedThemeID = nil
        }
        operationID = UUID()
        if mutationStillCurrent,
           mutation.warnings.contains(.directoryChanged) || mutation.warnings.contains(.refreshFailed) {
            status = .unavailable
        }
        if !mutation.warnings.isEmpty {
            problem = .operationNeedsAttention
        }
    }
}
