import AppKit
import Foundation
@testable import MacDown2
import Testing
import WebKit

extension SecuredHTMLPreviewNativeTests {
    enum LinkTrial: CaseIterable {
        case hint, click, keyboard, component
    }

    /// Navigation refusal and an empty HTTP log both miss a connection that sends no request.
    /// Keep each target on its own port so a pooled connection cannot mask the other path.
    @Test(arguments: LinkTrial.allCases)
    func savedHTMLDoesNotConnectBeforeARequest(trial: LinkTrial) async throws {
        let observer = try await HTMLPreviewLoopbackObserver.start()
        defer { observer.stop() }
        try await observer.verifyConnectionControls()
        let baseline = await observer.connectionCount
        try await exercisePage(port: observer.port.rawValue, trial: trial)
        // Include queued network-process work after the page closes.
        try await Task.sleep(for: .milliseconds(250))
        let observed = await observer.connectionCount
        #expect(observed == baseline, "A saved HTML preview reached the loopback target")
        try await observer.verifyWebKitConnectionControl()
    }

    private func exercisePage(port: UInt16, trial: LinkTrial) async throws {
        let target = "http://127.0.0.1:\(port)"
        let head = trial == .hint ? "<link rel='preconnect' href='\(target)'>" : ""
        let link = trial == .component ? """
        <span id="remote"><template shadowrootmode="closed"><a href="\(target)/link">Remote</a></template></span>
        """ : """
        <a id="remote" href="\(target)/link"><strong>Remote</strong></a>
        """
        let source = """
        <!doctype html><title>Links</title>\(head)
        \(link)
        <a id="local" href="#finish"><span>Jump down</span></a>
        <details id="disclosure"><summary><span id="expand">More</span></summary>More text</details>
        <div style="height: 900px"></div><p id="finish">End</p>
        """
        let fixture = try HTMLResponseEncodingFixture(sourceBytes: Data(source.utf8))
        defer { fixture.dispose() }
        fixture.coordinator.update(
            host: fixture.host, document: fixture.document, tabID: fixture.tabID, owner: fixture.owner
        )
        let view = try await fixture.page(title: "Links")
        let main = try #require(view.url)
        #expect(!view.configuration.defaultWebpagePreferences.allowsContentJavaScript)
        let keyboard = trial == .keyboard
        if trial != .hint {
            try await activate("remote", keyboard: keyboard, in: view, window: fixture.window)
            #expect(view.url == main)
        }
        if trial == .component {
            try await activate("expand", keyboard: false, in: view, window: fixture.window)
            let open = try await view.evaluateJavaScript("document.getElementById('disclosure').open")
            #expect(open as? Bool == true)
        }
        try await activate("local", keyboard: keyboard, in: view, window: fixture.window)
        try await fixture.wait { view.url?.fragment == "finish" }
        #expect(try Data(contentsOf: fixture.documentURL) == Data(source.utf8))
    }

    private func activate(_ id: String, keyboard: Bool, in view: WKWebView, window: NSWindow) async throws {
        let coordinates = try await view.evaluateJavaScript("""
        (() => {
            const anchor = document.getElementById('\(id)');
            const rect = anchor.getBoundingClientRect();
            window.lastHit = '';
            // Ignore clicks forwarded to the control. The actual input must still reach it.
            anchor.addEventListener('click', function observe(event) {
                if (!event.isTrusted) return;
                window.lastHit = anchor.id;
                anchor.removeEventListener('click', observe);
            });
            if (!rect.width || !rect.height) return [];
            return [rect.x + rect.width / 2, rect.y + rect.height / 2];
        })()
        """)
        let position = try #require(coordinates as? [Double])
        try #require(position.count == 2)
        let point = CGPoint(x: position[0], y: view.isFlipped ? position[1] : view.bounds.height - position[1])
        try #require(view.visibleRect.contains(point))
        if keyboard {
            try await pressReturn(on: id, in: view, window: window)
        } else {
            let location = view.convert(point, to: nil)
            for type: NSEvent.EventType in [.leftMouseDown, .leftMouseUp] {
                let event = try #require(NSEvent.mouseEvent(
                    with: type, location: location, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
                ))
                window.sendEvent(event)
            }
        }
        let deadline = ContinuousClock.now.advanced(by: .seconds(3))
        while ContinuousClock.now < deadline {
            if try await view.evaluateJavaScript("window.lastHit") as? String == id {
                return
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        Issue.record("No trusted activation reached \(id)")
    }

    private func pressReturn(on id: String, in view: WKWebView, window: NSWindow) async throws {
        try #require(window.makeFirstResponder(view))
        let focused = try await view.evaluateJavaScript("""
        document.getElementById('\(id)').focus(); document.activeElement.id
        """)
        try #require(focused as? String == id)
        for type: NSEvent.EventType in [.keyDown, .keyUp] {
            let event = try #require(NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: "\r",
                charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36
            ))
            window.sendEvent(event)
        }
    }

    @Test func unavailableProtectionPresentsSourceInsteadOfLoadingTheDocument() async throws {
        let fixture = try HTMLResponseEncodingFixture()
        defer { fixture.dispose() }
        let coordinator = SecuredHTMLPreviewView.Coordinator { nil }
        defer { coordinator.dispose(host: fixture.host) }
        coordinator.update(host: fixture.host, document: fixture.document, tabID: fixture.tabID, owner: fixture.owner)
        try await fixture.wait { !fixture.host.subviews.isEmpty }
        #expect(!fixture.host.subviews.contains { $0 is WKWebView })
        let scroll = try #require(fixture.host.subviews.first as? NSScrollView)
        let message = try #require(scroll.documentView as? NSTextField)
        #expect(!message.stringValue.isEmpty)
        #expect(try Data(contentsOf: fixture.documentURL) == Data(fixture.document.text.utf8))
    }

    @Test(arguments: [false, true])
    func lateProtectionCannotReplaceANewerPageOrReviveAClosedView(dispose: Bool) async throws {
        let fixture = try HTMLResponseEncodingFixture()
        defer { fixture.dispose() }
        let rules = await SecuredHTMLPreviewPolicy.rules()
        try #require(rules != nil)
        var pending: CheckedContinuation<Void, Never>?
        var finished = false
        var calls = 0
        let coordinator = SecuredHTMLPreviewView.Coordinator {
            calls += 1
            if calls == 1 {
                await withCheckedContinuation { pending = $0 }
                finished = true
            }
            return rules
        }
        defer {
            coordinator.dispose(host: fixture.host)
            pending?.resume()
        }
        var document = fixture.document
        let tab = fixture.tabID
        fixture.owner.setCurrentPreviewDocument { (tab, document) }
        coordinator.update(host: fixture.host, document: document, tabID: tab, owner: fixture.owner)
        try await fixture.wait { pending != nil }
        #expect(fixture.host.subviews.isEmpty)
        var replacement: WKWebView?
        if dispose {
            coordinator.dispose(host: fixture.host)
        } else {
            document = document.updatingText("<title>Next</title>Replacement").markClean()
            coordinator.update(host: fixture.host, document: document, tabID: tab, owner: fixture.owner)
            replacement = try await fixture.page(title: "Next")
        }
        let delayed = try #require(pending)
        pending = nil
        delayed.resume()
        try await fixture.wait { finished }
        if let replacement {
            #expect(fixture.host.subviews.count == 1)
            #expect(fixture.host.subviews.first === replacement)
            #expect(replacement.title == "Next")
        } else {
            #expect(fixture.host.subviews.isEmpty)
        }
    }
}
