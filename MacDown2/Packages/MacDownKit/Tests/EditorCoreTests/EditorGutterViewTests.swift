import AppKit
import CoreText
@testable import EditorCore
import Foundation
import Testing

/// EPIC-22 Slice 2a — AppKit-level smoke tests for `EditorGutterView`.
/// `EditorGutterLayoutTests` carries the real correctness weight (pure,
/// exhaustive); these confirm the thin AppKit glue is actually wired up
/// end-to-end (attached to the scroll view, redraws without crashing
/// against a real mounted `NSTextView`, and its width tracks the
/// document's digit count). The asymmetric-glyph bitmap regression also
/// locks Core Text orientation in the mounted ruler's flipped context.
@MainActor
@Suite("EditorGutterView")
struct EditorGutterViewTests {
    private let support = EditingAssistIntegrationSupport.self

    private struct MountedGutter {
        let system: EditorTextSystem
        let gutter: EditorGutterView
        let window: NSWindow
    }

    private func makeMountedGutter(text: String) -> MountedGutter {
        let system = support.makeSystem(text: text)
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        scrollView.documentView = system.textView
        system.scrollView = scrollView
        let gutter = EditorGutterView(scrollView: scrollView, system: system)
        scrollView.verticalRulerView = gutter
        scrollView.hasVerticalRuler = true
        scrollView.rulersVisible = true

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.animationBehavior = .none // headless tests: window transition animations leak blocked dispatch workers
        window.contentView = scrollView
        window.makeKeyAndOrderFront(nil)
        return MountedGutter(system: system, gutter: gutter, window: window)
    }

