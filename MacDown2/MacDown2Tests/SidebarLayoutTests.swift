import AppKit
import FileCore
import FileTree
@testable import MacDown2
import MarkdownEngine
import OutlineUI
import SwiftUI
import Testing
import TextSearch
import Workspace

@MainActor
struct SidebarLayoutTests {
    @Test func emptyMarkdownOutlineWrapsInPolish() {
        let outline = OutlineController()
        let document = MarkdownDocument(
            body: "", bodyLineOffset: 0, blocks: [], headings: [], frontMatter: nil,
            sourceMap: SourceMap(text: ""), revision: 0, options: .default
        )
        outline.update(document: document, isMarkdown: true, formatName: "Markdown")
        let sidebar = SidebarView(
            model: WorkspaceModel(tabStore: TabStore(sessionStore: NoOpSessionStore())),
            outlineController: outline,
            fileTreeModel: FileTreeModel(preferences: .isolated(), supportedExtensions: []),
            folderSearchModel: FolderSearchModel(index: WorkspaceFileIndex())
        )
        // Use a sidebar-sized font with the single-line limit inherited
        // from the list. Check that wrapping is needed.
        let host = NSHostingController(rootView: VStack {
            sidebar.markdownOutlineContent
        }.font(.system(size: 15)).lineLimit(1).environment(\.locale, Locale(identifier: "pl")))
        let wide = host.sizeThatFits(in: CGSize(width: 336, height: 500))
        let narrow = host.sizeThatFits(in: CGSize(width: 96, height: 500))
        #expect(wide.height > 0)
        #expect(wide.width > 96)
        #expect(narrow.width <= 96)
        #expect(narrow.height > wide.height)
    }

    @Test(arguments: ["fr", "pl"])
    func folderReplaceActionWrapsWithoutTakingSpaceFromTheField(_ language: String) {
        /// The search field and options already wrap independently. Measure
        /// only the additional room requested by revealing the replacement row.
        func size(at width: CGFloat, visible: Bool, running: Bool = false) -> CGSize {
            let model = FolderSearchModel(index: WorkspaceFileIndex())
            model.isReplaceVisible = visible
            if running {
                model.isReplacing = true
                model.replaceCompleted = 123
                model.replaceTotal = 456
            }
            let host = NSHostingController(rootView: VStack {
                FolderSearchView(model: model, reviewWindow: { nil }, onOpen: { _, _ in })
            }.lineLimit(1).environment(\.locale, Locale(identifier: language)))
            return host.sizeThatFits(in: CGSize(width: width, height: 500))
        }
        let wide = size(at: 336, visible: true).height - size(at: 336, visible: false).height
        let narrow = size(at: 84, visible: true)
        let running = size(at: 84, visible: true, running: true)
        #expect(wide > 0)
        #expect(narrow.width <= 84)
        #expect(narrow.height - size(at: 84, visible: false).height > wide)
        #expect(running.width <= 84)
        #expect(running.height > narrow.height)
    }

    @Test(arguments: ["en", "fr", "pl", "ja"])
    func folderActionsAndSearchUseAnotherLineBeforeClipping(_ language: String) {
        let model = WorkspaceModel(tabStore: TabStore(sessionStore: NoOpSessionStore()))
        let search = FolderSearchModel(index: WorkspaceFileIndex())
        let sidebar = SidebarView(
            model: model, outlineController: OutlineController(),
            fileTreeModel: FileTreeModel(preferences: .isolated(), supportedExtensions: []),
            folderSearchModel: search
        )
        let field = FolderSearchView(model: search, reviewWindow: { nil }, onOpen: { _, _ in })
        for controls in [AnyView(sidebar.folderContent), AnyView(sidebar.folderFilterMenu), AnyView(field)] {
            // Simulate a sidebar row's one-line environment after its insets
            // and disclosure indicator have taken their share of the width.
            let host = NSHostingController(rootView: VStack {
                controls
            }.lineLimit(1).environment(\.locale, Locale(identifier: language)))
            let wide = host.sizeThatFits(in: CGSize(width: 336, height: 500))
            let narrow = host.sizeThatFits(in: CGSize(width: 96, height: 500))
            #expect(wide.height > 0)
            #expect(narrow.width <= 96)
            #expect(narrow.height > wide.height, "Narrow sidebar content needs room to wrap in \(language)")
            #expect(host.sizeThatFits(in: CGSize(width: 336, height: 500)) == wide)
        }
    }
}
