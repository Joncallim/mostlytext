import AppKit
import UniformTypeIdentifiers
import XCTest

@MainActor
final class MarkdownAliasFinderTests: XCTestCase {
    func testInstalledProductionProviderPreviewsMarkdownAliases() throws {
        continueAfterFailure = false
        let finder = try activateHostedFinder()
        let source = URL(fileURLWithPath: "/Users/runner/work/_temp/mostlytext-production-quicklook.md")
        continueAfterFailure = true
        for suffix in ["markdown", "mdown", "mkd", "mkdn"] {
            let fixture = source.deletingPathExtension().appendingPathExtension(suffix)
            let heading = "MOSTLYTEXT_PRODUCTION_QUICKLOOK_20261111_\(suffix.uppercased())"
            let expectedType = suffix == "markdown" ? "net.daringfireball.markdown" : "app.mostlytext.markdown-alias"
            XCTAssertEqual(try fixture.resourceValues(forKeys: [.contentTypeKey]).contentType?.identifier,
                           expectedType, fixture.lastPathComponent)
            assertOpenWith(fixture)
            try assertFormattedPreview(in: finder, for: fixture, heading: heading)
        }
        let metadata = source.deletingLastPathComponent().appendingPathComponent("mostlytext-production-metadata.md")
        try assertFormattedPreview(
            in: finder, for: metadata, heading: "MOSTLYTEXT_QUICKLOOK_TITLE", body: "MOSTLYTEXT_QUICKLOOK_BODY"
        )
    }

    private func assertFormattedPreview(
        in finder: XCUIApplication, for fixture: URL, heading: String, body: String? = nil
    ) throws {
        NSWorkspace.shared.activateFileViewerSelecting([fixture])
        let item = finder.descendants(matching: .any).matching(identifier: fixture.lastPathComponent).firstMatch
        guard item.waitForExistence(timeout: 5) else {
            XCTFail("Finder must select \(fixture.lastPathComponent)")
            return
        }
        item.click()
        finder.typeKey(.space, modifierFlags: [])
        let window = finder.windows["Quick Look"]
        defer {
            finder.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(window.waitForNonExistence(timeout: 5), "Finder must dismiss the preview between files")
        }
        let brand = previewStaticText("MostlyText", in: finder)
        let selectedHeading = previewStaticText(heading, in: finder)
        let rendered = brand.waitForExistence(timeout: 5) && selectedHeading.waitForExistence(timeout: 5)
        if let body, rendered {
            XCTAssertTrue(previewStaticText(body, in: finder).waitForExistence(timeout: 5))
            let fields = try visibleFields(window.webViews.firstMatch.snapshot())
            XCTAssertTrue(fields.contains(heading))
            XCTAssertTrue(fields.contains(body))
            XCTAssertFalse(fields.contains { $0.contains("METADATA_NOT_BODY") })
        }
        if !rendered {
            let tree = XCTAttachment(string: String(finder.debugDescription.prefix(65536)))
            tree.name = "Quick Look for \(fixture.lastPathComponent)"
            tree.lifetime = .keepAlways
            add(tree)
            // Preserve the original failed verdict. Diagnose the still-open window
            // separately from the initial check and the provider's own reply log.
            let appearedLate = brand.waitForExistence(timeout: 5) && selectedHeading.exists
            print("Late Quick Look observation for \(fixture.lastPathComponent) visible=\(appearedLate)")
        }
        XCTAssertTrue(rendered, "Finder must show the MostlyText preview for \(fixture.lastPathComponent)")
        XCTAssertTrue(NSRunningApplication.runningApplications(withBundleIdentifier: "app.mostlytext.MostlyText")
            .isEmpty)
    }

    private func visibleFields(_ element: any XCUIElementSnapshot) -> [String] {
        var fields = [element.title, element.label, element.identifier]
        if let value = element.value as? String {
            fields.append(value)
        }
        return fields + element.children.flatMap { visibleFields($0) }
    }
}
