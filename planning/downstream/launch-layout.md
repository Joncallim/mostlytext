# First launch and update permission in French

The [build 9 check](https://github.com/Joncallim/mostlytext/issues/3#issuecomment-8193956429)
on `c7e2e0fc` found a missing end to the French automatic download
choice. The accessibility value was complete. Separately, doubling the
French labels cut off the welcome heading. This is an E16 layout change
to the E15 and E17 screens. The app must keep both welcome actions and
all updater choices usable.

## Ownership and order

* The welcome view owns the heading and wrapping. Keep the existing
  window and both localized actions. Test the heading’s occupied height
  and paragraph plus both actions with two copies of each French string.
* Installation and migration still have to admit the update channel.
  Keep the single standard Sparkle controller, prompt and reply, fixed
  feed, signature checks, independent defaults and scheduling unchanged.
  Never start an extra checker to measure text.
* Sparkle 2.10.1 [loads the permission nib](https://github.com/sparkle-project/Sparkle/blob/ab7d71291238df6e0492143b120c9b696a35f603/Sparkle/SUUpdatePermissionPrompt.m#L59-L76).
  Its [checkbox row](https://github.com/sparkle-project/Sparkle/blob/ab7d71291238df6e0492143b120c9b696a35f603/Sparkle/SUUpdatePermissionPrompt.xib#L346-L374)
  reserves at most 312 points in width and fixes the height. Increasing
  the outer window would leave that limit in place. The later update
  alert uses the same French words for a different option.
* The app’s update channel may fit the label only when that framework’s
  permission window becomes key. Use public AppKit layout information.
  Match the owner, nib and exact localized control before fitting.
  Leave other, hidden, ambiguous and already fitting controls alone.
  Keep the title, font size, binding, state, first responder and
  constraints. If a complete fit cannot be established, keep Sparkle’s
  own presentation. Never read or set the user’s choice in the layout code.

## Verification

Exercise the two boundaries first with a narrow mounted welcome window
and an AppKit checkbox constrained like the nib. Include negative and
repeat cases. Run the existing settings, locale and release configuration
suites. In a disposable Mac use a fresh application profile and system
French. Check both welcome buttons, relaunch and inspect the actual
checkbox in the second window. Compare its caption, visible end, focus
and effect on preferences after declining checks. Try a separate
`-NSDoubleLocalizedStrings YES` run for the heading and Settings.
Keep artificial duplication of system menus and framework strings
distinct from the real French controls. Repeat on the signed candidate.
The existing updater policy, library and translations stay in place.

## Where the compiler finds the welcome text

[The first hosted Release build](https://github.com/Joncallim/mostlytext/actions/runs/52580165362/job/162694719536)
refused a string location in AboutCommands.swift. With the welcome labels
as stored Text defaults, a local whole-module compile of both views attached
both keys to line 48 of that 47-line file. Neither key appeared in
FirstRunView.stringsdata. The same compilation without the welcome file
emitted only the seven expected About entries.

Keep the optional test labels, and construct the two localised defaults
inside the view body. Check that the normal Release extraction attributes
both keys to their real lines in FirstRunView.swift, that the rest of the
catalogue still passes, and that both real and expanded labels fit. Keep
source location validation strict.
