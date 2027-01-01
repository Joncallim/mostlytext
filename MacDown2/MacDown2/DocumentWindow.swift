import AppKit
import Workspace

/// Document window that routes layout shortcuts to the coordinator when the
/// SwiftUI `Commands` scene does not handle them (e.g. when the placeholder
/// `WindowGroup` window is closed and the scene becomes inactive).
@MainActor
final class DocumentWindow: NSWindow {
    weak var coordinator: WindowCoordinator?
    let fieldSubmission = FieldSubmission()
    /// Zero belongs to files and the launch session. A live untitled
    /// window can keep input ahead of an older application open.
    var newDocumentGeneration: UInt = 0
    var newDocumentFocus: NewDocumentFocus?
    let usesComponentDocumentProxyFixture = ComponentTestHostPresentation.isCurrentComponentHost
    private var componentRepresentedURL: URL?
    private(set) var componentProxyAssignmentCount = 0

    /// Component tests retain the presentation field without asking the
    /// machine's IconServices to create a proxy widget. Native UI/ordinary
    /// launches use the real NSWindow property, including its Finder behavior.
    var documentRepresentedURL: URL? {
        get {
            usesComponentDocumentProxyFixture ? componentRepresentedURL : representedURL
        }
        set {
            if usesComponentDocumentProxyFixture {
                componentRepresentedURL = newValue
                componentProxyAssignmentCount += 1
            } else {
                representedURL = newValue
            }
        }
    }

    /// AppKit resizes each inactive window as siblings join its tab group.
    /// Keep the real window and all its document owners, but install its
    /// SwiftUI controller only when a reader can see or interact with it.
    private var restoredContent: NSViewController?

    static func make(content: NSViewController, restoringInBackground: Bool) -> DocumentWindow {
        guard restoringInBackground else { return DocumentWindow(contentViewController: content) }
        let inactive = NSViewController()
        inactive.view = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        let window = DocumentWindow(contentViewController: inactive)
        window.restoredContent = content
        return window
    }

    func discardRestoredContent() {
        restoredContent = nil
    }

    func displayRestoredContent() {
        guard let content = restoredContent else { return }
        restoredContent = nil
        let original = frame
        contentViewController = content
        if frame != original {
            setFrame(original, display: false)
        }
    }

    override func becomeKey() {
        displayRestoredContent()
        super.becomeKey()
    }

    override func becomeMain() {
        displayRestoredContent()
        super.becomeMain()
    }

    override func resignKey() {
        newDocumentFocus = nil
        super.resignKey()
    }

    override func sendEvent(_ event: NSEvent) {
        if newDocumentFocus != nil {
            switch event.type {
            case .leftMouseDown, .rightMouseDown, .otherMouseDown:
                newDocumentFocus = nil
            case .keyDown:
                guard routeNewDocumentKey(event) else { return }
            default: break
            }
        }
        fieldSubmission.dispatch(event, in: self) { super.sendEvent(event) }
        if Self.shouldRefreshCommandState(for: event) {
            coordinator?.commandStateDidChange()
        }
    }

    /// Ordinary typing leaves the responder chain unchanged and should not
    /// invalidate SwiftUI command menus. Focus-changing mouse/AppKit events,
    /// plus ⌘F/⌃F opening Find, do require a refresh.
    static func shouldRefreshCommandState(for event: NSEvent) -> Bool {
        switch event.type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown, .appKitDefined:
            return true
        case .keyDown:
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            // ⌘F is stock Find; ⌃F is this app's own Find in Document. Both move focus into a text field.
            return (flags.contains(.command) || flags.contains(.control)) && event.charactersIgnoringModifiers == "f"
        default:
            return false
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if handleLayoutShortcut(event) {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    private func handleLayoutShortcut(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown else { return false }

        let requiredModifiers: NSEvent.ModifierFlags = [.command, .option]
        let ignoredModifiers: NSEvent.ModifierFlags = [.capsLock, .numericPad, .help, .function]
        let flags = event.modifierFlags
            .intersection(.deviceIndependentFlagsMask)
            .subtracting(ignoredModifiers)
        guard flags == requiredModifiers else { return false }

        guard let characters = event.charactersIgnoringModifiers,
              characters.count == 1 else { return false }

        switch characters {
        case "1":
            coordinator?.setPreviewLayout(.editorOnly)
            return true
        case "2":
            coordinator?.setPreviewLayout(.split(fraction: 0.5))
            return true
        case "3":
            coordinator?.setPreviewLayout(.previewOnly)
            return true
        default:
            return false
        }
    }
}

extension WindowController {
    /// A detached tab can become visible in an inactive app without
    /// becoming key. Prepare that window too, unless it has closed.
    func windowDidChangeOcclusionState(_ notification: Notification) {
        guard !isClosed, let window = window as? DocumentWindow,
              notification.object as AnyObject === window, window.occlusionState.contains(.visible) else { return }
        window.displayRestoredContent()
    }
}

/// AppKit can commit marked text before sending the field action for the
/// very same Return. Remember where that key started until dispatch ends.
/// Never consume it or interfere with the input method's handling.
@MainActor
final class FieldSubmission {
    private(set) var isConfirmingInput = false

    func dispatch(_ event: NSEvent, in window: NSWindow, send: () -> Void) {
        guard event.type == .keyDown, event.keyCode == 36 || event.keyCode == 76 else {
            return send()
        }
        let previous = isConfirmingInput
        let field = window.firstResponder as? NSTextView
        isConfirmingInput = field?.isFieldEditor == true && field?.hasMarkedText() == true
        defer { isConfirmingInput = previous }
        send()
    }
}
