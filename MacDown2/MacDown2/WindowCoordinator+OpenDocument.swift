import AppKit
import FileCore
import Foundation
import Workspace

extension WindowCoordinator {
    @discardableResult
    func openApplicationDocuments(_ urls: [URL], folder: URL? = nil) -> Task<Void, Never> {
        // A Finder open may be queued behind recovery or a read. Capture
        // before scheduling, once for all URLs in the original request.
        let generation = newDocumentGeneration
        return Task { @MainActor [self] in
            await settleLaunchRestoration()
            for url in urls {
                await openDocument(at: url, applicationOpenGeneration: generation)
            }
            if let folder {
                for url in urls.reversed() {
                    if let target = liveController(for: url.resolvingFinalSymlink()) {
                        openFolder(folder, in: target)
                        return
                    }
                }
                if newDocumentGeneration == generation {
                    openFolder(folder)
                }
            }
        }
    }

    func newerKeyWindow(than generation: UInt?) -> NSWindow? {
        guard let generation, let window = Self.tabHost(NSApp.keyWindow) as? DocumentWindow,
              window.newDocumentGeneration > generation,
              controllers.contains(where: { $0.window === window }) else { return nil }
        return window
    }

    /// Opens `url`, or activates the window that already shows it. Opens of the SAME file are
    /// serialised (`KeyedSerialRunner`), so a second request waits for the first and then finds
    /// its window instead of creating a duplicate document.
    func openDocument(
        at url: URL,
        applicationOpenGeneration: UInt? = nil,
        folderRoot: URL? = nil,
        folderAccessURL: URL? = nil,
        folderSelectionURL: URL? = nil,
        folderRenameURL: URL? = nil,
        relativeTo overrideKeyWindow: NSWindow? = nil,
        encoding: FileEncodingMetadata? = nil,
        shouldContinue: (@MainActor () -> Bool)? = nil,
        useAmbientWindow: Bool = true,
        admitting: (@MainActor (WindowController) -> Bool)? = nil,
        didOpen: (@MainActor (WindowController) -> Void)? = nil,
        failed: (@MainActor (FileStoreError) -> Void)? = nil
    ) async {
        // Menu, Recent and sidebar opens can arrive during the launch
        // grace period or Welcome. Never read a clean copy before the
        // previous editor for the same file has joined the live pool.
        if launchSession?.tabs.isEmpty == false || launchPublicationBlocked {
            guard shouldContinue?() ?? true else { return }
            await settleLaunchRestoration()
            guard !launchPublicationBlocked, launchSession?.tabs.isEmpty != false else { return }
        }
        let resolved = url.resolvingFinalSymlink()
        await documentOpens.run(key: Self.openSerializationKey(for: resolved)) { [self] in
            guard shouldContinue?() ?? true else { return }
            await performOpenDocument(
                at: resolved,
                applicationOpenGeneration: applicationOpenGeneration,
                folderRoot: folderRoot,
                folderAccessURL: folderAccessURL,
                folderSelectionURL: folderSelectionURL,
                folderRenameURL: folderRenameURL,
                relativeTo: overrideKeyWindow,
                encoding: encoding,
                shouldContinue: shouldContinue,
                useAmbientWindow: useAmbientWindow,
                admitting: admitting,
                didOpen: didOpen,
                failed: failed
            )
        }
    }

    private func liveController(for url: URL) -> WindowController? {
        guard let controller = controllerForDocument(url: url), controller.window != nil, !controller.isClosed else {
            return nil
        }
        return controller
    }

