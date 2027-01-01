# E23 Mac integration implementation

> Current reading guide — 3 November 2026: initial baseline and “current” source
> observations in the dated architecture below describe their original snapshots.
> Later merged source/identity/notice changes are summarized in
> [acceptance status](ACCEPTANCE_STATUS.md) and [remaining engineering](ENGINEERING_REMAINDER.md).
> Source integration does not establish native acceptance. Quick Look's QL-REPLY
> feasibility probe, held preview/current-line activation and other named native
> prerequisites remain binding; a documentation update does not skip them.


## Owner summary

Give MostlyText one coherent theme across its editor, native Markdown preview
and export, then add safe custom themes and a bounded Markdown Quick Look
extension. Source stays authoritative and first-party rendering stays offline.
This architecture consumes the detailed contracts in
[the E23 handoff](downstream/issue-113-handoff.md); it does not mark E22 or E23
accepted or replace the final CORTANA evidence gate.

## Current baseline and first executable unit

Current master is 15c0fae22f7618e94c82681227057c66011be2a9; the accepted
integration baseline is 7b8b4055796d7452fc6dd1b27ced71470c92623c. Theme and
presentation interfaces are the same on these baselines. The current-line
PR #520 remains separate and its native/performance failures are not waived.

Themes currently owns Theme, EditorChrome, capture fallback, immutable bundled
resources and independent appearance slots. ThemeController already checks
slot appearance; do not reimplement that old handoff finding. PreviewTheme
hard-codes links and independently mixes colors. ExportThemeStylesheet has a
second set of mixes. NeonSyntaxHighlighter applies editor chrome directly.
Only two bundled themes exist, and there is no Quick Look target.

The first bounded unit changes only these already-stable value interfaces,
presentation adapters and bundled theme data. It does not depend on E22's
outstanding native acceptance and does not redesign any editor behavior.
The remaining custom-theme, presentation and Quick Look units retain their
handoff prerequisites and named feasibility probes before implementation.

## Semantic palette contract

Themes owns immutable ResolvedPresentationPalette, derived from a value Theme.
It resolves editor background/foreground/caret, selected background/foreground,
current line, gutter/status, invisibles/secondary carets, heading/link, muted/rule,
code foreground/background and quote foreground/background/border. Existing
capture fallback remains authoritative for heading/link. Missing roles get one
deterministic fallback here; adapters do not invent another palette.

PreviewTheme and ExportThemeStylesheet consume the same values; export keeps
its existing print-safe structural overrides. NeonSyntaxHighlighter uses the
same editor roles without reconstructing the text system or touching parser,
source, selection, undo or document generation. PR #520's current-line drawing
is integrated only after its owning source and native gates pass.

Code background is a faint eight-percent raw-markup tint over the document
background. Body foreground remains code foreground. Quote text remains body
foreground. Link colors follow the theme's markup.link capture, with body
foreground fallback; changing appearance alone cannot replace an authored
custom link color. Selection foreground uses the body foreground, preserving
existing editor behavior. Decorative separator/quote borders share one blend.

## Bundled themes and compatibility

Keep tomorrow-light and tomorrow-dark identifiers and default slots. Rename
only the light theme's display name to GitHub Light because its verified
provenance is GitHub's syntax palette, not Tomorrow; retain its existing file
name and stable ID for compatibility. Do not replace current light token
colors with guessed Tomorrow values.

Add six original first-party palettes: Paper, Daybreak, High Contrast Light,
Slate, Midnight and High Contrast Dark. With the retained two defaults this
provides four light and four dark choices. Their JSON is declarative data,
uses the canonical capture roots and has no fonts, executable CSS or URLs.
Record first-party provenance and exact resource hashes in compliance.

Bundled body/link/code presentation roles must reach 4.5:1 on their resolved
backgrounds; high-contrast body roles must reach 7:1. Add regression checks for
unique IDs, appearance counts, opaque backgrounds, finite channels and role
contrast. This is automated readability evidence, not a VoiceOver/visual pass.

## Verification and failure handling

Pure Theme/PreviewTheme/Export stylesheet regressions cover custom links,
fallback roles, appearance differences, shared code colors and print rules.
The existing controller/fallback/capture tests remain intact. Correct the old
exactly-two-themes assertion to the new required catalog size, and assert that
old IDs still resolve. Unknown custom imports remain outside this unit.

Run locked focused package tests without native windows, strict lint/format,
source compliance and Release compilation. Record source and fixture hashes.
Live switching, selection/viewport retention, eight-theme visual review,
settings controls, custom-theme lifecycle, Quick Look and exact signed-artifact
verification remain required before E23 closes. No public release follows
from this foundation unit.

## Custom-theme file admission unit

The next unit adds ThemeFile v1 as a validated value codec, without file-system
writes or a new UI. Its envelope is schemaVersion, UUID stableID, displayName,
appearance, chrome and tokenStyles. Constructing a custom copy generates one
UUID; encoding/restart/reimport retains it. Its Theme ID is the lowercase UUID,
so imported data cannot claim a bundled theme ID or become a filesystem path.

Limit input and canonical output to 64 KiB, object nesting to eight, token
styles to 512, capture names to 96 ASCII bytes and display names to 80 Unicode
scalars. Require opaque base backgrounds and finite 0...1 color channels.
Reject unknown/duplicate/escaped-duplicate keys, arrays, wrong field types,
invalid UTF-8, future schemas and invalid IDs. Preserve caller bytes on every
failure; the codec performs no I/O. Custom poor contrast is not prohibited;
Appearance UI will warn without silently changing intentional colors.

Only the codec exposes untrusted-data admission; its private Codable envelope
cannot bypass validation through a public synthesized Decodable initializer.
The catalog writer, explicit Replace/Copy/no-op flow, imported-file grants,
watcher, migration integration and native evidence remain subsequent units.

## Stateless byte-decoding unit

Quick Look needs the editor's strict encoding policy without creating document,
session, recovery or filesystem-observer objects. FileCore already has that
policy in FileStore's value decoder. Expose FileByteDecoder.decode with an
explicit caller-owned maximumBytes and FileDecodingPolicy, returning an
immutable public FileDecodedPayload (text, encoding and BOM). Check the byte
ceiling before copying/decoding. Reject negative limits explicitly. Normalize
Data slice indices into an owned zero-based snapshot before the existing
validator runs; do not add a second encoding detector or lossy conversion.

This API performs no I/O and has no MainActor state, work queues or cancellation
ownership. Its work is synchronous and bounded by the caller's admitted byte
budget; consumers must run expensive admitted work off the reply/UI executor.
Automatic decoding remains strict BOM/UTF-8. Legacy encodings require explicit
policy and lossless round-trip. Preserve EOLs, BOM metadata and diagnostic byte
offsets. Test empty/Unicode/mixed EOL/BOM/UTF-16/legacy/invalid byte cases,
nonzero Data indices and exact/over-limit admission. Existing FileCore encoding
regressions must remain green. This does not implement a filesystem reader,
large-file prefix preview or prove Quick Look execution placement/timing.

## Catalog import-decision unit

Themes owns immutable ThemeCatalogSnapshot values (revision plus at most 256
validated custom ThemeFile values, unique UUIDs) and a pure ThemeImportPlan.
Preparing a plan validates input, then reports a same-content existing entry,
a recognized-ID conflict requiring a choice, or a new import. Compare content
without UUID so reimporting an unchanged external file is a no-op even when its
first admission assigned a new managed UUID. Recognized IDs take precedence over
other content matches. Import Copy always generates a fresh managed UUID;
unrecognized external IDs never become implicit replacement authority.

Resolving a plan requires the unchanged catalog revision and an explicit choice.
A recognized conflict can produce Replace only with the original entry's exact
canonical digest; Replace retains that managed UUID. New imports and copies get
a generated UUID checked against the catalog. Return immutable proposed changes,
not writes. The filesystem writer must independently verify current on-disk
bytes immediately before publication; this pure check is not a filesystem
transaction. Invalid choices, duplicate catalog IDs, a full catalog, stale
revisions/digests and generated-ID collisions fail without mutation.

