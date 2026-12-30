import AppKit
import EditorCore
import JSONSupport
@testable import MacDown2
import OutlineUI
import Testing
import Workspace

extension OutlineActionOwnershipTests {
    @Test func bothJSONListsBoundRowsAndReachTheLastValue() async throws {
        let numbers = (0 ..< 1026).map(String.init).joined(separator: ",")
        let text = #"{"alpha":"unchanged","records":[\#(numbers)]}"#
        try await withEditor("rows.json", text: text) { coordinator, owner, system, _, _ in
            let window = try #require(owner.window)
            let outline = owner.outlineController
            let tab = try #require(owner.model.tabStore.activeTabID)
            owner.model.tabStore.setPreviewLayout(.defaultMode, for: tab)
            owner.model.sidebarVisible = true
            owner.model.setSectionExpanded(.outline, true)
            try await waitFor { !outline.jsonItems.isEmpty }
            #expect(JSONOutlineBuilder.visibleRows(outline.jsonItems, collapsed: []).count == 1029)
            coordinator.focusOutline(in: owner)
            try await waitFor { window.firstResponder is NSTableView }
            let sidebar = try #require(window.firstResponder as? NSTableView)
            @MainActor func preview() -> NSTableView? {
                let right = system.textView.convert(system.textView.visibleRect, to: nil).maxX
                return outlineTable(in: window.contentView, after: right)
            }
            try await waitFor { sidebar.numberOfRows >= 256 && (preview()?.numberOfRows ?? 0) >= 256 }
            #expect(sidebar.numberOfRows < 272)
            #expect(preview()?.numberOfRows == 256)
            #expect(system.selectedRange.length == 0)

            outline.activateJSON("$.records[1025]")
            let last = (text as NSString).range(of: "1025")
            try await waitFor { system.selectedRange == last }
            try await waitFor { (preview()?.numberOfRows == 5) && sidebar.numberOfRows < 20 }
            #expect(sidebar.selectedRow >= 0)
            #expect(outline.jsonSelectedItemID == "$.records[1025]")
            outline.jsonCollapsedItemIDs.insert("$.records")
            try await waitFor { preview()?.numberOfRows == 3 && sidebar.numberOfRows < 20 }
            coordinator.focusOutline(in: owner)
            try await waitFor { outline.jsonSelectedItemID == "$.records" }
            #expect(system.selectedRange == last)
            #expect(system.text.utf8.elementsEqual(text.utf8))
            #expect(!system.undoManager.canUndo)
        }
    }

    @Test(arguments: [1, 255, 256, 257, 512, 513])
    func rangesKeepEveryVisibleJSONPathExactlyOnce(_ count: Int) throws {
        let source = "[" + (1 ..< count).map(String.init).joined(separator: ",") + "]"
        let outline = OutlineController()
        outline.updateJSON(result: JSONAnalyzer.analyze(source), formatID: "json")
        let expected = JSONOutlineBuilder.visibleRows(outline.jsonItems, collapsed: [])
        try #require(expected.count == count)
        let first = JSONOutlinePage(outline)
        var actual: [JSONOutlineRow] = []
        for index in 0 ..< first.count {
            JSONOutlinePage(outline).choose(index, in: outline)
            let page = JSONOutlinePage(outline)
            #expect(page.index == index)
            #expect((1 ... 256).contains(page.rows.count))
            actual.append(contentsOf: page.rows)
            #expect(outline.pendingJSONJumpSourceRange == nil)
        }
        #expect(actual == expected)
    }

