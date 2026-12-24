import Combine
import Foundation
import Sparkle

/// The app owns admission and lifetime. This interface keeps Sparkle outside
/// application commands and exposes availability without leaking Sparkle APIs.
@MainActor
public protocol UpdateChecking: AnyObject {
    var availability: AnyPublisher<Bool, Never> { get }
    func start()
    func checkForUpdates()
}

@MainActor
public final class SparkleUpdateChecker: UpdateChecking {
    public static let productionFeed = "https://mostlytext.app/appcast.xml"
    public static let preferencesDomain = "app.mostlytext.MostlyText.Updates"

    /// Sparkle consults the delegate before any stored feed override.
    /// Keep it alive for the whole checker lifetime. Sparkle retains it weakly.
    private final class FeedDelegate: NSObject, SPUUpdaterDelegate {
        func feedURLString(for _: SPUUpdater) -> String? {
            SparkleUpdateChecker.productionFeed
        }
    }

    private let feedDelegate = FeedDelegate()
    private let controller: SPUStandardUpdaterController

    public init() {
        controller = SPUStandardUpdaterController(
            startingUpdater: false,
            updaterDelegate: feedDelegate,
            userDriverDelegate: nil
        )
    }

    public var availability: AnyPublisher<Bool, Never> {
        controller.updater.publisher(for: \.canCheckForUpdates).eraseToAnyPublisher()
    }

    public func start() {
        controller.startUpdater()
    }

    public func checkForUpdates() {
        controller.checkForUpdates(nil)
    }
}
