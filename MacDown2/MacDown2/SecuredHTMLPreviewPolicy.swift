import Preview
import WebKit

/// WebKit can start a connection for a resource hint before the navigation delegate sees a request.
/// Share the fixed filter across windows. Never include a URL, grant or document in the rule store.
@MainActor
enum SecuredHTMLPreviewPolicy {
    private static let filter = #"[{"trigger":{"url-filter":"^https?:"},"action":{"type":"block"}}]"#
    private static var compiled: WKContentRuleList?
    private static var preparation: Task<Void, Never>?

    static func rules() async -> WKContentRuleList? {
        if let compiled {
            return compiled
        }
        if preparation == nil {
            preparation = Task {
                defer { preparation = nil }
                compiled = try? await WKContentRuleListStore.default()?.compileContentRuleList(
                    forIdentifier: "MostlyText.BlockPreviewNetwork", encodedContentRuleList: filter
                )
            }
        }
        await preparation?.value
        return compiled
    }

    static func configuration(handler: BoundedHTMLPreviewHandler, rules: WKContentRuleList) -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.websiteDataStore = .nonPersistent()
        configuration.setURLSchemeHandler(handler, forURLScheme: HTMLPreviewNavigationPolicy.previewURLScheme)
        install(rules, on: configuration.userContentController)
        return configuration
    }

    /// A blocked navigation can still cause WebKit to warm a link's connection. Cancel that
    /// activation before the browser's default action. No page script, bridge or source interpolation.
    private static func install(_ rules: WKContentRuleList, on controller: WKUserContentController) {
        controller.add(rules)
        controller.addUserScript(WKUserScript(
            source: preventRemoteActivation, injectionTime: .atDocumentStart, forMainFrameOnly: false,
            in: .defaultClient
        ))
    }

    private static let preventRemoteActivation = """
    (() => {
        // A closed shadow tree exposes only its host. Never authorize an unseen default action.
        // Plain text inside a local link (for example a span) can look exactly like that host.
        // In that case activate only the visible, verified control, still subject to the delegate.
        const hosts = 'article,aside,blockquote,body,div,footer,h1,h2,h3,h4,h5,h6,header,main,nav,p,section,span';
        const preventNetwork = event => {
            const path = event.composedPath();
            const origin = path[0];
            for (const node of path) {
                if (node instanceof HTMLAnchorElement || node instanceof HTMLAreaElement) {
                    if (node.protocol === 'http:' || node.protocol === 'https:') return event.preventDefault();
                } else if (node instanceof SVGAElement) {
                    const target = URL.parse(node.href.animVal, node.baseURI);
                    if (target?.protocol === 'http:' || target?.protocol === 'https:') return event.preventDefault();
                }
            }
            if (!(origin instanceof HTMLElement) || origin.shadowRoot ||
                !(origin.matches(hosts) || origin.localName.includes('-'))) return;
            event.preventDefault();
            if (!event.isTrusted || event.type !== 'click' || event.button !== 0 ||
                event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
            const control = path.find(node =>
                node instanceof HTMLElement && node.matches('a[href],summary,label,button'));
            if (!control) return;
            if (control instanceof HTMLAnchorElement &&
                (control.protocol !== location.protocol || control.host !== location.host)) return;
            control.click();
        };
        for (const type of ['click', 'auxclick']) {
            window.addEventListener(type, preventNetwork, {capture: true, passive: false});
        }
    })();
    """
}
