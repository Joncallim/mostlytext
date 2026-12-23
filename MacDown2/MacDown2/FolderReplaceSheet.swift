import AppKit
import FileCore
import Observation

/// Only the button in the originating window may present a sheet. Keeping
/// presentation separate from the model also prevents a search refresh
/// from ending a sheet inside a SwiftUI layout transaction.
@MainActor
enum FolderReplaceSheet {
    static func present(for model: FolderSearchModel, in window: NSWindow?, locale: Locale) {
        guard let window, window.isVisible, window.attachedSheet == nil,
              model.isReplaceVisible, !model.isConfirmingReplace else { return }
        model.requestReplace()
        guard let review = model.replaceConfirmation else { return }
        let id = review.id
        let count = FolderSearchCountCopy.confirmation(
            matches: review.plans.reduce(0) { $0 + $1.matches.count },
            files: review.plans.count
        )
        let bundle = ViewLocalizationBundle.resolve(locale: locale, in: .main)
        let alert = NSAlert()
        alert.messageText = count.message(locale: locale)
        alert.informativeText = String(
            localized:
            "This rewrites the files on disk and cannot be undone. Files open with unsaved changes are skipped.",
            bundle: bundle, locale: locale
        )
        let cancel = alert.addButton(withTitle: String(localized: "Cancel", bundle: bundle, locale: locale))
        cancel.keyEquivalent = "\u{1b}"
        let replace = alert.addButton(withTitle: String(localized: "Replace", bundle: bundle, locale: locale))
        replace.hasDestructiveAction = true
        replace.keyEquivalent = ""
        replace.setAccessibilityIdentifier("folderReplaceConfirm")

        // Invalidation revokes the model's authority synchronously. Schedule
        // only dismissal, and never touch a later or unrelated sheet.
        let sheet = alert.window
        withObservationTracking {
            _ = model.replaceConfirmation
        } onChange: { [weak window, weak sheet] in
            Task { @MainActor in
                guard let window, let sheet, window.attachedSheet === sheet else { return }
                window.endSheet(sheet, returnCode: .cancel)
            }
        }
        alert.beginSheetModal(for: window) { [weak model, weak window] response in
            guard let model, model.replaceConfirmation?.id == id else { return }
            if response == .alertSecondButtonReturn, window?.isVisible == true {
                model.confirmReplace(id)
            } else {
                model.dismissReplace(id)
            }
        }
    }
}
