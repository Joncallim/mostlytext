import Foundation
import OSLog
import WebKit

private let coldStageLogger = Logger(subsystem: "app.mostlytext.diagram", category: "finder-cold-stage")

private func recordColdStage(_ stage: StaticString) {
    guard CommandLine.arguments.last == "--source-worker" else { return }
    coldStageLogger.notice("Mermaid WebKit stage: \(stage.description, privacy: .public)")
}

/// Completes a harness load only for the navigation returned by its own `loadFileURL` call.
/// A late callback for a different navigation cannot make an unready page appear ready.
@MainActor
final class DiagramHarnessNavigationCompletion {
    private var navigation: WKNavigation?
    private var continuation: CheckedContinuation<Void, any Error>?

    var isPending: Bool {
        continuation != nil
    }

    func begin(
        _ continuation: CheckedContinuation<Void, any Error>,
        start: () -> WKNavigation?
    ) {
        guard self.continuation == nil else {
            continuation.resume(throwing: DiagramPoolError.pageUnavailable)
            return
        }
        self.continuation = continuation
        guard let navigation = start() else {
            complete(.failure(DiagramPoolError.pageUnavailable))
            return
        }
        self.navigation = navigation
    }

    func finish(for callback: WKNavigation?, with result: Result<Void, any Error>) {
        guard let navigation, let callback, navigation === callback else { return }
        complete(result)
    }

    func terminate(with error: any Error) {
        complete(.failure(error))
    }

    private func complete(_ result: Result<Void, any Error>) {
        guard let continuation else { return }
        self.continuation = nil
        navigation = nil
        continuation.resume(with: result)
    }
}

/// Only typed values cross the page callback boundary. WebKit's raw bridged
/// `Any` remains on the main actor; Mermaid also consumes an encoded PNG.
public struct DiagramHarnessResult: Sendable {
    public let succeeded: Bool
    public let message: String?
    public let failurePhase: String?
    public let outputTooLargeByteCount: Int?
    public let svg: String?
    public let pngBase64: String?
    public let width: Double
    public let height: Double

    init?(webKitValue: Any) {
        guard let values = webKitValue as? [String: Any],
              let succeeded = values["ok"] as? Bool
        else { return nil }
        self.succeeded = succeeded
        message = values["message"] as? String
        failurePhase = values["failurePhase"] as? String
        outputTooLargeByteCount = (values["outputTooLargeByteCount"] as? NSNumber)?.intValue
        svg = values["svg"] as? String
        pngBase64 = values["png"] as? String
        width = (values["width"] as? NSNumber)?.doubleValue ?? 0
        height = (values["height"] as? NSNumber)?.doubleValue ?? 0
    }
}

/// One offscreen, never-displayed page hosting a bundled JS harness,
/// generalized from `MermaidHarnessPage` (epic-20-implementation.md §10)
/// to be renderer-agnostic — this type owns the pool/page lifecycle and
/// security containment; it does not know what JS API a particular
/// diagram language exposes, only how to safely load a harness resource
/// directory and evaluate script against it (epic-21-implementation.md
/// §3.1).
///
/// Security containment is layered; no single control is relied on alone:
/// - `websiteDataStore = .nonPersistent()`: no cookies/storage survive.
/// - File-backed pages use `loadFileURL(_:allowingReadAccessTo:)` to scope
///   reads to the bundled resource directory. A D2 scheme page instead
///   serves only an explicit set of bundled resource names.
/// - A `WKNavigationDelegate` that cancels any navigation whose
///   destination is outside the page's one approved harness location.
/// - A `WKUIDelegate` that denies any popup/new-window request.
/// - The harness page's own Content-Security-Policy (each language's own
///   harness HTML) additionally blocks network `fetch`/`XHR`/`WebSocket`.
@MainActor
public final class DiagramHarnessPage: NSObject, WKNavigationDelegate, WKUIDelegate {
    private let webView: WKWebView
    private let allowedDirectory: URL
    private let navigationURL: URL
    private let schemeHandler: BundledDiagramSchemeHandler?
    private let schemeHarnessURL: URL?
    private let loadCompletion = DiagramHarnessNavigationCompletion()
    private var evaluations: [UUID: CheckedContinuation<DiagramHarnessResult, any Error>] = [:]

    /// App-owned callbacks still awaiting a WebKit result; kept internal for
    /// lifecycle diagnostics and deterministic teardown tests.
    var pendingEvaluationCount: Int {
        evaluations.count
    }

    /// WebKit's content process behind this page died (memory pressure, a crash in a huge diagram). Every
    /// later evaluation would fail, so the pool replaces a terminated page instead of reusing it.
    public private(set) var isTerminated = false

    /// `NSObject` does not permit an `async`/`throws` designated
    /// initializer, so construction is split exactly like
    /// `MermaidHarnessPage`'s own: this factory resolves the bundled
    /// harness and performs the async page load, while the designated
    /// initializer stays synchronous.
    public static func make(
        harnessResourceName: String,
        bundle: Bundle,
        bundledSchemeResourceNames: Set<String>? = nil
    ) async throws -> DiagramHarnessPage {
        guard let harnessURL = bundle.url(forResource: harnessResourceName, withExtension: "html") else {
            throw DiagramPoolError.pageUnavailable
        }
        let allowedDirectory = harnessURL.deletingLastPathComponent()
        let handler: BundledDiagramSchemeHandler?
        let schemeHarnessURL: URL?
        if let names = bundledSchemeResourceNames {
            guard names.contains("\(harnessResourceName).html"),
                  let made = BundledDiagramSchemeHandler(
                      bundle: bundle, allowedDirectory: allowedDirectory, names: names
                  ),
                  let schemeURL = BundledDiagramSchemeHandler.url(for: "\(harnessResourceName).html")
            else { throw DiagramPoolError.pageUnavailable }
            handler = made
            schemeHarnessURL = schemeURL
        } else {
            handler = nil
            schemeHarnessURL = nil
        }
        recordColdStage("before WKWebView construction")
        let page = DiagramHarnessPage(allowedDirectory: allowedDirectory, schemeHandler: handler,
                                      schemeHarnessURL: schemeHarnessURL,
                                      navigationURL: schemeHarnessURL ?? harnessURL)
        recordColdStage("after WKWebView construction")
        do {
            try await page.load(harnessURL: harnessURL)
            return page
        } catch {
            page.teardown()
            throw error
        }
    }

