import Foundation
@testable import MarkdownEngine
import Testing

@MainActor
struct ParsePreparationTests {
    private let large = String(repeating: "ab\r\n", count: 25000)

    @Test func aLargeEditCanStartBeforePublicationAndBeRevoked() async throws {
        let spy = ParseSpy()
        // A deliberately long interval separates permission to compute from
        // permission to publish. A real parse is not needed to prove the order.
        let session = MarkdownParseSession(engine: spy, debounce: .seconds(30))
        _ = await session.parseNow(large)
        session.textDidChange(large + "a")
        await Fixtures.wait(timeout: .seconds(2)) { await spy.calls.count == 2 }
        #expect(await spy.calls.map(\.revision) == [1, 2])
        #expect(session.publishedText == large)
        #expect(session.document?.revision == 1)
        #expect(session.isParsing)

        session.textDidChange(large + "ab")
        session.setOptions(MarkdownParseOptions(blockDirectives: true))
        try await Task.sleep(for: .milliseconds(150))
        #expect(await spy.calls.count == 2, "Never speculate on each character of the same burst")
        let latest = await session.parseNow("small")
        #expect(latest?.revision == 5)
        #expect(latest?.options.blockDirectives == true)
        await Fixtures.wait(timeout: .seconds(2)) { await !session.isParsing }
        #expect(!session.isParsing)
        #expect(session.completedParseCount == 2)
        #expect(session.publishedText == "small")
        #expect(session.document?.revision == 5)
    }

    @Test func aFailedPreparationCannotStartOneParsePerKeystroke() async throws {
        struct Rejected: Error {}
        let spy = ParseSpy()
        await spy.stub(2, with: .failure(Rejected()))
        let session = MarkdownParseSession(engine: spy, debounce: .seconds(30))
        _ = await session.parseNow(large)
        session.textDidChange(large + "a")
        await Fixtures.wait(timeout: .seconds(2)) { await spy.calls.count == 2 }
        try await Task.sleep(for: .milliseconds(100))
        #expect(session.isParsing)
        session.textDidChange(large + "ab")
        try await Task.sleep(for: .milliseconds(120))
        #expect(await spy.calls.count == 2)
        session.cancelPending()
        await Fixtures.wait(timeout: .seconds(2)) { await !session.isParsing }
        #expect(!session.isParsing)
        #expect(session.publishedText == large)
        #expect(session.document?.revision == 1)
        #expect(session.completedParseCount == 1)
    }

    @Test func cancellationRevokesAPreparedResultAndDoesNotDisableTheNextBurst() async {
        let spy = ParseSpy()
        let session = MarkdownParseSession(engine: spy, debounce: .seconds(30))
        _ = await session.parseNow(large)
        for iteration in 1 ... 2 {
            session.textDidChange(large + String(iteration))
            await Fixtures.wait(timeout: .seconds(2)) { await spy.calls.count == 1 + iteration }
            #expect(await spy.calls.count == 1 + iteration)
            session.cancelPending()
            await Fixtures.wait(timeout: .seconds(2)) { await !session.isParsing }
            #expect(!session.isParsing)
            #expect(session.publishedText == large)
            #expect(session.document?.revision == 1)
        }
    }

    @Test func bothIsolatedAndCoalescedEditsObserveTheFullPublicationDelay() async throws {
        let spy = ParseSpy()
        let delay = Duration.milliseconds(100)
        let session = MarkdownParseSession(engine: spy, debounce: delay)
        _ = await session.parseNow(large)
        for index in 1 ... 3 {
            let value = large + "cafe\u{301}\(index)"
            if index == 2 {
                for key in 1 ... 20 {
                    session.textDidChange(large + String(key))
                }
            }
            let start = ContinuousClock.now
            session.textDidChange(value)
            await Fixtures.wait(timeout: .seconds(5)) { await !session.isParsing }
            #expect(!session.isParsing)
            #expect(ContinuousClock.now - start >= delay)
            let text = try #require(session.publishedText)
            #expect(text.utf8.elementsEqual(value.utf8))
            #expect(session.document?.body.utf8.elementsEqual(value.utf8) == true)
            #expect(session.completedParseCount == index + 1)
            #expect(await spy.calls.count == index + 1)
        }
    }
}