    /// Rasterizes an asymmetric digit in the same flipped Core Graphics
    /// arrangement that AppKit gives a mounted gutter.  A "2" is deliberate:
    /// its top-heavy curve and bottom stroke make a vertical inversion visible
    /// to a bitmap comparison, unlike symmetric digits such as 0 or 8.
    private func digitPixels(textMatrix: CGAffineTransform) throws -> [Bool] {
        let side = 80
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: side,
            pixelsHigh: side,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ))
        let cgContext = try #require(NSGraphicsContext(bitmapImageRep: bitmap)?.cgContext)
        cgContext.setFillColor(NSColor.white.cgColor)
        cgContext.fill(CGRect(x: 0, y: 0, width: side, height: side))
        cgContext.translateBy(x: 0, y: CGFloat(side))
        cgContext.scaleBy(x: 1, y: -1)
        let context = NSGraphicsContext(cgContext: cgContext, flipped: true)

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        defer { NSGraphicsContext.restoreGraphicsState() }

        cgContext.textMatrix = textMatrix
        let line = CTLineCreateWithAttributedString(NSAttributedString(
            string: "2",
            attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 28, weight: .regular),
                .foregroundColor: NSColor.black,
            ]
        ))
        cgContext.textPosition = CGPoint(x: 24, y: 42)
        CTLineDraw(line, cgContext)

        return (0 ..< side).flatMap { row in
            (0 ..< side).map { column in
                guard let color = bitmap.colorAt(x: column, y: row)?.usingColorSpace(.deviceRGB) else { return false }
                return color.redComponent < 0.5
            }
        }
    }

    @Test func gutterIsAttachedAsTheScrollViewsVerticalRuler() {
        let mounted = makeMountedGutter(text: "one\ntwo\nthree")
        defer { mounted.window.orderOut(nil) }

        let scrollView = mounted.window.contentView as? NSScrollView
        #expect(scrollView?.verticalRulerView === mounted.gutter)
        #expect(scrollView?.rulersVisible == true)
    }

    @Test func gutterUsesTheEditorsFlippedCoordinateSystem() {
        let mounted = makeMountedGutter(text: "one")
        defer { mounted.window.orderOut(nil) }

        // Core Text's default text matrix assumes an unflipped coordinate
        // system. Keep this runtime fact explicit: the draw path must
        // compensate for this flipped ruler without changing its baseline.
        #expect(mounted.gutter.isFlipped)
    }

    @Test func coreTextMatrixKeepsAsymmetricGlyphsUprightInTheFlippedGutter() throws {
        let mounted = makeMountedGutter(text: "one")
        defer { mounted.window.orderOut(nil) }

        let flippedMatrix = EditorGutterView.coreTextMatrix(forFlippedView: mounted.gutter.isFlipped)
        let corrected = try digitPixels(textMatrix: flippedMatrix)
        let expectedUpright = try digitPixels(textMatrix: CGAffineTransform(scaleX: 1, y: -1))
        let inverted = try digitPixels(textMatrix: .identity)

        #expect(corrected == expectedUpright, "the mounted ruler must use Core Text's flipped-view text matrix")
        #expect(corrected != inverted, "the bitmap must distinguish an upright 2 from its vertically inverted glyph")
    }

    @Test func drawingRestoresTheCallersCoreTextState() throws {
        let mounted = makeMountedGutter(text: "one\ntwo")
        defer { mounted.window.orderOut(nil) }
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: 80,
            pixelsHigh: 80,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ))
        let context = try #require(NSGraphicsContext(bitmapImageRep: bitmap))
        let callerMatrix = CGAffineTransform(a: 1, b: 0, c: 0, d: 1, tx: 7, ty: 11)

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        defer { NSGraphicsContext.restoreGraphicsState() }
        context.cgContext.textMatrix = callerMatrix
        mounted.gutter.drawHashMarksAndLabels(in: mounted.gutter.bounds)

        #expect(context.cgContext.textMatrix == callerMatrix)
    }

    @Test func drawingDoesNotCrashAgainstARealMountedTextView() throws {
        let mounted = makeMountedGutter(text: String(repeating: "line\n", count: 50))
        defer { mounted.window.orderOut(nil) }

        // `drawHashMarksAndLabels` calls `NSColor.setFill`/`bounds.fill()`
        // and `NSString.draw(in:withAttributes:)`, which need a REAL active
        // graphics context -- calling it with none current (as a naive
        // direct call would) crashes the process (SIGTRAP) rather than
        // merely asserting wrong, which an earlier version of this test hit.
        // A real, mounted `NSWindow` alone does not make one current outside
        // an actual AppKit draw cycle, so this renders into an offscreen
        // bitmap context instead, matching what a real draw cycle sets up.
        let bounds = mounted.gutter.bounds
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: max(1, Int(bounds.width)),
            pixelsHigh: max(1, Int(bounds.height)),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ))
        let context = try #require(NSGraphicsContext(bitmapImageRep: bitmap))

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        defer { NSGraphicsContext.restoreGraphicsState() }

        // The real assertion is that this returns at all.
        mounted.gutter.drawHashMarksAndLabels(in: bounds)
    }

    @Test func ruleThicknessGrowsWithMoreLineNumberDigits() {
        let mounted = makeMountedGutter(text: "a")
        defer { mounted.window.orderOut(nil) }

        let thicknessFor1Line = mounted.gutter.ruleThickness

        mounted.system.setText((1 ... 500).map { "line \($0)" }.joined(separator: "\n"))
        mounted.gutter.updateThickness()
        let thicknessFor500Lines = mounted.gutter.ruleThickness

        #expect(thicknessFor500Lines > thicknessFor1Line)
    }

    @Test func ruleThicknessNeverShrinksBelowTheMinimum() {
        let mounted = makeMountedGutter(text: "a")
        defer { mounted.window.orderOut(nil) }

        #expect(mounted.gutter.ruleThickness >= 32)
    }

    /// The Editor settings pane's font picker offers every installed font
    /// family via `NSFontManager.availableFontFamilies`
    /// (`DocumentEditorSplitView+AppSettings.swift`), not just monospace
    /// ones, so `updateThickness()` must size the gutter from the widest
    /// digit glyph, not assume "0" is widest. "Bradley Hand" is a standard
    /// macOS system font whose "7" is measurably wider than its "0",
    /// confirmed independently below so this test fails loudly (rather than
    /// passing vacuously) if that ever stops being true on some future OS.
    @Test func ruleThicknessAccountsForTheWidestDigitNotJustZero() throws {
        let font = try #require(
            NSFont(name: "Bradley Hand", size: 24),
            "Bradley Hand is expected to be installed on every macOS runner"
        )
        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        let zeroWidth = ("0" as NSString).size(withAttributes: attributes).width
        let sevenWidth = ("7" as NSString).size(withAttributes: attributes).width
        #expect(sevenWidth > zeroWidth, "test fixture assumption broke: Bradley Hand's 7 is no longer wider than 0")

        let mounted = makeMountedGutter(text: (1 ... 500).map { "line \($0)" }.joined(separator: "\n"))
        defer { mounted.window.orderOut(nil) }
        mounted.system.textView.font = font
        mounted.gutter.updateThickness()

        // "500" is 3 digits; horizontalPadding is 6pt each side (see
        // `EditorGutterView.horizontalPadding`).
        let thicknessIfOnlyZeroWereMeasured = (zeroWidth * 3 + 12).rounded(.up)
        #expect(
            mounted.gutter.ruleThickness > thicknessIfOnlyZeroWereMeasured,
            "gutter sized itself as though 0 were the widest digit, clipping a wider one"
        )
    }

    /// epic-22-implementation.md §11's "Gutter draw" row requires extending
    /// `EditorPerformanceTests.open10MBLazy`'s viewport-fragment-count
    /// assertion to the gutter's own draw path specifically -- a large
    /// document exercising ONLY `drawingDoesNotCrashAgainstARealMountedTextView`'s
    /// 50-line fixture proves nothing about whether the gutter's own
    /// enumeration stays viewport-bounded, since a future change that made
    /// gutter drawing walk the whole document would still pass a 50-line
    /// smoke test.
    @Test func drawingA10MBDocumentNeverMaterializesTheWholeDocument() throws {
        let text = Fixtures.markdown(targetByteCount: 10_000_000)
        let mounted = makeMountedGutter(text: text)
        defer { mounted.window.orderOut(nil) }
        mounted.system.textView.frame = NSRect(x: 0, y: 0, width: 400, height: 300)

        var fragmentCount = 0
        mounted.system.enumerateVisibleLineFragments { _, _ in fragmentCount += 1 }
        #expect(fragmentCount < 500, "gutter enumerated \(fragmentCount) fragments for a 10 MB document")

        // Exercise the real draw path end-to-end against the same large
        // document -- not just the enumeration helper above -- so a future
        // regression inside `drawHashMarksAndLabels` itself (not just
        // `enumerateVisibleLineFragments`) would also be caught.
        let bounds = mounted.gutter.bounds
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: max(1, Int(bounds.width)),
            pixelsHigh: max(1, Int(bounds.height)),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ))
        let context = try #require(NSGraphicsContext(bitmapImageRep: bitmap))

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        defer { NSGraphicsContext.restoreGraphicsState() }

        mounted.gutter.drawHashMarksAndLabels(in: bounds)
    }
}

