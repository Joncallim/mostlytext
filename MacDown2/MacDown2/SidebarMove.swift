import Darwin
import FileCore
import FileTree
import Foundation
import Workspace

/// A sidebar move can finish on disk before its directory refresh returns.
/// Preserve the recipients of that particular move across the suspension.
@MainActor
struct SidebarMove {
    private weak var coordinator: WindowCoordinator?
    private let source: URL
    private let object: PhysicalFileIdentity.FileObjectID
    private let windows: [Recipient]
    private let updateRecents: @MainActor (URL) -> Void

    init(from url: URL, coordinator: WindowCoordinator?) throws(FileTreeOperationError) {
        guard let coordinator else { throw .staleOperation }
        guard let object = Self.identity(at: url) else { throw .sourceMissing }
        self.coordinator = coordinator
        source = url.standardizedFileURL
        self.object = object
        let recipients = coordinator.controllers.filter { !$0.isClosed }
        for owner in recipients where Self.affectedTab(of: owner, by: source) != nil {
            guard Self.mayMove(owner) else { throw .staleOperation }
        }
        windows = recipients.map(Recipient.init)
        updateRecents = coordinator.recentFolderRoots.prepareRemap(from: url)
    }

    private static func affectedTab(of owner: WindowController, by source: URL) -> WorkspaceTab? {
        guard let tab = owner.model.tabStore.activeTab, let url = tab.document.fileURL,
              url.standardizedFileURL.pathComponents.starts(with: source.pathComponents) else { return nil }
        return tab
    }

    private static func mayMove(_ owner: WindowController) -> Bool {
        let observer = owner.externalFileController
        return owner.model.canChangeFileIdentity && observer.sidebarMove == nil && observer
            .preparingMoveGeneration == nil
            && observer.pendingMove == nil
    }

    /// Hold only the affected live bindings across the disk operation,
    /// directory refresh and recovery handoff. Never hold a file descriptor
    /// or a monitor task here. Also resume on a thrown operation.
    @discardableResult
    func perform(_ operation: () async throws -> FileTreeOperationResult) async throws -> FileTreeOperationResult {
        guard let coordinator else { throw FileTreeOperationError.staleOperation }
        var held: [ExternalFileController] = []
        defer { held.forEach { $0.endSidebarMove() } }
        for window in windows {
            guard let owner = window.live(in: coordinator), let tab = Self.affectedTab(of: owner, by: source),
                  window.owns(tab) else { continue }
            guard Self.mayMove(owner) else { throw FileTreeOperationError.staleOperation }
            let observer = owner.externalFileController
            observer.sidebarMove = (observer.lifecycleGeneration, tab.document.recoveryEpoch)
            held.append(observer)
        }
        let result = try await operation()
        await finish(at: result.url)
        return result
    }

    private func finish(at destination: URL) async {
        guard let coordinator, !source.path.utf8.elementsEqual(destination.path.utf8),
              Self.identity(at: destination) == object else { return }
        var accepted = [Recipient]()
        for window in windows {
            guard let owner = window.live(in: coordinator) else { continue }
            if let tab = owner.model.tabStore.activeTab, window.owns(tab),
               let file = tab.document.fileURL,
               file.standardizedFileURL.pathComponents.starts(with: source.pathComponents) {
                guard await owner.model.finishPriorPublication(for: tab.document),
                      window.live(in: coordinator) != nil else { continue }
            }
            let saved = await owner.model.tabStore.documentWasRenamed(from: source, to: destination) { tab, moved in
                guard window.live(in: coordinator) != nil, window.owns(tab), owner.model.canChangeFileIdentity,
                      Self.identity(at: destination) == object,
                      coordinator.controllerForDocument(url: moved, excluding: owner) == nil
                else { return false }
                // A child may have changed owners even though the enclosing
                // directory itself survived the move.
                guard let expected = tab.document.lastKnownRevision?.fileObjectID else { return false }
                return Self.identity(at: moved) == expected
            }
            if saved {
                accepted.append(window)
            }
        }
        if !accepted.isEmpty {
            await updateFolders(in: coordinator, windows: accepted, destination: destination)
        }
    }

