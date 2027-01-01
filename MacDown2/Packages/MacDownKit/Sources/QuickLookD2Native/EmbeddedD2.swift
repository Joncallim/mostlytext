import Darwin
import Foundation

/// The Go runtime stays out of the listener and the child's first complete snapshot.
/// Library validation remains enabled. Never search by name or consult document paths.
@MainActor
enum EmbeddedD2 {
    typealias Render = @convention(c) (
        UnsafeMutablePointer<CChar>?, CInt, UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?,
        UnsafeMutablePointer<CInt>?
    ) -> CInt

    /// Retain the reference until this one-shot child exits. Go cannot be safely unloaded.
    static let render: Render? = {
        guard CommandLine.arguments.dropFirst().elementsEqual(["--source-worker"]),
              Bundle.main.bundleIdentifier == "app.mostlytext.MostlyText.QuickLook.Worker",
              let url = executable(in: Bundle.main.bundleURL),
              let handle = dlopen(url.path, RTLD_NOW | RTLD_LOCAL | RTLD_FIRST),
              let entry = dlsym(handle, "MostlyTextQuickLookRenderD2") else { return nil }
        return unsafeBitCast(entry, to: Render.self)
    }()

    static func executable(in worker: URL) -> URL? {
        let file = worker.resolvingSymlinksInPath()
            .appendingPathComponent("Contents/Frameworks/MostlyTextQuickLookD2.framework")
            .appendingPathComponent("Versions/A/MostlyTextQuickLookD2")
        guard file.isFileURL, file.resolvingSymlinksInPath().path == file.path,
              (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { return nil }
        return file
    }
}
