@testable import FileCore
import Foundation
import Testing
@testable import Workspace

extension WorkspaceRenewedCloseTests {
    @Test(arguments: ["ready", "cancel", "changed", "other tab", "refuse"])
    func oneSaveAsCanFinishThePendingCloseReservation(_ outcome: String) async throws {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let file = directory.appendingPathComponent("Waiting.md")
        let destination = directory.appendingPathComponent("Chosen.md")
        try Data("untouched".utf8).write(to: file)
        let buffer = RecoveryBuffer(recoveryDirectory: directory)
        let original = try await FileDocument.create(fileURL: file, recoveryBuffer: buffer).load()
        let peer = original.edited(text: "held by peer")
        try #require(await peer.persistRecovery())
        let tab = try await original.withReplacementRecoveryLifetime(buffer.mintRecoveryEpoch())
        let panel = CountingDestination(outcome == "cancel" ? nil : destination)
        let model = try await retainedTab(tab, directory: directory, panel: panel)
        let store = model.tabStore
        let owner = try #require(store.activeTabID)
        let text = "chosen cafe\u{301} 🙂\r\n"
        store.updateActiveDocument { $0.edited(text: text) }
        await model.saveAs()
        #expect(await panel.requests == 0)
        #expect(model.hasPendingRecoveryCleanup)
        #expect(try await buffer.load(for: peer.id, epoch: peer.recoveryEpoch) == peer.text)
        try #require(await buffer.retireWithOutcome(for: peer.id, epoch: peer.recoveryEpoch).isAbsent)
        let other = try await FileDocument.create(recoveryBuffer: buffer)
        model.setSaveAsSessionPublisher {
            switch outcome {
            case "changed": store.updateActiveDocument { $0.edited(text: text + "later") }
            case "other tab": store.newTab(document: other)
            case "refuse": return false
            default: break
            }
            return true
        }
        await model.saveAs()
        let retained = try #require(store.tabs.first { $0.id == owner }?.document)
        #expect(try Data(contentsOf: file) == Data("untouched".utf8))
        #expect(model.saveAsAdmissions.isEmpty)
        #expect(!model.isReplayingRecovery)
        #expect(model.hasPendingRecoveryCleanup == (outcome == "refuse"))
        #expect(await panel.requests == (outcome == "ready" || outcome == "cancel" ? 1 : 0))
        if outcome == "ready" {
            try #require(retained.fileURL == destination && retained.state == .clean)
            #expect(try Data(contentsOf: destination) == Data(text.utf8))
        } else {
            #expect(!FileManager.default.fileExists(atPath: destination.path))
            #expect(retained.state == .dirty)
            #expect(retained.text.utf8.elementsEqual((outcome == "changed" ? text + "later" : text).utf8))
        }
    }

    @Test(arguments: [false, true])
    func clearingAnEncodingFailureRestoresOnlyThePendingCloseRetry(dismiss: Bool) async throws {
        let directory = temporaryDirectory()
        defer { cleanup(directory) }
        let file = directory.appendingPathComponent("Encoding.md")
        try Data("saved".utf8).write(to: file)
        let buffer = RecoveryBuffer(recoveryDirectory: directory)
        let document = try await FileDocument.create(fileURL: file, recoveryBuffer: buffer).load()
        let model = try await retainedTab(document, directory: directory)
        model.setSaveAsSessionPublisher { true }
        model.tabStore.updateActiveDocument { $0.edited(text: "日本語\r\n") }
        let before = model.errorRevision
        _ = await model.saveWithoutDestinationPrompt(encoding: .init(encoding: .isoLatin1, bom: .none))
        model.clearLastError(ifUnchangedSince: before)
        guard case .textNotRepresentable = model.lastError else {
            Issue.record("A newer save failure must remain visible")
            return
        }
        #expect(try Data(contentsOf: file) == Data("saved".utf8))
        if dismiss {
            model.dismissLastError()
        } else {
            await model.save()
        }
        #expect(model.saveRequiresWindow && model.hasPendingRecoveryCleanup)
        #expect(try Data(contentsOf: file) == Data((dismiss ? "saved" : "日本語\r\n").utf8))
        if case .recoveryCleanupRequired = model.lastError {} else {
            Issue.record("The pending close can no longer be retried")
        }
        await model.retryRecoveryCleanup()
        #expect(!model.saveRequiresWindow && model.lastError == nil)
        #expect(model.activeDocument?.text.utf8.elementsEqual("日本語\r\n".utf8) == true)
    }
}

private actor CountingDestination: FilePanelProviding {
    private(set) var requests = 0
    private let destination: URL?
    init(_ destination: URL?) {
        self.destination = destination
    }

    func chooseFile() async -> URL? {
        nil
    }

    func chooseFolder() async -> URL? {
        nil
    }

    func chooseSaveLocation(defaultName _: String, format _: FileFormat) async -> URL? {
        requests += 1
        return destination
    }
}
