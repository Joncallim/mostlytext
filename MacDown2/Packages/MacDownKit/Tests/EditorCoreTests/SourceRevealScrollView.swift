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
    var onScroll: (@MainActor () -> Void)?

    override func scroll(to point: NSPoint) {
        super.scroll(to: point)
        let action = onScroll
        onScroll = nil
        action?()
    }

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
            let position = scroll.contentView.bounds.origin
            try Self.invalidateStyles(#require(system.textView.textStorage))
            system.textView.needsLayout = true
            system.textView.layoutSubtreeIfNeeded()
            await system.restoredViewport?.check?.value
            #expect(scroll.contentView.bounds.origin == position)
            #expect(reports.last == system.topVisibleUTF16Offset)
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

    @Test("New input or a different pane supersedes a viewport check", arguments: LaterAction.allCases, [true, false])
    func supersedeAfterRestoring(_ action: LaterAction, pixels: Bool) async throws {
        let row = "## Section 0000\r\n\r\n"
        try await withWindow(line: row, repetitions: 120) { system, scroll, _ in
            let coordinator = EditingAssistIntegrationSupport.makeCoordinator(system: system)
            let selection = NSRange(location: 40 * row.utf16.count + 3, length: 12)
            system.selectedRange = selection
            system.restoreReadingPosition(EditorViewportSnapshot(
                selectedRange: selection, scrollOffset: 1500,
                topVisibleUTF16Offset: pixels ? nil : 80 * row.utf16.count, topVisibleFragmentOffset: pixels ? nil : 0
            ))
            await system.frameSyncTask?.value
            try #require(!system.isRestoringReadingPosition)
            if pixels {
                try #require(system.scrollOffset == 1500)
            } else {
                try #require(system.topVisibleUTF16Offset == 80 * row.utf16.count)
            }
            system.checkRestoredParagraph()
            let queued = try #require(system.restoredViewport?.check)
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
            #expect(system.restoredViewport == nil)
            #expect(!system.isRestoringReadingPosition || action == .restore)
            if action == .restore {
                #expect(scroll.onNextRead == nil)
                await system.frameSyncTask?.value
                #expect(system.scrollOffset == 320)
            }
        }
    }
}

extension EditorSourceRevealTests {
    enum Remeasurement: CaseIterable {
        case fragments, presentation, reporting
    }

    /// Let TextKit replace some estimates above the viewport, without
    /// moving the scroll view or editing the source.
    private static func measure(_ system: EditorTextSystem, row: String) {
        for line in stride(from: 0, to: 120, by: 6) {
            _ = system.layoutFragmentFrame(atUTF16Location: line * row.utf16.count)
        }
    }

    private static func invalidateStyles(_ storage: NSTextStorage) {
        storage.beginEditing()
        let range = NSRange(location: 0, length: storage.length)
        storage.edited(.editedAttributes, range: range, changeInLength: 0)
        storage.endEditing()
    }

    private static func place(_ position: EditorViewportSnapshot, in system: EditorTextSystem) throws
        -> EditorReadingRequest {
        system.restoreReadingPosition(position)
        let request = try #require(system.readingRequest)
        for _ in 0 ..< 2 {
            system.syncFrameHeightToContent()
            try #require(system.canSettleReadingPosition())
            try #require(system.applyPendingExternalViewport())
        }
        system.pendingExternalViewport = nil
        system.pendingExternalViewportRevision = nil
        return request
    }

    @Test("New text measurements cannot replace the restored paragraph", arguments: Remeasurement.allCases)
    func measurementsDuringReadingHandoff(_ stage: Remeasurement) async throws {
        let row = "## Section 0000\r\n\r\n"
        try await withWindow(line: row, repetitions: 120) { system, scroll, _ in
            let coordinator = EditingAssistIntegrationSupport.makeCoordinator(system: system)
            let source = system.text
            let selection = NSRange(location: 40 * row.utf16.count + 3, length: 12)
            let target = 80 * row.utf16.count
            system.selectedRange = selection
            let position = EditorViewportSnapshot(
                selectedRange: selection, scrollOffset: 1500, topVisibleUTF16Offset: target, topVisibleFragmentOffset: 0
            )
            let request = try Self.place(position, in: system)
            var reports: [Int] = []
            coordinator.onScrollChange = { offset in
                reports.append(offset)
                if stage == .reporting, reports.count == 1 {
                    Self.measure(system, row: row)
                }
            }
            switch stage {
            case .fragments:
                Self.measure(system, row: row)
            case .presentation:
                let storage = try #require(system.textView.textStorage)
                Self.invalidateStyles(storage)
            case .reporting:
                break
            }
            system.finishReadingPosition(request, anchor: position)
            scroll.layoutSubtreeIfNeeded()
            scroll.window?.displayIfNeeded()
            await system.restoredParagraph?.check?.value
            #expect(reports.first == target)
            #expect(reports.last == target)
            #expect(system.topVisibleUTF16Offset == target)
            #expect(system.selectedRange == selection)
            #expect(system.text.utf8.elementsEqual(source.utf8))
        }
    }

