import AppKit
@testable import EditorCore
import Foundation
import Testing
import TextSearch

/// EPIC-22 Slice 3b-i — the multi-caret rendering foundation §6.10
/// designed: every caret beyond the primary one lives only in
/// `EditorTextSystem.selectionSet` (never `textView.selectedRanges`, which
/// cannot represent it — §6.9's architecture-correction note), so
/// `EditorTextView` draws it itself. Mirrors `EditorTextViewTests`'
/// established real-mount, offscreen-render, pixel-sampling technique
/// (`NSImage(size:flipped:drawingHandler:)`, "dominant channel" color
/// matching rather than exact-color matching, since macOS font-smoothing
/// measurably shifts a small glyph/fill's rendered color).
@MainActor
@Suite("EditorTextView secondary carets (Slice 3b-i)")
struct EditorSecondaryCaretTests {
    private struct Mounted {
        let system: EditorTextSystem
        let textView: EditorTextView
        let window: NSWindow
    }

    private func mount(
        text: String, configuration: EditorConfiguration = .default,
        frame: NSRect = NSRect(x: 0, y: 0, width: 200, height: 80)
    ) throws -> Mounted {
        let system = EditorTextSystem(identity: UUID().uuidString, initialText: text, configuration: configuration)
        let textView = try #require(system.textView as? EditorTextView)
        let scrollView = NSScrollView(frame: frame)
        scrollView.documentView = textView
        system.scrollView = scrollView
        textView.frame = frame
        textView.backgroundColor = .white
        textView.textColor = .black
        textView.insertionPointColor = NSColor(red: 1, green: 0, blue: 0, alpha: 1)

        let window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.animationBehavior = .none // headless tests: window transition animations leak blocked dispatch workers
        window.contentView = scrollView
        window.makeKeyAndOrderFront(nil)
        return Mounted(system: system, textView: textView, window: window)
    }

    /// See `EditorTextViewTests.render(_:dirtyRect:)`'s doc comment for why
    /// `NSImage(size:flipped:drawingHandler:)` is the correct technique here
    /// (a hand-built bitmap context does not auto-flip; `cacheDisplay`
    /// unreliably captures `draw(_:)`'s output for a layer-backed view).
    private func render(_ textView: EditorTextView, dirtyRect: NSRect? = nil,
                        canvas: NSRect? = nil) throws -> NSBitmapImageRep {
        let bounds = canvas ?? textView.bounds
        let rectToDraw = dirtyRect ?? bounds
        let image = NSImage(size: bounds.size, flipped: true) { _ in
            textView.draw(rectToDraw)
            return true
        }
        var proposedRect = NSRect(origin: .zero, size: bounds.size)
        let cgImage = try #require(image.cgImage(forProposedRect: &proposedRect, context: nil, hints: nil))
        return NSBitmapImageRep(cgImage: cgImage)
    }

    /// See `EditorTextViewTests.countRedDominantPixels(in:)`'s doc comment.
    private func countRedDominantPixels(in bitmap: NSBitmapImageRep) -> Int {
        var count = 0
        for pixelX in 0 ..< bitmap.pixelsWide {
            for pixelY in 0 ..< bitmap.pixelsHigh {
                guard let pixel = bitmap.colorAt(x: pixelX, y: pixelY)?.usingColorSpace(.deviceRGB) else { continue }
                if pixel.redComponent - max(pixel.greenComponent, pixel.blueComponent) > 0.3 {
                    count += 1
                }
            }
        }
        return count
    }

    @Test(arguments: [false, true])
    func mixedSearchShowsEveryReplacementTarget(trailingCaret: Bool) async throws {
        let text = "zero cat top"
        let mounted = try mount(text: text)
        defer { mounted.window.orderOut(nil) }
        let system = mounted.system
        let view = mounted.textView
        let query = trailingCaret ? "(?=zero)|cat|(?=top)" : "(?=zero)|cat"
        let model = EditorFindModel(query: query, options: SearchOptions(isRegex: true))
        try #require(await model.updateMatches(in: text))
        let targets = try #require(model.selectionSetForAllMatches)
        let caret = NSRange(location: 0, length: 0)
        let word = NSRange(location: 5, length: 3)
        let trailing = NSRange(location: 9, length: 0)
        let expected = trailingCaret ? [caret, word, trailing] : [caret, word]
        try #require(targets.ranges == expected && targets.primaryRange == caret)
        system.selectedRange = caret
        let baseline = try render(view)
        system.selectionSet = targets
        system.scrollToVisible(utf16Range: caret)
        system.setFindHighlights(matches: [], currentIndex: nil)
        try #require(system.selectionSet == targets)
        // The bitmap covers our drawing pass. A native selection can be
        // composited separately, so verify that AppKit really fell back.
        try #require(view.selectedRanges.map(\.rangeValue) == [caret])
        let highlighted = try render(view)
        let frame = view.convert(mounted.window.convertFromScreen(
            view.firstRect(forCharacterRange: word, actualRange: nil)
        ), from: nil)
        try #require(frame.width > 0 && frame.height > 0)
        #expect(changedPixels(baseline, highlighted, in: frame, bounds: view.bounds) > 10)
        system.selectionSet = EditorSelectionSet(ranges: [caret, trailing], primaryIndex: 0)
        let carets = try render(view)
        #expect(changedPixels(baseline, carets, in: frame, bounds: view.bounds) == 0)
        system.selectionSet = targets
        view.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(system.text == (trailingCaret ? "xzero x xtop" : "xzero x top"))
        try #require(system.undoManager.canUndo)
        system.undoManager.undo()
        #expect(system.text == text)
    }

