import AppKit
@testable import EditorCore
import Testing

@MainActor
@Suite("EditorTextSystem animated jump")
struct EditorAnimatedJumpTests {
    private func makeSystem(text: String = "") -> EditorTextSystem {
        EditorTextSystem(
            identity: UUID().uuidString,
            initialText: text,
            configuration: .default
        )
    }

    /// The outline sidebar's jump animates instead of snapping instantly.
    /// Selection must still be set synchronously (so e.g. typing right after
    /// a jump lands in the right place, without waiting on the animation).
    ///
    /// The animation's own end state is deliberately NOT asserted here:
    /// headless tests have no real display driving `NSAnimationContext`, so
    /// there is nothing reliable to wait for. What the animation scrolls
    /// *to* is verified directly below instead, via the same layout-fragment
    /// lookup `revealSelection(animated:)` uses to compute that target.
    @Test("revealSelection(animated:) sets selection synchronously")
    func revealSelectionAnimatedSetsSelectionImmediately() {
        let lineText = "The quick brown fox jumps over the lazy dog.\n"
        let text = String(repeating: lineText, count: 400)
        let system = makeSystem(text: text)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 200),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.animationBehavior = .none // headless tests: window transition animations leak blocked dispatch workers
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        scrollView.documentView = system.textView
        system.scrollView = scrollView
        window.contentView = scrollView
        scrollView.layoutSubtreeIfNeeded()
        system.syncFrameHeightToContent()

        let targetOffset = 299 * lineText.utf16.count
        system.revealSelection(
            utf16Range: NSRange(location: targetOffset, length: 1),
            flash: false,
            animated: true
        )

        #expect(
            system.selectedRange.location == targetOffset,
            "Selection must be set synchronously, not deferred until the scroll animation completes"
        )
    }

    // Regression guard for the jump animation's target computation, which
    // `revealSelection(animated:)` cannot be observed exercising end-to-end
    // in a headless test (see above) — this pins the same fragment lookup
    // directly. A later line's target must resolve strictly further down
    // the document, monotonically, the same property `topVisibleUTF16Offset`'s
    // fragment-lookup fix depends on in the opposite direction.
    @Test("layoutFragmentFrame(atUTF16Location:) resolves later locations further down the document")
    func layoutFragmentFrameIsMonotonicInDocumentOrder() {
        let lineText = "The quick brown fox jumps over the lazy dog.\n"
        let text = String(repeating: lineText, count: 400)
        let system = makeSystem(text: text)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 200),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.animationBehavior = .none // headless tests: window transition animations leak blocked dispatch workers
        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        scrollView.documentView = system.textView
        system.scrollView = scrollView
        window.contentView = scrollView
        scrollView.layoutSubtreeIfNeeded()
        system.syncFrameHeightToContent()

        let lineUTF16Length = lineText.utf16.count
        let earlyFrame = system.layoutFragmentFrame(atUTF16Location: 9 * lineUTF16Length)
        let lateFrame = system.layoutFragmentFrame(atUTF16Location: 299 * lineUTF16Length)

        #expect(earlyFrame != nil)
        #expect(lateFrame != nil)
        if let earlyFrame, let lateFrame {
            #expect(
                lateFrame.minY > earlyFrame.minY,
                "Line 300's target must resolve further down the document than line 10's"
            )
        }
    }

    @Test("Reflow can move the same insertion point above the animated destination")
    func destinationFollowsTheCaretAfterReflow() throws {
        // The 1 MiB line 40000 control after 360 → 750 → 360 point reflow.
        // Original and recomputed positions are in the same coordinate space.
        var clip = CGRect(x: 0, y: 769_883.723, width: 360, height: 510)
        let caret = CGRect(x: 13, y: 769_832.019 + 8, width: 0, height: 16)
        #expect(caret.maxY < clip.minY)
        clip.origin = try #require(EditorCaretJump.correction(for: caret, in: clip))
        #expect(caret.minY >= clip.minY && caret.maxY <= clip.maxY)
        #expect(EditorCaretJump.correction(for: caret, in: clip) == nil)
        let far = caret.offsetBy(dx: 0, dy: 4200)
        clip.origin = try #require(EditorCaretJump.correction(for: far, in: clip))
        #expect(far.minY >= clip.minY && far.maxY <= clip.maxY)
    }

    @Test func reducedMotionMovesOnlyTheCurrentClipImmediately() throws {
        let system = makeSystem(text: String(repeating: "Line\n", count: 200))
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        scroll.documentView = system.textView
        system.scrollView = scroll
        system.textView.setFrameSize(NSSize(width: 400, height: 3000))
        scroll.layoutSubtreeIfNeeded()
        let clip = scroll.contentView
        let before = clip.bounds.origin
        #expect(system.startAnimation(to: 600, in: scroll, jump: nil, reduceMotion: true) { false } == nil)
        #expect(clip.bounds.origin == before)
        let moved = system.startAnimation(to: 600, in: scroll, jump: nil, reduceMotion: true) { true }
        let target = try #require(moved)
        #expect(target.y == 600)
        #expect(clip.bounds.origin == target)
    }

    @Test("Live scrolling or a newer command cancels pending caret correction")
    func lateCaretJumpCannotOverrideUserNavigation() {
        let system = makeSystem(text: "abc")
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        scroll.documentView = system.textView
        system.scrollView = scroll
        let coordinator = EditingAssistIntegrationSupport.makeCoordinator(system: system)
        let jump = EditorCaretJump(range: system.selectedRange, revision: system.contentRevision)
        system.pendingCaretJump = jump
        coordinator.userDidScroll(Notification(name: NSScrollView.didLiveScrollNotification, object: NSScrollView()))
        #expect(system.pendingCaretJump === jump)
        coordinator.userDidScroll(Notification(name: NSScrollView.didLiveScrollNotification, object: scroll))
        #expect(system.pendingCaretJump == nil)
        system.pendingCaretJump = jump
        system.scrollOffset = 0
        #expect(system.pendingCaretJump == nil)
        system.pendingCaretJump = jump
        system.setText("new")
        #expect(system.pendingCaretJump == nil)
    }
}
