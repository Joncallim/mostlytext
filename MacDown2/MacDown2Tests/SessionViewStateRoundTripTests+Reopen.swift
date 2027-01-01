import AppKit
import EditorCore
import FileCore
import Foundation
@testable import MacDown2
import Testing
import Workspace

extension SessionViewStateRoundTripTests {
    private struct ReadingPlace {
        let selection: NSRange
        let top: Int
        let offset: CGFloat
        let extent: NSSize
        let displacement: CGFloat
    }

    private static var mixedLines: String {
        (1 ... 202).map { row in
            var text = "Row \(row)"
            if row == 185 {
                text = "## Locate here"
            }
            if row == 187 {
                text = "Clear marker Q" + String(repeating: "word ", count: 36) + "tail"
            }
            return text + (row.isMultiple(of: 3) ? "\r\n" : "\n")
        }.joined()
    }

    enum ReadingCase: CaseIterable {
        case splitEnd, splitMiddle, singleEnd
    }

    @Test(arguments: ReadingCase.allCases)
    func reopenAfterTabGroupingPreservesTheReadersPlace(_ scenario: ReadingCase) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = Self.mixedLines
        try #require(source.utf8.count == 1773)
        let recovery = RecoveryBuffer(recoveryDirectory: directory.appendingPathComponent("Recovery"))
        let id = UUID()
        defer {
            UserDefaults.standard.removePersistentDomain(forName: id.uuidString)
            UserDefaults.standard.removePersistentDomain(forName: id.uuidString + ".reading")
        }
        let sessions = MemorySessionStore()
        let first = directory.appendingPathComponent("First.md")
        let last = directory.appendingPathComponent("Ruler.md")
        try Data("First".utf8).write(to: first)
        try Data(source.utf8).write(to: last)
        let original = WorkspaceSession(tabs: [
            TabRecord(id: UUID(), fileURL: first, previewLayout: .editorOnly),
            TabRecord(id: id, fileURL: last, cursorPosition: source.utf16.count, selectionLength: 0,
                      previewLayout: scenario == .singleEnd ? .editorOnly : .split(fraction: 0.5)),
        ], activeTabID: id)
        sessions.session = original
        let saved = try await reopenAndRead(sessions, recovery, id, scenario, previous: nil)
        let published = try #require(sessions.session)
        #expect(published.tabs.map(\.id) == original.tabs.map(\.id))
        #expect(published.activeTabID == id)
        let second = MemorySessionStore()
        let data = try JSONEncoder().encode(published)
        let admitted = WorkspaceSessionAdmission.decode(data)
        let reloaded = try #require(admitted.session)
        second.session = reloaded
        _ = try await reopenAndRead(second, recovery, id, scenario, previous: saved)
        #expect(try Data(contentsOf: last) == Data(source.utf8))
    }

    private func reopenAndRead(
        _ sessions: MemorySessionStore, _ recovery: RecoveryBuffer, _ id: UUID, _ scenario: ReadingCase,
        previous: ReadingPlace?
    ) async throws -> ReadingPlace {
        let workspace = try #require(WorkspaceStateStore(workspaceDomain: id.uuidString))
        let coordinator = makeCoordinator(sessions: sessions, recovery: recovery, workspace: workspace)
        defer {
            for controller in coordinator.controllers.reversed() {
                MathPreviewLiveSourceTests.dispose(.init(coordinator: coordinator, controller: controller,
                                                         tabID: controller.model.tabStore.activeTabID ?? id))
            }
        }
        NSApp.activate()
        await coordinator.restoreSession(createsUntitledWhenEmpty: false)
        try #require(coordinator.controllers.count == 2)
        let owner = try #require(coordinator.controllers.last)
        let editor = try #require(owner.editorStore.existingSystem(for: id.uuidString))
        let window = try #require(owner.window)
        window.setContentSize(NSSize(width: 860, height: 470))
        try await settleReadingWindow(window, editor)
        let scroll = try #require(editor.textView.enclosingScrollView)
        if previous == nil {
            let bottom = editor.textView.frame.height - scroll.contentSize.height
            try #require(bottom > 2000)
            editor.scrollOffset = scenario == .splitMiddle ? floor(bottom / 2) : bottom
            try await settleReadingWindow(window, editor)
        }
        try #require(window.tabGroup?.selectedWindow === window)
        try #require(NSApp.keyWindow === window)
        let place = try ReadingPlace(selection: editor.selectedRange, top: editor.topVisibleUTF16Offset,
                                     offset: editor.scrollOffset, extent: scroll.contentSize,
                                     displacement: #require(editor.viewportSnapshot().topVisibleFragmentOffset))
        try checkReadingPlace(place, previous: previous, editor: editor, scenario: scenario)
        #expect(await coordinator.saveSessionResult().persisted)
        let record = try #require(sessions.session?.tabs.first(where: { $0.id == id }))
        #expect(record.cursorPosition == place.selection.location)
        let saved = try #require(record.scrollOffset)
        #expect(abs(saved - Double(place.offset)) < 1)
        await coordinator.cancelAndDrainScheduledSessionSaveForTermination()
        return place
    }

    private func checkReadingPlace(
        _ place: ReadingPlace, previous: ReadingPlace?, editor: EditorTextSystem, scenario: ReadingCase
    ) throws {
        let source = Self.mixedLines
        #expect(editor.text.utf8.elementsEqual(source.utf8))
        #expect(place.selection == NSRange(location: source.utf16.count, length: 0))
        #expect(place.top > 0)
        let last = (source as NSString).range(of: "Row 202")
        let visible = try #require(editor.visibleUTF16Range)
        #expect(NSLocationInRange(last.location, visible) == (scenario != .splitMiddle))
        if let previous {
            #expect(place.selection == previous.selection)
            #expect(place.extent == previous.extent)
            #expect(place.top == previous.top)
            // TextKit estimates the absolute height above the viewport.
            // Require the actual source and local displacement. At the end
            // the clip can run out of scrollable height before that target.
            let bottom = editor.textView.frame.height - place.extent.height
            let clamped = scenario != .splitMiddle && abs(place.offset - bottom) < 1
                && place.displacement < previous.displacement
            #expect(abs(place.displacement - previous.displacement) < 1 || clamped)
        }
    }

    func settleReadingWindow(_ window: NSWindow, _ editor: EditorTextSystem) async throws {
        var seen = CGRect.null
        var offset = CGFloat(-1)
        var stable = 0
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while ContinuousClock.now < deadline {
            window.contentView?.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            let frame = editor.textView.frame
            if editor.textView.window === window, frame.height > 2000, frame == seen, offset == editor.scrollOffset {
                stable += 1
                if stable == 20 {
                    return
                }
            } else {
                stable = 0
                seen = frame
                offset = editor.scrollOffset
            }
            try await Task.sleep(for: .milliseconds(15))
        }
        try #require(stable >= 20)
    }
}

