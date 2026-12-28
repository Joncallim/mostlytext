# Bounded Markdown Preview for large block lists

## Owner summary and baseline

On `main` `261007dfa9b11fb3905334bfc0a83a783f3694f3`, protected Release testing opened an exact 1,048,576-byte Markdown file in Editor Only, edited and saved it, then stalled for more than 22 seconds when Preview Only was activated. The sampled main thread spent most of its time in SwiftUI layout with `TextualMarkdownPreview.body` present. The same bytes in Plain Text and Markdown syntax mode were responsive. This makes Preview layout a strong lead, not an established sole cause. PR #358 starts from `55dd53c2c112df712d3e569413e80f6bc1dbff22` and repairs a separate visible-block reload reset. Its hosted and protected pass-after remain distinct from this scale work.

At that baseline, Preview eagerly put every top-level block in one `VStack`. The protected fixture contains roughly 25,000 heading/prose blocks. `PreviewBlock.blocks` and the parsed map were fast enough on a different 1 MiB Release corpus that they did not alone explain the stall, but contribution preparation, SwiftUI construction and Textual layout needed separate timings. A direct `LazyVStack` substitution violated two then-current assumptions: Textual children may first report zero height, and `ScrollSyncController` treats missing offscreen heights as unknown source position. The paged implementation described below subsequently merged; the dated evidence in this document preserves its development sequence.

## User journey and invariants

Opening a full-size Markdown file displays its first authored content without a frozen window. Scroll, far heading navigation and return visits render the same blocks on demand. Preview and Editor follow one another, including a tall block's position. Reload, editing, theme, font and layout changes preserve a valid source-line anchor. Math, diagrams, images, links, text selection and accessibility retain their existing local/offline behavior. Authored bytes, selection, undo and dirty/conflict state are never changed by Preview realization.

An unloaded block is not omitted content. It occupies provisional space only until its page is realized; a visible page must render its actual blocks and publish real geometry before claiming an exact position. Provisional heights never determine Preview→Editor source identity. Existing small-document eager rendering remains the control path. The 50 ms input-to-visible-highlight criterion and 8 ms viewport-slice target remain separate from Preview activation time and are not raised.

## Ownership and state

`Preview` package owns the paged layout, source-line/block map, page geometry and scroll authority. App `DocumentEditorSplitView` continues to own parser, contributions, math, resource grants and document lifetime. No renderer dependency or content transfer is added.

For more than 512 top-level blocks, divide the immutable `[PreviewBlock]` into contiguous pages of 64. A `LazyVStack` has page IDs; each realized page owns an eager `VStack` of at most 64 existing `BlockView`s. A positive provisional page extent keeps Textual's asynchronously populated children realized. The provisional extent is removed after all page children report positive rendered height in one transaction. `PreviewHeightBatch` retains measured heights by exact block ID; page IDs, geometry callbacks and pending navigation belong to the displayed frame, which can change without a parsed source revision change.

The existing `ScrollSyncController` keeps the exact line→block lookup. In paged mode, Editor→Preview requests scroll to the containing page ID and also schedules a block-top jump for a target already mounted in that page. Target appearance retries that jump if the first attempt preceded page realization. A positive measured height then refines the within-block position; each distinct later height can refine it again because Textual's first positive height may be provisional. The pending target has a per-request identity as well as a source identity; a queued height-ready callback checks that identity before it can scroll. A new target, frame, direct Preview gesture or teardown retires the old request. This extra phase is necessary because an offscreen target at the bottom of a realized page may not publish positive Textual height until brought into view. Preview→Editor uses the actual top visible block and within-block pixel offset from realized geometry; it must not invert a global offset against estimates for unloaded pages. The view admits those callbacks only during a direct Preview gesture, so the eager mode's block-only editor echo latch does not suppress a genuine scroll within the same tall block. On a new parsed frame, page geometry and pending navigation from the old frame lose authority, while the last valid source-line reading position is remapped. A lazy page restores its positive provisional floor when it disappears, in case Textual's children return at zero height.