Keep this unit in Themes, using CryptoKit only for deterministic SHA-256 of
canonical bytes; no new package dependency or file access. Test new/copy/no-op/
replace, restart-equivalent snapshots, foreign ID collisions, stale dialogs,
count bounds and invalid choices. The actor writer, watcher, app-wide catalog
publication and Appearance UI remain subsequent units, not fabricated passes.

## Bundled-theme Appearance controls

Add one native Appearance settings tab using the existing ThemeController and
appearance-mode owner. Show separate light/dark pickers, the current semantic
sample and a reset-to-bundled-defaults action; do not create another appearance
preference or change document content. Use ordinary Form/Picker/Button controls,
actual capture colors for representative code, and prose/heading/link/quote/
selection samples. Theme names remain proper names; action/sample labels enter
the app String Catalog with translations marked for review. Keep custom import,
export and delete controls absent until their persistent implementation exists.

Expand the shared settings content size to fit six native tabs and the sample.
Existing rendered-state/pseudo-localization fixtures consume that same declared
size rather than retaining a stale fixed capture rectangle. Compile and lint the
view, retain native focus, resizing and VoiceOver/pseudo-localization review as
real CORTANA gates, and do not claim those outcomes from compilation alone.

## Shipping-SDK declaration reconciliation

The current macOS 26.5 SDK requires explicit QLPreviewingController conformance
on the QLPreviewProvider subclass. The older handoff's contrary instruction is
corrected with a failing inherited-method control and passing explicit-protocol
control in evidence/quicklook-api-2026-11-01. The async providePreview method,
HTML reply, String.Encoding property and PNG attachment compile into a library
without packaging/registration. Runtime QL-REPLY remains held; this declaration
correction does not answer callback placement, cancellation, grants or timing.

## Managed custom-theme persistence unit

ThemeCatalogStore is one actor in Themes; it owns a pinned descriptor for an
existing private, owned directory supplied by bootstrap. Internal filenames are
lowercase UUID.json, independent of the still-frozen public theme extension.
Do not read the real Application Support directory in tests. Open the root
without following symlink components, require owner-only permissions and refuse
ownership-ignoring volumes. Bound a scan to 1,024 entries and 256 managed UUID
files, and each regular single-link file to 64 KiB. Read descriptor-backed owned
bytes, compare object metadata before/after and validate UUID/filename identity.

Prepare imports from caller-admitted immutable bytes. The app will use its
existing LocalResourceAccess single-file reader under the explicit panel grant;
the store never retains an external URL. Reuse ThemeImportPlan for choices,
with store identity and current raw-file baselines bound to prepared operations.
Serialize reload, import and delete inside the actor. No await occurs between
baseline verification and publication. Cancellation can stop admission before
mutation; it cannot turn an already-published success into a reported rollback.

A staged managed file is exclusive-created through the root descriptor, mode
0600, fully written/flushed, then atomically published. New IDs use exclusive
rename. Replace uses atomic exchange on supporting filesystems, verifies the
displaced object and raw digest, and rolls back if a competing edit won. Never
fall back to an unchecked replacing rename. Preserve displaced bytes under a
reported recovery filename if another writer makes rollback unsafe. Delete
first moves a target to an exclusive private staging name, verifies it, then
removes only the unchanged object; preserve/restore unexpected bytes instead.
Root-name changes, symlinks, hardlinks and stale baselines refuse publication.
Directory-flush failure after successful publication is a durability warning,
not a false claim that the old state remains on disk.

Reload returns immutable revisioned themes and bounded diagnostics. During an
incomplete external write or transient deletion, retain the last known good
value for a 750 ms confirmation window; a stable repeated invalid/missing
observation then excludes it without deleting any bytes. A valid observation
clears the diagnostic. Return a recheck request while confirmation is pending.
One later app-level watcher will debounce directory events and schedule that
recheck; per-window watchers are forbidden. Count admission includes retained
entries so transient failures cannot exceed 256 app-owned theme values.

Test exclusive creation, restart/export identity, real replace/copy/no-op,
interrupted publication, exact stale-before/exchange/rollback interleavings,
symlink/hardlink/directory/oversized rejection, root replacement, bounded scans,
external corruption/deletion/recovery and actor serialization. Internal test
hooks model the exact syscall boundaries; no sleep-based race test or real
user preference store is needed. The app-wide watcher, preference coordination,
Appearance management controls and native journeys remain subsequent work.

## Live catalog selection integration

ThemeController remains the sole MainActor appearance/selection owner. Preserve
saved preferred light/dark IDs separately from temporary displayed fallbacks,
so a catalog loaded asynchronously can restore an existing custom selection
without rewriting preferences. A user choice made while loading wins; saving
one slot must preserve the other slot's still-unloaded preferred ID.

Apply only strictly newer immutable catalog revisions. Keep bundled fallbacks
available even for an empty custom catalog. When a previously available,
correct-appearance selected custom theme is removed from a confirmed snapshot,
fallback and persist that slot once. An unknown/future choice that was never
available is displayed with a safe fallback but retained in preferences. A
custom theme changing appearance invalidates only its old slot, not the other
choice. Accept menu selection only from the current validated catalog, using
its current value rather than a stale captured Theme. Reset both choices in
one controller operation without changing the appearance mode.

Test delayed catalog load, user choices during load, preservation of the other
unknown slot, stale reload suppression, selected deletion/appearance change,
empty fallback, reset and stale/foreign menu values. These are selection-value
regressions; source/undo/viewport retention and real switching latency still
require CORTANA native verification.

### Reproduced theme-preference compatibility correction

Synthetic-suite tests found that a partially stored theme pair was discarded
by loadSelection, and a later choice replaced its valid saved slot. Numeric
and Boolean objects were coerced into IDs by string(forKey:); ordinary saves
also replaced unreadable raw values and unknown future appearance modes.
The failing-before log records 16 issues in six preference tests; no real
user preference domain was opened.

Apply the existing AppSettings no-clobber rule to the theme-owned keys: admit
only absent or bounded clean String IDs, preserve a present valid slot when
the other is absent, and refuse an ordinary pair save when either existing
value is unreadable. An unknown/malformed mode blocks that mode's writes while
leaving a readable selection pair writable. Recheck at the write boundary.
Report the persistence problem through the existing settings warning so an
ephemeral UI choice is not mistaken for a successful save. This does not create
a legacy importer or claim UserDefaults is a multi-key transaction; E17's
journal/before-desired checks remain required for migration.

## One advisory catalog observer

Use one FSEvents stream owned by ThemeCatalogStore, with per-file events and
root-change reporting; a directory vnode alone misses in-place child writes.
The event stream only requests a full bounded reload. It never supplies read
paths or a new grant. Start observation before the initial catalog scan.

Deliver changes through AsyncStream bufferingNewest(1). A private serial queue
owns stream shutdown; stop, invalidate and release exactly once, then finish
the stream and acknowledge drainage. Reject a second observer while the first
is active or stopping. Consumer cancellation and store deinitialization both
stop it, and a restart is admitted only after the old stream drains. Context
retain/release callbacks own an immutable continuation receiver, not the
catalog actor, app model or window. The shipping SDK documents that Stop ends
callbacks and Invalidate unschedules the queue; do not use a deprecated runloop
API or free the callback context before those operations.

The app-level consumer will debounce wakes and serialize refreshes, with one
750 ms recheck for pending invalid files. Real filesystem tests cover creation,
in-place writes, root replacement, cancellation, repeated start/stop and
second-observer refusal. These events remain advisory; descriptor/identity and
byte validation are authoritative, including after dropped/coalesced events.

## Managed-folder bootstrap

