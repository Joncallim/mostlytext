import AppKit
import Foundation
import XCTest

@MainActor
extension PublicFocusTests {
    @objc func testNormalBundledLicensesAreReadableAndSearchable() throws {
        try testNormalPublicFocusBoldAndUndo()
        let app = XCUIApplication(bundleIdentifier: "app.mostlytext.MostlyText")
        defer { captureLicenses(app) }
        let product = try licenseOracle("LICENSE")
        let notices = try licenseOracle("THIRD_PARTY_NOTICES.md")
        let help = app.menuBars.menuBarItems["Help"]
        let commands = app.menuBars.menuBarItems["Commands"]
        let helpOrigin = help.frame.origin
        XCTAssertTrue(commands.exists)
        help.click()
        XCTAssertTrue(commands.exists, "Showing Help must preserve the Commands menu bar item")
        XCTAssertEqual(help.frame.origin, helpOrigin, "The active Help trigger shifted as the menu opened")
        help.menuItems["Open Source Licenses…"].click()
        let window = app.windows["Open Source Licenses"]
        XCTAssertTrue(window.waitForExistence(timeout: 5))
        XCTAssertFalse(window.descendants(matching: .any).matching(identifier: "licenses.loadFailure").firstMatch
            .exists)
        let content = window.textViews.matching(identifier: "licenses.content").firstMatch
        XCTAssertTrue(content.waitForExistence(timeout: 5))
        try requireLicenseCopy(product, app: app, content: content)
        try requireNativeLicenseFind("Permission", in: product, window: window, app: app, content: content)
        window.radioButtons["Third-party notices"].click()
        try requireLicenseCopy(notices, app: app, content: content)
        try requireNativeLicenseFind("Yams", in: notices, window: window, app: app, content: content)
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(window.waitForNonExistence(timeout: 5))
        app.menuBars.menuBarItems["MostlyText"].click()
        app.menuBars.menuBarItems["MostlyText"].menuItems["About MostlyText"].click()
        let about = app.windows["About MostlyText"]
        XCTAssertTrue(about.waitForExistence(timeout: 5))
        about.buttons["about.openSourceLicenses"].click()
        XCTAssertTrue(window.waitForExistence(timeout: 5))
        XCTAssertTrue(content.waitForExistence(timeout: 5))
    }

    private func licenseOracle(_ name: String) throws -> String {
        let root = URL(fileURLWithPath: HostedFocusInputs.folder).deletingLastPathComponent()
        let file = root.appendingPathComponent("license-oracles").appendingPathComponent(name)
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let bytes = try XCTUnwrap(handle.read(upToCount: 2 * 1024 * 1024 + 1))
        XCTAssertLessThanOrEqual(bytes.count, 2 * 1024 * 1024)
        XCTAssertFalse(bytes.isEmpty)
        return try XCTUnwrap(String(data: bytes, encoding: .utf8))
    }

    private func requireLicenseCopy(_ text: String, app: XCUIApplication, content: XCUIElement) throws {
        XCTAssertTrue(waitForLicensePublication { content.value as? String == text })
        XCTAssertTrue(content.isHittable)
        content.click()
        NSPasteboard.general.clearContents()
        app.typeKey("a", modifierFlags: .command)
        app.typeKey("c", modifierFlags: .command)
        XCTAssertTrue(waitForLicensePublication { NSPasteboard.general.string(forType: .string) == text },
                      "Real keyboard Copy must publish the complete canonical text")
        XCTAssertEqual(content.value as? String, text)
    }

    private func requireNativeLicenseFind(
        _ term: String,
        in text: String,
        window: XCUIElement,
        app: XCUIApplication,
        content: XCUIElement
    ) throws {
        XCTAssertTrue(text.contains(term))
        content.click()
        app.typeKey("f", modifierFlags: .command)
        let query = window.searchFields.firstMatch
        XCTAssertTrue(query.waitForExistence(timeout: 5))
        query.click()
        app.typeKey("a", modifierFlags: .command)
        query.typeText(term)
        XCTAssertEqual(query.value as? String, term)
        query.typeKey(.return, modifierFlags: [])
        window.buttons["Done"].click()
        XCTAssertTrue(query.waitForNonExistence(timeout: 5))
        NSPasteboard.general.clearContents()
        app.typeKey("c", modifierFlags: .command)
        XCTAssertTrue(waitForLicensePublication {
            NSPasteboard.general.string(forType: .string)?.lowercased() == term.lowercased()
        }, "Find must select the matching text in the open notice for Copy")
        XCTAssertEqual(content.value as? String, text)
    }

    private func waitForLicensePublication(_ predicate: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            if predicate() {
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        return predicate()
    }

    private func captureLicenses(_ app: XCUIApplication) {
        let hierarchy = XCTAttachment(string: String(app.debugDescription.prefix(131_072)))
        hierarchy.name = "Actual public licence window and keyboard state"
        hierarchy.lifetime = .keepAlways
        add(hierarchy)
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "Actual public licence window"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
