# Visible Markdown after distant jumps, edits and history

[Source under test](https://github.com/Joncallim/mostlytext/commit/b728821874da18f4e15b626c4ee11b40e52fd9d7) · 22 December 2026 UTC · [measurements and log digests](observations.json)

## What failed

The [initial report](https://github.com/Joncallim/mostlytext/issues/18#issuecomment-7954571251)
records separate failed attempts. The baseline editor and highlighter inputs
matched `8c8548a3`. The [design and traces](../../../epic-05-implementation.md)
describe the reproductions and restrictions on scope.

| Reproduction | Observed before | Change and check |
|---|---|---|
| `2951bd8d`, reflow under a fixed clip | A heading beyond the published range remained unstyled after a correct parse. | Recheck one measured viewport after publication. A stable range does no more styling. A newer owner, edit, presentation or composition invalidates the check. |
| `7b964647`, typing in the last word | The clip stayed still but the measured paragraphs no longer included the edit. The accent pixel check failed. | Resolve the actual source position before a distant nonanimated reveal. Check the edited range and the visible pixels. |
| `dafc14d8` and `271f0b7c`, scroll feedback | Intermediate offsets reached Preview. Navigation during layout could lose to the older command. | Report the current top line once and recheck the same owner across layout and callbacks. A superseding scroll or mount takes priority. |
| `2bf268a2`, unpaired edit | Four failed assertions. A debugger stopped in TextKit enumeration inside the storage delegate on redo. | Capture undo state synchronously. Read layout outside storage editing. Test reentrant teardown, equal-length edits and fresh full-parse tokens. |
| `34a5b147`, resize after a jump | The new test failed alone and with the other geometry tests. The first cold failure on `3e41702a` is preserved despite a passing wider run. | Finish the pending view layout before the last native scroll. The same binary passed all nine reveal checks in six more fresh processes. Keep the first-read and no-delay assertions. |

An intermediate run after a stored-property change failed with missing
scroll ownership. The optimized package still held older test objects.
Recompiling those consumers on the same inputs restored 45/45 controls
and 7/7 viewport cases. The earlier failures are included in the digest
list. The frame update failure above also reproduced after recompilation.

## Optimized mounted results

The guest was a disposable Apple silicon VM running macOS 26.6.2 (25G83).
The host compiled the locked package in Release. An owned Swift Testing
helper ran the digest-checked test binary serially inside the guest. The
[viewport workflow](../../../../.github/workflows/viewport-budget-measurement.yml)
record validator processed the seven separate runs. No test condition,
timeout or performance ceiling changed. The combined run and separate
runs are both retained.

| Check | Result |
|---|---|
| Navigation and reveal | 27/27, including both cancellation and replacement-mount cases |
| Mounted and lifetime controls | 52/52. The two held language-lookup controls also passed with diagnostics enabled. |
| Existing budget suites | 16/16. Full highlighting took 213.500 ms on 1,000,008 UTF-8 bytes. The 100-caret edit took 8.099 ms on 1,000,000 bytes. |
| Twelve synchronous calls on 1,048,804 bytes | Session maximum 6.162 ms and viewport highlighter maximum 1.398 ms. Corresponding maximum settlement took 8.851 and 6.837 ms. |
| Large Markdown display | 10/10 visible edits matched the paint checks on both runs. The first post-edit source measured 1,060,415 bytes and 1,060,412 UTF-16 units. |
| Distant movement and history | All four cases reached matching paint. Combined bitmap times were 52.108 ms to the tail, 9.886 ms to the top, 9.415 ms to undo and 17.255 ms to redo. |

The wider EditorCore, Highlighting and scroll-sync selection reported
1,150 tests in 169 suites. It ran 1,141, skipped nine opt-in diagnostics
and had no failures. Both held-request tests among the nine also ran
separately and passed. The other seven optional diagnostic benchmarks
remain outside this selection.

The full-highlight control and opening a mounted viewport measure different
work. Opening the session took 705.775 ms in the combined run. The display
stopwatch spans input to AppKit bitmap readback. It includes edit handling,
parse, publication and styling. Each edit records navigation separately.
There was no explicit parse wait. Both ten-edit runs missed the 50 ms
target on eight edits, with maxima of 137.617 and 137.003 ms. The combined
intermediate `3e41702a` run reached 260.792 ms. Keep [#18](https://github.com/Joncallim/mostlytext/issues/18)
open for 1.0.1. These measurements do not assert physical display refresh
timing or a change in parser complexity.

## Diagnostic limits

In a fresh process the corrected history test exited successfully without
stopping at the storage warning. The debugger's subsequent backtrace command
failed because that process had exited. The earlier stop had the storage
delegate, highlighter edit callback, viewport lookup and TextKit fragment
enumeration on the same redo stack.

A different, hand-mounted parser-cache probe still emits a
`NSTextLayoutManagerBreakOnNilContentManager` diagnostic during its second
direct `insertText`. It also appeared with styling omitted. Before and
after each edit the text view had the same storage, content manager and
single layout manager. Setting the selection and scrolling to the edit,
or editing storage directly, did not emit it. The original probe remains
unchanged and checks all four edits against a full parse. Its cause is
unresolved. This observation does not explain [#19](https://github.com/Joncallim/mostlytext/issues/19)'s
historical read assertion.

Recheck the signed app with actual input methods and live Preview. This
record covers optimized package behavior and programmatic composition.
It does not accept the installed product or the whole release.
