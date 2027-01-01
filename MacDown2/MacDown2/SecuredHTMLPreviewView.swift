import FileCore
import Preview
import SwiftUI
import WebKit

private struct SecuredHTMLIdentity: Equatable {
    let tabID: UUID
    let documentID: String
    let recoveryEpoch: UUID
    let fileURL: URL?
    let savedGeneration: UInt
    let grantRevision: UUID

    func sameDocument(as other: Self) -> Bool {
        tabID == other.tabID && documentID == other.documentID
            && recoveryEpoch == other.recoveryEpoch && fileURL == other.fileURL
            && grantRevision == other.grantRevision
    }
}

private struct SecuredHTMLPage {
    let identity: SecuredHTMLIdentity
    let load: BoundedHTMLPreviewLoad
    let handler: BoundedHTMLPreviewHandler
    let webView: WKWebView
    let token: PreviewResourceLoad?
    var pendingNavigation: WKNavigation?
    var crashReloads = 0
}

/// Saved-HTML preview. Each accepted render replaces its child WKWebView, configuration and immutable scheme
/// handler. Local subresources require this document window's explicit, still-current folder attachment.
struct SecuredHTMLPreviewView: NSViewRepresentable {
    let document: FileCore.FileDocument
    let tabID: UUID

    @Environment(\.previewResourceWindowState) private var owner

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context _: Context) -> NSView {
        NSView()
    }

    func updateNSView(_ host: NSView, context: Context) {
        context.coordinator.update(host: host, document: document, tabID: tabID, owner: owner)
    }

    static func dismantleNSView(_ host: NSView, coordinator: Coordinator) {
        coordinator.dispose(host: host)
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        private var page: SecuredHTMLPage?
        private weak var pageOwner: PreviewResourceWindowState?
        private var scheduled: SecuredHTMLIdentity?
        private var exhausted: SecuredHTMLIdentity?
        private var reloadTask: Task<Void, Never>?
        private var disposed = false
        private let prepareRules: @MainActor () async -> WKContentRuleList?

        init(prepareRules: @escaping @MainActor () async -> WKContentRuleList? = SecuredHTMLPreviewPolicy.rules) {
            self.prepareRules = prepareRules
            super.init()
        }

        func update(host: NSView, document: FileCore.FileDocument,
                    tabID: UUID, owner: PreviewResourceWindowState?) {
            guard !disposed else { return }
            let identity = SecuredHTMLIdentity(
                tabID: tabID, documentID: document.id, recoveryEpoch: document.recoveryEpoch,
                fileURL: document.fileURL, savedGeneration: document.mutationGeneration,
                grantRevision: owner?.revision ?? UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
            )
            if let page, !page.identity.sameDocument(as: identity) {
                retireCurrent()
            }
            guard document.state == .clean else {
                cancelScheduled()
                // A changed grant retires the previous immutable page.
                // Never replace it with an unsaved render.
                if page == nil, host.subviews.isEmpty {
                    showFailure(in: host)
                }
                return
            }
            guard page?.identity != identity, scheduled != identity else { return }
            cancelScheduled()
            // A SwiftUI refresh after a crash must not renew the retry budget.
            guard exhausted != identity else { return }
            scheduled = identity
            reloadTask = Task { @MainActor [weak self, weak host, weak owner, prepareRules] in
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled else { return }
                let rules = await prepareRules()
                guard let self, let host, !Task.isCancelled, !disposed, scheduled == identity else { return }
                scheduled = nil
                reloadTask = nil
                begin(identity: identity, document: document, host: host, owner: owner, rules: rules)
            }
        }

        func dispose(host: NSView) {
            guard !disposed else { return }
            disposed = true
            cancelScheduled()
            retireCurrent()
            host.subviews.forEach { $0.removeFromSuperview() }
        }

        private func begin(identity: SecuredHTMLIdentity, document: FileCore.FileDocument,
                           host: NSView, owner: PreviewResourceWindowState?, rules: WKContentRuleList?) {
            guard !disposed else { return }
            // The owner reads its current window model before replacing the old HTML token. A delayed task for
            // a same-text Save As or prior source generation cannot retire the newer page.
            guard let owner, owner.isCurrentPreview(
                document, tabID: identity.tabID,
                sourceGeneration: identity.savedGeneration, grantRevision: identity.grantRevision
            ) else { return }
            guard let rules else {
                exhausted = identity
                retireCurrent()
                showFailure(in: host)
                return
            }
            let token = owner.beginPreviewLoad(
                for: document, tabID: identity.tabID,
                sourceGeneration: identity.savedGeneration,
                grantRevision: identity.grantRevision, consumer: .html
            )
            guard owner.revision == identity.grantRevision else {
                if let token {
                    owner.retire(.html, matching: token)
                }
                return
            }
            exhausted = nil
            retireCurrent()
            host.subviews.forEach { $0.removeFromSuperview() }
            do {
                let load = try BoundedHTMLPreviewLoad(document: document, source: document.text, grant: token)
                let handler = BoundedHTMLPreviewHandler(load: load)
                let configuration = SecuredHTMLPreviewPolicy.configuration(handler: handler, rules: rules)
                let webView = WKWebView(frame: host.bounds, configuration: configuration)
                webView.autoresizingMask = [.width, .height]
                webView.navigationDelegate = self
                webView.uiDelegate = self
                host.addSubview(webView)
                page = SecuredHTMLPage(identity: identity, load: load, handler: handler,
                                       webView: webView, token: token)
                pageOwner = owner
                guard let navigation = webView.load(URLRequest(url: load.mainURL)) else {
                    failDirectLoad(in: webView)
                    return
                }
                page?.pendingNavigation = navigation
            } catch {
                if let token {
                    owner.retire(.html, matching: token)
                }
                showFailure(in: host)
            }
        }

        private func cancelScheduled() {
            reloadTask?.cancel()
            reloadTask = nil
            scheduled = nil
        }

        private func retireCurrent() {
            guard let old = page else { return }
            let owner = pageOwner
            page = nil
            pageOwner = nil
            old.handler.dispose()
            old.webView.stopLoading()
            old.webView.navigationDelegate = nil
            old.webView.uiDelegate = nil
            old.webView.removeFromSuperview()
            if let token = old.token {
                owner?.retire(.html, matching: token)
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
            guard let page, page.webView === webView else { decisionHandler(.cancel); return }
            // A same-authority resource is readable inside this page, but it must not become a browser download.
            guard !action.shouldPerformDownload else { decisionHandler(.cancel); return }
            let target: HTMLPreviewNavigationAction.Target = if let frame = action.targetFrame {
                frame.isMainFrame ? .mainFrame : .subframe
            } else {
                .newWindow
            }
            let requestURL = action.request.url
            let sameDocument = if let requestURL, let currentURL = webView.url {
                strippedFragment(requestURL) == strippedFragment(currentURL)
            } else {
                false
            }
            let decision = HTMLPreviewNavigationPolicy.decision(
                for: HTMLPreviewNavigationAction(url: requestURL, isSameDocument: sameDocument, target: target),
                policy: page.load.policy
            )
            let sameAuthority = requestURL?.scheme == HTMLPreviewNavigationPolicy.previewURLScheme
                && requestURL?.host == page.load.authority
            decisionHandler(decision == .allow && sameAuthority ? .allow : .cancel)
        }

        func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                     decisionHandler: @escaping @MainActor @Sendable (WKNavigationResponsePolicy) -> Void) {
            decisionHandler(responsePolicy(
                for: webView, url: response.response.url, canShowMIMEType: response.canShowMIMEType
            ))
        }

        /// WebKit can deliver a response after a page has been superseded. The old view and its authority must
        /// not receive a new policy decision, even if its MIME is otherwise renderable.
        func responsePolicy(for webView: WKWebView, url: URL?, canShowMIMEType: Bool) -> WKNavigationResponsePolicy {
            guard let page, page.webView === webView, let url,
                  url.scheme?.lowercased() == HTMLPreviewNavigationPolicy.previewURLScheme,
                  url.host == page.load.authority,
                  url.user == nil, url.password == nil, url.port == nil,
                  canShowMIMEType else { return .cancel }
            return .allow
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard page?.webView === webView, page?.pendingNavigation === navigation else { return }
            page?.pendingNavigation = nil
        }

        /// Exposes the active WebKit token to app-target regression tests without changing its ownership.
        func pendingNavigation(in webView: WKWebView) -> WKNavigation? {
            guard page?.webView === webView else { return nil }
            return page?.pendingNavigation
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                     withError error: Error) {
            handleLoadFailure(error, navigation: navigation, in: webView)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            handleLoadFailure(error, navigation: navigation, in: webView)
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            guard page?.webView === webView else { return }
            guard page?.crashReloads == 0, scheduled == nil else {
                failDirectLoad(in: webView)
                return
            }
            page?.crashReloads += 1
            guard let navigation = webView.reload() else {
                failDirectLoad(in: webView)
                return
            }
            page?.pendingNavigation = navigation
        }

        private func handleLoadFailure(_ error: Error, navigation: WKNavigation?, in webView: WKWebView) {
            guard let page, page.webView === webView,
                  let navigation, let pending = page.pendingNavigation, pending === navigation
            else { return }
            let nsError = error as NSError
            guard nsError.code != NSURLErrorCancelled, nsError.code != 102,
                  let failingURL = nsError.userInfo[NSURLErrorFailingURLErrorKey] as? URL,
                  failingURL == page.load.mainURL else { return }
            failDirectLoad(in: webView)
        }

        private func failDirectLoad(in webView: WKWebView) {
            guard page?.webView === webView else { return }
            if page?.crashReloads == 1 {
                exhausted = page?.identity
            }
            let host = webView.superview
            retireCurrent()
            if let host {
                showFailure(in: host)
            }
        }

        private func showFailure(in host: NSView) {
            host.subviews.forEach { $0.removeFromSuperview() }
            let explanation = NSTextField(wrappingLabelWithString: String(localized:
                "HTML preview unavailable for this document. Switch to Source to read it."))
            let scroll = HTMLPreviewExplanation(frame: host.bounds)
            scroll.autoresizingMask = [.width, .height]
            scroll.drawsBackground = false
            scroll.hasVerticalScroller = true
            scroll.autohidesScrollers = true
            scroll.documentView = explanation
            host.addSubview(scroll)
            scroll.needsLayout = true
        }

        func webView(_: WKWebView, createWebViewWith _: WKWebViewConfiguration,
                     for _: WKNavigationAction, windowFeatures _: WKWindowFeatures) -> WKWebView? {
            nil
        }

        private func strippedFragment(_ url: URL?) -> String? {
            guard let url, var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            else { return nil }
            components.fragment = nil
            return components.string
        }
    }
}

/// A split can be narrower than the explanation, or shorter than one
/// paragraph after the user opens Find. Keep the full message reachable.
private final class HTMLPreviewExplanation: NSScrollView {
    override func layout() {
        super.layout()
        guard let label = documentView as? NSTextField, let cell = label.cell else { return }
        let width = max(1, contentSize.width)
        let proposal = NSRect(x: 0, y: 0, width: width, height: .greatestFiniteMagnitude)
        let height = ceil(cell.cellSize(forBounds: proposal).height)
        let size = NSSize(width: width, height: max(height, contentSize.height))
        if label.frame.size != size {
            label.setFrameSize(size)
        }
    }
}
