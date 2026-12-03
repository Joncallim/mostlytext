import AppKit
import CryptoKit
import Foundation
import XCTest

@MainActor
extension PublicFocusTests {
    @objc func testFreshFrenchWelcomeOpensLocalizedSample() throws {
        let identityURL = URL(fileURLWithPath: HostedFocusInputs.identity)
        let record = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: identityURL)) as? [String: Any])
        let pid = try XCTUnwrap((record["pid"] as? NSNumber)?.int32Value)
        let running = try XCTUnwrap(NSRunningApplication(processIdentifier: pid))
        XCTAssertEqual(running.executableURL?.resolvingSymlinksInPath().path, HostedFocusInputs.executable)
        XCTAssertEqual(running.bundleURL?.resolvingSymlinksInPath().path, HostedFocusInputs.application)
        let bytes = try Data(contentsOf: URL(fileURLWithPath: HostedFocusInputs.executable))
        XCTAssertEqual(SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined(), HostedFocusInputs.appSHA256)

        let app = XCUIApplication(bundleIdentifier: "app.mostlytext.MostlyText")
        app.activate()
        let welcome = app.windows["Bienvenue dans MostlyText"]
        XCTAssertTrue(welcome.waitForExistence(timeout: 5))
        let sampleButton = welcome.buttons["firstRunOpenSampleButton"]
        let writingButton = welcome.buttons["firstRunStartWritingButton"]
        XCTAssertEqual(sampleButton.label, "Ouvrir un exemple de document")
        XCTAssertEqual(writingButton.label, "Commencer à écrire")
        for button in [sampleButton, writingButton] {
            XCTAssertTrue(button.isHittable)
            XCTAssertFalse(button.frame.isEmpty)
            XCTAssertTrue(welcome.frame.contains(button.frame))
        }
        let screenshot = XCTAttachment(screenshot: welcome.screenshot())
        screenshot.name = "Actual fresh French Welcome"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        sampleButton.click()

        let editor = app.textViews.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        let ready = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value BEGINSWITH %@", "# Bienvenue dans MostlyText"),
            object: editor
        )
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 5), .completed)
        XCTAssertFalse(welcome.exists)
        let sample = try XCTUnwrap(editor.value as? String)
        XCTAssertTrue(sample.contains("## Mise en forme"))
        XCTAssertTrue(sample.contains("](https://example.com)"))
        XCTAssertTrue(sample.contains("graph LR\n    Write[Écrire en Markdown]"))
        let document = XCTAttachment(string: sample)
        document.name = "Exact editable French sample text"
        document.lifetime = .keepAlways
        add(document)
        let secondTab = XCTNSPredicateExpectation(predicate: NSPredicate(format: "count > 1"), object: app.tabs)
        secondTab.isInverted = true
        XCTAssertEqual(XCTWaiter.wait(for: [secondTab], timeout: 2), .completed)
    }
}
