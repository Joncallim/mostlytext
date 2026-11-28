import AppKit
import Foundation
import Testing

extension SecuredMarkdownViewportTests {
    func primeTallPosition(
        _ scroll: NSScrollView, viewportHeight: Double, recorder: ViewportResourceRecorder, host: NSView
    ) async throws -> (height: Double, offset: CGFloat) {
        let tallHeight = try await measuredHeight(
            at: 1, above: viewportHeight, recorder: recorder, host: host, scroll: scroll
        )
        #expect(tallHeight > viewportHeight)
        let withinBlockOffset = (tallHeight - viewportHeight) / 2
        let desiredOffset = recorder.controller.blockHeights[0, default: 0] + withinBlockOffset
        scroll.contentView.scroll(to: NSPoint(x: 0, y: CGFloat(desiredOffset)))
        scroll.reflectScrolledClipView(scroll.contentView)
        let priorOffset = try await settledViewportOffset(scroll, host: host, near: CGFloat(desiredOffset))
        #expect(abs(Double(priorOffset) - desiredOffset) < 20)
        recorder.controller.previewDirectContentOffsetDidChange(Double(priorOffset))
        let echoLine = try #require(recorder.controller.targetSourceLine)
        recorder.controller.targetSourceLine = nil
        recorder.controller.editorDidScroll(toLine: echoLine)
        recorder.controller.targetPreviewFraction = nil
        return (tallHeight, priorOffset)
    }

    func measuredHeight(
        at index: Int, above minimum: Double, recorder: ViewportResourceRecorder, host: NSView,
        scroll: NSScrollView
    ) async throws -> Double {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        var priorHeight = 0.0
        var priorContentHeight = 0.0
        var stableCount = 0
        while ContinuousClock.now < deadline {
            host.layoutSubtreeIfNeeded()
            let height = recorder.controller.blockHeights[index, default: 0]
            let contentHeight = Double(scroll.documentView?.bounds.height ?? 0)
            if height > minimum, contentHeight > minimum,
               abs(height - priorHeight) < 1, abs(contentHeight - priorContentHeight) < 1 {
                stableCount += 1
                if stableCount >= 12 {
                    return height
                }
            } else {
                stableCount = 0
            }
            priorHeight = height
            priorContentHeight = contentHeight
            try await Task.sleep(for: .milliseconds(20))
        }
        let height = try #require(recorder.controller.blockHeights[index])
        Issue.record("Tall Preview layout did not settle: block=\(height), content=\(priorContentHeight)")
        throw CocoaError(.coderInvalidValue)
    }
}
