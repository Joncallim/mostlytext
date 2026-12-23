import AppKit
import AppSettings
import SwiftUI

struct EditorSettingsPane: View {
    @Environment(\.appSettings) private var appSettings

    static func fontChoices(installed: [String], selected: String) -> [String] {
        Set(installed + [FontDescriptor.systemMonospacedDefault.familyName, selected]).sorted()
    }

    var body: some View {
        if let appSettings {
            EditorSettingsForm(appSettings: appSettings)
        } else {
            ContentUnavailableView("Settings Unavailable", systemImage: "gearshape")
        }
    }
}

private struct EditorSettingsForm: View {
    @Bindable var appSettings: AppSettingsModel

    /// SF Mono may be available only as the system monospaced font. Keep
    /// that option and the saved selection even on a different Mac.
    private var fontPicker: some View {
        let selected = appSettings.editor.font.familyName
        let installed = NSFontManager.shared.availableFontFamilies
        let unavailable = selected != FontDescriptor.systemMonospacedDefault.familyName &&
            !installed.contains(selected)
        return Picker("Family", selection: $appSettings.editor.font.familyName) {
            ForEach(EditorSettingsPane.fontChoices(installed: installed, selected: selected), id: \.self) { family in
                if unavailable, family == selected {
                    Text("Saved font unavailable").tag(family)
                } else {
                    Text(verbatim: family).tag(family)
                }
            }
        }
    }

    var body: some View {
        Form {
            Section("Font") {
                fontPicker
                Stepper(
                    "Size: \(Int(appSettings.editor.font.size))pt",
                    value: $appSettings.editor.font.size,
                    in: 9 ... 36,
                    step: 1
                )
            }

            Section("Layout") {
                Toggle("Wrap lines", isOn: $appSettings.editor.wrapsLines)
                Toggle("Show invisible characters", isOn: $appSettings.editor.showsInvisibles)
                Toggle("Show status bar", isOn: $appSettings.editor.showsStatusBar)
                Stepper(
                    "Indent width: \(appSettings.editor.indentationWidth) spaces",
                    value: $appSettings.editor.indentationWidth,
                    in: 1 ... 8
                )
            }

            Section("Editing Assists") {
                Toggle("Enable editing assists", isOn: $appSettings.editor.assistsEnabled)
                    .help("Markdown-aware assists below. Applies to Markdown documents only.")

                Toggle(
                    "Continue lists, quotes, and indentation on Return",
                    isOn: $appSettings.editor.continuesMarkdownPrefixes
                )
                .disabled(!appSettings.editor.assistsEnabled)

                Toggle(
                    "Auto-pair brackets and Markdown delimiters",
                    isOn: $appSettings.editor.completesMatchingCharacters
                )
                .disabled(!appSettings.editor.assistsEnabled)

                Toggle("Insert spaces for Tab", isOn: $appSettings.editor.convertsTabsToSpaces)
                    .disabled(!appSettings.editor.assistsEnabled)

                Toggle("Smart Home key", isOn: $appSettings.editor.smartHome)
                    .disabled(!appSettings.editor.assistsEnabled)

                Toggle(
                    "Auto-increment ordered list numbers",
                    isOn: $appSettings.editor.autoIncrementOrderedLists
                )
                .disabled(!appSettings.editor.assistsEnabled)
            }
        }
        .formStyle(.grouped)
        .padding()
    }
}