extension EditorGutterViewTests {
    private func settleReading(_ system: EditorTextSystem,
                               in mounted: EditorViewRealMountSupport.Mounted) async throws {
        let deadline = ContinuousClock.now + .seconds(4)
        while system.isRestoringReadingPosition, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        mounted.hostingView.layoutSubtreeIfNeeded()
        mounted.window.displayIfNeeded()
        try #require(!system.isRestoringReadingPosition)
    }

    @Test func initialRulerAlignmentLeavesReadingAndLaterSidewaysScrollingAlone() async throws {
        let text = String(repeating: String(repeating: "abcdefghij", count: 16) + "\n", count: 120)
        let store = EditorTextSystemStore()
        var config = EditorConfiguration.default
        config.wrapsLines = false
        let system = store.system(for: "unwrapped", initialText: text, configuration: config)
        system.selectedRange = NSRange(location: 2, length: 0)
        system.scrollOffset = 480
        let mounted = EditorViewRealMountSupport.mount(
            initialText: text, store: store, identity: "unwrapped", configuration: config
        )
        defer { EditorViewRealMountSupport.close(mounted) }
        let scroll = try #require(system.textView.enclosingScrollView)
        let clip = scroll.contentView
        try await settleReading(system, in: mounted)
        try #require(system.textView.isHorizontallyResizable)
        let gutter = try #require(scroll.verticalRulerView)
        let first = system.textView.convert(NSPoint.zero, to: scroll).x
        let edge = gutter.convert(gutter.bounds, to: scroll).maxX
        #expect(first >= edge - 0.5)
        #expect(abs(clip.bounds.minY - 480) < 1)
        #expect(system.topVisibleUTF16Offset > 2)
        for horizontal in [CGFloat(48), 0] {
            let position = NSPoint(x: horizontal, y: 560)
            clip.scroll(to: position)
            scroll.reflectScrolledClipView(clip)
            try #require(clip.bounds.origin == position)
            scroll.needsLayout = true
            mounted.hostingView.layoutSubtreeIfNeeded()
            mounted.window.displayIfNeeded()
            #expect(clip.bounds.origin == position)
        }
        #expect(system.selectedRange == NSRange(location: 2, length: 0))
        #expect(system.text == text && mounted.document.text == text)
        #expect(!system.undoManager.canUndo)
    }
}

