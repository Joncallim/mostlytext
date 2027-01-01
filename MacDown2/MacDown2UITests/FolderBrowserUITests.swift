import XCTest

@MainActor
final class FolderBrowserUITests: XCTestCase {
    func testNoRootOffersOpenFolderAndShortcutHint() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting"]
        app.launch()
        defer { app.terminate() }

        XCTAssertTrue(app.buttons["Open Folder…"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["⌘⇧O opens a folder"].exists)
    }

    func testFolderSectionHasStableAccessibilityIdentity() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting"]
        app.launch()
        defer { app.terminate() }

        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "folderSection").firstMatch
            .waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["openFolderButton"].waitForExistence(timeout: 5))
    }

    func testCreateFileKeepsRenameInTheOpenedTab() throws {
        let folder = try temporaryDirectory()
        let seed = try temporaryFile(named: "seed.md")
        let (app, session) = launch(folder: folder, opening: seed)
        defer {
            app.terminate()
            try? FileManager.default.removeItem(at: session)
            try? FileManager.default.removeItem(at: folder)
            try? FileManager.default.removeItem(at: seed.deletingLastPathComponent())
        }

        let newFile = app.buttons["newFileButton"]
        XCTAssertTrue(newFile.waitForExistence(timeout: 8))
        newFile.click()

        let createdRow = app.descendants(matching: .any)
            .matching(identifier: "fileRow-untitled.md")
            .firstMatch
        XCTAssertTrue(createdRow.waitForExistence(timeout: 8))

        let rename = app.textFields["fileTreeRenameField"]
        XCTAssertTrue(rename.waitForExistence(timeout: 8))
        rename.click()
        rename.typeKey("a", modifierFlags: .command)
        rename.typeText("A.md")
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "fileRow-A.md").firstMatch
            .waitForExistence(timeout: 8))
        XCTAssertFalse(app.alerts["Folder Operation Failed"].exists)
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("A.md").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("untitled.md").path))

        app.typeKey("n", modifierFlags: .command)
        XCTAssertTrue(rename.waitForExistence(timeout: 8))
        rename.click()
        rename.typeKey("a", modifierFlags: .command)
        rename.typeText("B.md")
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "fileRow-B.md").firstMatch
            .waitForExistence(timeout: 8))
        XCTAssertFalse(app.alerts["Folder Operation Failed"].exists)
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("A.md").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("B.md").path))
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent("A.md")), Data())
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent("B.md")), Data())

        // Folder actions remain discoverable after the folder is no longer empty.
        let actions = app.menuButtons["folderActionsButton"]
        XCTAssertTrue(actions.waitForExistence(timeout: 5))
        actions.click()
        // File also offers New Folder. Check and select items in the open sidebar menu.
        XCTAssertTrue(actions.menuItems["Open Another Folder…"].waitForExistence(timeout: 5))
        XCTAssertTrue(actions.menuItems["New File"].exists)
        let newFolder = actions.menuItems["New Folder"]
        XCTAssertTrue(newFolder.exists)

        // The second new document is still open. Drag the actual renamed
        // row, then make sure Save follows it instead of recreating B.md.
        newFolder.click()
        try checkMoveOfRenamedDocument(app, in: folder, session: session)
    }

    private func checkMoveOfRenamedDocument(_ app: XCUIApplication, in folder: URL, session: URL) throws {
        let rename = app.textFields["fileTreeRenameField"]
        XCTAssertTrue(rename.waitForExistence(timeout: 8))
        rename.click()
        rename.typeKey("a", modifierFlags: .command)
        rename.typeText("Archive")
        app.typeKey(.return, modifierFlags: [])

        let elements = app.descendants(matching: .any)
        let destination = elements.matching(identifier: "fileRow-Archive").firstMatch
        let source = elements.matching(identifier: "fileRow-B.md").firstMatch
        XCTAssertTrue(destination.waitForExistence(timeout: 8))
        XCTAssertTrue(source.waitForExistence(timeout: 8))
        // A drag in the lower part of the row used to sweep the list selection through A.md.
        // Start from the unselected row, below the text, without a preceding click or a retry.
        XCTAssertGreaterThanOrEqual(source.frame.height, 28)
        XCTAssertGreaterThanOrEqual(destination.frame.height, 28)
        let lower = CGVector(dx: 0.5, dy: 0.8)
        let start = source.coordinate(withNormalizedOffset: lower)
        let end = destination.coordinate(withNormalizedOffset: lower)
        start.click(forDuration: 0.2, thenDragTo: end)

        let old = folder.appendingPathComponent("B.md")
        let moved = folder.appendingPathComponent("Archive/B.md")
        // Disk publication precedes rebinding the open document. Wait
        // for both, so a slow directory refresh cannot redirect Save.
        let snapshot = session.appendingPathComponent("session.json")
        let move = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard FileManager.default.fileExists(atPath: moved.path), !FileManager.default.fileExists(atPath: old.path),
                  let data = try? Data(contentsOf: snapshot),
                  let state = try? JSONDecoder().decode(MovedDocument.self, from: data),
                  let target = state.tabs.first(where: { $0.id == state.activeTabID })?.fileURL
            else { return false }
            return target.resolvingSymlinksInPath().path == moved.resolvingSymlinksInPath().path
        }, object: nil)
        guard XCTWaiter().wait(for: [move], timeout: 8) == .completed else {
            let oldExists = FileManager.default.fileExists(atPath: old.path)
            let newExists = FileManager.default.fileExists(atPath: moved.path)
            return XCTFail("Move or active tab update failed. Original exists \(oldExists), moved exists \(newExists)")
        }
        XCTAssertEqual(try Data(contentsOf: moved), Data())
        let editor = app.textViews.firstMatch
        editor.click()
        editor.typeText("Moved")
        app.typeKey("s", modifierFlags: .command)
        let saved = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            (try? Data(contentsOf: moved)) == Data("Moved".utf8)
        }, object: nil)
        XCTAssertEqual(XCTWaiter().wait(for: [saved], timeout: 8), .completed)
        XCTAssertFalse(FileManager.default.fileExists(atPath: old.path))
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent("A.md")), Data())
        XCTAssertFalse(app.alerts["Folder Operation Failed"].exists)
    }

    func testSidebarOffersFinderRevealWithoutInAppTrash() throws {
        let folder = try temporaryDirectory()
        let seed = try temporaryFile(named: "seed.md")
        let file = folder.appendingPathComponent("delete-me.md")
        try Data("delete me".utf8).write(to: file)
        let (app, session) = launch(folder: folder, opening: seed)
        defer {
            app.terminate()
            try? FileManager.default.removeItem(at: session)
            try? FileManager.default.removeItem(at: folder)
            try? FileManager.default.removeItem(at: seed.deletingLastPathComponent())
        }

        let row = app.descendants(matching: .any).matching(identifier: "fileRow-delete-me.md").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        // Give the editor focus first. Clicking the name used to leave
        // Return editing the old tab instead of opening the selected file.
        let editor = app.textViews.firstMatch
        let seedLoaded = NSPredicate(format: "value == %@", "seed")
        guard XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: seedLoaded, object: editor)],
                               timeout: 8) == .completed else { return XCTFail("Seed did not open") }
        editor.click()
        let name = row.staticTexts.firstMatch
        guard name.waitForExistence(timeout: 5) else { return XCTFail("Missing filename") }
        name.click()
        XCTAssertEqual(editor.value as? String, "seed")
        app.typeKey(.return, modifierFlags: [])
        let opened = NSPredicate(format: "value == %@", "delete me")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: opened, object: editor)],
                                        timeout: 8), .completed)
        app.typeKey("w", modifierFlags: .command)
        let returned = XCTNSPredicateExpectation(predicate: seedLoaded, object: editor)
        XCTAssertEqual(XCTWaiter().wait(for: [returned], timeout: 8), .completed)
        XCTAssertEqual(try Data(contentsOf: seed), Data("seed".utf8))

        XCTAssertTrue(row.waitForExistence(timeout: 8))
        row.rightClick()
        let reveal = app.menuItems["fileTreeRevealInFinderAction"]
        XCTAssertTrue(reveal.waitForExistence(timeout: 5))
        XCTAssertFalse(app.menuItems["fileTreeTrashAction"].exists)
        XCTAssertFalse(app.menuItems["Move to Trash"].exists)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
    }

    private func launch(folder: URL, opening file: URL) -> (XCUIApplication, URL) {
        let session = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString,
            isDirectory: true
        )
        let app = XCUIApplication()
        app.launchArguments = [
            "-UITesting",
            "-sessionDir", session.path,
            "-openFiles", file.path,
            "-openFolder", folder.path,
        ]
        app.launch()
        return (app, session)
    }

    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString,
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func temporaryFile(named name: String) throws -> URL {
        let directory = try temporaryDirectory()
        let file = directory.appendingPathComponent(name)
        try Data("seed".utf8).write(to: file)
        return file
    }
}

private struct MovedDocument: Decodable {
    struct Tab: Decodable {
        let id: UUID
        let fileURL: URL?
    }

    let activeTabID: UUID
    let tabs: [Tab]
}
