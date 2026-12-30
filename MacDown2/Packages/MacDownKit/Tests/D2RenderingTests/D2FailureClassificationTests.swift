@testable import D2Rendering
import DiagramsD2
import Testing

@Suite("D2 failure classification")
struct D2FailureClassificationTests {
    @Test func onlyAnActualCompileDiagnosticBlamesAuthoredSyntax() {
        #expect(D2WebRenderer.failure(for: nil, phase: "compile") == .rendererUnavailable)
        #expect(D2WebRenderer.failure(for: " \n", phase: "compile") == .rendererUnavailable)
        #expect(D2WebRenderer.failure(for: "unexpected token", phase: "compile") ==
            .invalidSyntax("unexpected token"))
        #expect(D2WebRenderer.failure(for: "failed to dagre layout: stack overflow", phase: "compile") ==
            .rendererUnavailable)
        #expect(D2WebRenderer.failure(for: "runtime failed", phase: "render") == .rendererUnavailable)
    }

    @Test func compilerReportsShowEveryLiteralDiagnosticWithoutTheTransportFields() {
        // Exact payload from the installed app's Export alert on Left -> Right.
        let one = #"[{"range":"index,0:0:0-0:4:4","errmsg":"index:1:1: reserved field \"Left\" must have a value"}]"#
        let two = #"[{"range":"a","errmsg":"index:1:3: x → y"},{"range":"b","errmsg":"index:2:5: \"途中\""}]"#
        #expect(D2WebRenderer.failure(for: one, phase: "compile") ==
            .invalidSyntax(#"index:1:1: reserved field "Left" must have a value"#))
        #expect(D2WebRenderer.failure(for: two, phase: "compile") ==
            .invalidSyntax("index:1:3: x → y\nindex:2:5: \"途中\""))
        #expect(D2WebRenderer.failure(for: one, phase: "render") == .rendererUnavailable)
        #expect(D2WebRenderer.failure(for: one, phase: nil) == .rendererUnavailable)
    }

    @Test func unknownOrIncompleteReportsAreLeftIntact() {
        let reports = [
            "[]", "literal [a] \r\n", "[broken", #"[{"errmsg":"only"}]"#,
            #"[{"range":"a","errmsg":"text"},{"range":"b","errmsg":" "}]"#,
            #"[{"range":"a","errmsg":"text"},{"missing":true}]"#,
            #"[{"range":"a","errmsg":"text","new":"detail"}]"#,
            #"[{"range":"a","errmsg":"text"},{"range":"b","errmsg":null}]"#,
        ]
        for report in reports {
            #expect(D2WebRenderer.failure(for: report, phase: "compile") == .invalidSyntax(report))
        }
    }
}
