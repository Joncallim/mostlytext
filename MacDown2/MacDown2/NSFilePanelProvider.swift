import AppKit
import Darwin
import FileCore
import Foundation
import os
import UniformTypeIdentifiers
import Workspace

/// Evidence of an explicit folder-panel choice for one document. This value is not a resource grant:
/// the caller must still acquire a retained directory backing and reject a stale document/window epoch.
struct PreviewResourceFolderSelection {
    let requestedDocumentURL: URL
    let selectedFolderURL: URL
    let selectedDevice: Int64
    let selectedInode: UInt64

    private init(requestedDocumentURL: URL, selectedFolderURL: URL, selectedInfo: stat) {
        self.requestedDocumentURL = requestedDocumentURL
        self.selectedFolderURL = selectedFolderURL
        selectedDevice = Int64(selectedInfo.st_dev)
        selectedInode = UInt64(selectedInfo.st_ino)
    }

    fileprivate static func capture(documentURL: URL, folderURL: URL) -> Self? {
        var selectedInfo = stat()
        guard fstatat(AT_FDCWD, folderURL.path, &selectedInfo, 0) == 0,
              (selectedInfo.st_mode & S_IFMT) == S_IFDIR
        else { return nil }
        return Self(requestedDocumentURL: documentURL, selectedFolderURL: folderURL, selectedInfo: selectedInfo)
    }

    #if DEBUG || RELEASE_PREVIEW_PROBE
        /// Focused grant tests and the opt-in Release probe exercise capture/open without a native sheet.
        /// The probe condition is never set for the distributable app.
        static func fixture(documentURL: URL, folderURL: URL) -> Self? {
            capture(documentURL: documentURL, folderURL: folderURL)
        }
    #endif
}

/// Application commands may use a key window or modal panel. Document commands stay on their captured window.
@MainActor
final class NSFilePanelProvider: FilePanelProviding {
    @MainActor
    private final class WeakOrigin {
        weak var window: NSWindow?
        let hadWindowAtInvocation: Bool
        private var closed = false
        private var closeObserver: NSObjectProtocol?

        init(_ window: NSWindow?) {
            self.window = window
            hadWindowAtInvocation = window != nil
            if let window {
                closeObserver = NotificationCenter.default.addObserver(
                    forName: NSWindow.willCloseNotification, object: window, queue: nil
                ) { [weak self] _ in
                    if Thread.isMainThread {
                        MainActor.assumeIsolated { self?.closed = true }
                    } else {
                        Task { @MainActor in self?.closed = true }
                    }
                }
            }
        }

        isolated deinit {
            if let closeObserver {
                NotificationCenter.default.removeObserver(closeObserver)
            }
        }

        var usableWindow: NSWindow? {
            closed ? nil : window
        }
    }

    private enum Origin {
        case applicationInitiated
        case capturedApplication(WeakOrigin)
        case explicit(WeakOrigin)
    }

    enum Presentation {
        case sheet(NSWindow)
        case modal
        case cancelled
    }

    private let origin: Origin
    private let panels: NativeFilePanels

    init() {
        origin = .applicationInitiated
        panels = NativeFilePanels()
    }

    init(window: NSWindow?, panels: NativeFilePanels = NativeFilePanels()) {
        origin = .explicit(WeakOrigin(window))
        self.panels = panels
    }

    /// Capture Open at dispatch so a focus change cannot retarget the panel or document.
    init(applicationWindow: NSWindow?) {
        origin = .capturedApplication(WeakOrigin(applicationWindow))
        panels = NativeFilePanels()
    }

    var scopedOpenWindow: NSWindow? {
        switch origin {
        case .applicationInitiated:
            nil
        case let .capturedApplication(origin), let .explicit(origin):
            origin.usableWindow
        }
    }

    var canCompleteScopedOpen: Bool {
        switch origin {
        case .applicationInitiated:
            true
        case let .capturedApplication(origin):
            !origin.hadWindowAtInvocation || origin.usableWindow != nil
        case let .explicit(origin):
            origin.usableWindow != nil
        }
    }

    func presentation(keyWindow: NSWindow?) -> Presentation {
        switch origin {
        case .applicationInitiated:
            if let keyWindow {
                return .sheet(keyWindow)
            }
            return .modal
        case let .capturedApplication(origin):
            if !origin.hadWindowAtInvocation {
                return .modal
            }
            guard let window = origin.usableWindow else {
                return .cancelled
            }
            return .sheet(window)
        case let .explicit(origin):
            guard let window = origin.usableWindow else {
                return .cancelled
            }
            return .sheet(window)
        }
    }

