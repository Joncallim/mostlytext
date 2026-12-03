import AppKit
import CryptoKit
import Foundation
import XCTest

@MainActor
extension PublicFocusTests {
    @objc func testNormalSettingsDisplaysFrenchControls() throws {
        let record = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: HostedFocusInputs.identity)))
                as? [String: Any]
        )
        let pid = try XCTUnwrap((record["pid"] as? NSNumber)?.int32Value)
        let running = try XCTUnwrap(NSRunningApplication(processIdentifier: pid))
        XCTAssertEqual(running.executableURL?.resolvingSymlinksInPath().path, HostedFocusInputs.executable)
        XCTAssertEqual(running.bundleURL?.resolvingSymlinksInPath().path, HostedFocusInputs.application)
        let bytes = try Data(contentsOf: URL(fileURLWithPath: HostedFocusInputs.executable))
        XCTAssertEqual(SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined(), HostedFocusInputs.appSHA256)

        let app = XCUIApplication(bundleIdentifier: "app.mostlytext.MostlyText")
        app.activate()
        defer {
            let report = XCTAttachment(string: String(app.debugDescription.prefix(131_072)))
            report.name = "Actual French Settings accessibility hierarchy"
            report.lifetime = .keepAlways
            add(report)
        }
        let document = app.windows.matching(NSPredicate(format: "title CONTAINS %@", HostedFocusInputs.fileName))
            .firstMatch
        XCTAssertTrue(document.waitForExistence(timeout: 5))
        XCTAssertEqual(document.textViews.firstMatch.value as? String, "- item")
        app.typeKey(",", modifierFlags: .command)
        let settings = app.windows["com_apple_SwiftUI_Settings_window"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        captureFrenchPane("Général", window: settings)
        XCTAssertEqual(settings.title, "Général")
        XCTAssertEqual(settings.switches.count, 2)
        requireSettingsText("Navigateur de dossiers", in: settings)
        requireSettingsText("Afficher les fichiers masqués", in: settings)
        requireSettingsText("Ouvrir les éléments d’un seul clic", in: settings)
        for english in ["Show hidden files", "Open items with a single click"] {
            XCTAssertFalse(settings.staticTexts.matching(
                NSPredicate(format: "label == %@ OR value == %@", english, english)
            ).firstMatch.exists)
        }

        let panes: [(tab: String, expected: String)] = [
            ("Apparence", "Réinitialiser les thèmes"),
            ("Éditeur", "Retour à la ligne automatique"),
            ("Markdown", "Analyser les directives de bloc"),
            ("Aperçu et exportation", "Disposition par défaut des nouveaux onglets"),
            ("Formats", "Formats pris en charge"),
        ]
        for pane in panes {
            let button = settings.toolbars.buttons[pane.tab].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 5), pane.tab)
            XCTAssertTrue(button.isHittable, pane.tab)
            button.click()
            requireSettingsText(pane.expected, in: settings)
            captureFrenchPane(pane.tab, window: settings)
        }
    }

    private func requireSettingsText(_ expected: String, in window: XCUIElement) {
        let sentinel = window.descendants(matching: .any).matching(
            NSPredicate(format: "label BEGINSWITH %@ OR value BEGINSWITH %@", expected, expected)
        ).firstMatch
        XCTAssertTrue(sentinel.waitForExistence(timeout: 5), expected)
        XCTAssertFalse(sentinel.frame.isEmpty, expected)
        XCTAssertTrue(window.frame.insetBy(dx: -2, dy: -2).intersects(sentinel.frame), expected)
    }

    private func captureFrenchPane(_ name: String, window: XCUIElement) {
        let screenshot = XCTAttachment(screenshot: window.screenshot())
        screenshot.name = "French Settings — " + name
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
