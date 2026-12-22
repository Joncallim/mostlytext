import FileCore
import Foundation
import Themes

/// Theme data keeps its authored name. Only these two descriptive built-in
/// choices need translated labels in the app's theme pickers and menu.
enum ThemePickerDisplayName {
    static func name(for theme: Theme, bundle: Bundle = .main, locale: Locale = .current) -> String {
        guard theme.id == "high-contrast-light" || theme.id == "high-contrast-dark" else {
            return theme.name
        }
        let bundle = ViewLocalizationBundle.resolve(locale: locale, in: bundle)
        return switch theme.id {
        case "high-contrast-light":
            String(localized: "High Contrast Light", bundle: bundle, locale: locale)
        case "high-contrast-dark":
            String(localized: "High Contrast Dark", bundle: bundle, locale: locale)
        default: theme.name
        }
    }

    /// Only the proposed name is localized. Once stored it belongs to the user.
    static func copyName(
        for theme: Theme, existing: Set<String>, bundle: Bundle = .main, locale: Locale
    ) -> String {
        let label = name(for: theme, bundle: bundle, locale: locale)
        let localized = ViewLocalizationBundle.resolve(locale: locale, in: bundle)
        let suffix = " " + String(localized: "Copy", bundle: localized, locale: locale)
        let fallback = String(localized: "Custom Theme", bundle: localized, locale: locale)
        for number in 1 ... 257 {
            let ending = suffix + (number == 1 ? "" : " \(number)")
            var base = label
            while !base.isEmpty, (base + ending).unicodeScalars.count > 80 {
                base.removeLast()
            }
            base = base.trimmingCharacters(in: .whitespaces)
            let candidate = (base.isEmpty ? fallback : base) + ending
            if !existing.contains(candidate) {
                return candidate
            }
        }
        return fallback
    }

    static func menuName(
        for theme: Theme, selectedID: String, bundle: Bundle = .main, locale: Locale = .current
    ) -> String {
        (selectedID == theme.id ? "✓ " : "    ") + name(for: theme, bundle: bundle, locale: locale)
    }
}