    @Test func anObsoleteRangeCannotSelectAnotherNode() throws {
        let outline = OutlineController()
        let body = (0 ..< 640).map(String.init).joined(separator: ",")
        let source = #"{"a":[\#(body)],"b":[\#(body)]}"#
        outline.updateJSON(result: JSONAnalyzer.analyze(source), formatID: "json")
        let original = JSONOutlinePage(outline)
        let root = try #require(outline.jsonItems.first)
        outline.jsonCollapsedItemIDs.insert("$.a")
        original.choose(1, in: outline)
        #expect(outline.jsonSelectedItemID == nil)
        let current = JSONOutlinePage(outline)
        current.choose(2, in: outline)
        #expect(JSONOutlinePage(outline).index == 2)
        outline.jsonCollapsedItemIDs.insert(root.id)
        #expect(JSONOutlinePage(outline).rows.map(\.id) == [root.id])
        outline.jsonCollapsedItemIDs.removeAll()
        outline.updateJSON(result: JSONAnalyzer.analyze(#"{"next":[\#(body)]}"#), formatID: "json")
        original.choose(1, in: outline)
        #expect(outline.jsonSelectedItemID == nil)
        #expect(outline.pendingJSONJumpSourceRange == nil)
        #expect(JSONOutlinePage(outline).index == 0)
    }

    @Test func choosingARangeRetiresTheFileBeforeReturn() async throws {
        let text = "[" + (0 ..< 512).map(String.init).joined(separator: ",") + "]"
        try await withEditor("list.json", text: text) { coordinator, owner, system, _, file in
            let outline = owner.outlineController
            let window = try #require(owner.window)
            try await waitFor { !outline.jsonItems.isEmpty }
            coordinator.focusOutline(in: owner)
            try await waitFor { window.firstResponder is NSTableView }
            owner.fileTreeModel.selectedURL = file
            outline.jsonSelectedItemID = nil
            try #require(owner.fileTreeModel.selectedURL == file)
            let before = system.selectedRange
            JSONOutlinePage(outline).choose(1, in: outline)
            try #require(owner.fileTreeModel.selectedURL == nil)
            #expect(system.selectedRange == before)
            #expect(outline.jsonSelectedItemID == "$[255]")
            let sidebar = SidebarView(
                model: owner.model, outlineController: outline, fileTreeModel: owner.fileTreeModel,
                folderSearchModel: owner.folderSearchModel
            )
            _ = sidebar.handleSidebarReturn()
            try await waitFor { system.selectedRange == (text as NSString).range(of: "255") }
            #expect(coordinator.controllers.count == 1)
            #expect(system.text == text)
        }
    }

    @Test func collapsingOnALaterRangeKeepsTheParentVisibleWithoutAJump() async throws {
        let numbers = (0 ..< 255).map(String.init).joined(separator: ",")
        let text = #"{"a":[\#(numbers)],"b":[9919,7799],"tail":3}"#
        try await withEditor("page.json", text: text) { _, owner, system, _, _ in
            let window = try #require(owner.window)
            let outline = owner.outlineController
            let tab = try #require(owner.model.tabStore.activeTabID)
            owner.model.tabStore.setPreviewLayout(.defaultMode, for: tab)
            try await waitFor { !outline.jsonItems.isEmpty }
            outline.activateJSON("$.b[0]")
            let value = (text as NSString).range(of: "9919")
            try await waitFor { system.selectedRange == value }
            @MainActor func preview() -> NSTableView? {
                let right = system.textView.convert(system.textView.visibleRect, to: nil).maxX
                return outlineTable(in: window.contentView, after: right)
            }
            try await waitFor { preview()?.numberOfRows == 5 }
            let table = try #require(preview())
            try await waitFor { table.view(atColumn: 0, row: 1, makeIfNecessary: false) != nil }
            let cell = try #require(table.view(atColumn: 0, row: 1, makeIfNecessary: false))
            let region = cell.convert(cell.bounds, to: nil)
            let arrow = NSPoint(x: region.minX + 14 + 6, y: region.midY)
            try clickOutlineContent(at: arrow, window: window)
            try await waitFor { outline.jsonCollapsedItemIDs.contains("$.b") }
            #expect(outline.jsonSelectedItemID == "$.b")
            #expect(JSONOutlinePage(outline).index == 1)
            try await waitFor { preview()?.numberOfRows == 3 }
            #expect(system.selectedRange == value)
            #expect(system.text == text)
            #expect(!system.undoManager.canUndo)
        }
    }

    private func outlineTable(in view: NSView?, after edge: CGFloat) -> NSTableView? {
        guard let view, !view.isHiddenOrHasHiddenAncestor, !view.visibleRect.isEmpty else { return nil }
        if let table = view as? NSTableView, table.convert(table.visibleRect, to: nil).minX >= edge - 1 {
            return table
        }
        for child in view.subviews {
            if let table = outlineTable(in: child, after: edge) {
                return table
            }
        }
        return nil
    }

    @Test(arguments: ["json", "jsonSidebar", "md"])
    func disclosureDoesNotActivateTheTitle(_ format: String) async throws {
        let json = format != "md"
        let inPreview = format == "json"
        let text = json ? #"{"records":[10,20]}"# : "# Parent\n\n## Child\n"
        try await withEditor(json ? "toggle.json" : "toggle.md", text: text) { coordinator, owner, system, _, _ in
            let outline = owner.outlineController
            let window = try #require(owner.window)
            let tab = try #require(owner.model.tabStore.activeTabID)
            owner.model.tabStore.setPreviewLayout(.defaultMode, for: tab)
            try await waitFor { json ? !outline.jsonItems.isEmpty : !outline.items.isEmpty }
            let original = NSRange(location: 0, length: 0)
            system.selectedRange = original
            coordinator.focusOutline(in: owner)
            try await waitFor { window.firstResponder is NSTableView }
            let sidebar = try #require(window.firstResponder as? NSTableView)
            try await waitFor { sidebar.selectedRow >= 0 }
            @MainActor func preview() -> NSTableView? {
                let right = system.textView.convert(system.textView.visibleRect, to: nil).maxX
                return outlineTable(in: window.contentView, after: right)
            }
            if json {
                try await waitFor { preview()?.numberOfRows == 4 }
            }
            let table = try #require(inPreview ? preview() : sidebar)
            let row = inPreview ? 0 : table.selectedRow
            table.scrollRowToVisible(row)
            let frame = table.rect(ofRow: row)
            try await waitFor { table.visibleRect.intersects(frame) }
            // Both root rows start with a 12-point disclosure cell.
            // Use the live cell, excluding the list's outer gutter.
            try await waitFor { table.view(atColumn: 0, row: row, makeIfNecessary: false) != nil }
            let cell = try #require(table.view(atColumn: 0, row: row, makeIfNecessary: false))
            let region = cell.convert(cell.bounds, to: nil)
            let arrow = NSPoint(x: region.minX + 6, y: region.midY)
            try clickOutlineContent(at: arrow, window: window)
            try await waitFor {
                json ? !outline.jsonCollapsedItemIDs.isEmpty : !outline.collapsedItemIDs.isEmpty
            }
            try await waitFor { outline.pendingJumpLineRange == nil && outline.pendingJSONJumpSourceRange == nil }
            #expect(system.selectedRange == original)
            let target = (text as NSString).range(of: json ? text : "# Parent")
            try clickOutlineContent(at: NSPoint(x: region.midX, y: region.midY), window: window)
            try await waitFor { system.selectedRange == target }
            #expect(system.text.utf8.elementsEqual(text.utf8))
            #expect(!system.undoManager.canUndo)
        }
    }

    private func clickOutlineContent(at location: NSPoint, window: NSWindow) throws {
        let time = ProcessInfo.processInfo.systemUptime
        func event(_ type: NSEvent.EventType) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(
                with: type, location: location, modifierFlags: [], timestamp: time,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            ))
        }
        let down = try event(.leftMouseDown)
        let mouseUp = try event(.leftMouseUp)
        NSApp.postEvent(mouseUp, atStart: true)
        NSApp.postEvent(down, atStart: true)
    }
}
