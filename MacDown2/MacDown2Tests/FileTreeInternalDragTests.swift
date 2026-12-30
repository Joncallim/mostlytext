import CoreTransferable
import FileTree
import Foundation
@testable import MacDown2
import Testing
import UniformTypeIdentifiers

/// Review pass 6: the file-tree drag token expired after 30 s and was consumed by the first drop, so an internal move
/// started on a row that had been idle for half a minute — or after one failed drop — was refused as untrusted.
@MainActor
struct FileTreeInternalDragTests {
    private func model(in root: URL) async -> FileTreeModel {
        let defaults = UserDefaults(suiteName: "FileTreeInternalDragTests-\(UUID().uuidString)") ?? .standard
        let model = FileTreeModel(
            preferences: FileTreePreferences(store: UserDefaultsFileTreePreferenceStore(defaults: defaults)),
            supportedExtensions: ["md"]
        )
        await model.setRoot(root)
        return model
    }

    @Test func aTokenSurvivesAFailedDropAndCanBeUsedAgain() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("a.md")
        try "x".write(to: file, atomically: true, encoding: .utf8)
        let model = await model(in: root)
        let payload = FileTreeInternalDrag.issue(url: file, from: model)

        let first = FileTreeInternalDrag.trustedURL(from: payload, for: model)
        let second = FileTreeInternalDrag.trustedURL(from: payload, for: model)

        #expect(first == file.standardizedFileURL)
        #expect(second == file.standardizedFileURL)
    }

    @Test func anUntrustedPayloadIsStillRefused() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("a.md")
        try "x".write(to: file, atomically: true, encoding: .utf8)
        let model = await model(in: root)

        let untrusted = FileTreeInternalDrag.untrustedPayload(for: file)

        #expect(FileTreeInternalDrag.trustedURL(from: untrusted, for: model) == nil)
        let destination = root.appendingPathComponent("Other", isDirectory: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        await model.setRoot(root)
        let coordinator = FolderSearchTestSupport.makeCoordinator()
        await #expect(throws: FileTreeOperationError.untrustedMove) {
            try await SidebarFileDrop.move(untrusted).apply(
                into: destination, model: model, coordinator: coordinator, context: model.beginOperation()
            )
        }
        #expect(try Data(contentsOf: file) == Data("x".utf8))
        #expect(!FileManager.default.fileExists(atPath: destination.appendingPathComponent("a.md").path))
    }

    @Test func aProviderMoveAndFinderCopyKeepTheirOwnFileSemantics() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString,
            isDirectory: true
        )
        let root = directory.appendingPathComponent("Garden", isDirectory: true)
        let destination = root.appendingPathComponent("Under", isDirectory: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let inside = root.appendingPathComponent("Inside.md")
        let outside = directory.appendingPathComponent("Outside.md")
        let data = Data("cafe\u{301} 🍎\r\n".utf8)
        try data.write(to: inside)
        try data.write(to: outside)
        let model = await model(in: root)
        defer { model.dispose() }
        let coordinator = FolderSearchTestSupport.makeCoordinator()
        let drag = FileTreeInternalDrag.issue(url: inside, from: model)
        defer { FileTreeInternalDrag.revoke(drag) }
        let row = NSItemProvider()
        row.register(drag)
        let move = try await decode(row)
        try await move.apply(into: destination, model: model, coordinator: coordinator, context: model.beginOperation())
        #expect(!FileManager.default.fileExists(atPath: inside.path))
        #expect(try Data(contentsOf: destination.appendingPathComponent("Inside.md")) == data)

        let finder = NSItemProvider(object: outside as NSURL)
        let copy = try await decode(finder)
        try await copy.apply(into: root, model: model, coordinator: coordinator, context: model.beginOperation())
        #expect(try Data(contentsOf: outside) == data)
        #expect(try Data(contentsOf: root.appendingPathComponent("Outside.md")) == data)
    }

    private func decode(_ provider: NSItemProvider) async throws -> SidebarFileDrop {
        try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadTransferable(type: SidebarFileDrop.self) { result in
                continuation.resume(with: result)
            }
        }
    }

    @Test func theDragTypeIsDeclaredAsAnExportedTypeConformingToData() throws {
        let declared = try #require(Bundle(for: AppDelegate.self).object(
            forInfoDictionaryKey: "UTExportedTypeDeclarations"
        ) as? [[String: Any]])
        let identifiers = declared.compactMap { $0["UTTypeIdentifier"] as? String }

        #expect(identifiers.contains("com.joncallim.macdown2.file-tree-item"))
        #expect(UTType.macDownFileTreeItem.conforms(to: .data))
    }
}
