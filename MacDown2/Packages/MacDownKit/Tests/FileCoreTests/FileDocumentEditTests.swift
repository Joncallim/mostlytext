@testable import FileCore
import Foundation
import Testing

@Suite("FileDocument.edited(text:) transitions")
struct FileDocumentEditTests {
    @Test("editing clean text marks dirty and preserves identity")
    func editingCleanMarksDirty() {
        let document = FileDocument(text: "hello")
        let edited = document.edited(text: "hello world")

        #expect(edited.text == "hello world")
        #expect(edited.state == .dirty)
        #expect(edited.id == document.id)
        #expect(edited.fileURL == document.fileURL)
        #expect(edited.format.id == document.format.id)
    }

    @Test("editing with identical text still marks clean as dirty")
    func noOpEditMarksDirty() {
        let document = FileDocument(text: "unchanged")
        #expect(document.state == .clean)

        let edited = document.edited(text: "unchanged")

        #expect(edited.text == "unchanged")
        #expect(edited.state == .dirty)
    }

    @Test("editing an already dirty document stays dirty")
    func editingDirtyStaysDirty() {
        let document = FileDocument(text: "hello").edited(text: "hello!")
        #expect(document.state == .dirty)

        let edited = document.edited(text: "hello!!")

        #expect(edited.text == "hello!!")
        #expect(edited.state == .dirty)
    }

    @Test("editing while prompting close returns to dirty")
    func editingPromptingCloseReturnsToDirty() {
        let document = FileDocument(text: "hello").edited(text: "hello!")
        let (prompting, _) = document.requestClose()
        #expect(prompting.state == .promptingClose)

        let edited = prompting.edited(text: "hello!!")

        #expect(edited.text == "hello!!")
        #expect(edited.state == .dirty)
    }

    @Test("Only a byte-exact history replay can revisit an available revision", arguments: [false, true])
    func historyRevisitsAcceptedBytes(utf16: Bool) throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".md")
        defer { try? FileManager.default.removeItem(at: url) }
        let text = "Cafe\u{301} 🍀\r\n"
        let bytes = try utf16 ? Data([0xFF, 0xFE]) + #require(text.data(using: .utf16LittleEndian)) : Data(text.utf8)
        try bytes.write(to: url)
        let file = try FileDocument(fileURL: url).load()
        let dirty = file.edited(text: text + "new")
        let replay = dirty.replayingHistory(text: text)
        #expect(replay.state == .clean)
        #expect(replay.mutationGeneration == dirty.mutationGeneration + 1)
        #expect(replay.recoveryEpoch == file.recoveryEpoch)
        #expect(replay.lastKnownRevision == file.lastKnownRevision)
        #expect(replay.replayingHistory(text: "Café 🍀\r\n").state == .dirty)
        #expect(dirty.replayingHistory(text: "Cafe\u{301} 🍏\r\n").state == .dirty)
        #expect(dirty.replayingHistory(text: "Cafe\u{301} 🍀\n").state == .dirty)
        #expect(try Data(contentsOf: url) == bytes)
    }

    @Test("History cannot clear a conflict or unavailable file, or invent a saved version")
    func historyKeepsUnresolvedContent() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".md")
        defer { try? FileManager.default.removeItem(at: url) }
        let document = FileDocument(fileURL: url, text: "saved")
        let dirty = try document.save().edited(text: "edit")
        let missing = dirty.markingBackingUnavailable(.missingOrMoved)
        let conflict = try dirty.markingExternalConflict(with: #require(dirty.lastKnownRevision))
        #expect(missing.replayingHistory(text: "saved").state == .dirty)
        #expect(conflict.replayingHistory(text: "saved").state == .conflict)
        #expect(document.replayingHistory(text: "saved").state == .dirty)
        #expect(FileDocument().replayingHistory(text: "").state == .dirty)
        var closing = dirty
        closing.state = .promptingClose
        #expect(closing.replayingHistory(text: "saved").state == .dirty)
    }

    @Test("saving then editing re-dirties")
    func saveThenEditReDirties() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".md")
        defer { try? FileManager.default.removeItem(at: url) }

        var document = FileDocument(fileURL: url, text: "version 1")
        document = try document.save()
        #expect(document.state == .clean)

        let edited = document.edited(text: "version 2")
        #expect(edited.state == .dirty)
    }
}
