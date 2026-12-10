import CommandBridge
import Darwin
import Foundation

public enum CommandLineConnection {
    /// Before any request bytes, definite absence permits one verified launch
    /// and bounded startup polling. This never retries an accepted exchange.
    public static func connect(application: EmbeddedCommandApplication,
                               isCancelled: @escaping @Sendable () -> Bool = { false }) async throws
        -> sending CommandConnectedEndpoint {
        let location = try CommandEndpointLocation.forCurrentUser(productIdentity: application.bundleIdentifier)
        return try await connect(to: location, connectionTimeout: .seconds(10), launchTimeout: .seconds(30),
                                 readinessTimeout: .seconds(45), isCancelled: isCancelled) { deadline in
            try await application.launch(until: deadline, isCancelled: isCancelled)
        }
    }

    static func connect(to location: CommandEndpointLocation, connectionTimeout: Duration, launchTimeout: Duration,
                        readinessTimeout: Duration,
                        isCancelled: @escaping @Sendable () -> Bool = { false },
                        launch: @escaping @Sendable (ContinuousClock.Instant) async throws -> Void) async throws
        -> sending CommandConnectedEndpoint {
        let probeDeadline = ContinuousClock.now.advanced(by: connectionTimeout)
        do {
            return try CommandEndpointClient.connect(to: location, until: probeDeadline, isCancelled: isCancelled)
        } catch {
            guard isAbsent(error) else { throw error }
        }
        if isCancelled() {
            throw CommandSocketError.cancelled
        }
        // Verifying the signed universal bundle can take longer than a socket connection.
        try await launch(ContinuousClock.now.advanced(by: launchTimeout))
        // The app does not publish the endpoint until migration and session restoration settle.
        let deadline = ContinuousClock.now.advanced(by: readinessTimeout)
        while true {
            if isCancelled() {
                throw CommandSocketError.cancelled
            }
            guard ContinuousClock.now < deadline else { throw CommandSocketError.timedOut }
            do {
                return try CommandEndpointClient.connect(to: location, until: deadline, isCancelled: isCancelled)
            } catch {
                guard isAbsent(error) else { throw error }
            }
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    static func isAbsent(_ error: any Error) -> Bool {
        switch error {
        case let CommandEndpointError.unavailable(code), let CommandSocketError.unavailable(code):
            code == ENOENT || code == ECONNREFUSED
        default: false
        }
    }
}
