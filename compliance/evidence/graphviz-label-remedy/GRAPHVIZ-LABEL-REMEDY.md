# Graphviz external-label source remedy

## User outcome

Graphviz keeps offline rendering and its existing file formats. Busy diagrams
with external labels receive complete overlap searches after the old 64-branch
boundary. Preview, export and Quick Look share the same renderer bundle.

## Scope

The current baseline uses Graphviz 16.0.0 in Viz.js 3.30.0. Its external-label
index derives from an exact 1985 archive with no independently preserved
original grant. The original Graphviz header records the maintainer's account.
The replacement uses the labeler's existing immutable rectangles and a
binary hierarchy over its existing Hilbert ordering. The historical R-tree
code is removed. The Hilbert arithmetic has an explicit code grant.
Its new comments are independently worded.

The boundaries stay within the Graphviz lib/label implementation. Existing
graph layout engines, output wrapper, Emscripten flags, compiler and font
tables stay pinned. The index is built once per label placement and frees
its arrays and temporary match lists. The replacement uses minimum lower
corners and maximum upper corners.

## Acceptance

Native external labels with 63 and 64 objects match baseline. At 65 objects
the legacy upper-bound bug drops genuine overlaps. The replacement keeps all
65 labels and the estimated overlap count falls from 54 to 31. At 66 and 128
objects it falls from 55 to 32 and 109 to 70. The 11,264 native rectangle
queries match a brute-force oracle under AddressSanitizer and UndefinedBehavior
Sanitizer. The renderer reproduction workflow reruns the oracle from the
checked source overlay. A comment-only compile from a stable filename produces an identical
native object.

The [hosted build](https://github.com/Joncallim/mostlytext/actions/runs/46606539449)
reproduced the pinned source context with the one Graphviz archive substitution.
The five output hashes are in [result.json](result.json). The resulting
WebAssembly passed offline ordinary and tapered cases, all five external-label
cases and a malformed-input/retry. The corresponding global bundle is the app
resource. The Node comparison does not serve as signed macOS, preview/export or
licence-window evidence. The [current parser table receipt](current-parser-tables.json)
accounts for all 21 exact grammar and scanner tables at their new offsets.
The app’s existing hosted renderer and notice lanes
qualify the integrated bundle and notices separately.

The [historical replay](../viz-renderer-reproduction/) retains the prior npm
resource as a comparison fixture outside `MacDown2`. The new runtime is the
only Graphviz implementation in the app resource package. Source preparation
must use the rebuilt Graphviz source archive. The old complete Graphviz archive
and npm executable bundle are predecessor review evidence. The final source
package still needs conservative coverage of linked and generated inputs and
anonymous download verification.

Two initial prototypes changed placement in 34 of 72 fixtures. A trace found
that the old index reports zero hits on the 65-object test after its first
split. The replacement restores the overlap contract. A 2,048-object dense
native fixture increased from 7.59 to 42.58 ms median process wall time over
six calls. The sparse fixture was 7.66 ms before and 7.39 ms after. Measure
the exact WebAssembly renderer separately.

A separate Node run through the exact two WebAssembly builds rendered 2,048
labels with no missing output labels. Median raw SVG render time over six warm
samples was 443 ms before and 226 ms after for a dense grid. The sparse grid
was 533 ms before and 193 ms after. These fixtures and measurements differ
from the smaller native runs. WebKit and app rendering retain their own gates.

The [first hosted oracle attempt](https://github.com/Joncallim/mostlytext/actions/runs/46610434163)
verified the source tar, then hit missing glibc declarations for `strdup` and
`strndup` in strict C17 mode. The oracle build now explicitly selects POSIX
2008 declarations. Neither the source overlay nor the renderer changed.

## UTF-8 source commentary

Graphviz 16.0.0 copied a UTF-8 table into the comments of
`lib/util/xml.c`. The corresponding-source overlay removes the table and
points readers to [RFC 3629 §3](https://www.rfc-editor.org/rfc/rfc3629#section-3).
The leading-byte width calculation, decoder and upstream file notice remain
unchanged. The full source tar differs by exactly one member. Its uncompressed
SHA-256 is `1781d5ae71d02eaa1d3a797a403871846cc6ab251f54237afd1dc7549deed7e8`.

The [first rebuild](https://github.com/Joncallim/mostlytext/actions/runs/47055894477)
failed the exact-output comparison. It removed 11 lines before the decoder's
`UNREACHABLE()` call, whose diagnostic includes `__LINE__`. The final overlay
keeps executable source positions, including line 165, and the
[second rebuild](https://github.com/Joncallim/mostlytext/actions/runs/47056970888)
matched all five shipped or generated files byte for byte. The layout outputs,
colour and entity data, cylinder checks, obstacle routes and parser table
receipts matched the retained fixtures. The layout receipt records the new
run's timings.

The project and active-link records associate the changed file with one
compiler dependency rule and `libgvplugin_dot_layout.a(libutil_C_la-xml.o)`.
They reuse the earlier link capture for the byte-identical backend. The
historical source and compiler receipts retain their original identities.