Bootstrap supplies an existing trusted physical home/session parent plus fixed
components. ThemeCatalogStore.prepareManagedDirectory opens that parent without
following links, verifies ownership/no shared write/ownership enforcement, then
creates/opens each child through its current directory descriptor. Never use
recursive createDirectory on an unchecked path or chmod an existing user
folder. Reopen the final named root and compare its identity with the walked
capability before returning a store. Invalid parents/components, symlinked
ancestors/leaves and non-private existing theme roots fail without following
links or falling back to another namespace.

The current development app uses Library/Application Support/MacDown 2/Themes;
E17's identity bootstrap must move/include this authoritative state under the
frozen MostlyText namespace. UI-test launches use only their explicit isolated
session parent. Opening/catalog observation starts after app launch, not while
constructing test AppDelegate objects. Tests use disposable parents and verify
new private folders, idempotence, symlink refusal and no unrelated changes.

## Appearance management integration and file identity

The app owns one MainActor ThemeCatalogModel. It starts after application launch,
opens the catalog off-main through bootstrap, starts observation before scanning,
coalesces refresh requests and runs one refresh at a time. A newer mutation or
reload revision cannot be replaced by an older completion. Pending invalid files
get a bounded delayed recheck. Shutdown revokes publication, cancels consumers
and waits for actual observer/worker drainage. No window creates a catalog.

Appearance uses native fileImporter/fileExporter and standard confirmation
controls. Imports take one bounded LocalResourceAccess FileLease snapshot under
the explicit panel scope; that scope stays alive until the read drains. Identical
reimport selects the existing record. A conflict offers Replace or Import Copy;
Cancel changes nothing. Duplicate creates a new managed UUID and a bounded copy
name. Delete requires confirmation and the unchanged prepared baseline.

Export passes an immutable <=64 KiB envelope to SwiftUI FileDocument/fileExporter;
the app never reopens the chosen destination or substitutes another path. The
platform owns the Save/Cancel/overwrite workflow, which still requires real
native acceptance. Display names are sanitized and byte-bounded only for the
suggested filename, never turned into managed paths. Themes remain data, with
no stylesheet/script/font/resource execution or automatic network request.

The implementation derives the theme format's type `app.mostlytext.theme` and
extension `.mostlytext-theme` from the owner-frozen `app.mostlytext.` prefix in
RELEASE_PATH section 4. It conforms to public.json but claims only its own
extension, not the application/json MIME tag or generic JSON ownership.
Opening theme JSON as source does not install it; installation is explicit in
Appearance. Runtime app/defaults/support migration remains E17-owned.

New actions/status/errors enter the String Catalog as reviewable translation
drafts. Controls use native keyboard/VoiceOver semantics and stable identifiers;
poor custom text contrast is warned without rejecting intentional choices.
Native import/copy/replace/cancel/export/delete/reveal, delayed external edits,
accessibility and final identity migration remain required CORTANA evidence.

## Production Quick Look source shell — first integration slice

The description below records the first shell's design. The bounded worker
section that follows updates its source-open and rendering transport; the
initial no-service statement is historical, not the current PR's behavior.

**Owner summary.** Add the real Markdown Quick Look bundle to MostlyText so a
selected, small Markdown file can produce a passive, escaped view of its authored
source. This establishes the shipping bundle and a safe fallback before any
diagram engine is moved into the extension. It does not claim finished Markdown
rendering, worker isolation, Finder acceptance or release readiness.

The baseline for this slice is `main` `ffe692feef9c7c8f45ccd2dea1f88e31115aeae6`.
That tree has a Markdown document declaration, `FileByteDecoder`, a shared
heading-anchor model and `ContributionDestination.quickLook`, but no Quick Look
target. The private Finder/XPC fixtures prove separate platform questions; they
are not production code. The final identifier is already reserved in
`planning/IDENTITY.md`, so no new naming decision is needed.

The app embeds a data-based Quick Look provider identified as
`app.mostlytext.MostlyText.QuickLook`, registered only for
`net.daringfireball.markdown`. The provider has App Sandbox and user-selected
read-only entitlements. It reads only the URL supplied by the system, using one
descriptor opened without following symbolic links, and never opens a sibling,
parent or `baseURL`. A separate sandbox-only XPC service is embedded and signed
for the later bounded renderer; the source shell neither connects to it nor
sends document bytes to it. The provider depends on a small `QuickLookSource`
package target; that target uses FileCore's strict decoder and owns the bounded
reader and passive HTML fallback. No app/window/session/Export object is created.

The source boundary admits at most 1 MiB of file bytes, requires a regular file,
and refuses a changed or oversized read. It opens nonblocking so a selected
named pipe without a writer cannot stall the provider before the type check.
Decoding uses FileCore's automatic BOM/UTF-8 policy; it does not guess legacy
encodings. The provider runs this
bounded work off its callback executor. A valid decoded source becomes a single
immutable HTML reply with escaped authored text, no executable element, no
network URL, no resource attachment and a restrictive content security policy.
The reply's factory captures only the immutable bytes, returns those same bytes
on repeated calls and does no new I/O. Invalid input or file admission fails
closed; a full readable file never becomes a silent truncated preview.
`O_NOFOLLOW_ANY` also refuses legitimate selected paths with a symlinked
component, including `/var` aliases and some cloud-linked folders. Actual
Finder acceptance must measure that user impact before this can ship.

This slice changes neither the document type/handler rank nor the editor's
source, save, export or diagram path. It adds no user preference or new
user-facing control. The source's markup is shown literally, including raw HTML,
so no raw authored HTML executes. The shell is deliberately provisional: the
eventual shared GFM/derived-content composition, heading links, all four
technical renderers, independent fallback, calibrated worker budgets, theme,
localisation and actual Finder release acceptance remain #7 work.

Package tests cover exact/over-limit reads, non-regular, symlink and bounded
named-pipe refusal, strict Unicode/BOM decoding, malformed input and complete
HTML escaping/CSP.
Build-only checks generate the Xcode project, compile the Release provider and
service, inspect bundle IDs/content type/entitlements and verify both signed
products are embedded in the containing app. The test desktop must later prove
real Finder registration, repeated replies, normal/invalid/large files,
light/dark/accessibility and final signed installation. A private five-test
worker pass, if obtained, remains separate: before the service renders
untrusted document content, its real renderer transport, child deadline,
kill/reap/error paths, active-work caps and same-service concurrency need their
own exact-head negative and native controls. Stop this slice if compilation
requires broader permissions, if source access needs a parent grant, or if the
provider cannot produce an immutable reply under the declared entitlement set.

## Bounded selected-source transport — second integration slice

**Owner summary.** Keep Finder's Quick Look reply responsive when opening or
reading a selected Markdown file is slow. The extension opens only that file,
then sends its descriptor to a sandboxed service. A child process reads,
decodes and escapes the source under a hard deadline. A failure produces no
partial HTML reply and leaves the containing app unopened.

The extension's initial `open` is a separate trust boundary: `O_NONBLOCK`
refuses a pipe without a writer, but cannot guarantee that opening every
regular filesystem file returns promptly. The selected-file opener therefore
uses a one-second reply deadline and admits at most two concurrent opening
threads. A timed-out syscall may still occupy its thread; that slot is released
only when the syscall actually returns. A late file handle is explicitly closed,
never sent to the service. This bounds Finder's wait and new thread admission without
claiming that a kernel-blocked syscall can be cancelled by Swift.

The provider sends only the opened selected descriptor over XPC. The
sandbox-only service accepts two concurrent requests, duplicates that
descriptor into a child of its own executable, and gives the child one unlinked
private output descriptor. It sends `SIGKILL` after three seconds and returns
without a blocking `waitpid`. A background reaper retains that child's slot until
the kernel confirms exit; at most two such reapers can remain, and further
requests fail promptly if both slots are occupied. A syscall stuck in the
kernel can delay actual reaping, but cannot hold the XPC request thread.
The child exits on its own after 3.5 seconds if its service disappears. The
extension settles its one-shot XPC reply by four seconds, including cancellation
and connection invalidation. No service receives the source path or a parent
directory grant. The child produces at most the bounded escaped HTML response;
source bytes never become executable markup, a URL or a network request.

