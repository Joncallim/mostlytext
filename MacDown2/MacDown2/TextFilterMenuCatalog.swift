import Combine
import Foundation
import TextFilters
import TextSearch

/// Publishes on-disk Commands rows to the SwiftUI menu without changing the native menu bar.
@MainActor
final class TextFilterMenuCatalog: ObservableObject {
    @Published private(set) var commands: [TextFilterCommand] = []
    private let makeEventSource: (URL) throws -> any WorkspaceEventSource
    private var directory: URL?
    private var eventSource: (any WorkspaceEventSource)?
    private var eventTask: Task<Void, Never>?

    init(makeEventSource: @escaping (URL) throws -> any WorkspaceEventSource = {
        try WorkspaceFileEvents(path: $0.path)
    }) {
        self.makeEventSource = makeEventSource
    }

    func start(in directory: URL) {
        stop()
        self.directory = directory
        refresh()
    }

    func refresh() {
        guard let directory else { return }
        var discovered = TextFilterCommandDiscovery.discoverCommands(in: directory)
        if eventSource == nil, let events = try? makeEventSource(directory) {
            watch(events)
            // Cover changes between the discovery that creates the directory and watch admission.
            discovered = TextFilterCommandDiscovery.discoverCommands(in: directory)
        }
        if discovered != commands {
            commands = discovered
        }
    }

    func isStillAvailable(_ command: TextFilterCommand) -> Bool {
        guard directory != nil else { return false }
        refresh()
        return commands.contains(command)
    }

    func stop() {
        directory = nil
        stopWatching()
    }

    deinit {
        eventTask?.cancel()
        eventSource?.cancel()
    }

    private func watch(_ source: any WorkspaceEventSource) {
        eventSource = source
        eventTask = Task { [weak self] in
            for await event in source.events {
                guard !Task.isCancelled, let self else { return }
                if event == .rootChanged {
                    stopWatching()
                    refresh()
                    return
                }
                refresh()
            }
            // A stopped old stream may finish after its replacement has started.
            if !Task.isCancelled {
                self?.stopWatching()
            }
        }
    }

    private func stopWatching() {
        eventTask?.cancel()
        eventTask = nil
        eventSource?.cancel()
        eventSource = nil
    }
}
