# Keeping an editor line visible next to file decisions

The [first hosted run](https://github.com/Joncallim/mostlytext/actions/runs/51335789039/job/158594221286) of `dc97dca3` found a product risk in the French conflict view. The original test failed twice. The 228 and 186 point panes left 2 and 1 points of text visible. The 13 point minimum, action containment, real editor, first responder and selection assertions stay in force.

In a separate guest the same source passed the five widths but the same two panes had only 19 and 18 points available. At 225 points wide, just above the compact control threshold, the editor had 10 points. This failed in all four comparisons of automatic versus legacy scrollers and automatic versus unconstrained hosting size. An editor with wrapping off can also lose a line to a persistent horizontal scroller. Exercise the supported preference in isolation and keep the original case.

The top-level stack contains a header, decisions, a separate editor with file status, and other transient elements. An upper bound on the notice's own scroll view does not reserve any space for the text. Give the existing split a lower bound for the status area, a horizontal scroller, text insets and a usable line before the notice takes spare height. Preserve the same buttons, view identities, translations, focus and scrolling. Keep the host at the original short height. Check containment again after scrolling each action.

## Results on December 23

The strengthened regression at `cfc580af` failed with wrapping both on and off. At 225 points wide the visible editor was 10 points high in each case. On `f251856d` the header keeps its title on one line with the full title in help. The layout reserves 112 points for the editor split. In the narrow cases the visible editor had 71 points with wrapping, 54 with the persistent horizontal scroller. Each button could be brought completely into view. The text, selection and keyboard focus stayed with the same editor. The focused resize and 42 related cases passed. Three runs of all six selected suites passed 45/45 in 7.525, 8.716 and 7.678 seconds on macOS 26 in a disposable guest. Source checks included formatting, lint, localization and ordinary and strict compliance.

### Interaction with Find

The pending editor changes in #491 put a 164 point minimum inside the split to allow room for Find. A private combination with both minimums failed the intersection check ten times with Find closed. The outer frame offered less height than the split required. An independent run across all six suites reproduced those ten failures. With the smaller outer frame removed and the inner minimum unchanged, both focused tests and all 46 cases passed. At 225 points wide the editor retained 123 and 106 points with Find closed and 59 and 42 with it open, respectively. The additional case opens Find before mounting the same editor and runs the same resize assertions.

Use one reservation in the combined source. Retain the stronger minimum in #491. The [checksums](resize-checks.sha256) identify the local guest logs, including the first failures. These mounted results cover the detail view of the specified size. They do not certify the surrounding window, all languages, or an installed release.

### Persistent scroll bars on macOS 26

[The next hosted run](https://github.com/Joncallim/mostlytext/actions/runs/51477897884/job/159083025472)
on `b1e10f5f` passed 4,162 package tests and failed four assertions in
one of the 869 app tests. The editor was usable, but the French actions
needed 181 and 173 points inside a 169-point viewport. The default-scroll
bar checks above remain useful for their own configuration.

Keep both original wrapping cases and add 193 to the width sequence.
Reserve 17 points for a persistent scroller in each button's proposal.
Keep the explanation at its existing width. Try the full native button
and then a smaller native button before removing the bezel. The whole
translation and accessible action must survive. Check both scroll bar
preferences and confirm a real mouse activation. Use the same layout
in the combined Find change.