    private func updateFolders(
        in coordinator: WindowCoordinator,
        windows accepted: [Recipient],
        destination: URL
    ) async {
        for window in accepted {
            guard let owner = window.live(in: coordinator) else { continue }
            owner.externalFileController.synchronize(with: owner.model.activeDocument)
            guard Self.identity(at: destination) == object else { return }
            await window.remapFolder(in: owner, from: source, to: destination)
        }
        guard Self.identity(at: destination) == object else { return }
        updateRecents(destination)
        coordinator.scheduleSaveSession()
    }

    /// Use the same device and inode representation as FileStore's file
    /// revision. A link substituted for the entry is a different object.
    private static func identity(at url: URL) -> PhysicalFileIdentity.FileObjectID? {
        var info = stat()
        guard Darwin.fstatat(AT_FDCWD, url.path, &info, AT_SYMLINK_NOFOLLOW) == 0 else { return nil }
        return .init(volume: String(info.st_dev), file: String(info.st_ino))
    }

    @MainActor
    private struct Recipient {
        private weak var controller: WindowController?
        private let folderRevision: UInt
        private let request: UInt
        private let tree: FileTreeOperationContext
        private let rootIdentity: FileTreeRootIdentity?
        private let selectedBeforeMove: URL?
        private let selectionRevision: UInt
        private let lifetimes: [UUID: UUID]

        init(_ owner: WindowController) {
            controller = owner
            folderRevision = owner.model.folderAssociationRevision
            request = owner.workspaceRootRequestGeneration
            tree = owner.fileTreeModel.beginOperation()
            rootIdentity = owner.fileTreeModel.selectedRootIdentity
            selectedBeforeMove = owner.fileTreeModel.selectedURL
            selectionRevision = owner.fileTreeModel.revealRevision
            lifetimes = owner.model.tabStore.tabs.reduce(into: [:]) {
                $0[$1.id] = $1.document.recoveryEpoch
            }
        }

        func owns(_ tab: WorkspaceTab) -> Bool {
            lifetimes[tab.id] == tab.document.recoveryEpoch
        }

        func live(in coordinator: WindowCoordinator) -> WindowController? {
            guard let controller, !controller.isClosed,
                  coordinator.controllers.contains(where: { $0 === controller }) else { return nil }
            return controller
        }

        func remapFolder(in owner: WindowController, from old: URL, to new: URL) async {
            guard owner.model.folderAssociationRevision == folderRevision,
                  owner.workspaceRootRequestGeneration == request else { return }
            let model = owner.fileTreeModel
            guard let root = owner.model.folderURL, let updated = moving(root, from: old, to: new) else {
                let current = SidebarMove.identity(at: old)
                if model.isCurrent(tree), current == nil || current == SidebarMove.identity(at: new) {
                    model.itemWasRenamed(from: old, to: new)
                }
                return
            }

            // A rename of a watched root can legitimately tear down its
            // watcher. A new root choice changes the window request. Check
            // that request and the physical folder, then reopen its index.
            guard let rootIdentity, model.root == root,
                  FileTreeRootIdentity(url: updated) == rootIdentity else { return }
            let previous = selectionRevision == model.revealRevision ? selectedBeforeMove : nil
            let selected = (model.selectedURL ?? previous).flatMap { moving($0, from: old, to: new) }
            owner.model.remapFolderRoot(from: old, to: new)
            await owner.setFileTreeRoot(updated)
            if let selected, owner.workspaceRootRequestGeneration == request &+ 1,
               model.root == updated, model.selectedURL == nil,
               model.selectedRootIdentity == rootIdentity, !owner.isClosed {
                await model.reveal(selected)
            }
        }

        private func moving(_ url: URL, from old: URL, to new: URL) -> URL? {
            let prefix = old.pathComponents
            guard url.pathComponents.starts(with: prefix) else { return nil }
            let suffix = url.pathComponents.dropFirst(prefix.count).joined(separator: "/")
            return suffix.isEmpty ? new : new.appendingPathComponent(suffix, isDirectory: url.hasDirectoryPath)
        }
    }
}
