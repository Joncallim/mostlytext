# Keep typing visible at the bottom of a wrapped document

[First failure and the separate 1 MiB control](https://github.com/Joncallim/mostlytext/issues/6#issuecomment-8009231502). The ordinary app at private integration tree `ea21a53d2d945d2cc1f0ec4b4bf30ec6c8b5aff1` was built from `5551edf1` and `eb7d8da4`. All 27 mounted geometry methods passed. The ordinary window showed an important missing transition.

## Assumption to test

The final empty line is protected against a short TextKit estimate. A user can go to it in a 1,773-byte source with a wrapped paragraph and mixed endings. After the first character it becomes an ordinary line. The window cropped the bottom of the new text and gutter number. Scrolling back to the end exposed the full line, then a further keystroke cropped it again. The one- and three-character recovery records matched and disk stayed unchanged. The VM mapped the first attempted Undo shortcuts to input, so the actual Undo control used Edit → Undo and restored the unchanged original.

## Design boundary

Reproduce through a mounted editor with the actual source, note the live document, clip and insertion coordinates before and after the edit, then determine what causes the movement. Preserve a fully visible row under the current edit without chasing a caret after reader navigation, interfering with composition or retaining a distant layout. Use the existing editor and frame owner. Keep valid shrink, resize, source replacement and reentrancy behavior. Require exact mixed-ending text, position and visibility and a repeat of the ordinary window scenario. No timing allowance or changes to the shell layout.

## Revised mechanism

The first mounted Release case at `44832357` failed before editing. With the legacy scroller, the insertion ended at 4,929.8 pt while the clip ended at 4,515 pt. A separate trace showed that forward fragment enumeration has no following paragraph at the end of this document. The animated reveal fell back to a one-shot scroll. The frame then grew from 4,509 to 4,937.8 pt without the settling correction. Using the insertion segment for this endpoint lets the existing jump own its normal bounded checks. Preserve the current cancellation conditions.

The ordinary split window showed a separate failure on the same path. A local trace of the same product with geometry logging (executable SHA-256 `6b257670293c1e11f9ddba8d6d366731d853f28c91b0c811adec2f54e32ebf58`, 86-record trace SHA-256 `dbeafefec122d0ed3b73248f6e1e6de47000fdb04c6695b32ae6cdc48f1c6a28`) confirmed that the text frame stayed at 4,761.5 pt within rounding. After each of three keystrokes the clip grew from 518 to 535 pt and the origin moved from 4,243.5 to 4,226.5 pt. When the clip returned to 518 pt, the origin stayed at 4,226.5 pt. The shortfall was exactly the change in viewport height. The narrow status bar can fit on one row with metrics pending and needs two when the counts and line endings return.

Exercise those two real heights through a mounted window using the same Menlo 16 setting. Preserve an already visible endpoint during vertical resizing. Avoid moving a reader who scrolled elsewhere or restoring a cancelled navigation. Keep the live status items, line wrapping, text measurement and normal AppKit scrolling. Check reentrancy, composition and replacement separately. Do not cache a previous height between documents or chase the insertion from a later asynchronous callback.
