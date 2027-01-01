import AppKit
import Foundation
@testable import MacDown2
import SwiftUI
import Testing

@Suite("Bundled license surface")
@MainActor
struct LicenseNoticesTests {
    @Test func polishDocumentTitleDoesNotBreakIntoIndividualLetters() {
        let host = NSHostingController(rootView: LicenseDocumentPicker(selected: .constant(.thirdParty))
            .environment(\.locale, Locale(identifier: "pl")))
        // Leave the licence window's 16-point margins on both sides.
        let wide = host.sizeThatFits(in: CGSize(width: 728, height: 320))
        let narrow = host.sizeThatFits(in: CGSize(width: 448, height: 320))
        #expect(wide.height > 0)
        #expect(narrow.width <= 448)
        #expect(narrow.height > wide.height)
        // A title and two choices should need at most three rows.
        #expect(narrow.height <= 3 * wide.height)
        #expect(host.sizeThatFits(in: CGSize(width: 728, height: 320)) == wide)
    }

    @Test func bundledTextsMatchTheCanonicalTrackedFilesExactly() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let license = try Data(contentsOf: #require(Bundle.main.url(forResource: "LICENSE", withExtension: nil)))
        let notices = try Data(contentsOf: #require(
            Bundle.main.url(forResource: "THIRD_PARTY_NOTICES", withExtension: "md")
        ))
        #expect(try license == Data(contentsOf: root.appendingPathComponent("LICENSE")))
        #expect(try notices ==
            Data(contentsOf: root.appendingPathComponent("compliance/generated/THIRD_PARTY_NOTICES.md")))
        let content = try LicenseNoticesContent.load()
        #expect(Data(content.productLicense.utf8) == license)
        #expect(Data(content.thirdPartyNotices.utf8) == notices)
    }

    @Test func loaderPreservesOriginalUnicodeAndLineEndings() throws {
        let original = "Copyright © Example\r\nOriginal text.\nNo final newline"
        let data = Data(original.utf8)
        let content = try LicenseNoticesContent(product: data, notices: data)
        #expect(Data(content.productLicense.utf8) == data)
        #expect(Data(content.thirdPartyNotices.utf8) == data)
    }

    @Test func emptyInvalidAndOversizedNoticesFailInsteadOfTruncating() {
        let valid = Data("License".utf8)
        #expect(throws: LicenseNoticesContent.Failure.invalidText) {
            try LicenseNoticesContent(product: valid, notices: Data())
        }
        #expect(throws: LicenseNoticesContent.Failure.invalidText) {
            try LicenseNoticesContent(product: Data([255]), notices: valid)
        }
        #expect(throws: LicenseNoticesContent.Failure.oversizedResource) {
            try LicenseNoticesContent(product: valid,
                                      notices: Data(
                                          repeating: 65,
                                          count: LicenseNoticesContent.maximumResourceBytes + 1
                                      ))
        }
    }

    @Test func missingBundledResourceIsAnExplicitFailure() throws {
        try withBundle { bundle in
            #expect(throws: LicenseNoticesContent.Failure.missingResource) {
                try LicenseNoticesContent.load(bundle: bundle)
            }
        }
    }

    @Test func chunkedBundleReadDoesNotTruncateTheNotice() throws {
        let data = Data(String(repeating: "Copyright © Example\n", count: 8000).utf8)
        try withBundle(product: Data("MIT license".utf8), notices: data) { bundle in
            let content = try LicenseNoticesContent.load(bundle: bundle)
            #expect(Data(content.thirdPartyNotices.utf8) == data)
        }
    }

    @Test func oversizedBundleReadFailsRatherThanDisplayingTheAllowedPrefix() throws {
        let data = Data(repeating: 65, count: LicenseNoticesContent.maximumResourceBytes + 1)
        try withBundle(product: Data("MIT license".utf8), notices: data) { bundle in
            #expect(throws: LicenseNoticesContent.Failure.oversizedResource) {
                try LicenseNoticesContent.load(bundle: bundle)
            }
        }
    }

    private func withBundle(
        product: Data? = nil,
        notices: Data? = nil,
        _ operation: (Bundle) throws -> Void
    ) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let bundleURL = root.appendingPathComponent("Empty.bundle")
        let contents = bundleURL.appendingPathComponent("Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let plist = try PropertyListSerialization.data(
            fromPropertyList: [
                "CFBundleIdentifier": "test.licenses.\(UUID().uuidString)",
                "CFBundlePackageType": "BNDL",
            ],
            format: .xml, options: 0
        )
        try plist.write(to: contents.appendingPathComponent("Info.plist"))
        let resources = contents.appendingPathComponent("Resources")
        try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
        try product?.write(to: resources.appendingPathComponent("LICENSE"))
        try notices?.write(to: resources.appendingPathComponent("THIRD_PARTY_NOTICES.md"))
        let bundle = try #require(Bundle(url: bundleURL))
        try operation(bundle)
    }
}

