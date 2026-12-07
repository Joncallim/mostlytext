import FileCore
import SwiftUI
import Workspace

/// An ungranted Preview remains readable. Only the explicit button or menu can ask for folder access.
struct PreviewResourcesNotice: View {
    let model: WorkspaceModel
    let document: FileCore.FileDocument

    @Environment(\.previewResourceWindowState) private var owner
    @Environment(\.windowCoordinator) private var coordinator

    var body: some View {
        if owner?.hasGrant(for: document) != true {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    message
                        .fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 0)
                    grantButton
                        .fixedSize(horizontal: true, vertical: false)
                }
                VStack(alignment: .leading, spacing: 6) {
                    message
                    grantButton
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("previewResourcesNotice")
        }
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

    @ViewBuilder
    private var explanation: some View {
        if document.fileURL == nil {
            Text("Save this document to allow local preview resources.")
        } else if owner?.selectionFailed == true {
            Text("That folder could not be used. Choose the folder containing this document.")
        } else {
            Text("Local preview resources are unavailable.")
        }
    }
}
