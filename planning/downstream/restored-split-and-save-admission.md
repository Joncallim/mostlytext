# Saving a draft and reopening a long split window

## Owner summary

A delayed notice about an unchanged file should leave Save As available.
On reopening a document, Preview should follow the paragraph the editor
actually shows. These changes cover two places where the window can act
on an earlier observation. Preserve real change detection, the reader's
latest navigation, and the original files. Leave the file format, the
parser, the Preview renderer and its page sizes alone.

## Evidence and scope

[The first full app run](https://github.com/Joncallim/mostlytext/actions/runs/52130426147/job/161195768188)
on [24a93165](https://github.com/Joncallim/mostlytext/commit/24a93165b61ac46bfb74afdd5f829d7eacfd73ac)
reported two failures across 1,112 methods. This branch builds on
[98ef2de5](https://github.com/Joncallim/mostlytext/commit/98ef2de505044abea64ef599b501faefd9524b0b).
The Save As test missed its controlled publication point before typing.
The paged split test saw section 178 at a Preview origin of 8,856 points
with section 165 in the editor. Another run at the very same Preview
origin had section 177 in the editor. Neither log records the sequence
of callbacks that led there. Keep those results on [#6](https://github.com/Joncallim/mostlytext/issues/6#issuecomment-8125640743).
Distinguish each demonstrated defect from an inference about that run.

## Changes to verify before landing

* An observation of the original disk content can reach a dirty window
  after it captures a Save As request. A second report of that
  exact revision must leave the live draft and its generation alone.
  Handle this in the window's existing external-file reconciliation.
  Check the existing Workspace reservation for the active document and
  its recovery epoch before ignoring a duplicate. Without that reservation
  even a duplicate must still advance the dirty document's generation.
  Quit and launch recovery depend on observing that change. The first
  trial broke the Quit check by ignoring the duplicate unconditionally.
  Keep the existing publication checks and the original recovery tests.
  A shared digest alone is insufficient. New timestamps, file replacement,
  missing files, conflicts, local edits, document switches and changes of
  lifetime must still go through their existing checks. Test publication
  and refusal with real files. The Undo test should wait for its own
  original file observation before deleting and distinguish failure to
  start writing from completion without publication.
* A restored pixel offset can move the clip while TextKit still describes
  the previous viewport. Test the source offset delivered to the first
  listener against the laid-out viewport in the same real text system.
  Resolve only the mounted viewport as part of the existing reading
  request. Check ownership again after layout, which can synchronously
  deliver a new request, detach or user scroll. Keep the selection,
  source, scroll bounds, horizontal column and existing cancellation
  rules. Do not add a timer, another document scan or a new scroll owner.
  Retain the rendered-text check on the long split document.
* An accepted Preview line carries a source location, even when the
  editor has never been shown. The first optimized run of the combined
  checks found both panes on section 84 after a move to section 80.
  A separate trace captured offset 1,520 before attaching the editor,
  1,596 while restoring, then 1,520 when settled. This shows a way to
  measure too early. The failing run did not record the pending state.
  Check the hidden anchor and start the stability interval for a split
  window only after the editor has finished restoring it. Keep the
  existing time limit, rendered heading, distance and exact section
  assertions. In Preview Only, a pending editor anchor must survive
  until an editor is attached.
* Exercise a real clip with two passes before the next display. Verify
  the offset in the first scroll callback against the laid-out paragraphs
  at that instant, and against the selected section after display. Keep
  the two existing passes. Use only the current viewport and validate
  the request, attachment and revision after any layout. A source
  position must never win over newer navigation or a different mount.
* The mounted exponent check must capture complete text and attachment
  layout together with its image. Require both the accessibility labels
  and the expected attachment counts in the existing bounded fixture.
  Keep incomplete earlier reports as separate results.

Use controlled before and after cases, the existing mounted regressions
in Debug and optimized Release, and the complete hosted checks. Cross-check
the final installed candidate separately. No change to the launch gates
or the deferred edit-to-highlight measurement follows from these tests.