// MARK: - Native reading and keyboard navigation

extension LicenseNoticesTests {
    private func makeWindow(width: CGFloat, height: CGFloat) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: width, height: height),
            styleMask: [.titled, .resizable], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        return window
    }

    @Test func dismissingFindKeepsTheReaderInTheKeyboardLoop() throws {
        let window = makeWindow(width: 480, height: 320)
        defer { window.close() }
        // A tab stop even when the test machine skips segmented controls.
        let previous = NSTextField(frame: NSRect(x: 0, y: 292, width: 480, height: 28))
        let scroll = LicenseTextView.makeScrollView(text: String(repeating: "Graphviz\n", count: 150), label: "Notices")
        scroll.frame = NSRect(x: 0, y: 0, width: 480, height: 288)
        let text = try #require(scroll.documentView as? NSTextView)
        let content = try #require(window.contentView)
        content.addSubview(previous)
        content.addSubview(scroll)
        content.layoutSubtreeIfNeeded()
        window.recalculateKeyViewLoop()
        try #require(window.makeFirstResponder(text))
        LicenseTextView.showFind(in: text)
        try #require(scroll.isFindBarVisible)
        let match = NSRange(location: 9, length: 8)
        text.setSelectedRange(match)
        let sender = NSMenuItem()
        sender.tag = NSTextFinder.Action.hideFindInterface.rawValue
        text.performTextFinderAction(sender)
        try #require(!scroll.isFindBarVisible)

        // Recreate the missing link observed after a successful search,
        // Escape and reopen, without waiting for AppKit's bar animation.
        window.autorecalculatesKeyViewLoop = false
        for backwards in [true, false] {
            try #require(window.makeFirstResponder(text))
            text.nextKeyView = nil
            try #require(text.nextValidKeyView == nil)
            if backwards {
                text.insertBacktab(nil)
            } else {
                text.insertTab(nil)
            }
            #expect(text.nextValidKeyView != nil)
            let destination = try #require(window.firstResponder as? NSView)
            #expect(destination.window === window)
            #expect(destination !== text)
            if backwards {
                let field = try #require(previous.currentEditor())
                #expect(destination === field)
            }
            #expect(text.selectedRange() == match)
        }
    }

    @Test func openFindBarAndTextFitAfterNarrowingTheWindow() throws {
        let host = NSHostingView(rootView: LicenseNoticesView())
        host.sizingOptions = []
        let window = makeWindow(width: 760, height: 600)
        defer { window.close() }
        window.contentView = host
        host.layoutSubtreeIfNeeded()

        func textView(in view: NSView) -> NSTextView? {
            if let text = view as? NSTextView {
                return text
            }
            for child in view.subviews {
                if let text = textView(in: child) {
                    return text
                }
            }
            return nil
        }

        let view = try #require(textView(in: host))
        let scroll = try #require(view.enclosingScrollView)
        LicenseTextView.showFind(in: view)
        host.layoutSubtreeIfNeeded()
        let bar = try #require(scroll.findBarView)
        let match = (view.string as NSString).range(of: "MacDown")
        try #require(match.location != NSNotFound)
        view.setSelectedRange(match)
        for width in [480, 760] {
            window.setContentSize(CGSize(width: width, height: 320))
            host.layoutSubtreeIfNeeded()
            #expect(scroll.window === window)
            #expect(scroll.isFindBarVisible)
            #expect(host.bounds.contains(scroll.convert(scroll.bounds, to: host)))
            #expect(host.bounds.contains(bar.convert(bar.bounds, to: host)))
            #expect(view.selectedRange() == match)
        }
    }

    @Test func visibleFindMatchSurvivesLiveResizeWithoutPullingAReaderBack() throws {
        let lines = String(repeating: String(repeating: "0123456789 ", count: 7) + "\n", count: 44)
        let source = lines + "Graphviz\n" + lines
        let scroll = LicenseTextView.makeScrollView(text: source, label: "Notices")
        let window = makeWindow(width: 726, height: 498)
        defer { window.close() }
        window.contentView = scroll
        let view = try #require(scroll.documentView as? NSTextView)
        LicenseTextView.showFind(in: view)
        let match = (source as NSString).range(of: "Graphviz")
        view.setSelectedRange(match)
        view.scrollRangeToVisible(match)

        func visible(_ range: NSRange) -> Bool {
            scroll.layoutSubtreeIfNeeded()
            let screen = view.firstRect(forCharacterRange: range, actualRange: nil)
            let rect = view.convert(window.convertFromScreen(screen), from: nil)
            return !rect.isEmpty && view.visibleRect.contains(rect)
        }

        func resize(width: CGFloat, height: CGFloat) {
            scroll.viewWillStartLiveResize()
            window.setContentSize(NSSize(width: width, height: height))
            scroll.layoutSubtreeIfNeeded()
            NotificationCenter.default.post(name: NSScrollView.didLiveScrollNotification, object: NSScrollView())
            scroll.viewDidEndLiveResize()
        }

        try #require(visible(match))
        resize(width: 446, height: 230)
        #expect(view.selectedRange() == match)
        #expect(visible(match))
        let first = NSRange(location: 0, length: 1)
        view.scrollRangeToVisible(first)
        try #require(visible(first))
        try #require(!visible(match))
        resize(width: 726, height: 498)
        #expect(visible(first))
        #expect(!visible(match))
        #expect(view.selectedRange() == match)

        view.scrollRangeToVisible(match)
        try #require(visible(match))
        scroll.viewWillStartLiveResize()
        window.setContentSize(NSSize(width: 446, height: 230))
        view.scrollRangeToVisible(first)
        try #require(visible(first))
        NotificationCenter.default.post(name: NSScrollView.didLiveScrollNotification, object: scroll)
        scroll.viewDidEndLiveResize()
        #expect(visible(first))
        #expect(!visible(match))
        #expect(view.selectedRange() == match)
    }

    @Test func nativeTextIsSelectableReadOnlyAndNeverActivatesLinksOrMarkup() throws {
        let text = "<script>ignored()</script> https://example.invalid\nOriginal license text"
        let scroll = LicenseTextView.makeScrollView(text: text, label: "License text")
        let view = try #require(scroll.documentView as? NSTextView)
        defer { withExtendedLifetime(scroll) {} }
        #expect(view.string == text)
        #expect(!view.isEditable)
        #expect(view.isSelectable)
        #expect(!view.isRichText)
        #expect(view.usesFindBar)
        #expect(!view.usesFindPanel)
        #expect(!view.isAutomaticLinkDetectionEnabled)
        #expect(view.textContainer?.widthTracksTextView == true)
        #expect(view.accessibilityLabel() == "License text")
        #expect(view.accessibilityIdentifier() == "licenses.content")

        LicenseTextView.showFind(in: view)
        #expect(scroll.isFindBarVisible)
        #expect(scroll.findBarView != nil)
        #expect(view.string == text)

        let storage = try #require(view.textStorage)
        var linkCount = 0
        storage.enumerateAttribute(.link, in: NSRange(location: 0, length: storage.length)) { value, _, _ in
            if value != nil {
                linkCount += 1
            }
        }
        #expect(linkCount == 0)
    }
}
