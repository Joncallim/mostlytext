import FileCore
import Foundation

/// Resolve known app failures in the view language. Renderer diagnostics stay literal.
enum DiagramFailurePresentation: Sendable {
    case noPreviewImage
    case timedOut
    case sourceTooLarge
    case outputTooLarge(byteCount: Int)
    case rendererUnavailable
    case literal(String)

    /// Eligibility comes from typed renderer errors, never message text.
    /// Unavailability can include a fixed renderer limit. Only the user
    /// decides whether to repeat a request.
    var offersRetry: Bool {
        switch self {
        case .timedOut, .rendererUnavailable: true
        case .literal, .noPreviewImage, .sourceTooLarge, .outputTooLarge: false
        }
    }

    func message(bundle: Bundle = .main, locale: Locale = .current) -> String {
        let bundle = ViewLocalizationBundle.resolve(locale: locale, in: bundle)
        return switch self {
        case let .literal(message):
            message
        case .noPreviewImage:
            String(localized: "no preview image was produced", bundle: bundle, locale: locale)
        case .timedOut:
            String(localized: "rendering timed out", bundle: bundle, locale: locale)
        case .sourceTooLarge:
            String(localized: "diagram source too large", bundle: bundle, locale: locale)
        case let .outputTooLarge(byteCount):
            String(localized: "rendered output too large (\(byteCount) bytes)", bundle: bundle, locale: locale)
        case .rendererUnavailable:
            String(localized: "renderer unavailable", bundle: bundle, locale: locale)
        }
    }
}