Local controls must prove ordinary selected-source output, exact size/encoding
refusal, an injected blocked initial open returning at its deadline, direct
signed-child descriptor transport, and the existing source-escaping corpus.
An actual cold Finder run on a suitable macOS 26 host must prove the packaged
service resolves, the reply is visible, and cancellation/failure does not hang
or blank a later preview. A direct positive child run does not establish these
Finder or negative timeout outcomes. GFM structure, derived math/diagram
content, theme parity and final signed installation remain later E23 slices.


## Extended ACL admission correction

A CORTANA fixture reproduced that mode 0700 can coexist with an extended ACL
granting another account directory access. Root admission and revalidation,
and every fixed bootstrap ancestor, now require a readable empty or deny-only
extended ACL as well as owned POSIX permissions. An allow entry is refused
conservatively, including an owner-only allow entry; existing ACLs are never
removed or rewritten. Unknown ACL enforcement fails closed. Normal inherited
deny-delete protections remain valid. Reproduce initial/later granting ACLs
and safe deny-only ACLs on disposable owned fixtures before rerunning storage
and app integration checks. These are not same-UID adversary fences.

## Diagram output crossing — bounded repair

**Owner summary.** A generated diagram above the existing two-megabyte SVG
limit should fall back to its authored source without copying that oversized
SVG from WebKit into the app first. Keep the same visible diagram behavior and
the existing timeout, raster and output ceilings.

At `main` `246ffd57` the Mermaid, D2 and Graphviz renderers all checked UTF-8
SVG size after WebKit returned its complete result to Swift. Mermaid also
rasterized the SVG before that check. The size limit therefore rejected the
result but did not bound the bridge or Mermaid's subsequent raster work. The
other two renderers have the same bridge ordering, without the raster step.

Each bundled harness now counts the generated SVG's UTF-8 bytes without making
another encoded copy, and returns a size-only error when the configured limit
is exceeded. Mermaid checks before rasterization. Swift maps that error to the
existing renderer-specific `outputTooLarge` result and retains its post-bridge
check as a second boundary. The count handles supplementary Unicode and lone
surrogates as UTF-8 does. Authored SVG/colors are not rewritten. The source
fence, cache, Preview and Export contribution ownership remain unchanged, so
their existing per-diagram fallback continues to preserve authored source.

The direct bundled-JavaScript probe checks exact-limit admission and refusal
for all three languages, proves refused results contain no SVG, and proves
Mermaid does not rasterize the refused result. The three real WebKit package
regressions require the precise output-size error. Full package/hosted Release
and renderer security checks are required before this repair merges. This
ordering repair does not prove an absolute WebKit peak-memory limit: each
third-party library still generates its SVG before the check. The separate E23
Release calibration, sandbox and Quick Look diagram criteria remain open.

Mermaid's PNG raster has the same bridge boundary. The bundled harness counts
the decoded size of the canonical canvas base64 before returning it to Swift,
and refuses a PNG above the configured two-megabyte limit without returning
either output. Swift checks the decoded PNG again after the bridge. The direct
bridge regression first failed against the prior implementation at 2 MiB plus
one byte, then passed with refusal above the boundary and admission at exactly
2 MiB. This limits returned bytes; rasterization can still allocate within
WebKit up to the separate pixel ceiling.

## Authored diagram admission before WebKit

The shared diagram renderers now refuse an authored fence above 64 KiB UTF-8
before acquiring a WebKit page. This is the same input ceiling already used by
the native Preview parser; it is a conservative starting policy for one diagram,
not a claim that every accepted graph has constant rendering cost. The separate
2 MiB generated-SVG limit and five-second execution deadline remain in force.

Mermaid, D2 and Graphviz return a typed source-size failure with the observed
byte count. Preview and Export present a localized, source-specific diagnostic;
their existing per-fence failure path retains the authored Markdown rather than
blanking sibling content. The boundary tests cover exact admission, one-byte
refusal, and multibyte UTF-8. Release measurements of ordinary and denser real
WebKit diagrams, including helper-process memory, are tracked separately.
The full E23 renderer-calibration and Quick Look criteria remain open until
those measurements and the final product evidence are reconciled.

