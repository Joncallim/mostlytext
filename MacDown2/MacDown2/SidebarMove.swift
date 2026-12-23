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
        windows = coordinator.controllers.filter { !$0.isClosed }.map(Recipient.init)
        updateRecents = coordinator.recentFolderRoots.prepareRemap(from: url)
    }

    func finish(at destination: URL) async {
        guard let coordinator, !source.path.utf8.elementsEqual(destination.path.utf8),
              Self.identity(at: destination) == object else { return }
        var accepted = [Recipient]()
        for window in windows {
            guard let owner = window.live(in: coordinator) else { continue }
            let saved = await owner.model.tabStore.documentWasRenamed(from: source, to: destination) { tab, moved in
                guard window.live(in: coordinator) != nil, window.owns(tab),
                      Self.identity(at: destination) == object else { return false }
                // A child may have changed owners even though the enclosing
                // directory itself survived the move.
                guard let expected = tab.document.lastKnownRevision?.fileObjectID else { return false }
                return Self.identity(at: moved) == expected
            }
            if saved {
                accepted.append(window)
            }
        }
        guard !accepted.isEmpty, Self.identity(at: destination) == object else { return }
        for window in accepted {
            guard let owner = window.live(in: coordinator) else { continue }
            window.remapFolder(in: owner, from: source, to: destination)
            owner.externalFileController.synchronize(with: owner.model.activeDocument)
        }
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
        private let lifetimes: [UUID: UUID]

        init(_ owner: WindowController) {
            controller = owner
            folderRevision = owner.model.folderAssociationRevision
            request = owner.workspaceRootRequestGeneration
            tree = owner.fileTreeModel.beginOperation()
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

        func remapFolder(in owner: WindowController, from old: URL, to new: URL) {
            guard owner.model.folderAssociationRevision == folderRevision,
                  owner.workspaceRootRequestGeneration == request,
                  owner.fileTreeModel.isCurrent(tree) else { return }
            owner.model.remapFolderRoot(from: old, to: new)
            owner.fileTreeModel.itemWasRenamed(from: old, to: new)
        }
    }
}
