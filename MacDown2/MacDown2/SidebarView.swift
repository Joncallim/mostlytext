import AppKit
import CoreTransferable
import FileCore
import FileTree
import JSONSupport
import OutlineUI
import SwiftUI
import UniformTypeIdentifiers
import Workspace

struct SidebarView: View {
    @Bindable var model: WorkspaceModel
    @Bindable var outlineController: OutlineController
    @Bindable var fileTreeModel: FileTreeModel
    @Bindable var folderSearchModel: FolderSearchModel
    @Environment(\.windowCoordinator) var coordinator
    @Environment(\.locale) var locale

    @FocusState private var outlineFocused: Bool

    var body: some View {
        ScrollViewReader { proxy in
            sidebar
                .background { outlineFocusMarker(proxy) }
        }
    }

    private var sidebar: some View {
        List(selection: sidebarSelection) {
            ForEach(model.sectionOrder) { section in
                // Keep rows directly in the List. A nested disclosure group
                // both indents controls and eagerly registers every heading.
                Section(isExpanded: expansionBinding(for: section)) {
                    content(for: section)
                } header: {
                    sectionLabel(for: section)
                }
            }
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 180, ideal: 220)
        .focused($outlineFocused)
        .onChange(of: outlineFocused) { _, _ in
            coordinator?.commandStateDidChange()
        }
        .onKeyPress(.return) { handleSidebarReturn() }
        .alert(
            "Folder Operation Failed",
            isPresented: Binding(
                get: { fileTreeModel.lastOperationError != nil },
                set: {
                    if !$0 {
                        fileTreeModel.clearOperationError()
                    }
                }
            )
        ) {
            Button("OK", role: .cancel) { fileTreeModel.clearOperationError() }
        } message: {
            Text(verbatim: fileTreeModel.lastOperationError?.message(locale: locale)
                ?? String(localized: "Unknown error",
                          bundle: ViewLocalizationBundle.resolve(locale: locale, in: .main), locale: locale))
        }
    }

    private var sidebarSelection: Binding<SidebarSelection?> {
        Binding(
            get: {
                if let url = fileTreeModel.selectedURL {
                    return .file(url)
                }
                if isJSON {
                    return outlineController.jsonSelectedItemID.map(SidebarSelection.jsonOutline)
                }
                return outlineController.selectedItemID.map(SidebarSelection.outline)
            },
            set: { selection in
                switch selection {
                case let .file(url):
                    fileTreeModel.selectedURL = url
                    outlineController.selectedItemID = nil
                    outlineController.jsonSelectedItemID = nil
                case let .outline(id):
                    outlineController.selectedItemID = id
                    outlineController.jsonSelectedItemID = nil
                    fileTreeModel.selectedURL = nil
                case let .jsonOutline(id):
                    outlineController.jsonSelectedItemID = id
                    outlineController.selectedItemID = nil
                    fileTreeModel.selectedURL = nil
                case nil:
                    fileTreeModel.selectedURL = nil
                    outlineController.selectedItemID = nil
                    outlineController.jsonSelectedItemID = nil
                }
            }
        )
    }

