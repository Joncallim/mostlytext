import AppKit
import CoreTransferable
import FileTree

/// A folder row can accept a move from this model or a copy from Finder.
/// Stacking two drop destinations in a selectable List hides one of them.
/// Keep the source kinds distinct after import, including on rejection.
enum SidebarFileDrop: Transferable {
    case move(FileTreeInternalDrag)
    case copy(URL)

    static var transferRepresentation: some TransferRepresentation {
        ProxyRepresentation(importing: { (item: FileTreeInternalDrag) in Self.move(item) })
        ProxyRepresentation(importing: { (url: URL) in Self.copy(url) })
    }

    @MainActor
    static func receive(
        _ items: [Self],
        into destination: URL,
        model: FileTreeModel,
        coordinator: WindowCoordinator?
    ) -> Bool {
        guard !items.isEmpty, items.allSatisfy(\.isFile) else { return false }
        let context = model.beginOperation()
        Task {
            for item in items {
                guard model.isCurrent(context) else { return }
                do {
                    try await item.apply(into: destination, model: model, coordinator: coordinator, context: context)
                } catch {
                    guard model.isCurrent(context) else { return }
                    model.recordOperationError(error)
                }
            }
        }
        return true
    }

    private var isFile: Bool {
        switch self {
        case .move: true
        case let .copy(url): url.isFileURL
        }
    }

    @MainActor
    func apply(
        into destination: URL,
        model: FileTreeModel,
        coordinator: WindowCoordinator?,
        context: FileTreeOperationContext
    ) async throws {
        switch self {
        case let .move(item):
            guard let source = FileTreeInternalDrag.trustedURL(from: item, for: model) else {
                throw FileTreeOperationError.untrustedMove
            }
            guard source != destination else { return }
            let move = try SidebarMove(from: source, coordinator: coordinator)
            try await move.perform {
                try await model.move(source, intoDirectory: destination, context: context)
            }
        case let .copy(url):
            guard url.isFileURL, url.standardizedFileURL != destination else { return }
            _ = try await model.copyExternal(url, intoDirectory: destination, context: context)
        }
    }
}
