import AppKit
import EditorCore
import FileCore
import Foundation

extension WindowController {
    func installSaveHandlers() {
        model.onSaveSnapshot = { [weak self] id in
            guard let self, !isClosed,
                  let editor = editorStore.existingSystem(for: id.uuidString) else { return }
            // The input method already separates its provisional edits.
            let view = editor.textView
            if !view.hasMarkedText() {
                view.breakUndoCoalescing()
            }
        }
        // Save As must not take over a file that another window has open.
        model.isOpenInAnotherWindow = { [weak self, weak coordinator] url in
            guard let coordinator else { return false }
            return coordinator.controllerForDocument(url: url, excluding: self) != nil
                || coordinator.isReservedForLaunch(url)
                || coordinator.documentHandoffs.contains(url)
                || coordinator.hasPendingSaveAsDestination(url)
        }
        guard let handoffs = coordinator?.documentHandoffs else { return }
        model.beginSaveAsDestination = { url in
            try handoffs.beginSave(url)
        }
    }
}

extension WindowCoordinator {
    func hasPendingSaveAsDestination(_ url: URL) -> Bool {
        controllers.contains { owner in
            owner.model.pendingSaveAsDestinations.contains { DocumentHandoffs.matches($0, url) }
        }
    }

    /// Save As checks its destination before writing. Publishing a
    /// session afterwards is too late to protect the older file.
    func isReservedForLaunch(_ destination: URL) -> Bool {
        func matches(_ url: URL) -> Bool {
            PhysicalFileIdentity.matches(url, destination)
        }
        return admittingLaunchFiles.contains(where: matches)
            || launchSession?.tabs.contains { $0.fileURL.map(matches) == true } == true
            || deferredWelcomeFiles?.records.contains { $0.fileURL.map(matches) == true } == true
    }
}

/// Main-actor leases bridge the gap between a disk operation and the
/// corresponding window becoming discoverable. Compare the name even
/// after an atomic replacement changes the underlying file identity.
@MainActor
final class DocumentHandoffs {
    private struct Writer {
        let destination: URL
        var waiters: [CheckedContinuation<Void, Never>] = []
    }

    private var readers: [UUID: URL] = [:]
    private var writers: [UUID: Writer] = [:]
    private var movingEntries: [UUID: URL] = [:]

    func isSaving(under source: URL) -> Bool {
        writers.values.contains { SidebarMove.affects($0.destination, moving: source) }
    }

    var hasPendingMove: Bool {
        !movingEntries.isEmpty
    }

    func beginMove(from source: URL) -> @MainActor () -> Void {
        let id = UUID()
        movingEntries[id] = source
        return { [self] in movingEntries[id] = nil }
    }

    var hasWaitingReader: Bool {
        writers.values.contains { !$0.waiters.isEmpty }
    }

    func contains(_ destination: URL) -> Bool {
        writers.values.contains { Self.matches($0.destination, destination) }
            || readers.values.contains { Self.matches($0, destination) }
    }

    /// No suspension between the caller's ownership check and registration.
    func beginSave(_ url: URL) throws -> @MainActor () -> Void {
        guard !movingEntries.values.contains(where: { SidebarMove.affects(url, moving: $0) }) else {
            throw FileStoreError.writeFailed(underlying: POSIXError(.EBUSY))
        }
        let id = UUID()
        writers[id] = Writer(destination: url)
        return { [self] in
            writers.removeValue(forKey: id)?.waiters.forEach { $0.resume() }
        }
    }

    func beginRead(_ url: URL) async -> UUID {
        while let id = writers.first(where: { Self.matches($0.value.destination, url) })?.key {
            await withCheckedContinuation { continuation in
                guard writers[id] != nil else { continuation.resume(); return }
                writers[id]?.waiters.append(continuation)
            }
        }
        let id = UUID()
        readers[id] = url
        return id
    }

    func endRead(_ id: UUID) {
        readers[id] = nil
    }

    static func matches(_ lhs: URL, _ rhs: URL) -> Bool {
        if PhysicalFileIdentity.matches(lhs, rhs) {
            return true
        }
        let parent = lhs.deletingLastPathComponent()
        guard PhysicalFileIdentity.matches(parent, rhs.deletingLastPathComponent()) else { return false }
        // New destinations have no file identifier or case-sensitivity metadata yet.
        let sensitive = try? parent.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey])
        if sensitive?.volumeSupportsCaseSensitiveNames == false {
            return lhs.lastPathComponent.compare(rhs.lastPathComponent, options: [.caseInsensitive, .widthInsensitive],
                                                 locale: Locale(identifier: "en_US_POSIX")) == .orderedSame
        }
        return lhs.lastPathComponent == rhs.lastPathComponent
    }
}
