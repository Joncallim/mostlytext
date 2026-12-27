import AppKit
@testable import EditorCore
import Testing

/// Intercept a single native scroll or clip read in the mounted reveal tests.
@MainActor
final class SourceRevealScrollView: NSScrollView {
    var onNextRead: (@MainActor () -> Void)?

    override var contentView: NSClipView {
        get {
            let action = onNextRead
            onNextRead = nil
            action?()
            return super.contentView
        }
        set { super.contentView = newValue }
    }
}

/// AppKit can tile a zero-sized clip again before the delayed frame pass.
/// Control one observation without changing its window or document view.
@MainActor
final class ReadingClipView: NSClipView {
    var pendingLayout = false
    var onRead: (@MainActor () -> Void)?

    var onConstraint: (@MainActor () -> Void)?

    override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
        let result = super.constrainBoundsRect(proposedBounds)
        let action = onConstraint
        onConstraint = nil
        action?()
        return result
    }

    override var bounds: NSRect {
        get {
            let action = onRead
            onRead = nil
            action?()
            return pendingLayout ? .zero : super.bounds
        }
        set { super.bounds = newValue }
    }
}

extension EditorSourceRevealTests {
    @Test("The restored split window reads the paragraph inside the new viewport")
    func restoredPixelsPublishTheLaidOutViewport() async throws {
        let row = "## Section 0000\r\n\r\n"
        try await withWindow(line: row, repetitions: 640) { system, scroll, _ in
            let coordinator = EditingAssistIntegrationSupport.makeCoordinator(system: system)
            let viewport = system.layoutManager.textViewportLayoutController
            viewport.layoutViewport()
            let selection = NSRange(location: 160 * row.utf16.count + 3, length: 12)
            system.selectedRange = selection
            let origin = system.contentStorage.documentRange.location
            var reports: [Int] = []
            var visibleAtReport: [Range<Int>] = []
            coordinator.onScrollChange = { offset in
                reports.append(offset)
                if let range = viewport.viewportRange {
                    let first = system.contentStorage.offset(from: origin, to: range.location)
                    let end = system.contentStorage.offset(from: origin, to: range.endLocation)
                    visibleAtReport.append(first ..< end)
                }
            }
            system.restoreReadingPosition(EditorViewportSnapshot(selectedRange: selection, scrollOffset: 6600))
            let request = try #require(system.readingRequest)
            // Perform the final restore synchronously, before the next display
            // can replace the old viewport or repair a premature report.
            try #require(system.canSettleReadingPosition())
            try #require(!system.applyPendingExternalViewport())
            system.applyPendingScrollOffset()
            system.finishReadingPosition(request)
            let reported = try #require(reports.first)
            #expect(reports.count == 1)
            #expect(visibleAtReport.first?.contains(reported) == true, "Top \(reported), layout \(visibleAtReport)")
            viewport.layoutViewport()
            scroll.layoutSubtreeIfNeeded()
            #expect(reported == system.topVisibleUTF16Offset)
            #expect(reported / row.utf16.count > 96)
            #expect(system.selectedRange == selection)
        }
    }
}