/// The real editor restores with its native scrollbar. Install a passive
/// stand-in only at the point where the test needs to deliver a knob action.
extension SessionViewStateRoundTripTests {
    private final class ReadingScroller: NSScroller {
        override static var isCompatibleWithOverlayScrollers: Bool {
            true
        }

        private var dragging = false
        private(set) var receivedScroll = false

        @objc func noteLiveScroll(_: Notification) {
            receivedScroll = true
        }

        override var hitPart: NSScroller.Part {
            dragging ? .knob : super.hitPart
        }

        func drag() throws {
            let move = try #require(action)
            doubleValue = 0.25
            dragging = true
            defer { dragging = false }
            try #require(sendAction(move, to: target))
        }
    }

    func requireReadingAnchor(_ editor: EditorTextSystem, target: Int, last: @autoclosure () -> Int?) throws {
        let scroll = try #require(editor.textView.enclosingScrollView)
        try #require(!editor.isRestoringReadingPosition)
        let top = editor.topVisibleUTF16Offset
        let reported = last()
        try #require(top == target, """
        Fragment \(String(describing: editor.viewportSnapshot().topVisibleUTF16Offset)),
        report \(String(describing: reported)),
        scroll \(scroll.frame), clip \(scroll.contentView.bounds), text \(editor.textView.frame),
        style \(scroll.scrollerStyle.rawValue)
        """)
        try #require(reported == target)
    }

    func dragReadingKnob(
        in scroll: NSScrollView, window: NSWindow, editor: EditorTextSystem, verifyAnchor: () throws -> Void
    ) async throws {
        let original = try #require(scroll.verticalScroller)
        let clip = scroll.contentView.bounds
        let style = scroll.scrollerStyle
        let control = ReadingScroller(frame: original.frame)
        control.controlSize = original.controlSize
        control.scrollerStyle = style
        // Even with unchanged bounds, a live scroll would cancel the
        // restored reading position before the intended user action.
        let center = NotificationCenter.default
        center.addObserver(control, selector: #selector(ReadingScroller.noteLiveScroll(_:)),
                           name: NSScrollView.didLiveScrollNotification, object: scroll)
        defer { center.removeObserver(control, name: NSScrollView.didLiveScrollNotification, object: scroll) }
        scroll.verticalScroller = control
        try await settleReadingWindow(window, editor)
        try #require(scroll.verticalScroller === control)
        try #require(scroll.scrollerStyle == style)
        try #require(scroll.contentView.bounds == clip)
        try verifyAnchor()
        try #require(!control.receivedScroll)
        try control.drag()
    }
}
