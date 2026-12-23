# Reduce the delay between an edit and the visible Markdown preview

In the ordinary Release app on a disposable Mac, a change near the end
of the 1 MiB editor fixture took over a second to appear in both panes.
All six edits eventually rendered the expected result. The virtual
display adds transport latency. The cost of holding up input on the
main thread is independently measurable.

## Scope of this repair

A timing sample during a single edit led from the view into
`MarkdownParseSession.lastText` and the generated Observation setter.
That setter compared the previous and next string using Unicode
normalization, walking an AppKit string through individual character
lookups. The parser uses the private field only to reparse when the
options change. No view needs notification of that assignment. Keep
the observable parsing state, result, source and completion count.

Separately, building Preview blocks asked `MarkdownDocument.isBound`
to verify the exact original bytes. With the editor's bridged storage
the fingerprint takes the slower, noncontiguous route. Keep the byte
check. Once an edit survives the existing debounce, prepare contiguous
UTF-8 away from the main thread and use that value for parsing and
publication. A cancelled or superseded job must recheck ownership
before starting the engine and before publishing. Keep the same owner,
per-document generation, options, cancellation, parser serialization,
stack limits and physical busy counts. No new task per key, cache,
polling or time allowance.

Verify the same source across immediate, debounced and option-triggered
parses. Include two canonically equal spellings with different bytes,
CRLF and a non-BMP character. Check held and cancelled requests and the
ordinary editor. Keep the existing 1.0 limits and the 1.0.1 follow-up
for edit-to-highlight latency. No claim of meeting 50 ms here.
