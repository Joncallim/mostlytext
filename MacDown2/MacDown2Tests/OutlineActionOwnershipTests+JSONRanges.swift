import AppKit
import EditorCore
import JSONSupport
@testable import MacDown2
import OutlineUI
import SwiftUI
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
        try await withEditor("toggle." + format, text: text) { _, owner, system, _, _ in
            let outline = owner.outlineController
            try await waitFor { json ? !outline.jsonItems.isEmpty : !outline.items.isEmpty }
            let row: AnyView
            if json {
                let item = try #require(outline.jsonItems.first)
                row = AnyView(JSONOutlineRowView(item: item, depth: 0, outlineController: outline))
            } else {
                let item = try #require(outline.items.first)
                row = AnyView(OutlineRowView(item: item, depth: 0, outlineController: outline))
            }
            let host = NSHostingView(rootView: row.frame(width: 200, height: 32))
            let panel = NSWindow(contentRect: NSRect(x: 60, y: 100, width: 200, height: 32),
                                 styleMask: [.titled], backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            panel.contentView = host
            defer { panel.close() }
            panel.makeKeyAndOrderFront(nil)
            try await waitFor { panel.isKeyWindow && !host.visibleRect.isEmpty }
            let original = NSRange(location: 3, length: 0)
            system.selectedRange = original
            try clickOutlineContent(at: 6, in: host, window: panel)
            try await waitFor {
                json ? !outline.jsonCollapsedItemIDs.isEmpty : !outline.collapsedItemIDs.isEmpty
            }
            // A completed click must leave the insertion point alone. A
            // positive title click on the same row still has to navigate.
            try await waitFor { outline.pendingJumpLineRange == nil && outline.pendingJSONJumpSourceRange == nil }
            #expect(system.selectedRange == original)
            #expect(outline.jsonSelectedItemID == nil && outline.selectedItemID == nil)
            let target = (text as NSString).range(of: json ? text : "# Parent")
            if !panel.isKeyWindow {
                panel.makeKeyAndOrderFront(nil)
            }
            try await waitFor { panel.isKeyWindow }
            try clickOutlineContent(at: 100, in: host, window: panel)
            try await waitFor { system.selectedRange == target }
            #expect(system.text.utf8.elementsEqual(text.utf8))
            #expect(!system.undoManager.canUndo)
        }
    }

    private func clickOutlineContent(at offset: CGFloat, in view: NSView, window: NSWindow) throws {
        let location = view.convert(NSPoint(x: offset, y: view.bounds.midY), to: nil)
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
