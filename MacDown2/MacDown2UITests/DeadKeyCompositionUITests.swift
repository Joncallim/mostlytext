import XCTest

/// Native corroboration of the IME / dead-key composition fixes (#436, #439, #443). The package and app-target tests
/// drive `setMarkedText`/`insertText` directly; these run real synthesized key events through the live app's text
/// input system. On a US/ABC keyboard layout ⌥E opens a dead-key composition (marked text "´") and the next "e"
/// commits "é" — the same marked-text lifecycle an input method uses, without changing any system setting.
/// The tests assume the US/ABC layout (the default of this project's development machines).
@MainActor
final class DeadKeyCompositionUITests: XCTestCase {
    private var app: XCUIApplication!
    private var sessionDir: URL!
    private var fixturesDir: URL!
    private var fixture: URL!

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()

        fixturesDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: fixturesDir, withIntermediateDirectories: true)
        fixture = fixturesDir.appendingPathComponent("a.md")
        try? "start\n".write(to: fixture, atomically: true, encoding: .utf8)

        sessionDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: sessionDir, withIntermediateDirectories: true)

        app.launchArguments = ["-UITesting", "-sessionDir", sessionDir.path, "-openFiles", fixture.path]
    }

    override func tearDown() async throws {
        app.terminate()
        try? FileManager.default.removeItem(at: sessionDir)
        try? FileManager.default.removeItem(at: fixturesDir)
    }

    private func launchAndFocusEditor() -> XCUIElement {
        app.launch()
        app.activate()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 5))
        let textView = app.textViews.firstMatch
        XCTAssertTrue(textView.waitForExistence(timeout: 5))
        textView.click()
        // Caret to the end of the document.
        app.typeKey(.downArrow, modifierFlags: .command)
        return textView
    }

    private func commitAcuteE(in textView: XCUIElement) {
        textView.typeKey("e", modifierFlags: .option) // dead key: opens the composition
        textView.typeText("e") // commits "é"
    }

    private func waitForValue(of textView: XCUIElement, where predicate: @escaping (String) -> Bool) -> Bool {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in predicate(textView.value as? String ?? "") },
            object: nil
        )
        return XCTWaiter().wait(for: [expectation], timeout: 10) == .completed
    }

    func testDeadKeyCompositionCommitsAnAccentedCharacter() {
        let textView = launchAndFocusEditor()

        commitAcuteE(in: textView)

        XCTAssertTrue(waitForValue(of: textView) { $0.contains("é") }, "value: \(textView.value ?? "nil")")
    }

    /// #439: after an undo the editor's record of the agreed text was stale, so the next composition's commit was
    /// discarded.
    func testDeadKeyCompositionStillCommitsAfterAnUndo() {
        let textView = launchAndFocusEditor()
        textView.typeText("abc")
        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(waitForValue(of: textView) { !$0.contains("abc") }, "the undo must remove the typed text")

        commitAcuteE(in: textView)

        XCTAssertTrue(waitForValue(of: textView) { $0.contains("é") }, "value: \(textView.value ?? "nil")")
    }

    /// The disk write cannot discard the accent. Cancelling permits a clean reload. Committing
    /// creates a conflict and only the user's choice can discard the composed character.
    func testAnExternalReloadDuringAnOpenCompositionIsNotReverted() throws {
        let textView = launchAndFocusEditor()
        let banner = app.descendants(matching: .any).matching(identifier: "externalChangeBanner").firstMatch
        let first = "EXTERNAL VERSION\n"
        try replaceDuringAccent(in: textView, marked: "start\n´", replacement: first)
        XCTAssertFalse(banner.exists)
        textView.typeKey(.delete, modifierFlags: [])
        XCTAssertTrue(waitForValue(of: textView) { $0 == first }, "Cancelling must reload the changed file")
        XCTAssertFalse(banner.exists)
        XCTAssertEqual(try Data(contentsOf: fixture), Data(first.utf8))

        // Without moving the caret, the next accent belongs at the old insertion point
        // (offset 6, after "start\n") inside the reloaded text.
        let latest = "LATEST EXTERNAL VERSION\n"
        try replaceDuringAccent(in: textView, marked: "EXTERN´AL VERSION\n", replacement: latest)
        XCTAssertFalse(banner.exists)
        textView.typeText("e")
        XCTAssertTrue(banner.waitForExistence(timeout: 10))
        XCTAssertEqual(textView.value as? String, "EXTERNéAL VERSION\n")
        XCTAssertEqual(try Data(contentsOf: fixture), Data(latest.utf8))

        app.buttons["externalConflictUseDiskButton"].click()
        XCTAssertTrue(waitForValue(of: textView) { $0 == latest })
        XCTAssertTrue(banner.waitForNonExistence(timeout: 10))
        textView.click()
        app.typeKey(.downArrow, modifierFlags: .command)
        textView.typeText("e")
        XCTAssertTrue(waitForValue(of: textView) { $0 == latest + "e" }, "Typing must not undo the reload")
        XCTAssertEqual(try Data(contentsOf: fixture), Data(latest.utf8))
    }

    private func replaceDuringAccent(in textView: XCUIElement, marked: String, replacement: String) throws {
        textView.typeKey("e", modifierFlags: .option)
        XCTAssertTrue(waitForValue(of: textView) { $0 == marked }, "Option-E must start an accent")
        try Data(replacement.utf8).write(to: fixture, options: .atomic)

        // Keep the original observation window. Poll for losing the accent before the next key.
        // The controller test separately verifies delivery of the read while the mark is active.
        let interrupted = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in textView.value as? String != marked }, object: nil
        )
        interrupted.isInverted = true
        XCTAssertEqual(XCTWaiter().wait(for: [interrupted], timeout: 10), .completed)
        XCTAssertEqual(textView.value as? String, marked)
        XCTAssertEqual(try Data(contentsOf: fixture), Data(replacement.utf8))
    }
}