    func chooseFile() async -> URL? {
        await chooseFile(trace: nil)
    }

    /// The normal Open command supplies one trace from command receipt through
    /// the panel becoming key. Other file pickers keep the same panel behavior.
    func chooseFile(trace: OpenPanelTrace?) async -> URL? {
        trace?.markConstructionStart()
        defer { trace?.markFinished() }
        guard let panel = panels.makeOpenPanel() else { return nil }
        trace?.markConstructed()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = FileFormatRegistry.defaultFormats.map(\.utType)
        trace?.markConfigured()

        let readiness = PanelReadinessObserver(panel: panel, trace: trace)
        let selected = await present(panel, trace: trace)
        readiness.finish()
        return selected
    }

    func chooseFolder() async -> URL? {
        guard let panel = panels.makeOpenPanel() else { return nil }
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = String(localized: "Open Folder")

        return await present(panel)
    }

    /// Obtains a folder from a dedicated document-relative panel. The result only records user selection;
    /// no preview resource is admitted until the #121 grant owner pins and verifies the chosen directory.
    func choosePreviewResourceFolder(
        near documentURL: URL, afterPresentation: (@MainActor (NSOpenPanel) -> Void)? = nil
    ) async -> PreviewResourceFolderSelection? {
        // A document-specific permission prompt cannot migrate to a different key window while awaiting the panel.
        guard documentURL.isFileURL,
              case .sheet = presentation(keyWindow: nil)
        else { return nil }
        guard let panel = panels.makeOpenPanel() else { return nil }
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = String(localized: "Allow preview resources")
        panel.message = String(localized: "Choose the folder containing this document.")
        panel.directoryURL = documentURL.deletingLastPathComponent()

        var selection: PreviewResourceFolderSelection?
        let selectedFolderURL = await present(panel, afterPresentation: afterPresentation) { selectedURL in
            // Capture at the actual selection edge before task resumption. A later path replacement cannot
            // become the grant merely because its spelling matches this originally selected object.
            selection = PreviewResourceFolderSelection.capture(documentURL: documentURL, folderURL: selectedURL)
        }
        guard selectedFolderURL != nil else { return nil }
        return selection
    }

    func chooseSaveLocation(defaultName: String, format: FileFormat) async -> URL? {
        guard let panel = panels.makeSavePanel() else { return nil }
        Self.configureSavePanel(panel, defaultName: defaultName, format: format)
        return await present(panel)
    }

    func chooseSaveDestination(
        defaultName: String,
        format: FileFormat
    ) async -> Result<SaveAsDestination, FileStoreError>? {
        guard let panel = panels.makeSavePanel() else { return nil }
        Self.configureSavePanel(panel, defaultName: defaultName, format: format)
        var choice: Result<SaveAsDestination, FileStoreError>?
        let url = await present(panel, onSelection: { choice = SaveAsDestination.capture($0) })
        return url == nil ? nil : choice
    }

    static func configureSavePanel(_ panel: NSSavePanel, defaultName: String, format: FileFormat) {
        // The first type supplies the default extension. Restricting the list to it alone
        // lets AppKit turn an explicit name like Mixed.json into Mixed.json.txt.
        let formats = FileFormatRegistry.defaultFormats
        let aliases = formats.flatMap(\.extensions).compactMap { UTType(filenameExtension: $0) }
        var seen = Set<UTType>()
        panel.allowedContentTypes = ([format.utType] + formats.map(\.utType) + aliases).filter {
            seen.insert($0).inserted
        }
        // A hidden trailing suffix can turn a visible “Mixed.json” back into “Mixed.json.md”.
        panel.isExtensionHidden = false
        panel.nameFieldStringValue = defaultName
        panel.canCreateDirectories = true
    }

    private static func selectedURL(in panel: NSSavePanel) -> URL? {
        guard let open = panel as? NSOpenPanel else { return panel.url }
        return open.urls.first
    }

