import CryptoKit
import Darwin
import ExportService
import FileCore
import Foundation
import QuickLookBoundary

public enum QuickLookSourceError: Error, Sendable, Equatable {
    case invalidURL
    case openFailed
    case notRegularFile
    case sourceTooLarge
    case readFailed
    case sourceChanged
    case openTimedOut
    case openBusy
}

/// A passive Quick Look reply for one system-supplied Markdown file. This
/// bounded source view remains useful when derived rendering is unavailable.
public enum QuickLookSourceFallback {
    public static let maximumSourceBytes = QuickLookSourceBudget.maximumSourceBytes
    public static let maximumHTMLBytes = QuickLookSourceBudget.maximumHTMLBytes

    public static func replyHTML(for fileURL: URL) throws -> Data {
        let selected = try openSelectedFile(fileURL)
        let bytes = try readSelectedFile(selected.fileDescriptor)
        let decoded = try FileByteDecoder.decode(bytes, maximumBytes: maximumSourceBytes)
        return html(for: decoded.text)
    }

    /// The provider opens only the selected system URL. A sandboxed worker can
    /// receive this handle without being granted the parent directory or path.
    public static func openSelectedFile(_ fileURL: URL) throws -> FileHandle {
        guard fileURL.isFileURL else { throw QuickLookSourceError.invalidURL }
        let descriptor = open(fileURL.path, O_RDONLY | O_CLOEXEC | O_NONBLOCK | O_NOFOLLOW_ANY)
        guard descriptor >= 0 else { throw QuickLookSourceError.openFailed }
        var selected = stat()
        guard fstat(descriptor, &selected) == 0 else {
            close(descriptor)
            throw QuickLookSourceError.readFailed
        }
        guard selected.st_mode & S_IFMT == S_IFREG else {
            close(descriptor)
            throw QuickLookSourceError.notRegularFile
        }
        guard selected.st_size >= 0, selected.st_size <= maximumSourceBytes else {
            close(descriptor)
            throw QuickLookSourceError.sourceTooLarge
        }
        return FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    }

    /// Called only in the isolated worker after its parent has armed a hard
    /// process deadline. Revalidate the received descriptor before reading.
    public static func replyHTML(forOpenDescriptor descriptor: Int32) throws -> Data {
        try html(for: selectedSource(forOpenDescriptor: descriptor))
    }

    /// Freeze the selected descriptor once before a worker invokes any
    /// asynchronous contributor. The returned String has no path authority.
    public static func selectedSource(forOpenDescriptor descriptor: Int32) throws -> String {
        let bytes = try readSelectedFile(descriptor)
        return try FileByteDecoder.decode(bytes, maximumBytes: maximumSourceBytes).text
    }

    /// Wrap an immutable generation's validated static fragments with the
    /// same bounded passive HTML document as the source-only path.
    public static func replyHTML(
        forSource source: String,
        contributions: [ExportDerivedContribution],
        sourceGeneration: UInt
    ) -> Data {
        html(for: source) { markdown in
            ExportService.renderPassiveMarkdownFragment(
                markdown, contributions: contributions, sourceGeneration: sourceGeneration
            )
        }
    }

    /// Publishable before Markdown parsing or any derived renderer runs. If
    /// either later stage stalls, the worker can still return this escaped,
    /// passive view of the selected source.
    public static func sourceOnlyReplyHTML(forSource source: String) -> Data {
        document(body: sourceView(source))
    }

    /// A derived snapshot may advance the published reply only when passive
    /// rendering itself succeeded within budget. The source-only fallback is
    /// already published separately by the worker.
    public static func renderedReplyHTML(
        forSource source: String,
        contributions: [ExportDerivedContribution],
        sourceGeneration: UInt
    ) -> Data? {
        htmlIfRendered(for: source) { markdown in
            ExportService.renderPassiveMarkdownFragment(
                markdown, contributions: contributions, sourceGeneration: sourceGeneration
            )
        }
    }

    /// The shared GFM parser supplies static structure. If it refuses a
    /// nonempty input or expands past the reply budget, preserve escaped
    /// authored source instead. Neither path receives a base URL.
    private static func html(for source: String) -> Data {
        html(for: source, render: ExportService.renderPassiveMarkdownFragment)
    }

    static func html(for source: String, render: (String) -> String) -> Data {
        htmlIfRendered(for: source, render: render) ?? document(body: sourceView(source))
    }

    static func htmlIfRendered(for source: String, render: (String) -> String) -> Data? {
        let rendered = render(source)
        if !rendered.isEmpty || source.isEmpty {
            let document = document(body: rendered)
            if document.count <= maximumHTMLBytes {
                return document
            }
        }
        return nil
    }

