import AppKit
import EditorCore
import FileCore
import Highlighting
import JSONSupport
import MarkdownEngine
import OutlineUI
import Preview
import SwiftUI
import Themes
import Workspace

struct ContentAreaView: View {
    @Environment(\.locale) private var locale
    @Environment(\.windowCoordinator) private var windowCoordinator
    let model: WorkspaceModel
    let editorStore: EditorTextSystemStore
    let findStore: EditorFindModelStore
    let highlightStore: SyntaxHighlightStore
    let parseStore: MarkdownParseStore
    let jsonAnalysisStore: JSONAnalysisStore
    let themeController: ThemeController
    let outlineController: OutlineController
    let externalFileController: ExternalFileController

    var body: some View {
        content(
            for: model.activeDocument,
            tab: model.tabStore.activeTab,
            identity: activeIdentity
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func content(
        for document: FileCore.FileDocument?,
        tab: WorkspaceTab?,
        identity: String?
    ) -> some View {
        if let document, let tab, let identity {
            documentContent(document, tab: tab, identity: identity)
        } else {
            emptyState
        }
    }

    private var activeIdentity: String? {
        model.tabStore.activeTabID?.uuidString
    }

    private var textBinding: Binding<String> {
        Binding(
            get: { model.activeDocument?.text ?? "" },
            set: { newText, transaction in
                if let source = transaction[EditorHistorySource.self] {
                    externalFileController.applyHistory(newText, from: source)
                } else {
                    model.tabStore.updateActiveDocument { $0.edited(text: newText) }
                }
            }
        )
    }

    private func documentContent(
        _ document: FileCore.FileDocument,
        tab: WorkspaceTab,
        identity: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            documentHeaderBar(document)

            if let phase = windowCoordinator?.exportPhase(for: model) {
                exportProgress(phase)
            }

            ExternalFileStatusView(controller: externalFileController)
            WorkspaceRecoveryRequiredNotice(model: model)

            Divider()

            // Source / preview split
            DocumentEditorSplitView(
                model: model,
                document: document,
                tab: tab,
                identity: identity,
                text: textBinding,
                editorStore: editorStore,
                findStore: findStore,
                highlightStore: highlightStore,
                parseStore: parseStore,
                jsonAnalysisStore: jsonAnalysisStore,
                themeController: themeController,
                outlineController: outlineController
            )
            .id(identity)
        }
    }

    private func documentHeaderBar(_ document: FileCore.FileDocument) -> some View {
        HStack(spacing: 10) {
            Image(systemName: documentIcon(for: document.format.id))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

            Text(verbatim: title(for: document))
                .font(.system(size: 13, weight: .semibold))
                .truncationMode(.middle)
                .help(Text(verbatim: title(for: document)))

            if document.fileURL == nil {
                Text("— Save As… ⌘⇧S to name this document")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }

            Spacer()

            // Saving indicator (#57) distinguishes a running save from an idle editor.
            if model.isSavingActiveDocument {
                HStack(spacing: 5) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Saving…")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("savingIndicator")
            }

            Text(verbatim: document.format.displayName(locale: locale))
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(.quaternary, in: Capsule())
        }
        // A narrow detail column must not turn the title and format into
        // multiple lines that displace the editor and Find controls.
        .lineLimit(1)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial)
    }

    private func exportProgress(_ phase: ExportPhase) -> some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
            Text(verbatim: phase.label(locale: locale))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(2)
            Spacer(minLength: 8)
            if phase.canRequestCancellation {
                Button("Cancel Export") {
                    windowCoordinator?.cancelExport(for: model)
                }
                .controlSize(.small)
                .accessibilityIdentifier("cancelExportButton")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 5)
        .background(.thinMaterial)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("exportProgress")
    }

    @ViewBuilder
    private var emptyState: some View {
        if model.isCreatingDocument {
            VStack(spacing: 16) {
                ProgressView()
                    .controlSize(.small)

                Text("Creating Document…")
                    .font(.title2)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("creatingDocumentNotice")
        } else if case let .openFailed(underlying) = model.lastError {
            VStack(spacing: 16) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 56, weight: .light))
                    .foregroundStyle(.orange)

                Text("Couldn't Open File")
                    .font(.title2)
                    .foregroundStyle(.secondary)

                Text(verbatim: FileOpenFailurePresentation.message(for: underlying, locale: locale))
                    .font(.callout)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("openFailedNotice")
        } else {
            VStack(spacing: 16) {
                Image(systemName: "doc.text")
                    .font(.system(size: 56, weight: .light))
                    .foregroundStyle(.quaternary)

                Text("No Document")
                    .font(.title2)
                    .foregroundStyle(.secondary)

                VStack(spacing: 6) {
                    ShortcutHint(shortcut: "⌘N", label: Text("New File"))
                    ShortcutHint(shortcut: "⌘O", label: Text("Open File"))
                }
            }
        }
    }

    private func title(for document: FileCore.FileDocument) -> String {
        document.fileURL?.lastPathComponent ?? String(
            localized: "Untitled",
            bundle: ViewLocalizationBundle.resolve(locale: locale, in: .main),
            locale: locale
        )
    }

    private func documentIcon(for formatID: String) -> String {
        let sourceIcons: Set = [
            "javascript", "typescript", "python", "ruby",
            "swift", "c", "bash", "sql",
        ]
        if sourceIcons.contains(formatID) {
            return "chevron.left.forwardslash.chevron.right"
        }
        switch formatID {
        // `doc.richtext`, not `richtext` — the latter is not an SF Symbol and
        // logged "No symbol named 'richtext' found in system symbol set" on
        // every header render, which is what filled the console with errors.
        case "markdown": return "doc.richtext"
        case "html": return "chevron.left.forwardslash.chevron.right"
        case "json": return "curlybraces"
        default: return "doc.text"
        }
    }
}

