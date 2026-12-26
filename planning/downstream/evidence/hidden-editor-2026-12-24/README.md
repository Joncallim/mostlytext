# Keep a hidden editor ready for the return to Split

## What the user should see

Find in Selection keeps searching the same passage after Preview
Only. Commands that need a visible editor become available again
when it returns. Selecting a heading in Outline while reading
Preview also brings the editor to that section on return. The
risk is targeting the wrong window or applying an old scroll to
different text. Check the active owner and reuse the same source
checks as Preview navigation. This does not add search inside a
rendered page or change the licence viewer's own Find command.

## Why the previous behavior failed

This amends the [reader position design](../redo-recovery-2026-12-24/README.md)
for [#6](https://github.com/Joncallim/mostlytext/issues/6),
[#17](https://github.com/Joncallim/mostlytext/issues/17) and
[#8](https://github.com/Joncallim/mostlytext/issues/8). At main
`411216c0` an editor could outlive the view that presented it.
An independent review of the combined app, tree `6118d663`,
identified two paths where this mattered. Check both in the
mounted app, including the newer reading and Find changes.

The first run at `e320e481b78d5980ef4f5306dee9bdffec6d79ca`
used the [guest test host](../redo-recovery-2026-12-24/README.md#combined-application-checks)
in Debug on macOS 26.6.2. Both functions failed with 15 assertions
in 31.289 seconds.

* `previewOnlyCannotFormatJSONOrClearTheEditorsFindScope` opened a
  valid JSON document and searched for the second occurrence of
  `cat`. Format JSON was enabled after the editor detached even
  though applying the command requires a live editor. Command-F
  deactivated the hidden Find bar, losing the search range (16, 3)
  and its one match. Returning to Split did not recover the search.
* `readingAfterHiddenOutlineJump` used 120 numbered headings with
  carriage return and line feed endings. A click on Section 0080
  reached it in Preview with the correct hidden selection. Setting
  the selection cancelled the previous position. There was no new
  editor request at UTF-16 offset 1520. Returning to Split settled
  at 722 without earlier navigation and 0 after visiting Section
  0020. Both missed the expected rendered heading as well.

Guest archive SHA-256
`a08fa3e16f300b241bc9a2ab313ee25775023067900ea1cd3857f7650838a5c7`.
Log SHA-256
`1ef639952849d7eb0ef386774906042564292b960751e5dc119c043e16f09d6b`.

## Where the checks belong

1. Use the actual key document window in `WindowCoordinator`.
   Resolve the effective tab layout including the settings default.
   Check the mounted editor belongs to that tab and window before
   enabling or handling a command. Keep the licence window route
   in `WorkspaceCommands` and the marked-input checks. Refresh on
   attachment. Avoid work on ordinary typing.
2. `DocumentEditorSplitView` still consumes Outline clicks only
   against the matching parsed source. After setting a hidden
   selection, record its Markdown line through `rememberPreviewLine`
   with the same current frame, tab and exact source checks. Leave
   JSON selection, marked text, visible editor animation and later
   user scrolling with their existing owners. Do not give focus
   to a detached view.
3. All view checks are on the main actor. Revalidate asynchronous
   JSON formatting before applying it. Never keep a detached view
   alive to perform a command. No new periodic work, document scan,
   parser, network access, disk format, wording or shortcuts.

## Proof required

Repeat both tests in Debug and optimized Release, including the
actual editor offset, selection and rendered Preview on return.
Exercise exact and stale hidden sources, multi-selection, marked
input, command focus and the existing return-to-split cases. Keep
native keyboard access, title and selection semantics. Review the
integrated code before merge. Final installed and localized app
testing still belongs to its candidate.

## Mounted Debug result

Both original cases passed at dc75fbad in the private Mac host.
The selection included the hidden source checks, Outline jumps,
command refresh, scoped Find and JSON formatting. All 20 tests in
six suites passed in 21.586 seconds. Source review checked the
visible command owner and stale position guards separately.
Log SHA-256
`9e3375a566998381b547e4aba9e3f939f94563c30207091d41f8cced4ae9374b`.

## Immediate Outline navigation after a width change

The first protected Debug run of the editor branch at `69b4af64` passed
350 of 351 tests. In `readingAfterHiddenOutlineJump` with no previous
Preview jump, Split began at section 39. Preview Only started toward
section 80, briefly showed section 52, then returned to the old offset
of 1,933.5 points. It stayed there for the whole observation. Returning
to Split reached 3,975.0 points. Neither the hidden selection nor its
pending anchor failed. The earlier-position case passed both checks.

A separate diagnostic on the same Preview implementation recorded
each requested block and actual scroll offset. The initial diagnostic
could not distinguish Outline and Preview. The corrected one used the
existing wide-pane lookup. Four transitions without intervention and
four window resizes reached the target. For two further transitions,
returning the native clip to the original offset partway through the
animation reproduced the visible failure. The controller still named
line 161. The last request was for block 80. Neither a new request nor
an idle notification followed the interruption in the capture. This
locates a gap in the handling of an interrupted jump. The initiating
event in the uninstrumented failure is unknown.

For #6 and #18, retain the original immediate navigation and both
rendered checks. An explicit jump in an unpaged document gets at most
one check at the existing animation boundary. Compare the measured
offset with the requested block in the current frame. Reapply the
exact block without animation only if it has missed. Preserve end
clamping, tall content and Reduce Motion. A new scroll request, direct
gesture, replaced frame or disappearing view cancels that work. Use
the existing jump task and height index. Do not poll, change the
editor's selection, extend the input suppression period, add a second
geometry pass or alter the paged navigation algorithm.

Exercise the controlled interruption independently of the normal
route, cancellation and clamping. Rerun the rendered app checks and
the affected package suites in Debug and Release. This is separate
from visible syntax-paint timing and final candidate testing.

### Check after the final frame

At `17ec21dd` the ordinary mounted selection passed, including both
immediate Outline cases. Both controlled interruptions also reached
the destination. But the first **unforced** diagnostic transition
still failed. The trace showed the first check at 531 ms while
SwiftUI was still animating, followed at 559 ms by a reset to 1,933.5
and idle. The measured source remained 161. A nominal duration alone
is insufficient. Keep one pending jump until the existing timer
and either a completed animation or a measured return to its starting
position. Retain no scroll proxy while waiting for that final event.
Test both orders of those signals, cancellation, newer requests and
a delivery that has no idle notification.

### Comparing the first failure and the correction

The layout test ran on arm64 macOS 26.6.2 (25G83) in an isolated
guest. The [diagnostic extension](Outline-interruption.swift.txt)
can be appended to `SessionViewStateRoundTripTests+ReadingHandoff.swift`
in a private test copy. It uses the same 120 CRLF headings and the
same rendered checks as `readingAfterHiddenOutlineJump`. The extra
trace captured monotonic time, frame, phase, offset, source line and
requested block. Its prints are absent from the ordinary selection.
Case numbers are zero-based. Four cases leave the transition alone,
four resize the window and two put the clip back at the previous
position after motion begins. The two forced cases test recovery
from an observed effect. They cannot identify the event that
interrupted a natural animation.

At `66998f50` all ten reached section 80 in both layouts. The first
diagnostic **failed** during initial setup. It observed section zero
before the first restore to section 39. The first line 79 request
followed the width change by 11.48 seconds, beyond the existing
10-second check. This happened before the Outline click. Another
request for section 80 also occurred 182 ms after that first click,
so that case cannot prove the delayed correction by itself.

A separate run of the identical host with the builds idle passed
all ten cases in 54.220 s. The forced returns arrived 103 and 94 ms
after the request. Each received exactly one correction, with no
intervening request. The viewport settled at 3,975 points in 435 and
404 ms respectively. This does not explain the first mount delay.
No timeout was increased. These are application tests with diagnostic
instrumentation, not a claim about release latency.

| Source | Observation | Raw log SHA-256 |
|---|---|---|
| `69b4af64` | Original Debug group, 350/351 | `60a242c76e1a47628773451d9cd0da70df1cb11d2f7a2053cc3c5368c7cc7648` |
| `513eeab2` | Traced session group, 40/41. Held Quit failed separately | `c086e34a44be49d8d0e87d20d7c116611aebbfc4b1e7247770c083d711ed3419` |
| `e402deee` | First diagnostic, ambiguous scroll view in all 10 cases | `8b81cb755aa05f18a076d1eb77d165e3d441ec80cd5b8c999eaff02326b7bb2e` |
| `b037a408` | Both forced jumps missed | `22e6bc007056fb1e98ee89fc3e5128828778f9dd5512a8a70aa44cece83d4f9a` |
| `17ec21dd` | One unforced jump missed | `7ea439dcd2b149b38414406446dec00bbcb71d334bc48ab6d6601d2cb0f2dfe5` |
| `66998f50` | Initial restore check failed | `503868670f0d8ea89ccd8157d3c2aecec082d6761b5ffc5634335e011cca519c` |
| `66998f50` | Same executable, 10/10 in isolation | `1fdf21ae5c623711aef83385e8fb69889de49a6ac298575b24139c2343322988` |

### Retaining the true starting position

Independent review of `66998f50` raised one more question. Publishing
a fresh parse invalidates the old frame's measurements. SwiftUI can
keep the physical page still and send no offset update. The next
jump could therefore start at a different position from the one stored
in the new frame.

A separate four-case control republished the identical document.
It required the same parser, a newer revision, the identical source
digest and the same visible section. All four reached the destination
in 27.297 s, including two forced returns. But every jump started with
a recorded offset of zero and a physical offset of 1,933.5. Another
ordinary request arrived in all four, so this control cannot establish
recovery by the landing check. Raw SHA-256
`f334201c4a91d5e04110da25b1a84e292f3d96779c8cfc35720986aa8d9e43a6`.

Repeating the four cases after confirming the new pane had settled
also passed (32.018 s, SHA-256
`be375639aa8f6b495b4d5c45a5553ac9a5cce7233653a31340c7e4976f7381de`).
All four still received a second request. The previous frame's
content-change retry remains armed until geometry changes. A direct
interaction cancels that retry. To separate the owners, exercise the
same unchanged clip after invoking the production phase handler with
tracking then idle just before the animated request. This is a controlled
ordering. It does not show how often a trackpad produces that sequence.

Both controlled interruptions then failed at `66998f50`. The [stationary
reparse fixture](Stationary-reparse.swift.txt) also includes the
unchanged and resize controls. For this diagnostic only, the private
copy called `previewPhaseDidChange(.tracking, using: proxy)` then
`previewPhaseDidChange(.idle, using: proxy)` immediately before
`scroll(to:)` in `scrollEager` for an animated request at line 161.
With the earlier reanchor cancelled, the clip started at 1,933.5,
reached 2,316.5 or 2,311, and returned to 1,933.5 without reporting
idle. Neither run reached section 80 in Preview Only. Both controls
passed. SHA-256
`23224160707390320522c7010548f20dfc16160a4aa9487a3962f0a9dbac8eaf`.

Use the old offset of the first observed motion for the landing check.
It describes where the clip actually moved from, even after a parse
with no layout change. Keep it local to that jump. Do not reuse an old
block measurement, restore authority over a new frame or write any
offset into the editor. Keep the same frame, scroll and interaction
guards, the same timing and the one-correction limit. Exercise the
first transition occurring on either side of the deadline. Check both
normal gestures and interrupted navigation after the fix.

### Results with the first physical offset

At `763428e525c6808ba77f7f19759df1bc088f7582` the same four
diagnostics with the content-change retry cancelled passed in
32.419 s. Both interrupted requests returned to 1,933.5 points,
received exactly one correction (417 and 412 ms from the request)
and landed at 3,975 points (433 and 425 ms). There was no intervening
fraction request. Selection, top source position and exact text
matched after returning to Split. The ten original cases also passed
in 54.552 s in a separate process. Both receipts are from the
instrumented Debug host on macOS 26.6.2. The controlled cases call the
phase handler. They do not simulate a physical trackpad in an installed
app or establish the original cause of every spontaneous reset.

The independent source and trace review agreed that the second
failure was addressed. A deterministic package check exercises the
first physical movement after the nominal animation window. The
remaining checks cover timing on both sides of the deadline, idle
and interrupted animations, supersession, cancellation, clamping,
geometry ownership and direct gestures.

| Check | Result | SHA-256 of the log |
|---|---|---|
| Tracking and return after reparse | 4/4 | `dde795efb3eeaca648768f4e804f7e9f711d3d57d55fba9e232e3d3b1548a6c4` |
| Immediate navigation | 10/10 | `a18cb67daabce6cb1e3b0e6cdf72cae62923671121aa47ffb09b250719246719` |
| Debug guest Preview selection | 295/295 | `b05236bbf1913d164080d4a6613f261115d52b6090fda6cd3a91f28ca2ac10e6` |
| Debug Xcode catalog test | 1/1 | `1096d34b1441bb388d216ba8c83623a9773c22b260321dbc81339077fde5f1bc` |
| Release guest Preview selection | 295/295 | `4c9ced86b82591b712cfdcd65492c399ac9d778e54eb10965eb3dc9d717587bc` |
| Release Xcode catalog test | 1/1 | `609ea510962b6bf120e553fd538fac15dafa435f8e1e784c2e6d7796525243ea` |

The earlier guest selection at `66998f50` passed 294 of 295. The
remaining test, `onlyTheGeneratedOmissionUsesTheViewLanguage`,
stopped at `xcrun` exit 72 because this guest has no Apple developer
tools. Guest log SHA-256
`1dbeb43903e91f501437cc235283ee1ca8ff622d671ffd0a168d5a693b5977fd`.
The same test binary passed that one compiler-only case on the
development Mac using a temporary home, log SHA-256
`6f2b6ca2aee757fafe894d4506492782dcbc539b8523bf722e65fbc4ea9f4b4b`.
For both new configurations the same split was applied up front.
Only this headless catalog compilation and lookup ran outside the
guest. It checks the English, French, Japanese and Polish messages
and the original source bytes.

See [unwrapped lines and delayed mounting](unwrapped.md) for the
separate checks when the saved insertion is beyond the right edge.
