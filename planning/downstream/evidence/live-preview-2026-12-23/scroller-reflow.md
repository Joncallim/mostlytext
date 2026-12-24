# Caret reflow with an auto-hiding scrollbar

## Change in the design assumption

The [package job](https://github.com/Joncallim/mostlytext/actions/runs/51390912334/job/158784977916) failed nine expectations on `3395086cf1512318420cb4e61c34702877e71756` with the [notification fixes](repeated-insertion.md) already in place. Keep this separate from the deferred highlight latency target. A visible edit must stay on screen regardless of the user's scrollbar preference.

The previous measurement assumed that an unchanged reader position meant an identical clip rectangle. With legacy scrollbars and the editor's normal auto-hide policy, TextKit temporarily reports a 284-point document under a 290-point clip. AppKit hides the vertical scrollbar. In a mounted guest trace the clip changed from 533 to 550 points wide at the same origin (−59, 0), with the same height, focus, insertion and revision. The old rectangle check refused the correction. Keeping the scrollbar visible left the same short document and a stable width, and the repair ran. This reproduces the failure locally. The hosted log contains the final range and caret assertions but no scrollbar trace.

## Boundary and proof plan

Keep the one existing edit anchor and the single settled coverage check. Require a visible insertion at capture, the same edit, storage, parse and presentation, live responder and clip, unchanged selection, and no intervening navigation or composition. A width change alone can accompany vertical reflow. Remeasure against the current geometry and constrain the final correction against the live document. A width change must never authorize a horizontal jump. Any new scroll, focus loss or other owner invalidation still wins. Keep the exact geometry requirement for applying styles. No new timer, forced scrollbar setting, full-document layout, change to the editor's text or release threshold.

Exercise ordinary and wrapped edits under legacy auto-hide in the real mounted editor, including explicit same-origin reader navigation and focus departure. Retain the previous scenarios, original selection, source fidelity, stale presentation and repaint checks. Use a separate before and after run and preserve the unmodified first hosted failure.

## Narrower implementation after the failing control

The mounted regression at [cc9d3f95](https://github.com/Joncallim/mostlytext/commit/cc9d3f953a8de31e4c0ef326a78d79f7591a65ae) failed on the unmodified product in both positive cases. A diagnostic allowing width differences still failed and moved the clip sideways. The scroll view constrained the request against the short frame. Reject that approach. Keep the original exact bounds checks, including real window resizes.

TextKit calls the text view's frame setter directly, bypassing the editor's existing height meter. For an already visible and measured insertion with an auto-hiding legacy scrollbar, retain enough height to keep the clip scrollable during that one redraw. Limit only a reduction at the same width and never exceed the existing frame. Do not request layout from inside the frame setter. Use the existing weak request and its lifetime. No persistent minimum size or additional ownership.

## Reproduction and verification

A disposable Apple silicon guest ran macOS 26.6.2 (25G83). Tests used the locked MacDownKit package, `swift build --force-resolved-versions --build-tests -Xswiftc -enable-testing -c debug` or `-c release`. The locally built test executable was checked by digest in the guest and run through the Swift Testing helper with `--no-parallel` and the filters below. The guest held only synthetic documents. No owner app launch was involved.

| Input | Result |
| --- | --- |
| Hosted merge `db48015e` over `5a8ae576`, [first failure](https://github.com/Joncallim/mostlytext/issues/18#issuecomment-8007829373) | 4,168 tests in 612 suites, nine failed expectations. Paragraph and wrapped caret bottoms were 526.4 and 507.2 points. Both exceeded the visible bottom at 290. |
| Diagnostic `case68c`, based on `3395086c`, auto-hiding legacy scrollbar before the initial parse settled | All three original failed expectations and the six failures from same-selection and repeated-paint notifications reproduced. Both user cancellation controls passed. Forcing a permanent scrollbar in the four original cases passed. |
| Diagnostic `case68d`, accepting a width mismatch | The three original failures remained. The requested vertical scroll was clamped to zero. The horizontal origin moved from −59 to about −57.18. |
| Diagnostic `case68e`, same binary with a temporary size limit on and off | All four original cases passed with the floor. With it off the three failures returned. The setter showed 284 requested and 291 applied when enabled. |
| Test-only commit `cc9d3f953a8de31e4c0ef326a78d79f7591a65ae`, Debug, `autoHidingScroller` | Before the fix, three failed expectations in four cases, at the same caret coordinates as the hosted job. |
| Repair `aef1ae7efa06b81cb2988f7fd181334ccdd6334e`, Debug, `ViewportCaretReflowTests\|EditorSourceRevealTests` | All 12 methods passed, including the four new cases, twelve notification combinations, both height controls, reentrant navigation and missing layout. |
| Same repair, optimized Release, same two suites | All 12 methods passed. |
| Same repair, Debug and Release, `EditorCoreTests\|HighlightingTests\|ThemesTests` | The two performance suites below were excluded here. Each configuration reported 1,269 methods in 181 suites. Debug passed 1,253 with 16 skips in 495.928 seconds. Release passed 1,254 with 15 skips in 261.921 seconds. The opt-in skips remain uncredited. |
| Same repair, Release performance controls | All four `HighlightPerformanceTests` and five `EditorHundredCaretPerformanceTests` passed separately. The 1,000,008-byte full-highlight control took 243.390 ms. The 100-caret mounted insert took 9.417 ms. Neither measures a single keystroke to visible colour. |

SwiftFormat 0.63.1 found zero changes in 1,699 checked files. Strict SwiftLint 0.65.1, 42 catalogue and string checks, the locale inventory and both compliance modes passed. An independent source review checked the weak request, cancellation, reentrant layout and the integration with the separate final-row protection. Exact-head hosted checks, signed acceptance and any end-to-end timing claim remain separate. The 50 ms target stays open for 1.0.1.

## Record hashes

SHA-256 values cover the original job log, private diagnostic diffs, test executables, transcripts and reviews. The diagnostic probes were confined to a separate working tree. Their switches and logging are absent from the product and committed tests.

```text
a1ad837ddf907abcae0de68eefbfd1e3520298e71adbdb588643abb459790f8d  158784977916.log
3050ee598d806992602cba00157bfeadfa9f73ace2978b831783a4b182c0b991  case68c/MacDownKitPackageTests
0ccb91e366205002f32b5f909a90cfe0aea43d71cd1cf90c0283d0c91cc12b65  case68c/probe.diff
be95477bfd257ee220970980783e29f6d2556efa68be7c188550b0935dbdd68d  case68d/MacDownKitPackageTests
5b29b547f37a04b09f4be93e7d55ba948943dabf2401f4df8b7a5b0bd507f512  case68d/probe.diff
18ffacc4443df2630aa3dd3940efe3479df00abde197bfea3c16beaef3f7cdf1  case68e/MacDownKitPackageTests
eca15a51277b86143feb307b9cf660288112c1fcb5baf9cb265a63d68f2e0e1a  case68e/probe.diff
76df25bf7eb4edb169aeaa026fc6bd06a3e0c1d0690d9dfc6a1b3f81554f15d3  green68/MacDownKitPackageTests
a4ef86ca084237d30ae22860eaf14450746e4a37eb20c9354a8743d9d29c5421  guest23-p8-case68c-alllegacy
f17f15c125ce77c878c7f665b16d5447b53382fb4f1314ff39d5db3937bb6d5b  guest23-p8-case68c-always
cb5b355c61bff4154bc6eee1cad621971ac593bc5ef61ec49c1824500f1e2704  guest23-p8-case68c-alwaysfixed
5e060afdbf66067171dfde0f78a99120bd8206ef49cdde6643e42307ad419a40  guest23-p8-case68d-always
f5c8fdef98b7b583ff4b043ab54934031ae572af5ccf611bc9c572f53c372f94  guest23-p8-case68e-floor0
53680fc161e646c2fc18fe6b4edfc0fa8874b91689eac1e111c4b2ddec990fea  guest23-p8-case68e-floor1
507734029054dae5a46c07cc4aa57fff66f6c4f6db0fca3b702fce79c175c54f  guest23-p8-green68-all
f1ae6c695ace164ccbb1728c5381b0f23b02f873c1cad45cdecc2a04d76f96b6  guest23-p8-green68-focus
d386bb42333e2a424e44176a8bbb336de6b3f829754261a95417bb3e92d917d9  guest23-p8-opt68-all
8d32c38b6590bc8ac3d1eda238cda487de3f0b1ae4f919f1d16b82abebeaec9e  guest23-p8-opt68-budget
b770fcd806e8ac0af319e63d15c361f108a0e8c7c63356f95f2897938dfacf5a  guest23-p8-opt68-focus
938083a98d94a5f6977c30a96f6a490caa710bf3d2f497d49cb27991624cd35d  guest23-p8-opt68-hundred
7b6d57dd8c2786584fed7128bfb8aecbe13dac664ebc21e9932c5bd4b7d1dcc2  guest23-p8-red68-legacy
3bcbefa2d2d0a9a5e78e5c9e82a8ef0cc20fb5d727f7f1c84557e131490f906b  opt68/MacDownKitPackageTests
6539d69ef896d01da61a8c547eea0d2fd2bd031bb47481a011bc9adbace4d860  red68/MacDownKitPackageTests
5a153d8fbd669a4d87bda7d37b877e5ede44cb08870ae81fea4ea86cc746030e  review-68-caret.md
558253eb44d75b604eb9b7422c78f22b240ad03c412f4bbcaedc40bbc25109cb  review-68-scroller.md
```

[Follow-up on immediate caret visibility during resize](reveal.md)