    private static func sourceView(_ source: String) -> String {
        // HTML delimiters are ASCII bytes, even when followed by a combining mark.
        // Match them directly and preserve all other UTF-8 bytes in the same pass.
        var bytes: [UInt8] = []
        bytes.reserveCapacity(source.utf8.count + "<pre>\n</pre>".utf8.count)
        bytes.append(contentsOf: "<pre>".utf8)
        // HTML drops the first line break after <pre>. Give it a disposable
        // newline when the document itself starts with LF, CR or CRLF.
        if let first = source.utf8.first, first == UInt8(ascii: "\n") || first == UInt8(ascii: "\r") {
            bytes.append(UInt8(ascii: "\n"))
        }
        for byte in source.utf8 {
            switch byte {
            case UInt8(ascii: "&"): bytes.append(contentsOf: "&amp;".utf8)
            case UInt8(ascii: "<"): bytes.append(contentsOf: "&lt;".utf8)
            case UInt8(ascii: ">"): bytes.append(contentsOf: "&gt;".utf8)
            case UInt8(ascii: "\""): bytes.append(contentsOf: "&quot;".utf8)
            case UInt8(ascii: "'"): bytes.append(contentsOf: "&#39;".utf8)
            default: bytes.append(byte)
            }
        }
        bytes.append(contentsOf: "</pre>".utf8)
        return String(decoding: bytes, as: Unicode.UTF8.self)
    }

    /// Paper and Slate supply the fixed foreground and background. Keeping
    /// the values here lets the extension render without loading app settings.
    private static let readerStylesheet = """
    :root {
      color-scheme: light dark;
      --surface: #f7f3e8;
      --ink: #353126;
      --rule: rgba(53, 49, 38, 0.24);
    }
    @media (prefers-color-scheme: dark) {
      :root {
        --surface: #25313d;
        --ink: #e5edf3;
        --rule: rgba(229, 237, 243, 0.30);
      }
    }
    body {
      margin: 0;
      padding: 16px 20px;
      background: var(--surface);
      color: var(--ink);
      font: 15px/1.55 -apple-system, sans-serif;
      overflow-wrap: anywhere;
    }
    header {
      padding-block-end: 8px;
      border-block-end: 1px solid var(--rule);
      font-weight: 600;
    }
    code, pre { font-family: ui-monospace, monospace; }
    pre {
      padding: 10px;
      border: 1px solid var(--rule);
      white-space: pre-wrap;
    }
    table { border-collapse: collapse; }
    th, td { border: 1px solid var(--rule); padding: 4px 8px; }
    blockquote { border-inline-start: 2px solid var(--rule); margin-inline: 0; padding-inline-start: 12px; }
    img, svg { max-inline-size: 100%; background: #ffffff; color: #353126; }
    """

    private static let readerStylePolicy: String = {
        let digest = Data(SHA256.hash(data: Data(readerStylesheet.utf8))).base64EncodedString()
        return "style-src 'sha256-\(digest)'; style-src-attr 'none'"
    }()

    private static func document(body: String) -> Data {
        Data("""
        <!doctype html><html><head><meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy"
              content="default-src 'none'; img-src data:; base-uri 'none'; form-action 'none';
                       \(readerStylePolicy)">
        <style>\(readerStylesheet)</style>
        </head><body><header>MostlyText</header>\(body)</body></html>
        """.utf8)
    }

    private static func readSelectedFile(_ descriptor: Int32) throws -> Data {
        var before = stat()
        guard fstat(descriptor, &before) == 0 else { throw QuickLookSourceError.readFailed }
        guard before.st_mode & S_IFMT == S_IFREG else { throw QuickLookSourceError.notRegularFile }
        guard before.st_size >= 0, before.st_size <= maximumSourceBytes else {
            throw QuickLookSourceError.sourceTooLarge
        }

        let bytes = try readExactly(descriptor, count: Int(before.st_size))

        var after = stat()
        guard fstat(descriptor, &after) == 0 else { throw QuickLookSourceError.readFailed }
        guard sameFileSnapshot(before, after) else { throw QuickLookSourceError.sourceChanged }
        return bytes
    }

    private static func readExactly(_ descriptor: Int32, count expected: Int) throws -> Data {
        var bytes = Data(count: expected)
        if expected > 0 {
            try bytes.withUnsafeMutableBytes { buffer in
                guard let base = buffer.baseAddress else { throw QuickLookSourceError.readFailed }
                var offset = 0
                while offset < expected {
                    let count = readRetry(descriptor, base.advanced(by: offset), expected - offset)
                    guard count >= 0 else { throw QuickLookSourceError.readFailed }
                    guard count > 0 else { throw QuickLookSourceError.sourceChanged }
                    offset += count
                }
            }
        }
        var extra: UInt8 = 0
        let extraCount = readRetry(descriptor, &extra, 1)
        guard extraCount >= 0 else { throw QuickLookSourceError.readFailed }
        guard extraCount == 0 else { throw QuickLookSourceError.sourceChanged }
        return bytes
    }

    private static func sameFileSnapshot(_ before: stat, _ after: stat) -> Bool {
        before.st_dev == after.st_dev
            && before.st_ino == after.st_ino
            && before.st_mode == after.st_mode
            && before.st_size == after.st_size
            && before.st_mtimespec.tv_sec == after.st_mtimespec.tv_sec
            && before.st_mtimespec.tv_nsec == after.st_mtimespec.tv_nsec
            && before.st_ctimespec.tv_sec == after.st_ctimespec.tv_sec
            && before.st_ctimespec.tv_nsec == after.st_ctimespec.tv_nsec
    }

    private static func readRetry(_ descriptor: Int32, _ buffer: UnsafeMutableRawPointer, _ count: Int) -> Int {
        while true {
            let result = Darwin.read(descriptor, buffer, count)
            if result < 0, errno == EINTR {
                continue
            }
            return result
        }
    }
}
