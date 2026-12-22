# Finder preparation and diagram limits, 22 December 2026

The ordinary and representative mixed files met the preparation targets on
the revised Apple silicon guest. A first cold window still showed a spinner
at one observation. Keep the visible Finder and signed-build checks separate.

## How to read the result

The [samples](measurements.json) identify each ad hoc Release build by its
local combined MacDown2 tree and executable hashes. Other release fixes
were present in all three. The provider and worker started from the code
at [16610b1](https://github.com/Joncallim/mostlytext/commit/16610b1c43a117bfaafe44622faee4a288a2e8f4).
The revised worker and renderer match this change. Each installation passed
the 602-file hash comparison. No containing app was running.

Run `tmp=$(mktemp -d)` and generate files with
`python3 generate.py "$tmp/Budget"`. The JSON beside that directory contains
the byte lengths, UTF-16 lengths and source digests. Check its SHA-256
against `corpusSHA256`. The 24 ordinary files span three different prose
and list patterns at 1,024 through 1,000,000 bytes. The four mixed files
have an equation and one fence each for Mermaid, D2 and Graphviz, at
110,000, 150,000, 195,000 and 245,000 bytes.

On macOS 26.6.2 (25G83), use the installed ARM extension with its worker
in the sandbox. Register the extension for this engineering test. Select
each hash-checked file in Finder, press Space and close between selections.
Match one new `app.mostlytext.quicklook` reply event to that selection and
confirm its process in the installed extension. Log only elapsed time.
Measure from provider entry before opening the file through construction
of the reply. Review the displayed content separately. These numbers
exclude Finder launching the extension and painting its window.

| Prepared reply | Observations | Median | Nearest-rank p95 | Maximum |
|---|---:|---:|---:|---:|
| Original ordinary | 24 | 44.962 ms | 126.777 ms | 129.976 ms |
| Revised ordinary | 72 | 47.053 ms | 125.087 ms | 137.453 ms |
| Original mixed | 12 | 1.938 s | 2.321 s | 2.321 s |
| First overlap trial | 12 | 1.642 s | 1.825 s | 1.825 s |
| Revised mixed | 12 | 1.640 s | 1.870 s | 1.870 s |

Four original mixed cases missed two seconds. The revised ordinary
median and p95 were below 300 and 750 ms. All revised representative
mixed cases were below two seconds. Four no-equation controls took
1.749–1.835 seconds. The first overlap trial under competing compilation
took 3.203 seconds on the 195,000-byte fixture and showed readable source.
Malformed D2 with a valid Mermaid took 2.224 seconds on the revised build.
Keep both exceptions visible. Overlap cannot guarantee two seconds under load.

## Rendering and lifetime

- All 72 ordinary titles and all five Markdown suffixes were visible.
  Eleven of the twelve initial mixed captures showed the matching heading
  and Mermaid. The first showed a spinner at the 3.8-second capture.
  The system logged process spawn at 12:40:07.718 UTC, extension launch at
  12:40:09.322 and reply at 12:40:11.246. A separate process restart
  produced a 1.779-second reply with the equation and diagram visible at
  the 4.55-second capture. A redundant second frame timed out in the
  display client. A separate capture confirmed content. This does not
  identify the cause of the earlier hosted five-second failure.
- The worker reported four derived publications per mixed request.
  Scrolling the 195,000-byte page confirmed the equation and all three
  graphics together. A malformed first diagram and a separate 65,537-byte
  oversized source each left a later valid Mermaid diagram visible.
  An empty fence prepared in 38.7 ms. Six early dismissals while switching
  files left the following ordinary alias and mixed page readable. The
  provider still completed those six replies. This observation alone cannot
  establish explicit cancellation delivery.
- The same extension and service served 103 successive replies before
  deliberate process retirement. Across three 24-file ordinary rounds the
  last observed resident sizes in KiB were 35,088 / 35,040 / 35,040 and
  32,704 / 32,752 / 32,768 respectively. After dismissal and idle they
  fell to 33,440 and 28,560. Sampling excludes transient renderer peaks.
  This bounds the observed sequence only.
- The locked Debug bundle on the same guest passed 38 serial D2, Mermaid
  and pool admission/termination tests plus one retirement test. Both
  used an owned copy of the SwiftPM testing helper. The first attempt to
  execute the Mach-O test bundle directly exited 126 before any test ran.
  Hosted Release uses the existing optimized build for these checks.

## Preview and export policy

Keep 64 KiB of UTF-8 input per diagram and a 2 MiB SVG ceiling per result.
Keep the 65,536-unit vector side and 64 Mi square-unit area limits and the
separate Mermaid raster limits. The standard WebKit pool has a 15-second
admission budget and five seconds for evaluation. Keep one D2 slot, two
Mermaid and two Graphviz slots by default. Finder has a distinct disposable
worker with earlier deadlines. None of these values grants remote access.

Two earlier [Release](https://github.com/Joncallim/mostlytext/actions/runs/50645965270/artifacts/17375217386)
[artifacts](https://github.com/Joncallim/mostlytext/actions/runs/50706177358/artifacts/17400312931)
show why timing, output and memory have distinct controls.

| WebKit engine | Cold ordinary | Warm stress | Largest successful SVG in these cases | Peak newly observed WebKit helpers |
|---|---:|---:|---:|---:|
| Mermaid | 3.444–4.025 s | 98–122 ms | 137,430 bytes | 255.8–277.4 MiB |
| D2 group | 2.101–2.565 s | 278–404 ms | 177,417 bytes | 561.8–595.2 MiB |
| Graphviz | 1.602–1.652 s | 54–59 ms | 392,855 bytes | 114.8–146.4 MiB |

The ordinary, mixed-engine, wide and tall controls all rendered. Source, output
and short-deadline refusals were intentional. The D2 512-edge chain failed
with a generic resource error in both captures. A [separate guest run](d2-recovery.txt)
of the same bundled WebKit page showed the Dagre compile-stage JavaScript stack
overflow, then successfully rendered another small chain. Keep the resource
failure separate from authored syntax. Retain the single D2 slot given its
helper cost. The memory figures sample newly seen same-user helpers every
200 ms. They can miss peaks or include unrelated processes. They do not
establish a per-process memory ceiling.

The historical D2 filter also selected both 256-edge probes. Its peak
covers that group including sequential mixed-engine calls. The revised
workflow requires exact method boundaries and a fresh result for each
case. It checks stress, wide, tall, mixed-engine and recovery outcomes and
executes the pool cancellation and retirement cases in Release. Sequential
engine checks alone do not establish correct composition on a single page.

### SHA-256 receipts

| Record | SHA-256 |
|---|---|
| Hosted 17375217386 | a30719ce0c99fb9eeeee0fbaf04caae4e61733c75127f3c98a9c5d9f586538b4 |
| Hosted 17400312931 | d5edc3a64580018ecb4f7d907fe426a9a98a6d8cc1b9b2a1333176fdbf1d2097 |
| Revised reply stream | 4f9c5c17cedfc1872620bffe48c9b9718544b21ecc3eb6b517db09e014614840 |
| Revised worker events | 34f9697b92368479b4cb424f51a5a46f364281feb7321cdbf3de78d8f57f21cd |
| 38 guest tests | 587f4ca05916a7ef5740640ee0b953c2ba0f2fba2361ce3ca4fa4617bbb8960c |
| Guest retirement test | c1d679cc0932d73bfc0eccf04b5d69bd8052ae204e611165753eb5dc13f3e22d |
| D2 chain and recovery | 5cc3046bf32b0c4205448a5e883885d470f2aa104b264408c7eeffeee3db6b4a |
