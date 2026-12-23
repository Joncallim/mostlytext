import AppKit
import FileCore
import FileTree
@testable import MacDown2
import OutlineUI
import SwiftUI
import Testing
import TextSearch
import Workspace

@MainActor
struct SidebarLayoutTests {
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
        for controls in [AnyView(sidebar.folderContent), AnyView(field)] {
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
