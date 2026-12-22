# Publish Quick Look source before Markdown parsing

## Owner summary

Quick Look already kept a complete reply when a later diagram stalled. The
worker still rendered the entire Markdown document before marking its first
fallback as ready. If that initial render took longer than the worker's fixed
deadline, Finder received no MostlyText reply. The worker now marks an escaped,
passive source view first. It publishes the familiar formatted Markdown as its
first derived snapshot when parsing succeeds, followed by math and diagrams.
The three-second child deadline, four-second extension bound and byte ceilings
are unchanged.

## Source and ordering

Baseline main is `f2220e9da55b1fd7d99348d225a9f22ee6873f73`. Before this
change, `sourceWorkerMain` called `QuickLookSourceFallback.replyHTML` to run
GitHub Flavored Markdown rendering before writing descriptor 4 and its `F`
completion marker. The parent can return only a marked complete descriptor.
Thus a stalled initial parse could not return the authored source even though
the parent killed and reaped the child on schedule.

`sourceOnlyReplyHTML` escapes the decoded selected source into the existing
passive document shell without invoking the Markdown parser. The worker writes
it and the marker before starting any formatting or technical work. The
derived stage then publishes ordinary formatted Markdown, including for files
without math or diagrams. Later complete snapshots still alternate between the
two derived descriptors; the parent selects the last marked complete one and
never selects a partially written candidate. Source decoding and file identity
checks remain before publication and are unchanged.

## Verification and limits

The focused source test checks the escaped shell, inert authored link/script,
maximum-size quote expansion under the existing reply cap, and the separate
formatted Markdown result. Existing process fixtures exercise a completed
fallback followed by blocked/partial derived work. The locked Release product
build and installed Finder checks must still confirm ordinary GFM, math,
Graphviz, Mermaid and source fallback at this exact head. The change establishes
an earlier fallback publication boundary; it does not prove a specific
historical Finder blank, a physical display deadline, full renderer limits,
D2 static output or the final signed candidate.

## Preserving source and reducing the initial cost · 21 December 2026

Every Finder preview prepares the passive source view first. At
`1aa7a0860b90350d264427ce82499c16fe78e5dc`, the five successive Foundation
replacements skipped an HTML delimiter followed by a combining accent.
The HTML parser also consumed an initial blank line after the opening
`pre` tag. The source view now escapes the five ASCII bytes in one pass
over the original UTF-8. When the first byte is CR or LF it inserts one
disposable LF after the tag. The original CR, LF or CRLF remains in the
payload. This changes neither the source file nor the publication order,
deadlines, per-file limits, rendering engines or resource policy.

The two new regressions failed on the original code with four issues.
All 24 tests in the locked QuickLookSourceTests and QuickLookD2NativeTests
selection passed after the change. A separate HTML5 parser check
(html5lib 1.1) preserved the expected text after HTML line-ending handling
for six inputs, including a double blank line and composed emoji. Five had
lost a leading line with the old function.

An isolated Swift 6.3.3 optimized comparison on arm64 macOS 26.5.1 alternated
old and new function order over 15 trials each, verifying identical output
bytes on all four timing inputs. The 245,000-byte mixed technical fixture
from the [matched Finder comparison](https://github.com/Joncallim/mostlytext/issues/7#issuecomment-7365737568)
had SHA-256 `bb8efad4cfba4ac1595f202c08c48e8adc53a424a0322734f4298b5171ec2412`.

| Input | Prior median | Revised median |
|---|---:|---:|
| Mixed technical document | 5.61 ms | 0.67 ms |
| 1 MiB repeated Markdown prose | 24.19 ms | 2.94 ms |
| 1 MiB Unicode and HTML delimiters | 83.53 ms | 4.73 ms |
| 1 MiB double quotes | 111.42 ms | 11.12 ms |

These times cover only source escaping and its preformatted wrapper.
Installed Finder reply timing, the cold Mermaid launch and final signed
acceptance remain separate checks.

## One reply deadline across a cold launch

The [Intel Finder diagnostic](https://github.com/Joncallim/mostlytext/actions/runs/50834999683)
used the revised source fallback and eight matched documents. Its combined
UI test exceeded 120 seconds and delivered no final visibility attachment.
The logs still show seven prepared replies taking 2.816–4.161 seconds. On
the first 110,000-byte mixed file the child published 118,263 bytes at
about 3.517 seconds. The provider refused the request at 4.061 seconds.
The trace cannot identify which refusal path won. No Mermaid vector receipt
was logged. These partial provider timings do not establish a UI verdict.

| Matched pair | Mixed reply | Mermaid control reply |
|---|---:|---:|
| 01 / 05 | Refused | 3.009903 s |
| 02 / 06 | 3.006891 s | 2.815726 s |
| 03 / 07 | 2.819761 s | 2.822807 s |
| 04 / 08 | 2.833912 s | 4.160642 s |

All eight fixture hashes matched the earlier comparison. The [Intel
archive](https://github.com/Joncallim/mostlytext/actions/runs/50834999683/artifacts/17452804768)
was 64,879,440 bytes with SHA-256
`131ab1ebc08869b71a4b64c13aaa502646295a56c1c51d8d099b420c51241f2d`.
The [ARM baseline](https://github.com/Joncallim/mostlytext/actions/runs/50830464366)
could not obtain a runner. The unpaired [activity
control](https://github.com/Joncallim/mostlytext/actions/runs/50830861484)
was cancelled while still queued. No activity change ships.

The extension previously started a four-second timer after opening the
selected file and sending its request. The service separately gave each
child three seconds after spawning it. Three seconds of service launch
delay could leave the service waiting until second six.
The provider now sets an absolute system-uptime deadline before opening
the selected file and sends it with the same read-only handle over private
XPC. The service ends its wait at the earlier of its existing three-second
cap and 250 ms before the provider deadline. This leaves time to collect
a completed snapshot and deliver it over XPC. System scheduling delays
can still exhaust that reserve. A launch within 750 ms still allows the
full service budget.

Only the service parent kills and reaps its exact child. The separate
orphan watchdog, two-child admission, source-first publication, alternating
completion markers, byte limits, one-shot replies and cancellation remain.
The service rejects invalid or exhausted budgets before spawning a child.
Cancellation discards the client reply. Work already admitted can continue
until the service deadline. Install the updated extension and its embedded
worker together because their private XPC method signature changed.

A headless Swift Testing harness compiled the shipping process controller,
transport protocol and app's process tests. With three seconds of simulated
startup and a blocked fake renderer, the old controller returned the source
and math snapshots 2.003 and 2.006 seconds past the provider deadline.
Both cases now return their last complete bytes in about 750 ms and ignore
the partial next snapshot. All ten process cases passed in Debug and
Release. A separate anonymous XPC check with the client pointed at a test
endpoint transferred the exact deadline and file bytes, accepted the
6,295,552-byte limit and discarded an oversized reply, a late reply and
a cancelled request's result. A locked arm64 Release build with signing
disabled passed. The extension and worker embedded in that app contained
the same revised method selector. This build was never launched. Installed
Finder timing, the two-second target for mixed documents, visible diagrams
and signed-candidate tests remain open.