When a page has a renderer error or a pathological single block, the existing per-block literal/oversize fallback still applies. An unmeasured page remains provisional and cannot report an invented source line. Teardown cancels pending navigation and drops resource callbacks through existing document/window guards. Offscreen pages must be reachable by ordinary scroll and VoiceOver navigation; virtualizing view nodes is acceptable only if accessibility can reach their content on demand.

A hosted mounted replacement exposed a separate short-first-layout case in the eager control path: Textual reported a positive height for the changed tall block before its content had grown enough to hold the retained within-block offset. That first report consumed the one-shot reanchor, leaving Preview at a wrong offset after the later real height arrived. Keep the current frame's reanchor eligible for each distinct measured height, even after an initial height exceeds the viewport and reading offset. A stable height causes no new request; a new frame, direct Preview gesture or disappearance cancels the owner. Queue a restoration only with the owning frame's generation, then check that token when it executes so an old task cannot steal a later gesture or frame. If replacement content is genuinely shorter, the first positive-height reanchor clamps to its available position; later growth can restore more of the original position. This refinement is limited to the existing Preview geometry owner and does not make geometry callbacks into user scroll input.

## Verification and stop conditions

First add one deterministic source-equivalent corpus of exactly 1,048,576 UTF-8 bytes, record its SHA-256, UTF-16 units, line count and top-level block count, and run its mounted Preview baseline in hosted optimized Release with a bounded process timeout. Preserve the first failure. Keep a small eager control. The same test must then check first actual text/positive height, a far heading jump and return, Preview→Editor source agreement, tall-block within-position, and a visible replacement while page work is pending. Capture mount count, peak resident size and separate parse, block slicing, contribution, mount and first-content timings. A placeholder, scheduled task or successful parser callback is not visible-paint completion.

The initial full-size test stops its timer at authored text recognized in an AppKit-drawn bitmap of the clipped Preview view and an overflowing native Preview. `cacheDisplay` asks AppKit to render that bitmap; it does not prove when a frame reached the display. Synchronous text recognition also adds time to this result. Record it as time to recognized viewport rendering, never as presented-pixel latency or the 50 ms editor-highlight measurement. A passing mounted claim also needs the far-navigation, return and edited-text controls below. The hosted workflow verifies the exact selected test identifier and result count from xcresult so a successful build cannot be mistaken for execution.

The test's 10-second wait is cooperative: synchronous main-thread layout can prevent the wait from advancing. The owned runner's 600-second process limit, with samples at 120 and 240 seconds, is the effective fallback. The workflow records both bounds in `probe-contract.json` and retains the first log/result bundle even on failure.

