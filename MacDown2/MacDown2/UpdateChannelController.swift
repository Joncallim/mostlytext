import AppKit
import Combine
import Foundation
import UpdateSupport

/// Owns Sparkle only after installation migration has admitted normal app work.
/// Development and closed-beta builds never start a feed check.
@MainActor
final class UpdateChannelController: ObservableObject {
    @Published private(set) var canCheckForUpdates = false
    private var updater: (any UpdateChecking)?
    private var availabilityObservation: AnyCancellable?
    private var permissionObservation: AnyCancellable?

    func startIfConfigured() {
        guard updater == nil,
              Self.hasReleaseConfiguration(info: Bundle.main.infoDictionary ?? [:]) else { return }

        let checker = SparkleUpdateChecker()
        availabilityObservation = checker.availability
            .receive(on: DispatchQueue.main)
            .sink { [weak self] available in
                self?.canCheckForUpdates = available
            }
        permissionObservation = NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)
            .sink { event in
                guard let window = event.object as? NSWindow else { return }
                UpdatePermissionLayout.fit(window: window)
            }
        updater = checker
        checker.start()
    }

    func checkForUpdates() {
        guard canCheckForUpdates else { return }
        updater?.checkForUpdates()
    }

    static func hasReleaseConfiguration(info: [String: Any]) -> Bool {
        guard info["MostlyTextDistributionChannel"] as? String == "production",
              let feed = info["SUFeedURL"] as? String,
              feed == SparkleUpdateChecker.productionFeed,
              info["SUDefaultsDomain"] as? String == SparkleUpdateChecker.preferencesDomain,
              let publicKey = info["SUPublicEDKey"] as? String,
              Data(base64Encoded: publicKey)?.count == 32,
              info["SUVerifyUpdateBeforeExtraction"] as? Bool == true,
              info["SURequireSignedFeed"] as? Bool == true
        else { return false }
        return true
    }
}

@MainActor
enum UpdatePermissionLayout {
    /// Sparkle 2.10.1 uses a 312 point row for its download preference.
    /// Its update alert can have the very same translated label. Only
    /// consider the standard permission window when it receives focus.
    static func fit(window: NSWindow) {
        guard let owner = window.windowController,
              owner.windowNibName == "SUUpdatePermissionPrompt",
              let content = window.contentView else { return }
        let framework = Bundle(for: type(of: owner))
        guard framework.bundleIdentifier == "org.sparkle-project.Sparkle" else { return }
        let title = framework.localizedString(
            forKey: "Automatically download and install updates", value: nil, table: "Sparkle"
        )
        content.layoutSubtreeIfNeeded()
        fit(in: content, title: title)
    }

    static func fit(in view: NSView, title: String) {
        var matches: [NSButton] = []
        func visit(_ node: NSView) {
            guard !node.isHidden else { return }
            if let button = node as? NSButton,
               button.cell?.accessibilityRole() == .checkBox, button.title == title {
                matches.append(button)
            }
            for child in node.subviews {
                visit(child)
            }
        }
        visit(view)
        guard matches.count == 1, let button = matches.first,
              let font = button.font, let cell = button.cell,
              !button.bounds.isEmpty, cell.cellSize.width > button.bounds.width else { return }

        // Keep the original checkbox, its value binding, focus and point
        // size. Measure the entire control including the tick and padding.
        let traits = font.fontDescriptor.fontAttributes[.traits] as? [NSFontDescriptor.TraitKey: Any]
        let weight = (traits?[.weight] as? NSNumber).map { NSFont.Weight(rawValue: CGFloat(truncating: $0)) }
        let widths: [NSFont.Width] = [.init(rawValue: NSFont.Width.condensed.rawValue / 2), .condensed, .compressed]
        for width in widths {
            button.font = .systemFont(ofSize: font.pointSize, weight: weight ?? .regular, width: width)
            if cell.cellSize.width <= button.bounds.width, cell.cellSize.height <= button.bounds.height {
                return
            }
        }
        button.font = font
    }
}
