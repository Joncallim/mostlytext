import AppKit
import SwiftUI

struct ApplicationMigrationView: View {
    static let size = NSSize(width: 590, height: 540)
    let startup: ApplicationMigrationStartup

    var body: some View {
        content.frame(width: Self.size.width, height: Self.size.height)
    }

    @ViewBuilder private var content: some View {
        switch startup.phase {
        case .optionalImport:
            if let optional = startup.optionalImport {
                LegacyImportStartupView(startup: optional)
            }
        case .migrating:
            ProgressView("Preserving your previous installation…").padding(40).frame(width: 590, height: 250)
        case .preservedReview:
            VStack(alignment: .leading, spacing: 16) {
                Text("Your Existing MostlyText Installation Was Kept").font(.title2)
                Text(
                    LocalizedStringKey("The previous development installation was preserved separately, "
                        + "including its unsaved recovery files.")
                )
                Button("Show Preserved Installation") { showPreserved() }
                Button("Continue With Existing Installation") {
                    Task { await startup.continueWithCurrentInstallation() }
                }.keyboardShortcut(.defaultAction)
            }.padding(24).frame(width: 540)
        case .blocked:
            VStack(alignment: .leading, spacing: 16) {
                Text("Installation Needs Review").font(.title2)
                Text(
                    LocalizedStringKey("Close older installations before retrying. "
                        + "Existing files, preferences and recovery copies are preserved.")
                )
                if let name = startup.rejectedInputTheme?.name ?? startup.rejectedTheme?.url.lastPathComponent {
                    Text("The theme file is invalid or uses unsupported settings.")
                    HStack {
                        if let input = startup.rejectedInputTheme {
                            Text(verbatim: input.fromDevelopment ? "MacDown 2" : "MostlyText")
                                .fontWeight(.semibold).fixedSize()
                        }
                        Text(verbatim: name)
                            .lineLimit(2).truncationMode(.middle).textSelection(.enabled)
                    }
                    Text("Move this file out of the Themes folder, then retry.")
                    if let theme = startup.rejectedTheme {
                        Button("Reveal in Finder") {
                            if let url = theme.currentURL {
                                NSWorkspace.shared.activateFileViewerSelecting([url])
                            }
                        }
                    }
                } else {
                    Text("Unsupported or changed state must be reviewed before this version can open it safely.")
                    if startup.reviewDirectory != nil {
                        Button("Show Preserved Installation") { showPreserved() }
                    }
                }
                HStack {
                    Button("Quit") { NSApp.terminate(nil) }.keyboardShortcut(.cancelAction)
                    Spacer()
                    Button("Retry Migration") { Task { await startup.begin() } }.keyboardShortcut(.defaultAction)
                }
            }
            .padding(24).frame(width: 540)
        case .ready: EmptyView()
        }
    }

    private func showPreserved() {
        if let url = startup.reviewDirectory {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }
}
