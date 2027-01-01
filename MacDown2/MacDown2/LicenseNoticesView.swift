import AppKit
import SwiftUI

struct LicenseNoticesView: View {
    @State private var selected: LicenseDocumentPicker.Document = .product
    @State private var findRequest = 0
    private let content: LicenseNoticesContent?

    init() {
        content = try? LicenseNoticesContent.load()
    }

    var body: some View {
        VStack(spacing: 12) {
            if let content {
                LicenseDocumentPicker(selected: $selected)

                LicenseTextView(
                    text: selected == .product ? content.productLicense : content.thirdPartyNotices,
                    label: selected == .product
                        ? String(localized: "MostlyText license") : String(localized: "Third-party notices"),
                    findRequest: findRequest
                )
            } else {
                Text("License texts could not be loaded from this application.")
                    .accessibilityIdentifier("licenses.loadFailure")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding()
        .frame(minWidth: 480, minHeight: 320)
        .focusedSceneValue(\.licenseFindAction, content.map { _ in
            LicenseFindAction(perform: { findRequest += 1 })
        })
    }
}

struct LicenseDocumentPicker: View {
    enum Document: Hashable { case product, thirdParty }

    @Binding var selected: Document

    var body: some View {
        LicensePickerLayout {
            Text("License document").accessibilityHidden(true)
            Picker("License document", selection: $selected) {
                Text("MostlyText license").tag(Document.product)
                Text("Third-party notices").tag(Document.thirdParty)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .accessibilityIdentifier("licenses.documentPicker")
        }
    }
}

/// Move the title without replacing the native keyboard responder.
private struct LicensePickerLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        arrange(subviews, width: proposal.width).size
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        let layout = arrange(subviews, width: bounds.width)
        for (view, frame) in zip(subviews, layout.frames) {
            view.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    private func arrange(_ views: Subviews, width: CGFloat?) -> (size: CGSize, frames: [CGRect]) {
        guard views.count == 2 else { return (.zero, []) }
        let title = views[0].sizeThatFits(.unspecified)
        let picker = views[1].sizeThatFits(.unspecified)
        let inline = title.width + 8 + picker.width
        if let width, width < inline {
            let compact = views[1].sizeThatFits(ProposedViewSize(width: width, height: nil))
            let frame = CGRect(origin: CGPoint(x: (width - compact.width) / 2, y: title.height + 4), size: compact)
            let label = CGRect(origin: CGPoint(x: (width - title.width) / 2, y: 0), size: title)
            return (CGSize(width: width, height: frame.maxY), [label, frame])
        }
        let height = max(title.height, picker.height)
        let label = CGRect(origin: CGPoint(x: 0, y: (height - title.height) / 2), size: title)
        let frame = CGRect(origin: CGPoint(x: title.width + 8, y: (height - picker.height) / 2), size: picker)
        return (CGSize(width: inline, height: height), [label, frame])
    }
}

/// Plain native text preserves the shipped wording and never makes a notice's
/// URL or markup active. Find and Copy remain standard AppKit operations.
struct LicenseTextView: NSViewRepresentable {
    let text: String
    let label: String
    var findRequest = 0

    final class Coordinator {
        var lastFindRequest = 0
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    /// AppKit can report the previous width as the minimum while its Find
    /// bar is open. Let the same scroll view follow the window instead.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView _: NSScrollView, context _: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite,
              let height = proposal.height, height.isFinite else { return nil }
        return CGSize(width: width, height: height)
    }

    func makeNSView(context: Context) -> NSScrollView {
        context.coordinator.lastFindRequest = findRequest
        return Self.makeScrollView(text: text, label: label)
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let view = scrollView.documentView as? NSTextView else { return }
        if view.string != text {
            view.string = text
            view.setSelectedRange(NSRange(location: 0, length: 0))
            view.scrollRangeToVisible(NSRange(location: 0, length: 0))
        }
        view.setAccessibilityLabel(label)
        if context.coordinator.lastFindRequest != findRequest {
            context.coordinator.lastFindRequest = findRequest
            Self.showFind(in: view)
        }
    }

    static func makeScrollView(text: String, label: String) -> NSScrollView {
        let scroll = LicenseScrollView(frame: NSRect(x: 0, y: 0, width: 700, height: 500))
        NotificationCenter.default.addObserver(
            scroll, selector: #selector(LicenseScrollView.readerDidScroll(_:)),
            name: NSScrollView.didLiveScrollNotification, object: scroll
        )
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder
        let view = LicenseReaderTextView(frame: scroll.contentView.bounds)
        view.isEditable = false
        view.isSelectable = true
        view.isRichText = false
        view.allowsUndo = false
        view.usesFindBar = true
        view.isAutomaticLinkDetectionEnabled = false
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.autoresizingMask = [.width]
        view.minSize = .zero
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        view.textContainer?.widthTracksTextView = true
        view.textContainer?.containerSize = NSSize(
            width: scroll.contentSize.width, height: CGFloat.greatestFiniteMagnitude
        )
        view.textContainerInset = NSSize(width: 12, height: 12)
        view.font = .monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        view.string = text
        view.setAccessibilityLabel(label)
        view.setAccessibilityIdentifier("licenses.content")
        scroll.documentView = view
        return scroll
    }

    static func showFind(in view: NSTextView) {
        view.window?.makeFirstResponder(view)
        let sender = NSMenuItem()
        sender.tag = NSTextFinder.Action.showFindInterface.rawValue
        view.performTextFinderAction(sender)
    }
}

private final class LicenseReaderTextView: NSTextView {
    /// Removing Find can disconnect the reader from the window's key views.
    /// Let AppKit rebuild the loop only when a Tab would leave it.
    private func restoreKeyboardLoop() {
        if enclosingScrollView?.isFindBarVisible == false, nextValidKeyView == nil {
            window?.recalculateKeyViewLoop()
        }
    }

    override func insertTab(_ sender: Any?) {
        restoreKeyboardLoop()
        super.insertTab(sender)
    }

    override func insertBacktab(_ sender: Any?) {
        restoreKeyboardLoop()
        super.insertBacktab(sender)
    }
}

/// Anchoring the top line can hide the Find result when lines rewrap.
/// Only follow a result the reader could see at the start of the drag.
private final class LicenseScrollView: NSScrollView {
    private var visibleMatch: NSRange?

    /// AppKit distinguishes user scrolling from clip changes due to rewrapping.
    @objc func readerDidScroll(_: Notification) {
        visibleMatch = nil
    }

    override func viewWillStartLiveResize() {
        super.viewWillStartLiveResize()
        visibleMatch = nil
        guard isFindBarVisible, let view = documentView as? NSTextView, let window else { return }
        let range = view.selectedRange()
        guard range.length > 0, let length = view.textStorage?.length, range.length < length else { return }
        let screen = view.firstRect(forCharacterRange: range, actualRange: nil)
        if !screen.isEmpty, view.visibleRect.intersects(view.convert(window.convertFromScreen(screen), from: nil)) {
            visibleMatch = range
        }
    }

    override func viewDidEndLiveResize() {
        super.viewDidEndLiveResize()
        defer { visibleMatch = nil }
        guard let visibleMatch, isFindBarVisible, let view = documentView as? NSTextView,
              view.selectedRange() == visibleMatch else { return }
        view.scrollRangeToVisible(visibleMatch)
    }
}
