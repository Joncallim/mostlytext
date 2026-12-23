import Darwin
import Foundation
import QuickLookSource

guard CommandLine.arguments.count == 2 else { exit(3) }
/// The parent must distinguish process admission from the actual FIFO
/// operation. Announce readiness before any access to the selected path.
var ready: UInt8 = 0x52
guard Darwin.write(STDOUT_FILENO, &ready, 1) == 1 else { exit(4) }
let start = ContinuousClock.now
let file = URL(fileURLWithPath: CommandLine.arguments[1])
do {
    _ = try await QuickLookSourceFallback.replyHTML(for: file)
    exit(1)
} catch QuickLookSourceError.notRegularFile {
    exit(start.duration(to: .now) < .seconds(2) ? 0 : 5)
} catch {
    exit(2)
}