The [first hosted Release measurement](https://github.com/Joncallim/mostlytext/actions/runs/43904049047)
on tested tree `1c7e76fe` failed its fixture assertion. Its retained
[raw receipt](https://github.com/Joncallim/mostlytext/actions/runs/43904049047/artifacts/14245042869)
shows that the synthetic 16- and 128-edge left-to-right Mermaid chains hit
the existing raster pixel limit, and 512 edges hit Mermaid's 500-edge parser
limit. The three source sizes were 450, 3,924 and 16,980 bytes; all were below
the new admission ceiling. The ordinary chain took 3.395 seconds including
cold preparation. The sampler observed a 2.26 GB peak for the whole SwiftPM
test group and 212.5 MB for newly seen WebKit helpers. That group figure
includes test-tool overhead and is not an app or renderer memory ceiling.
The workflow stopped at Mermaid, so this first run says nothing about D2 or
Graphviz. The fixture now uses a known-good two-node Mermaid control and
retains larger graphs as observed stress cases; the workflow collects all
three engine receipts even if one fails. No production raster or parser limit
was raised to make the measurement pass.

The first combined [full CI on the PNG-bound source](https://github.com/Joncallim/mostlytext/actions/runs/43912059551/attempts/1)
ran no steps in either macOS job because runner capacity canceled their queue.
Unchanged-source [attempt 2](https://github.com/Joncallim/mostlytext/actions/runs/43912059551/attempts/2)
passed the package suite and locked Debug/Release builds, then reported one
app-test failure among 778: the new source-size key was absent from the
compiled **English** app catalog, although French, Japanese and Polish were
present. The English runtime fallback masked that omission. The corrective
change adds an explicit English value to all four owning catalogs and extends
the source-route guard. This first app-test failure remains release evidence.
The corrected head's full check
[passed on `310b8326`](https://github.com/Joncallim/mostlytext/actions/runs/43925486843)
with 3,944 package tests and 778 app tests. PR #288 merged at `94683d93`;
the tested and merged tree are both `fefbd311`.

## Bundled diagram navigation boundary

The post-PR #288 review found the same lexical file-path prefix test in the
Mermaid and shared D2/Graphviz WebKit navigation delegates. A directory named
`Resources-extra` passes `hasPrefix("Resources")`, even though it is a sibling
of the intended bundle resource directory. The old predicate returns `true`
for that controlled counterexample. WebKit's scoped `loadFileURL` access and
the harness content-security policies are separate protections, but the
delegate itself must deny the sibling and any symlink escape.

The two delegates now share one navigation decision in DiagramWebKitPool. It
accepts only local file URLs whose standardized, symlink-resolved path is a
strict descendant of the bundled resource directory. Network URLs, file URLs
with a host, the directory itself, prefix-sharing siblings, traversal paths
and symlink escapes are refused. The same-directory harness and nested bundled
resources remain admissible. The check does not grant new file or network
authority, alter renderer output or relax existing CSP and WebKit read scope.

The pure policy regression covers these boundaries. Focused package tests,
the complete locked suite, actual WebKit render paths, lint, compliance and a
fresh Release build are required before merge. This closes a concrete
navigation predicate defect; it does not by itself establish the full E23
sandbox/no-network, memory or Quick Look acceptance criteria.

## Exact bundled diagram page navigation

**Owner summary.** A diagram renderer needs its own bundled HTML page and
nearby scripts, but it never needs to replace that page with another bundled
resource. The former top-level navigation rule admitted every real descendant
of the resource folder. Keep the existing local resource-read scope while
allowing top-level navigation only to the harness URL selected at page creation.

This applies to Mermaid's file-backed page and the shared D2/Graphviz page.
The D2 custom scheme already used an exact page URL; the shared rule now makes
that contract explicit for all three. The fixed D2 scheme resource allowlist,
content security policies, ephemeral WebKit data store and output/source
budgets are unchanged. A controlled sibling-resource navigation fails against
the previous policy and passes with the narrower one. Qualification must also
exercise the real WebKit renderer paths and remote-request denial; a pure
predicate test alone does not prove the page still loads.

## Mermaid vector output beyond the preview raster budget

**Owner summary.** Wide and tall Mermaid diagrams can have a safe, bounded SVG
even when their two-times-scale preview image exceeds the existing canvas
pixel limit. Keep the raster limit for native Preview, but retain the vetted
SVG for Export and static Quick Look instead of treating the whole diagram as
unrenderable. Preview keeps its existing explicit no-image state when no PNG
can be produced; authored source remains available.

At current main `0d6127c8`, the [Release diagram receipt](https://github.com/Joncallim/mostlytext/actions/runs/45607937069)
records 64-edge wide and tall Mermaid cases as `rendererUnavailable` after
0.123 and 0.118 seconds, while a 128-edge denser graph rendered and stayed
under the two-megabyte SVG limit. `render.js` applies `checkedRasterSize` even
when its caller sets `includeRaster=false`, and turns a raster pixel refusal
into failure of the already-produced SVG. A real renderer regression and an
expanded Release probe must first reproduce this boundary; the correction
must not raise the existing 4,096-pixel side/8-Mpixel raster ceiling, source
admission, SVG/PNG output byte cap or execution deadline.

The bundled harness validates finite positive vector dimensions with a
separate provisional 65,536-unit side and 64-million-square-unit viewport
bound before returning SVG. This bounds display coordinates; it is not a
per-request memory cap. It catches only the known
raster-pixel-cap refusal after successful SVG generation and returns the SVG
without PNG. Other parser, layout, WebKit and raster errors keep their existing
failure/fallback behavior. The shared result/cache remain one render for
Preview and Export; the nil-PNG Preview path already presents an explicit
failure, while Export can use the vector. Static Quick Look requests vector
only and should no longer consume a PNG-specific budget. Measure and record
the resulting wide/tall dimensions, cold/warm cost and retained memory in
hosted Release; preserve any remaining D2/Graphviz and installed-Finder
failures. This change alone is not the complete E23 memory/timeout calibration.

## D2 static Quick Look resource feasibility — bounded architecture revision

At `main` `2f349bd6`, the existing D2 Preview/Export renderer embeds a
23,704,068-byte WASM module as a Brotli/base64 literal in its browser script.
The Release renderer calibration is valid, but static Quick Look still lacks a
D2 result inside its separate three-second reply budget. Moving the exact WASM
bytes to an adjacent file shrinks JavaScript startup work, but WebKit refused
both `fetch` and XHR from the file-loaded harness in retained hosted runs
44914027940 and 44915795739. Those failures are not Quick Look acceptance.

The next feasibility slice uses WebKit's custom URL scheme support for the D2
harness and its three fixed resources only. D2 continues to own the resource
bytes and rendering API. `DiagramWebKitPool` owns the per-page scheme handler;
Mermaid and Graphviz continue to use their current file pages. The handler
accepts only the known host and exact `harness.html`, `d2-browser.js`,
`render.js` and `d2.wasm` paths, reads only files in the D2 bundle resource
directory, and never maps authored paths or network URLs. A D2 page navigates
only to its own harness URL. The D2 CSP admits same-origin resource reads while
continuing to deny remote connections. WebKit's data store remains ephemeral.

This is a product feasibility experiment. The worker's reply deadline and
E23 security/performance criteria remain unchanged. A hosted Release render
must prove ordinary D2 and stress controls still work, and an installed
provider Finder run must prove a static D2 result before this can become a
merge candidate. A failure at either stage is preserved and the experiment
is removed from the merge path. The original compressed bytes and font/source
evidence remain in Git history; any shipped split requires a deterministic
extraction recipe and synchronized compliance inventory.

If the hosted renderer proof passes, the same branch adds D2 to the disposable
Quick Look source worker. It scans selected Markdown, renders D2 only when a D2
fence exists, and publishes each successful SVG through the already bounded
passive composer. Math retains its first snapshot; existing fast Graphviz
publication precedes D2, then Mermaid runs if time remains. A D2-only file
still gets the worker's full remaining deadline. A failed or unpublishably
large D2 fence leaves its authored text in the source fallback and cannot
poison a later snapshot. The worker
does not acquire a new file, network, reply-time or output-size privilege.
The installed Finder probe must show a real D2 SVG node; a heading or authored
fence alone is insufficient. A clean Release build and the existing mixed
math/Graphviz/Mermaid Finder cases must still pass on the same source tree.

The first hosted [Release renderer run](https://github.com/Joncallim/mostlytext/actions/runs/44918563658)
passed on source `9d850f11`, tree `1ff65633`, macOS 26.7.2/Xcode 26.6. Its
ordinary cold D2 input-to-SVG result was 1.858 s; the 256-edge chain/star
rendered in 2.718/3.149 s. Source, output and deadline refusal controls
passed. Sixteen real D2 renderer tests and the exact-resource/remote-denial
WebKit test passed. The sampler observed a provisional 679 MB peak in newly
seen WebKit helpers for the ordinary case, compared with 919 MB in the earlier
current-main calibration; neither is an enforceable per-request memory cap.
The immutable receipt is retained at
`/Volumes/Fast SSD/CORTANA-Builds/diagram-d2-scheme-44918563658/`.
This run proves renderer viability, not installed Finder timing or Quick Look
acceptance. The symlink-negative check and Quick Look integration are later
branch changes and require their own exact-head validation.

The first installed-provider [Finder run](https://github.com/Joncallim/mostlytext/actions/runs/44920270190)
failed its D2 case on `af250161`: the worker returned 358 HTML bytes without
SVG and Finder showed the authored D2 fence. Earlier math, Graphviz and
Mermaid controls reached their expected static content. The failure is retained
as evidence, not counted as D2 acceptance. The later hosted
[ownership capture](https://github.com/Joncallim/mostlytext/actions/runs/44922624795)
saved the real D2 `a -> b -> c` SVG (16,062 bytes, SHA-256
`c295ed492349c4f448de2cd23894479ef0bd3ec9946491a1002a731791149601`).
Its two undeclared `streaks` paint IDs appear in 36 generated
`sketch-overlay` CSS rules, while no element uses those classes. Strict SVG
namespacing correctly refused the fragment to prevent those URLs binding to
another diagram after composition. The D2 output adapter now removes only
that exact dormant generated rule form when no sketch class is used. Active
sketch rules and any unknown unresolved reference keep the existing fallback.
The repaired [Release renderer and ownership run](https://github.com/Joncallim/mostlytext/actions/runs/44924336445)
passed all five measured cases, 16 D2 renderer tests and real D2 SVG
sanitizing, namespacing, composition and pixel comparison. Its saved D2 SVG
has no unresolved paint reference. The [second Finder run](https://github.com/Joncallim/mostlytext/actions/runs/44924336777)
still showed source even though one worker logged a 17,350-byte SVG snapshot;
that snapshot alone did not prove which reply Finder consumed. The instrumented
[third Finder run](https://github.com/Joncallim/mostlytext/actions/runs/44927075381)
resolved this for its cold D2 request: D2 started with 2.744 seconds left in
the child publishing window, did not publish before that window ended, and the
source process selected 358 fallback bytes after 2.835 seconds. The provider
received and supplied those same 358 bytes. The separate package renderer
timing is therefore insufficient to prove cold installed Quick Look timing.

The D2 Quick Look worker/probe activation and temporary tracing are removed
from this merge candidate. The exact WASM split, contained D2 resource loader
and dormant-CSS repair remain as independently tested app/Export changes.
Static D2 in production Quick Look and its broader E23 checkbox remain open;
the three-second source-process bound is unchanged. Any later attempt needs a
new latency or architecture result on the installed provider before activation.

## Native D2 in the bounded Quick Look child — proposed architecture revision

**Owner summary.** A D2 fence should appear as a static diagram in Finder when it
can be rendered promptly. The current WebKit/WASM path missed the fixed Quick
Look publication window; the earlier isolated JavaScriptCore Finder fixture
rendered D2 but took 12.167 seconds. Keep the existing source fallback and
three-second child deadline. Link a pinned, source-built D2 library into the
already disposable Quick Look worker, so the parent can kill the entire render
on timeout without creating another process. This does not change Preview or
Export, grant document-directory access, or authorize release publication.

The implementation baseline is `main` `2421d7ab2c0683fa7437f4c76f7566050fd5061e`.
The worker already publishes immutable GFM/math/Graphviz/Mermaid snapshots and
falls back to escaped authored source. The new path runs only for `d2` fences
selected by `DiagramsD2.D2FenceScanner`. A locally built, stripped Go 1.24.6
`c-archive` from D2 source `581c91096b62d644fb5168313142c836b7e68e74`
and the existing Chroma 2.14.0 font patch produced byte-identical SVG to the
prior pinned native helper for `a -> b`. Three fresh-copy cold harness runs
took 0.57–0.61 seconds and peaked at 43.6–47.0 MB resident; one separate
denied-network/home execution returned SVG. These are feasibility measurements, not installed
provider or full Quick Look budget proof. The first output and all command,
input, toolchain and archive hashes must be retained in the branch evidence.

**Data and ownership.** The worker owns a single synchronous C call on its
existing main thread; no app document path, root capability or user-authored
script enters the Go runtime. The `DiagramsD2` scanner supplies an exact
source range and decoded source. The bridge accepts at most 65,536 UTF-8
source bytes and returns either a C-owned SVG buffer of at most 2 MiB or a
typed refusal. Swift copies the result and frees the C allocation on every
path. The pinned Go code uses an in-memory file map, one ruler, the existing
Dagre/ELK layout choices, and the current D2 renderer. The Swift adapter
accepts only an SVG root with a finite bounded viewBox, removes only the
already reviewed dormant sketch rules when no matching class is used, and
hands the fragment to the existing passive sanitizer/ID ownership validator.
Unknown or active sketch references still fail closed.

**Order and cancellation.** Publish GFM and any completed math/Graphviz
snapshots before starting D2. After each admitted D2 fence, publish a complete
new snapshot; a later malformed or slow fence cannot erase the earlier one.
Check the monotonic publication deadline before each call. The synchronous
render cannot be cooperatively preempted, so the unchanged parent kills and
reaps its one child at three seconds; no nested helper or orphan exists. A
failed compile, unavailable archive, invalid SVG, oversized source/output,
composition refusal, timeout or cancellation leaves the authored fence and
any earlier completed derived content. Mermaid remains independently eligible
only while time remains. Do not relax the child deadline, output limit, source
cap, sandbox entitlements, passive HTML rules or offline behavior to obtain a
pass.

**Build, rights and evidence.** The archive is linked into the worker binary,
not embedded as separately executable code. Its build recipe must pin the Go
toolchain, D2 source commit, module sums, Chroma font patch and compiler flags;
record the generated archive and final worker hashes. Add the linked Go/D2
runtime to the exact distribution inventory, notices and corresponding-source
review under issue #14 without marking that rights/publication gate complete.
No new user-facing string or accessibility label is planned. The Quick Look
reply remains static SVG, with the original Markdown fence as fallback.

**Verification and stop conditions.** First demonstrate a source-only failure
on current main and a passing-after mounted composition for ordinary,
malformed, oversized and mixed D2/Graphviz/math fences. Check exact SVG
ownership, bounded dimensions/output, complete snapshot ordering, normal
Debug/Release package and app gates, ordinary compliance and strict-gate
status. Then run a same-source ad hoc installed Finder provider on hosted
macOS 26: actual D2 SVG, source fallback under failure/deadline, preceding
math/Graphviz preservation, unchanged entitlements, no containing-app launch,
no orphan, and measured cold/warm latency and memory. Require independent
review of the integrated diff, source/build correspondence and lifecycle.
If linking or actual Finder timing misses the fixed budget, retain the source
fallback and do not merge this candidate. Protected private acceptance and
the final signed artifact remain downstream gates.

### Native D2 implementation and local qualification — 29 November 2026

The branch uses a local SwiftPM binary target containing the pinned Go D2
archive for both macOS architectures. Only `QuickLookD2Native` and the Quick
Look worker import it; the app's ordinary Preview/Export path remains on its
existing WebKit/WASM renderer. The source recipe is
`MacDown2/scripts/build-d2-native-quicklook.sh`, with the bridge and exact
inputs recorded in `compliance/evidence/d2-native-quicklook/`. Two independent
offline recipe runs produced byte-identical XCFramework trees. The universal
archive is 66,803,320 bytes, SHA-256 `98300dac2cad67f107e871eef4836a7e7ceeff2c40aa57661afe53707e97b35c`.
The first scratch archive was rejected after it inadvertently included the
C harness's `main` object; the checked recipe copies only the three Go bridge
files. A first app build exposed an arm64-only archive against the existing
universal worker; the final package includes arm64 and x86_64. Headless C
harnesses on both architectures returned byte-identical 10,029-byte SVG for
`a -> b`, SHA-256 `bbc2bf28bd2fae25ee5cd0f47ab2fee8acfd86fc9f29ddb5b36167dfc071dd02`.

The first mounted package composition test correctly retained the authored
fence: the native output contained four additional dormant sketch paint rules
that the initial adapter had not removed. The corrected adapter removes only
known unused rules inside generated `<style>` blocks, then reuses Export's
passive sanitizer and SVG identifier ownership check. Four focused Debug and
four optimized Release package tests now pass: real D2 SVG through passive
composition, malformed and over-budget fallback, two completed diagrams before
a later invalid fence, and preservation of label text identical to a dormant
CSS rule. The complete unsigned Release app build passed for both macOS
architectures with the pinned package versions. Its universal Quick Look
worker is 88,367,272 bytes, SHA-256
`6a55699d268ae6bdc99a994c1e49ec75c93541ea3e5ec7daa30c1c8ceb0d3fb4`.
This component and compilation evidence alone does not close static-D2 or
whole-E23 criteria; installed Finder results are recorded below.

The archive is linked into the service executable used by both the XPC parent
and its disposable source child. D2 compilation receives document bytes only
in the child, but Go runtime initialization may add cold-start and idle cost
to the parent. Hosted installed-Finder measurements must account for the
whole provider and parent process, not just the timed C call. Issue #14 keeps
the complete native corresponding-source and rights review open; the ordinary
inventory/notice update does not authorize publication.

A targeted read-only review of the integrated bridge, Swift ownership,
deadline/snapshot path, passive SVG admission, source inputs and notices found
one concrete pre-merge gap: the native Go closure adds `goja`,
`go-sourcemap/sourcemap` and `google/pprof` beyond the historical browser
source graph. Goja's retained floating-point formatter has separate Lucent and
V8 notices. The branch now records all 18 native external modules, exact new
source ZIP digests, the five applicable root/nested texts, generated app
notices and a closure regression. The old 16-module browser review record is
preserved. The review found no other confirmed P0–P2 defect in its inspected
paths; it is a technical review, not an independent rights opinion or a Finder
result. The first hosted inventory run failed on the changed project-definition
hash; the corrected ledger passed its local verifier and hosted rerun.

The first [installed production Finder run](https://github.com/Joncallim/mostlytext/actions/runs/46260837704)
at PR #364 source `bac81072439915ea1889b710c4ecb39486467d59` passed one
real UI case with no failures/skips. Its retained accessibility tree contains
both `STATIC_D2_ALPHA` and `STATIC_D2_BETA` as SVG text, and its screenshot
shows the rendered diagram rather than the authored fence. The same run
passed math, Graphviz, Mermaid, source, linked-file, encoding and fallback
cases while the containing app stayed closed. The UI space-key-to-label wall
observation was 5.627 seconds; this includes Finder automation/polling and is
not the source-child call time. The bounded source reply and published SVG
prove that this fixture was admitted within the unchanged child deadline.
No process-memory samples were captured in that first run. The following
`7fa4ab6a` revision adds per-call timing logs, provider/worker RSS samples,
a second D2 file and an invalid-D2 Finder source-fallback fixture. Its
first [exact-head Finder run](https://github.com/Joncallim/mostlytext/actions/runs/46265468862)
failed one new assertion after 61.736 seconds: Finder shortened the long
invalid-source marker in its accessibility tree, while the test required the
untruncated string. The saved tree shows the authored code block, and the
worker explicitly logged `Static D2 unavailable; preserving authored fence`.
Both valid D2 files showed their SVG nodes; their Finder space-key-to-label
wall observations were 6.130 and 4.722 seconds. The sampling artifact records
provider RSS up to 35.25 MiB, long-lived worker-parent RSS up to 29.81 MiB,
and six source-child samples up to 43.14 MiB; these are sampled process
observations, not a hard peak cap. The first run's default `log show` filter
omitted the new info-level call durations. The next revision shortens only
the invalid fixture marker and includes info-level worker logs. This failed
run remains a failure, not a completed Finder qualification.

At corrected head `86912dd2`, [Finder attempt 1](https://github.com/Joncallim/mostlytext/actions/runs/46268166212/attempts/1)
passed the short invalid-D2 source assertion and both valid D2 SVG cases,
then failed the existing `MERMAID_RENDERED_NODE` assertion after 70.182
seconds of UI execution. The saved Finder tree shows the literal `flowchart
LR` source fallback. Four D2 render calls completed in 0.043–0.146 seconds;
invalid D2 returned status 5 and preserved source. The provider and
worker-parent sampled maxima were 35.02 and 30.44 MiB; sampled source-child
maximum was 79.28 MiB. One Mermaid child logged a complete 14,059-byte SVG
reply during Finder selection, but the later visible request showed authored
source while the sampler observed another child for about 2.5 seconds without
a logged SVG publication. This matches the [pre-D2 cold
Mermaid deadline miss](https://github.com/Joncallim/mostlytext/issues/7#issuecomment-7188283357)
in mechanism class; the current receipt does not by itself prove identical
inner WebKit timing or exclude added D2-sequence load. The first failure stays
recorded. A same-head failed-job retry is a discriminator, not an erasure or
general Mermaid acceptance.

The [same-head Finder attempt 2](https://github.com/Joncallim/mostlytext/actions/runs/46268166212/attempts/2)
passed its one complete installed-provider UI case in 88.421 seconds, with no
skips or failures, normal owned runner exit, unchanged provider/worker
entitlements and no containing-app launch. The retained screenshots show two
static D2 labels, a visibly authored invalid-D2 fence and a static Mermaid
diagram. Graphviz, math, source, linked-file, encoding and mixed fallback
checks also ran. The visible D2 space-key-to-label wall observations were
5.222 and 4.505 seconds, including Finder automation and accessibility
polling. Four successful native C calls took 0.059–0.144 seconds; the two
invalid calls returned status 5 in 0.011–0.015 seconds. The sampler observed
35.27 MiB provider, 29.95 MiB worker-parent and 78.69 MiB source-child maxima,
with 143.27 MiB maximum simultaneous sampled RSS for those three roles.
These are sampled values, not hard peaks or a total including WebKit helpers.
The owned receipt identifies the installed provider executable as SHA-256
`27c088958f4807986123e840bba645d661173c8a0fa1f68bb3c8f600915696c6`;
the uploaded RSS and worker-log bytes have SHA-256
`63f4adac98a5a5c332ceb5cb85d36680bde36ac70b30ebef6ae83fe3a2f8384d`
and `af16d9c0d12d67c3aca03b9c3dd31762c370882ada618f1699c07f93b02154a7`.
The UI pass does not erase attempt 1's cold Mermaid miss, establish a general
Mermaid latency guarantee or qualify a signed final candidate. The source
supplement remains local and #14's rights/source-offer gate stays open.

### System-adaptive reader appearance

On main `1eb6aa51`, the installed Finder provider presents static Markdown, math,
and diagrams. The reply still uses the system HTML defaults. The Intel Finder
capture shows the long unbroken fixture heading clipped at the preview edge.
Issue #7 requires one reader palette that follows the system appearance.

Keep the reader appearance in the existing `QuickLookSourceFallback` HTML
envelope, shared by rendered and escaped-source replies. Use the existing Paper
and Slate foreground and background values for light and dark. Preserve a light
surface for static math and diagrams so their author and renderer colors remain
legible. Wrap long headings and preformatted source to the preview width and
preserve the complete underlying text. Tables, code, and quotes keep the static
structure coming from the already shared Markdown parser.

Hash the exact first-party stylesheet into the document's content security
policy. Keep all other style sources and inline attributes blocked. The
stylesheet has no external assets. Source selection, file access, worker
ownership, parser/renderer deadlines, byte caps, and SVG admission stay in their
existing modules, with no new runtime dependency or preferences.

Verify both output paths, exact hash matching, sizing and fallback at the source
cap, and unchanged passive-source rules with the owning package tests. The Finder
fixture also checks the exact heading under the preview's WebView, covering the
title used by the Intel accessibility bridge. Verify the installed Release
provider with the ordinary and technical fixtures. Inspect light and dark
presentation on the protected signed candidate before marking native appearance
acceptance complete. Keep earlier Intel generic and selector failures separate.

## Passive Markdown in Finder — metadata and container boundaries

Review baseline `3134dad2`, 22 December 2026. The first formatted
snapshot previously parsed the entire selection as a Markdown body.
This showed YAML as text and headings. A diagram inserted independently of
the surrounding list or quotation could split the container.

Keep the escaped source snapshot available before any parsing. Let
`MarkdownEngine` identify a delimited metadata block. Only for such a block,
use its parser before the first formatted snapshot. A lone rule, a blank
line after the opener and ordinary Markdown still use the fast path.
`ExportService` owns one passive document. Use its existing title policy,
escaped text, original UTF-16 coordinates and list/quote ranges. Parse
technical content once, reusing metadata work when available. Preserve
an authored fence when a standalone derived block would split a container,
including a scanner range that consumes its last line ending. If cmark
leaves only omission comments and empty paragraphs, retain readable source.
The source fallback can show the original metadata. It is not a redaction.

The worker retains the same descriptor, wall-clock, output and network
boundaries. The provider reports only elapsed microseconds at debug level,
from entry through construction of the reply. Hosted Finder captures the
stream and checks the title and body separately from the absent author
field. The timing does not include Finder drawing the reply or distinguish
a successful diagram from readable source. Those verdicts need separate
evidence. The mixed-document timings below extend this evidence. Signed Finder checks remain open.

**Finder assertion boundary, 22 December.** In the first hosted run
[51021431560](https://github.com/Joncallim/mostlytext/actions/runs/51021431560),
the first alias missed the five-second brand check. Its captured Quick Look
window had a WebView and an activity indicator without the rendered heading.
The first provider preparation took 2,125,907 µs. These are separate observations.
Keep the same assertion and separately observe any late content after failure.
The metadata fixture later reached its title and body, but evaluating a substring
predicate against a numeric accessibility value raised an exception. Read one
snapshot of that WebView, check string fields directly and require positive
title and body controls in the same snapshot that excludes the author.
Do not relax renderer limits or infer a cause for the first delay.

## Finder with mixed diagrams, 22 December 2026

Users should see the equation and the diagrams together on an ordinary
technical page. Four of twelve fixed mixed documents missed two seconds.
The first baseline spent 1.726 seconds between its native D2 and Mermaid
snapshots. The [earlier hosted experiment](https://github.com/Joncallim/mostlytext/issues/7#issuecomment-7366134412)
also showed that a slow WebKit startup can consume the entire allowance.
A timing result on one Mac cannot establish a guarantee for another Mac.

After passive parsing, prepare only the bundled Mermaid page in a structured
child task. Overlap its startup with earlier contributions. Keep equation,
Graphviz, D2 and Mermaid evaluation and publication in order. Never execute
authored Mermaid before its turn. Keep the original text if a page cannot
load. The first attempt belongs to the first eligible fence. A failed
preparation must leave later fences eligible and cancellation must stop
the batch. An empty or oversized fence alone cannot start WebKit. The first
trial lost later fences after a failed page load. The regression reproduced
three failed assertions before the correction.

The Finder renderer has one page, belongs to one disposable source child
and shuts down after use. The source snapshot precedes optional work.
The existing reserves, three-second child ceiling and four-second reply
limit remain unchanged. Two seconds is the representative technical
target. Heavy contention can still force a readable fallback. The parent
can return the last full snapshot, with earlier successful contributions.
The extension keeps only sandbox and selected-file read access. The
sandboxed worker still needs its existing WebKit client entitlement.
The trusted page, content security policy and navigation rules remain
responsible for denying document-directed network loads.

[Installed Release measurements and limits](downstream/evidence/finder-reply-2026-12-22/README.md)
cover the original misses, repeated replies, WebKit cancellation and a
separate D2 recovery case. Signed installation and the cold Finder display
remain separate checks.

**Test boundary.** The first named-pipe case failed during the macOS
policy scan of its non-shipping probe. The test failed
after 2.055 seconds. The policy scan finished after the deadline. A controlled
2.25-second launch delay reproduced the failure. Wait up to ten seconds for
one byte from the helper before starting the existing two-second refusal
test. Require the helper itself to measure the operation, reject anything
except a non-regular-file failure and exit cleanly. A helper that hangs
after the signal or exits without it must fail. All three controls behaved
as intended. The provider and its timeouts are independent of this probe.

## Diagram memory and execution policy, 22 December 2026

Keep the [measured renderer limits](downstream/evidence/finder-reply-2026-12-22/README.md#preview-and-export-policy)
for Preview and export. One request can wait for a page for up to 15 seconds.
A ready page gets five seconds for its evaluation. Keep one execution default
in the existing WebKit pool and use it for all three renderers. Continue
to refuse input over 64 KiB and SVG over 2 MiB. Finder has separate,
shorter deadlines. Keep its passive fallback and file and network restrictions.

The real renderer probes bypass the app's diagram caches. The three shared
app caches each have room for 128 entries and 8 MiB of retained payloads.
Count UTF-8 SVG bytes plus the retained PNG for Mermaid. The shipping
limits admit each individual result. A caller providing a smaller cache
budget can receive a valid render too large for that cache.
Return it to the caller without inserting it or evicting useful older results.
For results that fit individually, keep least-recently-used eviction and
replacement accounting. Preserve keys, palette, destination, raster and
vector limits, and the existing cancellation and shutdown ownership.

Test exact byte fits, a multibyte spill across the aggregate boundary, repeated
uncacheable results and a warm hit after a spill. Pin the production defaults
and exercise source refusal, viewport geometry, cancellation and teardown
with the optimized build. Keep memory observations separate from byte limits.

### Cold Finder activation and native D2 · 1 January 2027

Finder should show the selected file even when a diagram engine starts slowly.
The [two installed failures](https://github.com/Joncallim/mostlytext/issues/7#issuecomment-8281520723)
on 7f335c27 missed the request before the source child could start. On the
quiet guest, launchd reported a successful spawn after 24 ms. The XPC
listener started after 4.051 s. The interval between spawn and the next kernel
event remains unattributed. A later success does not settle the first request.

**Decision under test.** Current main
`4d670c61bbd5d302210073e8359b1e79e52aa75e` still links the native Go archive
into both the supervisor and its child. The previous November design charged
initialization to the service even for plain Markdown. Isolate that existing
archive in one private framework inside the XPC service. Load it only from the
existing disposable source child after a complete fallback is available and
only for an eligible fence. A cold D2 call may leave the original fence visible.
Do not attribute the timing gap solely to Go or accept a smaller file as
evidence of a working preview.

```text
Finder → provider → sandboxed XPC listener → one disposable source child
                                                ↓
                           complete source snapshot → passive refinements
                                                ↓
                                  eligible D2 → private bridge → checked SVG
```

1. **Establish the control.** Keep the same processor architectures, dependency
   pins and build settings for each side. Require a failing linkage check on
   the old worker and preserve the installed timeline and first result.
2. **Constrain the load.** Xcode embeds, signs and copies the private framework
   without linking it into the listener. A small first-party C entry calls the
   existing pinned SwiftPM archive with its original pointer, length, status
   and free contract. No lookup through search paths or document input.
   `QuickLookD2Native` owns a child-only, main-actor, process-lifetime binding
   to the fixed nested executable. Reject unexpected locations, redirection,
   missing images and missing symbols. Never unload a running Go runtime.
   Validate the source byte cap before loading. Recheck the same cutoff after
   loading and returning. A rejected or late result keeps the last complete
   snapshot. No new process, writable cache, file grant, network path, helper
   retry, security exception, budget change or user-facing setting.
3. **Decide from evidence.** Run the locked native D2 tests including absence,
   delay, source-only and malformed fences. Compare the two linked products,
   load commands, exports, signing and entitlements. Use isolated first Finder
   requests for the same 238-byte mixed Markdown, plain text and an independent
   valid D2 input. Verify complete output, preserved malformed source,
   cancellation and worker exit. If the early boundary still blocks a usable
   preview, identify the next concrete cause before changing architecture.
4. **Qualify the package.** Only retain the change with working installed
   output, typed child tests and explicit coverage of both architectures, the
   embed location, aliases, symbol archives, install checks and disclosures.
   Keep the exact revision 11 native archive and historical source receipts.
   Verify any changed notices against a separately approved publication.
   Require hosted production Finder coverage, then a fresh signed installation
   for the final decision. A local development build cannot stand in for it.

#### Development result and signed decision

The [third signed failure](https://github.com/Joncallim/mostlytext/issues/7#issuecomment-8283301210)
left at most 39 ms to respond. The operating system allowed startup,
then the listener opened and the request was cancelled. The policy
probe did not identify the reason for the wait.

Moving the unchanged D2 engine into the child-only framework reduced
the universal development worker from 83,809,872 to 28,053,696 bytes.
The separate framework is 55,882,672 bytes. First listener times for
the control and the split were 441 and 261 ms on initial installation,
then 228 and 267 ms after reboot. Both products displayed the mixed
file. The split also passed plain Markdown, valid and malformed D2 in
both orders, cancellation and exit checks. These measurements support
trying the smaller worker on a new signed install. They do not prove
a speed improvement or resolution of the signed failure.

The updated package must include the nested executable and its three
framework aliases, the matching symbols and the new D2 notice. The
renderer input and the published revision 11 archive stay unchanged.
Check both architectures at the existing paths and require the new
image in the app and disk image ticket logs. Preserve checks for
older installers against their own inventory. Distribute the updated
notices, SBOM and checksums only after separate approval.

On the next clean signed install, use Finder before any other preview
can warm the service. Select the same mixed document (238 bytes,
SHA-256 `5f4fa8361b9ba9ee048e9448d8d4665b1899bfb2ec47cf97f00f58f4bb45b083`)
and press Space. Record the first visible result through the last line,
connection timing, diagram outcomes, cancellation and child exit.
A metadata card fails. A readable source fallback by itself cannot
establish successful diagram rendering. Retain the first attempt.
