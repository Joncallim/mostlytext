import AppKit
import EditorCore
import FileCore
@testable import MacDown2
import OutlineUI
import Testing

extension OutlineActionOwnershipTests {
    @Test func theFirstKeyLandsOnTheVisibleFirstLine() async throws {
        let prefix = "# A\u{301} tree 🌲\n\n"
        let original = prefix + String(repeating: "ordinary line\n", count: 316)
        try await withEditor("first.md", text: original) { _, owner, system, _, _ in
            let window = try #require(owner.window)
            try #require(window.makeFirstResponder(system.textView))
            try await waitFor { system.textView.visibleRect.height > 0 && window.isKeyWindow }
            try #require(window.firstResponder === system.textView)
            try await waitFor { (system.visibleUTF16Range?.length ?? 0) > 0 }
            try #require(system.visibleUTF16Range?.location == 0)
            try #require(system.topVisibleUTF16Offset == 0)
            try #require(!system.undoManager.canUndo)
            let before = system.selectedRange
            let key = try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: "z", charactersIgnoringModifiers: "z",
                isARepeat: false, keyCode: 6
            ))
            window.sendEvent(key)
            try await waitFor { system.text.utf16.count == original.utf16.count + 1 }
            #expect(before == NSRange(location: 0, length: 0))
            #expect(system.text.utf8.elementsEqual(("z" + original).utf8))
            #expect(system.selectedRange == NSRange(location: 1, length: 0))
            let visible = try #require(system.visibleUTF16Range)
            #expect(visible.length > 0)
            #expect(visible.location == 0)
            #expect(system.topVisibleUTF16Offset == 0)
            #expect(owner.model.activeDocument?.text.utf8.elementsEqual(system.text.utf8) == true)
        }
    }

    enum RowAction: CaseIterable, Sendable {
        case center, top, bottom, firstTop, firstBottom, returnKey
        case upperEdge, lowerEdge, firstUpperEdge, firstLowerEdge, arrowsThenReturn

        var startsOnAnotherRow: Bool {
            self == .firstTop || self == .firstBottom || self == .firstUpperEdge || self == .firstLowerEdge
        }
    }

    @Test(arguments: ["md", "json"], RowAction.allCases)
    func outlineRowsRespondAboveAndBelowTheTitle(_ format: String, action: RowAction) async throws {
        let json = format == "json"
        let source = json ? #"{"Apple":41,"Orchard":"bright"}"# : "# Orchard\n\n# Harbour\n"
        let expected = (source as NSString).range(of: json ? #""bright""# : "# Harbour")
        try await withEditor("row." + format, text: source) { coordinator, owner, system, _, _ in
            let window = try #require(owner.window)
            let outline = owner.outlineController
            owner.model.sidebarVisible = true
            try await waitFor { json ? !outline.jsonItems.isEmpty : outline.items.count == 2 }
            system.selectedRange = NSRange(location: 0, length: 0)
            coordinator.focusOutline(in: owner)
            try await waitFor { window.firstResponder is NSTableView }
            let table = try #require(window.firstResponder as? NSTableView)
            try await waitFor { table.selectedRow >= 0 }
            let start = table.selectedRow
            let startHeading = outline.selectedItemID
            let startValue = outline.jsonSelectedItemID
            if json {
                outline.jsonSelectedItemID = "$.Orchard"
            } else {
                outline.selectedItemID = outline.items.last?.id
            }
            try await waitFor { table.selectedRow != start && table.selectedRow >= 0 }
            let row = table.selectedRow
            table.scrollRowToVisible(row)
            try await waitFor { table.visibleRect.contains(table.rect(ofRow: row)) }
            if action.startsOnAnotherRow {
                outline.selectedItemID = startHeading
                outline.jsonSelectedItemID = startValue
                try await waitFor { table.selectedRow == start }
            }
            if action == .arrowsThenReturn {
                try pressArrow(upward: true, in: window, on: table)
                try await waitFor { table.selectedRow == row - 1 }
                try #require(system.selectedRange == NSRange(location: 0, length: 0))
                try pressArrow(upward: false, in: window, on: table)
                try await waitFor { table.selectedRow == row }
            }
            // Switching rows without a click should leave the insertion point alone.
            try #require(system.selectedRange == NSRange(location: 0, length: 0))
            try activate(action, in: window, table: table, row: row)
            try await waitFor { table.selectedRow == row }
            try await waitFor { system.selectedRange == expected }
            #expect(system.text.utf8.elementsEqual(source.utf8))
            #expect(owner.model.activeDocument?.state == .clean)
            #expect(!system.undoManager.canUndo)
        }
    }

    func pressReturn(in window: NSWindow, on table: NSTableView) throws {
        try #require(window.isKeyWindow && window.firstResponder === table)
        let key = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
            isARepeat: false, keyCode: 36
        ))
        window.sendEvent(key)
    }

    private func pressArrow(upward: Bool, in window: NSWindow, on table: NSTableView) throws {
        try #require(window.isKeyWindow && window.firstResponder === table)
        let character = upward ? "\u{F700}" : "\u{F701}"
        let key = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [.function, .numericPad],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
            characters: character, charactersIgnoringModifiers: character, isARepeat: false, keyCode: upward ? 126 : 125
        ))
        window.sendEvent(key)
    }

    private func activate(_ action: RowAction, in window: NSWindow, table: NSTableView, row: Int) throws {
        try #require(window.isKeyWindow && table.window === window)
        let frame = table.rect(ofRow: row)
        // The outer three points belong to the native row even when the title is inset.
        let clickY: CGFloat
        switch action {
        case .center: clickY = frame.midY
        case .top, .firstTop: clickY = frame.minY + frame.height * 0.18
        case .bottom, .firstBottom: clickY = frame.minY + frame.height * 0.82
        case .upperEdge, .firstUpperEdge: clickY = frame.minY + 3
        case .lowerEdge, .firstLowerEdge: clickY = frame.maxY - 3
        case .returnKey, .arrowsThenReturn: return try pressReturn(in: window, on: table)
        }
        let point = CGPoint(x: frame.midX, y: clickY)
        try #require(table.visibleRect.contains(point) && table.row(at: point) == row)
        let location = table.convert(point, to: nil)
        let time = ProcessInfo.processInfo.systemUptime
        func event(_ type: NSEvent.EventType) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(
                with: type, location: location, modifierFlags: [], timestamp: time,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            ))
        }
        let mouseDown = try event(.leftMouseDown)
        let mouseUp = try event(.leftMouseUp)
        // Allow the native table's tracking loop to consume the matching up.
        NSApp.postEvent(mouseUp, atStart: true)
        NSApp.postEvent(mouseDown, atStart: true)
    }
}
