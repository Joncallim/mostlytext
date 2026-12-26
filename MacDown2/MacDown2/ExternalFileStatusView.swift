import AppKit
import FileCore
import SwiftUI

/// Inline status for external-file observations. It intentionally sits above
/// the editor without replacing it, so focus stays with the text view.
struct ExternalFileStatusView: View {
    @Environment(\.locale) private var locale
    let controller: ExternalFileController

    var body: some View {
        switch controller.notice {
        case .none:
            EmptyView()
        case .reloaded:
            transientStatus(Text("Reloaded from disk"))
                .accessibilityIdentifier("externalReloadStatus")
        case let .moved(url):
            transientStatus(Text("Now following \(url.lastPathComponent)"))
                .accessibilityIdentifier("externalReloadStatus")
        case .conflict:
            conflictBanner
        case let .unavailable(issue):
            unavailableBanner(issue)
        case .monitorFailed:
            FileNoticeActions {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle")
                    Text("Live file monitoring is unavailable for this document.")
                        .font(.callout)
                }
                Button("Retry") { controller.retryMonitoring() }
                    .accessibilityIdentifier("externalMonitorRetryButton")
            }
            .foregroundStyle(.secondary)
            .background(.yellow.opacity(0.12))
        case let .recoveryCleanup(url):
            FileNoticeActions {
                HStack(spacing: 8) {
                    Image(systemName: "externaldrive.badge.exclamationmark")
                    let explanation = Text(
                        """
                        Recovery for \(url.lastPathComponent) could not be cleaned up. \
                        Keep this window open, or use Save As.
                        """
                    )
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                    // Keep the choices in sight even when the filename fills many lines.
                    ViewThatFits(in: .vertical) {
                        explanation
                        ScrollView { explanation }
                            .frame(height: 46)
                    }
                    .frame(maxHeight: 46)
                }
                Button("Reveal") {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }
                .accessibilityIdentifier("externalRecoveryCleanupRevealButton")
                Button("Retry") { controller.retryRecoveryCleanup() }
                    .accessibilityIdentifier("externalRecoveryCleanupRetryButton")
                Button("Save As…") {
                    Task { await controller.saveAs() }
                }
                .accessibilityIdentifier("externalRecoveryCleanupSaveAsButton")
            }
            .foregroundStyle(.secondary)
            .background(.red.opacity(0.12))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("externalRecoveryCleanupStatus")
        }
    }

    private var conflictBanner: some View {
        FileNoticeActions {
            HStack(spacing: 8) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .foregroundStyle(.orange)
                Text("This file changed on disk. Your local edits are still safe.")
                    .font(.callout)
            }
            Button("Use Disk Version") {
                guard !controller.isComposing else { return }
                Task { await controller.resolveConflict(.useExternal) }
            }
            .accessibilityIdentifier("externalConflictUseDiskButton")
            Button("Keep My Changes") {
                Task { await controller.resolveConflict(.keepMine) }
            }
            .accessibilityIdentifier("externalConflictKeepMineButton")
            Button("Not Now") {
                Task { await controller.resolveConflict(.cancel) }
            }
            .accessibilityIdentifier("externalConflictNotNowButton")
        }
        .background(.orange.opacity(0.15))
        // `.contain`: without it, this banner's own identifier silently
        // overrides each button's more-specific identifier instead of just
        // labeling the banner itself (confirmed via a real accessibility-tree
        // dump on an identical pattern elsewhere in this file/target).
        // `.contain` keeps every button independently clickable/identifiable.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("externalChangeBanner")
    }

    private func unavailableBanner(_ issue: FileBackingIssue) -> some View {
        FileNoticeActions {
            HStack(spacing: 8) {
                Image(systemName: "externaldrive.badge.exclamationmark")
                    .foregroundStyle(.red)
                Text(verbatim: Self.unavailableCopy(for: issue, locale: locale))
                    .font(.callout)
            }
            Button("Save As…") {
                Task { await controller.saveAs() }
            }
            .accessibilityIdentifier("externalBackingSaveAsButton")
        }
        .background(.red.opacity(0.12))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("externalChangeBanner")
    }

    private func transientStatus(_ text: Text) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle")
            text
                .font(.callout)
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
        .foregroundStyle(.secondary)
        .background(.green.opacity(0.1))
        // `.combine`: this banner has no interactive children, so merging
        // it into one element (rather than `.contain`) is safe and is what
        // lets its caller's `.accessibilityIdentifier` actually attach to a
        // real element instead of being silently dropped.
        .accessibilityElement(children: .combine)
    }

    static func unavailableCopy(
        for issue: FileBackingIssue, locale: Locale, bundle: Bundle = .main
    ) -> String {
        let bundle = ViewLocalizationBundle.resolve(locale: locale, in: bundle)
        return switch issue {
        case .missingOrMoved, .parentUnavailable:
            String(localized: "The backing file is unavailable. Save As to keep this copy.",
                   bundle: bundle, locale: locale)
        case .permissionDenied:
            String(localized: "MostlyText cannot access the backing file. Save As to keep this copy.",
                   bundle: bundle, locale: locale)
        case .notRegularFile:
            String(localized: "The backing path is no longer a regular file. Save As to keep this copy.",
                   bundle: bundle, locale: locale)
        case .ambiguousMove, .moveCollidesWithOpenDocument:
            String(localized: "MostlyText cannot safely identify the moved file. Save As to keep this copy.",
                   bundle: bundle, locale: locale)
        case .readFailed:
            String(localized: "The backing file could not be read safely. Save As to keep this copy.",
                   bundle: bundle, locale: locale)
        }
    }
}
