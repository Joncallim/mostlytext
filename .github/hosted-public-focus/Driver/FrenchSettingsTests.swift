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
        let general = app.checkBoxes.matching(NSPredicate(format: "label == %@", "Afficher les fichiers masqués"))
            .firstMatch
        XCTAssertTrue(general.waitForExistence(timeout: 5), "Original General checkbox appears in French")
        XCTAssertTrue(general.isHittable)
        let settings = app.windows.containing(
            NSPredicate(format: "label == %@", "Afficher les fichiers masqués")
        ).firstMatch
        XCTAssertTrue(settings.exists)
        let frenchSingleClick = settings.checkBoxes.matching(
            NSPredicate(format: "label == %@", "Ouvrir les éléments d’un seul clic")
        ).firstMatch
        XCTAssertTrue(frenchSingleClick.isHittable)
        XCTAssertFalse(settings.checkBoxes["Show hidden files"].exists)
        XCTAssertFalse(settings.checkBoxes["Open items with a single click"].exists)
        captureFrenchPane("Général", window: settings)

        let panes: [(tab: String, expected: String)] = [
            ("Apparence", "Réinitialiser les thèmes"),
            ("Éditeur", "Retour à la ligne automatique"),
            ("Markdown", "Analyser les directives de bloc"),
            ("Aperçu et exportation", "Disposition par défaut des nouveaux onglets"),
            ("Formats", "Formats pris en charge"),
        ]
        for pane in panes {
            let matches = settings.descendants(matching: .any)
                .matching(NSPredicate(format: "label == %@", pane.tab))
            XCTAssertTrue(matches.firstMatch.waitForExistence(timeout: 5), pane.tab)
            let button = try XCTUnwrap(matches.allElementsBoundByIndex.first {
                $0.isHittable && ($0.elementType == .button || $0.elementType == .radioButton)
            }, pane.tab)
            button.click()
            let sentinel = settings.descendants(matching: .any)
                .matching(NSPredicate(format: "label BEGINSWITH %@", pane.expected)).firstMatch
            XCTAssertTrue(sentinel.waitForExistence(timeout: 5), pane.expected)
            let frame = sentinel.frame
            XCTAssertFalse(frame.isEmpty, pane.expected)
            XCTAssertTrue(settings.frame.insetBy(dx: -2, dy: -2).intersects(frame), pane.expected)
            captureFrenchPane(pane.tab, window: settings)
        }
    }

    private func captureFrenchPane(_ name: String, window: XCUIElement) {
        let screenshot = XCTAttachment(screenshot: window.screenshot())
        screenshot.name = "French Settings — " + name
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
