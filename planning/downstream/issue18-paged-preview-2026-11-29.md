# Bounded Markdown Preview for large block lists

## Owner summary and baseline

On `main` `261007dfa9b11fb3905334bfc0a83a783f3694f3`, protected Release testing opened an exact 1,048,576-byte Markdown file in Editor Only, edited and saved it, then stalled for more than 22 seconds when Preview Only was activated. The sampled main thread spent most of its time in SwiftUI layout with `TextualMarkdownPreview.body` present. The same bytes in Plain Text and Markdown syntax mode were responsive. This makes Preview layout a strong lead, not an established sole cause. PR #358 starts from `55dd53c2c112df712d3e569413e80f6bc1dbff22` and repairs a separate visible-block reload reset. Its hosted and protected pass-after remain distinct from this scale work.

The current Preview eagerly puts every top-level block in one `VStack`. The protected fixture contains roughly 25,000 heading/prose blocks. `PreviewBlock.blocks` and the parsed map are fast enough on a different 1 MiB Release corpus that they do not alone explain the stall, but contribution preparation, SwiftUI construction and Textual layout still need separate timings. A direct `LazyVStack` substitution violates two current assumptions: Textual children may first report zero height, and `ScrollSyncController` treats missing offscreen heights as unknown source position.

## User journey and invariants

Opening a full-size Markdown file displays its first authored content without a frozen window. Scroll, far heading navigation and return visits render the same blocks on demand. Preview and Editor follow one another, including a tall block's position. Reload, editing, theme, font and layout changes preserve a valid source-line anchor. Math, diagrams, images, links, text selection and accessibility retain their existing local/offline behavior. Authored bytes, selection, undo and dirty/conflict state are never changed by Preview realization.

An unloaded block is not omitted content. It occupies provisional space only until its page is realized; a visible page must render its actual blocks and publish real geometry before claiming an exact position. Provisional heights never determine Preview→Editor source identity. Existing small-document eager rendering remains the control path. The 50 ms input-to-visible-highlight criterion and 8 ms viewport-slice target remain separate from Preview activation time and are not raised.

## Ownership and state

`Preview` package owns the paged layout, source-line/block map, page geometry and scroll authority. App `DocumentEditorSplitView` continues to own parser, contributions, math, resource grants and document lifetime. No renderer dependency or content transfer is added.

For more than 512 top-level blocks, divide the immutable `[PreviewBlock]` into contiguous pages of 64. A `LazyVStack` has page IDs; each realized page owns an eager `VStack` of at most 64 existing `BlockView`s. A positive provisional page extent keeps Textual's asynchronously populated children realized. The provisional extent is removed after all page children report positive rendered height in one transaction. The current `PreviewHeightBatch` retains measured heights by exact block ID and rejects stale callbacks; page IDs and pending navigation are tied to the current parsed source identity.

The existing `ScrollSyncController` keeps the exact line→block lookup and echo suppression. In paged mode, Editor→Preview requests scroll to the containing page ID, then the exact block ID after that page is realized and the block has a positive height. Preview→Editor uses the actual top visible block ID and within-block pixel offset from realized geometry; it must not invert a global offset against estimates for unloaded pages. Any active user gesture is distinguished from layout or programmatic scroll as in PR #358. On a new parsed frame, page geometry and pending navigation from the old frame lose authority, while the last valid source-line reading position is remapped.

When a page has a renderer error or a pathological single block, the existing per-block literal/oversize fallback still applies. An unmeasured page remains provisional and cannot report an invented source line. Teardown cancels pending navigation and drops resource callbacks through existing document/window guards. Offscreen pages must be reachable by ordinary scroll and VoiceOver navigation; virtualizing view nodes is acceptable only if accessibility can reach their content on demand.

## Verification and stop conditions

First add one deterministic source-equivalent corpus of exactly 1,048,576 UTF-8 bytes, record its SHA-256, UTF-16 units, line count and top-level block count, and run its mounted Preview baseline in hosted optimized Release with a bounded process timeout. Preserve the first failure. Keep a small eager control. The same test must then check first actual text/positive height, a far heading jump and return, Preview→Editor source agreement, tall-block within-position, and a visible replacement while page work is pending. Capture mount count, peak resident size and separate parse, block slicing, contribution, mount and first-content timings. A placeholder, scheduled task or successful parser callback is not visible-paint completion.

The initial full-size test stops its timer at mounted authored accessibility text and an overflowing native Preview. That is an activation signal, not a pixel-paint or 50 ms highlight measurement. A later passing claim needs visible geometry or bitmap evidence and the additional navigation controls above. The hosted workflow verifies the exact selected test identifier and result count from xcresult so a successful build cannot be mistaken for execution.

The test's 10-second wait is cooperative: synchronous main-thread layout can prevent the wait from advancing. The owned runner's 600-second process limit, with samples at 120 and 240 seconds, is the effective fallback. The workflow records both bounds in `probe-contract.json` and retains the first log/result bundle even on failure.

If the lazy page cannot reliably realize a Textual child after its zero-height first layout, or the visible-block source cannot be established from actual geometry, stop before merging a degraded Preview. Do not claim #18 closed until full-size input-to-paint timing/oracle checks and protected Release acceptance pass. #12's candidate and full manual matrix and #19's historical trigger remain open.
