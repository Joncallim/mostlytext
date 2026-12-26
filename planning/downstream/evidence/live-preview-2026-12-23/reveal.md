# Seeing the insertion point on the first jump

[Later first-jump results](first-jump.md) cover the repeated hosted miss and a separate repair for fractional clipping.

## Two different observations

The [hosted run](https://github.com/Joncallim/mostlytext/actions/runs/51438840939/job/158950617333)
at `79765306` reported one failure across 4,169 methods in 612 suites.
At the start of the focus-change example the insertion was at UTF-16
offset 305. The visible range started at 426 and had length 304.
This happened before the edit or focus change. The runner used
macOS 26.7.3 and Xcode 26.0.1.

In a separate guest, six methods passed on the same source with the
default overlay style. All four redraw cases also passed with permanent
scrollbars. A temporary observation varied the starting origin. One
of 27 measurements showed that same range at y = 295 **before** the
jump. That jump then reached y = 10 and range {0, 445}. It did not
reproduce the hosted failure after the jump. Waiting for the parser
does not guarantee that resizing has finished. The redraw scenario
now completes initial layout first and checks both the original range
condition and the actual insertion segment before the edit.

In 30 separate resize observations the insertion twice landed **below**
the visible region. That is a different failure. The committed regression
makes one selection request during this transition, without waiting
for a settled view. It starts with a permanent scrollbar in a 290-point
high window, lays out the narrow window, sets the vertical position to
295, switches to overlay, restores the 550-point width and returns to a
permanent scrollbar. The source is 1,007,312 UTF-8 bytes and the same
number of UTF-16 units. Read back the range, physical caret, exact source,
selection and completion count. Repeat with the resulting width fixed
immediately after the request and with automatic tracking left on.

| Width before restoring | At `1688d868` | At `1a9f7fe5` |
|---:|---|---|
| 130 | Both variants saw {0, 301}. Caret bottom 1,985.6, clip bottom 1,545. | Both passed. |
| 164 | Both variants saw {0, 301}. Caret bottom 1,025.6, clip bottom 911.5. | Both passed. |
| 550 | Both controls passed. | Both passed. |

The immediate path reserves the request before layout. After the first
native scroll, one more native scroll is allowed on this turn only if
the current insertion is still clipped. Recheck ownership and selection
around the geometry read. No extra edit or scheduled retry is involved.
Two controls exercise a newer request arriving during layout and while
measuring. Completion belongs to one request. A later independent window
resize and the original hosted sequence remain separate questions.

## Runs on 24 December 2026 UTC

The build Mac used Xcode 26.6 (17F113). The disposable guest ran
macOS 26.6.2 (25G83), Swift Testing 1902, with Reduce Motion on.
The locked builds used `swift build --force-resolved-versions --build-tests`
and Release used `-Xswiftc -enable-testing`. The owned SwiftPM helper
ran each selection with `--testing-library swift-testing --no-parallel`.
The narrower runs overlap and do not add to the wider counts.

* Debug before the correction reported eight failures across four of
  six parameter pairs. The focused rerun passed four methods in 13.655 s.
* With permanent scrollbars, Debug passed 46 methods in 61.426 s and
  Release passed the same 46 in 20.914 s. The filter was
  `ViewportCaretReflowTests|EditorSourceRevealTests|EditorAnimatedJumpTests|EditorScrollAPITests|ViewportHighlighterIntegrationTests|EditorViewRealMountTests`.
* After restoring the default style, both parameterized Release methods
  passed in 4.451 s. The two methods cover the four redraw cases and
  the six transition cases.
* The wider Release run selected `EditorCoreTests|HighlightingTests|ThemesTests`.
  Swift Testing reported a passing run with 1,281 tests in 183 suites
  in 264.289 s. Its log also lists 15 skipped test methods. The mounted
  100-caret insertion took 7.81175 ms. The
  [earlier TextKit diagnostic](../viewport-reveal-2026-12-22/README.md)
  appeared once again in the section-cache probe. That method passed.
  The warning remains unexplained.

Strict lint, format, the localization checks, ordinary compliance and
release compliance passed on the corrected source. An independent
review checked the lifetime and measurement boundaries and the two
first failures. These tests do not establish a timing target or
acceptance of the installed app.

## Reproduction records

The repaired source tree under MacDown2 is
`5bfc454f8077a29e0ebab60efdf863bc07e1b6c5`. SHA-256 of the local
logs, first runner log and review follow. The two observations from
temporary instrumentation are measurements only.

```text
062394180059f29ef03f79b17a0447b154ab1c888f077d73b3418a8b97caa0a7  postfix84-paint98-original
66c6d9911904366543286b41d486e6bb76404f6c2443a9eed8ed379fde35c62a  postfix84-paint98-always
eecdc1596e09750e892c196df96575c7f2b89621c54c0bd331e9064bbd35e0a9  postfix84-model98-legacy
83696c3d31b44b7cfaf814ab78356f0160be6af4e36133d77da43b28537c1a4d  postfix84-offset99-resize
1999bfb80cfeddc69af10576c847bb0062d3637e20b605e97d535a6972b4e688  postfix84-miss99-repro
736f1a30baf4d429fb48e783ef46676d5e14abd0efb0ecff1fb2ea92def599d6  postfix84-land99-focus
a838cd5db971da04845d0ed0872602ab94a5f8a3b0b52d406c7c032c5c0fd9ac  postfix84-land99-broad
c80e6fae43d0fed7d16ea5fe40066cef0e8cda380d8dbd1f3f2757aa5011551d  postfix84-rl99-broad
27310fbb920f279aa9e23497610ac33193a806d899a271975bc692f945e6d439  postfix84-rl99-overlay
dbc4d0df8b454ec5734dc0149c7eb8b65e1c68206d84426d902d3f4a3093fc26  postfix84-rl99-editor
7ae4644316d2cf29db8bb491ac26c73617660d82caf746697351656025b60e6a  ci/158950617333.log
9403397426b31a1f46cddc725679bb6b51df21428f0d19ef1a8ec3f079e7c300  review-99-caret.md
```