    @Test(arguments: [false, true])
    func fallbackWordAtTheVisibleEdge(longLine: Bool) throws {
        var config = EditorConfiguration.default
        config.wrapsLines = !longLine
        let text = "zero cat " + (longLine ? String(repeating: "a", count: 65536)
            : String(repeating: "\nnext", count: 24))
        let mounted = try mount(text: text, configuration: config)
        defer { mounted.window.orderOut(nil) }
        let view = mounted.textView
        let clip = try #require(view.enclosingScrollView?.contentView)
        let canvas = NSRect(x: 0, y: 0, width: 200, height: 80)
        view.frame.size.height = longLine ? 80 : 640
        let caret = NSRange(location: 2, length: 0)
        let word = NSRange(location: 5, length: 3)
        mounted.system.selectedRange = caret
        let frame = view.convert(mounted.window.convertFromScreen(
            view.firstRect(forCharacterRange: word, actualRange: nil)
        ), from: nil)
        try #require(frame.width > 8 && frame.height > 6)
        if !longLine {
            clip.scroll(to: NSPoint(x: 0, y: frame.maxY - 5))
            try #require(view.visibleRect.minY > frame.minY)
        }
        let dirty = frame.intersection(view.visibleRect)
        try #require(dirty.height > 2)
        let baseline = try render(view, dirtyRect: dirty, canvas: canvas)
        mounted.system.selectionSet = EditorSelectionSet(ranges: [caret, word], primaryIndex: 0)
        try #require(view.selectedRanges.map(\.rangeValue) == [caret])
        let painted = try render(view, dirtyRect: dirty, canvas: canvas)
        #expect(changedPixels(baseline, painted, in: dirty, bounds: canvas) > 10)
    }

    @Test(arguments: [8, 8192])
    func oneRowOfMatchesOnlyNeedsThatRowsTextSegments(count: Int) throws {
        let mounted = try mount(text: "zero " + String(repeating: "cat ", count: count))
        defer { mounted.window.orderOut(nil) }
        let view = mounted.textView
        let words = (0 ..< count).map { NSRange(location: 5 + $0 * 4, length: 3) }
        let targets = EditorSelectionSet(ranges: [NSRange(location: 0, length: 0)] + words, primaryIndex: 0)
        func wordRect(_ word: NSRange) -> NSRect {
            view.convert(mounted.window.convertFromScreen(
                view.firstRect(forCharacterRange: word, actualRange: nil)
            ), from: nil)
        }
        let first = wordRect(words[0])
        let dirty = NSRect(x: 0, y: first.midY, width: 200, height: 1)
        try #require(wordRect(words[7]).minY > dirty.maxY)
        let expected = words.prefix(8).filter { wordRect($0).intersects(dirty) }
        try #require(!expected.isEmpty)
        var observed: [NSRange] = []
        view.forEachMissingWord(targets, system: mounted.system, in: dirty) { observed.append($0) }
        #expect(observed.count == expected.count)
        #expect(Array(observed.prefix(8)) == expected)
    }

    private func changedPixels(_ before: NSBitmapImageRep, _ after: NSBitmapImageRep,
                               in target: NSRect, bounds: NSRect) -> Int {
        var count = 0
        for pixelY in 0 ..< before.pixelsHigh {
            for pixelX in 0 ..< before.pixelsWide {
                let point = NSPoint(x: (CGFloat(pixelX) + 0.5) * bounds.width / CGFloat(before.pixelsWide),
                                    y: (CGFloat(pixelY) + 0.5) * bounds.height / CGFloat(before.pixelsHigh))
                guard target.contains(point) || target.contains(NSPoint(x: point.x, y: bounds.height - point.y))
                else { continue }
                if before.colorAt(x: pixelX, y: pixelY) != after.colorAt(x: pixelX, y: pixelY) {
                    count += 1
                }
            }
        }
        return count
    }

