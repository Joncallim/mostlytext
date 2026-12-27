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
