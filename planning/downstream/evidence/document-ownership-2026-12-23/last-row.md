# Keep typing visible at the bottom of a wrapped document

[First failure and the separate 1 MiB control](https://github.com/Joncallim/mostlytext/issues/6#issuecomment-8009231502). The ordinary app at private integration tree `ea21a53d2d945d2cc1f0ec4b4bf30ec6c8b5aff1` was built from `5551edf1` and `eb7d8da4`. All 27 mounted geometry methods passed. The ordinary window showed an important missing transition.

## Assumption to test

The final empty line is protected against a short TextKit estimate. A user can go to it in a 1,773-byte source with a wrapped paragraph and mixed endings. After the first character it becomes an ordinary line. The window cropped the bottom of the new text and gutter number. Scrolling back to the end exposed the full line, then a further keystroke cropped it again. The one- and three-character recovery records matched and disk stayed unchanged. The VM mapped the first attempted Undo shortcuts to input, so the actual Undo control used Edit → Undo and restored the unchanged original.

## Design boundary

Reproduce through a mounted editor with the actual source, note the live document, clip and insertion coordinates before and after the edit, then determine what causes the movement. Preserve a fully visible row under the current edit without chasing a caret after reader navigation, interfering with composition or retaining a distant layout. Use the existing editor and frame owner. Keep valid shrink, resize, source replacement and reentrancy behavior. Require exact mixed-ending text, position and visibility and a repeat of the ordinary window scenario. No timing allowance or changes to the shell layout.
