# Readable file decisions in a narrow window

A file changed on disk. The reader needs to know which action replaces
the editor and which preserves their own edits. On macOS 26, the widest
two French buttons clipped both decisions even at 700 points. The
editor now keeps each action intact and wraps between buttons. At very
narrow widths it uses the Mac's small control size. Long recovery names
can scroll separately. When the window is also short, the whole notice
can scroll without taking the text view's last line of space.

## Before and after at the same width

The two images show the actual French notice in a hosted AppKit window
at 700 by 80 points, captured at twice the resolution. The documents
and account were disposable.

![Before the repair, both disk and editor choices end in an ellipsis](before.png)

![After the repair, both decisions and the option to wait are readable](after.png)

| Choice | Available before | Text alone | Available after |
| --- | ---: | ---: | ---: |
| Utiliser la version sur le disque | 161.5 | 184.75 | 209 |
| Conserver mes modifications | 153 | 176.34 | 200.5 |
| Pas maintenant | 117 | 92.97 | 117 |

The [first measurable run](before.txt) recorded 23 failures in 48
measurements across English, French, Japanese and Polish. The text-width
check omits control padding and therefore undercounts clipping. The
new checks also require the same name and full regular button width as
a wide window, a separate compact title measurement, no overlap,
visible bounds and one control per action identifier. See the
[combined measurements](after.txt) and [run identities](runs.json).

## Reproduction

Use an isolated macOS 26 test account. Build the pinned Xcode project.
Run the following MacDown2Tests suites serially in a foreground process.
The numbers below refer to Swift Testing tests. Parameter cases and
frame measurements are counted separately.

- PseudoLocalizationLayoutTests and RenderedStateEvidenceTests
- ViewLocaleCopyTests and PDFErrorLocalizationTests
- WelcomeLaunchSessionTests and LicenseNoticesTests

Exercise 1100, 700, 567, 400, 228 and 186 points, then restore 700.
Include right-to-left French as a directional layout check. Retry,
unavailable-file Save As and recovery cleanup share the same layout.
Exercise the recovery storage filename shape and a 233-character
stress name. The short document test starts with a selection, introduces
a conflict and moves through five window sizes. It asks the native
document view to reveal each action, then reads its new frame and
checks that the editor retains focus, selection and exact source.
At 186 points, the French disk decision measured 181 points with a
160.58-point title. In the combined 266-point-high window its notice
had 68 points of height. The three choices were each entirely
reachable. They need not all be visible at the same scroll position.

The fixture selects the real theme, uses an isolated coordinator,
registers the source owner and waits for the visible Preview heading
and inline formatting. It verifies the native text view, populated
settings and a real list. The image check alone used to accept a large
red prohibition symbol and a blank or pending pane. The long synthetic
list row still uses intentional tail truncation. This is no substitute
for the final app language and VoiceOver review.

## Trace and results on 23 December 2026

The pre-fix app was unchanged from
[930ce762](https://github.com/Joncallim/mostlytext/commit/930ce7623a1f39154c91abed8cf88e00b548665b).
The mounted before image came from locpre02. Its native attribute
lookup and locpre01's lookup both failed eight assertions. In
locpre03 the test read SwiftUI's dynamically exposed attributes.
[67256aed](https://github.com/Joncallim/mostlytext/commit/67256aed77793f931ea8569dd5f7b5c88ce36dca)
contains that measurement without the extra role printout.
A separate locpre04 attempt timed out seven times on the wrong
Preview node lookup. An earlier licence read in a different combined
build had failed because a host source path did not exist in the guest.
The [initial report](https://github.com/Joncallim/mostlytext/issues/3#issuecomment-7991735495)
retains that observation.

The initial fix passed four focused tests and then 17 with a live
Preview. The broader locact03 test counted native scroller buttons
as decisions and showed three hidden actions under a long name.
After separating the explanation, locact04 still recorded seven
failures at 186 points, including stale screen coordinates after
scrolling. Compact controls, fresh frames and full containment
resolved those cases. The first short-window harness did not compile
because it mixed integer width and floating-point height. Its corrected
run passed all three tests. The first combined matrix passed before
the per-action scroll assertions were added.

[The branch product](https://github.com/Joncallim/mostlytext/commit/aebe1c18d821ca5b933edd04cb474293ac59d6eb)
passed 45/45 tests in 8.151 seconds. The combined private tree
`820efc820df9f2f6fda2e02c88a02aa66f0f8e86` passed 45/45 in
8.007, 6.908 and 7.076 seconds. The after image is from the
first of those three runs. Each checked 161 button frames and
15 reveals. The combined tree also includes the input-composition
guard from #484 and minimum editor height from #491. The after image
and logs use the same MacDown2 tree as the separate Release check.

The guest Debug runner uses a foreground test entry point with the
selected suites compiled in the app module, the existing own-process
accessibility helpers and serial Swift Testing. Only the licence
test's host source location was redirected to matching canonical files
staged in the guest. The run record identifies each payload and
compiled debug library separately. This is a scoped guest run.
The hosted test target and final candidate retain their own results.
Independent review led to the narrowest cases, real dark theme,
isolated session stores, native editor checks and accessibility setup.
The final tooling pass covered 63 catalog and string tests, all nine
type labels in four languages, 15 diagram and 15 PDF routes, strict
lint, formatting and both compliance modes.

## Ordinary Release window

A locked arm64 build of MacDown2 and the standalone CLI used the
same combined tree. The Release executable SHA-256 was
`c680ded8d6b33526b7fa9a048598674427ed96f7f283187c316a9b935e99ae3f`.
The staged archive and all 388 bundle entries matched before launch.
Nine document metadata tests, embedded CLI, update settings and
compiled string coverage passed. There were 836 compiled sources,
16 catalogs, 746 distinct keys and no missing routes.

In the French guest window with the sidebar and Preview open, create
a UTF-8 file containing `# Notes`, a blank line, then `Café local.`
with no trailing newline. Append `Sauvegarde` in the editor. Atomically
replace the final line on disk with `Café externe.`. All three decisions
were readable. **Pas maintenant** preserved the warning, local edit,
cursor 30 and 23 bytes on disk. **Conserver mes modifications** cleared
the warning but kept the dirty indicator and external bytes. Save wrote
the exact 31 local bytes and cleared the dirty indicator. No new warning
appeared.

Append `Draft` and replace the last line on disk with `Café disque.`.
Start an acute accent with Option-E. Clicking **Utiliser la version
sur le disque** left the marked accent, earlier draft, conflict,
saved cursor 35 and external file intact. Escape committed the accent
as a separate character. The second click adopted the disk version
in both panes, cleared the conflict and dirty indicator, and clamped
the cursor to 21. The disk file retained all 22 bytes and its inode.
A first clipboard read with the guest shell's C locale produced
`8e` for é. Re-reading the same pasteboard as UTF-8 produced
`c3 a9`, matching the disk file byte for byte.

[Release observations](release.json) include the file hashes, session
positions, build identity and digests of the original guest captures
and logs. The captures are from a disposable VM and the private build
has an ad hoc signature with no Developer ID team. This covers the two exercised choices, a pending accent
and an unchanged conflict. It does not establish full input-method,
external-file, signed-update or release coverage.