    /// Section header with explicit reorder controls (acceptance box 4:
    /// "user-rearrangeable").
    ///
    /// `List`'s native `.onMove` drag reordering is documented for a
    /// `ForEach` of plain rows; applied to a `ForEach` producing `Section`s
    /// (as this sidebar needs, to keep each section collapsible) it does not
    /// reliably reorder — confirmed interactively: dragging shows the
    /// insertion-line affordance but the drop does not apply. Rather than
    /// depend on that undefined behavior, reordering is an explicit,
    /// always-visible control — arguably more discoverable than an
    /// undiscoverable drag besides.
    private func sectionLabel(for section: SidebarSection) -> some View {
        let title = section.title(locale: locale)
        let identifier = switch section {
        case .folder: "folderSection"
        case .outline: "outlineSection"
        case .search: "searchSectionHeader"
        }
        return HStack {
            ViewThatFits(in: .horizontal) {
                Label { Text(verbatim: title) } icon: { Image(systemName: section.systemImage) }
                    .fixedSize()
                Text(verbatim: title)
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if let index = model.sectionOrder.firstIndex(of: section) {
                HStack(spacing: 8) {
                    Button {
                        moveSection(at: index, up: true)
                    } label: {
                        Image(systemName: "chevron.up")
                    }
                    .disabled(index == 0)
                    .help("Move \(title) Up")
                    .accessibilityLabel("Move \(title) Up")

                    Button {
                        moveSection(at: index, up: false)
                    } label: {
                        Image(systemName: "chevron.down")
                    }
                    .disabled(index == model.sectionOrder.count - 1)
                    .help("Move \(title) Down")
                    .accessibilityLabel("Move \(title) Down")
                }
                .fixedSize()
                .buttonStyle(.plain)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("moveSection-\(section.rawValue)")
            }
        }
        .accessibilityIdentifier(identifier)
    }

    private func reviewWindow() -> NSWindow? {
        coordinator?.controllers.first { $0.folderSearchModel === folderSearchModel && !$0.isClosed }?.window
    }

    /// Mirrors the `ForEach.onMove` offset convention `Workspace.reorder`
    /// implements: `toOffset` is an insertion point in the pre-move ordering.
    /// Moving `index` up by one is "insert before `index - 1`"; moving it
    /// down by one is "insert before `index + 2`" (past both itself and its
    /// neighbor in the pre-move list).
    private func moveSection(at index: Int, up movingUp: Bool) {
        let destination = movingUp ? index - 1 : index + 2
        model.moveSections(fromOffsets: IndexSet(integer: index), toOffset: destination)
    }

    @ViewBuilder
    private func content(for section: SidebarSection) -> some View {
        switch section {
        case .folder:
            folderContent
        case .outline:
            if model.sidebarVisible {
                outlineContent
            }
        case .search:
            // Resolves against `folderSearchModel.root` -- the root the
            // search actually ran against -- not `fileTreeModel.rootAccessURL`
            // (the CURRENT, live root). An independent review of this slice
            // found that using the live root here reproduces the exact bug
            // class `closeQuickOpenIfOrigin` already exists to prevent for
            // Quick Open: `setFileTreeRoot` updates `fileTreeModel`'s root
            // synchronously, before the potentially long-running
            // `workspaceFileIndex.rebuild`/`folderSearchModel.setRoot` that
            // follows it completes, so a result computed against the OLD
            // root could otherwise resolve its `relativePath` against a
            // NEW root that happens to share that path -- silently opening
            // the wrong file, rather than the file the user actually saw
            // and clicked.
            FolderSearchView(model: folderSearchModel, reviewWindow: reviewWindow) { presented, index in
                guard let range = folderSearchModel.matchRange(in: presented, at: index),
                      let root = folderSearchModel.root,
                      root == presented.accessRoot,
                      folderSearchModel.lexicalRoot == presented.lexicalRoot,
                      let originController = coordinator?.controllers.first(where: {
                          $0.folderSearchModel === folderSearchModel
                      })
                else { return }
                let origin = FolderSearchOrigin(
                    controller: originController,
                    generation: originController.workspaceRootRequestGeneration,
                    lexicalRoot: presented.lexicalRoot,
                    accessRoot: root,
                    presentedResult: presented
                )
                Task {
                    // The row's lexical and access roots travel together;
                    // neither is reconstructed from a later live tree root.
                    await coordinator?.openFolderSearchResult(
                        relativePath: presented.match.relativePath,
                        // The folder as opened (a symlink root stays a symlink
                        // path), so the file has the identity a sidebar open
                        // would give it; access is still the physical root.
                        root: presented.lexicalRoot,
                        folderAccessURL: root,
                        range: range,
                        origin: origin
                    )
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("searchSection")
        }
    }

    @ViewBuilder
    private var outlineContent: some View {
        if isJSON {
            jsonOutlineContent
        } else {
            markdownOutlineContent
        }
    }

    /// E11: the JSON document outline — the format-neutral channel. Invalid
    /// JSON shows the parser's diagnostic instead of a stale tree.
    @ViewBuilder
    private var jsonOutlineContent: some View {
        switch outlineController.jsonAvailability {
        case .notParsed:
            EmptyView()
        case .invalidJSON:
            VStack(alignment: .leading, spacing: 4) {
                Label("Invalid JSON", systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
                if let diagnostic = outlineController.jsonDiagnostic {
                    Text("Line \(diagnostic.line), column \(diagnostic.column): \(diagnostic.message)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        case .ready:
            let page = JSONOutlinePage(outlineController)
            JSONOutlineRangePicker(page: page, controller: outlineController, compact: true)
                .controlSize(.small)
            ForEach(page.rows) { row in
                JSONOutlineRowView(item: row.item, depth: row.depth, outlineController: outlineController)
                    .listRowInsets(.vertical, 0)
                    .id(SidebarSelection.jsonOutline(row.item.id))
                    .tag(SidebarSelection.jsonOutline(row.item.id))
                    .accessibilityIdentifier("jsonOutlineRow-\(row.item.id)")
            }
        case .unsupportedFormat, .noHeadings:
            EmptyView()
        }
    }

    /// The Markdown heading outline (D8, unchanged by E11).
    @ViewBuilder
    var markdownOutlineContent: some View {
        switch outlineController.availability {
        case .notParsed:
            EmptyView()
        case let .unsupportedFormat(formatName):
            Text("No outline available for \(formatName)")
                .foregroundStyle(.secondary)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
        case .noHeadings:
            Text("No headings")
                .foregroundStyle(.secondary)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
        case .invalidJSON:
            // Only the JSON channel produces this; unreachable for Markdown.
            EmptyView()
        case .ready:
            MarkdownOutlineRows(controller: outlineController)
        }
    }

    func selectFileTreeRow(_ url: URL) {
        guard fileTreeModel.renamingURL == nil, fileTreeModel.rows.contains(where: { $0.id == url }) else { return }
        sidebarSelection.wrappedValue = .file(url)
        outlineFocused = true
    }

    func activateFileTreeURL(_ url: URL) {
        guard let row = fileTreeModel.rows.first(where: { $0.id == url }) else { return }
        if row.entry.isDirectory, !row.entry.isPackage {
            let context = fileTreeModel.beginOperation()
            Task {
                guard fileTreeModel.isCurrent(context), fileTreeModel.selectedRootIsCurrent else { return }
                await fileTreeModel.toggleExpansion(url)
            }
        } else {
            coordinator?.openTreeItem(url, in: fileTreeModel)
        }
    }
}

private extension SidebarView {
    var isJSON: Bool {
        model.activeDocument?.format.id == "json"
    }

    func expansionBinding(for section: SidebarSection) -> Binding<Bool> {
        Binding(
            get: { model.isSectionExpanded(section) },
            set: { model.setSectionExpanded(section, $0) }
        )
    }

    func handleSidebarReturn() -> KeyPress.Result {
        // A focused inline rename field owns Return. Do not open a file or
        // navigate the outline before the field can commit its new name.
        guard fileTreeModel.renamingURL == nil else { return .ignored }
        if let url = fileTreeModel.selectedURL {
            activateFileTreeURL(url)
        } else if isJSON, let jsonSelected = outlineController.jsonSelectedItemID {
            outlineController.activateJSON(jsonSelected)
        } else if !isJSON, let selectedItemID = outlineController.selectedItemID {
            outlineController.activate(selectedItemID)
        } else {
            return .ignored
        }
        return .handled
    }
}

private extension SidebarView {
    @ViewBuilder
    func outlineFocusMarker(_ proxy: ScrollViewProxy) -> some View {
        if let owner = coordinator?.controllers.first(where: { $0.model === model }),
           let id = owner.outlineListFocus.pending {
            OutlineListReadiness { [weak owner] window in
                guard let owner, owner.outlineListFocus.take(id, in: owner, window: window) else { return }
                outlineFocused = true
                // The native list may have scrolled away from its selection.
                // Reveal only after the original focus request still owns it.
                if let target = sidebarSelection.wrappedValue {
                    proxy.scrollTo(target, anchor: .center)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onChange(of: model.sidebarVisible, initial: true) { [weak owner] _, visible in
                if !visible {
                    owner?.outlineListFocus.cancel()
                }
            }
        }
    }
}