extension EditorSourceRevealTests {
    @Test("A restored Preview paragraph stays at the top after a font change", arguments: [120, 640])
    func restoredSourceSurvivesLayout(rows: Int) async throws {
        let row = "## Section 0000\r\n\r\n"
        try await withWindow(line: row, repetitions: rows) { system, scroll, _ in
            let coordinator = EditingAssistIntegrationSupport.makeCoordinator(system: system)
            let viewport = system.layoutManager.textViewportLayoutController
            viewport.layoutViewport()
            let selection = NSRange(location: 40 * row.utf16.count + 3, length: 12)
            system.selectedRange = selection
            let target = 80 * row.utf16.count
            var reports: [Int] = []
            var visibleAtReport: [Range<Int>] = []
            let origin = system.contentStorage.documentRange.location
            coordinator.onScrollChange = { offset in
                reports.append(offset)
                if let range = viewport.viewportRange {
                    let first = system.contentStorage.offset(from: origin, to: range.location)
                    let end = system.contentStorage.offset(from: origin, to: range.endLocation)
                    visibleAtReport.append(first ..< end)
                }
            }
            system.restoreReadingPosition(EditorViewportSnapshot(
                selectedRange: selection, scrollOffset: 1500,
                topVisibleUTF16Offset: target, topVisibleFragmentOffset: 0
            ))
            let request = try #require(system.readingRequest)
            var config = EditorConfiguration.default
            config.font = .monospacedSystemFont(ofSize: 15, weight: .regular)
            config.scrollsPastEnd = false
            system.apply(config)

            // No intervening display. A report based on an estimated
            // fragment can be right until the text view lays itself out.
            for _ in 0 ..< 2 {
                system.syncFrameHeightToContent()
                try #require(system.canSettleReadingPosition())
                try #require(system.applyPendingExternalViewport())
            }
            system.pendingExternalViewport = nil
            system.pendingExternalViewportRevision = nil
            system.finishReadingPosition(request)
            #expect(reports == [target])
            #expect(visibleAtReport.first?.contains(target) == true, "Layout \(visibleAtReport)")
            viewport.layoutViewport()
            scroll.layoutSubtreeIfNeeded()
            scroll.window?.displayIfNeeded()
            #expect(system.topVisibleUTF16Offset == target)
            #expect(system.selectedRange == selection)
        }
    }

    @Test("A new reading position takes over during the first bounds check")
    func newerReadingRequestDuringLayout() async throws {
        try await withWindow(line: "row\n", controlsBounds: true) { system, scroll, _ in
            let clip = try #require(scroll.contentView as? ReadingClipView)
            let selection = system.selectedRange
            let first = EditorViewportSnapshot(
                selectedRange: selection, scrollOffset: 250,
                topVisibleUTF16Offset: 400, topVisibleFragmentOffset: 0
            )
            let second = EditorViewportSnapshot(selectedRange: selection, scrollOffset: 320)
            system.restoreReadingPosition(first)
            try #require(system.pendingReadingPosition == first)
            clip.onRead = { system.restoreReadingPosition(second) }
            #expect(!system.canSettleReadingPosition())
            #expect(clip.onRead == nil)
            #expect(system.pendingReadingPosition == second)
            await system.frameSyncTask?.value
            #expect(!system.isRestoringReadingPosition)
            #expect(system.scrollOffset == 320)
        }
    }
}

extension EditorSourceRevealTests {
    enum LaterAction: CaseIterable {
        case restore, selection, replacement, detach
    }

    @Test("A queued paragraph check yields to newer input or a different pane", arguments: LaterAction.allCases)
    func supersedeAfterRestoring(_ action: LaterAction) async throws {
        let row = "## Section 0000\r\n\r\n"
        try await withWindow(line: row, repetitions: 120) { system, scroll, _ in
            let coordinator = EditingAssistIntegrationSupport.makeCoordinator(system: system)
            let selection = NSRange(location: 40 * row.utf16.count + 3, length: 12)
            system.selectedRange = selection
            system.restoreReadingPosition(EditorViewportSnapshot(
                selectedRange: selection, scrollOffset: 1500,
                topVisibleUTF16Offset: 80 * row.utf16.count, topVisibleFragmentOffset: 0
            ))
            await system.frameSyncTask?.value
            try #require(!system.isRestoringReadingPosition)
            try #require(system.topVisibleUTF16Offset == 80 * row.utf16.count)
            system.checkRestoredParagraph()
            let queued = try #require(system.restoredParagraph?.check)
            let later = EditorViewportSnapshot(selectedRange: selection, scrollOffset: 320)
            switch action {
            case .restore:
                scroll.onNextRead = { system.restoreReadingPosition(later) }
            case .selection:
                system.textView.setSelectedRange(NSRange(location: 0, length: 0))
            case .replacement:
                system.setText("new")
            case .detach:
                EditorView.dismantleNSView(scroll, coordinator: coordinator)
            }

            await queued.value
            #expect(system.restoredParagraph == nil)
            #expect(!system.isRestoringReadingPosition || action == .restore)
            if action == .restore {
                #expect(scroll.onNextRead == nil)
                await system.frameSyncTask?.value
                #expect(system.scrollOffset == 320)
            }
        }
    }
}