The first paged implementation on `5e3bbe6e` [reached the mounted Release test](https://github.com/Joncallim/mostlytext/actions/runs/46185210495) and failed after 12.950 seconds because no authored Preview accessibility text appeared within the unchanged 10-second wait. This is a different result from the eager baseline's 60-second test timeout: it proves the test loop advanced, but neither visible content nor a successful Preview activation. The retained result lacks the state needed to distinguish an absent Preview scroller, missing cached blocks and a page that mounted without authored text. The next exact-head run records those states at the first bounded failure; it does not extend the acceptance deadline.

At `0757db9c`, the [bounded mounted Release run](https://github.com/Joncallim/mostlytext/actions/runs/46193924859) again failed after the unchanged content wait. Parsing had published all 1,048,576 bytes and 24,962 blocks; the lazy page reported 64 active children and a 64-block peak. The initial native scan listed one 399,076-point scroll document, but the test's Preview-only selection returned no unique overflowing Preview scroller. The same head's [mounted viewport Release selection](https://github.com/Joncallim/mostlytext/actions/runs/46193924780) failed two checks: the row-150 heading was not visible after navigation, and a tall block's replacement settled 314.052 points from its prior offset even though both measured block heights were 1,563.896 points.

At `816966c7`, the [full-size diagnostic run](https://github.com/Joncallim/mostlytext/actions/runs/46195841226) resolved the scroller ambiguity. The native view hierarchy contained an 883-point-wide Preview scroller with 855,852 points of content and a 203-point-wide overflowing outline sidebar with 399,076 points of content; neither was the editor, and both belonged to the mounted window. The test's former rule required exactly one non-editor overflow and therefore rejected the actual Preview before checking its content. The revised probe selects the wide document pane, retaining the same content deadline and all later navigation/edited-text assertions. This is a probe correction, not proof of painted content or a product fix. The viewport diagnostic from the same head records navigation and tall-block offsets separately.

That head's [Debug mounted viewport job](https://github.com/Joncallim/mostlytext/actions/runs/46195841213) reached offset 7,461 after the row-150 jump, but its bounded accessibility traversal returned no row-150 element. It also measured an unchanged 1,563.896-point tall block and a 350-point viewport while the replacement moved from offset 634.948 to 949. The next comparison increases only the row-specific accessibility traversal bound and records the actual restoration target and anchor in the hosted probe. Neither the larger traversal nor a matching numeric target alone establishes a visible row or repaired viewport.

The next [Debug viewport trace](https://github.com/Joncallim/mostlytext/actions/runs/46198285952) ruled out the 2,048-node accessibility bound: only 543 nodes were present, with no row-150 element after the jump. Its tall-block trace identified the wrong restoration geometry: the replacement first reported 1,163.896 points, leading to a 0.7457 anchor for the retained 606.948-point local offset; it later grew to 1,563.896, while the native scroller settled at 949 instead of the former 634.948. The schedule had retired the retry because the first height already exceeded the old 956-point threshold. A new deterministic test of that exact provisional-to-final sequence failed before the change and now passes in the four-case schedule suite. The mounted pass-after and pixel/AX evidence remain pending. Failure-only native viewport captures will be retained as hosted artifacts for visual inspection; they do not replace protected app acceptance.

The [post-repair Debug mounted run](https://github.com/Joncallim/mostlytext/actions/runs/46199962565) passed the tall-block case at 651 points versus its prior 634.948, with the final measured height 1,563.896 and a 350-point viewport. The row-150 case still failed after reaching offset 7,461, scanning 543 nodes without that heading. The first attempted failure image was absent from the artifact; the next run forwards its output path through Xcode's test-runner environment and records an explicit reason if bitmap capture is unavailable. This does not turn the failed row or full-size cases into passes.

At `fe51f285`, the [Debug mounted consumer](https://github.com/Joncallim/mostlytext/actions/runs/46201421145) still failed its accessibility-only row-150 search after reaching offset 7,461, but its retained clipped-view PNG (SHA-256 `58a700bffcb31c7de5a9bc663cd4cd57917297905f59a5bad4df0e035b14ac10`) renders `ROW-150-END` at the top, followed by rows 151–156. An independent Vision text read recovered those exact row labels and normalized bitmap frames. The [full-size Release run](https://github.com/Joncallim/mostlytext/actions/runs/46201421160) likewise failed its accessibility-only first-content search, yet its AppKit-drawn viewport PNG (SHA-256 `3376dc8869e8dd5e01050e3fe3bb1ac4cb0029046cea67bf01e99ceb94998de9`) contains `Section 00000` and its paragraph through `Section 00006`; independent OCR recovered the authored strings. These show that the clipped Preview views can render the expected content by the ten-second capture. They do not prove compositor presentation, an activation latency, or the still-unexecuted navigation/edited-text sequence. The mounted probes now recognize text from this clipped rendering when AppKit/SwiftUI has not published corresponding accessibility nodes. Missing accessibility exposure remains a distinct possible product issue and needs its own native check; bitmap recognition alone does not establish VoiceOver reachability.

The [first bitmap-recognition Release run](https://github.com/Joncallim/mostlytext/actions/runs/46204033268) passed its initial rendered-text wait and reached the next test line in 7.355 seconds total, then failed before far navigation because a generic Preview-scroller helper again required exactly one overflowing non-editor scroller. The large outline and the Preview both overflow, as the earlier native trace established. The test now retains the same wide document-pane selector through the full sequence and records the first recognized-render time immediately. This run proves neither far navigation nor the final activation timing.

The same head's [Release viewport consumer](https://github.com/Joncallim/mostlytext/actions/runs/46204033266) still failed the row-150 assertion. Its failure PNG has the exact earlier SHA-256 `58a700bffcb31c7de5a9bc663cd4cd57917297905f59a5bad4df0e035b14ac10`, and an independent Vision pass over that artifact again reads `ROW-150-END`; the in-test recognition returned no matching frame. The next probe feeds Vision the encoded PNG bytes, matching the successful independent path, and records either its first twelve candidates or a precise allocation/encoding/recognition refusal at the bounded failure. No viewport pass is inferred from the image alone. The [Debug revision job at `99143589`](https://github.com/Joncallim/mostlytext/actions/runs/46206539426) still failed the row-150 stable-frame wait, but its bounded diagnostic ran Vision on the encoded viewport and returned `ROW-150-END` through `ROW-156-END` exactly. The wait had required twelve consecutive matching frames within five seconds, a threshold chosen for cheap accessibility lookups; repeated synchronous bitmap encoding and Vision passes cannot meet that same cadence reliably. The revised mounted assertion requires three agreeing clipped-render frames for the bitmap path while retaining twelve for accessibility. It does not weaken the text or on-screen intersection condition.

At `99143589`, the [full-size Release run](https://github.com/Joncallim/mostlytext/actions/runs/46206539369) recognized the first viewport render after 1.552 seconds, then failed its far-heading condition after ten seconds. The retained clipped-view PNG (SHA-256 `cf95aa3dbbf3b30c4c609339c82f4630c3420007d12139deec74442befe973be`) shows `Section 12448` at the top and sections through 12453, while the request targeted `Section 12479`. That is exactly the start of the containing 64-block page: the first page jump happened but the block-local second jump did not. The page reports 64 active children and a 66-block peak, so the target can appear inside the realized page while its Textual height remains unmeasured offscreen. The revised navigation makes one block-top jump on target appearance and retains the pending target until its measured height supports precise refinement. This was the failing-before product case for the block-local correction. The 1.552-second result includes synchronous recognition and is not presentation latency.

The [exact-head optimized Release pass-after at `5c6e8245`](https://github.com/Joncallim/mostlytext/actions/runs/46209487214) executes the selected full-size mounted case once, with one pass and no skip or expected failure. The exact fixture remains 1,048,576 UTF-8 bytes/UTF-16 units, 24,962 parsed blocks and SHA-256 `ab324bbbd9e042518abac16949cd8258ef3b6ca3b33c1fc2aeea057935216173`. It recognizes the first clipped viewport rendering after 3.162 seconds, navigates to the far requested heading and back (native offsets 987,334 then 16), and recognizes the changed first-page text after 4.994 seconds. Peak mounted blocks are 66, with 130 distinct blocks realized. The reported times include synchronous OCR of an AppKit-drawn bitmap and cannot be used as display presentation or 50 ms editor-highlight timings. This pass is hosted app evidence for the paged path, not protected installed-app acceptance or VoiceOver reachability. The first failures above remain separate.

The [same-head Debug Preview consumer](https://github.com/Joncallim/mostlytext/actions/runs/46209487379) failed its viewport counterfactual checker after the deliberate mutant produced three failing native tests as intended. The ordinary mounted selection passed 66 tests and its image-selection control passed one. The checker still expected the old one-test viewport summary and stopped before the restored application run; the separate result verifier also retained the old initial and viewport counts. Its retained `preview-grant-app-tests-Debug-viewport` artifact records the first failure. These are harness count repairs, not a product or restored-app pass; the corrected three-test counterfactual and restored selection require a new hosted run.

If the lazy page cannot reliably realize a Textual child after its zero-height first layout, or the visible-block source cannot be established from actual geometry, stop before merging a degraded Preview. Do not claim #18 closed until full-size input-to-paint timing/oracle checks and protected Release acceptance pass. #12's candidate and full manual matrix and #19's historical trigger remain open.

## Same-source displayed-frame ownership amendment

On `main` `9a10d0a05aea8993610a8a862cc253cff17e7a97`, the parsed Markdown source identity can stay constant while image, math or other contributions publish a new `PreviewDisplayCache` frame. Unchanged blocks retain their block IDs. The existing geometry tracker, gesture authority and paged navigation used the parsed source identity as their owner, so a retired view could supply the new frame's visible position or authorize its scroll. A retired same-ID zero-height report could also clear the new frame's measured scroll height. This is a deterministic callback-ownership defect; it is a plausible contributor to the reported split-view reset, not proof that it caused that protected observation.

The repair uses the existing immutable `PreviewBlockFrameKey` for geometry, scroll-phase and pending-navigation authority. A new frame rejects old view callbacks even when the source bytes, revision and block ID match. Height batching stages early measurements with their frame key because SwiftUI may report a new child's height before the parent reconciles the frame; only measurements for the adopted frame publish. An old view can report after the new child without overwriting its staged height. Direct package regressions for retired visible geometry, old tracking/idle events and same-ID height ordering failed before the repair and pass afterward. The full-size hosted and protected installed-app reload paths, compositor paint and accessibility checks remain separate acceptance work.

## Alignment follow-up for the signed alpha

On the installed `b34b6464` alpha, Go to Line 40,000 reached the correct editor position while the Preview stayed near Section 09702. The [first draft's hosted run](https://github.com/Joncallim/mostlytext/actions/runs/47772140487) explicitly requested the right source line and rendered an earlier page. The [next run](https://github.com/Joncallim/mostlytext/actions/runs/47772470783) reached a native scroll offset at the end of the document with zero mounted Preview blocks during the preceding Outline-to-Final jump. Both failures remain independent evidence. [Installed report and follow-up](https://github.com/Joncallim/mostlytext/issues/18#issuecomment-7475219571)

The Preview package retains source-ordered pages and mounts all pages intersecting the viewport, plus the neighboring pages. Measurements and height changes recalculate coverage even when the viewport has not scrolled. Two spacers reserve space for pages outside the window. Newly mounted pages start with a positive estimate, then the window keeps their measured sizes when they unmount. Scroll geometry selects which pages to mount; it never turns an estimated height into a source position. A navigation request mounts the destination by source block index, then its native block anchor and actual height govern the final offset. Preview-driven position still comes from real block frames during an actual gesture. A new frame, explicit request, or user gesture retires old navigation authority.

The independent page-window tests cover the middle and the short final page, the mounted boundary, short pages in a tall viewport and measured extents after unmount. The end-to-end gate still exercises real Preview paint on the exact 1 MiB source with an expanded Outline, the last heading, the line-40,000 split alignment and the return. Also check large thumb and keyboard scrolling, tall blocks, image-height updates and VoiceOver at page boundaries before claiming broad acceptance.

## Editing at a distant page in private build 2

An edit or Undo should leave the caret and the same part of Preview in sight.
The [installed failure](https://github.com/Joncallim/mostlytext/issues/18#issuecomment-7892894812)
and [same-process comparison](https://github.com/Joncallim/mostlytext/issues/18#issuecomment-7893037990)
at `35cacfb5b8d3b145fbae33921b125137f696ba3d` expose three separate risks.
The existing test returns to the start before editing. It cannot establish
that editing far from the start works.

1. A new frame currently discards the mounted pages. Restoring the view can
   depend on either a measurement from an unmounted child or a scroll change
   at a stationary offset. Neither is guaranteed. Keep the mounted neighborhood
   through replacement, including the layout before the parent adopts the new
   block count. Prior page sizes may reserve space provisionally. Only new
   measurements can establish visible geometry. Reconcile the map, resolve the
   retained source position and mount its new page immediately. A direct gesture
   or newer request cancels this authority. The small-document path keeps its
   measured retry. Restore the target after a transient zero height, without
   issuing a fresh scroll on every vertical movement or clearing a signal in
   its own observer. Resource grants and their invalidation remain unchanged.
2. Each mounted row can carry a parsed document into SwiftUI comparison.
   Reject unequal revisions, settings and source digests before walking large
   strings. Preserve value equality across all fields, including manual models.
3. An animated editor jump can land at an old estimate while TextKit finishes
   layout. Recheck the selected fragment within the existing jump lifetime.
   Never regain control after a user gesture, selection change or teardown.

Test the stationary page with unchanged, growing and shrinking block counts,
stale offsets, a remeasured target and the return to line 1. Exercise the
mounted split editor with Outline, including insertion and Undo before leaving
line 40000. On a clean private installation compare the saved bytes at the
first check and again after settling, verify the caret and rendered heading
after both operations, then return to the beginning. Preserve first failures.
This changes no syntax policy, document persistence, dependency, exported
content or localised controls. A responsive save and correct Preview do not
measure the separate 50 ms input-to-visible-highlight target.

### When a page moves during the jump

The [first hosted run](https://github.com/Joncallim/mostlytext/actions/runs/50704013380)
on the branch at `6f507658` stopped at the earlier Outline jump. Its captured
screen starts at Section 12462 instead of showing Section 12479. The 537-point
viewport was at 750325 in 751983 points of content with 130 blocks mounted.
All 130 geometry cycle warnings occurred within 21 ms. The test had not reached
the edit. A mounted page or a previously visible block does not prove landing.

Keep the current window of measured blocks in content coordinates. Compare the
single scroll offset against those measurements, so every block does not have
to publish a new frame at every step of an animated scroll. A target can move
inside a page whose outer height stays constant. Include its actual position
when refining a jump. After an animation, correct an offscreen destination
without animating the correction. Only the current request and frame can do
this. A direct gesture, replacement, new request or disappearance cancels it.
Retain source-line semantics and the measured block and page coverage checks.

### Live source checks during a split edit

A development VM sample of the split edit on `1aaf8fb4` found repeated
UTF-8 element comparisons in PreviewSourceBinding.isCurrent. Preserve all
three comparisons and the separate comparison before admitting a resource
load. Route them through FileCore's exact comparison. Identical immutable
storage should require no character reads. Distinct storage still needs
literal comparison, including the last character and composed vs decomposed
Unicode. Neither a digest nor an identical revision confers access alone.
Test the read count with an instrumented immutable NSString and verify the
probe can observe reads. Retain all lifetime, frame, grant and focus checks.

### Avoid replacing unaffected text during edits

On the development VM the first check on `a373c67d` still found old bytes.
During the edit and Undo, 118/327 and 77/354 main-thread sample observations
included slow String comparison under AttributeGraph. Its stack does not
identify a field. Move the existing mutation generation before the large
body in FileDocument, without changing equality, serialization or mutations.
The paired experiment reduced those counts to 5/327 and 6/355. Preview still
briefly jumped to Section 10020 as ordinary Textual blocks remounted.

Keep an isolated, denial-only subtree for source-owned blocks whose parser
can supply neither references nor attachments. Pending analysis rejects
links and images. Prepared input must have no markers or references and
must preserve the exact source. Both loaders always deny in this subtree.
Changing to a resource-bearing block must create fresh state. A reader,
its cache and its lifetime must never cross this boundary. Keep exact source
and base URL identity and the existing parser, including markup formatting.
Changing a grant or source still retires all resource-capable state.

History replay also rebuilds the line index synchronously. Read large text
in bounded UTF-16 chunks, joining CRLF across buffers. Keep the incremental
rescan unchanged. Verify offset parity and read counts independently of
end-to-end latency. No change to timing limits or parser admission.

### A jump into a page that has never been mounted

On `19a017b5` the first click on Section 12479 from the beginning selected
line 49917 in the editor, but the Preview remained blank after 20 seconds.
Visiting Final and retrying brought the heading into view. Disabling
animation alone still reproduced the blank. A temporary development trace
showed the measured destination intersecting at offset 752057, followed
2.65 ms later by an old offset of zero. The second event dropped the
request and replaced pages 388..<391 with 0..<2 before any ready signal.
A provisional intersection must not release the destination. Pin it until
the current request's measured scroll has been checked, and protect it
again if its measurements change. Preserve cancellation on direct gestures,
new requests, frame changes and teardown. Keep the existing animation.
Exercise the first jump after a fresh launch before warming the final page.

### 21 December 2026 · A stationary page must stop reporting changes

Private build 3 restored the line 40000 edit and Undo. It also exposed a
[separate freeze](https://github.com/Joncallim/mostlytext/issues/18#issuecomment-7902790706)
when jumping from the beginning to line 24963 in split view. The destination
paragraph is block 12481 on page 195. A trace kept the same three pages
mounted, yet the leading page's measured height increased by about
0.000000000039 points on successive layouts. The estimated minimum height
came from subtracting large cumulative positions. Feeding rounding noise
back into those positions kept the layout busy.

Check for a material height change before writing SwiftUI state. Allow four
floating-point steps at the page end for cumulative arithmetic. Keep actual
subpoint reflow, target correction, viewport changes and user gestures.
While the owner's initial frame is unavailable, derive one block array per
immutable view value. The old fallback could rebuild all 24,962 blocks for
every visible child during a cold layout.

After the existing final caret check, refresh the current line, gutter and
mounted Markdown styling once if the jump still owns the editor. A width
change may reflow the visible paragraphs without a final bounds notification.
Use the existing painter and release its weak callback with the viewport.
Do not initiate a new parse or change text, selection or scroll authority.
Test cold and warm jumps, the 24963 return, and the layout switch at 40000.
The separate 50 ms performance target still requires measured evidence.

### 21 December 2026 · Repaint cached lines after a long jump

[Installed build 4](https://github.com/Joncallim/mostlytext/issues/18#issuecomment-7904911035)
resolved both sustained freezes. A further trip from line 49839 to 1 could
leave some or all headings plain until the next scroll. In an instrumented
replay the second return had the same six tokens and rendering attributes
as the first, at offsets 0, 84, 168, 252, 336 and 420. Only the first return
displayed all six colours.

Reuse the bounded presentation notification already used for a published
parse when the existing owned caret jump settles. Coalesce the requests
and leave ordinary scroll refreshes unchanged. Verify the exact destination
and return ranges in the mounted test, then check the displayed glyphs on
repeated round trips. Preserve selection, source bytes and parse count.
This change is subsequent to build 4. The 50 ms gate remains separate.

### 21 December 2026 · Paint a completed edit before yielding

Large Markdown edits could leave a finished parse waiting for a second
main-actor turn before TextKit received the new colours. On the build 5
source, an in-word edit through the mounted editor performed zero viewport
validations and zero presentation notifications during publication. The
regression measures both changes around the production callback.

Distinguish invalidation from delivery of a current parse. Keep invalidation
deferred during storage edits. Once the session accepts a result, validate
the bounded live viewport and notify TextKit in that same turn. Consume
redundant queued work, allow one deferred attempt if layout has no visible
range and leave marked text alone. A late plain-text refresh must not
replace a current parse. Teardown disconnects the styler.

The same edit now produces one validation and one notification before
publication returns. Check lost and restored layout, composition, viewport
admission, stale results and teardown separately. These counts measure
dispatch only. Keep the original 50 ms input-to-visible-paint target,
including display, and the prior failed timings.

### Verify the position of short destinations after explicit jumps

Go to Line and Outline ask Preview to put a short block at the top. A single
visible point at the bottom currently counts as success even when the next
heading is still below the viewport. The hosted [line 40,000 timeout](https://github.com/Joncallim/mostlytext/actions/runs/50844348288/job/156924540854)
does not identify which of its combined checks failed. Test this narrower
geometry error independently and report the individual observations if the
mounted test times out again.

Keep the current request, frame identity, cancellation and settling delay.
At the existing verification step, compare the rendered top with the clip
for an explicit jump to a block that fits. Account for the inter-block gap
and the limits at the beginning and measured end of the document. Use the
existing single unanimated correction on a miss. Never use estimates from
unmounted pages to verify alignment. Preserve ordinary scrolling, tall-block
anchors, the pinned destination during a correction and all timing limits.

### Read the visible paragraphs once for an immediate validation

[The measured edit run](https://github.com/Joncallim/mostlytext/actions/runs/50870201588)
missed the 50 ms limit on beginning, end and structural edits. The companion
sample shows TextKit filling layout invalidations both when choosing the paint
range and inside its synchronous provider. A scroll-view read counter confirms
three geometry lookups for one unchanged viewport. This does not attribute
all the time in any one edit to layout.

Use the session's measured range once, only for the exact synchronous request
made by the painter. The pinned validator does only range arithmetic before
calling its synchronous provider. Never carry a measurement past validation,
a different request, or cleanup that can reenter TextKit. Async and later
providers must measure the current clip. Reject retired or replaced storage
and marked text. A missing parse still clears only the current visible range.
Keep the full-parse oracle, authored text, timing boundaries and thresholds.

Check the storage, generation and visible rectangle again when validation
returns. If a callback superseded this request, do not record a successful
pass or send an attribute-edit notification for the previous viewport. This
guard does not undo rendering attributes already applied inside Neon.

### Preserve line indexing and test coverage on slower Macs

The [Intel run of the build 8 repairs](https://github.com/Joncallim/mostlytext/actions/runs/52285146684/job/161694682581)
took 339 ms to open the 1 MB editor fixture against 300 ms. The chunked
reader on main at `cdfdc870` still had the same inner loop. On the identical
1,000,038-byte source, changing just that loop reduced a local Debug line
scan from 99.5 to 7.6 ms (seven-run medians). Both optimized scans were
under a millisecond. This isolates a cost in Debug, without attributing
the entire open time to it.

Keep the bounded reads introduced for Undo. A cursor over the array
reduced the Debug cost but added about 0.13 ms in Release. Borrow the
fixed buffer for the loop to preserve the optimized path. The pointer
never escapes. The cursor starts at zero and stops at the number of
units read, which cannot exceed the buffer capacity. Keep CRLF handling
across chunks and every incremental rescan unchanged. Check the line
offsets, final partial buffer and read sizes. Keep the existing opening
measurement through visible layout and its 300 ms limit.

The same run exceeded the pre-edit probe's three minutes. Group the 12
edits by their eight original 1 MiB documents. Each group may share only
the immutable pre-edit root. Never mutate it or reuse a post-edit tree.
Keep the six distinct fresh full parses, local parses, visible capture
comparisons, six refusals and original three-minute limit. Compare all
named results and input bytes against the ungrouped probe.

The 10 MB parser separately exceeded 60 seconds, as in an
[earlier Intel run](https://github.com/Joncallim/mostlytext/actions/runs/47855258422/job/146754383347).
Keep that limit and the full package timeout. Record the first failure
and comparison runs separately. None of these timings measures input
through visible highlighting.

In the final local comparison, 15 interleaved trials of the original
and revised scans gave Apple silicon medians of 99.49 and 5.60 ms in
Debug, 0.484 and 0.491 ms optimized. The same exercise using translated
x86_64 code measured 224.57 and 5.46 ms in Debug, 0.490 and 0.482 ms
optimized. Each configuration agreed with an independent offset scan
on 1,541 cases including partial buffers and split terminators. These
are component measurements. They do not establish native Intel timing
or an improvement in the speed of the shipping app.

All 35 line index, pre-edit and parser tests passed locally in each
configuration with the committed lock. The probe took 38.370 seconds
in Debug and 23.968 in Release. Its ungrouped Debug run took 48.823.
The 12 pairs of original and edited bytes and all reported decisions
and capture counts matched. The 10 MB test took 6.830 and 2.250 seconds
respectively on Apple silicon. Its parser and time limit are unchanged.
