import AppKit
@testable import MacDown2
import Testing

@MainActor
@Suite("Sparkle release configuration")
struct UpdateChannelConfigurationTests {
    private let french = "Télécharger et installer automatiquement les mises à jour"

    private func checkbox(_ label: String) -> NSButton {
        let button = NSButton(checkboxWithTitle: label, target: nil, action: nil)
        button.controlSize = .small
        button.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        button.setFrameSize(button.frame(forAlignmentRect: NSRect(x: 0, y: 0, width: 312, height: 14)).size)
        return button
    }

    @Test func permissionFitsWithoutChangingTheChoice() throws {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 437, height: 20))
        let button = checkbox(french)
        button.state = .on
        container.addSubview(button)
        let unrelated = NSButton(title: french, target: nil, action: nil)
        unrelated.setFrameSize(button.bounds.size)
        container.addSubview(unrelated)
        let originalButtonFont = unrelated.font
        let initial = try #require(button.font)
        // Make the control overflow even when the test machine's font metrics differ.
        let limit = try min(button.bounds.width, #require(button.cell).cellSize.width - 12)
        button.setFrameSize(NSSize(width: limit, height: button.bounds.height))
        let bounds = button.bounds
        UpdatePermissionLayout.fit(in: container, title: french)
        let fitted = try #require(button.font)
        let width = try #require(button.cell).cellSize.width
        #expect(width <= bounds.width)
        #expect(fitted.pointSize == initial.pointSize)
        #expect(unrelated.font == originalButtonFont)
        #expect(button.state == .on)
        #expect(button.title == french)
        #expect(button.bounds == bounds)
        UpdatePermissionLayout.fit(in: container, title: french)
        #expect(button.font == fitted)
        button.performClick(nil)
        #expect(button.state == .off)
    }

    @Test func permissionLayoutLeavesOtherControlsAlone() {
        let container = NSView()
        let button = checkbox(french)
        let initial = button.font
        container.addSubview(button)
        button.setFrameSize(NSSize(width: 440, height: 20))
        UpdatePermissionLayout.fit(in: container, title: french)
        #expect(button.font == initial)
        button.setFrameSize(NSSize(width: 295, height: 20))
        UpdatePermissionLayout.fit(in: container, title: "Another window")
        #expect(button.font == initial)
        button.isHidden = true
        UpdatePermissionLayout.fit(in: container, title: french)
        #expect(button.font == initial)
        button.isHidden = false
        let second = checkbox(french)
        container.addSubview(second)
        UpdatePermissionLayout.fit(in: container, title: french)
        #expect(button.font == initial)
        second.removeFromSuperview()
        button.setFrameSize(NSSize(width: 60, height: 20))
        UpdatePermissionLayout.fit(in: container, title: french)
        #expect(button.font == initial)
    }

    @Test func admitsOnlyFrozenSignedFeedConfiguration() {
        let key = Data(repeating: 7, count: 32).base64EncodedString()
        let valid: [String: Any] = [
            "MostlyTextDistributionChannel": "production",
            "SUFeedURL": "https://mostlytext.app/appcast.xml",
            "SUDefaultsDomain": "app.mostlytext.MostlyText.Updates",
            "SUPublicEDKey": key,
            "SUVerifyUpdateBeforeExtraction": true,
            "SURequireSignedFeed": true,
        ]
        #expect(UpdateChannelController.hasReleaseConfiguration(info: valid))

        let invalidValues: [(String, Any)] = [
            ("MostlyTextDistributionChannel", "closed-beta"),
            ("MostlyTextDistributionChannel", "unknown"),
            ("SUDefaultsDomain", "app.mostlytext.MostlyText"),
            ("SUDefaultsDomain", ""),
            ("SUDefaultsDomain", "app.mostlytext.MostlyText.Updates.extra"),
            ("SUFeedURL", "http://mostlytext.app/appcast.xml"),
            ("SUFeedURL", "https://other.example/appcast.xml"),
            ("SUFeedURL", "https://mostlytext.app/appcast.xml?preview=1"),
            ("SUFeedURL", "https://user@mostlytext.app/appcast.xml"),
            ("SUFeedURL", "https://mostlytext.app:443/appcast.xml"),
            ("SUPublicEDKey", "$(MOSTLYTEXT_UPDATE_PUBLIC_ED_KEY)"),
            ("SUPublicEDKey", Data(repeating: 7, count: 31).base64EncodedString()),
            ("SUVerifyUpdateBeforeExtraction", false),
            ("SURequireSignedFeed", false),
        ]
        var unmarked = valid
        unmarked.removeValue(forKey: "MostlyTextDistributionChannel")
        #expect(!UpdateChannelController.hasReleaseConfiguration(info: unmarked))

        var sharedDefaults = valid
        sharedDefaults.removeValue(forKey: "SUDefaultsDomain")
        #expect(!UpdateChannelController.hasReleaseConfiguration(info: sharedDefaults))
        for (field, replacement) in invalidValues {
            var changed = valid
            changed[field] = replacement
            #expect(!UpdateChannelController.hasReleaseConfiguration(info: changed))
        }
    }
}
