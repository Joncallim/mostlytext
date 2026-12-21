import Darwin
import Foundation
import QuickLookBoundary
import Testing

/// Compiles the shipping worker process controller into the app test bundle.
/// The fake child isolates deadline and descriptor behavior from XPC/Finder.
@Suite("Quick Look worker process boundary", .serialized)
struct QuickLookSourceProcessTests {
    @Test func inheritedSelectedDescriptorAndOutputDescriptorWork() throws {
        let fixture = try QuickLookSourceProcessFixture(mode: .echo)
        defer { fixture.remove() }
        let result = fixture.run()
        #expect(result.status == .complete)
        #expect(try String(data: #require(result.data), encoding: .utf8)
            == "<html><body># selected</body></html>")
    }

    @Test(.timeLimit(.minutes(1)))
    func blockedChildIsKilledReapedAndReturnsAtDeadline() throws {
        let fixture = try QuickLookSourceProcessFixture(mode: .sleep)
        defer { fixture.remove() }

        let started = ProcessInfo.processInfo.systemUptime
        let result = fixture.run()
        let elapsed = ProcessInfo.processInfo.systemUptime - started
        #expect(result.status == .timedOut)
        #expect(result.data == nil)
        #expect(elapsed >= 2.9 && elapsed < 5.0)
        let pid = try #require(Int32(String(contentsOf: fixture.pidFile, encoding: .utf8)))
        let reapDeadline = ProcessInfo.processInfo.systemUptime + 1.0
        while ProcessInfo.processInfo.systemUptime < reapDeadline {
            if kill(pid, 0) == -1, errno == ESRCH {
                break
            }
            Thread.sleep(forTimeInterval: 0.01)
        }
        var status: Int32 = 0
        let waited = Darwin.waitpid(pid, &status, WNOHANG)
        let waitError = errno
        #expect(waited == -1 && waitError == ECHILD, "The timed-out child was not reaped")
    }

    @Test(.timeLimit(.minutes(1)))
    func timedOutDerivedWorkReturnsOnlyCompletedSourceFallback() throws {
        let fixture = try QuickLookSourceProcessFixture(mode: .fallbackThenPartialDerived)
        defer { fixture.remove() }
        let started = ProcessInfo.processInfo.systemUptime
        let result = fixture.run()
        let elapsed = ProcessInfo.processInfo.systemUptime - started
        #expect(result.status == .complete)
        #expect(try String(data: #require(result.data), encoding: .utf8)
            == "<html><body># selected</body></html>")
        #expect(elapsed >= 2.9 && elapsed < 5.0)
        let pid = try #require(Int32(String(contentsOf: fixture.pidFile, encoding: .utf8)))
        let reapDeadline = ProcessInfo.processInfo.systemUptime + 1.0
        while ProcessInfo.processInfo.systemUptime < reapDeadline {
            if kill(pid, 0) == -1, errno == ESRCH {
                break
            }
            Thread.sleep(forTimeInterval: 0.01)
        }
        var status: Int32 = 0
        let waited = Darwin.waitpid(pid, &status, WNOHANG)
        #expect(waited == -1 && errno == ECHILD, "The fallback child was not reaped")
    }

    @Test func childWaitReservesDeliveryTimeWithoutExtendingEitherLimit() {
        #expect(QuickLookSourceBudget.replyTimeout == 4)
        #expect(SourceProcess.childDeadline(replyByUptime: 104, now: 100) == 103)
        #expect(SourceProcess.childDeadline(replyByUptime: 104, now: 100.75) == 103.75)
        #expect(SourceProcess.childDeadline(replyByUptime: 104, now: 103) == 103.75)
        #expect(SourceProcess.childDeadline(replyByUptime: 104, now: 103.75) == nil)
        #expect(SourceProcess.childDeadline(replyByUptime: 200, now: 100) == 103)
    }

    @Test func exhaustedAndInvalidBudgetsRefuseWorkBeforeSpawning() throws {
        let fixture = try QuickLookSourceProcessFixture(mode: .sleep)
        defer { fixture.remove() }
        let now = ProcessInfo.processInfo.systemUptime
        for deadline in [now - 1, now + 0.25, .infinity, -.infinity, .nan] {
            let result = fixture.run(replyByUptime: deadline)
            #expect(result.status == .timedOut)
            #expect(result.data == nil)
            #expect(!FileManager.default.fileExists(atPath: fixture.pidFile.path))
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func delayedServiceReturnsOnlyCompleteSnapshotsBeforeTheProviderExpires() throws {
        for mode in [QuickLookSourceProcessFixture.Mode.fallbackThenPartialDerived, .mathThenBlockedDiagram] {
            let fixture = try QuickLookSourceProcessFixture(mode: mode)
            defer { fixture.remove() }
            // Model a cold start without depending on the host to reproduce one.
            let providerStarted = ProcessInfo.processInfo.systemUptime - 3
            let replyBy = providerStarted + 4
            let result = fixture.run(replyByUptime: replyBy)
            let finished = ProcessInfo.processInfo.systemUptime
            #expect(finished < replyBy)
            #expect(result.status == .complete)
            let completed = mode == .fallbackThenPartialDerived ? "# selected" : "completed math"
            #expect(try String(data: #require(result.data), encoding: .utf8)
                == "<html><body>\(completed)</body></html>")
        }
    }

    @Test func completedDerivedReplyIsPreferredOnlyAfterItsMarker() throws {
        let fixture = try QuickLookSourceProcessFixture(mode: .completedDerived)
        defer { fixture.remove() }
        let result = fixture.run()
        #expect(result.status == .complete)
        #expect(try String(data: #require(result.data), encoding: .utf8)
            == "<html><body>derived</body></html>")
    }

    @Test(.timeLimit(.minutes(1)))
    func completedMathSurvivesBlockedDiagramAndPartialCombinedReply() throws {
        let fixture = try QuickLookSourceProcessFixture(mode: .mathThenBlockedDiagram)
        defer { fixture.remove() }
        let started = ProcessInfo.processInfo.systemUptime
        let result = fixture.run()
        let elapsed = ProcessInfo.processInfo.systemUptime - started
        #expect(result.status == .complete)
        #expect(try String(data: #require(result.data), encoding: .utf8)
            == "<html><body>completed math</body></html>")
        #expect(elapsed >= 2.9 && elapsed < 5.0)
    }

    @Test func completedCombinedReplySupersedesStagedMath() throws {
        let fixture = try QuickLookSourceProcessFixture(mode: .completedCombined)
        defer { fixture.remove() }
        let result = fixture.run()
        #expect(result.status == .complete)
        #expect(try String(data: #require(result.data), encoding: .utf8)
            == "<html><body>math and graph</body></html>")
    }

    @Test(.timeLimit(.minutes(1)))
    func completedDiagramsSurviveBlockedLaterFence() throws {
        let fixture = try QuickLookSourceProcessFixture(mode: .diagramThenBlockedDiagram)
        defer { fixture.remove() }
        let result = fixture.run()
        #expect(result.status == .complete)
        #expect(try String(data: #require(result.data), encoding: .utf8)
            == "<html><body>two diagrams</body></html>")
    }
}

