import FileCore
import SwiftUI
import Workspace

/// An ungranted Preview remains readable. Only the explicit button or menu can ask for folder access.
struct PreviewResourcesNotice: View {
    let model: WorkspaceModel
    let document: FileCore.FileDocument

    @State private var showingDetails = false

    @Environment(\.previewResourceWindowState) private var owner
    @Environment(\.windowCoordinator) private var coordinator

    var body: some View {
        if owner?.hasGrant(for: document) != true {
            ViewThatFits(in: .vertical) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        message.fixedSize(horizontal: true, vertical: false)
                        Spacer(minLength: 0)
                        grantButton.fixedSize(horizontal: true, vertical: false)
                    }
                    details
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(8)
                disclosure
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("previewResourcesNotice")
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 6) {
            message
            grantButton
        }
    }

    private var disclosure: some View {
        Button { showingDetails.toggle() } label: {
            Image(systemName: "folder.badge.questionmark")
                .frame(width: 24, height: 18)
        }
        .help(explanation)
        .accessibilityLabel(explanation)
        .accessibilityIdentifier("previewResourcesDetails")
        .popover(isPresented: $showingDetails) {
            details
                .frame(width: 268, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(12)
        }
        .padding(4)
    }

    private var message: some View {
        explanation
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var grantButton: some View {
        if document.fileURL != nil {
            Button {
                showingDetails = false
                coordinator?.allowPreviewResources(in: model)
            } label: {
                Text("Allow preview resources…")
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .disabled(coordinator?.canAllowPreviewResources(in: model) != true)
            .accessibilityIdentifier("allowPreviewResources")
        }
    }

    private var explanation: Text {
        if document.fileURL == nil {
            Text("Save this document to allow local preview resources.")
        } else if owner?.selectionFailed == true {
            Text("That folder could not be used. Choose the folder containing this document.")
        } else {
            Text("Local preview resources are unavailable.")
        }
    }
}
