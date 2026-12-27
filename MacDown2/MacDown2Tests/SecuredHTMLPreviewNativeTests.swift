import AppKit
import FileCore
import Foundation
@testable import MacDown2
import Preview
import SwiftUI
import Testing
import WebKit
import Workspace

/// Uses a temporary in-memory document and no folder grant or permission prompt. WebKit must request the main
/// document from the immutable handler; direct fake-scheme-task tests cannot establish that routing.
@Suite("Secured HTML native routing", .serialized)
@MainActor
struct SecuredHTMLPreviewNativeTests {
    @Test func grantChangesOnDirtyHTMLExplainSourceWithoutLoadingAnUnsavedPage() async throws {
        let fixture = try HTMLResponseEncodingFixture()
        defer { fixture.dispose() }
        var document = fixture.document
        let tabID = fixture.tabID
        fixture.owner.setCurrentPreviewDocument { (tabID, document) }
        func update() {
            fixture.coordinator.update(host: fixture.host, document: document, tabID: tabID, owner: fixture.owner)
        }
        update()
        let saved = try await fixture.page(title: "Fixture")
        fixture.host.frame = .init(x: 0, y: 0, width: 96, height: 30)
        document = document.updatingText("<title>Never load unsaved content</title>")
        update()
        #expect(saved.superview === fixture.host)
        let selection = try #require(PreviewResourceFolderSelection.fixture(
            documentURL: fixture.documentURL, folderURL: fixture.folder
        ))
        let origin = try #require(fixture.owner.beginSelection(for: document))
        try await fixture.owner.install(selection, from: origin) { document }
        update()
        #expect(saved.superview == nil)
        #expect(!fixture.host.subviews.contains { $0 is WKWebView })
        let label = try Self.requireReadableExplanation(in: fixture.host)
        update()
        #expect(label.isDescendant(of: fixture.host))
        #expect(try Data(contentsOf: fixture.documentURL) == Data(fixture.document.text.utf8))
        document = fixture.document
        update()
        let page = try await fixture.page(title: "Fixture")
        #expect(page !== saved)
        #expect(!label.isDescendant(of: fixture.host))
    }

    @Test func staleNavigationCallbacksCannotSettleARecoveredSavedPage() async throws {
        let fixture = try HTMLResponseEncodingFixture()
        defer { fixture.dispose() }
        let selection = try #require(PreviewResourceFolderSelection.fixture(
            documentURL: fixture.documentURL, folderURL: fixture.folder
        ))
        let origin = try #require(fixture.owner.beginSelection(for: fixture.document))
        try await fixture.owner.install(selection, from: origin) { fixture.document }

        fixture.coordinator.update(host: fixture.host, document: fixture.document,
                                   tabID: fixture.tabID, owner: fixture.owner)
        let page = try await fixture.page(title: "Fixture")
        let handler = try #require(page.configuration.urlSchemeHandler(
            forURLScheme: HTMLPreviewNavigationPolicy.previewURLScheme
        ) as? BoundedHTMLPreviewHandler)
        let token = try #require(handler.load.grant)
        #expect(fixture.owner.owns(token, for: .html))

        // Both tokens come from the mounted WebKit view. Reporting a process death starts a new
        // recovery navigation; callbacks from the previous load must not settle or retire it.
        let stale = try #require(page.reload())
        fixture.coordinator.webViewWebContentProcessDidTerminate(page)
        let current = try #require(fixture.coordinator.pendingNavigation(in: page))
        #expect(current !== stale)
        let error = NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotLoadFromNetwork,
                            userInfo: [NSURLErrorFailingURLErrorKey: handler.load.mainURL])
        fixture.coordinator.webView(page, didFinish: stale)
        fixture.coordinator.webView(page, didFail: stale, withError: error)
        fixture.coordinator.webView(page, didFailProvisionalNavigation: stale, withError: error)
        #expect(fixture.coordinator.pendingNavigation(in: page) === current)
        #expect(fixture.host.subviews.contains(page))
        #expect(fixture.owner.owns(token, for: .html))

        fixture.coordinator.webView(page, didFailProvisionalNavigation: current, withError: error)
        #expect(fixture.coordinator.pendingNavigation(in: page) == nil)
        #expect(!fixture.host.subviews.contains(page))
        #expect(token.isRevoked)
        #expect(!fixture.owner.owns(token, for: .html))
        #expect(fixture.owner.hasGrant(for: fixture.document))
    }

    @Test func secondProcessLossRetiresThePageAndKeepsTheExplanationUntilANewSave() async throws {
        let fixture = try HTMLResponseEncodingFixture()
        defer { fixture.dispose() }
        let selection = try #require(PreviewResourceFolderSelection.fixture(
            documentURL: fixture.documentURL, folderURL: fixture.folder
        ))
        let origin = try #require(fixture.owner.beginSelection(for: fixture.document))
        try await fixture.owner.install(selection, from: origin) { fixture.document }
        let coordinator = fixture.coordinator
        func update() {
            coordinator.update(
                host: fixture.host,
                document: fixture.document,
                tabID: fixture.tabID,
                owner: fixture.owner
            )
        }
        update()
        let page = try await fixture.page(title: "Fixture")
        let handler = try #require(page.configuration.urlSchemeHandler(
            forURLScheme: HTMLPreviewNavigationPolicy.previewURLScheme
        ) as? BoundedHTMLPreviewHandler)
        let token = try #require(handler.load.grant)
        coordinator.webViewWebContentProcessDidTerminate(page)
        let retry = try #require(coordinator.pendingNavigation(in: page))
        try await fixture.wait { coordinator.pendingNavigation(in: page) == nil && !page.isLoading }
        try #require(fixture.owner.owns(token, for: .html))
        coordinator.webViewWebContentProcessDidTerminate(page)
        coordinator.webView(page, didFinish: retry)
        #expect(coordinator.pendingNavigation(in: page) == nil)
        #expect(!fixture.host.subviews.contains(page))
        #expect(token.isRevoked)
        #expect(!fixture.owner.owns(token, for: .html))
        #expect(fixture.owner.hasGrant(for: fixture.document))
        let fallback = try Self.requireReadableExplanation(in: fixture.host)
        update()
        try await Task.sleep(for: .milliseconds(350))
        #expect(try Self.requireReadableExplanation(in: fixture.host) === fallback)
        #expect(fixture.host.subviews.compactMap { $0 as? WKWebView }.isEmpty)
        let saved = fixture.document.updatingText("<title>Saved again</title>").markClean()
        let tab = fixture.tabID
        fixture.owner.setCurrentPreviewDocument { (tab, saved) }
        coordinator.update(host: fixture.host, document: saved, tabID: tab, owner: fixture.owner)
        let next = try await fixture.page(title: "Saved again")
        #expect(next !== page)
        coordinator.webViewWebContentProcessDidTerminate(page)
        #expect(fixture.host.subviews.contains(next))
    }

    @Test func disposingSavedPageRetiresItsWindowLoadWithoutClosingTheFolderGrant() async throws {
        let fixture = try HTMLResponseEncodingFixture()
        defer { fixture.dispose() }
        let selection = try #require(PreviewResourceFolderSelection.fixture(
            documentURL: fixture.documentURL, folderURL: fixture.folder
        ))
        let origin = try #require(fixture.owner.beginSelection(for: fixture.document))
        try await fixture.owner.install(selection, from: origin) { fixture.document }

        fixture.coordinator.update(host: fixture.host, document: fixture.document,
                                   tabID: fixture.tabID, owner: fixture.owner)
        let page = try await fixture.page(title: "Fixture")
        let handler = try #require(page.configuration.urlSchemeHandler(
            forURLScheme: HTMLPreviewNavigationPolicy.previewURLScheme
        ) as? BoundedHTMLPreviewHandler)
        let token = try #require(handler.load.grant)
        #expect(fixture.owner.owns(token, for: .html))
        fixture.coordinator.dispose(host: fixture.host)
        #expect(token.isRevoked)
        #expect(!fixture.owner.owns(token, for: .html))
        #expect(fixture.owner.hasGrant(for: fixture.document))
    }

    @Test func savedRevisionsReplaceTheWebViewAndDeliverTheirOwnMainBytes() async throws {
        let tabID = UUID()
        var document = FileDocument(text: "<html><head><title>Preview A</title></head><body>A</body></html>")
        let owner = PreviewResourceWindowState()
        owner.setCurrentPreviewDocument { (tabID, document) }
        let coordinator = SecuredHTMLPreviewView.Coordinator()
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 500, height: 400))
        let window = NSWindow(
            contentRect: host.bounds, styleMask: [.titled], backing: .buffered, defer: false
        )
        window.animationBehavior = .none
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer {
            coordinator.dispose(host: host)
            owner.close()
            window.orderOut(nil)
        }

        coordinator.update(host: host, document: document, tabID: tabID, owner: owner)
        let first = try await waitForPage(title: "Preview A", in: host)
        let firstHandler = try #require(first.configuration.urlSchemeHandler(
            forURLScheme: HTMLPreviewNavigationPolicy.previewURLScheme
        ) as? BoundedHTMLPreviewHandler)
        #expect(first.url == firstHandler.load.mainURL)
        #expect(String(data: firstHandler.load.mainData, encoding: .utf8)?.contains("Preview A") == true)
        assertResponsePolicy(coordinator, current: first, currentURL: firstHandler.load.mainURL)

        document = document.updatingText("<html><head><title>Preview B</title></head><body>B</body></html>")
            .markClean()
        coordinator.update(host: host, document: document, tabID: tabID, owner: owner)
        let second = try await waitForPage(title: "Preview B", in: host)
        let secondHandler = try #require(second.configuration.urlSchemeHandler(
            forURLScheme: HTMLPreviewNavigationPolicy.previewURLScheme
        ) as? BoundedHTMLPreviewHandler)
        #expect(second !== first)
        #expect(secondHandler.load.authority != firstHandler.load.authority)
        #expect(second.url == secondHandler.load.mainURL)
        assertResponsePolicy(
            coordinator, current: second, currentURL: secondHandler.load.mainURL,
            stale: first, staleURL: firstHandler.load.mainURL
        )
        coordinator.dispose(host: host)
        #expect(coordinator.responsePolicy(
            for: second, url: secondHandler.load.mainURL, canShowMIMEType: true
        ) == .cancel)
    }

    private func assertResponsePolicy(
        _ coordinator: SecuredHTMLPreviewView.Coordinator, current: WKWebView, currentURL: URL,
        stale: WKWebView? = nil, staleURL: URL? = nil
    ) {
        #expect(coordinator.responsePolicy(for: current, url: currentURL, canShowMIMEType: true) == .allow)
        #expect(coordinator.responsePolicy(
            for: current, url: currentURL.appendingPathComponent("local.svg"), canShowMIMEType: true
        ) == .allow)
        #expect(coordinator.responsePolicy(for: current, url: currentURL, canShowMIMEType: false) == .cancel)
        #expect(coordinator.responsePolicy(for: current, url: nil, canShowMIMEType: true) == .cancel)
        #expect(coordinator.responsePolicy(
            for: current, url: URL(string: "https://example.invalid/"), canShowMIMEType: true
        ) == .cancel)
        var userInfoURL = URLComponents(url: currentURL, resolvingAgainstBaseURL: false)
        userInfoURL?.user = "forged"
        #expect(userInfoURL?.url != nil)
        #expect(coordinator.responsePolicy(
            for: current, url: userInfoURL?.url, canShowMIMEType: true
        ) == .cancel)
        var portURL = URLComponents(url: currentURL, resolvingAgainstBaseURL: false)
        portURL?.port = 443
        #expect(portURL?.url != nil)
        #expect(coordinator.responsePolicy(for: current, url: portURL?.url, canShowMIMEType: true) == .cancel)
        if let stale, let staleURL {
            #expect(coordinator.responsePolicy(for: stale, url: staleURL, canShowMIMEType: true) == .cancel)
            #expect(coordinator.responsePolicy(for: current, url: staleURL, canShowMIMEType: true) == .cancel)
        }
    }

    private func waitForPage(title: String, in host: NSView) async throws -> WKWebView {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while ContinuousClock.now < deadline {
            if let view = host.subviews.compactMap({ $0 as? WKWebView }).first,
               view.title == title {
                return view
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        Issue.record("Native WebKit did not finish the expected immutable saved render: \(title)")
        throw BoundedHTMLPreviewError.denied
    }
}

extension SecuredHTMLPreviewNativeTests {
    @Test(arguments: ["html", "md"])
    func narrowUntrustedPreviewLeavesContentAndFolderActionVisible(_ suffix: String) throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("layout." + suffix)
        let document = FileCore.FileDocument(fileURL: url, text: "First line")
        let model = WorkspaceModel(tabStore: TabStore(recoveryBuffer: .isolatedForTest()))
        model.tabStore.newTab(document: document)
        let tab = try #require(model.tabStore.activeTab)
        let controls = Group {
            if suffix == "html" {
                HTMLPreviewPane(model: model, tab: tab, document: document, text: document.text)
            } else {
                VStack(spacing: 0) {
                    Color.clear.frame(minHeight: 30)
                    PreviewResourcesNotice(model: model, document: document)
                }
            }
        }.environment(\.locale, Locale(identifier: "fr"))
        let host = NSHostingController(rootView: controls)
        host.sizingOptions = []
        let size = CGSize(width: 96, height: 100)
        host.view.frame = NSRect(origin: .zero, size: size)
        host.view.layoutSubtreeIfNeeded()
        let measured = host.sizeThatFits(in: size)
        print("Preview space \(suffix), fr, proposed \(size), required \(measured)")
        #expect(measured.width <= size.width)
        #expect(measured.height <= size.height)
    }
}