    private func present<Panel: NSSavePanel>(
        _ panel: Panel, trace: OpenPanelTrace? = nil,
        afterPresentation: (@MainActor (Panel) -> Void)? = nil,
        onSelection: (@MainActor (URL) -> Void)? = nil
    ) async -> URL? {
        await withCheckedContinuation { continuation in
            switch presentation(keyWindow: NSApp.keyWindow) {
            case let .sheet(targetWindow):
                let request = PanelRequest(continuation, window: targetWindow)
                trace?.markPresentation()
                panel.beginSheetModal(for: targetWindow) { result in
                    let selected = result == .OK ? Self.selectedURL(in: panel) : nil
                    if let selected {
                        onSelection?(selected)
                    }
                    request.finish(selected)
                }
                afterPresentation?(panel)
            case .modal:
                trace?.markPresentation()
                let result = panel.runModal()
                let selected = result == .OK ? Self.selectedURL(in: panel) : nil
                if let selected {
                    onSelection?(selected)
                }
                continuation.resume(returning: selected)
            case .cancelled:
                continuation.resume(returning: nil)
            }
        }
    }
}

/// Instrumentation for a normal Open command. A key-window notification is
/// first observable readiness, not proof that a rendered frame was painted.
@MainActor
final class OpenPanelTrace {
    private static let signposter = OSSignposter(subsystem: "com.joncallim.MacDown2", category: "OpenPanel")
    private static let logger = Logger(subsystem: "com.joncallim.MacDown2", category: "OpenPanel")
    private let id = signposter.makeSignpostID()
    private let received = ContinuousClock.now
    private var constructionStarted: ContinuousClock.Instant?
    private var wasReady = false

    init() {
        Self.signposter.emitEvent("CommandReceived", id: id)
    }

    func markConstructionStart() {
        constructionStarted = .now
        Self.signposter.emitEvent("ConstructionStarted", id: id)
        let milliseconds = elapsedMilliseconds(since: received)
        Self.logger.info("Open command to construction: \(milliseconds) ms")
    }

    func markConstructed() {
        Self.signposter.emitEvent("Constructed", id: id)
        if let constructionStarted {
            let milliseconds = elapsedMilliseconds(since: constructionStarted)
            Self.logger.info("Open panel construction: \(milliseconds) ms")
        }
    }

    func markConfigured() {
        Self.signposter.emitEvent("Configured", id: id)
        let milliseconds = elapsedMilliseconds(since: received)
        Self.logger.info("Open command to configuration: \(milliseconds) ms")
    }

    func markPresentation() {
        Self.signposter.emitEvent("PresentationStarted", id: id)
        let milliseconds = elapsedMilliseconds(since: received)
        Self.logger.info("Open command to presentation: \(milliseconds) ms")
    }

    func markReady() {
        guard !wasReady else { return }
        wasReady = true
        Self.signposter.emitEvent("BecameKey", id: id)
        let milliseconds = elapsedMilliseconds(since: received)
        Self.logger.info("Open command to panel key: \(milliseconds) ms")
    }

    func markFinished() {
        if !wasReady {
            Self.logger.info("Open panel ended without an observed key-window event")
        }
    }

    private func elapsedMilliseconds(since start: ContinuousClock.Instant) -> Int64 {
        let components = start.duration(to: .now).components
        return components.seconds * 1000 + components.attoseconds / 1_000_000_000_000_000
    }
}

@MainActor
private final class PanelReadinessObserver {
    private var observer: NSObjectProtocol?
    private let trace: OpenPanelTrace?

    init(panel: NSOpenPanel, trace: OpenPanelTrace?) {
        self.trace = trace
        guard trace != nil else { return }
        observer = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification, object: panel, queue: nil
        ) { [weak self] _ in
            if Thread.isMainThread {
                MainActor.assumeIsolated { self?.trace?.markReady() }
            } else {
                Task { @MainActor in self?.trace?.markReady() }
            }
        }
    }

    func finish() {
        if let observer {
            NotificationCenter.default.removeObserver(observer)
            self.observer = nil
        }
    }
}

@MainActor
private final class PanelRequest {
    private var continuation: CheckedContinuation<URL?, Never>?
    private var closeObserver: NSObjectProtocol?

    init(_ continuation: CheckedContinuation<URL?, Never>, window: NSWindow) {
        self.continuation = continuation
        closeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: window, queue: nil
        ) { [self] _ in
            // Settle during a main-thread close even if AppKit is draining a busy sheet queue.
            if Thread.isMainThread {
                MainActor.assumeIsolated { finish(nil) }
            } else {
                Task { @MainActor in finish(nil) }
            }
        }
    }

    func finish(_ url: URL?) {
        guard let continuation else { return }
        self.continuation = nil
        if let closeObserver {
            NotificationCenter.default.removeObserver(closeObserver)
            self.closeObserver = nil
        }
        continuation.resume(returning: url)
    }
}
