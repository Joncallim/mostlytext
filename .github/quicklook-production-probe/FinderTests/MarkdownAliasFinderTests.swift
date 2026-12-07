import AppKit
import UniformTypeIdentifiers
import XCTest

@MainActor
final class MarkdownAliasFinderTests: XCTestCase {
    func testInstalledProductionProviderPreviewsMarkdownAliases() throws {
        continueAfterFailure = false
        let finder = try activateHostedFinder()
        let source = URL(fileURLWithPath: "/Users/runner/work/_temp/mostlytext-production-quicklook.md")
        let markdown = try String(contentsOf: source, encoding: .utf8)
        let originalHeading = "MOSTLYTEXT_PRODUCTION_QUICKLOOK_20261111"
        XCTAssertTrue(markdown.hasPrefix("# \(originalHeading)\n"))
        continueAfterFailure = true
        for suffix in ["markdown", "mdown", "mkd", "mkdn"] {
            let fixture = source.deletingPathExtension().appendingPathExtension(suffix)
            let heading = "\(originalHeading)_\(suffix.uppercased())"
            let contents = markdown.replacingOccurrences(of: originalHeading, with: heading)
            try contents.write(to: fixture, atomically: true, encoding: .utf8)
            defer { try? FileManager.default.removeItem(at: fixture) }
            let expectedType = suffix == "markdown" ? "net.daringfireball.markdown" : "app.mostlytext.markdown-alias"
            XCTAssertEqual(try fixture.resourceValues(forKeys: [.contentTypeKey]).contentType?.identifier,
                           expectedType, fixture.lastPathComponent)
            assertOpenWith(fixture)
            assertFormattedPreview(in: finder, for: fixture, heading: heading)
        }
    }

    private func assertFormattedPreview(in finder: XCUIApplication, for fixture: URL, heading: String) {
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
        let brand = window.webViews.staticTexts["MostlyText"].firstMatch
        let selectedHeading = previewHeading(heading, in: finder)
        let rendered = brand.waitForExistence(timeout: 5) && selectedHeading.waitForExistence(timeout: 5)
        if !rendered {
            let tree = XCTAttachment(string: String(finder.debugDescription.prefix(65536)))
            tree.name = "Quick Look for \(fixture.lastPathComponent)"
            tree.lifetime = .keepAlways
            add(tree)
        }
        XCTAssertTrue(rendered, "Finder must show the MostlyText preview for \(fixture.lastPathComponent)")
        XCTAssertTrue(NSRunningApplication.runningApplications(withBundleIdentifier: "app.mostlytext.MostlyText")
            .isEmpty)
    }
}
