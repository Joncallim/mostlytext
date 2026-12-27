import Foundation
import XCTest

@MainActor
final class OutlineNavigationUITests: XCTestCase {
    private struct TestContext {
        let app: XCUIApplication
        let sessionDir: URL
        let fixturesDir: URL
    }

    private func makeApp(markdown: String) -> TestContext {
        let app = XCUIApplication()

        let fixturesDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let sessionDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: fixturesDir, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: sessionDir, withIntermediateDirectories: true)

        let fixture = fixturesDir.appendingPathComponent("outline.md")
        try? markdown.write(to: fixture, atomically: true, encoding: .utf8)

        app.launchArguments = [
            "-UITesting", "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
            "-sessionDir", sessionDir.path,
            "-openFiles", fixture.path,
        ]

        return TestContext(app: app, sessionDir: sessionDir, fixturesDir: fixturesDir)
    }

    private func cleanup(_ context: TestContext) {
        try? FileManager.default.removeItem(at: context.sessionDir)
        try? FileManager.default.removeItem(at: context.fixturesDir)
    }

    private func focusOutline(_ app: XCUIApplication) {
        app.typeKey("o", modifierFlags: [.control, .command])
    }

    private func outlineRow(_ app: XCUIApplication, id: Int) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "outlineRow-\(id)").firstMatch
    }

    private func waitForTransition(_ settled: () -> Bool) -> Bool {
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while !settled(), ContinuousClock.now < deadline {
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
        }
        return settled()
    }

    func testFocusOutlineRevealsRowsAndReturnJumpsTheEditor() {
        let source = """
        # First
        Body under first.

        # Second
        Body under second.
        """
        let context = makeApp(markdown: source)
        defer {
            context.app.terminate()
            cleanup(context)
        }

        context.app.launch()
        context.app.activate()
        XCTAssertTrue(context.app.windows.firstMatch.waitForExistence(timeout: 5))

        let textView = context.app.textViews.firstMatch
        XCTAssertTrue(textView.waitForExistence(timeout: 5))

        // The outline populates from the same debounced parse as the preview —
        // give it a moment to land before looking for rows.
        let firstRow = outlineRow(context.app, id: 0)
        XCTAssertTrue(firstRow.waitForExistence(timeout: 5))
        let secondRow = outlineRow(context.app, id: 1)
        XCTAssertTrue(secondRow.waitForExistence(timeout: 5))

        let window = context.app.windows.firstMatch
        func gap() -> CGFloat {
            textView.frame.minX - window.frame.minX
        }
        let initialGap = gap()
        textView.click()
        context.app.typeKey(.upArrow, modifierFlags: .command)
        context.app.typeKey("s", modifierFlags: [.control, .command])
        // A row can disappear before the split column collapses.
        XCTAssertTrue(waitForTransition { !firstRow.exists && gap() < initialGap - 100 })

        // A hidden split column previously reappeared with a selected row
        // but Return still inserted a newline into the document.
        focusOutline(context.app)
        XCTAssertTrue(waitForTransition {
            secondRow.exists && secondRow.isHittable && gap() >= initialGap - 2
        })
        context.app.typeKey(.downArrow, modifierFlags: [])
        context.app.typeKey(.return, modifierFlags: [])
        let count = context.app.staticTexts["statusBarCount"].firstMatch
        let selected = XCTNSPredicateExpectation(
            predicate: NSPredicate(
                format: "exists == YES AND (label == %@ OR value == %@)",
                "8 selected",
                "8 selected"
            ),
            object: count
        )
        XCTAssertEqual(XCTWaiter().wait(for: [selected], timeout: 5), .completed)
        XCTAssertEqual(textView.value as? String, source)
        XCTAssertEqual(context.app.buttons["statusBarLineColumn"].firstMatch.label, "Ln 4, Col 1")
    }
}