private struct QuickLookSourceProcessFixture {
    enum Mode {
        case echo, sleep, fallbackThenPartialDerived, completedDerived
        case mathThenBlockedDiagram, completedCombined, diagramThenBlockedDiagram
    }

    let directory: URL
    let executable: URL
    let pidFile: URL
    let selected: FileHandle

    init(mode: Mode) throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("mostlytext-ql-process-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        executable = directory.appendingPathComponent("MostlyTextQuickLookWorker")
        pidFile = directory.appendingPathComponent("child.pid")
        let script = switch mode {
        case .echo:
            "#!/bin/sh\nIFS= read -r line <&3\nprintf '<html><body>%s</body></html>' \"$line\" >&4\n"
                + "printf F >&6\n"
        case .sleep:
            "#!/bin/sh\nprintf '%s' \"$$\" > '\(pidFile.path)'\nexec /bin/sleep 60\n"
        case .fallbackThenPartialDerived:
            "#!/bin/sh\nIFS= read -r line <&3\nprintf '<html><body>%s</body></html>' \"$line\" >&4\n"
                + "printf F >&6\nprintf '<html>partial derived' >&5\n"
                + "printf '%s' \"$$\" > '\(pidFile.path)'\nexec /bin/sleep 60\n"
        case .completedDerived:
            "#!/bin/sh\nIFS= read -r line <&3\nprintf '<html><body>%s</body></html>' \"$line\" >&4\n"
                + "printf F >&6\nprintf '<html><body>derived</body></html>' >&5\nprintf D >&6\n"
        case .mathThenBlockedDiagram:
            "#!/bin/sh\nprintf '<html><body># selected</body></html>' >&4\nprintf F >&6\n"
                + "printf '<html><body>completed math</body></html>' >&5\nprintf D >&6\n"
                + "printf '<html>partial combined' >&7\nexec /bin/sleep 60\n"
        case .completedCombined:
            "#!/bin/sh\nprintf '<html><body># selected</body></html>' >&4\nprintf F >&6\n"
                + "printf '<html><body>completed math</body></html>' >&5\nprintf D >&6\n"
                + "printf '<html><body>math and graph</body></html>' >&7\nprintf G >&6\n"
        case .diagramThenBlockedDiagram:
            "#!/bin/sh\nprintf '<html><body># selected</body></html>' >&4\nprintf F >&6\n"
                + "printf '<html><body>first diagram</body></html>' >&5\nprintf D >&6\n"
                + "printf '<html><body>two diagrams</body></html>' >&7\nprintf G >&6\n"
                + "printf '<html>partial third diagram' >&5\nexec /bin/sleep 60\n"
        }
        try script.write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        let input = directory.appendingPathComponent("selected.md")
        try Data("# selected\n".utf8).write(to: input)
        selected = try FileHandle(forReadingFrom: input)
    }

    func run(replyByUptime: TimeInterval = ProcessInfo.processInfo.systemUptime + QuickLookSourceBudget.replyTimeout)
        -> SourceProcess.Result {
        SourceProcess.run(selectedDescriptor: selected.fileDescriptor, replyByUptime: replyByUptime,
                          executable: executable)
    }

    func remove() {
        try? selected.close()
        try? FileManager.default.removeItem(at: directory)
    }
}
