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

    @Test(arguments: ["json", "md"])
    func disclosureDoesNotActivateTheTitle(_ format: String) async throws {
        let json = format == "json"
        let text = json ? #"{"records":[10,20]}"# : "# Parent\n\n## Child\n"
        try await withEditor("toggle." + format, text: text) { coordinator, owner, system, _, _ in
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
            let table = try #require(json ? preview() : sidebar)
            let row = json ? 0 : table.selectedRow
            table.scrollRowToVisible(row)
            let frame = table.rect(ofRow: row)
            try await waitFor { table.visibleRect.intersects(frame) }
            let region = table.convert(frame, to: nil)
            let arrow = try await disclosureCenter(in: region, table: table, window: window)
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

    private func disclosureCenter(in region: NSRect, table: NSTableView, window: NSWindow) async throws -> NSPoint {
        @MainActor func disclosure() -> NSPoint? {
            for case let node as any NSAccessibilityProtocol in HeadingNativeHarness.nodes(in: table)
                where node.accessibilityRole() == .button {
                let bounds = window.convertFromScreen(node.accessibilityFrame())
                let center = NSPoint(x: bounds.midX, y: bounds.midY)
                if region.contains(center) {
                    return center
                }
            }
            return nil
        }
        try await waitFor { disclosure() != nil }
        return try #require(disclosure())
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