    /// Opens a file in a new window, or activates the existing window if the
    /// same file is already open. The single choke point every real file
    /// open routes through — see `WindowCoordinator+RecentFiles.swift` for
    /// why `recentFileDocuments.record(_:)` is called from here.
    /// - Parameter relativeTo: when non-`nil`, used as the tab host instead
    ///   of `NSApp.keyWindow` — the command palette (via `createInFolder`,
    ///   whose "New File" this backs) passes its captured origin window
    ///   here so the newly created document opens relative to it rather
    ///   than whatever window is key once this `await` resolves
    ///   (post-review finding #4).
    func performOpenDocument(
        at url: URL,
        applicationOpenGeneration: UInt? = nil,
        folderRoot: URL? = nil,
        folderAccessURL: URL? = nil,
        folderSelectionURL: URL? = nil,
        folderRenameURL: URL? = nil,
        relativeTo overrideKeyWindow: NSWindow? = nil,
        encoding: FileEncodingMetadata? = nil,
        shouldContinue: (@MainActor () -> Bool)? = nil,
        useAmbientWindow: Bool = true,
        admitting: (@MainActor (WindowController) -> Bool)? = nil,
        didOpen: (@MainActor (WindowController) -> Void)? = nil,
        failed: (@MainActor (FileStoreError) -> Void)? = nil
    ) async {
        // A link to a file opens (and saves to) that file; resolved first so the
        // same file is not opened twice, once through the link and once directly.
        let url = url.resolvingFinalSymlink()
        guard let lease = await beginOpen(url, shouldContinue: shouldContinue, failed: failed) else { return }
        defer { documentHandoffs.endRead(lease) }
        let folder = FolderOpenContext(root: folderRoot, accessURL: folderAccessURL,
                                       selectionURL: folderSelectionURL, renameURL: folderRenameURL)
        func useExisting(_ existing: WindowController) async {
            guard admitting?(existing) ?? true else { return }
            if newerKeyWindow(than: applicationOpenGeneration) != nil {
                recentFileDocuments.record(url, loaded: existing.model.activeDocument?.lastKnownRevision)
                return
            }
            if await focus(existing, for: url, folder: folder, encoding: encoding,
                           applicationOpenGeneration: applicationOpenGeneration, shouldContinue: shouldContinue) {
                didOpen?(existing)
            }
        }
        if let existing = liveController(for: url) {
            return await useExisting(existing)
        }
        let keyWindow = overrideKeyWindow ?? (useAmbientWindow ? NSApp.keyWindow : nil)
        let model = makeWindowModel()
        let outcome = await model.tabStore.openFileInTab(url, encoding: encoding)
        if shouldContinue != nil || admitting != nil {
            await afterFolderSearchFileLoad?()
        }
        guard shouldContinue?() ?? true else { return }
        // Atomic replacement can put another opener on a different inode
        // queue while this read is held. Bind any waiter to the live editor.
        if let existing = liveController(for: url) {
            return await useExisting(existing)
        }
        model.setFolderRoot(folderRoot)

        guard !model.tabStore.tabs.isEmpty else {
            if case let .failure(error) = outcome {
                reportOpenFailure(error, url: url, failed: failed)
            }
            return
        }
        guard let controller = await prepareWindowForOpen(
            makeWindowController(model: model), folder: folder, shouldContinue: shouldContinue
        ) else { return }
        // A folder rebuild can also suspend. No await is allowed between
        // this last ownership check, admission and publishing the window.
        if let existing = liveController(for: url) {
            controller.window?.close()
            await useExisting(existing)
            return
        }
        guard admitting?(controller) ?? true else { controller.window?.close(); return }
        deferredWelcomeFiles?.consume(url)
        addController(controller, addingAsTab: true, keyWindow: keyWindow, useAmbientWindow: useAmbientWindow,
                      preserving: newerKeyWindow(than: applicationOpenGeneration))
        recentFileDocuments.record(url, loaded: controller.model.activeDocument?.lastKnownRevision)
        didOpen?(controller)
    }

    private func beginOpen(_ url: URL, shouldContinue: (@MainActor () -> Bool)?,
                           failed: (@MainActor (FileStoreError) -> Void)?) async -> UUID? {
        guard shouldContinue?() ?? true else { return nil }
        let lease = await documentHandoffs.beginRead(url)
        guard shouldContinue?() ?? true else { documentHandoffs.endRead(lease); return nil }
        if hasPendingSaveAsDestination(url), liveController(for: url) == nil {
            documentHandoffs.endRead(lease)
            reportOpenFailure(.readFailed(underlying: WorkspaceError.recoveryCleanupRequired(url)),
                              url: url, failed: failed)
            return nil
        }
        return lease
    }

    func prepareWindowForOpen(
        _ controller: WindowController, folder: FolderOpenContext, shouldContinue: (@MainActor () -> Bool)?
    ) async -> WindowController? {
        var openingRequest: UInt?
        if let root = folder.root {
            if folder.selectionURL != nil, folder.renameURL == nil, let shouldContinue {
                let selection = SelectedFolder(root, accessURL: folder.accessURL)
                openingRequest = await controller.bindOpeningFolder(selection, whileCurrent: shouldContinue)
                guard openingRequest != nil else {
                    controller.window?.close()
                    return nil
                }
            } else {
                await controller.setFileTreeRoot(root, accessURL: folder.accessURL)
            }
            guard shouldContinue?() ?? true,
                  await folder.selectRow(in: controller, whileCurrent: { shouldContinue?() ?? true })
            else {
                controller.window?.close()
                return nil
            }
        }
        if shouldContinue != nil {
            await afterFolderSearchRootRebuild?()
        }
        guard shouldContinue?() ?? true, openingRequest.map(controller.startOpeningIndex(for:)) ?? true else {
            controller.window?.close()
            return nil
        }
        return controller
    }

    private func reportOpenFailure(_ error: FileStoreError, url: URL,
                                   failed: (@MainActor (FileStoreError) -> Void)?) {
        if let failed {
            failed(error)
        } else {
            presentOpenFailure(error, url: url)
        }
    }

    /// Identifies the FILE, not its spelling: a case variant, a different Unicode normalisation, or a
    /// symlinked parent directory names the same file, and two such opens must still queue
    /// behind one another. A file that does not exist yet falls back to its standardized path.
    static func openSerializationKey(for url: URL) -> String {
        let identity = PhysicalFileIdentity(url: url)
        if let id = identity.fileObjectID {
            return "file:\(id.volume):\(id.file)"
        }
        return "path:\(url.standardizedFileURL.path)"
    }
}

extension WindowCoordinator {
    @discardableResult
    func openPreviewDocument(_ url: URL) -> Task<Void, Never> {
        let generation = newDocumentGeneration
        return Task { @MainActor [weak self] in
            await self?.openDocument(at: url, applicationOpenGeneration: generation)
        }
    }
}
