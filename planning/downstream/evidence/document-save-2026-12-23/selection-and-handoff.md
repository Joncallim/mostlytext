# Reopening a document or a command without losing the current selection

On 24 December 2026, a second review of the combined changes found
cases where a command acted on the wrong selection or stopped watching
the file it had just saved. The repairs keep the editor, the selection
and the file watcher attached to the document that actually accepted
the command. The same review found two independent causes of a jump
to the wrong line after returning from Preview.

## Test the document the user can see

1. Make a new document and start composing text. Save it, then replace
   its file externally before composition finishes. Check that the
   replacement does not overwrite the composition. Repeat after Save
   As from recovery and after retrying a failed save. Close the window
   or switch the active document while a completion is held.
2. Select two disjoint matches with the second as primary. Open Find
   in Selection, then close and reopen at a new selection. Check the
   next replacement, the selection and Undo. Try adjacent matches in
   Select All Occurrences and an external reload that shortens the file.
3. Format JSON in the mounted editor, check the single clamped primary
   and undo it. Follow a JSON Outline entry from Preview Only and
   verify that its original source still matches before selecting it.
4. Leave the editor while it is narrow, before the first usable layout
   or just as it is detached. Return to Split View. The last accepted
   source line must survive a zero scroll offset, late results and a
   subsequent layout. An explicit new navigation still takes priority.
5. Repeat Go to Line with Reduce Motion enabled. Verify the editor
   and Preview reach the requested text without an intermediate
   animation. Repeat with the setting disabled.
6. Shrink Find and a French conflict notice with persistent scroll bars.
   Check that both choices remain readable and clickable. Repeat with
   overlay scroll bars. Check the loaded file and exact on-disk bytes.

## Failures retained during verification

* The first six mounted controls reported 23 problems, reproduced
  when active. The first repair left a stale secondary selection
  after JSON formatting. Reopening Find and publishing a new recovery
  location needed separate changes. All nine focused cases then
  passed. The [initial review](https://github.com/Joncallim/mostlytext/issues/17#issuecomment-8016184497)
  and [file ownership results](https://github.com/Joncallim/mostlytext/issues/12#issuecomment-8016789802)
  describe the actual actions.
* The first [integrated app job](https://github.com/Joncallim/mostlytext/issues/8#issuecomment-8016462185)
  failed four tests. A local replay reproduced the layout failures.
  A compact Find layout left only 42 or 25 points for the source.
  A French file choice requested more room than the visible width.
  The first layout repair still clipped a French label and narrowed
  Japanese controls. The revised controls keep native button sizing
  where it fits. The [mouse check](https://github.com/Joncallim/mostlytext/issues/3#issuecomment-8017244580)
  and [scrollbar controls](https://github.com/Joncallim/mostlytext/issues/3#issuecomment-8017964838)
  cover the fallback. The Undo and launch races kept their separate
  failure records. Their regressions now observe AppKit's event
  boundary and distinguish admission from publication.
* With the operating system's Reduce Motion option on, a mounted
  command still animated. The corrected run passed all 53 motion
  and navigation checks. A separate paged Preview run passed.
* The wider Release selection then failed a retry after an inactive
  draft and lost the restored split position. Both earlier and
  later motion implementations reproduced the Preview problem in
  isolation. A narrow provisional layout reported offset 2033 rather
  than 1520, and a detach could lose the pending position even when
  the visible origin was zero. The corrected [held save and split
  controls](https://github.com/Joncallim/mostlytext/issues/12#issuecomment-8017442178)
  passed. The 77 external-file tests passed in 23.039 s.
* [Installation recovery](installation-drafts.md) covers the separate
  risks for migrated files and recovery after a shutdown.

## Selection grouping cost

The grouping step previously rebuilt all preceding member indices each
time another adjacent line joined a group. It now appends the indices
to one current group. The test checks every index in source order.
An optimized standalone run with the production grouping functions
used one selection on each consecutive line of repeated `x\n`. Each
sample checked the single merged range, endpoints and every member.
These are medians of three runs in milliseconds for the grouping
step alone. They exclude selection setup, drawing and user input.

| Selections | Earlier | Revised |
|---:|---:|---:|
| 10,000 | 8.543 | 1.120 |
| 20,000 | 42.332 | 2.499 |
| 40,000 | 119.332 | 5.244 |
| 100,000 | 609.358 | 13.971 |

## Watchers and publication

The new binding follows the active document's published URL, including
deferred Save As. An inactive retry retains its own draft and cannot
replace a newer tab's monitor. It does not require polling for changes.
The process observation used three real document windows, three file
and three parent descriptors. Over 20.87 s the bound app recorded 26
interrupt and 22 platform idle wakeups. The same windows without
bindings recorded 22 and 21 over 21.14 s. Rebinding recorded 21 and
18 over 20.94 s. A positive control changed a real file. These
process-wide observations include AppKit activity and do not isolate
a power cost for one watcher or prove release-candidate behavior.

The startup review also traced command admission through the application
receiver, lifetime receipt, hidden window, recovery write, canonical
session readback and the final handoff to the window. The final
publication and binding have no intervening suspension. The update
checker stays behind normal launch and the pending-window and Quit
decisions. The production configuration requires the fixed feed,
dedicated defaults and signed feed and archive checks. This inspection
does not establish how an installed update handles every launch order.

## Debug package coverage

The [first Debug editor job](https://github.com/Joncallim/mostlytext/actions/runs/51470281172/job/159057427668)
is distinct from the app suite. A 600-second process limit stopped it
after 1,156 passing results. Three full-document comparison suites
took 258.494 s. Two earlier complete logs took 543.435 s and 499.378 s.
The revised script runs the three suites and their exact complement
serially on the same built binary. Both processes keep the existing
limit. Check all five named comparisons and the overall coverage
minimum. The first checker accepted an incomplete list of three.
The negative controls now require all five. Release timing budgets
and the full application and package checks are unchanged.

## Measurement records

The revised grouping source matches the tested EditorLineTransforms.swift.
SHA-256 of that source and the local measurements

```text
cb56b8560882b81141f95f7d91f685cad6d8c221a6bea8c47073267640cbf358  EditorLineTransforms.swift
e91235fb3565d1ebaea86f627c2af066971291a93974bde97e2b8ebfa1729dd1  bench/base/timings2.log
b4b4760b3b07a3bfc49aa33a4ff56e8d89ee37d395de9e578af4b8b4817c6d48  bench/provisional/timings.log
6b80f1f7cb753f7d670761bfc5c70dbcf153e718f0bc4bf3ea44c5e8086716fa  motion89-occupancy.json
```