    @Test func drawsASecondaryCaretWhenTheSelectionSetHoldsAnUnrepresentableBareCaret() throws {
        let mounted = try mount(text: "cat cat cat")
        defer { mounted.window.orderOut(nil) }

        // A primary caret at 3, plus a secondary bare caret at 11 --
        // `textView.selectedRanges` can only ever show the primary (§6.9),
        // so this exercises exactly the case `EditorTextSystem.selectionSet`'s
        // getter/setter (Slice 3b-i's own fix) needs to retain correctly.
        mounted.system.selectionSet = EditorSelectionSet(
            ranges: [NSRange(location: 3, length: 0), NSRange(location: 11, length: 0)],
            primaryIndex: 0
        )
        #expect(mounted.system.selectionSet.isMultiple, "the fixture itself must actually hold two carets")
        #expect(mounted.system.textView.selectedRanges.map(\.rangeValue) == [NSRange(location: 3, length: 0)])

        let bitmap = try render(mounted.textView)
        #expect(
            countRedDominantPixels(in: bitmap) > 0,
            "expected a drawn indicator for the secondary caret AppKit itself cannot represent"
        )
    }

    @Test func drawsNothingExtraWithOnlyASingleCaretActive() throws {
        let mounted = try mount(text: "cat cat cat")
        defer { mounted.window.orderOut(nil) }
        mounted.system.selectedRange = NSRange(location: 3, length: 0)

        let bitmap = try render(mounted.textView)
        #expect(countRedDominantPixels(in: bitmap) == 0, "no secondary-caret pixels should appear for a single caret")
    }

    @Test func drawsNothingExtraForARealNonTouchingMultiSelectionWithNoBareCarets() throws {
        // Slice 3a's own achievable case (multiple real, non-zero-length
        // selections) round-trips through `textView.selectedRanges`
        // correctly and has no bare secondary caret to draw -- this pass
        // must not paint anything extra over an ordinary multi-selection.
        let mounted = try mount(text: "cat cat cat")
        defer { mounted.window.orderOut(nil) }
        mounted.system.selectionSet = EditorSelectionSet(
            ranges: [NSRange(location: 0, length: 3), NSRange(location: 8, length: 3)],
            primaryIndex: 0
        )

        let bitmap = try render(mounted.textView)
        #expect(countRedDominantPixels(in: bitmap) == 0)
    }

    @Test func drawsASecondaryCaretForAScrolledPartialRedraw() throws {
        // Mirrors `EditorTextViewTests.drawsMarkersCorrectlyForAScrolledPartialRedrawWithANonzeroTextContainerInset`:
        // `firstRect(forCharacterRange:actualRange:)` is independent of
        // `dirtyRect`, unlike the invisibles pass, but this confirms the
        // draw call itself still fires (and is not accidentally gated on
        // `dirtyRect`'s origin) for a genuinely scrolled/partial redraw.
        let mounted = try mount(text: "cat cat cat", frame: NSRect(x: 0, y: 0, width: 200, height: 100))
        defer { mounted.window.orderOut(nil) }
        mounted.system.selectionSet = EditorSelectionSet(
            ranges: [NSRange(location: 3, length: 0), NSRange(location: 11, length: 0)],
            primaryIndex: 0
        )

        let scrolledDirtyRect = NSRect(x: 0, y: 20, width: 200, height: 40)
        let bitmap = try render(mounted.textView, dirtyRect: scrolledDirtyRect)
        #expect(countRedDominantPixels(in: bitmap) > 0)
    }

    @Test func secondaryCaretStaysPaintedOnAPartlyVisibleFirstRow() throws {
        let mounted = try mount(text: "first" + String(repeating: "\nnext", count: 24))
        defer { mounted.window.orderOut(nil) }
        let view = mounted.textView
        view.frame.size.height = 640
        let clip = try #require(view.enclosingScrollView?.contentView)
        let upper = NSRange(location: 2, length: 0)
        let lower = NSRange(location: 10, length: 0)
        mounted.system.selectionSet = EditorSelectionSet(ranges: [upper, lower], primaryIndex: 1)
        let frame = view.convert(mounted.window.convertFromScreen(
            view.firstRect(forCharacterRange: upper, actualRange: nil)
        ), from: nil)
        try #require(frame.height > 6)
        clip.scroll(to: NSPoint(x: 0, y: frame.maxY - 5))
        try #require(view.visibleRect.minY > frame.minY && view.visibleRect.minY < frame.maxY)
        let canvas = NSRect(x: 0, y: 0, width: 200, height: 80)
        let bitmap = try render(view, dirtyRect: view.visibleRect, canvas: canvas)
        #expect(countRedDominantPixels(in: bitmap) > 0)
    }

    @Test func aHundredSecondaryCaretsStayWithinAReasonableDrawBudget() throws {
        // Start with 100 targets and only measure the visible ones.
        let lines = (1 ... 200).map { "line \($0)" }
        let text = lines.joined(separator: "\n")
        let mounted = try mount(text: text, frame: NSRect(x: 0, y: 0, width: 300, height: 400))
        defer { mounted.window.orderOut(nil) }

        let lineIndex = mounted.system.lineIndex
        var ranges: [NSRange] = []
        for line in 1 ... 100 {
            let offset = lineIndex.utf16Offset(forLine: line, column: 1, in: text as NSString)
            ranges.append(NSRange(location: offset, length: 0))
        }
        mounted.system.selectionSet = EditorSelectionSet(ranges: ranges, primaryIndex: 0)

        let start = Date()
        _ = try render(mounted.textView)
        let elapsed = Date().timeIntervalSince(start)
        #expect(elapsed < 1.0, "drawing 100 secondary carets took \(elapsed)s, expected well under 1s")
    }
}