    @Test("Navigation during the reading handoff takes precedence", arguments: [false, true])
    func navigateDuringReadingHandoff(duringReport: Bool) async throws {
        let row = "## Section 0000\r\n\r\n"
        try await withWindow(line: row, repetitions: 120) { system, scroll, _ in
            let coordinator = EditingAssistIntegrationSupport.makeCoordinator(system: system)
            let selection = system.selectedRange
            let position = EditorViewportSnapshot(
                selectedRange: selection, scrollOffset: 1500,
                topVisibleUTF16Offset: 80 * row.utf16.count, topVisibleFragmentOffset: 0
            )
            system.restoreReadingPosition(position)
            let request = try #require(system.readingRequest)
            try #require(system.canSettleReadingPosition())
            try #require(system.applyPendingExternalViewport())
            system.pendingExternalViewport = nil
            system.pendingExternalViewportRevision = nil
            Self.measure(system, row: row)
            let next = EditorViewportSnapshot(selectedRange: selection, scrollOffset: 320)
            var reports: [Int] = []
            coordinator.onScrollChange = { offset in
                reports.append(offset)
                if duringReport, reports.count == 1 {
                    // The clip can move before a live-scroll notification.
                    scroll.contentView.scroll(to: NSPoint(x: 0, y: 320))
                }
            }
            if !duringReport {
                scroll.onNextRead = { system.restoreReadingPosition(next) }
            }
            system.finishReadingPosition(request, anchor: position)
            if duringReport {
                #expect(reports == [80 * row.utf16.count])
                await system.restoredParagraph?.check?.value
            } else {
                #expect(reports.isEmpty)
                #expect(system.pendingReadingPosition == next)
                await system.frameSyncTask?.value
            }
            #expect(system.restoredParagraph == nil)
            #expect(!system.isRestoringReadingPosition)
            #expect(system.scrollOffset == 320)
            #expect(system.selectedRange == selection)
        }
    }

    @Test("A native clamp or restyling during placement keeps the chosen line", arguments: [false, true])
    func movementDuringPlacement(contraction: Bool) async throws {
        let row = "## Section 0000\r\n\r\n"
        try await withWindow(line: row, controlsBounds: true, repetitions: 120) { system, scroll, _ in
            let coordinator = EditingAssistIntegrationSupport.makeCoordinator(system: system)
            let clip = try #require(scroll.contentView as? ReadingClipView)
            defer {
                clip.onRead = nil
                clip.onScroll = nil
            }
            let selection = NSRange(location: 40 * row.utf16.count + 3, length: 12)
            let target = 104 * row.utf16.count
            system.selectedRange = selection
            let position = EditorViewportSnapshot(
                selectedRange: selection, scrollOffset: 1500, topVisibleUTF16Offset: target, topVisibleFragmentOffset: 0
            )
            let request = try Self.place(position, in: system)
            var reports: [Int] = []
            coordinator.onScrollChange = { reports.append($0) }
            let bounds = clip.bounds
            let size = system.textView.frame.size
            var changed = false
            if contraction {
                // Between capturing the origin and the first measurement,
                // let AppKit move the clip to a temporary page limit.
                clip.onRead = {
                    clip.onRead = {
                        system.textView.setFrameSize(NSSize(width: size.width, height: bounds.maxY - 114))
                        let limit = clip.constrainBoundsRect(bounds).minY
                        changed = limit < bounds.minY && abs(clip.bounds.minY - limit) <= 1
                        system.textView.setFrameSize(size)
                    }
                }
            } else {
                Self.measure(system, row: row)
                let storage = try #require(system.textView.textStorage)
                clip.onScroll = {
                    changed = true
                    Self.invalidateStyles(storage)
                }
            }
            system.finishReadingPosition(request, anchor: position)
            await system.restoredParagraph?.check?.value
            #expect(changed)
            #expect(reports == [target])
            #expect(system.topVisibleUTF16Offset == target)
            #expect(system.selectedRange == selection)
        }
    }
}