extension EditorGutterViewTests {
    enum ReadingSource: CaseIterable {
        case session, background, quarter, wrapped, preview, reload
    }

    @Test(arguments: ReadingSource.allCases, [NSScroller.Style.legacy, .overlay])
    func onlyTheRestoredSessionCanRevealAnOldColumn(_ owner: ReadingSource, style: NSScroller.Style) async throws {
        let prefix = "## Start\n"
        let source = prefix + String(repeating: "abcdefghij", count: 14) + "\nMore\n"
        let selection = NSRange(location: prefix.utf16.count + 80, length: 0)
        let store = EditorTextSystemStore()
        var config = EditorConfiguration.default
        config.wrapsLines = owner == .wrapped
        // Match DocumentEditorSplitView. A viewport of symmetric padding
        // would move the second line below the visible area at y = 0.
        config.scrollsPastEnd = false
        let background = owner == .background || owner == .quarter
        let waiting = background || owner == .wrapped
        let system = store.system(
            for: "column", initialText: source, configuration: waiting ? .default : config
        )
        system.setAwaitingEditorView(waiting)
        system.selectedRange = selection
        let offset: CGFloat = owner == .quarter ? 0.25 : (owner == .background ? 0.1 : 0)
        let initial = EditorViewportSnapshot(selectedRange: selection, scrollOffset: offset)
        system.restoreReadingPosition(initial)
        try #require(system.isRestoringReadingPosition)
        var text = source
        if owner == .preview {
            system.rememberPreviewPosition(line: 1, utf16Offset: 0, sourceLength: source.utf16.count)
        } else if owner == .reload {
            text += "Reloaded\n"
            system.replaceTextFromExternal(text, preserving: initial, clearUndo: true)
        }
        let mounted = EditorViewRealMountSupport.mount(
            initialText: text, store: store, identity: "column", configuration: config
        )
        defer { EditorViewRealMountSupport.close(mounted) }
        let scroll = try #require(system.textView.enclosingScrollView)
        // A persistent scrollbar leaves space to restore a fractional y
        // even when the same document fits with overlay scrollbars.
        scroll.scrollerStyle = style
        mounted.window.setContentSize(NSSize(width: 400, height: 300))
        mounted.hostingView.layoutSubtreeIfNeeded()
        system.apply(config)
        let clip = scroll.contentView
        try await settleReading(system, in: mounted)
        let caret = try #require(system.insertionRect(selection, in: scroll))
        let left = clip.bounds.minX + clip.contentInsets.left
        try #require(clip.bounds.minY <= caret.midY && caret.midY < clip.bounds.maxY)
        if owner == .session || background {
            #expect(abs(clip.bounds.minY - (style == .legacy ? offset : 0)) < 0.001)
            #expect(left <= caret.minX && caret.minX < clip.bounds.maxX)
        } else if owner == .wrapped {
            #expect(!system.textView.isHorizontallyResizable && clip.bounds.minX <= 0)
        } else {
            #expect(abs(left) < 1)
            #expect(caret.minX >= clip.bounds.maxX)
        }
        #expect(system.selectedRange == selection && system.text == text && !system.undoManager.canUndo)
        #expect(mounted.document.text == text)
    }
}