struct WorkspaceRecoveryRequiredNotice: View {
    @Environment(\.locale) private var locale
    @Environment(\.windowCoordinator) private var coordinator
    let model: WorkspaceModel

    var body: some View {
        switch model.lastError {
        case let .conditionalPublicationRecoveryRequired(url):
            FileNoticeActions {
                warning(
                    Text(
                        """
                        A competing version was preserved as \(url.lastPathComponent). \
                        Reveal it, then use Save As to keep this copy.
                        """
                    )
                )
                reveal(url).accessibilityIdentifier("conditionalPublicationRevealButton")
                saveAs.accessibilityIdentifier("conditionalPublicationSaveAsButton")
            }
            .background(.orange.opacity(0.15))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("conditionalPublicationRecoveryNotice")
        case let .recoveryCleanupRequired(url):
            cleanupNotice(url)
        case let .textNotRepresentable(encodingName):
            FileNoticeActions {
                warning(Text(verbatim: WorkspaceError.textNotRepresentableCopy(
                    encodingName: encodingName,
                    locale: locale
                )))
                dismiss.accessibilityIdentifier("textNotRepresentableDismissButton")
            }
            .background(.orange.opacity(0.15))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("textNotRepresentableNotice")
        case let .destinationOpenInAnotherWindow(name):
            FileNoticeActions {
                warning(Text(verbatim: WorkspaceError.openDestinationCopy(name: name, locale: locale)))
                saveAs.accessibilityIdentifier("openDestinationSaveAsButton")
                dismiss.accessibilityIdentifier("openDestinationDismissButton")
            }
            .background(.orange.opacity(0.15))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("openDestinationNotice")
        case let .saveFailed(underlying, retry):
            FileNoticeActions {
                warning(
                    Text(verbatim: FileSaveFailurePresentation.message(for: underlying, locale: locale)),
                    color: .red
                )
                if let coordinator, model.canRetrySave(retry) {
                    Button("Retry") {
                        Task { await coordinator.retryFailedSave(retry, in: model) }
                    }
                    .disabled(model.isSavingActiveDocument)
                    .accessibilityIdentifier("saveFailedRetryButton")
                } else {
                    dismiss.accessibilityIdentifier("saveFailedDismissButton")
                }
            }
            .background(.red.opacity(0.12))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("saveFailedNotice")
        default:
            // Conflicts have their own view. Use Disk can clear it while
            // the model still records the conflict for other consumers.
            if model.hasPendingCloseCleanup {
                cleanupNotice(nil)
            }
        }
    }

    private func cleanupNotice(_ url: URL?) -> some View {
        FileNoticeActions {
            if let url {
                warning(
                    Text(
                        """
                        Recovery cleanup for \(url.lastPathComponent) needs attention. \
                        Reveal it, retry, or use Save As.
                        """
                    )
                )
                reveal(url).accessibilityIdentifier("recoveryCleanupRevealButton")
            } else {
                warning(Text(verbatim: WorkspaceError.pendingRecoveryCopy(locale: locale)))
            }
            Button("Retry") {
                Task { await model.retryRecoveryCleanup() }
            }
            .accessibilityIdentifier("recoveryCleanupRetryButton")
            saveAs.accessibilityIdentifier("recoveryCleanupSaveAsButton")
        }
        .background(.orange.opacity(0.15))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recoveryCleanupRequiredNotice")
    }

    private func warning(_ message: Text, color: Color = .orange) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(color)
            FileNoticeExplanation(message: message)
        }
    }

    private func reveal(_ url: URL) -> some View {
        Button("Reveal") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }

    private var saveAs: some View {
        let origin = DocumentActionAuthority(model: model)
        return Button("Save As…") {
            guard let coordinator, let owner = coordinator.controllers.first(where: { $0.model === model }),
                  origin?.isCurrent(in: owner) == true else { return }
            coordinator.saveDocumentAs(in: owner)
        }
    }

    private var dismiss: some View {
        Button("Dismiss") { model.dismissLastError() }
    }
}

// MARK: - Helpers

private struct ShortcutHint: View {
    let shortcut: String
    let label: Text

    var body: some View {
        HStack(spacing: 6) {
            Text(verbatim: shortcut)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 4))
            label
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
    }
}
