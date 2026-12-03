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
        XCTAssertEqual(settings.title, "Général")
        captureFrenchPane("Général", window: settings)
        let names = ["Afficher les fichiers masqués", "Ouvrir les éléments d’un seul clic"]
        let switches = settings.switches.allElementsBoundByIndex
        XCTAssertEqual(switches.count, names.count)
        XCTAssertEqual(Set(switches.map(\.label)), Set(names))
        let controls = names.map { settings.switches.matching(NSPredicate(format: "label == %@", $0)).firstMatch }
        let initial = try controls.map { try XCTUnwrap(switchValue($0)) }
        XCTAssertTrue(initial.allSatisfy { $0 == "0" || $0 == "1" })

        for (index, control) in controls.enumerated() {
            let otherIndex = 1 - index
            XCTAssertTrue(control.isHittable)
            control.click()
            XCTAssertEqual(switchValue(control), initial[index] == "0" ? "1" : "0")
            XCTAssertEqual(switchValue(controls[otherIndex]), initial[otherIndex])
            control.click()
            XCTAssertEqual(switchValue(control), initial[index])
        }
    }

    private func switchValue(_ control: XCUIElement) -> String? {
        let value = control.value
        if let number = value as? NSNumber {
            return number.stringValue
        }
        return value as? String
    }

    private func captureFrenchPane(_ name: String, window: XCUIElement) {
        let screenshot = XCTAttachment(screenshot: window.screenshot())
        screenshot.name = "French Settings — " + name
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
