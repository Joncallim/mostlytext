import AppKit
import ApplicationServices
import Foundation
import Testing

extension HeadingNativeHarness {
    private struct ClientResult: Sendable {
        let status: Int32
        let stage: String
        let matches: Int
        let visited: Int
        var actions: [String] = []
        var candidates: [String] = []
    }

    static var lastLinkClientDiagnostic = ""

    static func hasLink(label: String) async -> Bool {
        linkCount(label: label) == 1
    }

    /// Only a complete search can establish absence. An unavailable window,
    /// interrupted search or ambiguous result does not count as zero links.
    static func linkCount(
        label: String, until deadline: ContinuousClock.Instant = .now.advanced(by: .seconds(5))
    ) -> Int? {
        guard ContinuousClock.now < deadline else { return nil }
        let result = nativeInspect(label: label, press: false, deadline: deadline)
        lastLinkClientDiagnostic = "Native link lookup stage=\(result.stage) status=\(result.status) " +
            "matches=\(result.matches) visited=\(result.visited) candidates=\(result.candidates)"
        return result.status == AXError.success.rawValue && ContinuousClock.now < deadline ? result.matches : nil
    }

    /// Same-process AX calls can synchronously enter AppKit providers, so the
    /// client must use the app's main thread as well as its finite API bounds.
    static func pressLink(label: String) async throws {
        let result = nativeInspect(label: label, press: true)
        print("Heading AX client stage=\(result.stage) status=\(result.status) " +
            "matches=\(result.matches) visited=\(result.visited) actions=\(result.actions)")
        try #require(result.status == AXError.success.rawValue && result.matches == 1,
                     "The bounded native client must press exactly one real link in its focused window")
    }

    private final class PressReceiver: NSObject {
        var presses = 0
        @objc func press(_: Any?) {
            presses += 1
        }
    }

    /// Discriminates AX transport from the actual TOC. The control is removed
    /// before the production fixture is inspected and never calls its actions.
    static func requireNativePressTransport(restoring window: NSWindow) throws {
        let receiver = PressReceiver()
        let button = NSButton(title: "Heading native transport control", target: receiver,
                              action: #selector(PressReceiver.press(_:)))
        button.setAccessibilityLabel("Heading native transport control")
        let control = NSWindow(contentRect: .init(x: 0, y: 0, width: 240, height: 50),
                               styleMask: [.titled], backing: .buffered, defer: false)
        control.isReleasedWhenClosed = false
        control.animationBehavior = .none
        control.contentView = button
        let focus = window.firstResponder
        defer {
            control.orderOut(nil)
            control.close()
            window.makeKeyAndOrderFront(nil)
            window.makeKey()
            window.makeFirstResponder(focus)
        }
        control.makeKeyAndOrderFront(nil)
        control.makeKey()
        try #require(NSApp.keyWindow === control)
        // The focused button window has no links. Only a completed search
        // may establish that, even when the expected label matches its button.
        try #require(linkCount(label: "Heading native transport control", until: .now) == nil)
        try #require(linkCount(label: "Heading native transport control") == 0)
        let result = nativeInspect(label: "Heading native transport control", press: true,
                                   role: NSAccessibility.Role.button.rawValue)
        print("Native AX control status=\(result.status) stage=\(result.stage) actions=\(result.actions)")
        try #require(result.status == AXError.success.rawValue && result.matches == 1 && receiver.presses == 1,
                     "The same native AX client must press a known real button exactly once")
    }

    private static func nativeInspect(
        label: String, press: Bool, role expectedRole: String = "AXLink",
        deadline: ContinuousClock.Instant = .now.advanced(by: .seconds(5))
    ) -> ClientResult {
        precondition(Thread.isMainThread)
        let (window, status) = focusedWindow()
        guard let window else {
            return .init(status: status, stage: "focused-window", matches: 0, visited: 0)
        }
        var queue: [(AXUIElement, Int)] = [(window, 0)]
        var links: [AXUIElement] = []
        var candidates: [String] = []
        var cursor = 0
        var complete = true
        var searchedChild = false
        while complete, cursor < queue.count, cursor < 2048, ContinuousClock.now < deadline {
            let (element, depth) = queue[cursor]
            cursor += 1
            AXUIElementSetMessagingTimeout(element, 0.5)
            let info = attributes(of: element, matching: expectedRole, complete: &complete)
            if candidates.count < 32,
               info.role == NSAccessibility.Role.link.rawValue || info.title != nil || info.description != nil {
                candidates.append("\(info.role ?? "nil") title=\(String((info.title ?? "").prefix(160))) " +
                    "description=\(String((info.description ?? "").prefix(160)))")
            }
            if info.role == expectedRole,
               [info.title, info.description].contains(where: { $0?.utf8.elementsEqual(label.utf8) == true }),
               !links.contains(where: { CFEqual($0, element) }) {
                links.append(element)
            }
            // macOS publishes its own window management controls under
            // the green button. They are outside the mounted document.
            if depth == 1, info.role == NSAccessibility.Role.button.rawValue,
               isFullScreenButton(element, in: window) {
                continue
            }
            searchedChild = searchedChild || depth > 0
            appendChildren(of: element, at: depth, to: &queue, complete: &complete)
        }
        guard complete, searchedChild, cursor == queue.count, ContinuousClock.now < deadline else {
            return .init(status: AXError.failure.rawValue, stage: "incomplete", matches: links.count,
                         visited: cursor, candidates: candidates)
        }
        if !press, links.isEmpty {
            return .init(status: AXError.success.rawValue, stage: "absent", matches: 0,
                         visited: cursor, candidates: candidates)
        }
        guard links.count == 1, let link = links.first else {
            return .init(status: AXError.failure.rawValue, stage: "unique-link", matches: links.count,
                         visited: cursor, candidates: candidates)
        }
        guard press else {
            return .init(status: AXError.success.rawValue, stage: "unique-link", matches: 1, visited: cursor)
        }
        return performPress(link: link, visited: cursor, deadline: deadline)
    }

    private struct Attributes {
        let role: String?
        let title: String?
        let description: String?
    }

    private static func attributes(
        of element: AXUIElement, matching expectedRole: String, complete: inout Bool
    ) -> Attributes {
        let role: String? = attribute(kAXRoleAttribute, of: element, complete: &complete)
        guard let role, !role.isEmpty else {
            complete = false
            return Attributes(role: nil, title: nil, description: nil)
        }
        // A text area may fail a name query. It cannot be the link, but a
        // child still could. Only matched roles need title and description.
        guard role == expectedRole else { return Attributes(role: role, title: nil, description: nil) }
        let title: String? = attribute(kAXTitleAttribute, of: element, complete: &complete)
        let description: String? = attribute(kAXDescriptionAttribute, of: element, complete: &complete)
        // A candidate without a readable name could still be the target.
        if (title ?? "").isEmpty, (description ?? "").isEmpty {
            complete = false
        }
        return Attributes(role: role, title: title, description: description)
    }

    private static func isFullScreenButton(_ element: AXUIElement, in window: AXUIElement) -> Bool {
        var button: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(window, kAXFullScreenButtonAttribute as CFString, &button)
        guard result == .success, let button, CFGetTypeID(button) == AXUIElementGetTypeID() else { return false }
        return CFEqual(element, button)
    }

    private static func appendChildren(
        of element: AXUIElement, at depth: Int, to queue: inout [(AXUIElement, Int)], complete: inout Bool
    ) {
        guard let children: [AXUIElement] = attribute(kAXChildrenAttribute, of: element, complete: &complete),
              !children.isEmpty else { return }
        guard depth < 25, children.count <= 2048 - queue.count else {
            complete = false
            return
        }
        queue.append(contentsOf: children.map { ($0, depth + 1) })
    }

    private static func focusedWindow() -> (AXUIElement?, Int32) {
        let application = AXUIElementCreateApplication(ProcessInfo.processInfo.processIdentifier)
        AXUIElementSetMessagingTimeout(application, 0.5)
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(application, kAXFocusedWindowAttribute as CFString, &value)
        guard status == .success, let value, CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return (nil, status == .success ? AXError.failure.rawValue : status.rawValue)
        }
        // The Core Foundation type ID was checked before this downcast.
        return (unsafeDowncast(value, to: AXUIElement.self), status.rawValue)
    }

    private static func performPress(link: AXUIElement, visited: Int,
                                     deadline: ContinuousClock.Instant) -> ClientResult {
        var actionNames: CFArray?
        let actionStatus = AXUIElementCopyActionNames(link, &actionNames)
        let actions = actionStatus == .success ? (actionNames as? [String] ?? []) : ["error:\(actionStatus.rawValue)"]
        guard actionStatus == .success, actions.contains(kAXPressAction) else {
            return .init(status: AXError.failure.rawValue, stage: "supported-action", matches: 1,
                         visited: visited, actions: actions)
        }
        let pressed = AXUIElementPerformAction(link, kAXPressAction as CFString)
        guard ContinuousClock.now < deadline else {
            return .init(status: AXError.failure.rawValue, stage: "press-deadline", matches: 1, visited: visited)
        }
        return .init(status: pressed.rawValue, stage: "press", matches: 1, visited: visited, actions: actions)
    }

    private static func attribute<T>(_ name: String, of element: AXUIElement, complete: inout Bool) -> T? {
        var value: CFTypeRef?
        switch AXUIElementCopyAttributeValue(element, name as CFString, &value) {
        case .success:
            guard let result = value as? T else {
                complete = false
                return nil
            }
            return result
        case .attributeUnsupported, .noValue: return nil
        default:
            complete = false
            return nil
        }
    }
}
