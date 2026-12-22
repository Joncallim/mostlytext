import AppKit
import FileCore
import SwiftUI

/// The `Settings { }` scene's pane container (`⌘,` / "MostlyText → Settings…").
struct SettingsView: View {
    static let contentSize = CGSize(width: 580, height: 480)
    @Environment(\.locale) private var locale
    @Environment(\.appSettings) private var appSettings
    @Environment(\.themeController) private var themeController

    var body: some View {
        let titles = Titles(locale: locale)
        let width = Self.paneWidth(labels: titles.labels, displayWidth: NSScreen.main?.visibleFrame.width ?? .infinity)
        VStack(spacing: 0) {
            settingsTabs(titles)
            if appSettings?.hasUnreadableSettings == true || themeController?.hasUnreadablePreferences == true {
                Divider()
                Text(
                    """
                    Some saved settings cannot be read. Changes to those settings last only until you quit; \
                    their saved originals are preserved.
                    """
                )
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
                .padding()
                .accessibilityIdentifier("settingsPersistenceWarning")
            }
        }
        .frame(width: width)
    }

    private func settingsTabs(_ titles: Titles) -> some View {
        TabView {
            Tab(titles.general, systemImage: "gearshape") {
                GeneralSettingsPane()
            }
            Tab(titles.appearance, systemImage: "paintpalette") {
                AppearanceSettingsPane()
            }
            Tab(titles.editor, systemImage: "character.cursor.ibeam") {
                EditorSettingsPane()
            }
            Tab(titles.markdown, systemImage: "text.badge.checkmark") {
                MarkdownSettingsPane()
            }
            Tab(titles.preview, systemImage: "eye") {
                PreviewExportSettingsPane()
            }
            Tab(titles.formats, systemImage: "tablecells") {
                FormatSettingsPane()
            }
        }
        .frame(height: Self.contentSize.height)
    }

    /// Keep the six native tabs visible when their translated labels grow.
    /// An overflow menu in macOS Settings can lose the pane's selection action.
    struct Titles {
        let general: String
        let appearance: String
        let editor: String
        let markdown: String
        let preview: String
        let formats: String

        init(locale: Locale) {
            let bundle = ViewLocalizationBundle.resolve(locale: locale, in: .main)
            general = String(localized: "General", bundle: bundle, locale: locale)
            appearance = String(localized: "Appearance", bundle: bundle, locale: locale)
            editor = String(localized: "Editor", bundle: bundle, locale: locale)
            markdown = String(localized: "Markdown", bundle: bundle, locale: locale)
            preview = String(localized: "Preview & Export", bundle: bundle, locale: locale)
            formats = String(localized: "Formats", bundle: bundle, locale: locale)
        }

        var labels: [String] {
            [general, appearance, editor, markdown, preview, formats]
        }
    }

    static func paneWidth(labels: [String], displayWidth: CGFloat) -> CGFloat {
        // Each tab needs room for its icon or its title, whichever is wider,
        // plus button insets. Reserve a margin at both ends of the toolbar.
        let font = NSFont.systemFont(ofSize: 12, weight: .medium)
        let width = labels.reduce(CGFloat(48)) { total, title in
            let measured = (title as NSString).size(withAttributes: [.font: font]).width
            return total + max(36, measured.rounded(.up)) + 20
        }
        return max(contentSize.width, min(width, displayWidth - 32))
    }
}
