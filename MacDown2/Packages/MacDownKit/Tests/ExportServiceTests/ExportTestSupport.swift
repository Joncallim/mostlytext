@testable import ExportService
import Foundation
import Testing
import Themes

/// Shared test helpers for the ExportService test suite.
enum ExportTestSupport {
    /// Match the whole warning in the export bundle's language. A partial
    /// English sentence can disappear even when the warning is present.
    static func sourceFallbackWarning(count: Int) -> ExportDiagnostic {
        ExportDiagnostic(
            severity: .warning,
            message: String(localized: """
            \(count) math or diagram fragment(s) sit inside a link, reference definition or HTML construct \
            and cannot be placed there; they are exported as their source text
            """, bundle: .module)
        )
    }

    static func lightTheme() -> Theme {
        BundledThemes.light
    }

    static func makeTempDirectory(_: String = #function) throws -> URL {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("ExportServiceTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    /// Writes a small PNG-looking payload to `relativePath` under `directory`
    /// and returns the directory + the file URL.
    @discardableResult
    static func writeFixture(
        named relativePath: String,
        in directory: URL,
        bytes: Data
    ) throws -> URL {
        let fileURL = directory.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try bytes.write(to: fileURL)
        return fileURL
    }
}