    private init(allowedDirectory: URL, schemeHandler: BundledDiagramSchemeHandler?, schemeHarnessURL: URL?,
                 navigationURL: URL) {
        self.allowedDirectory = allowedDirectory
        self.schemeHandler = schemeHandler
        self.schemeHarnessURL = schemeHarnessURL
        self.navigationURL = navigationURL

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.preferences.inactiveSchedulingPolicy = .none
        let pagePreferences = WKWebpagePreferences()
        pagePreferences.allowsContentJavaScript = true
        configuration.defaultWebpagePreferences = pagePreferences
        if let schemeHandler {
            configuration.setURLSchemeHandler(schemeHandler, forURLScheme: BundledDiagramSchemeHandler.scheme)
        }

        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
    }

    private func load(harnessURL: URL) async throws {
        try Task.checkCancellation()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                guard !isTerminated else {
                    continuation.resume(throwing: DiagramPoolError.pageUnavailable)
                    return
                }
                recordColdStage("before navigation request")
                loadCompletion.begin(continuation) {
                    if let schemeHarnessURL {
                        webView.load(URLRequest(url: schemeHarnessURL))
                    } else {
                        webView.loadFileURL(harnessURL, allowingReadAccessTo: allowedDirectory)
                    }
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.teardown() }
        }
    }

    /// Evaluates `functionBody` (a `callAsyncJavaScript` body) with
    /// `arguments` bound directly — never string-interpolated — via
    /// WebKit's own argument-binding mechanism, matching
    /// `MermaidHarnessPage.render`'s exact pattern. Validates the shared
    /// result fields on the main actor before completing the continuation;
    /// each language still interprets success and syntax failures itself.
    public func evaluate(_ functionBody: String, arguments: [String: Any]) async throws -> DiagramHarnessResult {
        try Task.checkCancellation()
        guard !isTerminated else { throw DiagramPoolError.pageUnavailable }
        let id = UUID()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                guard !isTerminated else {
                    continuation.resume(throwing: DiagramPoolError.pageUnavailable)
                    return
                }
                evaluations[id] = continuation
                recordColdStage("before JavaScript evaluation")
                webView.callAsyncJavaScript(
                    functionBody,
                    arguments: arguments,
                    in: nil,
                    in: .page
                ) { [weak self] result in
                    recordColdStage("JavaScript callback")
                    self?.finishEvaluation(id, with: result.flatMap { value in
                        guard let parsed = DiagramHarnessResult(webKitValue: value) else {
                            return .failure(DiagramPoolError.pageUnavailable)
                        }
                        return .success(parsed)
                    })
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.finishEvaluation(id, with: .failure(CancellationError()))
            }
        }
    }

    public func teardown() {
        isTerminated = true
        loadCompletion.terminate(with: DiagramPoolError.pageUnavailable)
        let pending = evaluations
        evaluations.removeAll()
        for continuation in pending.values {
            continuation.resume(throwing: DiagramPoolError.pageUnavailable)
        }
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.stopLoading()
    }

    // MARK: - WKNavigationDelegate

    public func webView(_: WKWebView, didStartProvisionalNavigation _: WKNavigation!) {
        recordColdStage("provisional navigation started")
    }

    public func webView(_: WKWebView, didCommit _: WKNavigation!) {
        recordColdStage("navigation committed")
    }

    public func webView(_: WKWebView, didFinish navigation: WKNavigation!) {
        recordColdStage("navigation finished")
        loadCompletion.finish(for: navigation, with: .success(()))
    }

    public func webViewWebContentProcessDidTerminate(_: WKWebView) {
        recordColdStage("WebContent terminated")
        isTerminated = true
        loadCompletion.terminate(with: DiagramPoolError.pageUnavailable)
        let pending = evaluations
        evaluations.removeAll()
        for continuation in pending.values {
            continuation.resume(throwing: DiagramPoolError.pageUnavailable)
        }
    }

    public func webView(_: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        loadCompletion.finish(for: navigation, with: .failure(error))
    }

    public func webView(_: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        recordColdStage("provisional navigation failed")
        loadCompletion.finish(for: navigation, with: .failure(error))
    }

    private func finishEvaluation(_ id: UUID, with result: Result<DiagramHarnessResult, any Error>) {
        guard let continuation = evaluations.removeValue(forKey: id) else { return }
        continuation.resume(with: result)
    }

    public func webView(
        _: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
    ) {
        let permitted = DiagramNavigationPolicy.allowsHarnessNavigation(
            navigationAction.request.url, harnessURL: navigationURL
        )
        guard permitted else {
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    // MARK: - WKUIDelegate

    public func webView(
        _: WKWebView,
        createWebViewWith _: WKWebViewConfiguration,
        for _: WKNavigationAction,
        windowFeatures _: WKWindowFeatures
    ) -> WKWebView? {
        nil
    }
}
