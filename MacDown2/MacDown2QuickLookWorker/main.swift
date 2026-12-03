import Darwin
import Foundation
import OSLog
import QuickLookBoundary
import QuickLookSource
import Security

private let protocolTrace = Logger(subsystem: "app.mostlytext.quicklook.worker", category: "protocol")
private let maximumOutputBytes = QuickLookSourceBudget.maximumHTMLBytes

private func hasRequiredSandbox() -> Bool {
    guard let task = SecTaskCreateFromSelf(nil) else { return false }
    let sandbox = SecTaskCopyValueForEntitlement(task, "com.apple.security.app-sandbox" as CFString, nil) as? Bool
    let network = SecTaskCopyValueForEntitlement(task, "com.apple.security.network.client" as CFString, nil)
    // Internal WebKit cannot load its process in the installed sandbox without
    // this grant. The bundled harness CSP and navigation policy still refuse
    // document-driven remote resources.
    return sandbox == true && (network as? Bool) == true
}

private func writeAll(_ descriptor: Int32, bytes: Data) -> Bool {
    bytes.withUnsafeBytes { buffer in
        guard let base = buffer.baseAddress else { return bytes.isEmpty }
        var offset = 0
        while offset < buffer.count {
            let count = Darwin.write(descriptor, base.advanced(by: offset), buffer.count - offset)
            if count < 0, errno == EINTR {
                continue
            }
            guard count > 0 else { return false }
            offset += count
        }
        return true
    }
}

private func publishDerived(_ bytes: Data, descriptor: Int32, marker: UInt8) {
    guard ftruncate(descriptor, 0) == 0,
          lseek(descriptor, 0, SEEK_SET) == 0,
          writeAll(descriptor, bytes: bytes),
          writeAll(6, bytes: Data([marker]))
    else { Darwin._exit(1) }
}

@MainActor
private final class DerivedReplyState {
    var completed = false
    var nextDescriptor: Int32 = 5
}

private func sourceWorkerMain() -> Never {
    protocolTrace.notice("Source child entered at \(ProcessInfo.processInfo.systemUptime)")
    // The service also kills/reaps this exact child at three seconds. This
    // independent in-child guard prevents an orphaned blocked read if the
    // service itself disappears after spawning it.
    let watchdogReady = DispatchSemaphore(value: 0)
    let expires = ProcessInfo.processInfo.systemUptime + 3.5
    Thread.detachNewThread {
        watchdogReady.signal()
        let remaining = expires - ProcessInfo.processInfo.systemUptime
        if remaining > 0 {
            Thread.sleep(forTimeInterval: remaining)
        }
        Darwin._exit(124)
    }
    guard watchdogReady.wait(timeout: .now() + .milliseconds(200)) == .success else {
        Darwin._exit(125)
    }
    guard hasRequiredSandbox(), CommandLine.arguments.count == 2,
          lseek(3, 0, SEEK_SET) == 0,
          let source = try? QuickLookSourceFallback.selectedSource(forOpenDescriptor: 3)
    else { Darwin._exit(1) }
    let fallback = QuickLookSourceFallback.sourceOnlyReplyHTML(forSource: source)
    guard fallback.count <= maximumOutputBytes,
          writeAll(4, bytes: fallback),
          writeAll(6, bytes: Data([0x46]))
    else { Darwin._exit(1) }
    protocolTrace.notice("Fallback marker stored at \(ProcessInfo.processInfo.systemUptime)")
    // The escaped source and marker are immutable before GFM parsing or any
    // technical renderer starts. Ordinary GFM is the first derived snapshot.
    guard Thread.isMainThread else { Darwin._exit(1) }
    let state = MainActor.assumeIsolated { DerivedReplyState() }
    let publishDeadline = expires - 0.75
    Task { @MainActor in
        await DerivedMathReply.render(
            source, publishDeadline: publishDeadline, onSnapshot: { snapshot in
                guard snapshot.count <= maximumOutputBytes else { return false }
                let descriptor = state.nextDescriptor
                publishDerived(snapshot, descriptor: descriptor, marker: descriptor == 5 ? 0x44 : 0x47)
                protocolTrace.notice("Derived marker stored at \(ProcessInfo.processInfo.systemUptime)")
                state.nextDescriptor = descriptor == 5 ? 7 : 5
                return true
            }
        )
        state.completed = true
    }
    while ProcessInfo.processInfo.systemUptime < publishDeadline,
          !MainActor.assumeIsolated({ state.completed }) {
        RunLoop.main.run(until: Date().addingTimeInterval(0.01))
    }
    protocolTrace.notice("Source child finished at \(ProcessInfo.processInfo.systemUptime)")
    Darwin._exit(0)
}

if CommandLine.arguments.count > 1 {
    guard CommandLine.arguments == [CommandLine.arguments[0], "--source-worker"] else { Darwin._exit(126) }
    sourceWorkerMain()
}

private final class WorkAdmission: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    func claim() -> Bool {
        lock.withLock {
            guard count < 2 else { return false }
            count += 1
            return true
        }
    }

    func release() {
        lock.withLock { count -= 1 }
    }
}

private let admission = WorkAdmission()

private final class SourceReply: @unchecked Sendable {
    private let send: (NSData?, NSNumber) -> Void

    init(_ send: @escaping (NSData?, NSNumber) -> Void) {
        self.send = send
    }

    func finish(_ data: Data?, status: QuickLookWorkerStatus) {
        send(data as NSData?, NSNumber(value: status.rawValue))
    }
}

private final class SourceHandler: NSObject, QuickLookWorkerProtocol {
    func renderSource(_ selectedFile: FileHandle,
                      withReply reply: @escaping (NSData?, NSNumber) -> Void) {
        protocolTrace.notice("Worker received request at \(ProcessInfo.processInfo.systemUptime)")
        guard hasRequiredSandbox(), admission.claim() else {
            reply(nil, NSNumber(value: QuickLookWorkerStatus.refused.rawValue))
            return
        }
        let retained = selectedFile
        let completion = SourceReply(reply)
        Thread.detachNewThread {
            defer { admission.release() }
            let result = SourceProcess.run(selectedDescriptor: retained.fileDescriptor)
            protocolTrace.notice("Worker sending status \(result.status.rawValue), bytes \(result.data?.count ?? 0), at \(ProcessInfo.processInfo.systemUptime)")
            completion.finish(result.data, status: result.status)
        }
    }
}

private final class BootstrapListener: NSObject, NSXPCListenerDelegate {
    func listener(_: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.exportedInterface = NSXPCInterface(with: QuickLookWorkerProtocol.self)
        connection.exportedObject = SourceHandler()
        connection.resume()
        return true
    }
}

private let delegate = BootstrapListener()
private let listener = NSXPCListener.service()
listener.delegate = delegate
listener.resume()