extension SecuredHTMLPreviewNativeTests {
    @Test func returningFromSourceToADirtyPageProvidesAReadableAlternative() throws {
        let fixture = try HTMLResponseEncodingFixture()
        defer { fixture.dispose() }
        let document = fixture.document.updatingText("<p>Unsaved</p>")
        fixture.owner.setCurrentPreviewDocument { [tab = fixture.tabID] in (tab, document) }
        fixture.host.frame = NSRect(x: 0, y: 0, width: 96, height: 30)
        fixture.coordinator.update(host: fixture.host, document: document, tabID: fixture.tabID, owner: fixture.owner)
        #expect(!fixture.host.subviews.contains { $0 is WKWebView })
        let narrow = try Self.requireReadableExplanation(in: fixture.host)
        fixture.host.frame.size = CGSize(width: 480, height: 240)
        #expect(try Self.requireReadableExplanation(in: fixture.host) === narrow)
    }

    private static func requireReadableExplanation(in host: NSView) throws -> NSTextField {
        host.layoutSubtreeIfNeeded()
        let scroll = host.subviews.compactMap { $0 as? NSScrollView }.first
        let label = try #require((scroll?.documentView as? NSTextField)
            ?? host.subviews.compactMap { $0 as? NSTextField }.first)
        #expect(!label.stringValue.isEmpty)
        let width = label.bounds.width
        try #require(width > 0 && width <= host.bounds.width)
        let cell = try #require(label.cell)
        let needed = cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: 10000))
        #expect(label.bounds.height >= needed.height)
        #expect(label.visibleRect.height >= 14)
        if needed.height > host.bounds.height {
            let pane = try #require(scroll)
            #expect(pane.hasVerticalScroller)
            let lastLine = NSRect(x: 0, y: label.bounds.maxY - 10, width: 4, height: 10)
            label.scrollToVisible(lastLine)
            #expect(label.visibleRect.contains(lastLine))
        }
        return label
    }
}
