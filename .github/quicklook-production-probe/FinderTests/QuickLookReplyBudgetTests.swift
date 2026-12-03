import AppKit
import Darwin
import XCTest

@MainActor
final class QuickLookReplyBudgetTests: XCTestCase {
    func testBudgetAOrdinaryFiles01Through08() throws { try measure("ordinary", ids: 1...8) }
    func testBudgetBOrdinaryFiles09Through16() throws { try measure("ordinary", ids: 9...16) }
    func testBudgetCOrdinaryFiles17Through24() throws { try measure("ordinary", ids: 17...24) }
    func testBudgetDTechnicalFiles01Through04() throws { try measure("technical", ids: 1...4) }

    private func measure(_ kind: String, ids: ClosedRange<Int>) throws {
        continueAfterFailure = false
        let account = try XCTUnwrap(getpwuid(getuid()))
        XCTAssertEqual(String(cString: account.pointee.pw_name), "runner")
        XCTAssertEqual(String(cString: account.pointee.pw_dir), "/Users/runner")
        XCTAssertEqual(ProcessInfo.processInfo.operatingSystemVersion.majorVersion, 26)
        XCTAssertTrue(NSRunningApplication.runningApplications(withBundleIdentifier: "app.mostlytext.MostlyText").isEmpty)

        let root = URL(fileURLWithPath: "/Users/runner/work/_temp/mostlytext-reply-budget", isDirectory: true)
        let finder = XCUIApplication(bundleIdentifier: "com.apple.finder")
        let window = finder.windows["Quick Look"]
        var records: [[String: Any]] = []
        for id in ids {
            let suffix = String(format: "%02d", id)
            let file = root.appendingPathComponent("budget-\(kind)-\(suffix).md")
            XCTAssertTrue(FileManager.default.isReadableFile(atPath: file.path))
            NSWorkspace.shared.activateFileViewerSelecting([file])
            finder.activate()
            let icon = finder.descendants(matching: .any).matching(identifier: file.lastPathComponent).firstMatch
            XCTAssertTrue(icon.waitForExistence(timeout: 8))
            icon.click()
            finder.typeKey(.space, modifierFlags: [])

            let heading = exactText("QL_BUDGET_\(kind.uppercased())_\(suffix)", in: window)
            let hasHeading = heading.waitForExistence(timeout: 8)
            var record: [String: Any] = ["fixture": file.lastPathComponent, "rendered_heading": hasHeading]
            if kind == "technical" {
                record["math"] = window.webViews.images["x^2"].firstMatch.exists
                record["mermaid"] = exactText("QLMERMAID", in: window).exists
                record["d2"] = exactText("QLD2", in: window).exists
                record["graphviz"] = exactText("QLGRAPHVIZ", in: window).exists
            }
            records.append(record)
            if window.exists {
                finder.typeKey(.escape, modifierFlags: [])
                XCTAssertTrue(window.waitForNonExistence(timeout: 6))
            }
        }
        XCTAssertTrue(NSRunningApplication.runningApplications(withBundleIdentifier: "app.mostlytext.MostlyText").isEmpty)
        let bytes = try JSONSerialization.data(withJSONObject: records, options: [.sortedKeys])
        let attachment = XCTAttachment(string: String(decoding: bytes, as: UTF8.self))
        attachment.name = "Quick Look reply budget: \(kind) \(ids.lowerBound)-\(ids.upperBound)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func exactText(_ text: String, in window: XCUIElement) -> XCUIElement {
        let query = NSPredicate(
            format: "title == %@ OR label == %@ OR value == %@ OR identifier == %@", text, text, text, text
        )
        return window.webViews.descendants(matching: .staticText).matching(query).firstMatch
    }
}
