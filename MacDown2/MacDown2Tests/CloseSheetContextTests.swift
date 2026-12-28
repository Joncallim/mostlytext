import AppKit
@testable import FileCore
import Foundation
@testable import MacDown2
import Testing
import UniformTypeIdentifiers
import Workspace

/// PR #468 review P2: replacing the `mutationGeneration` comparison in the close sheet's context check dropped the
/// only thing that noticed the backing file vanishing while the "Save changes?" sheet was up (it changes only the
/// backing state and the generation). "Discard" would then discard the last copy without the Save-a-Copy offer.
@MainActor
struct CloseSheetContextTests {
    private final class AlertFields: DirtyCloseAlertFields {
        var messageText = "initial"
        var informativeText = "initial"
        var alertStyle: NSAlert.Style = .informational
        var buttonTitles: [String] = []
        func addCloseButton(withTitle title: String) {
            buttonTitles.append(title)
        }
    }

    @Test func aVanishedBackingFileIsNoLongerTheDocumentTheSheetAskedAbout() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("a.md")
        try "disk".write(to: file, atomically: true, encoding: .utf8)
        let presented = try FileDocument(fileURL: file).load().updatingText("local edits")
        let context = CloseSheetContext(presented)

        #expect(WindowController.presentedContextMatches(presented, context), "control: the same document matches")
        let vanished = presented.markingBackingUnavailable(.missingOrMoved)
        #expect(vanished.text == presented.text && vanished.state == presented.state)
        #expect(
            !WindowController.presentedContextMatches(vanished, context),
            "the file vanished while the sheet was up: the close flow must run again"
        )
    }

    @Test func aBareGenerationBumpStillMatches() {
        let presented = FileDocument(text: "x").updatingText("y")
        let context = CloseSheetContext(presented)

        #expect(WindowController.presentedContextMatches(presented.withFreshRecoveryLifetime(), context))
    }

    @Test func saveIntentRechecksLiveDestinationAfterBackingDisappears() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("a.md")
        try "disk".write(to: file, atomically: true, encoding: .utf8)
        let presented = try FileDocument(fileURL: file).load().updatingText("local edits")
        let context = CloseSheetContext(presented)
        let vanished = presented.markingBackingUnavailable(.missingOrMoved)

        guard case .save = WindowController.dirtyCloseDisposition(
            .alertFirstButtonReturn, current: vanished, context: context
        ) else {
            Issue.record("Save Changes must recheck the live destination after backing loss")
            return
        }
        guard case .reevaluate = WindowController.dirtyCloseDisposition(
            .alertThirdButtonReturn, current: vanished, context: context
        ) else {
            Issue.record("Discard Changes must show the last-copy warning after backing loss")
            return
        }
        guard case .cancel = WindowController.dirtyCloseDisposition(
            .alertSecondButtonReturn, current: vanished, context: context
        ) else {
            Issue.record("Cancel must remain available after backing loss")
            return
        }
    }

    @Test func saveIntentDoesNotRetargetChangedContentOrLifetime() {
        let presented = FileDocument(text: "first").updatingText("local edits")
        let context = CloseSheetContext(presented)
        let changedText = presented.updatingText("later edits")
        let changedLifetime = presented.withFreshRecoveryLifetime()

        for current in [changedText, changedLifetime] {
            guard case .reevaluate = WindowController.dirtyCloseDisposition(
                .alertFirstButtonReturn, current: current, context: context
            ) else {
                Issue.record("Save Changes must not target changed content or a new recovery lifetime")
                return
            }
        }
        guard case .reevaluate = WindowController.dirtyCloseDisposition(
            .alertThirdButtonReturn, current: changedLifetime, context: context
        ) else {
            Issue.record("Discard Changes must not retire a replacement recovery lifetime")
            return
        }
    }

    @Test func alreadySavedDocumentCanFinishItsCloseRequest() {
        let presented = FileDocument(text: "first").updatingText("local edits")
        let context = CloseSheetContext(presented)

        guard case .save = WindowController.dirtyCloseDisposition(
            .alertFirstButtonReturn, current: presented.markClean(), context: context
        ) else {
            Issue.record("A concurrent successful save must not strand the close sheet")
            return
        }
    }

    @Test func closePromptRemainsTruthfulIfBackingDisappearsWhileSheetIsOpen() {
        let alert = AlertFields()
        WindowController.configureDirtyCloseAlert(alert, fileName: "draft.md")

        #expect(alert.buttonTitles == ["Save Changes", "Cancel", "Discard Changes"])
        #expect(alert.messageText == "Unsaved Changes")
        #expect(alert.alertStyle == .warning)
        #expect(alert.informativeText.contains("location"))
        #expect(alert.informativeText.contains("draft.md"))
    }

    @Test func savePanelKeepsTheDefaultButAcceptsRegisteredDestinationTypes() throws {
        let formats = FileFormatRegistry.defaultFormats
        let plain = try #require(formats.first { $0.id == "plaintext" })
        let json = try #require(formats.first { $0.id == "json" })
        let markdown = try #require(formats.first { $0.id == "markdown" })
        let panel = try #require(NativeFilePanels().makeSavePanel())
        NSFilePanelProvider.configureSavePanel(panel, defaultName: "Source.txt", format: plain)
        let types = panel.allowedContentTypes
        #expect(panel.nameFieldStringValue == "Source.txt")
        #expect(types.first == plain.utType)
        #expect(types.contains(json.utType))
        #expect(types.contains(markdown.utType))
        let extensions = formats.flatMap(\.extensions)
        let declared = extensions.compactMap { UTType(filenameExtension: $0) }
        #expect(Set(types) == Set(formats.map(\.utType) + declared))
        #expect(Set(types).count == types.count)
        #expect(!panel.allowsOtherFileTypes)

        let second = try #require(NativeFilePanels().makeSavePanel())
        NSFilePanelProvider.configureSavePanel(second, defaultName: "Mixed.json", format: json)
        #expect(second.allowedContentTypes.first == json.utType)
        #expect(second.allowedContentTypes.contains(markdown.utType))
        #expect(!second.allowsOtherFileTypes)
    }

    @Test func savePanelShowsTheRealSuffixWhenTheStemAlsoLooksLikeAnExtension() throws {
        let markdown = try #require(FileFormatRegistry.defaultFormats.first { $0.id == "markdown" })
        let panel = try #require(NativeFilePanels().makeSavePanel())
        panel.isExtensionHidden = true
        NSFilePanelProvider.configureSavePanel(panel, defaultName: "Mixed.json.md", format: markdown)
        #expect(!panel.isExtensionHidden)
        #expect(panel.nameFieldStringValue == "Mixed.json.md")
        #expect(panel.allowedContentTypes.first == markdown.utType)
    }

    @Test func aDisposedExplicitPanelOriginCancelsInsteadOfGoingModal() {
        let missingOrigin = NSFilePanelProvider(window: nil)
        guard case .cancelled = missingOrigin.presentation(keyWindow: nil) else {
            Issue.record("A disposed explicit origin must cancel its panel request")
            return
        }
        #expect(!missingOrigin.canCompleteScopedOpen)

        let applicationOrigin = NSFilePanelProvider()
        guard case .modal = applicationOrigin.presentation(keyWindow: nil) else {
            Issue.record("An application command without a key window may use a modal panel")
            return
        }

        let capturedWithoutWindow = NSFilePanelProvider(applicationWindow: nil)
        guard case .modal = capturedWithoutWindow.presentation(keyWindow: nil) else {
            Issue.record("An Open command captured without a key window remains modal")
            return
        }
        #expect(capturedWithoutWindow.canCompleteScopedOpen)
        #expect(capturedWithoutWindow.scopedOpenWindow == nil)
    }
}
