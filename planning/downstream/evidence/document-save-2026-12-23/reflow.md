# Keeping the caret and line numbers in view during a document change

**23 December 2026.** Two problems appeared during verification of
[document changes during editing](ownership.md). The final Markdown
colour pass could move the insertion point out of sight. If the document
changed before the next keystroke or Undo, line numbering could use the
old width even with the right text in memory. Both corrections are
local to the editor. They leave the authored text, selection, Undo
policy, parser and size limits alone.

## A repeated notification during highlighting

In the [optimized hosted check](https://github.com/Joncallim/mostlytext/actions/runs/51327508317/job/158566027088)
on `b60e7b0ac35d1b25bef13dd79be450cbb8a26953` (test merge
`f60716e29f2b96b3da6ac7c18d8838b81ebf737e`), one paragraph edit ended
outside the visible range. With wrapping, the insertion ended at 507.2
points and the visible area ended at 290. The reader-scroll and
focus-change controls passed. Preserve both failures on
[#18](https://github.com/Joncallim/mostlytext/issues/18#issuecomment-7997995542).
The [archived run](https://github.com/Joncallim/mostlytext/actions/runs/51327508317/artifacts/17676802061)
matched SHA-256
`4f6a468ef0a55543ba0890a184fa3cdf69e4f77175f44f0399e629501d80fb69`.

The first local incremental executable on later source passed the four
original cases but failed three scroll view assertions elsewhere in the
same suite. The test object predated the new editor module. An initial
clean build lacked testability. Rebuilding in a new directory with
testing enabled at `361bd1ca` passed all four tests and a separate
98-test composition selection. A clean build of the actual failing
head matched the hosted input inventory, all 193 test files and 25
package pins. The guest reported 1,293 tests in 184 suites, including
15 opt-in skips. The absence of a spontaneous recurrence does not
explain the hosted failure.

To distinguish causes, change one event between the edit and the final
paint, keeping the paragraph and wrapped documents fixed.

| Event | Observed before the repair |
|---|---|
| Ordinary edit, forced display, sizing alone or idle control | Both positions stayed visible |
| Repeat the same insertion through the selection delegate | Both positions lost, even without reader navigation |
| Repeat the plain paint request for the very same edit | Both positions lost |
| Suppress the first usable measurement on purpose | Both positions lost. This is a negative control. A late result cannot claim a position it never measured. |

These experiments reproduce the symptom. The original runner did not
record the sequence of its callbacks. The controlled regressions at
`3666105945ed5e7d4e07b02707ea870fedc777a6` recorded 11 failed
expectations across six combinations. They also guard against moving
the reader after a real departure and return, explicit reselection or
a change to how the text is displayed.

At `be6158fb404ffca560425f93ef0e6a30fac60216` the editor keeps a measured
insertion through a passive notification of the same single, unmarked
selection. A genuine change cancels it immediately. The Markdown
painter compares the document lifetime and generation before carrying
the edit across another invalidation. A theme change before the first
paint drops the old edit. The original four scenarios, twelve ordered
cases and remaining cancellation controls passed in three optimized
guest runs. A separate static review checked the four changed
production files, weak ownership, invalidation and teardown.

## Adopting a replacement before Undo, Redo or typing

The next wide run on that change reported 1,314 tests in 184 suites,
15 opt-in skips and one failed assertion. A mounted Undo test expected
a narrower gutter but still saw 43 points. Its binding ignored writes
and kept returning the original document, which now looked like an
incoming replacement. The earlier optimized binding failures and the
new symptom are recorded on [#6](https://github.com/Joncallim/mostlytext/issues/6#issuecomment-7998539544).

A writable document per mount let ordinary editing, Undo and Redo
update both the model and the view. With a real outstanding replacement
at `71f0e4d7aa75b96a5cd2494c5bdd8f3aad1c60d3` the text and line count
were correct. Undo and typing kept a 43-point gutter instead of 32.
Redo kept 32 instead of 43.

At `c331df3669035a2000b98f8e0591230f76307849` accepting the replacement
also updates the gutter just after sizing the text. All three cases
passed in three optimized guest runs. Review identified a blind spot
in the dismantle test. Changing from 200 lines to 500 leaves the digit
count unchanged. Now the detached editor goes from 200 lines to one
with a live ruler. The two notifications must leave the width alone,
then a direct refresh must shrink it. Omitting **only** the two history
observer removals in a disposable copy produced exactly one failure,
at the notification check (32 instead of 43). The unmodified mounted
and caret selection passed all 15 tests.

## A ruler that painted into the document title

The next control used a normal Release window in the guest. A narrow
split showed a file with 203 logical rows, mixed LF and CRLF endings
and a long wrapped row at 187. Type Q after `Clear marker ` on that
row. Both panes reflected the edit. The saved 1,773 bytes matched the
expected file exactly. Replacing everything with z, Undo, Redo and
Undo again changed the width correctly. Collapsing the selection at
the end then left a number over the document title, part of the last
number missing and a gap beside a visible row. It persisted across
separate captures. Moving the caret repaired the display.

[First report](https://github.com/Joncallim/mostlytext/issues/6#issuecomment-7999156613).
To reproduce without saving or undoing, generate the **edited** file
as bytes, open it in the editor with Preview, sidebar and gutter
visible, and leave the window height fixed. The guest used a 1,024 by
768 point screen with a 2× backing scale.

```python
from hashlib import sha256
from pathlib import Path

rows = []
for i in range(1, 203):
    text = f"Row {i}"
    if i == 185:
        text = "## Locate here"
    if i == 187:
        text = "Clear marker Q" + "word " * 36 + "tail"
    rows.append(text + ("\r\n" if i % 3 == 0 else "\n"))
data = "".join(rows).encode()
assert len(data) == 1773
assert sha256(data).hexdigest() == "7753de472b46f4bfd49ecb3addbb98cf5f9e0ee51dfdd613c64f50547b22618c"
with Path("Ruler.md").open("xb") as output:
    output.write(data)
```

Press Command-Up, Select All, then Right Arrow. The guest left 770 ms
and 810 ms between commands and waited at least 1,020 ms after the
last input. Command-Up followed by Command-Down was a clean control.
The editor text stayed in place. The ruler alone showed damage.
Measure the title strip and compare the labels to a clean capture at
the same source rows. Align to the editor text before comparing. Two
early captures of each restored build had a slight vertical shift.

| Ordinary MacDown2 tree | Header overlap or missing labels |
|---|---:|
| `d3bc2db28c875e8c3772732d6e6abe72fbc32258` | 4 of 4 |
| `58065ab81ba51f5cb0ddc1c96d9f643bed5d5a71` with only ruler clipping enabled | 0 of 12 |
| Original executable restored | 2 of 4 |

A mounted test at `36488d66f11e9c8b8d036c1569a22ece7389d0d7` found
the ruler's visible rectangle began 32 points above the view and
measured 400 by 332 points inside a 43 by 300 point ruler. The first
placement of that test exceeded the type length limit. Moving it into
an extension preserved the same failing assertion. An earlier probe
also confirmed the scroll callback alone did not request an additional
redraw. Clipping the view fixed the visible failures without adding
per-scroll work. The first expanded local compile omitted the existing
`Fixtures.swift` helper and ran no tests. Including it gave three
consecutive passes of 32 tests in five suites, including mounted
history, line numbering, baseline and actual drawing. Independent
review checked the source change, the original full-resolution images
and the return of the fault after reverting to the original app.

## What was tested

The private guest ran the optimized package selection prepared by
[`prepare_test_package`](../../../../.github/scripts/run-current-line-theme-probe.py).
The build used the locked package graph and a separate build directory.
For the wide run, transfer the executable into the isolated guest with
the matching Swift Testing helper and resource bundles. The helper
runs the following selection. The budget suites run separately.

```sh
swift build --package-path "$probe" --scratch-path "$build" \
  --force-resolved-versions --build-tests -Xswiftc -enable-testing -c release
"$helper" --test-bundle-path "$binary" --testing-library swift-testing \
  --no-parallel --filter 'EditorCoreTests|HighlightingTests|ThemesTests' \
  --skip 'HighlightPerformanceTests|EditorHundredCaretPerformanceTests'
```

| Revision | Wide optimized guest run |
|---|---|
| `b60e7b0a` | 1,293 reported, 15 opt-in skips, passed locally. Keep the two hosted failures. |
| `be6158fb` | 1,314 reported, 15 opt-in skips, one failed gutter expectation |
| `c331df36` | 1,315 reported, 15 opt-in skips, passed in 274.666 s |
| `6d616802` | 1,316 reported, 15 opt-in skips, 1,301 executed, passed in 270.011 s |

On the clean package build at `6d616802` the separate 100-caret suite passed
three times with 13.983, 15.927 and 18.667 ms for the mounted insert.
The highlight budget suite passed all four tests, measuring 336.303 ms
including setup, parse and query for 1,000,008 bytes. This was a new
build from the committed source, SHA-256
`5ad7cfeae604e69b62b58c2f3ba38e32cab05fe7fe6809f9e7710d547ee363e4`.

The optimized 100-caret budget suite passed all five tests on three
runs at the replacement-width change. A mounted insert in the
suite's 1 MB fixture took 8.081, 29.617 and 8.055 ms. The four separate
highlight budget tests passed. The full parse and query on 1,000,008
UTF-8 bytes took 222.297 ms in total including setup. None of those
clocks ends at the final visible highlight of one keystroke. The
[earlier timing failures](https://github.com/Joncallim/mostlytext/issues/18#issuecomment-7976668319)
and the 1.0.1 target stand. The wide runs also repeated the
[hand-mounted TextKit diagnostic](../viewport-reveal-2026-12-22/README.md)
in the sequential section-cache test. It made no assertion fail and
does not establish the historical read trigger in #19.

## Undo in an idle foreground test application

The [first 324-test run](https://github.com/Joncallim/mostlytext/issues/5#issuecomment-7999848725)
at `54eb91b4` used a direct process launch in the disposable macOS 26
guest. It stayed inactive. Fifteen assertions had no key window, seven
exposed the wrong responder in Find and one caught an open Undo group.
The same archive and serial filter passed all 324 tests in 43 suites in
165.794 seconds when started in the foreground through Launch Services.
The guest session file was identical before and after both runs.

[Two alternations of the focused pair](https://github.com/Joncallim/mostlytext/issues/6#issuecomment-7999964203)
isolated the effects. Activating the test application restored Find
focus every time. The Undo boundary still failed on both foreground
runs. In a separate instrumented foreground build, we alternated the
original input with a single application-defined event whenever a
gesture left an automatic group open. Both untreated runs passed the
first 15 gestures, then stopped at the final unmark with group level
one. Both event controls completed all 16. The event has no key or
mouse input and is queued normally. It lets AppKit process an event
after a direct test call. The test never closes a group itself.

The test now posts that event only when an application is running and
a group is open. It keeps the original 100 waits of 10 ms, the closed
group check, byte comparisons, binding, selection and line index
checks, and adds Undo and Redo of the final character. The first edit
exceeded the function length rule. We extracted the bounded wait and,
after independent review, made the application reference optional for
a standalone test runner. The optimized build during that edit failed
its source stability check and was excluded. No product code changed.

The reviewed test at `de6bcdd0e324cbf696b5776b93081de61e75bff5`
passed both focused cases on each of three foreground launches. All seven
composition state tests passed in the separate optimized package runner.
The full foreground selection passed 324 tests in 43 suites in 168.954 s.
The wide optimized selection reported 1,316 tests in 184 suites in 268.807 s,
including 15 opt-in skips and 1,301 executed tests. These runs used
the same 25 pins and the same product inputs as the preceding editor
run. The test host replaces the app entry point, adds the test code to
the app module and reports activation before running the serial selection.
The final host archive SHA-256 was
`d41710ef14a695c1b6630168a9acd1d9ab91de7cd2ef74142874e4fa689209a7`.
The optimized test executable SHA-256 was
`443cd189f8dda82ef47eb4269eca1d7c5e4e9cc1235458663e557c89a1f2b86d`.

## Source and limits

For the original combined app, start at `c331df36`, merge
`eb7d8da46ae6f1d61b8af14305b1763e2deb24c6` (#483), then
`dc97dca3c65a732ba44ac2dcf6346f6aba48ccde` (#487). Use the same order
with the final ruler commit
`6d616802d503a1fae648db97c86e252538a0f9a3`. The resulting MacDown2
tree is `0b29be36b5502d9e23de221e56cfc10779aa6ba5`. Relative to the
clipping-only app run in the guest, its only additions are the
explanatory comment and the regression. The exact private apps for
the window checks were as follows.

| Input | SHA-256 |
|---|---|
| Original archive | `f7ea0be19c171090b9e0564a0560a875fd2df756264eb0d30557f0e0f24689cf` |
| Original executable | `6ad1b59ca0871b8526fb951695a67ea84488d6f494dbd9b46d4239f8494aafc0` |
| Clipped archive | `95b213e7b37e86a70e825abbb1327de0d153e5977ab18044bf2856c5f0962bac` |
| Clipped executable | `7134eaaeb4a8f1512e99aba5cee0d85b0e358fa59701189c1ddec9a023fbf98d` |
| 76 private capture and evidence files, index | `c0348a552960d0a4035966dcb07fb40a97ceb15e76b28a45f3f9ad73d9728c3d` |

Each launch verified 388 files and the expected executable. The combined
Release builds used the locked Xcode package graph for the app and CLI.
The compiled resource check found 746 distinct keys in 16 catalogs and
no missing routes. The initial string audit rejected the changed line
number and digest for the localized accessibility label. A complete
comparison found one moved use with the same localized text and route.
After updating its ledger, both trees passed 43 scanner tests, the
61-site audit, the language guards, lint, formatting and both compliance
modes. Four manual review items remain.

[Local record digests](reflow.sha256) keep initial failures, the
separate controlled experiments, independent reviews and passing runs
distinct. No raw guest images or private paths are published here.
The [18-tab launch and reading-position failure](https://github.com/Joncallim/mostlytext/issues/12#issuecomment-7999467700)
has its own test requirement. A first successful repaint does not
qualify session restore. The protected engineering builds leave hosted
checks, the integrated release review, signed acceptance and public
approval open.
