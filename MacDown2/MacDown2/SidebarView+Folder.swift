import AppKit
import CoreTransferable
import FileTree
import OutlineUI
import SwiftUI
import UniformTypeIdentifiers
import Workspace

extension SidebarView {
    private func chooseFolderForSidebar() {
        guard let coordinator,
              let origin = coordinator.fileTreeOriginController(for: fileTreeModel)
        else { return }
        coordinator.chooseFolder(relativeTo: origin)
    }

    @ViewBuilder
    var folderContent: some View {
        if fileTreeModel.root != nil {
            folderRootHeader
            folderIndexStatus
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("folderIndexStatus")
            folderFilterMenu
        }
        switch fileTreeModel.availability {
        case .noRoot:
            VStack(alignment: .leading) {
                Text("No folder opened").foregroundStyle(.secondary)
                Button(action: chooseFolderForSidebar) {
                    Text("Open Folder…")
                        .lineLimit(nil)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("openFolderButton")
                Text("⌘⇧O opens a folder").font(.caption).foregroundStyle(.secondary)
            }
            .lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
            // `.contain`, not the default: without it this identifier leaks
            // down and overrides the button's own more-specific
            // `openFolderButton` identifier instead of just labeling this
            // VStack — confirmed via a real accessibility-tree dump. `.contain`
            // (unlike `.combine`) keeps the button independently clickable.
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("folderSection")
        case .loading:
            ProgressView("Loading folder…")
        case .rootUnreadable, .rootVanished:
            VStack(alignment: .leading) {
                if let reason = fileTreeModel.availability.message(locale: locale) {
                    Text(verbatim: reason).foregroundStyle(.secondary)
                }
                Button(action: chooseFolderForSidebar) {
                    Text("Choose Another Folder…")
                        .lineLimit(nil)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("openFolderButton")
            }
            .lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
        case .empty:
            VStack(alignment: .leading) {
                Text("Empty folder").foregroundStyle(.secondary)
                folderCreationActions
            }
        case .emptyAfterFilter:
            VStack(alignment: .leading) {
                Text("No matching files").foregroundStyle(.secondary)
                Button("Clear Filters") { fileTreeModel.preferences.filter = FileTreeFilter() }
            }
        case .ready:
            ForEach(fileTreeModel.rows) { row in
                FileTreeRowView(
                    row: row,
                    model: fileTreeModel,
                    isRenaming: fileTreeModel.renamingURL == row.entry.url,
                    opensOnSingleClick: fileTreeModel.preferences.opensOnSingleClick,
                    activate: activateFileTreeURL,
                    didCreate: createdItem
                )
                .tag(SidebarSelection.file(row.id))
                // The row remains a discoverable accessibility container,
                // while an inline rename field keeps its own identifier for
                // keyboard and assistive-technology interaction.
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("fileRow-\(row.entry.name)")
            }
        }
    }

    @ViewBuilder
    private var folderCreationActions: some View {
        if let root = fileTreeModel.root {
            Button("New File") { create(in: root, isDirectory: false) }
                .accessibilityIdentifier("newFileButton")
            Button("New Folder") { create(in: root, isDirectory: true) }
                .accessibilityIdentifier("newFolderButton")
        }
    }

    @ViewBuilder
    private var folderIndexStatus: some View {
        switch folderSearchModel.indexState {
        case .empty:
            EmptyView()
        case .building:
            ProgressView("Indexing files…").controlSize(.small)
        case let .ready(count):
            Text("Indexed files: \(count)")
        case .failed:
            Text("Folder Unavailable")
        }
    }

    var folderFilterMenu: some View {
        Menu {
            Toggle("Show Hidden Files", isOn: filterBinding(\.showsHiddenFiles))
            Toggle("Supported Files Only", isOn: filterBinding(\.supportedFilesOnly))
            Toggle("Folders First", isOn: filterBinding(\.foldersFirst))
            Divider()
            Toggle("Open Files on Single Click", isOn: Binding(
                get: { fileTreeModel.preferences.opensOnSingleClick },
                set: { fileTreeModel.preferences.opensOnSingleClick = $0 }
            ))
        } label: {
            // The default macOS popup forces a single line, even when the
            // title accepts more. Keep one menu and let SwiftUI lay it out.
            HStack(spacing: 4) {
                Text("Folder Options")
                    .lineLimit(nil)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.semibold))
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .accessibilityLabel("Folder Options")
        .accessibilityIdentifier("folderOptionsButton")
    }

    private var folderRootHeader: some View {
        HStack {
            Label {
                Text(verbatim: fileTreeModel.root?.lastPathComponent ?? SidebarSection.folder.title(locale: locale))
            } icon: {
                Image(systemName: "folder")
            }
            .lineLimit(1)
            Spacer()
            if let root = fileTreeModel.root {
                Menu {
                    Button("Open Another Folder…", action: chooseFolderForSidebar)
                    Divider()
                    Button("New File") { create(in: root, isDirectory: false) }
                    Button("New Folder") { create(in: root, isDirectory: true) }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .help("Folder actions")
                .accessibilityIdentifier("folderActionsButton")
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .dropDestination(for: URL.self) { urls, _ in
            guard let root = fileTreeModel.root else { return false }
            let context = fileTreeModel.beginOperation()
            Task {
                for url in urls {
                    do {
                        _ = try await fileTreeModel.copyExternal(url, intoDirectory: root, context: context)
                    } catch {
                        if fileTreeModel.isCurrent(context) {
                            fileTreeModel.recordOperationError(error)
                        }
                    }
                }
            }
            return !urls.isEmpty
        }
        .dropDestination(for: FileTreeInternalDrag.self) { items, _ in
            guard let root = fileTreeModel.root else { return false }
            let context = fileTreeModel.beginOperation()
            Task {
                for item in items {
                    guard let source = FileTreeInternalDrag.trustedURL(from: item, for: fileTreeModel) else {
                        if fileTreeModel.isCurrent(context) {
                            fileTreeModel.recordOperationError(FileTreeOperationError.untrustedMove)
                        }
                        continue
                    }
                    do {
                        let move = try SidebarMove(from: source, coordinator: coordinator)
                        try await move.perform {
                            try await fileTreeModel.move(source, intoDirectory: root, context: context)
                        }
                    } catch {
                        if fileTreeModel.isCurrent(context) {
                            fileTreeModel.recordOperationError(error)
                        }
                    }
                }
            }
            return !items.isEmpty
        }
        // Keep the root header discoverable without collapsing its action
        // menu into the header's accessibility identifier.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("folderRootHeader")
    }

    private func filterBinding(_ keyPath: WritableKeyPath<FileTreeFilter, Bool>) -> Binding<Bool> {
        Binding(
            get: { fileTreeModel.preferences.filter[keyPath: keyPath] },
            set: { value in
                var filter = fileTreeModel.preferences.filter
                filter[keyPath: keyPath] = value
                fileTreeModel.preferences.filter = filter
            }
        )
    }

    private func create(in directory: URL, isDirectory: Bool) {
        let context = fileTreeModel.beginOperation()
        Task {
            do {
                let result = try await (isDirectory
                    ? fileTreeModel.createFolder(in: directory, context: context)
                    : fileTreeModel.createFile(in: directory, context: context))
                if result.isCurrent {
                    createdItem(result.url, isDirectory, context: context)
                }
            } catch {
                if fileTreeModel.isCurrent(context) {
                    fileTreeModel.recordOperationError(error)
                }
            }
        }
    }

    private func createdItem(
        _ url: URL,
        _ isDirectory: Bool,
        context: FileTreeOperationContext
    ) {
        coordinator?.selectCreatedItem(url, directory: isDirectory, in: fileTreeModel, context: context)
    }
}
